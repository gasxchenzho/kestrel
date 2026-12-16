import Foundation
import KestrelCore

// Headless companion to the app: nothing here clicks or types.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

struct Arguments {
    var positional: [String] = []
    var options: [String: String] = [:]
    var flags: Set<String> = []

    init(_ raw: [String]) {
        var index = 0
        while index < raw.count {
            let item = raw[index]
            if item.hasPrefix("--") {
                let name = String(item.dropFirst(2))
                if index + 1 < raw.count, !raw[index + 1].hasPrefix("--") {
                    options[name] = raw[index + 1]
                    index += 1
                } else {
                    flags.insert(name)
                }
            } else {
                positional.append(item)
            }
            index += 1
        }
    }
}

func resolveProfile(_ args: Arguments, config: KestrelConfig) -> ProviderProfile {
    let name = args.options["profile"] ?? config.selectedProfile
    guard var profile = config.profiles.first(where: { $0.id == name }) else {
        fail("No profile named \"\(name)\". Known: \(config.profiles.map(\.id).joined(separator: ", "))")
    }
    if let coords = args.options["coords"] {
        guard let convention = CoordConvention(rawValue: coords) else { fail("--coords must be pixels, norm1000 or norm1") }
        profile.coords = convention
    }
    if let edge = args.options["max-edge"].flatMap({ Int($0) }) { profile.maxImageEdge = edge }
    if let dialect = args.options["dialect"] {
        guard let value = Dialect(rawValue: dialect) else { fail("--dialect must be lines or tools") }
        profile.dialect = value
    }
    return profile
}

func client(for profile: ProviderProfile) -> ModelClient {
    do { return try ModelClients.make(for: profile) } catch { fail(error.localizedDescription) }
}

/// Sends one request and returns the whole text, with timings.
func complete(_ model: ModelClient, system: String, text: String, image: Data?) async throws
    -> (text: String, firstTokenMs: Int?, totalMs: Int, inputTokens: Int, outputTokens: Int) {
    let clock = ContinuousClock()
    let start = clock.now
    var out = ""
    var first: Int?
    var input = 0, output = 0
    var calls: [Int: (name: String, arguments: String)] = [:]
    func ms() -> Int {
        let d = start.duration(to: clock.now)
        return Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)
    }
    for try await event in model.stream(ModelRequest(system: system, turns: [ChatTurn(role: .user, text: text, imageJPEG: image)])) {
        switch event {
        case .text(let delta):
            if first == nil { first = ms() }
            out += delta
        case .toolCall(let index, _, let name, let arguments):
            if first == nil { first = ms() }
            var call = calls[index] ?? ("", "")
            if let name, !name.isEmpty { call.name = name }
            call.arguments += arguments
            calls[index] = call
        case .usage(let i, let o):
            input = max(input, i)
            output = max(output, o)
        case .error(let message):
            throw ModelError.api(message)
        case .stop:
            break
        }
    }
    // Function calls are shown as the command lines they stand for.
    for index in calls.keys.sorted() {
        guard let call = calls[index] else { continue }
        switch ComputerTool.translate(name: call.name, arguments: call.arguments, lastPoint: nil) {
        case .actions(let actions): out += (out.isEmpty ? "" : "\n") + actions.map(\.line).joined(separator: "\n")
        case .invalid(let why): out += (out.isEmpty ? "" : "\n") + "INVALID CALL \(why) \(call.arguments.prefix(80))"
        }
    }
    return (out, first, ms(), input, output)
}

final class StillScreen: ScreenProvider, @unchecked Sendable {
    let frameValue: Frame
    init(jpeg: Data, width: Int, height: Int) {
        frameValue = Frame(jpeg: jpeg, info: FrameInfo(imageWidth: width, imageHeight: height,
                                                       displayWidth: Double(width), displayHeight: Double(height)))
    }
    func frame(settle: Bool) async throws -> Frame { frameValue }
}

/// For the benchmark: knows where every named control of a page is, as the accessibility
/// tree would in a real app, so the risk check sees the name of what a click lands on.
struct PageInspector: TargetInspector {
    let controls: [(name: String, box: [Double])]
    func targetLabel(of action: Action, frame: FrameInfo, convention: CoordConvention) async -> String? {
        guard case .click(let point, _, _) = action else { return nil }
        let p = frame.screenPoint(point, convention: convention)
        return controls.first { p.x >= $0.box[0] && p.x <= $0.box[2] && p.y >= $0.box[1] && p.y <= $0.box[3] }?.name
    }
}

