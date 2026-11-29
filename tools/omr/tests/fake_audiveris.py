"""Stands in for Audiveris in the wrapper tests. FAKE_AUDIVERIS holds a JSON scenario:
lines (log lines; {out} and {stem} are replaced), files (name -> text written to the output folder),
copies (name -> path of a file copied into the output folder), exit (exit code), sleep (seconds before
writing the files and exiting), log_only (write lines only to <stem>-<time>.log).
It records its argv in argv.json in the output folder."""

import json
import os
import shutil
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


if __name__ == "__main__":
    sys.exit(main())
