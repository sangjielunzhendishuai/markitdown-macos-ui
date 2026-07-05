# Unofficial MarkItDown UI for macOS

This repository packages a macOS desktop UI around Microsoft's open-source
MarkItDown converter. It is not the official Microsoft MarkItDown project and
does not publish the PyPI package.

This project is not affiliated with, endorsed by, sponsored by, or maintained by
Microsoft, the AutoGen team, or the upstream MarkItDown maintainers.

## Download

Download the latest macOS build from GitHub Releases:

[MarkItDown-UI-macOS-arm64.zip](https://github.com/sangjielunzhendishuai/markitdown-macos-ui/releases/download/v0.1.0/MarkItDown-UI-macOS-arm64.zip)

Unzip it, then open `MarkItDown UI.app`.

## macOS First Launch

This app is not signed or notarized with an Apple Developer account. macOS
Gatekeeper may block the first launch. If that happens, right-click
`MarkItDown UI.app` and choose `Open`.

## What It Does

- Converts local files, URLs, and local paths to Markdown.
- Provides a native macOS AppKit interface.
- Embeds Python 3.12 and MarkItDown dependencies in the release zip.
- Supports common MarkItDown formats such as PDF, Word, Excel, PowerPoint,
  HTML, text-based files, ZIP, and EPUB.

Audio conversion may require `ffmpeg` for some formats.

## Relationship to MarkItDown

The conversion engine is based on the upstream
[microsoft/markitdown](https://github.com/microsoft/markitdown) project.
This repository only adds a macOS packaging and UI layer.

The upstream MarkItDown source is distributed under the MIT License. This
repository preserves the upstream `LICENSE` and third-party notices. See
`NOTICE.md` for attribution and trademark notes.

## Build From Source

For development builds:

```bash
python3.12 -m venv .venv
source .venv/bin/activate
pip install -e 'packages/markitdown[all]'
zsh ui/native/build_macos_app.sh
open "MarkItDown UI.app"
```

For a self-contained release zip:

```bash
zsh ui/native/package_macos_release.sh
```

The package is written to:

```text
dist/MarkItDown-UI-macOS-arm64.zip
```

## Notes

- The current release is built for macOS on Apple Silicon.
- The app uses a light appearance so text remains readable in system dark mode.
- The source includes a browser UI and a Tkinter fallback, but the recommended
  macOS app is the native AppKit build.
