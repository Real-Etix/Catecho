#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" ${READER_SHUTDOWN_FLAGS:-} "${RADIO_LINK_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR"/Sources/Core/Reader*.swift "$RADIO_SOURCE_DIR"/Sources/App/Reader*.swift "$RADIO_SOURCE_DIR/Sources/App/RadioParts.swift" "$RADIO_SOURCE_DIR/Sources/App/RadioPlacement.swift" "$RADIO_SOURCE_DIR/Tests/ReaderShutdown/main.swift" -o "$RADIO_BUILD_DIR/reader-shutdown-tests" -framework AppKit -framework SwiftUI -framework Vision -framework Carbon
python3 - "$RADIO_BUILD_DIR/reader-shutdown-tests" <<'PY'
import os, pathlib, shutil, signal, subprocess, sys, tempfile, time
with tempfile.TemporaryDirectory(prefix='catecho-shutdown-fixture-') as directory:
    root = pathlib.Path(directory)
    for kind in ('cli', 'capture', 'ocr', 'media', 'book', 'extract', 'question', 'translation'):
        script = root / ('fake-' + kind)
        script.write_text('''#!/usr/bin/python3
import os, pathlib, signal, subprocess, time
root = pathlib.Path(__file__).parent
kind = %r
n = 1
while (root / (kind + '-' + str(n))).exists(): n += 1
signal.signal(signal.SIGTERM, signal.SIG_IGN)
child = subprocess.Popen(['/bin/sleep', '60'])
if kind == 'capture': pathlib.Path(__import__('sys').argv[-1]).write_text('synthetic image')
(root / (kind + '-' + str(n))).write_text(str(os.getpid()) + ' ' + str(child.pid) + '\\n' + os.getcwd())
while True: time.sleep(1)
''' % kind)
        script.chmod(0o700)
    cancelled = root / 'fake-cancelled-capture'
    cancelled.write_text('#!/bin/sh\nexit 1\n')
    cancelled.chmod(0o700)
    finished = root / 'fake-finished-capture'
    finished.write_text('#!/bin/sh\nprintf synthetic > "$4"\n')
    finished.chmod(0o700)
    try:
        result = subprocess.run([sys.argv[1], str(root)], timeout=15, capture_output=True, text=True)
        print(result.stdout, end='')
        if result.returncode: raise AssertionError(result.stderr)
        for trace in list(root.glob('cli-[0-9]*')) + list(root.glob('capture-[0-9]*')) + list(root.glob('ocr-[0-9]*')) + list(root.glob('media-[0-9]*')) + list(root.glob('book-[0-9]*')) + list(root.glob('extract-[0-9]*')) + list(root.glob('question-[0-9]*')) + list(root.glob('translation-[0-9]*')):
            pids, temp = trace.read_text().split('\n')
            for pid in map(int, pids.split()):
                for _ in range(100):
                    status = subprocess.run(['/bin/ps', '-o', 'stat=', '-p', str(pid)], capture_output=True, text=True).stdout.strip()
                    if not status or status.startswith('Z'): break
                    time.sleep(.01)
                else: raise AssertionError('Owned process survived parent exit: ' + str(pid))
            assert not pathlib.Path(temp).exists(), 'Temporary captured data retained: ' + temp
        assert len(list(root.glob('cli-[0-9]*'))) == 3
        assert len(list(root.glob('capture-[0-9]*'))) == 2
        assert len(list(root.glob('ocr-[0-9]*'))) == 1
        assert len(list(root.glob('media-[0-9]*'))) == 1
        assert len(list(root.glob('book-[0-9]*'))) == 2
        assert len(list(root.glob('extract-[0-9]*'))) == 2
        assert len(list(root.glob('question-[0-9]*'))) == 2
        assert len(list(root.glob('translation-[0-9]*'))) == 2
        print('PASS after parent exit: launchers/descendants stopped and text/image directories removed')
    finally:
        for trace in list(root.glob('cli-[0-9]*')) + list(root.glob('capture-[0-9]*')) + list(root.glob('ocr-[0-9]*')) + list(root.glob('media-[0-9]*')) + list(root.glob('book-[0-9]*')) + list(root.glob('extract-[0-9]*')) + list(root.glob('question-[0-9]*')) + list(root.glob('translation-[0-9]*')):
            for pid in map(int, trace.read_text().split('\n')[0].split()):
                try: os.kill(pid, signal.SIGKILL)
                except ProcessLookupError: pass
            temp = pathlib.Path(trace.read_text().split('\n')[1])
            if temp.name.startswith(('CatechoReader-', 'CatechoRegion-', 'CatechoMedia-', 'CatechoBook-')):
                shutil.rmtree(temp, ignore_errors=True)
PY
