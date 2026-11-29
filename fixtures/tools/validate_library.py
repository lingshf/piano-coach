"""Validate the shared library catalog (D12).

Checks fixtures/library/catalog.json against its JSON Schema and the rules the schema cannot express: unique ids,
tags from the controlled vocabulary, every level populated, bundled files present, public-domain/CC0 licences only,
and for every bundled file that the reference loader (gen_complex, R8) accepts it, that the catalog's measures,
duration, tempo, key and metre match the file, and that Verovio renders it.

Usage: python fixtures/tools/validate_library.py [--catalog PATH] [--root DIR] [--no-verovio] [--print]
"""

from __future__ import annotations

import argparse
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import jsonschema

sys.path.insert(0, str(Path(__file__).parent))
import gen_complex as gc  # noqa: E402

FIXTURES = Path(__file__).resolve().parent.parent
SCHEMA = FIXTURES / "library" / "catalog.schema.json"
BUNDLED_LICENCES = {
    "CC0 1.0": "https://creativecommons.org/publicdomain/zero/1.0/",
    "Public Domain Mark 1.0": "https://creativecommons.org/publicdomain/mark/1.0/",
    # A public-domain composition arranged note by note for this repository (fixtures/README.md, Score provenance).
    "Piano Coach arrangement": "fixtures/README.md#score-provenance",
}
STEPS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
DURATION_TOLERANCE = 0.1  # catalog duration may be rounded; within 10 % or 5 s


def fifths(key: str) -> int:
    """Circle-of-fifths position of a catalog key such as "F# minor" (relative keys share a value)."""
    tonic, mode = key.split(" ")
    pc = (
        STEPS[tonic[0]]
        + (1 if tonic.endswith("#") else -1 if tonic.endswith("b") else 0)
    ) % 12
    if mode == "minor":
        pc = (pc + 3) % 12
    f = (pc * 7) % 12
    return f - 12 if f > 6 else f


def analyse(path: Path) -> dict[str, object]:
    """Facts the catalog must agree with, computed by the reference loader."""
    root = ET.parse(path).getroot()
    two = gc.part_staves(gc.choose_piano(root)) == 2
    exp = gc.build(gc.load(path), two)
    last = exp["measures"][-1]
    end = last["quarter"] + last["length"]
    keys = [k for k in root.iter() if gc.local(k.tag) == "key"]
    times = [t for t in root.iter() if gc.local(t.tag) == "time"]
    fifths_ = int(gc.text(keys[0], "fifths") or 0) if keys else 0
    metre = (
        f"{gc.text(times[0], 'beats')}/{gc.text(times[0], 'beat-type')}"
        if times
        else "4/4"
    )
    return {
        "tempo": exp["tempo"],
        "measures": len(exp["measures"]),
        "durationSeconds": round(gc.map_ms(exp["tempoMap"], end) / 1000),
        "fifths": fifths_,
        "metre": metre,
        "events": len(exp["both"]),
    }


def render(path: Path) -> str | None:
    import verovio

    verovio.enableLog(verovio.LOG_OFF)
    tk = verovio.toolkit()
    if not tk.loadData(path.read_text(encoding="utf-8")):
        return "Verovio could not load it"
    if tk.getPageCount() < 1 or "<svg" not in tk.renderToSVG(1):
        return "Verovio rendered no page"
    timemap = tk.renderToTimemap()
    if not (json.loads(timemap) if isinstance(timemap, str) else timemap):
        return "Verovio produced an empty timemap"
    return None


def validate(
    catalog_path: Path, root: Path, use_verovio: bool, show: bool
) -> list[str]:
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    schema = json.loads(SCHEMA.read_text(encoding="utf-8"))
    errors = [
        f"schema: {'/'.join(map(str, e.absolute_path))}: {e.message}"
        for e in jsonschema.Draft202012Validator(schema).iter_errors(catalog)
    ]
    if errors:
        return errors

    if [lv["level"] for lv in catalog["levels"]] != [1, 2, 3, 4, 5, 6]:
        errors.append("levels must be listed in order 1..6")
    vocab = {v for facet in catalog["tags"].values() for v in facet["values"]}
    seen: set[str] = set()
    for p in catalog["pieces"]:
        pid = p["id"]
        if pid in seen:
            errors.append(f"{pid}: duplicate id")
        seen.add(pid)
        errors += [f"{pid}: unknown tag '{t}'" for t in p["tags"] if t not in vocab]
        if p["source"] == "imported":
            continue
        if (
            p["source"] == "bundled"
            and BUNDLED_LICENCES.get(p["licence"]["name"]) != p["licence"]["url"]
        ):
            errors.append(
                f"{pid}: bundled pieces must use an allowed public-domain licence with its canonical URL"
            )
        path = root / p["file"]
        if not path.is_file():
            errors.append(f"{pid}: file not found: {p['file']}")
            continue
        try:
            facts = analyse(path)
        except gc.Unsupported as e:
            errors.append(f"{pid}: rejected by the reference loader (R8.3): {e}")
            continue
        if show:
            print(pid, facts)
        if facts["events"] == 0:
            errors.append(f"{pid}: no expected events")
        for k in ("tempo", "measures", "metre"):
            if facts[k] != p[k]:
                errors.append(
                    f"{pid}: {k} is {p[k]} in the catalog but {facts[k]} in the file"
                )
        if facts["fifths"] != fifths(p["key"]):
            errors.append(
                f"{pid}: key {p['key']} does not match the key signature ({facts['fifths']} fifths)"
            )
        d = int(facts["durationSeconds"])  # type: ignore[call-overload]
        if abs(d - p["durationSeconds"]) > max(5, DURATION_TOLERANCE * d):
            errors.append(
                f"{pid}: durationSeconds is {p['durationSeconds']} but the file plays {d} s"
            )
        if use_verovio and (problem := render(path)):
            errors.append(f"{pid}: {problem}")

    bundled_levels = {p["level"] for p in catalog["pieces"] if p["source"] == "bundled"}
    if bundled_levels:
        errors += [
            f"level {lv}: no bundled piece"
            for lv in range(1, 7)
            if lv not in bundled_levels
        ]
    return errors


def main() -> None:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument(
        "--catalog", type=Path, default=FIXTURES / "library" / "catalog.json"
    )
    ap.add_argument(
        "--root",
        type=Path,
        help="directory that 'file' paths are relative to (default: fixtures/)",
    )
    ap.add_argument(
        "--no-verovio", action="store_true", help="skip the Verovio render check"
    )
    ap.add_argument(
        "--print",
        action="store_true",
        help="print the facts computed for each bundled file",
    )
    args = ap.parse_args()
    errors = validate(
        args.catalog, args.root or FIXTURES, not args.no_verovio, args.print
    )
    for e in errors:
        print(f"error: {e}", file=sys.stderr)
    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    print(f"{args.catalog.name}: {len(catalog['pieces'])} pieces, {len(errors)} errors")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
