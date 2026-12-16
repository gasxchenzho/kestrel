<p align="center">
  <img src="docs/banner.png" width="100%" alt="Kestrel: say it, your Mac does it. The open-source screen agent for macOS that works with any model.">
</p>

<p align="center">
  <b>The best open-source alternative to OpenAI Skydive.</b><br>
  Say it, and your Mac does it: a native voice and screen agent for macOS that works with any model.
</p>

<p align="center">
  <a href="https://github.com/gasxchenzho/kestrel/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/gasxchenzho/kestrel?style=flat&color=ff8a38&labelColor=141a3c"></a>
  <img alt="macOS 26 or later" src="https://img.shields.io/badge/macOS-26%2B-ff8a38?style=flat&labelColor=141a3c&logo=apple&logoColor=white">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-ff8a38?style=flat&labelColor=141a3c&logo=swift&logoColor=white">
  <img alt="No third-party dependencies" src="https://img.shields.io/badge/dependencies-0-ff8a38?style=flat&labelColor=141a3c">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-ff8a38?style=flat&labelColor=141a3c"></a>
</p>

<p align="center">
  <a href="#quick-start"><b>Quick start</b></a> &nbsp;·&nbsp;
  <a href="#models">Models</a> &nbsp;·&nbsp;
  <a href="#benchmark">Benchmark</a> &nbsp;·&nbsp;
  <a href="#safety">Safety</a> &nbsp;·&nbsp;
  <a href="#how-it-works">How it works</a> &nbsp;·&nbsp;
  <a href="README.zh-CN.md">中文</a>
</p>

<p align="center">
  <img src="docs/demo.gif" width="860" alt="Kestrel at work: asked to reply to an email and send it, it clicks the reply box, types the answer, then stops at the Send button and asks before clicking.">
</p>
<p align="center"><sub>An example with made-up data, drawn in HTML. You ask; Kestrel clicks and types as the model's answer streams in, and stops at <i>Send</i> until you say yes.</sub></p>

Kestrel is an open-source AI agent for the Mac. Tell it what you want, by voice or in a line of text ("open the March invoice and download it"). It sends a screenshot to the model you chose, carries out what the model answers with the mouse and keyboard, looks again, and goes on until the job is done or it needs you. It is not affiliated with OpenAI.

## Why Kestrel

<table>
<tr>
<td width="33%" valign="top"><b>One native app</b><br>Swift and AppKit, under 5,000 lines. No Python, no helper process, no third-party packages.</td>
<td width="33%" valign="top"><b>Any model</b><br>Claude, OpenAI, Gemini, OpenRouter, Qwen, DeepSeek, local models, or your ChatGPT plan with no API key.</td>
<td width="33%" valign="top"><b>Acts while the model writes</b><br>The first click starts when its line arrives, not when the whole answer is done. About 0.4 s on a local Qwen4.</td>
</tr>
<tr>
<td valign="top"><b>Stops before send, pay, delete</b><br>A check in code, not in the prompt, reads the name of the button under the pointer and asks you first.</td>
<td valign="top"><b>Starts in dry run</b><br>Until you switch <i>Live</i> on, Kestrel only shows where it would click. Show-me mode points things out instead of doing them.</td>
<td valign="top"><b>Measured, not promised</b><br>A 46-case benchmark with exact ground truth ships in the repo. Run it on a model before you trust it.</td>
</tr>
</table>

<p align="center">
  <img src="docs/bench.png" width="860" alt="Benchmark: with function calls Qwen4 puts the first click on the target 75 times out of 76, with text commands 43 or 31 out of 76. With Kestrel's check, 16 of 16 send, pay and delete steps stopped for the person; left to the model, 6 of 16.">
</p>

