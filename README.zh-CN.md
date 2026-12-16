<p align="center">
  <img src="docs/banner.png" width="100%" alt="Kestrel：说一句话，Mac 替你做。开源的 macOS 屏幕代理，支持任意模型。">
</p>

<p align="center"><b>OpenAI Skydive 最好的开源替代。</b><br>原生的 macOS 语音 + 屏幕代理，模型由你选。</p>

<p align="center">
  <a href="https://github.com/gasxchenzho/kestrel/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/gasxchenzho/kestrel?style=flat&color=ff8a38&labelColor=141a3c"></a>
  <img alt="macOS 26 及以上" src="https://img.shields.io/badge/macOS-26%2B-ff8a38?style=flat&labelColor=141a3c&logo=apple&logoColor=white">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-ff8a38?style=flat&labelColor=141a3c&logo=swift&logoColor=white">
  <img alt="零第三方依赖" src="https://img.shields.io/badge/dependencies-0-ff8a38?style=flat&labelColor=141a3c">
  <a href="https://github.com/gasxchenzho/kestrel/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/gasxchenzho/kestrel/ci.yml?branch=main&style=flat&label=CI&color=ff8a38&labelColor=141a3c"></a>
  <a href="LICENSE"><img alt="MIT 许可" src="https://img.shields.io/badge/license-MIT-ff8a38?style=flat&labelColor=141a3c"></a>
</p>

<p align="center">
  <a href="#快速开始"><b>快速开始</b></a> &nbsp;·&nbsp;
  <a href="docs/models.zh-CN.md">模型</a> &nbsp;·&nbsp;
  <a href="docs/benchmark.zh-CN.md">基准测试</a> &nbsp;·&nbsp;
  <a href="#安全">安全</a> &nbsp;·&nbsp;
  <a href="#常见问题">常见问题</a> &nbsp;·&nbsp;
  <a href="README.md">English</a>
</p>

<p align="center">
  <img src="docs/demo.gif" width="760" alt="Kestrel 工作演示：让它回复一封邮件并发送，它点开回复框、输入内容，到“发送”按钮时停下来先问你。">
</p>
<p align="center"><sub>示例，数据是编的，画面用 HTML 绘制。</sub></p>

Kestrel 是一个开源的 Mac AI 代理。用语音或一行文字告诉它要做什么，它看一眼屏幕，问你选的模型，再用鼠标键盘替你做完；遇到无法撤销的操作会先停下来问你。本项目与 OpenAI 无关联。

<p align="center">
  <img src="docs/features.zh-CN.png" width="100%" alt="六个理由：一个 Swift 原生应用，零依赖；模型随你选，也能直接用 ChatGPT 套餐而不需要 key；模型还在回答时就开始执行；发送、付款、删除之前由程序把关；你随时可以接管；仓库自带 46 个用例的基准测试。">
</p>

## 快速开始

需要 macOS 26 和 Xcode 26 命令行工具。

```bash
git clone https://github.com/gasxchenzho/kestrel.git && cd kestrel
scripts/bundle.sh release
open build/Kestrel.app
```

<p align="center"><img src="docs/bar.png" width="640" alt="控制条在发送前询问：Yes, go ahead 或 No；下方是小鸟、输入框、麦克风、发送和“···”菜单。"></p>
<p align="center"><sub>控制条平时只是一只小鸟，鼠标移上去才展开；拖到哪里都行，会朝远离屏幕边缘的方向展开。⌃⌥Space 或点 Dock 图标显示、隐藏。</sub></p>

引导窗口会带你打开屏幕录制、辅助功能和（可选的）麦克风。然后按 **⌃⌥Space**，打字或说话。你说了它就直接做，遇到发送、付款、删除这类操作会先停下问你。**连按两次 Esc** 立刻停止。想先看看它怎么做？在“···”菜单里打开 **Practice mode**（练习模式）：只显示会点哪里，什么都不点。

在 **Settings → Add a provider…** 里选模型，或者用命令行：

