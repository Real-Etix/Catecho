"""Synthetic packaging regression; never loads an extension or reads a browser profile."""
from pathlib import Path
import json
import shutil
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[2]
expected = {'manifest.json', 'capture.mjs', 'worker.mjs', 'popup.html', 'popup.css', 'popup.mjs', 'video-job.html', 'video-job.mjs', 'video-reader.mjs', 'video-orchestrator.mjs'}
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    script = root / 'package-browser-extension.py'
    shutil.copyfile(repo / script.name, script)
    source = root / 'BrowserExtension'
    shutil.copytree(repo / 'BrowserExtension', source)
    cache = source / '__pycache__'
    cache.mkdir(exist_ok=True)
    (cache / 'fixture.pyc').write_bytes(b'synthetic cache')
    (source / 'tests/__pycache__').mkdir(exist_ok=True)
    (source / 'tests/__pycache__/fixture.pyc').write_bytes(b'synthetic test cache')
    output = root / 'browser'

    def run():
        return subprocess.run([sys.executable, '-B', str(script), '--output', str(output)], capture_output=True, text=True)

    result = run()
    assert result.returncode == 0, result.stderr
    assert {p.name for p in output.iterdir()} == expected
    assert all(not p.name.startswith('_') for p in output.rglob('*'))
    manifest = json.loads((output / 'manifest.json').read_text())
    assert (output / manifest['background']['service_worker']).is_file()
    assert (output / manifest['action']['default_popup']).is_file()
    assert manifest['version'] == '0.2.0'
    assert set(manifest['optional_host_permissions']) == {'https://www.youtube.com/*', 'https://www.bilibili.com/*', 'https://api.bilibili.com/*', 'https://*.hdslb.com/*'}
    assert set(manifest['permissions']) == {'activeTab', 'scripting', 'contextMenus', 'nativeMessaging'}
    assert 'externally_connectable' not in manifest
    for name in ('video-job.html', 'video-job.mjs', 'video-reader.mjs', 'video-orchestrator.mjs'):
        assert (output / name).is_file()
    for name in expected:
        assert (output / name).read_bytes() == (source / name).read_bytes()
    assert (cache / 'fixture.pyc').read_bytes() == b'synthetic cache'
    assert run().returncode == 0
    print('PASS contaminated sources produce an exact browser-only package; rebuilding preserves it')
    marker = output / 'keep.txt'
    marker.write_text('unrelated')
    result = run()
    assert result.returncode != 0
    assert marker.read_text() == 'unrelated'
    print('PASS unexpected output contents are refused without deletion')
