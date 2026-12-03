"""Convert a score image or PDF to MusicXML with Audiveris.

Audiveris (https://github.com/Audiveris/audiveris, AGPL-3.0) is an external program that the user installs;
this script only runs it, so nothing of Audiveris is bundled or linked. Python 3.10+, standard library only.

Usage:
    python tools/omr/omr.py SCORE.png [--output DIR] [--audiveris PATH] [--timeout SECONDS] [--json]
    python tools/omr/omr.py --locate [--json]

With --json, stdout is JSON Lines: {"event": "progress", ...} while Audiveris works, then one
{"event": "result", ...} line (see README.md). Exit codes: 0 converted, 1 recognition failed or produced
nothing, 2 bad input, 3 Audiveris not found, 4 timed out.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from collections.abc import Callable, Iterable, Mapping
from pathlib import Path

INPUT_TYPES = (".png", ".jpg", ".jpeg", ".pdf", ".tif", ".tiff")
OUTPUT_TYPES = (".mxl", ".musicxml", ".xml")
# Audiveris' transcription steps, in order (StepMonitoring logs each one per sheet).
STEPS = (
    "LOAD",
    "BINARY",
    "SCALE",
    "GRID",
    "HEADERS",
    "STEM_SEEDS",
    "BEAMS",
    "LEDGERS",
    "HEADS",
    "STEMS",
    "REDUCTION",
    "CUE_BEAMS",
    "TEXTS",
    "MEASURES",
    "CHORDS",
    "CURVES",
    "SYMBOLS",
    "LINKS",
    "RHYTHMS",
    "PAGE",
)
RELEASES = "https://github.com/Audiveris/audiveris/releases"
INSTALL_HINT = (
    "Audiveris was not found. Install Audiveris 5.11 or later (free, open source) from "
    f"{RELEASES}: on Windows run Audiveris-<version>-windowsConsole-x86_64.msi (it includes Java). "
    "If you installed it somewhere else, set the AUDIVERIS environment variable to the full path "
    "of Audiveris.exe."
)
OCR_WARNING = (
    "Audiveris has no OCR language installed, so titles, lyrics and text directions are not read "
    "(the notes are not affected)."
)

EXIT_OK, EXIT_FAILED, EXIT_BAD_INPUT, EXIT_MISSING, EXIT_TIMEOUT = 0, 1, 2, 3, 4
EXIT_CODES = {
    "ok": EXIT_OK,
    "failed": EXIT_FAILED,
    "no-output": EXIT_FAILED,
    "low-resolution": EXIT_FAILED,
    "step-timeout": EXIT_FAILED,
    "bad-input": EXIT_BAD_INPUT,
    "audiveris-missing": EXIT_MISSING,
    "timeout": EXIT_TIMEOUT,
}

LINE = re.compile(
    r"^(?P<level>TRACE|DEBUG|INFO|WARN|ERROR|SEVERE)\s+\[(?P<tag>[^\]]*)\]\s+"
    r"(?P<source>\S+)\s+\d+\s*\|\s?(?P<msg>.*)$"
)
SHEETS = re.compile(r"^(\d+) sheets? in ")
EXPORTED = re.compile(r"^Score \S.* exported to (?P<path>.+)$")
MOVEMENT = re.compile(r"\.mvt(\d+)\.[^.]+$", re.IGNORECASE)
# Audiveris explains a low resolution on the lines after its warning header (the sheet name).
LOW_INTERLINE = re.compile(
    r"too low interline value of (?P<px>\d+) pixels", re.IGNORECASE
)
# Audiveris gives up on a page when one step runs past this constant (120 seconds by default).
STEP_TIMEOUT_CONSTANT = "org.audiveris.omr.Main.sheetStepTimeOut"
STEP_TIMEOUT = re.compile(r"^Timeout (?P<s>\d+) seconds for step (?P<step>\w+)")
OCR_NOISE = ("no installed ocr languages", "collection of supported languages is empty")
# Follow-up lines Audiveris logs after the real cause; shown only when nothing more specific was logged.
GENERIC = (
    "exception occurred",
    "exception on ",
    "exit forced",
    "error in export",
    "sheet removed",
)
ERROR_WORDS = (
    "exception",
    "error",
    "could not",
    "cannot",
    "too large",
    "invalid",
    "failure",
    "no regularly spaced lines",
)
FRIENDLY = (
    (
        "too large image",
        "the image is too large for Audiveris (over 20 megapixels); scan or export at 300 dpi",
    ),
    (
        "no regularly spaced lines",
        "no staff lines were found; is this sheet music? Try a sharper, straighter scan at 300 dpi",
    ),
    ("could not find file", "the file could not be found"),
)


def find_audiveris(
    explicit: str | None = None,
    env: Mapping[str, str] | None = None,
    which: Callable[[str], str | None] = shutil.which,
    is_file: Callable[[str], bool] = os.path.isfile,
    platform: str = sys.platform,
) -> str | None:
    """The Audiveris launcher: --audiveris, else AUDIVERIS (a file or its install folder), else PATH, else the
    installers' default locations. An explicit path that does not exist is not replaced by another one."""
    env = os.environ if env is None else env
    names = (
        ("Audiveris.exe", "bin/Audiveris.bat")
        if platform == "win32"
        else ("Audiveris", "bin/Audiveris", "Contents/MacOS/Audiveris")
    )

    def resolve(path: str) -> str | None:
        if is_file(path):
            return path
        for name in names:
            candidate = os.path.join(path, *name.split("/"))
            if is_file(candidate):
                return candidate
        return None

    if explicit:
        return resolve(explicit)
    if env.get("AUDIVERIS"):
        return resolve(env["AUDIVERIS"])
    for name in ("Audiveris", "audiveris"):
        found = which(name)
        if found:
            return found
    if platform == "win32":
        bases = [
            env.get(k) for k in ("ProgramW6432", "ProgramFiles", "ProgramFiles(x86)")
        ]
        if env.get("LOCALAPPDATA"):
            bases.append(os.path.join(env["LOCALAPPDATA"], "Programs"))
        folders = [os.path.join(b, "Audiveris") for b in bases if b]
    elif platform == "darwin":
        folders = ["/Applications/Audiveris.app"]
    else:
        folders = ["/opt/audiveris", "/usr/local/audiveris"]
    for folder in folders:
        found = resolve(folder)
        if found:
            return found
    return None


