# 模型

[← 回到说明](../README.zh-CN.md) · [English](models.md)

在 **Settings → Add a provider…** 里添加，或者用命令行：

```bash
build/kestrel-cli presets
```

```bash
build/kestrel-cli add anthropic --model claude-opus-5-5 --select
```

| 预设 | 连到哪里 | Key |
|---|---|---|
| `codex` | 你的 ChatGPT 套餐，通过 Codex 命令行（`codex login`）。每一步运行一次 `codex exec`，只读，不加载你的 Codex 配置。 | 不需要 |
| `anthropic` | Claude（Anthropic Messages API） | `ANTHROPIC_API_KEY` |
| `openai` | OpenAI Chat Completions | `OPENAI_API_KEY` |
| `gemini` | Gemini 的 OpenAI 兼容接口 | `GEMINI_API_KEY` |
| `openrouter` | OpenRouter | `OPENROUTER_API_KEY` |
| `qwen` | 阿里云百炼（DashScope）上的通义千问 | `DASHSCOPE_API_KEY` |
| `deepseek` | DeepSeek（要选能看图的模型） | `DEEPSEEK_API_KEY` |
| `vllm` | 你自己用 vLLM 部署的模型 | 可选 |
| `ollama`、`lmstudio` | 跑在这台 Mac 上的模型 | 不需要 |
| `openai-compatible` | 任何 OpenAI 格式的网关 | 可选 |

Key 可以放在上面的环境变量里，或者存一次（从标准输入读，不会出现在命令行里，存在只有你能读的文件中）：

```bash
pbpaste | build/kestrel-cli set-key "Claude (Anthropic): claude-opus-5-5"
```

不同模型有两个习惯不一样，每个配置都要写明：

- **怎么说位置**：截图的像素、0 到 1000、还是 0 到 1。
- **怎么给动作**：纯文本一行一条指令（`click 412 280`），任何模型都会；或者对一个 `computer_use` 工具做函数调用，受过界面操作训练的模型用这种方式好得多（见基准测试）。

Kestrel 会按模型名字猜，但最好量一下：

```bash
build/kestrel-cli calibrate --profile "<配置名>"
```
