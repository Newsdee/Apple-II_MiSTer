# Apple II (MiSTer) — User Guide

Welcome. This guide is written for three kinds of reader:

1. **"I just want to play games."** → start at the
   [Quickstart](01-quickstart.md); you'll be booting disks in five minutes
   and can learn the rest as you go.
2. **"I want to understand every setting."** → the
   [OSD reference](06-osd-reference.md) documents every menu option,
   generated from the core's own configuration so it can't go stale.
3. **"I want the full Apple IIe experience."** → expansion cards
   (Mockingboard, mouse, Z80 SoftCard/CP/M, Saturn RAM), double-hires,
   80-column, and serial live in the later chapters.

## Chapters

| # | chapter | status |
|---|---|---|
| 01 | [Quickstart](01-quickstart.md) | ✅ written |
| 02 | [Disks & media](02-disks-and-media.md) | ✅ written |
| 03 | Game library guide — finding software, per-game settings table | ✍️ seeded in ch.02, to expand |
| 04 | Display guide — RGB vs Color TV, artifact colors, palettes, NTSC knobs | ⏳ pending video work landing |
| 05 | [Keyboard & input](05-keyboard-and-input.md) — key map, virtual keyboard, joystick/paddles | ✅ written |
| 06 | [OSD reference](06-osd-reference.md) | ✅ generated + described |
| 07 | Sound — Mockingboard, drive sounds, stereo mix | planned |
| 08 | Save states | planned |
| 09 | Cards & slots — Z80/CP/M, mouse, Super Serial, Saturn RAM, clock | planned |
| 10 | Advanced & compatibility — CPU choice, PAL, WOZ internals, video ROMs | planned |
| 11 | Troubleshooting & FAQ | planned |

## Images

Mock OSD screenshots in [`img/`](img/) are **generated from the core's
CONF_STR** by `tools/osd_svg.py` (same tool that generates chapter 06).
Regenerate after any OSD change:

```
python tools/osd_svg.py ../Apple-II.sv --all-pages -o docs/user/img/
python tools/osd_svg.py ../Apple-II.sv --emit-md \
    --desc docs/user/osd_descriptions.md \
    -o docs/user/06-osd-reference.md
```

Option descriptions live in [`osd_descriptions.md`](osd_descriptions.md)
(keyed by CONF_STR header token) — edit prose there, then regenerate;
never hand-edit the generated chapter.

Camera photos of the real OSD (for authenticity anchors) go in `img/photo/`.

## Conventions used in this guide

- **OSD paths** are written `OSD → Hardware → Slot 4` (F12 opens the OSD).
- Option names and values appear exactly as on screen, in `code style`.
- ⚠ marks gotchas that cost real debugging time to find; they earned it.
- _(planned)_ links are chapters not yet written — the funnel order above
  is the writing order.