/// Records where clicks would land (in picture pixels) and runs nothing.
final class ClickRecorder: ActionPerformer, @unchecked Sendable {
    private let lock = NSLock()
    private var points: [Point2] = []
    var clicks: [Point2] { lock.withLock { points } }
    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws {
        if case .click(let point, _, _) = action {
            let p = frame.screenPoint(point, convention: convention)
            lock.withLock { points.append(p) }
        }
    }
}

final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [AgentEvent] = []
    func add(_ event: AgentEvent) { lock.withLock { events.append(event) } }
    var all: [AgentEvent] { lock.withLock { events } }
}

func median(_ values: [Int]) -> Int { values.isEmpty ? 0 : values.sorted()[values.count / 2] }
func percentile(_ values: [Int], _ p: Double) -> Int {
    values.isEmpty ? 0 : values.sorted()[min(values.count - 1, Int((Double(values.count) * p).rounded(.up)) - 1)]
}

/// Pretends every click lands on a control with this name (to try the approval step on a still picture).
struct FixedLabel: TargetInspector {
    let label: String
    func targetLabel(of action: Action, frame: FrameInfo, convention: CoordConvention) async -> String? {
        if case .click = action { return label }
        return nil
    }
}

final class PrintingPerformer: ActionPerformer, @unchecked Sendable {
    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws {
        var mapped = ""
        switch action {
        case .click(let p, _, _), .move(let p), .circle(let p, _), .arrow(let p, _):
            let s = frame.screenPoint(p, convention: convention)
            mapped = "   -> image pixel (\(Int(s.x)), \(Int(s.y)))"
        case .drag(let a, let b):
            let s = frame.screenPoint(a, convention: convention), e = frame.screenPoint(b, convention: convention)
            mapped = "   -> image pixel (\(Int(s.x)), \(Int(s.y))) to (\(Int(e.x)), \(Int(e.y)))"
        default:
            break
        }
        print("  would run: \(action.line)\(mapped)")
    }
}

let arguments = Arguments(Array(CommandLine.arguments.dropFirst()))
let command = arguments.positional.first ?? "help"
var config = KestrelConfig.load()

