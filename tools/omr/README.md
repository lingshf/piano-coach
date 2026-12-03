# Score from image or PDF (OMR)

`omr.py` turns a photo, scan or PDF of **printed** sheet music into MusicXML. It does this by running
[Audiveris](https://github.com/Audiveris/audiveris), the open-source optical music recognition (OMR) engine.
The Windows app runs it for **Import ▸ From image/PDF…**. You can also run it on its own.

Everything runs on your own computer, on your own files. Nothing is uploaded.

> **Licences.** Audiveris is AGPL-3.0. Piano Coach does not include it or link to it. You install it yourself as a
> separate program, and `omr.py` (part of this repository) only starts it. Recognise only music you may copy, such
> as public-domain scores or your own sheets.

## Install

1. **Audiveris 5.11 or later.** Get it from <https://github.com/Audiveris/audiveris/releases>.
   - **Windows:** run `Audiveris-<version>-windowsConsole-x86_64.msi`. It includes Java, so you don't need anything
     else. It installs to `C:\Program Files\Audiveris\Audiveris.exe`.
   - **macOS and Linux:** use the `.dmg`, `.deb` or Flatpak from the same page.
   - If Audiveris is somewhere else, set the `AUDIVERIS` environment variable to `Audiveris.exe`, or to its folder.
2. **Python 3.10 or later** from <https://www.python.org/downloads/>. The script uses only the standard library.
   On Windows, the app looks for `py -3`, then `python`, then `python3`.

To check the setup, run `python tools/omr/omr.py --locate`. It prints where Audiveris is, or how to install it.

`omr.py` looks for Audiveris in this order:
- `--audiveris`
- `AUDIVERIS`
- `PATH`
- the usual install folders: Program Files and `%LOCALAPPDATA%\Programs` on Windows, `/Applications` on macOS,
  `/opt/audiveris` or `/usr/local/audiveris` on Linux

An explicit path that doesn't exist is reported as missing. The script doesn't silently pick up another install.

## In the Windows app

### Convert an image and practise it

1. Use an adult profile. In a kid profile, open **Parent** and switch on the parent tools first.
2. On the toolbar, open the arrow of **Import…** and choose **From image/PDF…**. Pick a PNG, JPG, TIFF or PDF.
3. Wait while Audiveris reads it. This takes about 40 seconds per page, and a progress bar shows the page and step.
   **Cancel** stops Audiveris.
   - **Small images** (a screenshot, a web image): Audiveris needs staff lines about 20 pixels apart. Before reading,
     the app estimates the line spacing; if it is under 14 pixels it enlarges a copy with high-quality interpolation
     to about 20 pixels (at most 20 megapixels). If Audiveris still says the interline is too low, it enlarges by that
     value and tries again. If an enlarged image still fails, it tries once more with its faint lines darkened
     (cream paper made white, grey lines pulled towards black). Enlarging is only a help: it cannot restore staff
     lines a small screenshot has already lost, so such an image is usually turned down by the check below.
   - **PDFs** are rendered page by page at 400 dpi by Windows' own PDF renderer, and Audiveris reads those images.
     Read directly, the PDF lost notes that are printed on the page (*Canon in D*: 92 of 95, its last measure missing);
     the 400 dpi pages give 94 of 95 and every measure. At 300 dpi the rendered pages read no better than the PDF.
   - **Time limit:** each Audiveris step may take longer on a larger page (about 4.5 minutes per step for an A4 page
     at 300 dpi). A step that runs out of time is retried once, allowing up to twice as long.
   - **Completeness check:** Audiveris can "succeed" on a poor image with a fragment of the piece. The app counts the
     staves on the page itself and reads how many systems Audiveris found. The score is not added if it has fewer than
     two measures per system (the last system may hold one, so a one-measure piece passes), no time signature, or no
     notes on most of its staves (counted over every movement). A real page with one measure on most of several
     systems is turned down too.
4. The **Recognised score** dialog opens.
   - At the top is a reminder to proof-read the score against the original, because OMR makes mistakes.
   - Under it are any pages that failed and any Audiveris warnings.
   - **Changed after reading** lists repairs to Audiveris's output. A 1st/2nd-ending bracket without any repeat sign
     cannot be played (R8.3 rejects it), so it is usually a misread barline: the bracket is left out and those measures
     play once.
   - Fill in the Chinese and English title, a level (Unrated, or 1–6) and tags (e.g. `folk, kids`).
   - **Save MusicXML as…** keeps a copy wherever you like.
   - **Open in Audiveris…** lets you fix the recognition before adding (see below).
5. Click **Add to my scores**. Each movement becomes a score in the list, marked *(imported)*, and the first one
   loads. Choose hands, a section and Wait or Tempo mode, and practise as with any score.

If recognition fails, nothing is added and the dialog says why:
- **Audiveris or Python is missing:** an install hint.
- **No staff lines found** (e.g. a photo that isn't sheet music): Audiveris's error and its log file.
- **The image resolution is too low**, even after enlarging: its size, the size it was enlarged to, and a hint to scan
  or export at 300 dpi.
- **The run produced no score with notes.**
- **Only part of the score was recognised** (the completeness check above), with what was missing, e.g. *The page
  has 12 staves, but only 1 measure(s) were recognised.* For an enlarged image the title is **The image resolution
  is too low**: use a clearer image, a scan or PDF at 300 dpi.

The logs of the last 10 failed imports are copied to `%LOCALAPPDATA%\PianoCoach\Omr\failed`, so the log path the
dialog shows stays valid. A cancelled import leaves no folder behind.

The stored score is a normal MusicXML file in `%LOCALAPPDATA%\PianoCoach\Scores`. Next to it is
`<name>.meta.json`, which holds the title, level and tags. Its fields follow the song-library catalog
(`fixtures/library/catalog.json`): `title {zh, en}`, `level` (1–6, or none for unrated), `tags` (lower-case
slugs) and `source: "imported"`. It also records `origin` (`omr` or `musicxml`), the original image, the Audiveris
book and the export it came from.

The Audiveris project is kept in `%LOCALAPPDATA%\PianoCoach\Omr\<name>-<time>`:
- `<name>.omr`, the "book" Audiveris can reopen
- `<name>.mxl`, or `<name>.mvtN.mxl` for each movement
- the log

### Fix mistakes

For an imported score, the menu under the arrow of **Import…** offers four ways to correct it.

| Mistake | Where to fix it |
| --- | --- |
| A wrong pitch, accidental or duration, a missed or extra note | **Quick fix in Piano Coach**: fix it right here, no other app (below) |
| Ties, slurs, voices, repeats or anything bigger | **Edit in MuseScore…**: open the stored MusicXML in [MuseScore 4](https://musescore.org/download) (free) |
| Whole staves, systems, clefs, key or time signatures misread | **Fix recognition in Audiveris…**: reopen the Audiveris book and correct the symbols at the source |
| You want the file elsewhere | **Save MusicXML as…** |

**Quick fix in Piano Coach**

A panel opens above the score with the first note selected (blue). Click a note or rest, or move with ← / →, then:

| Key | Change |
| --- | --- |
| ↑ / ↓ | Pitch up / down a semitone |
| Shift+↑ / Shift+↓ | Up / down an octave |
| `=` or `+`, `-`, `N` | Sharp, flat, natural; the same key again clears it back to the key signature |
| `1`–`6` | Whole, half, quarter, eighth, 16th, 32nd |
| `.` | Dot on / off |
| `R` | Note ↔ rest |
| Delete or Backspace | Delete the note |
| Insert | Insert a copy after it |
| Ctrl+Z / Ctrl+Y | Undo / redo |
| Ctrl+S | Save |
| Esc | Done |

Each change plays the note. A measure whose notes no longer add up to the time signature turns orange and is
listed in the panel (*measure 3 has 5 of 4 beats (too long)*); a pickup and its closing measure are not flagged.
**Save** writes the stored MusicXML; every note keeps a stable `id`, so a later edit or diff lines up. **Done**
asks to save unsaved changes. Edits are made to the MusicXML, not to the picture: the score is redrawn after each.

Limits: accidentals of later notes in the same measure are not re-spelled after an edit, and ties, slurs, beams
and voices are not edited here — use MuseScore for those.

Piano Coach watches the stored file. When it changes, the score reloads by itself and keeps your section, start
pass and scroll position. A notice says *Reloaded "…"*. If the new file can't be read, the previous version stays
loaded and a warning says why.

**MuseScore**
1. Import ▾ ▸ **Edit in MuseScore…** opens the file in MuseScore. If MuseScore isn't installed, the app tells you where
   to get it. If it's installed somewhere unusual, set `MUSESCORE` to `MuseScore4.exe`.
2. Correct the notes.
3. Choose **File ▸ Export ▸ MusicXML**, uncompressed `.musicxml`. Save it over the same file, at the path the app
   shows.
4. Switch back to Piano Coach. The score has already reloaded.

**Audiveris**
1. Import ▾ ▸ **Fix recognition in Audiveris…** opens the book in the Audiveris editor. In the review dialog, before
   you've added the score, this is **Open in Audiveris…**.
2. Select the wrong symbols and correct them. Audiveris's
   [user manual](https://audiveris.github.io/audiveris/_pages/guides/main/) explains how.
3. **Book ▸ Export book** writes the MusicXML again, into the same folder with the same name. Then
   **Book ▸ Save book**.
4. Piano Coach notices the new export, re-imports it over the stored score, and reloads it at the same place.

This round trip is covered by the UI test (`apps/windows/tests/ui/FakePianoE2E.ps1`, step 6c). It uses a fake
Audiveris, so it runs in CI. Screenshots from that run:

| | |
| --- | --- |
| Recognising (progress, Cancel) | ![Progress](docs/6c-omr-progress.png) |
| Review: proof-read notice, title, level, tags | ![Review](docs/6d-omr-review.png) |
| Added and loaded, with the proof-read reminder | ![Added](docs/6e-omr-added.png) |
| Reloaded after an outside edit | ![Reloaded](docs/6g-omr-reloaded.png) |

## Accuracy: what to expect

Audiveris is good at clean, printed, engraved music. It isn't magic, so **always proof-read**.

- **Input:**
  - Printed scores only. Handwriting doesn't work.
  - A sharp, straight scan or a PDF at about 300 dpi works best.
  - Phone photos work only if they are flat, evenly lit and not skewed.
  - Audiveris refuses images over 20 megapixels per page.
  - A PDF is rendered page by page. Several pages can become several movements (`.mvtN`).
- **Speed:** about 40 seconds per page on a normal PC, plus Java start-up.
- **In our tests:**
  - A 300 dpi PNG of *Twinkle* rendered by Verovio came back note for note.
  - The same pieces from a PDF, rendered at 400 dpi, lost 4 of 86 notes (*Twinkle*, whole notes in the bass) and 1 of
    95 (*Canon in D*). Read directly, the PDF lost 4 and 3, and Canon's last measure.
  - A 549 × 680 phone screenshot (staff lines 4 pixels apart, some lost) is turned down even when enlarged: Audiveris
    finds 1 to 6 of its 12 staves.
  - Real scans of older editions do worse.
- **Often wrong:**
  - Tuplets and complex rhythms
  - Several voices on one staff
  - Grace notes and ornaments
  - Slurs versus ties
  - Repeats, voltas and D.C./D.S.
  - Clef changes mid-line
  - Cross-staff beams
  - Dense chords
  - Fingering and lyrics
- **Text:** song titles and lyrics are read only if Audiveris has OCR languages installed. Without them it logs a
  warning, and the notes are unaffected.

## Command line

```text
python tools/omr/omr.py SCORE.(png|jpg|jpeg|tif|tiff|pdf) [--output DIR] [--audiveris PATH] [--timeout S] [--json]
python tools/omr/omr.py --locate [--json]
```

- The default output folder is `<source>-omr`, next to the source.
- It runs `Audiveris -batch -export -output DIR -- SOURCE`.
- It collects the MusicXML that Audiveris wrote during this run (`.mxl`, `.musicxml`, `.xml`), ordered by
  movement.

| Exit code | Meaning |
| --- | --- |
| 0 | Converted (some pages may have failed: see `errors`) |
| 1 | Recognition failed, or it produced no MusicXML |
| 2 | Bad input (missing file, unsupported type) |
| 3 | Audiveris not found (the message says how to install it) |
| 4 | Timed out (`--timeout`); Audiveris was stopped |

With `--json`, stdout is JSON Lines. While Audiveris works, it prints progress events:

```json
{"event": "progress", "fraction": 0.42, "sheet": 1, "sheets": 2, "step": "HEADS"}
```

The last line is the result:

```json
{"event": "result", "ok": true, "code": "ok", "message": "Converted to 2 MusicXML file(s).",
 "outputs": [{"path": "...\\song.mvt1.mxl", "movement": 1, "bytes": 5120}, {"path": "...\\song.mvt2.mxl", "movement": 2, "bytes": 4870}],
 "book": "...\\song.omr", "log": "...\\song-20260101T1200.log", "outputDir": "...", "warnings": [], "errors": [],
 "exitCode": 0, "audiveris": "C:\\Program Files\\Audiveris\\Audiveris.exe", "sheets": 2}
```

`code` is one of:
- `ok`
- `failed`
- `no-output`
- `low-resolution`: Audiveris said the staff lines are too close together; `interline` holds its estimate in pixels
- `bad-input`
- `audiveris-missing`
- `timeout`

`ok` is false for everything except `ok`.

`errors` lists pages Audiveris could not read, for example *"Page 3: no staff lines found"*. They aren't fatal while
other pages converted. `warnings` holds Audiveris's warnings, for example missing OCR languages.

## Tests

```text
python -m ruff format --check --config fixtures/tools/ruff.toml tools/omr
python -m ruff check --config fixtures/tools/ruff.toml tools/omr
python -m unittest discover -s tools/omr/tests
```

- `tests/fake_audiveris.py` stands in for Audiveris. It covers:
  - Audiveris missing
  - a failed run
  - several pages and movements
  - log parsing and progress
  - output collection
  - timeouts
  - the CLI
- `AudiverisIntegrationTests` runs the real Audiveris on the project's own public-domain fixtures in
  `fixtures/omr/`. It compares the recognised pitches with the source score.
  - It runs only when Audiveris is found, for example with `AUDIVERIS` set. CI installs Audiveris for it.
  - The fixtures are rendered from `fixtures/scores` by `render_fixtures.py`, using Verovio.

On the Windows side, `apps/windows/tests/PianoCoach.Tests/OmrImportTests.cs` runs the real `omr.py` with the fake
Audiveris. `ScoreFileWatchTests.cs` covers reload-on-change.
