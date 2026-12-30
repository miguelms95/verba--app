#!/bin/bash
# Downloads TinyASR (source + models) at pinned revisions. Only needed once; the app itself is fully offline.
set -euo pipefail
cd "$(dirname "$0")/.."

SRC_REV=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
HF_REV=0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239
HF_URL="https://huggingface.co/TelegramMessenger/TinyASR/resolve/$HF_REV/models"

mkdir -p vendor/models
if [ ! -d vendor/tinyasr ]; then
  git clone -q https://github.com/dkaraush/tinyasr vendor/tinyasr
fi
git -C vendor/tinyasr checkout -q "$SRC_REV"

for f in en-es-it-pt.tzf tinylid.bin tinypar.tpar silero_vad.onnx; do
  [ -f "vendor/models/$f" ] && continue
  curl -fL --progress-bar "$HF_URL/$f.gz" -o "vendor/models/$f.gz"
  gunzip -f "vendor/models/$f.gz"
done
