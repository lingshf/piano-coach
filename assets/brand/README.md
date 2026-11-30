# Piano Coach icon

The mark is the author's initials, L and S, drawn as part of a piano score:

- The L's upright is an ivory piano key with a black key inside it.
- The L's foot turns into a calligraphic S, shaped like a phrase slur.
- The S ends in a teal note head.

The style is calm and not childish (see [ux.md](../../docs/ux.md) Principle). The icon was hand-built from the
approved concept; `build.py` generates every SVG from one geometry.

## Files

| File | Use |
| --- | --- |
| `icon.svg` | Master app icon. Full-bleed square with no rounded corners; each platform applies its own mask. Use it at 48 px and above. |
| `icon-dark.svg` | Dark and tinted appearance (iOS 18 dark icon; Windows dark taskbar where wanted) |
| `icon-small.svg`, `icon-small-dark.svg` | 16–32 px (Windows `.ico` 16/24/32, title bar, favicon). Larger mark, heavier key frame, no divider line. |
| `icon-foreground.svg` | Android adaptive foreground. Transparent, with the mark inside the 66/108 safe circle. |
| `icon-background.svg` | Android adaptive background (the gradient) |
| `icon-monochrome.svg` | Android 13+ themed icon, and any one-colour use. Only the alpha matters. |
| `png/*-{1024,180,48,16}.png` | Previews and raster sources |

## Colours

| Role | Light | Dark |
| --- | --- | --- |
| Background gradient (top-left → bottom-right) | `#FBF6EC` → `#E4D3BA` | `#2B2926` → `#171614` |
| Ink (frame, black key, S) | `#1E1D1B` | `#EDE6D8` (black key `#1C1B19`) |
| Ivory key | `#FBF7EF` | `#EDE6D8` |
| Note head (teal) | `#4E7E7B` | `#7FB3AE` |

## Platform use

- **Apple:** a single 1024 × 1024 PNG from `icon.svg` (plus `icon-dark.svg` for the dark variant) in `AppIcon`.
  Don't round the corners; the system masks them.
- **Windows:**
  - App/taskbar `.ico`: sizes 16, 24 and 32 from `icon-small.svg`; 48 and 256 from `icon.svg`.
  - MSIX logos come from `icon.svg`.
- **Android:**
  - `ic_launcher` adaptive icon: `icon-foreground.svg` as the foreground, `icon-background.svg` as the background and
    `icon-monochrome.svg` as the monochrome layer, all converted to vector drawables.
  - Legacy and Play Store icons come from `icon.svg`.

## Regenerate

```
python assets/brand/build.py
python assets/brand/render.py icon.svg icon-dark.svg icon-small.svg icon-small-dark.svg icon-foreground.svg icon-background.svg icon-monochrome.svg
```

`render.py` uses headless Edge and Pillow. Set `EDGE` to the path of another Chromium browser to use that instead.
