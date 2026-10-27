#!/usr/bin/env python3
"""Copy only browser runtime assets into an unpacked Chrome extension folder."""
import argparse
from pathlib import Path
import shutil

ASSETS = ('manifest.json', 'capture.mjs', 'worker.mjs', 'popup.html', 'popup.css', 'popup.mjs',
          'video-job.html', 'video-job.mjs', 'video-reader.mjs', 'video-orchestrator.mjs')


def package(source, output):
    if output.is_symlink():
        raise ValueError('The output directory must not be a symlink.')
    if output.exists():
        if not output.is_dir():
            raise ValueError('The output path must be a directory.')
        unexpected = {p.name for p in output.iterdir()} - set(ASSETS)
        if unexpected:
            raise ValueError('Use an empty output directory or an existing browser-only package; unexpected files will not be removed.')
    for name in ASSETS:
        if not (source / name).is_file() or (output / name).is_symlink():
            raise ValueError('A browser asset is missing or its destination is a symlink.')
    output.mkdir(parents=True, exist_ok=True)
    for name in ASSETS:
        shutil.copyfile(source / name, output / name)
    return output


def main():
    root = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=root / 'dist/ReadWithCatecho')
    args = parser.parse_args()
    try:
        output = package(root / 'BrowserExtension', args.output.expanduser().absolute())
    except (OSError, ValueError) as error:
        parser.exit(1, str(error) + '\n')
    print('Load this browser-only folder with Chrome → Load unpacked:')
    print(output)


if __name__ == '__main__':
    main()
