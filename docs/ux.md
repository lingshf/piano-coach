# Piano Coach UX

How the apps look and talk to the player, on every platform. The rules behind it are D11 and D12 in
[domain.md](domain.md) (profiles, stars, library) and R9 in [matching rules](../spec/matching-rules.md);
this page covers layout and wording only. Each platform follows its own system conventions within it.

## Principle

Piano Coach is for adult and general learners, not designed for children. **Beautiful, simple and easy to use
matter most.**

- Calm, modern, native look: restrained colour (one accent plus neutrals), clear typography, generous whitespace.
- No cartoon art, playful copy or emoji in labels. Wording is short, plain and neutral.
- Platform-standard controls and touch targets (44 pt iOS, 48 dp Android, WinUI defaults); no oversized buttons
  as a rule.
- One task per screen. A control the player does not need right now is not on screen; it lives one tap away
  (popover, sheet, menu) or in Settings.

## Navigation

Top level: **Home**, **Library**, **History**, with **Settings** at the bottom of the navigation. Every screen shows,
top right, a piano status pill (tap: reconnect popover), the profile avatar (tap: switch profile) and Settings.

| Screen | Contents |
| --- | --- |
| Home | Continue the last piece (one tap to practise), today's practice time against the daily goal, recent pieces |
| Library | Search, level and filter chips, piece list or cards (see Library); "+" menu for import (MusicXML, PDF via OMR) |
| Piece detail | Titles, composer, level, length, best stars; score preview; practice settings card; **Start** and **Listen**; ⋯ menu for quick fix, open in MuseScore/Audiveris, save as, delete |
| Practice | Focused practice screen (below) |
| Report | Stars, best-ever note, time, accuracy, **Most mistakes** (up to three measures, "m. 7 · 3", lightly tinted on the score); **Again**, **Practise these measures** (only when there are mistakes), **Back** |
| History | Per-profile sessions, practice days, progress per piece; per piece, **Most mistakes** over all its saved sessions with **Practise these measures** |
| Settings | Piano (input, output, demo output), profiles, score tools, display (theme, zoom default), about and attributions |

Flow: Home or Library → Piece detail → Practice → Report → Detail or Home. Continuing the last piece takes at most
2 taps from launch.

## Practice settings

The settings card on the detail screen holds: hands (left, right, both), section (all or measure range), mode (wait or
tempo), tempo presets 50/75/90/100 % and **More** (custom tempo, tempo ladder, practise in chunks, hands in turn, goal, metronome and count-in). The same settings open
from the practice screen's summary chip, which pauses practice first. Changes apply to the next pass.

## Practice screen

- **Top bar** (≤ 48 px/pt/dp): back, title, settings summary chip (e.g. "Right · 75 % · m. 5–12"), piano status dot, ⋯.
- **Score** fills the rest: at least 75 % of a 1280×800 window with a piano connected. Without a piano the on-screen
  keyboard may take space (the score keeps at least 60 %), and one click on the keyboard toggle hides it and restores
  75 %. Follow keeps the current measure and the next system visible (D10); after the player scrolls away, a "Back to current" button appears.
- **Bottom transport** (≤ 56): play/pause, restart, progress ("Pass 2/3 · m. 8"), demo, keyboard toggle, ⋯ (zoom).
- At most 8 persistent controls. The on-screen keyboard is hidden by default when a piano is connected.
- Errors and notices are a transient banner, never a permanent panel. When the piano disconnects, practice pauses and
  the banner offers **Reconnect**.
- A finished practice opens the report. Shortcuts where there is a keyboard: Space play/pause, R restart, D demo,
  H hands, [ ] section, Esc back. Animations stay still with the system's reduce-motion setting.

## Platforms

| Platform | Navigation | Secondary controls |
| --- | --- | --- |
| Windows | NavigationView (left), CommandBar on practice | Flyout, ContentDialog only for destructive confirmation |
| iPad | NavigationSplitView sidebar, toolbar | Popover; sheet for import and settings |
| Android phone (< 600 dp) | Bottom NavigationBar; practice is full screen | ModalBottomSheet |
| Android tablet (≥ 600 dp; ≥ 840 dp expanded) | NavigationRail | Bottom sheet or side sheet |

Existing AutomationIds, testTags and accessibility identifiers are kept or renamed in the same change as their tests.

## Profiles

- **Start.** One profile opens straight to Home. Two or more show a picker with avatars and nicknames.
- **Profile.** A nickname and an avatar (initials or a simple abstract picture; no cartoon animals). Never a real name,
  birthday, e-mail or photo. Up to 6 per device.
- **Managing profiles** lives in Settings: add, rename, delete (asks again and names what is deleted). Every profile
  sees the same app; there are no kid, adult or parent modes.
- **Switching** from the avatar on any screen; switching never shows another profile's history or stars.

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

## Visual style

- One palette and type scale for every platform, in light and dark themes, following the Principle.
- Empty, loading and error states each have one short sentence that says what to do next.
- Built-in pieces from PDMX show their attribution line (`fixtures/complex/SOURCES.md`) on the detail and About
  screens.

## Acceptance

- **Unit tests:** create, rename and delete profiles; data isolated between profiles; the `fixtures/stars/stars.json`
  cases (R9).
- **E2E with the fake piano:** launch → continue the last piece in ≤ 2 taps; pick a piece, change hands and tempo on
  the detail screen, practise, open the settings chip (practice pauses), finish, see the report and its stars; switch
  profile and see none of the first profile's history.
- **Layout checks:** at most 8 persistent practice controls; with a piano connected the score covers ≥ 75 % of a
  1280×800 window (Windows, iPad landscape) and of an Android phone in landscape. Without a piano, with the on-screen
  keyboard shown, it covers ≥ 60 %, and hiding the keyboard (one click) restores ≥ 75 %.
- **Screenshots in CI:** Home, Library, Detail, Practice, Report and Settings on every platform, light and dark, for
  review and QA.
