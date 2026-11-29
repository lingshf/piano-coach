# Shared fixtures

The cross-platform contract for [`spec/matching-rules.md`](../spec/matching-rules.md).
Every platform's unit tests read these files directly.

| Path | Content | Produced by |
| --- | --- | --- |
| `scores/*.musicxml` | Built-in example scores (public-domain melodies, simple arrangements) | `tools/gen_scores.py` |
| `expected/*.expected-events.json` | Expected events per hand selection (`both`, `right`, `left`), rule R1 | `tools/gen_scores.py`, from the score tokens |
| `verovio/*.timemap.json`, `*.mei`, `*.pitches.json` | Verovio 6.4.1 output for each score (`xmlIdSeed: 1`) | `tools/export_verovio.py` |
| `practice/*.json` | Expected events, played-note input with the expected result per note, and the report (rules R2–R5) | Written by hand |
| `tempo/*.json` | Tempo-mode cases: tempo, count-in, expected events with onsets, timed input with the expected result per note, and the report with timing grades (rule R6) | `tools/gen_tempo.py`, from hand-written cases checked against a reference grader |
| `complex/scores/*.musicxml` | Complex scores for rule R8: three hand-written CC0 test scores (`synthetic-*`) and public-domain pieces; sources and licences in `complex/SOURCES.md` | Written by hand / downloaded |
| `complex/expected/*.expected-events.json` | Performance-order expected events (`occurrence`, `graces`, `ornaments`, `arpeggio`), `measures` and `tempoMap` per hand selection (R8.1–R8.7) | `tools/gen_complex.py`, from the MusicXML, independently of Verovio |
| `complex/rejected/*.musicxml`, `rejected.json` | Hand-written CC0 scores whose structure R8.3 step 4 rejects; `rejected.json` maps each to the reference reason (wording not compared) | Written by hand; `rejected.json` from `tools/gen_complex.py` |
| `complex/practice/*.json` | Wait-mode cases on a complex score (`score`, `hands`, optional `section` with `fromOccurrence`), R8.8 and R8.10 | `tools/gen_complex.py`, hand-written cases checked against a reference grader |
| `complex/tempo/*.json` | Tempo-mode cases with `tempoMap`, arpeggios, graces and ornaments, R8.9 | `tools/gen_complex.py`, hand-written cases checked against a reference grader |

Regenerate after changing a score:

```powershell
python fixtures/tools/gen_scores.py
pip install verovio==6.4.1
python fixtures/tools/export_verovio.py
```

Regenerate the tempo fixtures after changing a case in `gen_tempo.py`:

```powershell
python fixtures/tools/gen_tempo.py
```

Regenerate the complex-score fixtures after changing a score in `complex/scores/` or a case in `gen_complex.py`:

```powershell
python fixtures/tools/gen_complex.py
```