class LogParser:
    """Reads Audiveris log lines: progress, exported files, warnings and errors (deduplicated, in order)."""

    def __init__(self) -> None:
        self.recognized = 0
        self.sheets = 0
        self.sheet = 1
        self.step = ""
        self.fraction = 0.0
        self.exported: list[str] = []
        self.warnings: list[str] = []
        self._errors: list[str] = []
        self._generic: list[str] = []
        self._last: tuple[list[str], str] | None = None
        self.interline: int | None = None
        self.step_timeout: dict | None = None

    @property
    def errors(self) -> list[str]:
        return self._errors or self._generic[:1]

    def feed(self, line: str) -> dict | None:
        """Takes one line; returns a progress event when a step starts or a score is exported."""
        match = LINE.match(line.rstrip("\r\n"))
        if not match:
            if (
                low := LOW_INTERLINE.search(line)
            ) is not None and self.interline is None:
                self._low_resolution(int(low.group("px")))
            return None
        self.recognized += 1
        level, tag, source, msg = match.group("level", "tag", "source", "msg")
        msg = msg.strip()
        sheet = self._sheet_of(tag)
        if (m := SHEETS.match(msg)) is not None:
            self.sheets = int(m.group(1))
        if (m := EXPORTED.match(msg)) is not None:
            self.exported.append(m.group("path").strip())
            return self._progress(1.0, "EXPORT")
        if (m := STEP_TIMEOUT.match(msg)) is not None and self.step_timeout is None:
            seconds, step = int(m.group("s")), m.group("step")
            self.step_timeout = {"seconds": seconds, "step": step}
            page = f"Page {sheet}: " if sheet is not None and self.sheets != 1 else ""
            self._errors.insert(
                0, f"{page}Audiveris stopped at step {step} after {seconds} seconds"
            )
            return None
        if level in ("WARN", "ERROR", "SEVERE"):
            self._problem(level, msg, sheet)
        if source == "StepMonitoring" and msg in STEPS:
            if sheet is not None:
                self.sheet = sheet
            total = max(self.sheets, self.sheet, 1)
            done = (self.sheet - 1 + (STEPS.index(msg) + 1) / len(STEPS)) / total
            return self._progress(0.95 * done, msg)
        return None

    def feed_all(self, lines: Iterable[str]) -> list[dict]:
        return [e for e in (self.feed(line) for line in lines) if e is not None]

    @staticmethod
    def _sheet_of(tag: str) -> int | None:
        number = tag.rsplit("#", 1)[1] if "#" in tag else ""
        return int(number) if number.isdigit() else None

    def _progress(self, fraction: float, step: str) -> dict:
        self.fraction = max(self.fraction, min(fraction, 1.0))
        self.step = step
        return {
            "event": "progress",
            "fraction": round(self.fraction, 4),
            "sheet": self.sheet,
            "sheets": self.sheets,
            "step": step,
        }

    def _problem(self, level: str, msg: str, sheet: int | None) -> None:
        lower = msg.lower()
        if any(n in lower for n in OCR_NOISE):
            if OCR_WARNING not in self.warnings:
                self.warnings.append(OCR_WARNING)
            return
        is_error = level != "WARN" or any(w in lower for w in ERROR_WORDS)
        friendly = next((f for key, f in FRIENDLY if key in lower), None)
        generic = friendly is None and any(g in lower for g in GENERIC)
        msg = friendly or msg
        if sheet is not None and self.sheets != 1:
            msg = f"Page {sheet}: {msg}"
        target = (
            self._generic if generic else self._errors if is_error else self.warnings
        )
        if msg not in target:
            target.append(msg)
            self._last = (target, msg)

    def _low_resolution(self, px: int) -> None:
        self.interline = px
        if self._last is not None and self._last[1] in self._last[0]:
            self._last[0].remove(
                self._last[1]
            )  # the header line holds only the sheet name
        self._errors.insert(
            0,
            f"the image resolution is too low: the staff lines are only {px} pixels apart "
            "(Audiveris needs about 20); scan or export at 300 dpi",
        )


