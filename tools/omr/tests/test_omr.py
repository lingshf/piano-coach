"""Tests for tools/omr/omr.py with a fake Audiveris (fake_audiveris.py), plus one optional integration test
with the real Audiveris (skipped when it is not installed).

Run: python -m unittest discover -s tools/omr/tests -v
"""

import io
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from contextlib import redirect_stdout
from pathlib import Path
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import omr  # noqa: E402

FAKE = HERE / "fake_audiveris.py"
REPO = HERE.parent.parent.parent
FIXTURES = REPO / "fixtures" / "omr"


def log(tag: str, source: str, msg: str, level: str = "INFO") -> str:
    return f"{level:<5} [{tag}] {source:>20} 98   | {msg}"


def steps(tag: str) -> list[str]:
    return [log(tag, "StepMonitoring", s) for s in omr.STEPS]


MXL = "zipped score"


class FakeRun:
    """A temporary folder with a source file, and a popen that runs the fake Audiveris on a scenario."""

    def __init__(self, test: unittest.TestCase, name: str = "score.png") -> None:
        tmp = tempfile.TemporaryDirectory()
        test.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.source = self.root / name
        self.source.write_bytes(b"\x89PNG fake")
        self.out = self.root / "out"
        self.events: list[dict] = []
        self.commands: list[list[str]] = []

    def convert(self, scenario: dict, **kwargs) -> dict:
        def popen(command, **kw):
            self.commands.append(command)
            env = {**os.environ, "FAKE_AUDIVERIS": json.dumps(scenario)}
            return subprocess.Popen(
                [sys.executable, str(FAKE), *command[1:]], env=env, **kw
            )

        kwargs.setdefault("output_dir", self.out)
        kwargs.setdefault("audiveris", str(FAKE))
        return omr.convert(
            self.source, on_event=self.events.append, popen=popen, **kwargs
        )


class FindAudiverisTests(unittest.TestCase):
    def find(self, files, env=None, which=None, platform="win32", explicit=None):
        norm = {os.path.normpath(f) for f in files}
        return omr.find_audiveris(
            explicit,
            env or {},
            which=lambda n: (which or {}).get(n),
            is_file=lambda p: os.path.normpath(p) in norm,
            platform=platform,
        )

    def test_missing_everywhere(self):
        env = {
            "ProgramFiles": r"C:\Program Files",
            "LOCALAPPDATA": r"C:\Users\u\AppData\Local",
        }
        self.assertIsNone(self.find([], env))

    def test_default_windows_install_folder(self):
        exe = r"C:\Program Files\Audiveris\Audiveris.exe"
        self.assertEqual(self.find([exe], {"ProgramFiles": r"C:\Program Files"}), exe)

    def test_older_install_with_bin_batch_file(self):
        bat = r"C:\Program Files\Audiveris\bin\Audiveris.bat"
        self.assertEqual(
            os.path.normpath(self.find([bat], {"ProgramW6432": r"C:\Program Files"})),
            bat,
        )

    def test_environment_variable_accepts_the_folder(self):
        exe = r"D:\Tools\Audiveris\Audiveris.exe"
        found = self.find([exe], {"AUDIVERIS": r"D:\Tools\Audiveris"})
        self.assertEqual(os.path.normpath(found), exe)

    def test_path_wins_over_install_folder(self):
        exe = r"C:\Program Files\Audiveris\Audiveris.exe"
        found = self.find(
            [exe],
            {"ProgramFiles": r"C:\Program Files"},
            {"Audiveris": r"E:\a\Audiveris.exe"},
        )
        self.assertEqual(found, r"E:\a\Audiveris.exe")

    def test_explicit_path_that_does_not_exist_is_not_replaced(self):
        exe = r"C:\Program Files\Audiveris\Audiveris.exe"
        self.assertIsNone(
            self.find(
                [exe], {"ProgramFiles": r"C:\Program Files"}, explicit=r"X:\nope.exe"
            )
        )

    def test_macos_application_bundle(self):
        exe = "/Applications/Audiveris.app/Contents/MacOS/Audiveris"
        self.assertEqual(
            os.path.normpath(self.find([exe], platform="darwin")), os.path.normpath(exe)
        )