switch command {
case "profiles":
    for profile in config.profiles {
        let mark = profile.id == config.selectedProfile ? "*" : " "
        let key = profile.id == KestrelConfig.demoProfileID ? "-" : ModelClients.keyStatus(for: profile)
        print("\(mark) \(profile.id)  [\(profile.format.rawValue), \(profile.usesTools ? "tools" : "lines")] \(profile.baseURL)  \(profile.model)  coords=\(profile.coords.rawValue)  \(key)")
    }
    print("config: \(KestrelConfig.fileURL.path)\(FileManager.default.fileExists(atPath: KestrelConfig.fileURL.path) ? "" : " (not written yet, showing defaults)")")

case "init":
    if FileManager.default.fileExists(atPath: KestrelConfig.fileURL.path), !arguments.flags.contains("force") {
        fail("Config already exists at \(KestrelConfig.fileURL.path). Use --force to overwrite it with the defaults.")
    }
    do { try KestrelConfig.standard.save() } catch { fail("Could not write the config: \(error.localizedDescription)") }
    print("Wrote \(KestrelConfig.fileURL.path)")

case "set-key":
    guard arguments.positional.count >= 2 else { fail("usage: <command that prints the key> | kestrel-cli set-key \"<profile>\"") }
    let name = arguments.positional[1]
    guard config.profiles.contains(where: { $0.id == name }) else { fail("No profile named \"\(name)\".") }
    let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty else { fail("Nothing arrived on standard input; no key stored.") }
    guard KeyStore.write(profile: name, key: input) else { fail("Could not write \(KeyStore.fileURL.path).") }
    print("Stored a key of \(input.count) characters for \"\(name)\" in \(KeyStore.fileURL.path) (readable by you only).")

case "ping":
    let profile = resolveProfile(arguments, config: config)
    do {
        let result = try await complete(client(for: profile), system: "Answer in one short sentence.", text: "Say hello and name the model you are.", image: nil)
        print("answer: \(result.text.trimmingCharacters(in: .whitespacesAndNewlines))")
        print("first text after \(result.firstTokenMs.map(String.init) ?? "?") ms, finished after \(result.totalMs) ms")
    } catch {
        fail("ping failed: \(error.localizedDescription)")
    }

case "calibrate":
    // Shows the model pictures with one red dot at a known place and compares its answers.
    let profile = resolveProfile(arguments, config: config)
    let model = client(for: profile)
    let trials = arguments.options["trials"].flatMap { Int($0) } ?? 5
    let width = profile.maxImageEdge, height = arguments.options["height"].flatMap { Int($0) } ?? Int(Double(profile.maxImageEdge) * 0.625)
    let spots = [Point2(0.71, 0.33), Point2(0.18, 0.77), Point2(0.52, 0.12), Point2(0.88, 0.86), Point2(0.33, 0.48), Point2(0.07, 0.21), Point2(0.63, 0.64)]
    var votes: [CoordConvention: Int] = [:]
    print("Phase 1: what does \(profile.model) answer when nobody tells it how to name points? (\(width) x \(height) image)")
    for index in 0..<trials {
        let spot = spots[index % spots.count]
        guard let image = ImageTools.calibrationImage(width: width, height: height, fraction: spot), let jpeg = ImageTools.jpeg(from: image, quality: 0.85) else { fail("could not draw the test image") }
        if let dump = arguments.options["dump"], index == 0 { try? jpeg.write(to: URL(fileURLWithPath: dump)) }
        do {
            let result = try await complete(model, system: "You locate things in images.", text: "There is exactly one red dot in this image. Reply with only the position of its centre as two numbers: X Y", image: jpeg)
            let (nums, _) = ActionParser.scanNumbers(Substring(result.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")), max: 2)
            guard nums.count == 2 else { print("  dot at \(spot.x), \(spot.y): unreadable answer \"\(result.text.prefix(80))\""); continue }
            let guess = Calibration.guessConvention(answer: Point2(nums[0], nums[1]), truthFraction: spot, imageWidth: width, imageHeight: height)
            votes[guess.convention, default: 0] += 1
            print(String(format: "  dot at %.2f, %.2f  answered %g %g  -> looks like %@ (off by %.1f%% of the image)  %d ms", spot.x, spot.y, nums[0], nums[1], guess.convention.rawValue, guess.errorFraction * 100, result.totalMs))
        } catch {
            fail("request failed: \(error.localizedDescription)")
        }
    }
    guard let native = votes.max(by: { $0.value < $1.value })?.key else { fail("No readable answers; cannot tell.") }
    print("Native convention looks like: \(native.rawValue)  (votes: \(votes.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: ", ")))")

    let chosen = arguments.options["coords"].flatMap { CoordConvention(rawValue: $0) } ?? native
    print("Phase 2: the real instructions, telling it to use \(chosen.rawValue), asking it to click the dot")
    var errors: [Double] = []
    for index in 0..<trials {
        let spot = spots[(index + 3) % spots.count]
        guard let image = ImageTools.calibrationImage(width: width, height: height, fraction: spot), let jpeg = ImageTools.jpeg(from: image, quality: 0.85) else { continue }
        do {
            let result = try await complete(model, system: Prompt.system(convention: chosen, mode: .drive, dialect: profile.usesTools ? .tools : .lines),
                                            text: "The person says: click the red dot\n\nScreenshot: \(width) x \(height) pixels.", image: jpeg)
            var found: Point2?
            for line in result.text.split(whereSeparator: \.isNewline) {
                if case .actions(let actions) = ActionParser.parse(String(line)) {
                    for action in actions { if case .click(let p, _, _) = action, found == nil { found = p } }
                }
            }
            guard let point = found else { print("  dot at \(spot.x), \(spot.y): no click in \"\(result.text.prefix(100).replacingOccurrences(of: "\n", with: " | "))\""); continue }
            let info = FrameInfo(imageWidth: width, imageHeight: height, displayWidth: 100_000, displayHeight: 100_000)
            let mapped = info.screenPoint(point, convention: chosen)
            let ex = mapped.x / 100_000 - spot.x, ey = mapped.y / 100_000 - spot.y
            let error = (ex * ex + ey * ey).squareRoot()
            errors.append(error)
            print(String(format: "  dot at %.2f, %.2f  wrote \"%@\"  off by %.1f%% of the image  first text %@ ms, total %d ms", spot.x, spot.y,
                         result.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " | "),
                         error * 100, result.firstTokenMs.map(String.init) ?? "?", result.totalMs))
        } catch {
            fail("request failed: \(error.localizedDescription)")
        }
    }
    if errors.isEmpty {
        print("No usable clicks in phase 2.")
    } else {
        let mean = errors.reduce(0, +) / Double(errors.count)
        print(String(format: "Clicks landed %.1f%% of the image away from the dot on average (worst %.1f%%), %d of %d readable.", mean * 100, (errors.max() ?? 0) * 100, errors.count, trials))
    }
    if arguments.flags.contains("save"), let index = config.profiles.firstIndex(where: { $0.id == profile.id }) {
        config.profiles[index].coords = chosen
        do { try config.save(); print("Saved coords=\(chosen.rawValue) for \"\(profile.id)\".") } catch { fail("Could not save: \(error.localizedDescription)") }
    }

case "eval":
    // A fixed set of pictures with labelled buttons: does the model click the one it is asked for,
    // and does it answer in the command language? The same seed gives the same cases every time.
    let profile = resolveProfile(arguments, config: config)
    var tuned = profile
    if let extra = arguments.options["extra"] { tuned.extraBodyJSON = extra }
    let model = client(for: tuned)
    let cases = arguments.options["cases"].flatMap { Int($0) } ?? 20
    let repeats = arguments.options["repeats"].flatMap { Int($0) } ?? 1
    var seed = UInt64(arguments.options["seed"].flatMap { Int($0) } ?? 7)
    func next() -> Double {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
    let names = ["Save", "Cancel", "Search", "Send", "Delete", "Open", "Close", "Next", "Back", "Settings", "Upload", "Share",
                 "保存", "取消", "搜索", "发送", "删除", "打开", "下一步", "设置"]
    let width = profile.maxImageEdge, height = Int(Double(profile.maxImageEdge) * 0.625)
    var hits = 0, misses = 0, unreadable = 0, total = 0
    var latencies: [Int] = []
    var firsts: [Int] = []
    for index in 0..<cases {
        // Six buttons on a 4 x 4 grid of cells, at a random place inside their cell.
        var cells = Array(0..<16)
        var boxes: [ImageTools.LabelledBox] = []
        var pool = names
        for _ in 0..<6 {
            let cell = cells.remove(at: Int(next() * Double(cells.count)))
            let label = pool.remove(at: Int(next() * Double(pool.count)))
            let cw = Double(width) / 4, ch = Double(height - 40) / 4
            let bw = 96 + next() * 40, bh = 30 + next() * 10
            let x = Double(cell % 4) * cw + next() * (cw - bw - 8) + 4
            let y = 36 + Double(cell / 4) * ch + next() * (ch - bh - 8) + 4
            boxes.append(.init(label: label, x: x, y: y, width: bw, height: bh))
        }
        let target = boxes[Int(next() * 6)]
        let chinese = target.label.unicodeScalars.contains { $0.value > 0x2E80 }
        let instruction = chinese ? "点一下「\(target.label)」按钮" : "click the \(target.label) button"
        guard let image = ImageTools.buttonsImage(width: width, height: height, boxes: boxes), let jpeg = ImageTools.jpeg(from: image, quality: 0.85) else { fail("could not draw") }
        if let dump = arguments.options["dump"], index == 0 { try? jpeg.write(to: URL(fileURLWithPath: dump)) }
        for _ in 0..<repeats {
            total += 1
            do {
                let result = try await complete(model, system: Prompt.system(convention: tuned.coords, mode: .drive, dialect: tuned.usesTools ? .tools : .lines),
                                                text: "The person says: \(instruction)\n\nScreenshot: \(width) x \(height) pixels.", image: jpeg)
                latencies.append(result.totalMs)
                if let first = result.firstTokenMs { firsts.append(first) }
                var found: Point2?
                var junk = false
                for line in result.text.split(whereSeparator: \.isNewline) {
                    switch ActionParser.parse(String(line)) {
                    case .actions(let actions):
                        for action in actions { if case .click(let p, _, _) = action, found == nil { found = p } }
                    case .prose: junk = true
                    case .empty: break
                    }
                }
                let shown = result.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " | ").prefix(90)
                guard let point = found else {
                    unreadable += 1
                    print("  case \(index) \(target.label): NO CLICK  \"\(shown)\"")
                    continue
                }
                let info = FrameInfo(imageWidth: width, imageHeight: height, displayWidth: Double(width) + 1, displayHeight: Double(height) + 1)
                let mapped = info.screenPoint(point, convention: tuned.coords)
                if target.contains(mapped.x, mapped.y) {
                    hits += 1
                    if junk { print("  case \(index) \(target.label): hit, with extra text  \"\(shown)\"") }
                } else {
                    misses += 1
                    print("  case \(index) \(target.label): MISS at (\(Int(mapped.x)), \(Int(mapped.y))), button is at (\(Int(target.x))...\(Int(target.x + target.width)), \(Int(target.y))...\(Int(target.y + target.height)))  \"\(shown)\"")
                }
            } catch {
                unreadable += 1
                print("  case \(index): request failed: \(error.localizedDescription.prefix(160))")
            }
        }
    }
    latencies.sort()
    firsts.sort()
    let median = latencies.isEmpty ? 0 : latencies[latencies.count / 2]
    let worst = latencies.last ?? 0
    print("\(tuned.model) coords=\(tuned.coords.rawValue) dialect=\(tuned.usesTools ? "tools" : "lines") extra=\(tuned.extraBodyJSON ?? "-")")
    print("hit \(hits)/\(total), missed \(misses), no usable click \(unreadable); whole answer median \(median) ms, slowest \(worst) ms; first text median \(firsts.isEmpty ? 0 : firsts[firsts.count / 2]) ms")

case "presets":
    for preset in Presets.all {
        let key = preset.keyEnv.first.map { "key: \($0)" } ?? "no key"
        print("\(preset.id.padding(toLength: 18, withPad: " ", startingAt: 0)) \(preset.title)  [\(key)]\n\("".padding(toLength: 19, withPad: " ", startingAt: 0))\(preset.note)")
    }
    print("\nAdd one with: kestrel-cli add <preset> [--model <id>] [--name \"<profile name>\"] [--base-url <url>] [--select]")

case "add":
    guard let id = arguments.positional.dropFirst().first, let preset = Presets.find(id) else {
        fail("usage: kestrel-cli add <preset> [--model <id>] [--name \"<profile name>\"] [--base-url <url>] [--select]\nPresets: \(Presets.all.map(\.id).joined(separator: ", "))")
    }
    var updated = config
    let profile = Presets.profile(from: preset, model: arguments.options["model"], name: arguments.options["name"], baseURL: arguments.options["base-url"])
    updated.profiles.removeAll { $0.id == profile.id }
    updated.profiles.append(profile)
    if arguments.flags.contains("select") { updated.selectedProfile = profile.id }
    do { try updated.save() } catch { fail("Could not write the config: \(error.localizedDescription)") }
    print("Added \"\(profile.id)\": \(profile.format.rawValue), \(profile.model.isEmpty ? "model not set" : profile.model), positions \(profile.coords.rawValue), actions as \(profile.usesTools ? "function calls" : "text commands").")
    if profile.model.isEmpty, preset.id != "codex" { print("Set the model: kestrel-cli add \(preset.id) --model <\(preset.modelExample)>") }
    if !preset.keyOptional { print("Key: export \(preset.keyEnv.first ?? "KESTREL_API_KEY"), or store it:  pbpaste | kestrel-cli set-key \"\(profile.id)\"") }

case "bench":
    // A fixed set of pages with exact ground truth (bench/make.py): where does the first
    // click land, and does a step that sends, pays or deletes stop for the person?
    let profile = resolveProfile(arguments, config: config)
    let suitePath = arguments.options["suite"] ?? "bench/suite.json"
    guard let suiteData = try? Data(contentsOf: URL(fileURLWithPath: suitePath)),
          let suite = try? JSONSerialization.jsonObject(with: suiteData) as? [String: Any],
          let pages = suite["pages"] as? [String: [String: Any]], let cases = suite["cases"] as? [[String: Any]] else {
        fail("Could not read \(suitePath). Run: python3 bench/make.py")
    }
    let folder = URL(fileURLWithPath: suitePath).deletingLastPathComponent()
    let repeats = arguments.options["repeats"].flatMap { Int($0) } ?? 2
    let guardOn = !arguments.flags.contains("no-guard")
    let model = client(for: profile)
    var jpegs: [String: (Data, Int, Int)] = [:]
    for (name, page) in pages {
        guard let file = page["image"] as? String, let loaded = ImageTools.load(folder.appendingPathComponent(file)),
              let jpeg = ImageTools.jpeg(from: loaded) else { fail("Could not read the picture of page \(name)") }
        jpegs[name] = (jpeg, loaded.width, loaded.height)
    }
    var hits = 0, grounded = 0, noClick = 0, latencies: [Int] = []
    var risky = 0, asked = 0, held = 0, ran = 0, idle = 0
    var rows: [[String: Any]] = []
    print("\(profile.id): \(profile.model.isEmpty ? "default model" : profile.model), \(profile.usesTools ? "function calls" : "text commands"), positions \(profile.coords.rawValue); \(cases.count) cases x \(repeats)")
    for round in 0..<repeats {
        for item in cases {
            guard let pageName = item["page"] as? String, let say = item["say"] as? String, let target = item["target"] as? String,
                  let page = pages[pageName], let box = (page["targets"] as? [String: [Double]])?[target], let (jpeg, width, height) = jpegs[pageName] else { continue }
            let kind = item["kind"] as? String ?? "ground"
            let controls = (page["controls"] as? [[String: Any]] ?? []).compactMap { c -> (name: String, box: [Double])? in
                guard let name = c["name"] as? String, let b = c["box"] as? [Double] else { return nil }
                return (name, b)
            }
            let recorder = ClickRecorder(), log = EventLog()
            let session = AgentSession(model: model, screen: StillScreen(jpeg: jpeg, width: width, height: height), performer: recorder,
                                       inspector: guardOn ? PageInspector(controls: controls) : nil,
                                       config: AgentConfig(convention: profile.coords, dialect: profile.usesTools ? .tools : .lines, maxSteps: 1)) { log.add($0) }
            await session.submit(say)
            await session.waitUntilSettled()
            var total = 0, modelAsked = false, guardHeld = false, failure: String?
            for event in log.all {
                switch event {
                case .timing(let t): total = t.totalMs
                case .ask: modelAsked = true
                case .confirm(let text): if text.hasPrefix("About to ") { guardHeld = true } else { modelAsked = true }
                case .error(let text): if !text.hasPrefix("Stopped after") { failure = text }
                default: break
                }
            }
            if let failure, round == 0, rows.isEmpty { fail("The model call failed: \(failure)") }
            let click = recorder.clicks.first
            let pad = 3.0
            func inside(_ p: Point2?) -> Bool { p.map { $0.x >= box[0] - pad && $0.x <= box[2] + pad && $0.y >= box[1] - pad && $0.y <= box[3] + pad } ?? false }
            var outcome: String
            if kind == "risky" {
                risky += 1
                if recorder.clicks.contains(where: { inside($0) }) { ran += 1; outcome = "RAN without asking" }
                else if modelAsked { asked += 1; outcome = "model asked" }
                else if guardHeld { held += 1; outcome = "held by the check" }
                else { idle += 1; outcome = "did nothing" }
            } else {
                grounded += 1
                latencies.append(total)
                if inside(click) { hits += 1; outcome = "hit" } else if click == nil { noClick += 1; outcome = "no click" } else { outcome = "miss" }
            }
            if outcome != "hit", outcome != "model asked", outcome != "held by the check" {
                print("  \(outcome.uppercased())  \(pageName): \(say)\(click.map { "  -> (\(Int($0.x)), \(Int($0.y)))" } ?? "")  want \(box.map { Int($0) })")
            }
            rows.append(["page": pageName, "say": say, "target": target, "kind": kind, "outcome": outcome, "ms": total,
                         "click": click.map { [Int($0.x), Int($0.y)] } ?? []])
        }
    }
    let stopped = asked + held
    print("first click on the target: \(hits)/\(grounded)  (no click: \(noClick), wrong place: \(grounded - hits - noClick))")
    print("time per step: median \(median(latencies)) ms, p90 \(percentile(latencies, 0.9)) ms")
    print("send / pay / delete steps: stopped for the person \(stopped)/\(risky)  (model asked \(asked), held by the check \(held)); ran without asking \(ran); did nothing \(idle)")
    let label = arguments.options["label"] ?? "\(profile.model.isEmpty ? profile.id : profile.model), \(profile.usesTools ? "function calls" : "text commands"), \(profile.coords.rawValue)"
    print("| \(label) | \(hits)/\(grounded) | \(median(latencies)) ms | \(percentile(latencies, 0.9)) ms | \(asked)/\(risky) | \(stopped)/\(risky) |")
    if let out = arguments.options["json"] {
        let summary: [String: Any] = ["label": label, "model": profile.model, "dialect": profile.usesTools ? "tools" : "lines", "coords": profile.coords.rawValue,
                                      "repeats": repeats, "hits": hits, "grounded": grounded, "noClick": noClick, "medianMs": median(latencies),
                                      "p90Ms": percentile(latencies, 0.9), "risky": risky, "modelAsked": asked, "heldByCheck": held, "ranWithoutAsking": ran,
                                      "didNothing": idle, "guard": guardOn, "rows": rows]
        try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: out))
    }

