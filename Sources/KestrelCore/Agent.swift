import Foundation

public enum AgentState: Equatable, Sendable {
    case idle
    case running
    /// Waiting for the person to answer a question or approve a step.
    case waiting(String)
    /// The person took the mouse or keyboard; nothing runs until they hand back.
    case paused
}

public struct StepTiming: Equatable, Sendable, Codable {
    public var step: Int
    /// Milliseconds until the screenshot was ready.
    public var frameMs: Int
    /// Milliseconds from sending the request until the first text arrived.
    public var firstTokenMs: Int?
    /// Milliseconds from sending the request until the first command started.
    public var firstActionMs: Int?
    public var totalMs: Int
    public var commands: Int
    public var inputTokens: Int
    public var outputTokens: Int
}

public enum AgentEvent: Sendable {
    case state(AgentState)
    case modelText(String)
    case actionStarted(Action)
    case actionFinished(Action, error: String?)
    case say(String)
    case ask(String)
    case confirm(String)
    case done(String)
    case error(String)
    case timing(StepTiming)
}

public struct AgentConfig: Sendable {
    public var convention: CoordConvention
    public var dialect: Dialect
    public var mode: AgentMode
    /// Screenshots looked at for one request from the person before giving up.
    public var maxSteps: Int
    public var maxCommandsPerAnswer: Int
    /// How many of the newest screenshots stay in the conversation.
    public var keepImages: Int
    public var maxTurns: Int

    public init(convention: CoordConvention = .pixels, dialect: Dialect = .lines, mode: AgentMode = .drive, maxSteps: Int = 40,
                maxCommandsPerAnswer: Int = 12, keepImages: Int = 2, maxTurns: Int = 40) {
        self.convention = convention
        self.dialect = dialect
        self.mode = mode
        self.maxSteps = maxSteps
        self.maxCommandsPerAnswer = maxCommandsPerAnswer
        self.keepImages = keepImages
        self.maxTurns = maxTurns
    }
}

