"""Stands in for Audiveris in the wrapper tests. FAKE_AUDIVERIS holds a JSON scenario:
lines (log lines; {out} and {stem} are replaced), files (name -> text written to the output folder),
copies (name -> path of a file copied into the output folder), exit (exit code), sleep (seconds before
writing the files and exiting), log_only (write lines only to <stem>-<time>.log), min_width (a PNG narrower than
this is refused as Audiveris refuses a too low interline: it logs why and exits 1 without writing the files),
step_timeout (a step needs this many seconds: with a lower -constant sheetStepTimeOut, default 120, it logs the
step timeout and exits 1 without writing the files).
It records its argv in argv.json in the output folder."""

import json
import os
import shutil
import struct
import sys
import time
from pathlib import Path


def main() -> int:
    scenario = json.loads(os.environ["FAKE_AUDIVERIS"])
    args = sys.argv[1:]
    out = Path(args[args.index("-output") + 1])
    source = Path(args[args.index("--") + 1])
    stem = source.stem
    out.mkdir(parents=True, exist_ok=True)
    (out / "argv.json").write_text(json.dumps(args), encoding="utf-8")
    lines = [line.format(out=out, stem=stem) for line in scenario.get("lines", [])]
    if (width := png_width(source)) is not None and width < scenario.get(
        "min_width", 0
    ):
        print(f"WARN  [{stem}] SheetStub 99 | {stem}", flush=True)
        print(" With a too low interline value of 4 pixels,", flush=True)
        print(" or the picture resolution is too low (try 300 DPI).", flush=True)
        (out / f"{stem}.omr").write_text("book", encoding="utf-8")
        return 1
    if (needed := scenario.get("step_timeout")) and step_limit(args) < needed:
        print(
            f"WARN  [{stem}] SheetStub 512 | Timeout {step_limit(args)} seconds for step BEAMS",
            flush=True,
        )
        (out / f"{stem}.omr").write_text("book", encoding="utf-8")
        return 1
    log = out / f"{stem}-20261129T1200.log" if scenario.get("log_only") else None
    if log:
        log.write_text("\n".join(lines) + "\n", encoding="utf-8")
    else:
        for line in lines:
            print(line, flush=True)
    time.sleep(scenario.get("sleep", 0))
    for name, text in scenario.get("files", {}).items():
        (out / name.format(stem=stem)).write_text(text, encoding="utf-8")
    for name, path in scenario.get("copies", {}).items():
        shutil.copyfile(path, out / name.format(stem=stem))
    return scenario.get("exit", 0)


def step_limit(args: list[str]) -> int:
    """The -constant org.audiveris.omr.Main.sheetStepTimeOut=N value, else Audiveris's default 120."""
    for a, b in zip(args, args[1:], strict=False):
        if a == "-constant" and b.startswith(
            "org.audiveris.omr.Main.sheetStepTimeOut="
        ):
            return int(b.split("=", 1)[1])
    return 120


def png_width(path: Path) -> int | None:
    head = path.read_bytes()[:24]
    if head[:8] != b"\x89PNG\r\n\x1a\n" or len(head) < 24:
        return None
    return struct.unpack(">I", head[16:20])[0]


if __name__ == "__main__":
    sys.exit(main())
