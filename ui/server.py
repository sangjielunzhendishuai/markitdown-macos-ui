#!/usr/bin/env python3
"""Local web UI for MarkItDown."""

from __future__ import annotations

import codecs
import json
import mimetypes
import os
import sys
import tempfile
import traceback
import uuid
from email import policy
from email.parser import BytesParser
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Optional
from urllib.parse import urlparse


REPO_ROOT = Path(__file__).resolve().parents[1]
STATIC_ROOT = Path(__file__).resolve().parent / "static"
MARKITDOWN_SRC = REPO_ROOT / "packages" / "markitdown" / "src"


class ConversionError(Exception):
    """Raised when a conversion request cannot be completed."""


def normalize_extension(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    value = value.strip().lower()
    if not value:
        return None
    return value if value.startswith(".") else f".{value}"


def normalize_mime_type(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    value = value.strip()
    if not value:
        return None
    if value.count("/") != 1:
        raise ConversionError(f"Invalid MIME type: {value}")
    return value


def normalize_charset(value: Optional[str]) -> Optional[str]:
    if value is None:
        return None
    value = value.strip()
    if not value:
        return None
    try:
        return codecs.lookup(value).name
    except LookupError as exc:
        raise ConversionError(f"Invalid charset: {value}") from exc


def load_markitdown():
    if sys.version_info < (3, 10):
        raise ConversionError(
            "MarkItDown requires Python 3.10 or higher. Start this UI with a newer Python."
        )

    sys.path.insert(0, str(MARKITDOWN_SRC))
    try:
        from markitdown import MarkItDown, StreamInfo
    except ModuleNotFoundError as exc:
        raise ConversionError(
            f"Missing Python dependency: {exc.name}. Install with: pip install -e 'packages/markitdown[all]'"
        ) from exc

    return MarkItDown, StreamInfo


def parse_multipart(body: bytes, content_type: str) -> tuple[dict[str, str], list[dict]]:
    raw = (
        f"Content-Type: {content_type}\r\n"
        f"Content-Length: {len(body)}\r\n"
        "\r\n"
    ).encode("utf-8") + body
    message = BytesParser(policy=policy.default).parsebytes(raw)
    if not message.is_multipart():
        raise ConversionError("Expected multipart form data.")

    fields: dict[str, str] = {}
    files: list[dict] = []
    for part in message.iter_parts():
        disposition = part.get_content_disposition()
        if disposition != "form-data":
            continue

        name = part.get_param("name", header="content-disposition")
        if not name:
            continue

        filename = part.get_filename()
        payload = part.get_payload(decode=True) or b""
        if filename is None:
            charset = part.get_content_charset() or "utf-8"
            fields[name] = payload.decode(charset, errors="replace")
        else:
            files.append(
                {
                    "field": name,
                    "filename": os.path.basename(filename),
                    "content_type": part.get_content_type(),
                    "content": payload,
                }
            )

    return fields, files


def build_stream_info(fields: dict[str, str], StreamInfo):
    extension = normalize_extension(fields.get("extension"))
    mime_type = normalize_mime_type(fields.get("mimeType"))
    charset = normalize_charset(fields.get("charset"))
    if extension is None and mime_type is None and charset is None:
        return None
    return StreamInfo(extension=extension, mimetype=mime_type, charset=charset)


def convert_request(fields: dict[str, str], files: list[dict]) -> dict:
    MarkItDown, StreamInfo = load_markitdown()

    enable_plugins = fields.get("usePlugins") == "true"
    keep_data_uris = fields.get("keepDataUris") == "true"
    source_type = fields.get("sourceType", "file")
    source_value = fields.get("sourceValue", "").strip()
    stream_info = build_stream_info(fields, StreamInfo)

    markitdown = MarkItDown(enable_plugins=enable_plugins)

    if source_type == "file":
        uploads = [file for file in files if file["field"] == "file"]
        if not uploads or not uploads[0]["content"]:
            raise ConversionError("Choose a file to convert.")

        upload = uploads[0]
        suffix = Path(upload["filename"]).suffix or normalize_extension(fields.get("extension")) or ""
        tmp_path = None
        try:
            with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tmp:
                tmp.write(upload["content"])
                tmp_path = tmp.name
            result = markitdown.convert(
                tmp_path,
                stream_info=stream_info,
                keep_data_uris=keep_data_uris,
            )
        finally:
            if tmp_path and os.path.exists(tmp_path):
                os.unlink(tmp_path)
        source_name = upload["filename"] or "upload"
    elif source_type in {"url", "path"}:
        if not source_value:
            raise ConversionError(f"Enter a {source_type} to convert.")
        result = markitdown.convert(
            source_value,
            stream_info=stream_info,
            keep_data_uris=keep_data_uris,
        )
        source_name = source_value
    else:
        raise ConversionError(f"Unsupported source type: {source_type}")

    markdown = getattr(result, "markdown", None) or getattr(result, "text_content", "")
    return {
        "id": str(uuid.uuid4()),
        "sourceName": source_name,
        "markdown": markdown,
        "bytes": len(markdown.encode("utf-8")),
        "characters": len(markdown),
        "lines": markdown.count("\n") + (1 if markdown else 0),
    }


class MarkItDownUIHandler(SimpleHTTPRequestHandler):
    server_version = "MarkItDownUI/1.0"

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(STATIC_ROOT), **kwargs)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == "/api/health":
            self.write_json(
                {
                    "ok": True,
                    "python": sys.version.split()[0],
                    "repoRoot": str(REPO_ROOT),
                }
            )
            return
        if parsed.path == "/":
            self.path = "/index.html"
        super().do_GET()

    def do_POST(self):
        parsed = urlparse(self.path)
        if parsed.path != "/api/convert":
            self.send_error(HTTPStatus.NOT_FOUND, "Not found")
            return

        try:
            content_type = self.headers.get("Content-Type", "")
            content_length = int(self.headers.get("Content-Length", "0"))
            if content_length <= 0:
                raise ConversionError("Empty request body.")
            body = self.rfile.read(content_length)
            fields, files = parse_multipart(body, content_type)
            self.write_json({"ok": True, "result": convert_request(fields, files)})
        except ConversionError as exc:
            self.write_json({"ok": False, "error": str(exc)}, status=400)
        except Exception as exc:
            traceback.print_exc()
            self.write_json({"ok": False, "error": str(exc)}, status=500)

    def write_json(self, payload: dict, status: int = 200):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        sys.stderr.write("[%s] %s\n" % (self.log_date_time_string(), format % args))


def main():
    import argparse

    parser = argparse.ArgumentParser(description="Run the local MarkItDown web UI.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", default=8765, type=int)
    args = parser.parse_args()

    mimetypes.add_type("application/javascript", ".js")
    server = ThreadingHTTPServer((args.host, args.port), MarkItDownUIHandler)
    url = f"http://{args.host}:{args.port}"
    print(f"MarkItDown UI running at {url}")
    print("Press Ctrl+C to stop.")
    server.serve_forever()


if __name__ == "__main__":
    main()