class LogParserTests(unittest.TestCase):
    def test_progress_is_monotonic_across_sheets(self):
        parser = omr.LogParser()
        lines = [
            log("b", "Book", "2 sheets in C:\\b.pdf"),
            *steps("b#1"),
            *steps("b#2"),
        ]
        fractions = [e["fraction"] for e in parser.feed_all(lines)]
        self.assertEqual(fractions, sorted(fractions))
        self.assertAlmostEqual(fractions[len(omr.STEPS) - 1], 0.475, places=3)
        self.assertAlmostEqual(fractions[-1], 0.95, places=3)

    def test_ocr_warnings_collapse_and_stack_traces_are_ignored(self):
        parser = omr.LogParser()
        parser.feed_all(
            [
                log("", "Languages", "*** No installed OCR languages ***", "WARN"),
                log(
                    "s",
                    "TesseractOCR",
                    "The collection of supported languages is empty",
                    "WARN",
                ),
                "java.lang.Exception: boom",
                "\tat org.audiveris.omr.Main.main(Main.java:272)",
            ]
        )
        self.assertEqual(parser.warnings, [omr.OCR_WARNING])
        self.assertEqual(parser.errors, [])

    def test_generic_follow_up_errors_only_without_a_cause(self):
        parser = omr.LogParser()
        parser.feed(log("", "Main", "Exit forced. Failure", "WARN"))
        self.assertEqual(parser.errors, ["Exit forced. Failure"])
        parser.feed(
            log(
                "s",
                "Book",
                "Error processing stub ...: No regularly spaced lines found",
                "WARN",
            )
        )
        self.assertEqual(len(parser.errors), 1)
        self.assertIn("no staff lines were found", parser.errors[0])

    def test_page_numbers_on_multi_page_problems(self):
        parser = omr.LogParser()
        parser.feed(log("b", "Book", "3 sheets in b.pdf"))
        parser.feed(
            log(
                "b#2",
                "SheetStub",
                "Too large image: 84,944,538 pixels (vs 20,000,000 max)",
                "WARN",
            )
        )
        parser.feed(
            log(
                "b#3",
                "ScaleBuilder",
                "No reliable beam height found, guessed value: 12",
                "WARN",
            )
        )
        self.assertEqual(len(parser.errors), 1)
        self.assertTrue(parser.errors[0].startswith("Page 2: the image is too large"))
        self.assertEqual(
            parser.warnings,
            ["Page 3: No reliable beam height found, guessed value: 12"],
        )


