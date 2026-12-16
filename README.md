<p align="center">
  <img src="docs/icon.png" width="128" alt="Kestrel icon">
</p>

<h1 align="center">Kestrel</h1>

<p align="center">
  <b>Tell your Mac what to do. It looks at the screen and does it, with the model you choose.</b><br>
  A small native macOS screen agent: voice or text in, mouse and keyboard out.
</p>

<p align="center">
  <img alt="macOS 26+" src="https://img.shields.io/badge/macOS-26%2B-1f2a4d">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-f05138">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-0-2ea44f">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue">
</p>

<p align="center">
  <a href="README.zh-CN.md">中文说明</a>
</p>

<p align="center">
  <img src="docs/hero.png" width="820" alt="Kestrel stops before clicking Send and asks first">
</p>
<p align="center"><sub>Kestrel's own overlay and control bar, drawn over one of the benchmark pages: the model wanted to click <i>Send</i>, so Kestrel stopped and asked.</sub></p>

## What it is

Kestrel takes a sentence ("open the March invoice and download it"), sends the model a screenshot, and carries out what the model answers: move, click, type, scroll, press keys. Then it looks again, until the job is done or it needs you.

- **Any model.** Claude, OpenAI, Gemini, OpenRouter, Qwen, DeepSeek, a model on your own server (vLLM, Ollama, LM Studio), or your ChatGPT plan through the Codex command-line tool, with no API key.
- **One native app.** Swift and AppKit, under 5,000 lines, no third-party packages, no helper process, no Python.
- **Acts while the model is still writing.** The first click starts as soon as its line arrives, not when the whole answer is done.
- **Stops before send, pay and delete.** A check in code, not in the prompt, reads the name of the button under the pointer and asks you first.
- **Starts in dry run.** Until you switch *Live* on, Kestrel only shows where it would click.
- **Show-me mode.** Instead of doing it, Kestrel circles things on the screen and tells you what to press.
- **Comes with a benchmark.** 46 cases on pages with exact ground truth, so you can measure a model before you trust it.

> **Status: early.** The agent loop, the model routes and the safety check are covered by unit tests and by the benchmark below, which runs on pictures of pages. Driving a real desktop has had little testing so far. Keep dry run on until you have watched it work, and keep an eye on it after.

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
flowchart LR
    you([You: voice or text]) --> loop
    subgraph loop [Agent loop]
        shot[Screenshot] --> model[Model, streaming]
        model --> parse[Commands as they arrive]
        parse --> check{Send / pay / delete?}
        check -- no --> act[Mouse and keyboard]
        act --> settle[Wait for the screen to settle]
        settle --> shot
    end
    check -- yes --> ask([Ask you first])
    ask -- "yes: one step" --> act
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
