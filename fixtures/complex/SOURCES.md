# Complex-score sources and licences

Built-in songs: `fur-elise.musicxml` (Für Elise), `chopin-nocturne-op9-no2.musicxml` (Nocturne Op. 9 No. 2) and
`satie-gymnopedie-1.musicxml` (Gymnopédie No. 1) are bundled in the apps as built-in songs, credited in the app as the
work, "from PDMX / MuseScore.com" and the licence below. Every other file here — every synthetic score and every
rejected score — is a test fixture only and is never bundled.

The public-domain files come from PDMX, a public-domain MusicXML dataset
(Zenodo record <https://zenodo.org/records/15571083>, file `mxl.tar.gz`, indexed by `PDMX.csv`). The licence column
copies `PDMX.csv`'s `license`/`license_url` for the file, and every file is `license_conflict=False` (the subset the
dataset recommends). Each `.mxl` was unzipped to its root MusicXML file without edits.

| File | Work | PDMX path | Licence |
| --- | --- | --- | --- |
| `synthetic-ds-coda.musicxml` | Hand-written test score | — | CC0 1.0 (written for this repo) |
| `synthetic-single-staff.musicxml` | Hand-written test score | — | CC0 1.0 (written for this repo) |
| `synthetic-nested-repeats.musicxml` | Hand-written test score | — | CC0 1.0 (written for this repo) |
| `../rejected/*.musicxml` | Hand-written scores that R8.3 must reject | — | CC0 1.0 (written for this repo) |
| `fur-elise.musicxml` | Beethoven, Bagatelle in A minor WoO 59 "Für Elise" | `mxl/3/53/QmdXWkWbF5xQQnBwYR2LFiiSDjY7kWswUocDNAwKbeviFe.mxl` | CC0 1.0 <https://creativecommons.org/publicdomain/zero/1.0/> |
| `chopin-nocturne-op9-no2.musicxml` | Chopin, Nocturne in E-flat major Op. 9 No. 2 | `mxl/3/4/Qmd5ipEVB79GcLu47C1xmjg69dBwXjffA4YPFCe3oHLKyc.mxl` | Public Domain Mark 1.0 <https://creativecommons.org/publicdomain/mark/1.0/> |
| `satie-gymnopedie-1.musicxml` | Satie, Gymnopédie No. 1 (1888) | `mxl/9/12/QmRBLhDuMdEtFet2nSQ5vKRny8wQG42VMBsitwhwL65Eet.mxl` | CC0 1.0 <https://creativecommons.org/publicdomain/zero/1.0/> |

The in-app attribution line, word for word on every platform:

- Für Elise: `Beethoven, Für Elise (WoO 59) · from PDMX / MuseScore.com · CC0 1.0`
- Nocturne: `Chopin, Nocturne Op. 9 No. 2 · from PDMX / MuseScore.com · Public Domain Mark 1.0`
- Gymnopédie: `Satie, Gymnopédie No. 1 · from PDMX / MuseScore.com · CC0 1.0`

What each one exercises: `fur-elise` has two repeats with first and second endings (106 written, 127 played
measures; the longest score, used for follow/page-turn tests), grace notes and tuplets; `chopin-nocturne-op9-no2` has
trills, grace runs, tuplets and 24 tempo marks; `satie-gymnopedie-1` has a wide left hand, ties and no tempo mark.

Not used: Rondo alla Turca (the only clean-licence solo file writes its repeats out) and Pachelbel's Canon (no
public-domain piano setting found; arrangements are not used). The licence is the uploader's statement on MuseScore.com
as recorded by PDMX; the files contain no `<rights>` element.
