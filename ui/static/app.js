const form = document.querySelector("#convert-form");
const sourceTypeInput = document.querySelector("#source-type");
const sourceValueInput = document.querySelector("#source-value");
const textSourceWrap = document.querySelector("#text-source-wrap");
const fileDrop = document.querySelector("#file-drop");
const fileInput = document.querySelector("#file-input");
const fileName = document.querySelector("#file-name");
const statusBox = document.querySelector(".status-box");
const statusText = document.querySelector("#status-text");
const output = document.querySelector("#markdown-output");
const outputTitle = document.querySelector("#output-title");
const lineCount = document.querySelector("#line-count");
const charCount = document.querySelector("#char-count");
const byteCount = document.querySelector("#byte-count");
const copyButton = document.querySelector("#copy-button");
const downloadButton = document.querySelector("#download-button");
const convertButton = document.querySelector("#convert-button");

let currentMarkdown = "";
let currentSourceName = "converted.md";

function setStatus(message, state = "ready") {
  statusText.textContent = message;
  statusBox.classList.toggle("busy", state === "busy");
  statusBox.classList.toggle("error", state === "error");
}

function setSourceType(type) {
  sourceTypeInput.value = type;
  document.querySelectorAll(".segment").forEach((button) => {
    button.classList.toggle("active", button.dataset.source === type);
  });
  fileDrop.classList.toggle("hidden", type !== "file");
  textSourceWrap.classList.toggle("hidden", type === "file");
  sourceValueInput.placeholder = type === "url" ? "https://example.com/file.pdf" : "/Users/you/document.pdf";
}

function updateFileName() {
  const file = fileInput.files[0];
  fileName.textContent = file ? file.name : "选择文件";
}

function updateOutput(result) {
  currentMarkdown = result.markdown || "";
  currentSourceName = result.sourceName || "converted";
  output.value = currentMarkdown;
  outputTitle.textContent = currentSourceName;
  lineCount.textContent = String(result.lines || 0);
  charCount.textContent = String(result.characters || 0);
  byteCount.textContent = String(result.bytes || 0);
  copyButton.disabled = currentMarkdown.length === 0;
  downloadButton.disabled = currentMarkdown.length === 0;
}

function downloadMarkdown() {
  const blob = new Blob([currentMarkdown], { type: "text/markdown;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  const base = currentSourceName.split(/[\\/]/).pop().replace(/\.[^.]+$/, "") || "converted";
  anchor.href = url;
  anchor.download = `${base}.md`;
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  URL.revokeObjectURL(url);
}

document.querySelectorAll(".segment").forEach((button) => {
  button.addEventListener("click", () => setSourceType(button.dataset.source));
});

fileInput.addEventListener("change", updateFileName);

["dragenter", "dragover"].forEach((eventName) => {
  fileDrop.addEventListener(eventName, (event) => {
    event.preventDefault();
    fileDrop.classList.add("drag-over");
  });
});

["dragleave", "drop"].forEach((eventName) => {
  fileDrop.addEventListener(eventName, (event) => {
    event.preventDefault();
    fileDrop.classList.remove("drag-over");
  });
});

fileDrop.addEventListener("drop", (event) => {
  const file = event.dataTransfer.files[0];
  if (!file) return;
  const transfer = new DataTransfer();
  transfer.items.add(file);
  fileInput.files = transfer.files;
  updateFileName();
});

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  setStatus("转换中", "busy");
  convertButton.disabled = true;

  try {
    const payload = new FormData(form);
    for (const key of ["usePlugins", "keepDataUris"]) {
      payload.set(key, form.elements[key].checked ? "true" : "false");
    }

    const response = await fetch("/api/convert", {
      method: "POST",
      body: payload,
    });
    const data = await response.json();
    if (!response.ok || !data.ok) {
      throw new Error(data.error || `Request failed with ${response.status}`);
    }

    updateOutput(data.result);
    setStatus("转换完成");
  } catch (error) {
    setStatus(error.message, "error");
  } finally {
    convertButton.disabled = false;
  }
});

copyButton.addEventListener("click", async () => {
  await navigator.clipboard.writeText(currentMarkdown);
  setStatus("已复制");
});

downloadButton.addEventListener("click", downloadMarkdown);

setSourceType("file");