def movement_of(path: str | Path) -> int:
    match = MOVEMENT.search(str(path))
    return int(match.group(1)) if match else 1


def collect_outputs(
    output_dir: Path, exported: Iterable[str], started: float
) -> list[dict]:
    """The MusicXML files of this run: those Audiveris says it exported, plus any other score file in
    output_dir written since the run started. Ordered by movement (name.mvt1.mxl, name.mvt2.mxl…)."""
    found: dict[str, Path] = {}
    for path in exported:
        p = Path(path)
        if p.is_file():
            found[os.path.normcase(str(p.resolve()))] = p
    if output_dir.is_dir():
        for p in output_dir.iterdir():
            if (
                p.is_file()
                and p.suffix.lower() in OUTPUT_TYPES
                and p.stat().st_mtime >= started - 2
            ):
                found.setdefault(os.path.normcase(str(p.resolve())), p)
    paths = sorted(found.values(), key=lambda p: (movement_of(p), p.name.lower()))
    return [
        {
            "path": str(p.resolve()),
            "movement": movement_of(p),
            "bytes": p.stat().st_size,
        }
        for p in paths
    ]


def newest(folder: Path, pattern: str, since: float) -> Path | None:
    if not folder.is_dir():
        return None
    files = [p for p in folder.glob(pattern) if p.stat().st_mtime >= since - 2]
    return max(files, key=lambda p: p.stat().st_mtime) if files else None


