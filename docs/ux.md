# Piano Coach UX

How the apps look and talk to the player, on every platform. The rules behind it are D11 in
[domain.md](domain.md) (profiles, parent gate, stars) and R9 in [matching rules](../spec/matching-rules.md);
this page covers layout and wording only. Each platform follows its own system conventions within it.

## What similar apps do

Simply Piano, Piano Maestro, Flowkey, Skoove and Yousician share a few patterns: one big "continue" entry on the
home screen, a shelf of pieces as cards, stars or a score after each piece, wait mode as the default, and a profile
per family member. Piano Coach takes those, keeps real staff notation (no falling-notes view), and adds nothing
that needs an account or the network.

## Profiles

- **Start.** One profile opens straight to its home. Two or more show a picker of large pictures with nicknames.
- **Profile.** A nickname, a preset picture (animals and faces) and kid or adult mode. Never a real name, birthday,
  e-mail or photo. Up to 6 per device.
- **Parent area.** Adding, renaming and deleting profiles, settings, MusicXML import and MIDI device setup live here,
  behind a parent gate (for example the sum of two two-digit numbers; long-pressing alone is not enough for a kid
  profile). Deleting a profile asks again and names what is deleted.
- **Switching.** Always possible from the home screen without the gate; switching never shows another profile's
  history or stars.

## Kid mode

- **Home.** A big "Continue" card for the last piece, the shelf of pieces as cards with their best stars, this week's
  practice stickers (one per day practised) and today's goal as a progress bar.
- **Size.** Touch targets at least 56 dp/pt; larger body text; buttons are an icon plus two or three words; at most
  three main actions per screen.
- **Practice.** Wait mode, goal one clean pass. Hands as hand icons (left, right, both); speed as tortoise (50 %),
  rabbit (75 %) and normal (100 %).
- **Feedback.** Never a red cross or the word "wrong". A wrong note shows an orange "Try again" hint; a match flashes
  green. A finished practice shows its stars with a short animation, and says when it beats the best. With the
  system's reduce-motion setting on, nothing animates.

## Adult mode

Keeps today's denser practice screen (sections, goal, tempo percent, report), with the same profiles, stars and
history, in the shared visual style.

## Shared visual style

- One palette and type scale for both modes, in light and dark themes.
- The score gets as much space as possible; the current measure and the next system stay visible (D10).
- Empty, loading and error states each have a short, friendly sentence that says what to do next.
- Built-in pieces from PDMX show their attribution line (`fixtures/complex/SOURCES.md`) under the score and on the
  About screen.

## Acceptance

- **Unit tests:** create, rename and delete profiles; data isolated between profiles; old history moved into the
  default profile; the `fixtures/stars/stars.json` cases (R9); the parent gate blocks a child's actions.
- **E2E with the fake piano:** pick a kid profile, practise a piece, see its stars, switch to another profile and see
  none of the first profile's history.
- **Screenshots in CI:** kid home, profile picker, practice screen and result screen on every platform, for review and
  QA.
