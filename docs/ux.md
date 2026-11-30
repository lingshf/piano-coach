# Piano Coach UX

How the apps look and talk to the player, on every platform. The rules behind it are D11 in
[domain.md](domain.md) (profiles, stars) and R9 in [matching rules](../spec/matching-rules.md);
this page covers layout and wording only. Each platform follows its own system conventions within it.

## What similar apps do

Simply Piano, Piano Maestro, Flowkey, Skoove and Yousician share a few patterns: one big "continue" entry on the
home screen, a shelf of pieces as cards, stars or a score after each piece, wait mode as the default, and a profile
per family member. Piano Coach takes those, keeps real staff notation (no falling-notes view), and adds nothing
that needs an account or the network.

## Profiles

- **Start.** One profile opens straight to its home. Two or more show a picker of large pictures with nicknames.
- **Profile.** A nickname and a preset picture (animals and faces). Never a real name, birthday,
  e-mail or photo. Up to 6 per device.
- **Managing profiles.** Adding, renaming and deleting profiles, settings, MusicXML import and MIDI device setup are
  ordinary screens with no gate. Deleting a profile asks again and names what is deleted. Every profile sees the same
  app; there are no kid, adult or parent modes.
- **Switching.** Always possible from the main screen; switching never shows another profile's
  history or stars.

## Practice screen

One practice screen for everyone: score, hands, section, goal, wait or tempo mode with tempo percent, and the report.
A finished practice shows its stars in the report and says when it beats the profile's best. Anything animated
stays still with the system's reduce-motion setting on.

## Library

The catalog and its rules are D12 in [domain.md](domain.md); the data is `fixtures/library/catalog.json`.

- **Titles.** Every card and list row shows both titles: the title in the app's language large, the other one
  smaller underneath (for example "茉莉花" over "Jasmine Flower"). Composer the same way.
- **Browse.** A level picker 1–6 with the level names, plus filter chips for each tag facet (period,
  type, origin, skill) and for length (short, medium, long). Filters within a facet are OR, across facets AND. Sort
  by level (default), title or recently practised. Each row shows the level badge, key, metre and length.
- **Search.** One box matches Chinese title, English title, composer and pinyin (whole syllables, or the initials:
  "mlh" finds 茉莉花), ignoring case, spaces and accents.
- **Imported and private pieces.** MusicXML import asks for both titles, composer, level and tags,
  prefilled from the file; they then appear in the library like built-in pieces, with "未分级 Unrated" when no level
  is set. Pieces from the private `lingshf/scores` repo appear only when it is available and never ship in public
  builds.
- **Attribution.** Each piece's `attribution` line shows on its detail screen and on the About screen.

## Shared visual style

- One palette and type scale for both modes, in light and dark themes.
- The score gets as much space as possible; the current measure and the next system stay visible (D10).
- Empty, loading and error states each have a short, friendly sentence that says what to do next.
- Built-in pieces from PDMX show their attribution line (`fixtures/complex/SOURCES.md`) under the score and on the
  About screen.

## Acceptance

- **Unit tests:** create, rename and delete profiles; data isolated between profiles; old history moved into the
  default profile; the `fixtures/stars/stars.json` cases (R9).
- **E2E with the fake piano:** pick a profile, practise a piece, see its stars, switch to another profile and see
  none of the first profile's history.
- **Screenshots in CI:** library, profile picker, practice screen and result screen on every platform, for review and
  QA.
