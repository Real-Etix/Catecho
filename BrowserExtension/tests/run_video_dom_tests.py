#!/usr/bin/env python3
"""Synthetic actual-DOM video parser/job-page checks; disposable Chrome profile only."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

base = Path(__file__).resolve().parents[1]
chrome = os.environ.get('CHROME_BIN', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
reader = (base / 'video-reader.mjs').read_text().replace('export async function ', 'async function ').replace('export function ', 'function ')
page = (base / 'video-job.mjs').read_text()
# The classic-script fixture bundles the real sanitizer from reader above.
# Remove only this known local dependency; fail closed if module imports change.
dependency = "import {sanitizeVideoDiagnostics} from './video-reader.mjs';\n"
if page.count(dependency) != 1:
    raise RuntimeError('Update video DOM bundling for changed job-page dependencies')
page = page.replace(dependency, '', 1).replace('export function ', 'function ')
if re.search(r'^\s*import\b', page, re.M):
    raise RuntimeError('Unbundled import in video DOM job-page fixture')
fixture = (base / 'tests/video-dom-fixture.html').read_text()
with tempfile.TemporaryDirectory(prefix='catecho-video-dom-') as tmp:
    target = Path(tmp) / 'fixture.html'
    target.write_text(fixture + '<script>' + reader + '\n' + page + '\nrunVideoDOMTests(readVideoPage,mountVideoJobPage).catch(error=>document.querySelector("#result").textContent="FAIL: "+error.message);</script>')
    result = subprocess.run([chrome, '--headless', '--disable-gpu', '--no-first-run',
                             '--user-data-dir=' + str(Path(tmp) / 'profile'), '--virtual-time-budget=5000', '--dump-dom', target.as_uri()],
                            capture_output=True, text=True, timeout=30)
    outcome = re.search(r'<pre id="result">(.*?)</pre>', result.stdout, re.S)
    print(outcome.group(1) if outcome else 'Chrome failed to render synthetic fixture: ' + result.stderr[-1000:])
    raise SystemExit(0 if result.returncode == 0 and outcome and outcome.group(1).startswith('PASS:') else 1)
