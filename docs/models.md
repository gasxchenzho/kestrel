# Models

[← Back to the README](../README.md) · [中文](models.zh-CN.md)

Add a provider in **Settings → Add a provider…**, or from the terminal:

```bash
build/kestrel-cli presets
```

```bash
build/kestrel-cli add anthropic --model claude-opus-5-5 --select
```

| Preset | Reaches | Key |
|---|---|---|
| `codex` | Your ChatGPT plan, through the Codex CLI (`codex login`). Each step runs `codex exec` once, read-only, without your Codex config. | none |
| `anthropic` | Claude, Anthropic Messages API | `ANTHROPIC_API_KEY` |
| `openai` | OpenAI Chat Completions | `OPENAI_API_KEY` |
| `gemini` | Gemini's OpenAI-compatible endpoint | `GEMINI_API_KEY` |
| `openrouter` | OpenRouter | `OPENROUTER_API_KEY` |
| `qwen` | Qwen on Alibaba Cloud DashScope | `DASHSCOPE_API_KEY` |
| `deepseek` | DeepSeek (pick a model that reads images) | `DEEPSEEK_API_KEY` |
| `vllm` | A model you serve yourself with vLLM | optional |
| `ollama`, `lmstudio` | A model running on this Mac | none |
| `openai-compatible` | Any gateway that speaks the OpenAI chat format | optional |

A key comes from the environment variable above, or you store it once (it is read from standard input, never from the command line, and kept in a file only you can read):

```bash
pbpaste | build/kestrel-cli set-key "Claude (Anthropic): claude-opus-5-5"
```

Models differ in two habits, and each profile says which one its model has:

- **How it names a position**: pixels of the screenshot, 0 to 1000, or 0 to 1.
- **How it gives actions**: plain text, one command per line (`click 412 280`), which every model can write; or function calls to one `computer_use` tool, which models trained for screen control do far better with (see the benchmark).

Kestrel guesses both from the model name. Measure instead of trusting the guess:

```bash
build/kestrel-cli calibrate --profile "<profile>"
```
