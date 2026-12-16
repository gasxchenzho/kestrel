import Foundation

/// Tells what a command is aimed at: the name of the button under a click, or of the
/// button the Return key would press. Nil when it cannot tell.
public protocol TargetInspector: Sendable {
    func targetLabel(of action: Action, frame: FrameInfo, convention: CoordConvention) async -> String?
}

/// A check that does not depend on the model: a click on a control whose name says it sends,
/// pays or deletes is held until the person agrees. Models are told to ask first, but they
/// do not always do it.
public enum RiskGuard {
    static let words = [
        "send", "post", "publish", "submit", "tweet", "deploy", "merge",
        "delete", "remove", "erase", "wipe", "discard", "format", "empty trash", "empty bin", "don't save", "deactivate",
        "pay", "buy", "purchase", "order", "place order", "checkout", "check out", "transfer", "withdraw", "donate",
        "subscribe", "unsubscribe", "confirm",
    ]
    static let fragments = [
        "发送", "发出", "发布", "发表", "提交", "部署", "合并",
        "删除", "移除", "清空", "抹掉", "丢弃", "不保存", "格式化", "注销",
        "支付", "付款", "购买", "下单", "结算", "转账", "提现", "捐",
        "订阅", "退订", "确认",
    ]

    /// The word that makes this control name look like a step that cannot be undone, if any.
    public static func riskyWord(in label: String) -> String? {
        let lowered = label.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if let fragment = fragments.first(where: { lowered.contains($0) }) { return fragment }
        // Whole words only: "Sent" and "Sender" are not "send".
        let tokens = lowered.split(whereSeparator: { !($0.isLetter || $0 == "'") }).map(String.init)
        let padded = " " + tokens.joined(separator: " ") + " "
        return words.first { padded.contains(" " + $0 + " ") }
    }

    /// Shortcuts that send or delete in common apps, whatever has the keyboard.
    static let riskyCombos: Set<String> = [
        "cmd+return", "cmd+enter", "ctrl+return", "ctrl+enter", "cmd+shift+d",
        "cmd+delete", "cmd+shift+delete", "cmd+opt+delete", "cmd+opt+shift+delete",
    ]

    /// What to tell the person when a keyboard command by itself can send or delete; nil when it cannot.
    public static func keyboardRisk(_ action: Action) -> String? {
        switch action {
        case .key(let combo):
            let parts = combo.lowercased().split(separator: "+").map(String.init)
            guard let key = parts.last else { return nil }
            let normalized = (parts.dropLast().sorted { order($0) < order($1) } + [key]).joined(separator: "+")
            return riskyCombos.contains(normalized) ? "press \(combo), which can send or delete" : nil
        case .type(let text):
            // A line break in typed text presses Return, which sends in chat and mail apps.
            let body = text.trimmingCharacters(in: .whitespaces)
            return body.contains("\n") || body.contains("\r") ? "type text with a line break, which presses Return and can send it" : nil
        default:
            return nil
        }
    }

    private static func order(_ modifier: String) -> Int {
        ["cmd": 0, "ctrl": 1, "opt": 2, "shift": 3, "fn": 4][modifier] ?? 9
    }

    /// Whether a short reply from the person is a plain yes.
    public static func isAgreement(_ reply: String) -> Bool {
        let text = reply.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 40 else { return false }
        let tokens = text.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'") }).map(String.init)
        let refusals: Set<String> = ["no", "not", "don't", "dont", "stop", "wait", "cancel", "never", "nope"]
        if tokens.contains(where: refusals.contains) { return false }
        if ["不", "别", "否", "等", "停", "取消"].contains(where: text.contains) { return false }
        let agreements: Set<String> = ["yes", "y", "yeah", "yep", "ok", "okay", "sure", "confirm", "confirmed", "approved", "proceed", "continue"]
        if let first = tokens.first, agreements.contains(first) { return true }
        if text.hasPrefix("go ahead") || text.hasPrefix("do it") || text.hasPrefix("please do") { return true }
        return ["好", "是", "可以", "行", "确认", "确定", "嗯", "对", "同意", "没问题", "继续", "发吧", "删吧", "付吧"].contains(where: text.hasPrefix)
    }
}
