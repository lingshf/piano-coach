# Piano Coach icon

The mark is the author's initials, L and S, drawn as part of a piano score:

- The L's upright is an ivory piano key with a black key inside it.
- The L's foot turns into a calligraphic S, shaped like a phrase slur.
- The S ends in a teal note head.

Ivory mark on a solid deep-teal tile with a gold note head, so it holds its own beside full-colour icons on a
taskbar or home screen. The style is calm and not childish (see [ux.md## Files

| File | Use |
| --- | --- |
| `icon.svg` | Master app icon: full-bleed square, no rounded corners (each platform masks it). 48 px and above. |
| `icon-dark.svg` | iOS dark appearance only. Too dark for a dark Windows taskbar; Windows uses the teal icon in both themes. |
| `icon-small.svg`, `icon-small-dark.svg` | 16–32 px (Windows `.ico` 16/24/32, title bar, favicon): rounded tile with transparent corners, heavier mark, no divider |
| `icon-foreground.svg` | Android adaptive foreground: ivory mark, transparent, inside the 66/108 safe circle |
| `icon-background.svg` | Android adaptive background: the teal gradient |
| `icon-monochrome.svg` | Android 13+ themed icon and one-colour use (alpha only) |
| `png/*-{1024,180,48,16}.png` | Previews and raster sources |
| `png/taskbar-preview.png` | 24 and 32 px on light and dark Windows taskbars beside typical colourful icons, with the previous sand icon as "before" |

## Colours

| Role | Light | Dark |
| --- | --- | --- |
| Tile gradient (top-left → bottom-right) | `#21766F` → `#0E4A49` | `#22292A` → `#0D1112` |
| Mark (key, S) | `#FBF5E9` | `#E9F2EF` |
| Black key and divider | cut out, the tile shows through | same |
| Note head (gold) | `#F0B44C` | `#F0B44C` |

## Platform use

- **Apple:** `AppIcon` gets a 1024 × 1024 PNG of `icon.svg`, plus `icon-dark.svg` for the dark appearance. Don't round
  the corners.
- **Windows:**
  - `.ico`: 16, 24 and 32 from `icon-small.svg`; 48 and 256 from `icon.svg`. Use the teal icons, not the dark ones,
    in both themes.
  - MSIX logos come from `icon.svg`.
- **Android:**
  - `ic_launcher` adaptive icon: foreground, background and monochrome layers as vector drawables.
  - Legacy and Play Store icons come from `icon.svg`.

on-monochrome.svg` as the monochrome layer, all converted to vector drawables.
  - Legacy and Play Store icons come from `icon.svg`.

## Regenerate

```
python assets/brand/build.py
python assets/brand/render.py icon.svg icon-dark.svg icon-small.svg icon-small-dark.svg icon-foreground.svg icon-background.svg icon-monochrome.svg
```

`render.py` uses headless Edge and Pillow. Set `EDGE` to the path of another Chromium browser to use that instead.
