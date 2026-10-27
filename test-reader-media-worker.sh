#!/bin/sh
set -eu
cd "$(dirname "$0")"
PYTHONDONTWRITEBYTECODE=1 "${PYTHON:-python3}" -B -m unittest discover -s Tests/ReaderMediaWorker -v