class ConvertTests(unittest.TestCase):
    def test_audiveris_missing_gives_install_hint(self):
        run = FakeRun(self)
        outcome = omr.convert(run.source, run.out, audiveris=str(run.root / "none.exe"))
        self.assertEqual(outcome["code"], "audiveris-missing")
        self.assertFalse(outcome["ok"])
        self.assertIn(omr.RELEASES, outcome["message"])
        self.assertIn("AUDIVERIS", outcome["message"])

    def test_launch_failure_is_reported_as_missing(self):
        run = FakeRun(self)

        def popen(*_a, **_k):
            raise PermissionError("access denied")

        outcome = omr.convert(run.source, run.out, audiveris=str(FAKE), popen=popen)
        self.assertEqual(outcome["code"], "audiveris-missing")
        self.assertIn("access denied", outcome["message"])

    def test_bad_input(self):
        run = FakeRun(self, "notes.docx")
        self.assertEqual(run.convert({})["code"], "bad-input")
        self.assertEqual(omr.convert(run.root / "nope.png")["code"], "bad-input")
        self.assertEqual(run.commands, [])

    def test_single_page(self):
        run = FakeRun(self)
        out = run.out
        scenario = {
            "lines": [
                log("", "Main", "Running in batch mode"),
                log("{stem}", "Book", "1 sheet in x.png"),
                *steps("{stem}"),
                log(
                    "{stem}",
                    "ScoreExporter",
                    "Score {stem} exported to {out}\\{stem}.mxl".replace("\\", os.sep),
                ),
            ],
            "files": {"{stem}.mxl": MXL, "{stem}.omr": "book"},
        }
        outcome = run.convert(scenario)
        self.assertTrue(outcome["ok"], outcome)
        self.assertEqual(
            [Path(o["path"]).name for o in outcome["outputs"]], ["score.mxl"]
        )
        self.assertEqual(Path(outcome["book"]).name, "score.omr")
        args = json.loads((out / "argv.json").read_text(encoding="utf-8"))
        self.assertEqual(args[:4], ["-batch", "-export", "-output", str(out)])
        self.assertEqual(args[-2:], ["--", str(run.source.resolve())])
        fractions = [e["fraction"] for e in run.events]
        self.assertEqual(fractions, sorted(fractions))
        self.assertEqual((fractions[0], fractions[-1]), (0.0, 1.0))

    def test_multi_page_multi_movement_outputs_in_movement_order(self):
        run = FakeRun(self, "book.pdf")
        exported = [
            log(
                "{stem}",
                "ScoreExporter",
                f"Score {{stem}}.mvt{n} exported to {{out}}{os.sep}{{stem}}.mvt{n}.mxl",
            )
            for n in (1, 2, 10)
        ]
        scenario = {
            "lines": [
                log("{stem}", "Book", "2 sheets in book.pdf"),
                *steps("{stem}#1"),
                *steps("{stem}#2"),
                *exported,
            ],
            "files": {f"{{stem}}.mvt{n}.mxl": MXL for n in (10, 2, 1)},
        }
        outcome = run.convert(scenario)
        self.assertTrue(outcome["ok"])
        self.assertEqual(outcome["sheets"], 2)
        self.assertEqual([o["movement"] for o in outcome["outputs"]], [1, 2, 10])
        self.assertEqual(
            {e["sheet"] for e in run.events if e["step"] == "PAGE"}, {1, 2}
        )

    def test_collects_unlogged_outputs_but_not_stale_ones(self):
        run = FakeRun(self)
        run.out.mkdir()
        stale = run.out / "old.mxl"
        stale.write_text(MXL, encoding="utf-8")
        old = time.time() - 3600
        os.utime(stale, (old, old))
        outcome = run.convert(
            {"files": {"{stem}.musicxml": "<score-partwise/>", "{stem}.omr": "book"}}
        )
        self.assertEqual(
            [Path(o["path"]).name for o in outcome["outputs"]], ["score.musicxml"]
        )

    def test_failure_is_fatal_with_the_cause(self):
        run = FakeRun(self)
        scenario = {
            "lines": [
                log(
                    "{stem}",
                    "Book",
                    "Error processing stub x: No regularly spaced lines found",
                    "WARN",
                ),
                log(
                    "{stem}",
                    "CLI",
                    "Exception occurred java.lang.Exception: Error in export",
                    "WARN",
                ),
                log("", "Main", "Exit forced. Failure", "WARN"),
            ],
            "files": {"{stem}.omr": "book"},
            "exit": 1,
        }
        outcome = run.convert(scenario)
        self.assertEqual(outcome["code"], "failed")
        self.assertFalse(outcome["ok"])
        self.assertEqual(outcome["exitCode"], 1)
        self.assertEqual(len(outcome["errors"]), 1)
        self.assertIn("no staff lines", outcome["message"])

    def test_step_timeout_is_reported_and_the_limit_is_passed_to_audiveris(self):
        run = FakeRun(self)
        scenario = {
            "lines": [
                *steps("{stem}"),
                log(
                    "{stem}",
                    "ScoreExporter",
                    f"Score {{stem}} exported to {{out}}{os.sep}{{stem}}.mxl",
                ),
            ],
            "files": {"{stem}.mxl": MXL},
            "step_timeout": 200,
        }
        outcome = run.convert(scenario)
        self.assertEqual(outcome["code"], "step-timeout")
        self.assertEqual(outcome["stepTimeout"], {"seconds": 120, "step": "BEAMS"})
        self.assertIn("stopped at step BEAMS after 120 seconds", outcome["message"])

        outcome = run.convert(scenario, step_timeout=240)
        self.assertIn(
            ["-constant", "org.audiveris.omr.Main.sheetStepTimeOut=240"],
            [run.commands[-1][i : i + 2] for i in range(len(run.commands[-1]))],
        )
        self.assertEqual(outcome["code"], "ok")
        self.assertIsNone(outcome["stepTimeout"])

    def test_too_low_interline_is_reported_as_low_resolution(self):
        # The jialebi.png log (549 x 680 pixels): the explanation follows the warning header on plain lines.
        run = FakeRun(self)
        scenario = {
            "lines": [
                *steps("{stem}")[:3],
                log("{stem}", "SheetStub", "{stem}", "WARN"),
                "",
                " With a too low interline value of 4 pixels,",
                " either this sheet contains no multi-line staves,",
                " or the picture resolution is too low (try 300 DPI).",
                "",
                " This interline value is NOT RELIABLE!",
                log(
                    "{stem}",
                    "Book",
                    "Error processing stub org.audiveris.omr.step.StepException: Sheet ignored",
                    "WARN",
                ),
                "java.util.concurrent.ExecutionException: org.audiveris.omr.step.StepException: Sheet ignored",
            ],
            "files": {"{stem}.omr": "book"},
            "exit": 1,
        }
        outcome = run.convert(scenario)
        self.assertEqual(outcome["code"], "low-resolution")
        self.assertEqual(omr.EXIT_CODES[outcome["code"]], omr.EXIT_FAILED)
        self.assertEqual(outcome["interline"], 4)
        self.assertIn("resolution is too low", outcome["message"])
        self.assertIn("only 4 pixels apart", outcome["errors"][0])
        self.assertNotIn(
            "score", outcome["warnings"]
        )  # the header line is only the sheet name

    def test_some_pages_failed_is_not_fatal(self):
        run = FakeRun(self, "book.pdf")
        scenario = {
            "lines": [
                log("{stem}", "Book", "2 sheets in book.pdf"),
                log(
                    "{stem}#1",
                    "SheetStub",
                    "Too large image: 84,944,538 pixels (vs 20,000,000 max)",
                    "WARN",
                ),
                log(
                    "{stem}",
                    "ScoreExporter",
                    f"Score {{stem}} exported to {{out}}{os.sep}{{stem}}.mxl",
                ),
            ],
            "files": {"{stem}.mxl": MXL},
        }
        outcome = run.convert(scenario)
        self.assertTrue(outcome["ok"])
        self.assertIn("some pages failed", outcome["message"])
        self.assertTrue(outcome["errors"][0].startswith("Page 1:"))

    def test_success_exit_without_output_is_fatal(self):
        outcome = FakeRun(self).convert(
            {"lines": [log("", "Main", "Running in batch mode")]}
        )
        self.assertEqual(outcome["code"], "no-output")
        self.assertFalse(outcome["ok"])

    def test_timeout_stops_audiveris(self):
        started = time.monotonic()
        outcome = FakeRun(self).convert({"sleep": 30}, timeout=1)
        self.assertEqual(outcome["code"], "timeout")
        self.assertLess(time.monotonic() - started, 20)

    def test_reads_the_log_file_when_stdout_is_silent(self):
        run = FakeRun(self)
        scenario = {
            "log_only": True,
            "lines": [
                *steps("{stem}"),
                log(
                    "{stem}",
                    "ScoreExporter",
                    f"Score {{stem}} exported to {{out}}{os.sep}{{stem}}.mxl",
                ),
            ],
            "files": {"{stem}.mxl": MXL},
        }
        outcome = run.convert(scenario)
        self.assertTrue(outcome["ok"])
        self.assertEqual(Path(outcome["log"]).suffix, ".log")
        self.assertEqual(run.events[-1]["fraction"], 1.0)


