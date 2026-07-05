#!/usr/bin/env python3
"""Conversion worker used by the macOS desktop app.

The native Swift UI talks to this script over stdin/stdout JSON. Keeping the
MarkItDown call in Python avoids embedding Python into the app bundle and keeps
the macOS UI focused on presentation only.
"""

from __future__ import annotations

import codecs
import json
import sys
import traceback
from pathlib import Path
from typing import Optional


REPO_ROOT = Path(__file__).resolve().parents[1]
MARKITDOWN_SRC = REPO_ROOT / "packages" / "markitdown" / "src"


class ConversionError(Exception):
    """Raised when a conversion request cannot be completed."""


def normalize_extension(value: str) -> Optional[str]:
    value = value.strip().lower()
    if not value:
        return None
    return value if value.startswith(".") else f".{value}"


def normalize_mime_type(value: str) -> Optional[str]:
    value = value.strip()
    if not value:
        return None
    if value.count("/") != 1:
        raise ConversionError(f"Invalid MIME type: {value}")
    return value


def normalize_charset(value: str) -> Optional[str]:
    value = value.strip()
    if not value:
        return None
    try:
        return codecs.lookup(value).name
    except LookupError as exc:
        raise ConversionError(f"Invalid charset: {value}") from exc


def load_markitdown():
    if sys.version_info < (3, 10):
        raise ConversionError("MarkItDown requires Python 3.10 or higher.")

    # Prefer the checked-out source tree over any globally installed package.
    sys.path.insert(0, str(MARKITDOWN_SRC))
    try:
        from markitdown import MarkItDown, StreamInfo
    except ModuleNotFoundError as exc:
        raise ConversionError(
            f"Missing Python dependency: {exc.name}. Install with: pip install -e 'packages/markitdown[all]'"
        ) from exc

    return MarkItDown, StreamInfo


def build_stream_info(payload: dict, StreamInfo):
    extension = normalize_extension(payload.get("extension", ""))
    mime_type = normalize_mime_type(payload.get("mime_type", ""))
    charset = normalize_charset(payload.get("charset", ""))
    if extension is None and mime_type is None and charset is None:
        return None
    return StreamInfo(extension=extension, mimetype=mime_type, charset=charset)


def convert(payload: dict) -> dict:
    MarkItDown, StreamInfo = load_markitdown()
    source = payload.get("source", "").strip()
    if not source:
        raise ConversionError("Choose or enter a source first.")

    source_type = payload.get("source_type", "file")
    if source_type == "file" and not Path(source).is_file():
        raise ConversionError("The selected file does not exist.")

    markitdown = MarkItDown(enable_plugins=bool(payload.get("use_plugins")))
    result = markitdown.convert(
        source,
        stream_info=build_stream_info(payload, StreamInfo),
        keep_data_uris=bool(payload.get("keep_data_uris")),
    )
    markdown = getattr(result, "markdown", None) or getattr(result, "text_content", "")
    return {
        "source_name": Path(source).name if source_type == "file" else source,
        "markdown": markdown,
        "bytes": len(markdown.encode("utf-8")),
        "characters": len(markdown),
        "lines": markdown.count("\n") + (1 if markdown else 0),
    }


def main():
    try:
        payload = json.loads(sys.stdin.read() or "{}")
        print(json.dumps({"ok": True, "result": convert(payload)}, ensure_ascii=False))
    except Exception as exc:
        print(
            json.dumps(
                {
                    "ok": False,
                    "error": str(exc),
                    "traceback": traceback.format_exc(),
                },
                ensure_ascii=False,
            )
        )
        sys.exit(1)


if __name__ == "__main__":
    main()
