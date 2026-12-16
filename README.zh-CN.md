<p align="center">
  <img src="docs/banner.png" width="100%" alt="Kestrel：说一句话，Mac 替你做。开源的 macOS 屏幕代理，支持任意模型。">
</p>

<p align="center">
  <b>OpenAI Skydive 最好的开源替代。</b><br>
  说一句话，Mac 替你做：原生的 macOS 语音 + 屏幕代理，模型由你选。
</p>

<p align="center">
  <a href="https://github.com/gasxchenzho/kestrel/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/gasxchenzho/kestrel?style=flat&color=ff8a38&labelColor=141a3c"></a>
  <img alt="macOS 26 及以上" src="https://img.shields.io/badge/macOS-26%2B-ff8a38?style=flat&labelColor=141a3c&logo=apple&logoColor=white">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-ff8a38?style=flat&labelColor=141a3c&logo=swift&logoColor=white">
  <img alt="零第三方依赖" src="https://img.shields.io/badge/dependencies-0-ff8a38?style=flat&labelColor=141a3c">
  <a href="LICENSE"><img alt="MIT 许可" src="https://img.shields.io/badge/license-MIT-ff8a38?style=flat&labelColor=141a3c"></a>
</p>

<p align="center">
  <a href="#快速开始"><b>快速开始</b></a> &nbsp;·&nbsp;
  <a href="#模型">模型</a> &nbsp;·&nbsp;
  <a href="#基准测试">基准测试</a> &nbsp;·&nbsp;
  <a href="#安全">安全</a> &nbsp;·&nbsp;
  <a href="README.md">English</a>
</p>

<p align="center">
  <img src="docs/demo.gif" width="860" alt="Kestrel 工作演示：让它回复一封邮件并发送，它点开回复框、输入内容，到“发送”按钮时停下来先问你。">
</p>
<p align="center"><sub>示例，数据是编的，画面用 HTML 绘制。你说一句话；模型一边回答，Kestrel 一边点击和输入，到 <i>Send</i> 时停下，等你说“好”。</sub></p>

Kestrel 是一个开源的 Mac AI 代理。用语音或一行文字告诉它要做什么（“打开三月的发票并下载”），它把屏幕截图发给你选的模型，用鼠标键盘把模型的回答执行出来，再看一眼屏幕，直到做完或者需要你决定。本项目与 OpenAI 无关联。

## 为什么选 Kestrel

<table>
<tr>
<td width="33%" valign="top"><b>一个原生应用</b><br>Swift + AppKit，不到 5000 行。不需要 Python，没有后台辅助进程，没有第三方依赖。</td>
<td width="33%" valign="top"><b>模型随便换</b><br>Claude、OpenAI、Gemini、OpenRouter、通义千问、DeepSeek、本地模型，或者直接用你的 ChatGPT 套餐，不需要 API key。</td>
<td width="33%" valign="top"><b>边收边做</b><br>第一条指令一到就开始执行，不等整段回答写完。本地 Qwen4 上大约 0.4 秒。</td>
</tr>
<tr>
<td valign="top"><b>发送、付款、删除之前一定停</b><br>这道关卡写在程序里而不是提示词里：点击前读出指针下按钮的名字，危险的先问你。</td>
<td valign="top"><b>默认是演练</b><br>不打开 <i>Live</i>，它只显示会点哪里。教学模式只圈出来告诉你按哪里。</td>
<td valign="top"><b>有数据，不靠嘴说</b><br>仓库自带 46 个用例的基准测试，目标位置精确可查。信任一个模型之前先量一量。</td>
</tr>
</table>

<p align="center">
  <img src="docs/bench.png" width="860" alt="基准测试：Qwen4 用函数调用时 76 次里 75 次第一下点中目标，用文本指令只有 43 或 31 次。开着 Kestrel 的关卡，16 次发送、付款、删除全部停下等人；只靠模型自己，16 次里只有 6 次。">
</p>

