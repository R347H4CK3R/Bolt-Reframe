#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p vendor
if [[ ! -f vendor/BoltCore.gguf && -f vendor/BundledModel.gguf ]]; then
  python3 scripts/verify-bundled-model.py --model vendor/BundledModel.gguf
  ln vendor/BundledModel.gguf vendor/BoltCore.gguf || cp vendor/BundledModel.gguf vendor/BoltCore.gguf
fi
if [[ ! -f vendor/BoltCore.gguf ]]; then
  source_file="${ONEKIT_STOCK_MODEL:-vendor/StockQwen.gguf}"
  if [[ ! -f "$source_file" ]]; then
    curl -fL --retry 3 --retry-delay 2 -o vendor/StockQwen.partial \
      'https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/1872720/Qwen3-4B-Instruct-2507-Q4_K_M.gguf'
    mv vendor/StockQwen.partial vendor/StockQwen.gguf
    source_file=vendor/StockQwen.gguf
  fi
  python3 scripts/embed-model-tools.py "$source_file" vendor/BoltCore.gguf
fi
python3 scripts/verify-bundled-model.py --model vendor/BoltCore.gguf
