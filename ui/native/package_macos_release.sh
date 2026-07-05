#!/bin/zsh
set -euo pipefail

# Create a self-contained macOS zip for GitHub Releases.
#
# The resulting app bundle embeds:
# - the native AppKit executable
# - the standalone Python runtime from `.local-python/python`
# - installed Python packages from `.venv`
# - the MarkItDown source package and conversion worker
#
# This script is intended to run on macOS arm64 after local setup has installed
# MarkItDown dependencies into `.venv`.

cd "$(dirname "$0")/../.."

APP_NAME="MarkItDown UI.app"
DIST_DIR="dist/macos-arm64"
PACKAGE_APP="$DIST_DIR/$APP_NAME"
ZIP_PATH="dist/MarkItDown-UI-macOS-arm64.zip"
PYTHON_VERSION="3.12"

if [ ! -x ".local-python/python/bin/python3.12" ]; then
  echo "Missing .local-python/python/bin/python3.12"
  echo "Install the standalone Python runtime before packaging."
  exit 1
fi

if [ ! -d ".venv/lib/python${PYTHON_VERSION}/site-packages" ]; then
  echo "Missing .venv site-packages. Run: pip install -e 'packages/markitdown[all]'"
  exit 1
fi

zsh ui/native/build_macos_app.sh

rm -rf "$DIST_DIR" "$ZIP_PATH"
mkdir -p "$DIST_DIR"
ditto "$APP_NAME" "$PACKAGE_APP"

RESOURCES="$PACKAGE_APP/Contents/Resources"
mkdir -p "$RESOURCES/ui" "$RESOURCES/packages/markitdown" "$RESOURCES/python/lib/python${PYTHON_VERSION}"

ditto ".local-python/python" "$RESOURCES/python"
ditto ".venv/lib/python${PYTHON_VERSION}/site-packages" "$RESOURCES/python/lib/python${PYTHON_VERSION}/site-packages"
ditto "packages/markitdown/src" "$RESOURCES/packages/markitdown/src"
cp "ui/convert_worker.py" "$RESOURCES/ui/convert_worker.py"
cp "LICENSE" "$RESOURCES/LICENSE"
cp "NOTICE.md" "$RESOURCES/NOTICE.md"
cp "packages/markitdown/ThirdPartyNotices.md" "$RESOURCES/ThirdPartyNotices.md"

# Remove cache and metadata files from the release copy.
find "$PACKAGE_APP" -name '__pycache__' -type d -prune -exec rm -rf {} +
find "$PACKAGE_APP" -name '*.pyc' -type f -delete
find "$PACKAGE_APP" -name '.DS_Store' -type f -delete
find "$PACKAGE_APP" -name '._*' -type f -delete
xattr -cr "$PACKAGE_APP" || true

(
  cd "$DIST_DIR"
  COPYFILE_DISABLE=1 zip -qry "../$(basename "$ZIP_PATH")" "$APP_NAME"
)

echo "Created $ZIP_PATH"
du -sh "$ZIP_PATH"