class CliTests(unittest.TestCase):
    def test_json_lines_and_exit_code_when_missing(self):
        run = FakeRun(self)
        buffer = io.StringIO()
        with redirect_stdout(buffer):
            code = omr.main(
                [str(run.source), "--json", "--audiveris", str(run.root / "none.exe")]
            )
        self.assertEqual(code, omr.EXIT_MISSING)
        last = json.loads(buffer.getvalue().splitlines()[-1])
        self.assertEqual((last["event"], last["code"]), ("result", "audiveris-missing"))

    def test_locate(self):
        buffer = io.StringIO()
        with redirect_stdout(buffer):
            code = omr.main(["--locate", "--json", "--audiveris", str(FAKE)])
        self.assertEqual(code, omr.EXIT_OK)
        self.assertEqual(json.loads(buffer.getvalue())["audiveris"], str(FAKE))


def pitches(path: Path) -> list[int]:
    if path.suffix == ".mxl":
        with zipfile.ZipFile(path) as z:
            name = next(
                n
                for n in z.namelist()
                if not n.startswith("META-INF/") and n.endswith(".xml")
            )
            root = ElementTree.fromstring(z.read(name))
    else:
        root = ElementTree.parse(path).getroot()
    steps_ = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    out = []
    for p in root.iter("pitch"):
        alter = round(float(p.findtext("alter") or 0))
        out.append(
            12 * (int(p.findtext("octave")) + 1) + steps_[p.findtext("step")] + alter
        )
    return sorted(out)


