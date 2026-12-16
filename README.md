<p align="center">
  <img src="docs/banner.png" width="100%" alt="Kestrel: say it, your Mac does it. The open-source screen agent for macOS that works with any model.">
</p>

<p align="center"><b>The best open-source alternative to OpenAI Skydive.</b><br>A native voice and screen agent for macOS that works with any model.</p>

<p align="center">
  <a href="https://github.com/gasxchenzho/kestrel/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/gasxchenzho/kestrel?style=flat&color=ff8a38&labelColor=141a3c"></a>
  <img alt="macOS 26 or later" src="https://img.shields.io/badge/macOS-26%2B-ff8a38?style=flat&labelColor=141a3c&logo=apple&logoColor=white">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-ff8a38?style=flat&labelColor=141a3c&logo=swift&logoColor=white">
  <img alt="No third-party dependencies" src="https://img.shields.io/badge/dependencies-0-ff8a38?style=flat&labelColor=141a3c">
  <a href="https://github.com/gasxchenzho/kestrel/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/gasxchenzho/kestrel/ci.yml?branch=main&style=flat&label=CI&color=ff8a38&labelColor=141a3c"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-ff8a38?style=flat&labelColor=141a3c"></a>
</p>

<p align="center">
  <a href="#quick-start"><b>Quick start</b></a> &nbsp;·&nbsp;
  <a href="docs/models.md">Models</a> &nbsp;·&nbsp;
  <a href="docs/benchmark.md">Benchmark</a> &nbsp;·&nbsp;
  <a href="#safety">Safety</a> &nbsp;·&nbsp;
  <a href="#faq">FAQ</a> &nbsp;·&nbsp;
  <a href="README.zh-CN.md">中文</a>
</p>

<p align="center">
  <img src="docs/demo.gif" width="760" alt="Kestrel at work: asked to reply to an email and send it, it clicks the reply box, types the answer, then stops at the Send button and asks before clicking.">
</p>
<p align="center"><sub>An example with made-up data, drawn in HTML.</sub></p>

Kestrel is an open-source AI agent for the Mac. Tell it what you want, by voice or in a line of text. It looks at the screen, asks the model you chose, and does it with the mouse and keyboard, stopping to ask you before anything that cannot be undone. Not affiliated with OpenAI.

<p align="center">
  <img src="docs/features.png" width="100%" alt="Six reasons: one native app in Swift with no dependencies; any model, including your ChatGPT plan with no API key; it acts while the model is still writing; a check in code stops before send, pay and delete; you can take over at any moment; and a 46-case benchmark ships in the repo.">
</p>

## Quick start

macOS 26 and the Xcode 26 command-line tools.

```bash
git clone https://github.com/gasxchenzho/kestrel.git && cd kestrel
scripts/bundle.sh release
open build/Kestrel.app
```

<p align="center"><img src="docs/bar.png" width="640" alt="The control bar asking before a send: Yes, go ahead or No; below it the bird, the text field, the microphone, send and the ··· menu."></p>
<p align="center"><sub>The control bar is a small bird until you point at it; drag it anywhere and it opens away from the edges. ⌃⌥Space or the Dock icon shows and hides it.</sub></p>

A setup window walks you through Screen Recording, Accessibility and (optionally) Microphone. Then press **⌃⌥Space**, type or talk. Kestrel does what you say right away, and stops to ask before anything that sends, pays or deletes. **Esc twice** stops it at once. Want to watch first? Turn on **Practice mode** in the ··· menu: it shows where it would click and clicks nothing.

Pick a model in **Settings → Add a provider…**, or from the terminal:

```bash
build/kestrel-cli add anthropic --model claude-opus-5-5 --select
```

Claude, OpenAI, Gemini, OpenRouter, Qwen, DeepSeek, vLLM, Ollama, LM Studio, any OpenAI-compatible gateway, or your ChatGPT plan through the Codex CLI with no key: [all routes and how to add a key](docs/models.md).

## How it works

<p align="center">
  <img src="docs/how.png" width="100%" alt="How Kestrel works: you say it, Kestrel takes a screenshot, the model streams commands, a check stops send, pay and delete and asks you, then the mouse and keyboard act, and Kestrel looks at the screen again.">
</p>

## Benchmark

<p align="center">
  <img src="docs/bench.png" width="100%" alt="Benchmark: with function calls Qwen4 puts the first click on the target 75 times out of 76, with text commands 43 or 31 out of 76. With Kestrel's check, 16 of 16 send, pay and delete steps stopped for the person; left to the model, 6 of 16.">
</p>

Same model, same pages: asked through function calls it hits **75 of 76** targets, asked in plain text 43. And told to send, pay or delete, the model clicked without asking 10 times out of 16; with Kestrel's check, none went through. [Method, all numbers and how to run it on your model](docs/benchmark.md).

## Safety

- **Practice mode when you want it.** It shows every click without making it.
- **A check the model cannot talk its way past.** Before a click, Kestrel reads the name of the control under the pointer. Send, Delete, Pay, Buy, Submit (also 发送, 删除, 支付), ⌘Return and ⌘Delete hold the step; your "yes" lets exactly one step through.
- **You always win.** Esc twice stops; touching the mouse or keyboard pauses, and it carries on when you let go. No typing into password fields.
- **Nothing leaves your Mac except screenshots to the model you chose.** Speech is recognised locally, there is no telemetry, and keys stay in a file only you can read.

This is software that controls your computer. Do not leave it unattended on anything you cannot afford to have clicked.

## FAQ

**Do I need an API key?** No. The built-in demo runs without a model, a local model through Ollama, LM Studio or vLLM needs none, and the `codex` route uses your ChatGPT plan.

**I switched Accessibility on and Kestrel still says it is off.** macOS ties the switch to the app's signature. `scripts/bundle.sh` signs with a code-signing identity from your keychain when it finds one, and then the permission survives rebuilds; signed ad hoc, every rebuild needs it again. Kestrel clears its own stale entries when it notices a new build, and the setup window has a **Start over** button for the rest.

**Where did the bar go?** Click Kestrel in the Dock, press ⌃⌥Space, or use the bird in the menu bar. Clicking the Dock icon again (or Hide in the ··· menu) hides it; "Show in Dock" in the ··· menu takes it out of the Dock.

**How ready is it?** Early. The agent loop, the model routes and the check are covered by 46 unit tests and by the benchmark, which runs on pictures of pages. Driving a real desktop has had little testing. Try practice mode first and keep an eye on it.

**Which model should I use?** One trained for screen control, asked the way it was trained. Measure first: `build/kestrel-cli calibrate --profile "<profile>"`.

## Thanks

Kestrel was written after trying OpenAI's Skydive, and its list of model routes follows the layout of [freefall](https://github.com/walidboulanouar/freefall), an open-source project with the same goal and a different design. Kestrel is not affiliated with either. Code layout and tests: `Sources/KestrelCore` (logic, unit tested with `swift test`), `Sources/Kestrel` (the app), `Sources/kestrel-cli` (test a model without touching the mouse).

[MIT](LICENSE)
