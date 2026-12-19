# Quickstart — your first Apple II game in five minutes

This gets you from an SD card to a booting game. Everything here is verified
against the core's actual behavior; deeper topics link out.

## 1. You need

- A MiSTer FPGA setup (DE10-Nano, SDRAM board, SD card) — see the
  [MiSTer wiki](https://github.com/MiSTer-devel/Main_MiSTer/wiki) if this is
  your first core.
- The core file `Apple-II_YYYYMMDD.rbf` → copy to **`/media/fat/cores/`**
  on the SD card.
- Disk images of games/software → copy to **`/media/fat/games/Apple-II/`**
  (create the folder). `.woz` images are recommended — see
  [disks & media](02-disks-and-media.md) for why and what else works.

## 2. Boot a game

1. In the MiSTer menu, load the **Apple-II** core. You'll see the
   `Apple ][` boot screen (or Applesoft `]` prompt).
2. Press **F12** to open the OSD menu.
3. Choose **Drive 1**, browse to your game image, press enter.
   The disk **boots automatically** — no reset needed for floppy images.
4. Multi-disk games: when the game asks for the next disk, open the OSD and
   mount it over Drive 1 (or pre-mount side B in Drive 2).

## 3. The keys that matter

| key | does |
|---|---|
| **F12** | MiSTer OSD menu |
| **F2** | Apple II RESET |
| **F5 / F6** | load / save state (slot chosen in OSD → Save States) |
| **F8** | cycle RGB palettes (NTSC //e, IIgs, AppleWin, Custom) |
| **F9** | cycle monitor modes (color, B&W, green, amber) |
| **F10** | show/hide the **virtual keyboard** |
| **Alt** | Open Apple () key |
| **Win / Cmd** | Closed Apple () key |

The Apple IIe keyboard is almost 1:1 with a PC keyboard; the two Apple keys
and RESET are the ones people miss. The **virtual keyboard** (F10) covers
everything else, and is controllable entirely from a gamepad — see
[OSD reference, page 4](06-osd-reference.md#page-4--virtual-keyboard).

## 4. First settings worth a look (OSD → Audio & Video)

- **Display Type** — the big one:
  - `RGB Monitor`: sharp, VGA-like pixels.
  - `Color TV`: emulated NTSC composite — the look most 1980s games were
    *designed* for (color "artifacts" are a feature, not a bug: Lode Runner
    platforms, Karateka's sunset). When a game's colors look wrong on RGB,
    try Color TV before anything else.
- **Scandoubler Fx** — `CRT 25%` adds scanlines for a vintage feel.
- **Aspect ratio / Scale** — `Original` + `Normal` is the faithful default;
  Full Screen stretches to your display.
- **Disk drive sound** (OSD → Hardware) — mechanical drive noises
  (head stepping, track-0 thunk, motor hum), with drive 1 on the left
  speaker and drive 2 on the right. Off by default; try `On (2x)`.

Every option in the menu is documented in the
[OSD reference](06-osd-reference.md).

## 5. Joystick

Plug in a USB gamepad; MiSTer asks you to map it the first time
(SNES-style layout: A/B/X/Y, L/R, Start/Select). **Start** opens the virtual
keyboard by default; mapping details and Joy-to-Keys are in
[OSD reference, page 4](06-osd-reference.md#page-4--virtual-keyboard).

## 6. It didn't boot — now what?

- Blank screen after mounting → press **F2** (RESET). Some disk images need
  a reset after mounting.
- `?NO DISK` / clicking → the image may be a format the core can only
  *read-convert* (see the [formats table](02-disks-and-media.md#formats));
  try the `.woz` version of the same game if one exists.
- Garbage instead of a boot → DO/PO sector-order mixup on a `.dsk` file —
  same link.
- Anything else → [troubleshooting chapter](11-troubleshooting.md) _(planned)_.

## Where to next

- [Disks & media](02-disks-and-media.md) — formats, two drives, hard disk, WOZ
- [Game library guide](03-game-library.md) _(planned)_ — where software lives,
  starter recommendations
- [Display guide](04-display-guide.md) _(planned)_ — RGB vs Color TV in depth
- [Full OSD reference](06-osd-reference.md) — every option, every page
