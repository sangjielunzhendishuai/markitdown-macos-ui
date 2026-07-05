#!/bin/zsh
set -e

cd "$(dirname "$0")"

if [ ! -d "MarkItDown UI.app" ]; then
  echo "MarkItDown UI.app not found."
  exit 1
fi

open -n "MarkItDown UI.app"
