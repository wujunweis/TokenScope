"""Build portable, architecture-checked Windows ZIPs from the Go module."""

import hashlib
import os
from pathlib import Path
import struct
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parent.parent
CLIENT = ROOT / "Windows"
OUT = ROOT / ".build" / "Windows"


def go(env, *args):
    return subprocess.check_output(
        ["go", *args], cwd=CLIENT, env=env, encoding="utf-8"
    ).strip()


def notices(env):
    goroot = Path(go(env, "env", "GOROOT"))
    # Homebrew keeps the Go license next to its libexec directory.
    license_file = goroot / "LICENSE"
    if not license_file.is_file() and goroot.name == "libexec":
        license_file = goroot.parent / "LICENSE"
    yield "Go/LICENSE", license_file
    template = "{{if .Module}}{{.Module.Path}}|{{.Module.Dir}}{{end}}"
    for line in sorted(set(go(env, "list", "-deps", "-f", template, ".").splitlines())):
        if not line:
            continue
        module, path = line.split("|", 1)
        directory = Path(path)
        if directory.resolve() == CLIENT:
            continue
        files = [f for f in directory.iterdir() if f.is_file()
                 and f.name.upper().startswith(("LICENSE", "COPYRIGHT", "NOTICE"))]
        if not files:
            raise RuntimeError(f"No license found for {module}")
        for file in sorted(files):
            yield f"{module}/{file.name}", file
        if module == "github.com/jchv/go-webview2":
            yield "WebView2Loader/LICENSE.txt", directory / "webviewloader/sdk/LICENSE.txt"


def verify_pe(data, machine):
    offset, = struct.unpack_from("<I", data, 0x3C)
    signature, cpu = struct.unpack_from("<4sH", data, offset)
    subsystem, = struct.unpack_from("<H", data, offset + 24 + 68)
    if data[:2] != b"MZ" or signature != b"PE\0\0" or cpu != machine or subsystem != 2:
        raise RuntimeError("Expected a Windows GUI binary for the requested architecture")


def package(arch, name, machine):
    env = dict(os.environ, CGO_ENABLED="0", GOOS="windows", GOARCH=arch)
    exe = OUT / name / "TokenScope.exe"
    exe.parent.mkdir(parents=True, exist_ok=True)
    go(env, "build", "-trimpath", "-buildvcs=false", "-ldflags=-H=windowsgui -s -w",
       "-o", str(exe), ".")
    verify_pe(exe.read_bytes(), machine)
    target = OUT / f"TokenScope-windows-{name}.zip"
    with ZipFile(target, "w", compression=ZIP_DEFLATED) as archive:
        archive.write(exe, "TokenScope.exe")
        archive.write(ROOT / "README.md", "README.md")
        for entry, path in notices(env):
            archive.write(path, "Notices/" + entry)
    with ZipFile(target) as archive:
        if archive.testzip() is not None:
            raise RuntimeError(f"Damaged package {target}")
        verify_pe(archive.read("TokenScope.exe"), machine)
    print(hashlib.sha256(target.read_bytes()).hexdigest(), target.name, flush=True)


if __name__ == "__main__":
    go(os.environ, "generate", "icon.go")
    package("amd64", "x64", 0x8664)
    package("arm64", "arm64", 0xAA64)
