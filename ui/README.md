# MarkItDown UI

This folder contains local UIs for the cloned MarkItDown source tree.

This is an unofficial macOS UI and packaging layer. It is not affiliated with,
endorsed by, sponsored by, or maintained by Microsoft, the AutoGen team, or the
upstream MarkItDown maintainers.

- `native/MarkItDownUI.swift`: native macOS AppKit desktop app, no browser and no local port.
- `convert_worker.py`: Python worker called by the native macOS app.
- `desktop_app.py`: Tkinter fallback desktop app.
- `server.py`: local browser UI at `http://127.0.0.1:8765`.

## macOS Native App

MarkItDown requires Python 3.10 or newer.

```bash
cd markitdown
python3.12 -m venv .venv
source .venv/bin/activate
pip install -e 'packages/markitdown[all]'
zsh ui/native/build_macos_app.sh
```

After setup, double-click:

```text
MarkItDown UI.app
```

The app bundle is intentionally stored at the repository root. It expects
`.venv/bin/python` and `ui/convert_worker.py` to be next to it.

## Release Download

For non-developers, publish a GitHub Release and upload the packaged zip:

```bash
cd markitdown
zsh ui/native/package_macos_release.sh
```

Upload this file to the release:

```text
dist/MarkItDown-UI-macOS-arm64.zip
```

Users download the zip, unzip it, and open `MarkItDown UI.app`. They do not need
to clone the repository or read the source code. The release package embeds the
Python runtime and MarkItDown dependencies.

Because the app is not signed or notarized with an Apple Developer account,
macOS Gatekeeper may block the first launch. If that happens, right-click
`MarkItDown UI.app` and choose `Open`.

### macOS Notes

- This UI is macOS-specific and uses AppKit.
- The app forces light Aqua appearance so text remains readable in system dark mode.
- Development builds use the repository-local `.venv`; release zips embed Python inside the app bundle.
- The distributed app is unsigned and not notarized; first launch may require right-clicking the app and choosing `Open`.
- If the app does not launch after rebuilding, run `zsh ui/native/build_macos_app.sh` once to refresh Launch Services registration.
- `open_markitdown_ui.command` is a convenience launcher that opens the `.app` and exits.

## Tkinter Fallback

```bash
cd markitdown
source .venv/bin/activate
python ui/desktop_app.py
```

## Browser UI

```bash
cd markitdown
source .venv/bin/activate
python ui/server.py
```

Then open:

```text
http://127.0.0.1:8765
```

## Notes

- File uploads are converted through a temporary local file and deleted after conversion.
- URL and local path conversion run with the same filesystem and network permissions as the Python process.
- Plugin conversion uses whatever `markitdown.plugin` entry points are installed in the active environment.