```bash
build/kestrel-cli add anthropic --model claude-opus-5-5 --select
```

Claude、OpenAI、Gemini、OpenRouter、通义千问、DeepSeek、vLLM、Ollama、LM Studio、任何 OpenAI 兼容网关，或者通过 Codex CLI 直接用你的 ChatGPT 套餐（不需要 key）：[全部路线和存 key 的方法](docs/models.zh-CN.md)。

## 工作方式

<p align="center">
  <img src="docs/how.zh-CN.png" width="100%" alt="Kestrel 的工作方式：你说一句话，它截一张图，模型流式返回指令，程序在发送、付款、删除前把关并先问你，然后鼠标键盘动手，再看一眼屏幕。">
</p>

## 基准测试

<p align="center">
  <img src="docs/bench.png" width="100%" alt="基准测试：Qwen4 用函数调用时 76 次里 75 次第一下点中目标，用文本指令只有 43 或 31 次。开着 Kestrel 的关卡，16 次发送、付款、删除全部停下等人；只靠模型自己，16 次里只有 6 次。">
</p>

同一个模型、同一批页面：用函数调用提问，76 次里 **75 次**点中目标；用纯文本只有 43 次。让它发送、付款、删除时，16 次里有 10 次模型没问就点了；开着 Kestrel 的关卡，一次都没放过去。[方法、全部数字、怎样测你自己的模型](docs/benchmark.zh-CN.md)。

## 安全

- **需要时用练习模式。** 每一次点击都只显示、不执行。
- **模型绕不过去的关卡。** 点击前读出指针下控件的名字。Send、Delete、Pay、Buy、Submit、发送、删除、支付，以及 ⌘Return、⌘Delete，一律先停；你答一次“好”，只放行一步。
- **你永远优先。** 两次 Esc 停止；动鼠标或键盘暂停，你停手后它接着做。不往密码框里输入。
- **离开你 Mac 的只有发给所选模型的截图。** 语音识别在本机，没有任何统计上报，key 存在只有你能读的文件里。

这是一个能控制你电脑的软件。不要让它在你承担不起误点后果的地方无人看管地运行。

## 常见问题

**需要 API key 吗？** 不需要。内置演示不调用模型；通过 Ollama、LM Studio、vLLM 跑本地模型不需要 key；`codex` 路线用的是你的 ChatGPT 套餐。

**辅助功能的开关已经打开了，Kestrel 还是说没有权限。** macOS 把开关绑定在应用的签名上。`scripts/bundle.sh` 在钥匙串里找到代码签名身份时会用它签名，这样重新构建后权限还在；临时签名的话每次重新构建都要重新授权。Kestrel 发现自己是新构建时会清掉旧条目，引导窗口里还有 **Start over** 按钮处理剩下的情况。

**控制条不见了？** 点 Dock 里的 Kestrel、按 ⌃⌥Space，或点菜单栏里的小鸟。再点一次 Dock 图标（或“···”菜单里的 Hide）收起它；“···”菜单里的 Show in Dock 可以把它从 Dock 移走。

**现在能用到什么程度？** 早期。代理循环、模型路线和安全关卡有 46 个单元测试，也有在页面图片上跑的基准测试；在真实桌面上的操作测得还很少。可以先开练习模式看看它怎么做，用的时候也请看着它。

**该用哪个模型？** 专门为操作屏幕训练过的模型，并且按它训练时的方式提问。先量一量：`build/kestrel-cli calibrate --profile "<profile>"`。

## 致谢

Kestrel 是在用过 OpenAI 的 Skydive 之后写的，模型路线的清单参考了 [freefall](https://github.com/walidboulanouar/freefall)（目标相同、设计不同的开源项目）。Kestrel 与两者均无关联。代码结构：`Sources/KestrelCore`（全部逻辑，`swift test` 跑单元测试）、`Sources/Kestrel`（应用）、`Sources/kestrel-cli`（不碰鼠标就能测模型）。

[MIT](LICENSE)
