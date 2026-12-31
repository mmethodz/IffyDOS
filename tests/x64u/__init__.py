"""Step the same native board used by the standalone X64U desktop."""
import json
import os
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[2]


def build(checkout, directory=None, toolchain=None, offline=True):
    """Build the probe using a local X64U checkout without modifying that checkout."""
    checkout = Path(checkout).resolve(strict=True)
    directory = Path(directory or ROOT / "build/x64u-probe").resolve()
    directory.mkdir(parents=True, exist_ok=True)
    board = checkout / "crates/board"
    if not (board / "Cargo.toml").is_file():
        raise ValueError(f"Missing X64U board crate in {checkout}")
    manifest = (
        '[package]\nname = "iffydos-x64u-probe"\nversion = "0.1.0"\nedition = "2024"\n'
        '[workspace]\n'
        '[[bin]]\nname = "iffydos-x64u-probe"\npath = ' + json.dumps(str(Path(__file__).with_name("runner.rs"))) + '\n'
        '[dependencies]\nx64u-board = { path = ' + json.dumps(str(board)) + ' }\n'
        'serde_json = "=1.0.145"\n'
    )
    path = directory / "Cargo.toml"
    path.write_text(manifest, encoding="utf-8")
    args = ["cargo"]
    if toolchain:
        args.append("+" + toolchain)
    args.extend(["build", "--release", "--manifest-path", str(path)])
    if offline:
        args.append("--offline")
    subprocess.run(args, check=True, cwd=directory)
    return directory / "target/release" / ("iffydos-x64u-probe.exe" if os.name == "nt" else "iffydos-x64u-probe")


class X64U:
    def __init__(self, roms, disk=None, ntsc=False, executable=None, stock=False):
        executable = executable or ROOT / "build/x64u-probe/target/release" / (
            "iffydos-x64u-probe.exe" if os.name == "nt" else "iffydos-x64u-probe")
        args = [str(executable), str(Path(roms).resolve())]
        if disk:
            args.append(str(Path(disk).resolve()))
        if ntsc:
            args.append("--ntsc")
        if stock:
            args.append("--c64")
        self.proc = subprocess.Popen(
            args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        first = self.proc.stdout.readline()
        if not first:
            self.proc.wait(timeout=10)
            raise RuntimeError(f"X64U helper terminated with status {self.proc.returncode}")
        if not json.loads(first).get("started"):
            self.close()
            raise RuntimeError(first)
        self.last = None

    def call(self, op, **args):
        self.proc.stdin.write(json.dumps({"op": op, **args}) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            raise RuntimeError("X64U helper closed its output")
        self.last = json.loads(line)
        if "error" in self.last:
            raise RuntimeError(self.last["error"])
        return self.last

    def until(self, text="READY.", frames=5000, batch=10, ready=True):
        for _ in range(0, frames, batch):
            state = self.call("step", frames=batch)
            if text in state["screen"] and (not ready or state["screen"].endswith("READY.")):
                return state
        raise TimeoutError(self.last)

    def type(self, line):
        self.call("type", text=line + "\n")

    def tap(self, key):
        return self.call("tap", code=key)

    def screenshot(self, path):
        from PIL import Image
        path = Path(path).resolve()
        frame = self.call("capture", path=str(path.with_suffix(".u4")))
        raw = path.with_suffix(".u4").read_bytes()
        if len(raw) * 2 != frame["width"] * frame["height"] or not frame["height"]:
            raise RuntimeError("The X64U palette frame has invalid dimensions")
        pixels = bytes(v for b in raw for v in (b & 15, b >> 4))
        img = Image.frombytes("P", (frame["width"], frame["height"]), pixels)
        img.putpalette([v for rgba in frame["palette"] for v in rgba[:3]])
        img.convert("RGB").save(path)
        return frame

    def close(self):
        if self.proc.poll() is None:
            self.proc.stdin.write('{"op":"quit"}\n')
            self.proc.stdin.flush()
        self.proc.wait(timeout=10)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()
