#!/bin/bash
mkdir -p "$PWD/macprobe"
python3 .github/zash/zashchita.py 2>&1 | tee "$PWD/macprobe/log.txt"
cat "$PWD/macprobe/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
