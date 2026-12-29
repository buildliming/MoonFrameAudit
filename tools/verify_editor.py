"""Exercise unsaved document diagnostics with all MoonBit sources open at once."""

import json
import os
from pathlib import Path
import queue
import shutil
import subprocess
import sys
from tempfile import TemporaryFile
from threading import Thread
from time import monotonic
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parents[1]
PACKAGES = (".", *sorted(p.parent.name for p in ROOT.glob("*/moon.pkg")
                         if not p.parent.name.startswith(".")), "cmd/audit")
PROBE = "moonframeaudit_missing_probe_value"


def version(command):
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, check=True)
    return result.stdout.split()[0]


def receive(stream, messages):
    try:
        while True:
            headers = {}
            while (line := stream.readline()) not in (b"\r\n", b"\n"):
                if not line:
                    return
                key, value = line.decode("ascii").split(":", 1)
                headers[key.lower()] = value.strip()
            messages.put(json.loads(stream.read(int(headers["content-length"]))))
    finally:
        messages.put(None)


def run(server):
    messages = queue.Queue()
    Thread(target=receive, args=(server.stdout, messages), daemon=True).start()
    diagnostics = {}

    def send(method, params=None, request_id=None):
        message = {"jsonrpc": "2.0", "method": method}
        if request_id is not None:
            message["id"] = request_id
        if params is not None:
            message["params"] = params
        body = json.dumps(message).encode()
        server.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
        server.stdin.flush()

    def wait_for(test, description):
        end = monotonic() + 45
        while monotonic() < end:
            try:
                msg = messages.get(timeout=max(0, end - monotonic()))
            except queue.Empty:
                break
            if msg is None:
                raise RuntimeError("Language server exited before " + description)
            if "error" in msg:
                raise RuntimeError(msg["error"])
            if msg.get("method") == "textDocument/publishDiagnostics":
                payload = msg["params"]
                path = unquote(urlparse(payload["uri"]).path)
                diagnostics[path] = [d for d in payload["diagnostics"] if d.get("severity", 1) <= 2]
            if test(msg):
                return
        raise RuntimeError("Timed out waiting for " + description)

    send("initialize", {"processId": os.getpid(), "rootUri": ROOT.as_uri(),
                        "workspaceFolders": [{"name": ROOT.name, "uri": ROOT.as_uri()}],
                        "capabilities": {"textDocument": {"publishDiagnostics": {}}}}, 1)
    wait_for(lambda m: m.get("id") == 1, "initialization")
    send("initialized", {})
    documents = {}
    for package in PACKAGES:
        for path in sorted((ROOT / package).glob("*.mbt")):
            text = path.read_text(encoding="utf-8")
            documents[path] = text
            send("textDocument/didOpen", {"textDocument": {
                "uri": path.as_uri(), "languageId": "moonbit", "version": 1, "text": text}})
    print(f"Opened {len(documents)} MoonBit source files together.")

    for package in PACKAGES:
        path = next(p for p in documents if p.parent == ROOT / package)
        relative = path.relative_to(ROOT).as_posix()
        original = documents[path]

        def edit(number, text):
            send("textDocument/didChange", {
                "textDocument": {"uri": path.as_uri(), "version": number},
                "contentChanges": [{"text": text}]})

        def file_problems():
            return next((items for name, items in diagnostics.items()
                         if name.endswith("/" + relative)), None)

        # Only the LSP buffer changes. A silent compiler crash must fail the check.
        edit(2, original + "\n///|\nfn editor_probe() -> Int32 { " + PROBE + " }\n")
        wait_for(lambda _: any(PROBE in d["message"] and d["severity"] == 1
                               for d in file_problems() or []), "an error in " + relative)
        edit(3, original)
        wait_for(lambda _: file_problems() == [], "diagnostic clearance in " + relative)
        print("Reported and cleared the probe in", relative)
    send("shutdown", request_id=2)
    wait_for(lambda m: m.get("id") == 2, "shutdown")
    send("exit")
    if server.wait(timeout=10):
        raise RuntimeError("Language server failed during shutdown")
    remaining = {p: ds for p, ds in diagnostics.items() if ds}
    if remaining:
        raise RuntimeError(remaining)


def main():
    compiler = version(["moonc", "-v"])
    lsp = version(["moon-lsp", "--version"])
    print(f"moonc {compiler}, moon-lsp {lsp}")
    if lsp != compiler:
        raise SystemExit("Use matching MoonBit compiler and language server versions.")
    home = Path(shutil.which("moon")).resolve().parent.parent
    env = dict(os.environ, MOON_HOME=str(home), log_level="info")
    with TemporaryFile() as log:
        with subprocess.Popen(["moon-lsp", "--stdio"], cwd=ROOT, env=env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log) as server:
            try:
                run(server)
            except BaseException:
                if server.poll() is None:
                    server.kill()
                    server.wait()
                log.seek(0)
                print(log.read().decode(errors="replace")[-3000:], file=sys.stderr)
                raise
    print("Editor checks passed.")


if __name__ == "__main__":
    main()
