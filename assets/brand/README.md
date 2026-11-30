# Piano Coach icon

Three bold piano keys on a solid deep-teal tile. The middle key is gold: the key the coach asks you to play next.
The two black keys are cut out, so the tile shows through. The author's initials, L·S, are engraved small at the foot
of the gold key; they are dropped in the small and monochrome variants. The style is calm and adult (see
[ux.md](../../docs/ux.md)).

## Files

| File | Use |
| --- | --- |
| `icon.svg` | Master app icon: full-bleed square, no rounded corners (each platform masks it). 48 px and above. |
| `icon-dark.svg` | iOS dark appearance only. Windows uses the teal icon in both themes. |
| `icon-small.svg`, `icon-small-dark.svg` | 16–32 px (Windows `.ico` 16/24/32, title bar, favicon): rounded tile with transparent corners, wider key gaps, no L·S |
| `icon-foreground.svg` | Android adaptive foreground: the keys on transparency, inside the 66/108 safe circle |
| `icon-background.svg` | Android adaptive background: the teal gradient |
| `icon-monochrome.svg` | Android 13+ themed icon and one-colour use (alpha only, no L·S) |
| `png/*-{1024,180,48,16}.png` | Previews and raster sources |
| `png/taskbar-preview.png` | 24 and 32 px on light and dark Windows taskbars beside typical colourful icons, previous icon as "before" |

## Colours

| Role | Light | Dark |
| --- | --- | --- |
| Tile gradient (top-left → bottom-right) | `#21766F` → `#0E4A49` | `#22292A` → `#0D1112` |
| White keys | `#FBF5E9` | `#E9F2EF` |
| Accent key (gold) | `#F0B44C` | `#F0B44C` |
| Black keys | cut out, the tile shows through | same |
| L·S engraving | `#0E4A49` | `#0D1112` |

## Platform use

- **Apple:** `AppIcon` gets a 1024 × 1024 PNG of `icon.svg`, plus `icon-dark.svg` for the dark appearance. Don't round
  the corners.
- **Windows:**
  - `.ico`: 16, 24 and 32 from `icon-small.svg`; 48 and 256 from `icon.svg`. Use the teal icons in both themes.
  - MSIX logos come from `icon.svg`.
- **Android:**
  - `ic_launcher` adaptive icon: `icon-foreground.svg`, `icon-background.svg` and `icon-monochrome.svg` as vector
    drawables.
  - Legacy and Play Store icons come from `icon.svg`.

## Regenerate

```
python assets/brand/build.py
python assets/brand/render.py icon.svg icon-dark.svg icon-small.svg icon-small-dark.svg icon-foreground.svg icon-background.svg icon-monochrome.svg
```

`render.py` uses headless Edge and Pillow. Set `EDGE` to the path of another Chromium browser to use that instead.