def overlap(a: list[int], b: list[int]) -> float:
    from collections import Counter

    common = sum((Counter(a) & Counter(b)).values())
    return common / max(len(a), len(b))


@unittest.skipUnless(
    omr.find_audiveris(), "Audiveris is not installed (set AUDIVERIS to run this test)"
)
class AudiverisIntegrationTests(unittest.TestCase):
    """Round trip of Verovio-rendered fixtures (fixtures/omr/, from the project's own public-domain scores)."""

    def test_png_round_trip(self):
        with tempfile.TemporaryDirectory() as out:
            outcome = omr.convert(FIXTURES / "twinkle.png", out, timeout=600)
            self.assertTrue(outcome["ok"], outcome)
            self.assertEqual(len(outcome["outputs"]), 1)
            got = pitches(Path(outcome["outputs"][0]["path"]))
        expected = pitches(REPO / "fixtures" / "scores" / "twinkle.musicxml")
        self.assertGreaterEqual(overlap(got, expected), 0.95, (got, expected))

    def test_two_page_pdf_gives_two_movements(self):
        with tempfile.TemporaryDirectory() as out:
            outcome = omr.convert(FIXTURES / "twinkle-canon.pdf", out, timeout=900)
            self.assertTrue(outcome["ok"], outcome)
            self.assertEqual(outcome["sheets"], 2)
            self.assertEqual([o["movement"] for o in outcome["outputs"]], [1, 2])
            got = [pitches(Path(o["path"])) for o in outcome["outputs"]]
        for found, name in zip(got, ("twinkle", "canon-in-d"), strict=True):
            expected = pitches(REPO / "fixtures" / "scores" / f"{name}.musicxml")
            self.assertGreaterEqual(overlap(found, expected), 0.85, name)


if __name__ == "__main__":
    unittest.main()
