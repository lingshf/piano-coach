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

## Score provenance

Every built-in score is an original, simplified arrangement written for this project, note by note, as
data in `tools/gen_scores.py`. None is copied, transcribed or derived from a modern edition, engraving,
recording or MusicXML file.

| Score | Composition | Why it may be bundled |
| --- | --- | --- |
| C Major Scale | Exercise | No protected work |
| Twinkle, Twinkle, Little Star | Traditional melody | Public domain |
| Ode to Joy | L. van Beethoven (d. 1827) | Public domain |
| Minuet in G | C. Petzold (d. 1733) | Public domain |
| Für Elise | L. van Beethoven (d. 1827) | Public domain; project arrangement: note values doubled in 3/4, repeats written out, an opening rest bar for the upbeat |
| Canon in D | J. Pachelbel (d. 1706) | Public domain; project arrangement: the ground bass in half notes under four variations of the upper voice |

The arrangements belong to this repository and ship under its terms; no third-party licence applies.
Pieces still under copyright (for example Castle in the Sky or Mariage d'Amour) are never bundled; users
import their own MusicXML instead, and imported files stay on the device.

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