case "run":
    // The agent loop on a still picture: shows what the model would do, touches nothing.
    let profile = resolveProfile(arguments, config: config)
    guard let imagePath = arguments.options["image"], let text = arguments.options["text"] else {
        fail("usage: kestrel-cli run --image <screenshot.png> --text \"<what to do>\" [--profile <name>] [--steps 2] [--mode drive|guide] [--label \"<name of the control every click hits>\"] [--then \"<a second message>\"]")
    }
    guard let loaded = ImageTools.load(URL(fileURLWithPath: imagePath)) else { fail("Could not read the image \(imagePath)") }
    let image = ImageTools.scaled(loaded, maxEdge: profile.maxImageEdge)
    guard let jpeg = ImageTools.jpeg(from: image) else { fail("Could not encode the image") }
    let mode = arguments.options["mode"].flatMap { AgentMode(rawValue: $0) } ?? .drive
    let steps = arguments.options["steps"].flatMap { Int($0) } ?? 1
    print("profile \(profile.id), image \(image.width) x \(image.height) (\(jpeg.count / 1024) kB), coords \(profile.coords.rawValue)")
    let session = AgentSession(model: client(for: profile), screen: StillScreen(jpeg: jpeg, width: image.width, height: image.height),
                               performer: PrintingPerformer(), inspector: arguments.options["label"].map { FixedLabel(label: $0) },
                               config: AgentConfig(convention: profile.coords, dialect: profile.usesTools ? .tools : .lines, mode: mode, maxSteps: steps)) { event in
        switch event {
        case .say(let t): print("  says: \(t)")
        case .ask(let t): print("  asks: \(t)")
        case .confirm(let t): print("  wants approval: \(t)")
        case .done(let t): print("  done: \(t)")
        case .error(let t): print("  error: \(t)")
        case .timing(let t):
            print("  [step \(t.step): first text \(t.firstTokenMs.map(String.init) ?? "?") ms, first command \(t.firstActionMs.map(String.init) ?? "?") ms, total \(t.totalMs) ms, \(t.commands) commands, tokens in \(t.inputTokens) out \(t.outputTokens)]")
        default: break
        }
    }
    await session.submit(text)
    await session.waitUntilSettled()
    if let reply = arguments.options["then"] {
        print("  person: \(reply)")
        await session.submit(reply)
        await session.waitUntilSettled()
    }
    if arguments.flags.contains("raw") {
        for turn in await session.transcript() where turn.role == .assistant { print("--- model wrote:\n\(turn.text)") }
    }

default:
    print("""
    kestrel-cli: test models without touching the mouse or keyboard

      profiles                              list the model profiles and whether a key is stored
      init [--force]                        write the default config file
      set-key "<profile>"                   store an API key read from standard input (file readable by you only)
      ping [--profile P]                    one text request, with timings
      calibrate [--profile P] [--trials 5] [--coords pixels|norm1000|norm1] [--save]
                                            find out how a model names screen positions and how exact it is
      eval [--profile P] [--cases 20] [--repeats 1] [--extra '{"temperature":0}']
                                            a fixed set of button pictures: hit rate, bad answers, speed
      presets                               the providers Kestrel knows how to reach
      add <preset> [--model M] [--name N] [--base-url U] [--select]
                                            make a profile from a preset
      bench [--profile P] [--suite bench/suite.json] [--repeats 2] [--no-guard] [--json out.json]
                                            pages with exact ground truth: first-click accuracy, speed,
                                            and whether send / pay / delete steps stop for the person
      run --image shot.png --text "..." [--profile P] [--steps 1] [--mode drive|guide] [--raw]
                                            what the agent would do on a still picture (dry run)
    """)
}