class LogTail:
    """Follows the newest Audiveris log file in a folder (the windowed Audiveris.exe writes nothing to stdout)."""

    def __init__(self, folder: Path, since: float) -> None:
        self.folder, self.since = folder, since
        self.path: Path | None = None
        self.offset = 0
        self.partial = ""

    def read(self) -> list[str]:
        if self.path is None:
            self.path = newest(self.folder, "*.log", self.since)
            if self.path is None:
                return []
        try:
            with open(self.path, "rb") as f:
                f.seek(self.offset)
                data = f.read()
        except OSError:
            return []
        self.offset += len(data)
        lines = (self.partial + data.decode("utf-8", errors="replace")).split("\n")
        self.partial = lines.pop()
        return lines

    def rest(self) -> list[str]:
        lines = self.read()
        if self.partial:
            lines.append(self.partial)
            self.partial = ""
        return lines


def result(code: str, message: str = "", **fields) -> dict:
    out = {
        "event": "result",
        "ok": code == "ok",
        "code": code,
        "message": message,
        "outputs": [],
        "book": None,
        "log": None,
        "outputDir": None,
        "warnings": [],
        "errors": [],
        "exitCode": None,
        "audiveris": None,
        "sheets": 0,
    }
    out.update(fields)
    return out


def default_output_dir(source: Path) -> Path:
    return source.with_name(source.stem + "-omr")