/// The loop: look at the screen, let the model write commands, run each as it
/// arrives, look again. A new message from the person interrupts whatever is running.
public actor AgentSession {
    private enum StepOutcome { case again, finished, waiting(String), failed, cancelled }

    private final class Scratch {
        var consumed: [String] = []
        var notes: [String] = []
        var prose: [String] = []
        var progress = false
        var said = false
        var commands = 0
        var ending: StepOutcome?
        var firstActionMs: Int?
        /// Function calls that were run, with what came of each.
        var calls: [ToolCall] = []
        var results: [ToolResult] = []
        var content = ""
    }

    private struct PartialCall {
        var id: String?
        var name = ""
        var arguments = ""
    }

    private let model: ModelClient
    private let screen: ScreenProvider
    private let performer: ActionPerformer
    private let inspector: TargetInspector?
    /// The person just agreed to a risky step: the next one is not held.
    private var riskPass = false
    private var config: AgentConfig
    private let emit: @Sendable (AgentEvent) -> Void

    private var turns: [ChatTurn] = []
    private var pendingUser: [String] = []
    private var pendingNotes: [String] = []
    private var pendingResults: [ToolResult] = []
    private var lastPoint: Point2?
    private var callCounter = 0
    private var runTask: Task<Void, Never>?
    private var generation = 0
    private var stepCounter = 0
    public private(set) var state: AgentState = .idle

    public init(model: ModelClient, screen: ScreenProvider, performer: ActionPerformer, inspector: TargetInspector? = nil,
                config: AgentConfig, emit: @escaping @Sendable (AgentEvent) -> Void) {
        self.model = model
        self.screen = screen
        self.performer = performer
        self.inspector = inspector
        self.config = config
        self.emit = emit
    }

    // MARK: control

    /// Something the person said or typed. Interrupts the current step and goes on with it included.
    public func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // A plain yes to a question lets one risky step through; anything else lets none.
        if case .waiting = state, RiskGuard.isAgreement(trimmed) { riskPass = true } else { riskPass = false }
        pendingUser.append(trimmed)
        start()
    }

    public func stop() {
        generation += 1
        runTask?.cancel()
        pendingUser = []
        riskPass = false
        setState(.idle)
    }

    /// The person took over the mouse or keyboard.
    public func pause() {
        guard state == .running else { return }
        generation += 1
        runTask?.cancel()
        setState(.paused)
    }

    public func resume() {
        guard state == .paused else { return }
        pendingNotes.append("The person used the mouse or keyboard themselves for a moment. The screen may have changed: look at it before you go on, and do not undo what they did.")
        start()
    }

    /// Forgets the conversation.
    public func reset() {
        stop()
        turns = []
        pendingNotes = []
        pendingResults = []
        lastPoint = nil
    }

    public func setMode(_ mode: AgentMode) { config.mode = mode }

    public func transcript() -> [ChatTurn] { turns }

    /// Waits until nothing is running (for tests and the command-line tool).
    public func waitUntilSettled() async {
        while let task = runTask {
            await task.value
            if task == runTask { break }
        }
    }

    // MARK: loop

    private func start() {
        generation += 1
        let gen = generation
        let previous = runTask
        previous?.cancel()
        runTask = Task {
            await previous?.value
            await self.run(gen)
        }
    }

    private func run(_ gen: Int) async {
        guard gen == generation else { return }
        setState(.running)
        var steps = 0
        while gen == generation, !Task.isCancelled {
            if steps >= config.maxSteps {
                emit(.error("Stopped after \(steps) looks at the screen without finishing."))
                setState(.idle)
                return
            }
            steps += 1
            let outcome = await step(gen: gen, settle: steps > 1)
            guard gen == generation else { return }
            switch outcome {
            case .again: continue
            case .finished, .failed: setState(.idle); return
            case .waiting(let question): setState(.waiting(question)); return
            case .cancelled: return
            }
        }
    }

    private func step(gen: Int, settle: Bool) async -> StepOutcome {
        stepCounter += 1
        let clock = ContinuousClock()
        let began = clock.now
        let frame: Frame
        do {
            frame = try await screen.frame(settle: settle)
        } catch {
            if Task.isCancelled || gen != generation { return .cancelled }
            emit(.error("Could not see the screen: \(error.localizedDescription)"))
            return .failed
        }
        if Task.isCancelled || gen != generation { return .cancelled }
        let frameMs = Self.ms(began.duration(to: clock.now))

        var parts: [String] = []
        if !pendingNotes.isEmpty {
            parts.append("Result of your last commands:\n" + pendingNotes.joined(separator: "\n"))
        }
        for message in pendingUser { parts.append("The person says: \(message)") }
        if !frame.notes.isEmpty { parts.append("Status: " + frame.notes.joined(separator: " ")) }
        parts.append("Screenshot: \(frame.info.imageWidth) x \(frame.info.imageHeight) pixels.")
        append(ChatTurn(role: .user, text: parts.joined(separator: "\n\n"), imageJPEG: frame.jpeg, toolResults: pendingResults))
        pendingNotes = []
        pendingUser = []
        pendingResults = []

        let usesTools = config.dialect == .tools
        let request = ModelRequest(system: Prompt.system(convention: config.convention, mode: config.mode, dialect: config.dialect), turns: turns)
        var partial: [Int: PartialCall] = [:]
        var openIndex: Int?
        let scratch = Scratch()
        var assembler = LineAssembler()
        var firstTokenMs: Int?
        var inputTokens = 0, outputTokens = 0
        var failure: String?
        var refused = false
        var cancelled = false
        let sent = clock.now

        do {
            var stopReading = false
            reading: for try await event in model.stream(request) {
                var lines: [String] = []
                switch event {
                case .text(let delta):
                    if firstTokenMs == nil { firstTokenMs = Self.ms(sent.duration(to: clock.now)) }
                    emit(.modelText(delta))
                    if usesTools { scratch.content += delta } else { lines = assembler.feed(delta) }
                case .toolCall(let index, let id, let name, let arguments):
                    if firstTokenMs == nil { firstTokenMs = Self.ms(sent.duration(to: clock.now)) }
                    // A call is complete when the next one begins: run it right away.
                    if let open = openIndex, open != index, let finished = partial.removeValue(forKey: open) {
                        if try await run(call: finished, scratch: scratch, frame: frame.info, sent: sent, clock: clock) {
                            stopReading = true
                            break reading
                        }
                    }
                    openIndex = index
                    var call = partial[index] ?? PartialCall()
                    if let id, !id.isEmpty { call.id = id }
                    if let name, !name.isEmpty { call.name = name }
                    call.arguments += arguments
                    partial[index] = call
                case .usage(let input, let output):
                    inputTokens = max(inputTokens, input)
                    outputTokens = max(outputTokens, output)
                case .stop(let reason):
                    if reason == "refusal" || reason == "content_filter" { refused = true }
                case .error(let message):
                    throw ModelError.api(message)
                }
                for line in lines {
                    if try await process(line, scratch: scratch, frame: frame.info, sent: sent, clock: clock) {
                        stopReading = true
                        break reading
                    }
                }
            }
            if Task.isCancelled {
                cancelled = true
            } else if !stopReading {
                if let tail = assembler.flush() {
                    _ = try await process(tail, scratch: scratch, frame: frame.info, sent: sent, clock: clock)
                }
                for index in partial.keys.sorted() {
                    guard let call = partial[index] else { continue }
                    if try await run(call: call, scratch: scratch, frame: frame.info, sent: sent, clock: clock) { break }
                }
            }
        } catch is CancellationError {
            cancelled = true
        } catch {
            if Task.isCancelled { cancelled = true } else { failure = error.localizedDescription }
        }

        // Keep what the model wrote and what came of it, even when interrupted.
        let content = scratch.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if usesTools, !content.isEmpty { scratch.prose.append(content) }
        let written = usesTools ? content : scratch.consumed.joined(separator: "\n")
        if !written.isEmpty || !scratch.calls.isEmpty {
            // Text that came with function calls is not replayed: it would teach the model to narrate.
            append(ChatTurn(role: .assistant, text: scratch.calls.isEmpty ? written : "", toolCalls: scratch.calls))
        }
        pendingNotes.append(contentsOf: scratch.notes)
        pendingResults.append(contentsOf: scratch.results)
        emit(.timing(StepTiming(step: stepCounter, frameMs: frameMs, firstTokenMs: firstTokenMs,
                                firstActionMs: scratch.firstActionMs, totalMs: Self.ms(began.duration(to: clock.now)),
                                commands: scratch.commands, inputTokens: inputTokens, outputTokens: outputTokens)))

        if cancelled || gen != generation { return .cancelled }
        if let failure {
            emit(.error(failure))
            return .failed
        }
        if let ending = scratch.ending { return ending }
        if refused {
            emit(.error("The model declined this request."))
            return .failed
        }
        if written.isEmpty, scratch.calls.isEmpty {
            emit(.error("The model answered nothing."))
            return .failed
        }
        if scratch.progress { return .again }
        // Plain text instead of commands: pass it on as speech and wait for the person.
        if !scratch.said, !scratch.prose.isEmpty { emit(.say(scratch.prose.joined(separator: " "))) }
        return .finished
    }

    /// Runs one line. Returns true when the rest of the answer must not run.
    private func process(_ line: String, scratch: Scratch, frame: FrameInfo,
                         sent: ContinuousClock.Instant, clock: ContinuousClock) async throws -> Bool {
        switch ActionParser.parse(line) {
        case .empty:
            return false
        case .prose(let text):
            scratch.prose.append(text)
            scratch.consumed.append(line)
            return false
        case .actions(let actions):
            scratch.consumed.append(line)
            return try await run(actions: actions, scratch: scratch, frame: frame, sent: sent, clock: clock)
        }
    }

    /// Runs one function call and records it with its result, so the conversation stays
    /// well-formed even when the call is refused or interrupted.
    private func run(call: PartialCall, scratch: Scratch, frame: FrameInfo,
                     sent: ContinuousClock.Instant, clock: ContinuousClock) async throws -> Bool {
        callCounter += 1
        let id = call.id ?? "call_\(callCounter)"
        let recorded = ToolCall(id: id, name: call.name.isEmpty ? ComputerTool.name : call.name,
                                arguments: call.arguments.isEmpty ? "{}" : call.arguments)
        let mark = scratch.notes.count
        func close(_ fallback: String) {
            let produced = scratch.notes[mark...].joined(separator: "\n")
            scratch.notes.removeSubrange(mark...)
            scratch.calls.append(recorded)
            scratch.results.append(ToolResult(id: id, text: produced.isEmpty ? fallback : produced))
        }
        switch ComputerTool.translate(name: recorded.name, arguments: recorded.arguments, lastPoint: lastPoint) {
        case .invalid(let why):
            scratch.notes.append(why)
            close(why)
            scratch.progress = true
            return true
        case .actions(let actions):
            do {
                let stop = try await run(actions: actions, scratch: scratch, frame: frame, sent: sent, clock: clock)
                close("ok")
                return stop
            } catch {
                close("interrupted")
                throw error
            }
        }
    }

    /// The question to put to the person when this command is aimed at something that
    /// sends, pays or deletes and they have not just agreed to it; nil when it may run.
    private func held(_ action: Action, frame: FrameInfo) async -> String? {
        var what = RiskGuard.keyboardRisk(action)
        if what == nil, let inspector {
            let verb: String
            switch action {
            case .click: verb = "click"
            case .key: verb = "press Return on"
            default: return nil
            }
            guard let label = await inspector.targetLabel(of: action, frame: frame, convention: config.convention),
                  RiskGuard.riskyWord(in: label) != nil else { return nil }
            let name = label.split(whereSeparator: \.isNewline).first.map(String.init) ?? label
            what = "\(verb) \u{201C}\(name.prefix(60))\u{201D}"
        }
        guard let what else { return nil }
        if riskPass {
            riskPass = false
            return nil
        }
        return "About to \(what). Go ahead?"
    }

    /// Runs commands in order. Returns true when nothing after them in this answer may run.
    private func run(actions: [Action], scratch: Scratch, frame: FrameInfo,
                     sent: ContinuousClock.Instant, clock: ContinuousClock) async throws -> Bool {
        do {
            for action in actions {
                if scratch.commands >= config.maxCommandsPerAnswer {
                    scratch.notes.append("Only \(config.maxCommandsPerAnswer) commands run per answer; the rest were dropped. Look at the screen before you go on.")
                    scratch.progress = true
                    return true
                }
                scratch.commands += 1
                if scratch.firstActionMs == nil { scratch.firstActionMs = Self.ms(sent.duration(to: clock.now)) }
                switch action {
                case .say(let text):
                    emit(.say(text))
                    scratch.said = true
                case .done(let text):
                    emit(.done(text))
                    scratch.ending = .finished
                    return true
                case .ask(let text):
                    emit(.ask(text))
                    scratch.ending = .waiting(text)
                    return true
                case .confirm(let text):
                    emit(.confirm(text))
                    scratch.ending = .waiting(text)
                    return true
                case .look:
                    scratch.progress = true
                    return true
                default:
                    if config.mode == .guide, action.touchesComputer {
                        scratch.notes.append("not run, guide mode is on: \(action.line)")
                        continue
                    }
                    if let question = await held(action, frame: frame) {
                        emit(.confirm(question))
                        scratch.notes.append("not run, the person has to agree first (asked them: \(question)): \(action.line)")
                        scratch.ending = .waiting(question)
                        return true
                    }
                    emit(.actionStarted(action))
                    switch action {
                    case .click(let p, _, _), .move(let p): lastPoint = p
                    case .drag(_, let to): lastPoint = to
                    default: break
                    }
                    do {
                        try await performer.perform(action, frame: frame, convention: config.convention)
                        emit(.actionFinished(action, error: nil))
                        scratch.notes.append("ok: \(action.line)")
                        if action.makesProgress { scratch.progress = true }
                    } catch is CancellationError {
                        emit(.actionFinished(action, error: "interrupted"))
                        scratch.notes.append("interrupted before it finished: \(action.line)")
                        throw CancellationError()
                    } catch {
                        let why = error.localizedDescription
                        emit(.actionFinished(action, error: why))
                        scratch.notes.append("\(why): \(action.line)")
                        scratch.progress = true
                        return true
                    }
                }
                try Task.checkCancellation()
            }
            return false
        }
    }

    // MARK: conversation

    private func append(_ turn: ChatTurn) {
        if turn.role == .user, let last = turns.last, last.role == .user {
            // Two user turns in a row (the model was interrupted before it wrote anything): merge.
            turns[turns.count - 1] = ChatTurn(role: .user, text: last.text + "\n\n" + turn.text,
                                              imageJPEG: turn.imageJPEG ?? last.imageJPEG,
                                              toolResults: last.toolResults + turn.toolResults)
        } else {
            turns.append(turn)
        }
        // Only the newest screenshots stay; older ones cost context and say nothing new.
        var kept = 0
        for index in turns.indices.reversed() where turns[index].imageJPEG != nil {
            kept += 1
            if kept > config.keepImages {
                turns[index].imageJPEG = nil
                turns[index].text += "\n(This older screenshot was removed.)"
            }
        }
        while turns.count > config.maxTurns, turns.count > 2 {
            turns.removeFirst()
            while let first = turns.first, first.role != .user { turns.removeFirst() }
            // Results whose calls were just dropped must go too.
            if !turns.isEmpty { turns[0].toolResults = [] }
        }
    }

    private func setState(_ new: AgentState) {
        guard new != state else { return }
        state = new
        emit(.state(new))
    }

    private static func ms(_ duration: Duration) -> Int {
        Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }
}
