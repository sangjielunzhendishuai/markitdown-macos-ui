#!/bin/zsh
set -euo pipefail

# Build the native macOS AppKit wrapper used by MarkItDown UI.
# The compiled app expects to live at the repository root so it can find
# `.venv/bin/python` and `ui/convert_worker.py` next to the app bundle.

cd "$(dirname "$0")/../.."

APP_DIR="MarkItDown UI.app"
EXECUTABLE="$APP_DIR/Contents/MacOS/MarkItDownUI"

mkdir -p "$APP_DIR/Contents/MacOS"
swiftc ui/native/MarkItDownUI.swift -o "$EXECUTABLE" -framework AppKit
chmod +x "$EXECUTABLE"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR" >/dev/null 2>&1 || true

echo "Built $APP_DIR"