def convert(
    source: str | Path,
    output_dir: str | Path | None = None,
    audiveris: str | None = None,
    timeout: float | None = None,
    on_event: Callable[[dict], None] | None = None,
    env: Mapping[str, str] | None = None,
    popen: Callable[..., subprocess.Popen] = subprocess.Popen,
    step_timeout: int | None = None,
) -> dict:
    """Runs Audiveris in batch mode on one image or PDF and returns the result dictionary (never raises for
    expected failures). Fatal (ok false) when there is no MusicXML: bad input, no Audiveris, a failed run
    or a timeout. Pages that failed while others converted are listed in errors but are not fatal."""
    emit = on_event or (lambda _e: None)
    source = Path(source)
    if not source.is_file():
        return result("bad-input", f"The file was not found: {source}")
    if source.suffix.lower() not in INPUT_TYPES:
        kinds = ", ".join(INPUT_TYPES)
        return result(
            "bad-input",
            f"Audiveris reads {kinds} files, not {source.suffix or 'this file'}.",
        )
    exe = find_audiveris(audiveris, env)
    if exe is None:
        return result("audiveris-missing", INSTALL_HINT)
    out = Path(output_dir) if output_dir else default_output_dir(source)
    out.mkdir(parents=True, exist_ok=True)
    started = time.time()
    command = [exe, "-batch", "-export", "-output", str(out)]
    if step_timeout is not None:
        command += ["-constant", f"{STEP_TIMEOUT_CONSTANT}={step_timeout}"]
    command += ["--", str(source.resolve())]
    emit(
        {"event": "progress", "fraction": 0.0, "sheet": 0, "sheets": 0, "step": "START"}
    )
    try:
        process = popen(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            text=True,
            encoding="utf-8",
            errors="replace",
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
    except OSError as e:
        return result("audiveris-missing", f"{INSTALL_HINT} ({e})", audiveris=exe)

    from_stdout, from_log = LogParser(), LogParser()
    lock = threading.Lock()
    console: list[str] = []

    def pump() -> None:
        for line in process.stdout:
            console.append(line.rstrip("\r\n"))
            with lock:
                event = from_stdout.feed(line)
            if event:
                emit(event)

    reader = threading.Thread(target=pump, daemon=True)
    reader.start()
    tail = LogTail(out, started)
    deadline = None if timeout is None else time.monotonic() + timeout
    timed_out = False
    while process.poll() is None:
        if deadline is not None and time.monotonic() > deadline:
            process.kill()
            timed_out = True
            break
        with lock:
            use_log = from_stdout.recognized == 0
        if use_log:
            for event in from_log.feed_all(tail.read()):
                emit(event)
        time.sleep(0.2)
    process.wait()
    reader.join(timeout=5)
    if process.stdout:
        process.stdout.close()
    if from_stdout.recognized == 0:
        for event in from_log.feed_all(tail.rest()):
            emit(event)
    parser = from_stdout if from_stdout.recognized else from_log
    log = newest(out, "*.log", started)
    book = newest(out, "*.omr", started)
    common = {
        "warnings": parser.warnings,
        "errors": parser.errors,
        "exitCode": process.returncode,
        "audiveris": exe,
        "sheets": parser.sheets,
        "log": str(log) if log else None,
        "book": str(book) if book else None,
        "outputDir": str(out.resolve()),
        "interline": parser.interline,
        "stepTimeout": parser.step_timeout,
    }
    if timed_out:
        message = (
            f"Audiveris did not finish within {timeout:g} seconds and was stopped."
        )
        return result("timeout", message, **common)
    outputs = collect_outputs(out, parser.exported, started)
    if outputs:
        message = f"Converted to {len(outputs)} MusicXML file(s)."
        if parser.errors:
            message = (
                f"Converted to {len(outputs)} MusicXML file(s), but some pages failed."
            )
        return result("ok", message, outputs=outputs, **common)
    detail = (
        parser.errors[0] if parser.errors else (console[-1] if console else "no output")
    )
    if parser.interline is not None:
        return result(
            "low-resolution", f"Audiveris could not read the score: {detail}", **common
        )
    if parser.step_timeout is not None:
        return result(
            "step-timeout", f"Audiveris could not read the score: {detail}", **common
        )
    if process.returncode != 0:
        return result(
            "failed", f"Audiveris could not read the score: {detail}", **common
        )
    return result("no-output", f"Audiveris produced no MusicXML: {detail}", **common)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Convert a score image or PDF to MusicXML with Audiveris (installed separately)."
    )
    parser.add_argument(
        "source", nargs="?", help="PNG, JPG, TIFF or PDF of printed sheet music"
    )
    parser.add_argument(
        "--output", help="folder for the results (default: <source>-omr next to it)"
    )
    parser.add_argument(
        "--audiveris", help="Audiveris.exe (default: AUDIVERIS, PATH, install folder)"
    )
    parser.add_argument(
        "--timeout", type=float, help="stop Audiveris after this many seconds"
    )
    parser.add_argument(
        "--step-timeout",
        type=int,
        help="seconds Audiveris may spend on one step of a page (its default is 120)",
    )
    parser.add_argument("--json", action="store_true", help="JSON Lines on stdout")
    parser.add_argument(
        "--locate", action="store_true", help="only print where Audiveris is"
    )
    args = parser.parse_args(argv)

    def say(obj: dict) -> None:
        print(json.dumps(obj, ensure_ascii=False), flush=True)

    if args.locate:
        exe = find_audiveris(args.audiveris)
        if args.json:
            say(
                {
                    "event": "locate",
                    "audiveris": exe,
                    "hint": None if exe else INSTALL_HINT,
                }
            )
        else:
            print(exe or INSTALL_HINT)
        return EXIT_OK if exe else EXIT_MISSING
    if not args.source:
        parser.error("the source image or PDF is required")

    def show(event: dict) -> None:
        if args.json:
            say(event)
            return
        pages = (
            f" page {event['sheet']}/{event['sheets']}" if event["sheets"] > 1 else ""
        )
        line = f"\r{event['fraction']:4.0%}{pages} {event['step']:<12}"
        print(line, end="", file=sys.stderr, flush=True)

    outcome = convert(
        args.source,
        args.output,
        args.audiveris,
        args.timeout,
        show,
        step_timeout=args.step_timeout,
    )
    if args.json:
        say(outcome)
        return EXIT_CODES[outcome["code"]]
    print(file=sys.stderr)
    print(outcome["message"])
    for path in outcome["outputs"]:
        print(f"  {path['path']}")
    for w in outcome["warnings"]:
        print(f"warning: {w}", file=sys.stderr)
    for e in outcome["errors"]:
        print(f"error: {e}", file=sys.stderr)
    if outcome["outputs"]:
        print(
            "OMR output may contain errors: proof-read the score against the original before practising."
        )
    return EXIT_CODES[outcome["code"]]


if __name__ == "__main__":
    sys.exit(main())