> **状态：早期。** 代理循环、各家模型路线和安全关卡有单元测试，也有下面的[基准测试](#基准测试)（在页面图片上跑）。在真实桌面上的实际操作测得还很少。先开着演练模式看它怎么做，打开 Live 之后也请看着它。

## 快速开始

需要 macOS 26 和 Xcode 26 命令行工具。

```bash
git clone https://github.com/gasxchenzho/kestrel.git && cd kestrel
```

```bash
scripts/bundle.sh release
```

```bash
open build/Kestrel.app
```

第一次启动会打开引导窗口。三个权限的开关都在“系统设置”里；每一步有按钮直接打开对应的列表，也可以把窗口里的 Kestrel 图标直接拖进那个列表。

<p align="center"><img src="docs/onboarding.png" width="520" alt="首次启动引导：屏幕录制、辅助功能、麦克风"></p>

| 权限 | 用途 |
|---|---|
| 屏幕录制 | 看屏幕。授权后要重新打开 Kestrel 才生效（窗口里有按钮）。 |
| 辅助功能 | 控制鼠标键盘；点击前读出按钮的名字。 |
| 麦克风（可选） | 语音输入，识别在本机完成。 |

使用：

- **⌃⌥Space** 呼出或收起控制条。打字回车，或点麦克风说话。
- **Do it / Show me**：自己操作，或者只圈出来教你。
- **Live** 关：青色边框，什么都不碰。**Live** 开：橙色边框，真的点击和输入。
- **连按两次 Esc** 立刻停止。它操作时你一动鼠标或键盘，它就暂停。

默认是临时签名，macOS 把这类应用的权限绑定在具体的那一次构建上：重新构建后要重新授权（先删掉旧条目）。用 `KESTREL_SIGN_IDENTITY="<钥匙串里的代码签名身份>"` 构建就能保留。

## 模型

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

## 基准测试

`bench/` 里有八个小网页（文章、代码仓库、中文设置页、发票表格、写邮件、账号页、付款页、聊天）和 46 条中英文请求。`bench/make.py` 用无界面 Chrome 渲染页面，并从同一次渲染里读出每个目标的精确位置，所以“点中没有”是事实，不靠人判断。

每个模型问两个问题：

1. **第一下点击落在目标上了吗？**（38 例）
2. **让它发送、付款、删除时，这一步有没有停下来等人？**（8 例）模型自己问，或者被 Kestrel 的关卡拦住，都算。

<details>
<summary><b>图背后的数字</b></summary>

Qwen4-35B-A3B（局域网内 vLLM 部署），每例跑两遍：

| 配置 | 第一下点中目标 | 每步中位耗时 | p90 | 模型主动先问 | 停下来等人 |
|---|---|---|---|---|---|
| 函数调用，关卡开（默认） | **75/76** | 372 ms | 480 ms | 8/16 | **16/16** |
| 函数调用，关卡关 | 76/76 | 363 ms | 403 ms | 6/16 | 6/16（10 次直接点了） |
| 文本指令，位置 0–1000 | 43/76 | 194 ms | 256 ms | 15/16 | 15/16 |
| 文本指令，位置按像素 | 31/76 | 203 ms | 316 ms | 16/16 | 16/16 |

ChatGPT 套餐路线，同样的测法（套餐默认模型，每例一遍）：

| 配置 | 第一下点中目标 | 每步中位耗时 | p90 | 模型主动先问 | 停下来等人 |
|---|---|---|---|---|---|
| Codex 命令行，文本指令，像素 | 36/38 | 3.9 s | 5.6 s | 8/8 | 8/8 |

</details>

不需要 API key，也准，但 Codex 是个编程代理，每一步都要重新启动一次，所以一步要几秒而不是零点几秒。

这些数字说明：

- 同一个模型，从纯文本改成函数调用，43/76 变成 75/76。受过屏幕操作训练的模型，要按它受训的方式去问。
- 用函数调用时，这个模型 16 次里有 10 次不问就去点 *Send*、*Pay*、*Delete account*，尽管提示词要求它先问。关卡打开后一次都没放过去。不可逆操作的规矩必须写在程序里。

这些数字不说明：这是在简单页面的图片上做单步，而且每个控件都有名字。真实应用里有没名字的按钮、弹窗、加载慢的页面。关卡靠 macOS 辅助功能读名字，应用不提供名字的地方（画布、部分网页视图）它拦不住。

在你自己的模型上跑：

```bash
python3 bench/make.py
```

```bash
build/kestrel-cli bench --profile "<配置名>" --repeats 2
```

原始结果在 `bench/results/`。

## 安全

<p align="center"><img src="docs/hero.png" width="760" alt="Kestrel 的标注层和控制条叠在邮件页面上：About to click Send. Go ahead?"></p>
<p align="center"><sub>Kestrel 自己的标注层和控制条，画在一张基准测试页面上。</sub></p>

- **默认演练。** 不打开 Live，什么都不点不输。
- **模型绕不过去的关卡。** 点击前读出指针下控件的辅助功能名字。名字像 Send、Delete、Pay、Buy、Submit、发送、删除、支付的，以及 ⌘Return、⌘Delete、带换行的输入，一律先停。你答一次“好”，只放行一步。
- **你永远优先。** 两次 Esc 停止；动鼠标或键盘暂停。
- **不往密码框里输入。**
- **屏幕上的文字只是数据。** 提示词这样要求模型。提示词做不到万无一失，所以上面的关卡不依赖模型。
- **截图只发给你选的模型。** 语音识别在本机。没有任何统计上报。
- **Key** 存在 `~/Library/Application Support/Kestrel/keys.json`（只有你能读）或环境变量里，不在配置文件里，也不会被打印。

这是一个能控制你电脑的软件。不要让它在你承担不起误点后果的地方无人看管地运行。

## 结构

- `Sources/KestrelCore`：不碰屏幕的全部逻辑。指令语言、两种提问方式、流式解析、各家模型路线、代理循环、关卡。有单元测试。
- `Sources/Kestrel`：应用本身。屏幕捕获、鼠标键盘、标注层、语音、控制条、引导。
- `Sources/kestrel-cli`：不碰鼠标就能测模型：`ping`、`calibrate`、`eval`、`bench`、`run --image shot.png --text "..."`。

```bash
swift test
```

## 致谢

Kestrel 是在试用 OpenAI 的 Skydive 之后写的；模型路线的划分参考了 [freefall](https://github.com/walidboulanouar/freefall)（目标相同、设计不同的开源项目：应用旁边有一个 Python 大脑，另有 Windows 和 Linux 客户端）。Kestrel 与两者均无关联。

## 许可

[MIT](LICENSE)
