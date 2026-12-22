#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="${YTCTX_BIN_DIR:-$HOME/.local/bin}"

echo "Building ytctx (native release)..."
(cd "$ROOT" && moon build --target native --release)

BUILT="$ROOT/_build/native/release/build/cmd/main/main.exe"
if [ ! -f "$BUILT" ]; then
  echo "error: built binary not found at $BUILT" >&2
  exit 1
fi

mkdir -p "$BIN_DIR"
cp "$BUILT" "$BIN_DIR/ytctx"
chmod +x "$BIN_DIR/ytctx"
echo "Installed: $BIN_DIR/ytctx"

if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
  echo "Note: add $BIN_DIR to your PATH (e.g. export PATH=\"$BIN_DIR:\$PATH\")"
fi
