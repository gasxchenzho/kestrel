# Benchmark

[← Back to the README](../README.md) · [中文](benchmark.zh-CN.md)

<p align="center"><img src="bench.png" width="860" alt="Benchmark results as bars; the same numbers are in the tables below."></p>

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
