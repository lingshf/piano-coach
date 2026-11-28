# Shared fixtures

The cross-platform contract for [`spec/matching-rules.md`](../spec/matching-rules.md).
Every platform's unit tests read these files directly.

| Path | Content | Produced by |
| --- | --- | --- |
| `scores/*.musicxml` | Built-in example scores (public-domain melodies, simple arrangements) | `tools/gen_scores.py` |
| `expected/*.expected-events.json` | Expected events per hand selection (`both`, `right`, `left`), rule R1 | `tools/gen_scores.py`, from the score tokens |
| `verovio/*.timemap.json`, `*.mei`, `*.pitches.json` | Verovio 6.4.1 output for each score (`xmlIdSeed: 1`) | `tools/export_verovio.py` |
| `practice/*.json` | Expected events, played-note input with the expected result per note, and the report (rules R2–R5) | Written by hand |

Regenerate after changing a score:

```powershell
python fixtures/tools/gen_scores.py
pip install verovio==6.4.1
python fixtures/tools/export_verovio.py
```
