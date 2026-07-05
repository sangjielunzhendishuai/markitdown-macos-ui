#!/usr/bin/env python3
"""Native desktop UI for MarkItDown."""

from __future__ import annotations

import codecs
import json
import os
import sys
import subprocess
import threading
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, ttk
from typing import Optional


REPO_ROOT = Path(__file__).resolve().parents[1]
WORKER = REPO_ROOT / "ui" / "convert_worker.py"
WORKER_PYTHON = REPO_ROOT / ".venv" / "bin" / "python"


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


class MarkItDownDesktop(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("MarkItDown")
        self.geometry("1120x720")
        self.minsize(880, 560)

        self.source_type = tk.StringVar(value="file")
        self.source_value = tk.StringVar()
        self.extension = tk.StringVar()
        self.mime_type = tk.StringVar()
        self.charset = tk.StringVar()
        self.keep_data_uris = tk.BooleanVar(value=False)
        self.use_plugins = tk.BooleanVar(value=False)
        self.status = tk.StringVar(value="Ready")
        self.lines = tk.StringVar(value="0")
        self.characters = tk.StringVar(value="0")
        self.bytes = tk.StringVar(value="0")
        self.current_markdown = ""
        self.current_source_name = "converted"

        self.configure(bg="#f6f5ef")
        self._build_styles()
        self._build_layout()
        self._update_source_controls()

    def _build_styles(self):
        style = ttk.Style(self)
        style.theme_use("clam")
        style.configure("Sidebar.TFrame", background="#eef2ef")
        style.configure("Workspace.TFrame", background="#f6f5ef")
        style.configure("Panel.TFrame", background="#eef2ef")
        style.configure("TLabel", background="#eef2ef", foreground="#1d2328")
        style.configure("Muted.TLabel", background="#eef2ef", foreground="#667078")
        style.configure("Workspace.TLabel", background="#f6f5ef", foreground="#1d2328")
        style.configure("Primary.TButton", padding=(14, 10), font=("TkDefaultFont", 12, "bold"))
        style.configure("Tool.TButton", padding=(10, 8))
        style.configure("Stats.TLabel", background="#ffffff", foreground="#1d2328", padding=(14, 10))

    def _build_layout(self):
        self.columnconfigure(1, weight=1)
        self.rowconfigure(0, weight=1)

        sidebar = ttk.Frame(self, style="Sidebar.TFrame", padding=24)
        sidebar.grid(row=0, column=0, sticky="nsew")
        sidebar.columnconfigure(0, weight=1)

        workspace = ttk.Frame(self, style="Workspace.TFrame", padding=24)
        workspace.grid(row=0, column=1, sticky="nsew")
        workspace.columnconfigure(0, weight=1)
        workspace.rowconfigure(3, weight=1)

        title = ttk.Label(sidebar, text="MarkItDown", font=("TkDefaultFont", 22, "bold"))
        title.grid(row=0, column=0, sticky="w")
        subtitle = ttk.Label(
            sidebar,
            text="Convert files, URLs, and local paths to Markdown",
            style="Muted.TLabel",
        )
        subtitle.grid(row=1, column=0, sticky="w", pady=(4, 22))

        source_label = ttk.Label(sidebar, text="Input source", font=("TkDefaultFont", 11, "bold"))
        source_label.grid(row=2, column=0, sticky="w")

        source_tabs = ttk.Frame(sidebar, style="Panel.TFrame")
        source_tabs.grid(row=3, column=0, sticky="ew", pady=(8, 12))
        for index, (label, value) in enumerate((("File", "file"), ("URL", "url"), ("Path", "path"))):
            button = ttk.Radiobutton(
                source_tabs,
                text=label,
                value=value,
                variable=self.source_type,
                command=self._update_source_controls,
            )
            button.grid(row=0, column=index, sticky="ew", padx=(0 if index == 0 else 6, 0))
            source_tabs.columnconfigure(index, weight=1)

        self.file_row = ttk.Frame(sidebar, style="Panel.TFrame")
        self.file_row.grid(row=4, column=0, sticky="ew")
        self.file_entry = ttk.Entry(self.file_row, textvariable=self.source_value)
        self.file_entry.grid(row=0, column=0, sticky="ew")
        self.file_row.columnconfigure(0, weight=1)
        ttk.Button(self.file_row, text="Browse", command=self._choose_file).grid(row=0, column=1, padx=(8, 0))

        self.source_entry = ttk.Entry(sidebar, textvariable=self.source_value)
        self.source_entry.grid(row=5, column=0, sticky="ew")

        options = ttk.LabelFrame(sidebar, text="Options", padding=12)
        options.grid(row=6, column=0, sticky="ew", pady=(18, 0))
        options.columnconfigure(0, weight=1)
        options.columnconfigure(1, weight=1)

        ttk.Label(options, text="Extension hint").grid(row=0, column=0, sticky="w")
        ttk.Label(options, text="MIME type").grid(row=0, column=1, sticky="w", padx=(10, 0))
        ttk.Entry(options, textvariable=self.extension).grid(row=1, column=0, sticky="ew", pady=(4, 10))
        ttk.Entry(options, textvariable=self.mime_type).grid(row=1, column=1, sticky="ew", padx=(10, 0), pady=(4, 10))
        ttk.Label(options, text="Charset").grid(row=2, column=0, sticky="w")
        ttk.Entry(options, textvariable=self.charset).grid(row=3, column=0, sticky="ew", pady=(4, 10))
        ttk.Checkbutton(options, text="Keep data URIs", variable=self.keep_data_uris).grid(
            row=3, column=1, sticky="w", padx=(10, 0), pady=(4, 10)
        )
        ttk.Checkbutton(options, text="Enable installed plugins", variable=self.use_plugins).grid(
            row=4, column=0, columnspan=2, sticky="w"
        )

        self.convert_button = ttk.Button(
            sidebar,
            text="Convert",
            style="Primary.TButton",
            command=self._start_convert,
        )
        self.convert_button.grid(row=7, column=0, sticky="ew", pady=(18, 0))

        status = ttk.Label(sidebar, textvariable=self.status, style="Muted.TLabel", wraplength=310)
        status.grid(row=8, column=0, sticky="ew", pady=(16, 0))

        header = ttk.Frame(workspace, style="Workspace.TFrame")
        header.grid(row=0, column=0, sticky="ew")
        header.columnconfigure(0, weight=1)
        ttk.Label(
            header,
            text="Markdown Output",
            style="Workspace.TLabel",
            font=("TkDefaultFont", 20, "bold"),
        ).grid(row=0, column=0, sticky="w")
        ttk.Button(header, text="Copy", style="Tool.TButton", command=self._copy_output).grid(row=0, column=1, padx=(8, 0))
        ttk.Button(header, text="Save .md", style="Tool.TButton", command=self._save_output).grid(row=0, column=2, padx=(8, 0))

        stats = ttk.Frame(workspace, style="Workspace.TFrame")
        stats.grid(row=1, column=0, sticky="ew", pady=(18, 14))
        for index, (label, variable) in enumerate((("Lines", self.lines), ("Characters", self.characters), ("Bytes", self.bytes))):
            frame = ttk.Frame(stats, padding=10)
            frame.grid(row=0, column=index, sticky="ew", padx=(0 if index == 0 else 10, 0))
            stats.columnconfigure(index, weight=1)
            ttk.Label(frame, textvariable=variable, font=("TkDefaultFont", 16, "bold"), background="#ffffff").pack(anchor="w")
            ttk.Label(frame, text=label, foreground="#667078", background="#ffffff").pack(anchor="w")

        self.output = tk.Text(
            workspace,
            wrap="word",
            undo=True,
            bg="#ffffff",
            fg="#142026",
            insertbackground="#142026",
            relief="solid",
            borderwidth=1,
            padx=16,
            pady=14,
            font=("Menlo", 13),
        )
        self.output.grid(row=3, column=0, sticky="nsew")

    def _update_source_controls(self):
        source_type = self.source_type.get()
        if source_type == "file":
            self.source_entry.grid_remove()
            self.file_row.grid()
        else:
            self.file_row.grid_remove()
            self.source_entry.grid()
            self.source_entry.configure(
                foreground="#1d2328",
            )
        self.source_value.set("")

    def _choose_file(self):
        path = filedialog.askopenfilename(title="Choose a file")
        if path:
            self.source_value.set(path)

    def _start_convert(self):
        self.status.set("Converting...")
        self.convert_button.configure(state="disabled")
        thread = threading.Thread(target=self._convert, daemon=True)
        thread.start()

    def _convert(self):
        try:
            result = self._run_conversion()
            self.after(0, lambda: self._show_result(result))
        except Exception as exc:
            message = str(exc)
            self.after(0, lambda: self._show_error(message))

    def _run_conversion(self):
        if not WORKER_PYTHON.exists():
            raise ConversionError("Virtual environment not found. Run setup first.")

        payload = {
            "source_type": self.source_type.get(),
            "source": self.source_value.get().strip(),
            "extension": self.extension.get(),
            "mime_type": self.mime_type.get(),
            "charset": self.charset.get(),
            "keep_data_uris": self.keep_data_uris.get(),
            "use_plugins": self.use_plugins.get(),
        }
        if payload["source_type"] == "file" and payload["source"] and not os.path.isfile(payload["source"]):
            raise ConversionError("The selected file does not exist.")

        completed = subprocess.run(
            [str(WORKER_PYTHON), str(WORKER)],
            input=json.dumps(payload),
            text=True,
            capture_output=True,
            cwd=str(REPO_ROOT),
        )
        try:
            response = json.loads(completed.stdout)
        except json.JSONDecodeError as exc:
            details = completed.stderr.strip() or completed.stdout.strip()
            raise ConversionError(details or "Conversion worker did not return valid JSON.") from exc
        if completed.returncode != 0 or not response.get("ok"):
            raise ConversionError(response.get("error") or completed.stderr.strip() or "Conversion failed.")
        return response["result"]

    def _show_result(self, result):
        self.current_markdown = result["markdown"]
        self.current_source_name = result["source_name"]
        self.output.delete("1.0", tk.END)
        self.output.insert("1.0", self.current_markdown)
        self.lines.set(str(result["lines"]))
        self.characters.set(str(result["characters"]))
        self.bytes.set(str(result["bytes"]))
        self.status.set(f"Converted: {self.current_source_name}")
        self.convert_button.configure(state="normal")

    def _show_error(self, message):
        self.status.set(message)
        self.convert_button.configure(state="normal")
        messagebox.showerror("MarkItDown", message)

    def _copy_output(self):
        text = self.output.get("1.0", tk.END).rstrip("\n")
        self.clipboard_clear()
        self.clipboard_append(text)
        self.status.set("Copied Markdown to clipboard.")

    def _save_output(self):
        text = self.output.get("1.0", tk.END).rstrip("\n")
        if not text:
            messagebox.showinfo("MarkItDown", "There is no Markdown to save.")
            return
        default_name = Path(self.current_source_name).stem or "converted"
        path = filedialog.asksaveasfilename(
            title="Save Markdown",
            defaultextension=".md",
            initialfile=f"{default_name}.md",
            filetypes=(("Markdown", "*.md"), ("Text", "*.txt"), ("All files", "*.*")),
        )
        if not path:
            return
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
        self.status.set(f"Saved: {path}")


def main():
    app = MarkItDownDesktop()
    app.mainloop()


if __name__ == "__main__":
    main()