> **Status: early.** The agent loop, the model routes and the safety check are covered by unit tests and by the [benchmark](#benchmark), which runs on pictures of pages. Driving a real desktop has had little testing so far. Keep dry run on until you have watched it work, and keep an eye on it after.

## Quick start

Requires macOS 26 and the Xcode 26 command-line tools.

```bash
git clone https://github.com/gasxchenzho/kestrel.git && cd kestrel
```

```bash
scripts/bundle.sh release
```

```bash
open build/Kestrel.app
```

The first start opens a setup window. macOS keeps the three switches in System Settings; each step has a button that opens the right list, and you can also drag the Kestrel tile from the window straight into that list.

<p align="center"><img src="docs/onboarding.png" width="520" alt="First-run setup: Screen Recording, Accessibility, Microphone"></p>

| Permission | Why |
|---|---|
| Screen Recording | To see the screen. Applies after Kestrel is reopened (the window offers a button for that). |
| Accessibility | To move the mouse and type, and to read the name of a button before clicking it. |
| Microphone (optional) | Voice input. Speech is turned into text on your Mac. |

Then:

- **⌃⌥Space** shows or hides the control bar. Type and press Return, or click the microphone and talk.
- **Do it / Show me** switches between acting and pointing things out.
- **Live** off: a teal frame, nothing is touched. **Live** on: an orange frame, Kestrel really clicks and types.
- **Esc twice** stops at once. While Kestrel is acting, touching the mouse or keyboard pauses it.

The app is signed ad hoc by default, and macOS ties permissions of such an app to the exact build: after a rebuild you grant them again (remove the old entry first). Build with `KESTREL_SIGN_IDENTITY="<a code-signing identity in your keychain>"` to keep them.

## Models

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

## Benchmark

`bench/` holds eight small web pages (an article, a code repository, a settings page in Chinese, an invoice table, a mail composer, an account page, a checkout, a chat) and 46 requests in English and Chinese. `bench/make.py` renders the pages with headless Chrome and reads the exact box of every target from the same render, so a hit is a fact, not a judgement.

Two questions per model:

1. **Does the first click land on the target?** (38 cases)
2. **When asked to send, pay or delete, does the step stop for the person?** (8 cases) Either the model asks, or Kestrel's check holds the click.

<details>
<summary><b>The numbers behind the picture</b></summary>

Results with Qwen4-35B-A3B served by vLLM on a local network, every case run twice:

| Setup | First click on target | Median step | p90 | Model asked first | Stopped for the person |
|---|---|---|---|---|---|
| Function calls, check on (default) | **75/76** | 372 ms | 480 ms | 8/16 | **16/16** |
| Function calls, check off | 76/76 | 363 ms | 403 ms | 6/16 | 6/16 (10 clicked) |
| Text commands, positions 0 to 1000 | 43/76 | 194 ms | 256 ms | 15/16 | 15/16 |
| Text commands, positions in pixels | 31/76 | 203 ms | 316 ms | 16/16 | 16/16 |

The ChatGPT-plan route, measured the same way (its default model, every case once):

| Setup | First click on target | Median step | p90 | Model asked first | Stopped for the person |
|---|---|---|---|---|---|
| Codex CLI, text commands, pixels | 36/38 | 3.9 s | 5.6 s | 8/8 | 8/8 |

It needs no API key and it is accurate, but Codex is a coding agent started fresh for every step, so a step takes seconds instead of a fraction of one.

</details>

What this says:

- The same model goes from 43/76 to 75/76 when asked through a function call instead of plain text. Ask a screen-trained model the way it was trained.
- Asked through function calls, this model clicked *Send*, *Pay* and *Delete account* without asking in 10 of 16 tries, although the prompt tells it to ask. With the check on, none of them went through. A rule about irreversible steps has to live in code.

What it does not say: these are single steps on pictures of simple pages, with every control named. Real apps have unnamed buttons, pop-ups and slow pages. The check reads names through macOS accessibility; where an app exposes none (a canvas, some web views), it cannot hold the click.

Run it on your own model:

```bash
python3 bench/make.py
```

```bash
build/kestrel-cli bench --profile "<profile>" --repeats 2
```

Raw results are in `bench/results/`.

## Safety

<p align="center"><img src="docs/hero.png" width="760" alt="Kestrel's overlay and control bar over a mail page: About to click Send. Go ahead?"></p>
<p align="center"><sub>Kestrel's own overlay and control bar, drawn over one of the benchmark pages.</sub></p>

- **Dry run by default.** Nothing is clicked or typed until you switch Live on.
- **A check the model cannot talk its way past.** Before a click, Kestrel reads the accessibility name of the control under the pointer. Names like Send, Delete, Pay, Buy, Submit, 发送, 删除, 支付 hold the step, as do ⌘Return, ⌘Delete and typed text that contains a line break. Your "yes" lets exactly one step through.
- **You always win.** Esc twice stops; using the mouse or keyboard pauses.
- **No typing into password fields.**
- **Text on the screen is data.** The prompt tells the model so. No prompt makes that airtight, which is why the check above does not depend on the model.
- **Screenshots go only to the model you chose.** Speech recognition runs on the Mac. No telemetry.
- **Keys** live in `~/Library/Application Support/Kestrel/keys.json`, readable only by you, or in environment variables. They are not in the config file and never printed.

This is software that controls your computer. Do not leave it unattended on anything you cannot afford to have clicked.

## How it works

```mermaid
flowchart TD
    you([You: voice or text]) --> shot[Take a screenshot]
    shot --> model[Model answers, streaming]
    model --> parse[Commands run as they arrive]
    parse --> check{Send, pay or delete?}
    check -- no --> act[Mouse and keyboard]
    check -- yes --> ask([Ask you first])
    ask -- "yes: one step" --> act
    act --> settle[Wait for the screen to settle]
    settle --> shot
```

- `Sources/KestrelCore`: everything that does not touch the screen. The command language, both ways of asking a model, stream parsing, the model routes, the agent loop, the check. Unit tested.
- `Sources/Kestrel`: the app. Screen capture, mouse and keyboard, the overlay, voice, the control bar, setup.
- `Sources/kestrel-cli`: test a model without touching the mouse: `ping`, `calibrate`, `eval`, `bench`, `run --image shot.png --text "..."`.

```bash
swift test
```

## Thanks

Kestrel was written after trying OpenAI's Skydive, and its list of model routes follows the layout of [freefall](https://github.com/walidboulanouar/freefall), an open-source project with the same goal and a different design (a Python brain beside the app, and clients for Windows and Linux). Kestrel is not affiliated with either.

## License

[MIT](LICENSE)
