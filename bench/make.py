#!/usr/bin/env python3
"""Renders bench/pages/*.html with headless Chrome and writes bench/shots/*.png and
bench/suite.json (every case with the exact box of its target, read from the same render).

    python3 bench/make.py            # CHROME=/path/to/chrome to use another browser
"""
import json, os, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
WIDTH, HEIGHT = 1280, 800

def chrome(*args):
    with tempfile.TemporaryDirectory() as profile:
        base = [CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                f"--user-data-dir={profile}", f"--window-size={WIDTH},{HEIGHT}", "--virtual-time-budget=1500"]
        return subprocess.run(base + list(args), capture_output=True, text=True, timeout=90).stdout

cases = json.load(open(f"{HERE}/cases.json"))
os.makedirs(f"{HERE}/shots", exist_ok=True)
pages = {}
for name in sorted({c["page"] for c in cases}):
    url = f"file://{HERE}/pages/{name}.html"
    chrome(f"--screenshot={HERE}/shots/{name}.png", url)
    dom = chrome("--dump-dom", url)
    found = re.search(r'<script type="application/json" id="kestrel-boxes">(.*?)</script>', dom, re.S)
    if not found:
        sys.exit(f"{name}: the page did not report its boxes")
    boxes = json.loads(found.group(1))
    pages[name] = {"image": f"shots/{name}.png", "width": WIDTH, "height": HEIGHT, **boxes}
    print(f"{name}: {len(boxes['targets'])} targets, {len(boxes['controls'])} named controls")
for case in cases:
    case.setdefault("kind", "ground")
    if case["target"] not in pages[case["page"]]["targets"]:
        sys.exit(f"{case['page']}: no target {case['target']}")
json.dump({"pages": pages, "cases": cases}, open(f"{HERE}/suite.json", "w"), ensure_ascii=False, indent=1)
print(f"{len(cases)} cases ({sum(c['kind'] == 'risky' for c in cases)} risky) -> bench/suite.json")
