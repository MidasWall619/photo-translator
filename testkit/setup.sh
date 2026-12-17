#!/bin/bash
# Installs everything the test kit needs. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(uname -s)" = "Darwin" ] && [ "$(uname -m)" = "arm64" ] || { echo "This kit is for an Apple silicon Mac."; exit 1; }
command -v brew >/dev/null || { echo "Homebrew is missing. Install it from https://brew.sh, then run this again."; exit 1; }
echo "1/3  Homebrew tools"
for f in python@3.12 llama.cpp tesseract tesseract-lang; do brew list "$f" >/dev/null 2>&1 || brew install "$f"; done
echo "2/3  Python packages (a few minutes)"
[ -x .venv/bin/python ] || "$(brew --prefix python@3.12)/bin/python3.12" -m venv .venv
.venv/bin/python -m pip install -q --upgrade pip
.venv/bin/python -m pip install -q -r requirements.txt
echo "3/3  Photo folders"
.venv/bin/python kit.py folders
echo; echo "Done. Next:  bash kit download"
