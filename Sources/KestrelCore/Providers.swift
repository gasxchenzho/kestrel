import Foundation

/// A ready-made way of reaching one provider. `kestrel-cli add <id>` and the Settings
/// window turn a preset into a profile.
public struct ProviderPreset: Sendable {
    public var id: String
    public var title: String
    public var format: WireFormat
    public var baseURL: String
    /// The model used when none is given; empty when the person has to name one.
    public var model: String
    /// An example of what a model name looks like for this provider.
    public var modelExample: String
    public var keyEnv: [String]
    public var keyOptional: Bool
    public var note: String
    public var extraBodyJSON: String?
}

public enum Presets {
    public static let all: [ProviderPreset] = [
        ProviderPreset(id: "codex", title: "ChatGPT plan (Codex CLI)", format: .codex, baseURL: "", model: "", modelExample: "leave empty for the plan's default",
                       keyEnv: [], keyOptional: true,
                       note: "No API key: runs the Codex command-line tool you are signed in to (`codex login`). A few seconds per step."),
        ProviderPreset(id: "anthropic", title: "Claude (Anthropic)", format: .anthropic, baseURL: "https://api.anthropic.com", model: "claude-opus-5-5",
                       modelExample: "claude-opus-5-5, claude-sonnet-5-5, claude-haiku-5-5", keyEnv: ["ANTHROPIC_API_KEY"], keyOptional: false,
                       note: "Anthropic Messages API."),
        ProviderPreset(id: "openai", title: "OpenAI", format: .openai, baseURL: "https://api.openai.com/v1", model: "", modelExample: "a vision model your key can use",
                       keyEnv: ["OPENAI_API_KEY"], keyOptional: false, note: "Chat Completions API.",
                       extraBodyJSON: #"{"max_tokens":null,"max_completion_tokens":2048}"#),
        ProviderPreset(id: "gemini", title: "Google Gemini", format: .openai, baseURL: "https://generativelanguage.googleapis.com/v1beta/openai", model: "",
                       modelExample: "a Gemini model id", keyEnv: ["GEMINI_API_KEY", "GOOGLE_API_KEY"], keyOptional: false,
                       note: "Gemini through its OpenAI-compatible endpoint."),
        ProviderPreset(id: "openrouter", title: "OpenRouter", format: .openai, baseURL: "https://openrouter.ai/api/v1", model: "", modelExample: "vendor/model",
                       keyEnv: ["OPENROUTER_API_KEY"], keyOptional: false, note: "One key for most hosted models."),
        ProviderPreset(id: "qwen", title: "Qwen (DashScope)", format: .openai, baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "",
                       modelExample: "a Qwen vision model id", keyEnv: ["DASHSCOPE_API_KEY"], keyOptional: false,
                       note: "Alibaba Cloud's OpenAI-compatible endpoint (outside China: dashscope-intl.aliyuncs.com)."),
        ProviderPreset(id: "deepseek", title: "DeepSeek", format: .openai, baseURL: "https://api.deepseek.com", model: "", modelExample: "a model that reads images",
                       keyEnv: ["DEEPSEEK_API_KEY"], keyOptional: false, note: "Pick a model that accepts images."),
        ProviderPreset(id: "vllm", title: "vLLM (your own server)", format: .openai, baseURL: "http://localhost:8000/v1", model: "", modelExample: "the served model name",
                       keyEnv: ["VLLM_API_KEY"], keyOptional: true, note: "Any model you serve yourself; nothing leaves your network."),
        ProviderPreset(id: "ollama", title: "Ollama", format: .openai, baseURL: "http://localhost:11434/v1", model: "", modelExample: "a vision model you pulled",
                       keyEnv: [], keyOptional: true, note: "Runs on this Mac; no key."),
        ProviderPreset(id: "lmstudio", title: "LM Studio", format: .openai, baseURL: "http://localhost:1234/v1", model: "", modelExample: "the loaded model",
                       keyEnv: [], keyOptional: true, note: "Runs on this Mac; no key."),
        ProviderPreset(id: "openai-compatible", title: "Any OpenAI-compatible server", format: .openai, baseURL: "http://localhost:8000/v1", model: "",
                       modelExample: "the model name", keyEnv: ["OPENAI_COMPATIBLE_API_KEY"], keyOptional: true, note: "A gateway or proxy that speaks the OpenAI chat format."),
    ]

    public static func find(_ id: String) -> ProviderPreset? { all.first { $0.id == id.lowercased() } }

    /// How a model family is known to write positions and actions. Only Qwen4 was measured
    /// with Kestrel (see bench/RESULTS.md); run `kestrel-cli calibrate` on anything else.
    public static func habits(ofModel model: String) -> (coords: CoordConvention, dialect: Dialect) {
        let name = model.lowercased()
        if name.contains("qwen") { return (.norm1000, .tools) }
        if name.contains("gemini") { return (.norm1000, .lines) }
        return (.pixels, .lines)
    }

    public static func profile(from preset: ProviderPreset, model: String? = nil, name: String? = nil, baseURL: String? = nil) -> ProviderProfile {
        let chosen = (model?.isEmpty == false ? model! : preset.model)
        let habits = habits(ofModel: chosen)
        var profile = ProviderProfile(id: name ?? (chosen.isEmpty ? preset.title : "\(preset.title): \(chosen)"),
                                      format: preset.format, baseURL: baseURL ?? preset.baseURL, model: chosen,
                                      coords: habits.coords, dialect: habits.dialect, maxImageEdge: 1280, maxTokens: 2048,
                                      extraBodyJSON: preset.extraBodyJSON, keyEnv: preset.keyEnv.isEmpty ? nil : preset.keyEnv,
                                      keyOptional: preset.keyOptional ? true : nil)
        if preset.id == "anthropic" {
            profile.maxTokens = 4096
            profile.effort = "low"
            profile.apiVersion = "2026-10-21"
            profile.extraHeaders = ["anthropic-beta": "server-side-fallback-2026-07-01"]
            profile.extraBodyJSON = #"{"fallbacks":"default"}"#
        }
        if preset.id == "codex" { profile.maxImageEdge = 1280 }
        return profile
    }
}

public enum ModelClients {
    /// The client for a profile, with its key looked up: a stored key first, then the
    /// provider's environment variable.
    public static func make(for profile: ProviderProfile) throws -> ModelClient {
        if profile.format == .codex { return try CodexCLIClient(profile: profile) }
        if let key = KeyStore.read(profile: profile.id), !key.isEmpty { return HTTPModelClient(profile: profile, apiKey: key) }
        for name in profile.keyEnv ?? [] {
            if let key = ProcessInfo.processInfo.environment[name], !key.isEmpty { return HTTPModelClient(profile: profile, apiKey: key) }
        }
        if profile.keyOptional == true { return HTTPModelClient(profile: profile, apiKey: "") }
        throw ModelError.missingKey(profile.id)
    }

    /// "stored", "from OPENAI_API_KEY", "not needed" or "missing". Never the key itself.
    public static func keyStatus(for profile: ProviderProfile) -> String {
        if profile.format == .codex { return "not needed (ChatGPT sign-in)" }
        if KeyStore.has(profile: profile.id) { return "key stored" }
        if let name = (profile.keyEnv ?? []).first(where: { !(ProcessInfo.processInfo.environment[$0] ?? "").isEmpty }) { return "key from \(name)" }
        return profile.keyOptional == true ? "no key needed" : "no key"
    }
}
