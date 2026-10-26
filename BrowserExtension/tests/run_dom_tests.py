#!/usr/bin/env python3
"""Run synthetic actual-DOM assertions with Chrome and a disposable profile."""
import os
from pathlib import Path
import subprocess
import tempfile

base = Path(__file__).resolve().parents[1]
chrome = os.environ.get('CHROME_BIN', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
source = (base / 'capture.mjs').read_text().replace('export function ', 'function ')
fixture = (base / 'tests/dom-fixture.html').read_text()
with tempfile.TemporaryDirectory(prefix='catecho-dom-') as tmp:
    page = Path(tmp) / 'fixture.html'
    page.write_text(fixture + '<script>' + source + '\ntry { runCaptureTests(captureCurrentPage); } catch (error) { document.querySelector("#result").textContent = "FAIL: " + error.message; }</script>')
    result = subprocess.run([chrome, '--headless', '--disable-gpu', '--no-first-run',
                             '--user-data-dir=' + str(Path(tmp) / 'profile'), '--dump-dom', page.as_uri()],
                            capture_output=True, text=True, timeout=30)
    import re
    outcome = re.search(r'<pre id="result">(.*?)</pre>', result.stdout, re.S)
    print(outcome.group(1) if outcome else 'Chrome failed to render synthetic fixture: ' + result.stderr[-1000:])
    raise SystemExit(0 if result.returncode == 0 and outcome and outcome.group(1).startswith('PASS:') else 1)
