# Keyboard & input

Three ways to control the machine: a PC keyboard (near 1:1), the on-screen
**virtual keyboard** (covers everything else, gamepad-friendly), and
**joystick/paddle/mouse** options for games.

## PC keyboard

Letters, digits, punctuation, Ctrl, and Return map as you'd expect. The
keys that differ from a modern keyboard:

| PC key | Apple IIe key | notes |
|---|---|---|
| **Alt** (left) | Open Apple | the "left option" key in Apple manuals |
| **Win / Cmd** | Closed Apple | the "right option" key |
| **Backspace** | left-arrow / DEL | the IIe has no backspace — the left arrow *is* delete |
| **Arrow keys** | Apple arrow keys | all four work (the real IIe only has left/right/down — up is a bonus) |
| **Esc** | Esc | works; some software also uses Ctrl+C for cancel |
| **Caps Lock** | Caps Lock | latched, like the real machine |
| **F2** | RESET | the Apple IIe reset key |
| **F5 / F6** | restore / save state | slot chosen in OSD → Save States |
| **F8** | cycle RGB palette | NTSC //e → IIgs → AppleWin → Custom |
| **F9** | cycle monitor mode | color → B&W → green → amber |
| **F10** | virtual keyboard | show/hide |
| **F12** | MiSTer OSD | the menu itself |

⚠ A real IIe has **no lowercase in ROM by default** — this core's video
ROM includes the lowercase generator (as a real enhanced //e does), so
typing case works; very old software may still display it as uppercase.
That's authentic, not a bug.

## Virtual keyboard (OSK)

For everything a PC keyboard can't do, and for couch play with a gamepad
only. Enable via OSD → Virtual keyboard → `On`, or just press **F10** /
gamepad **Start**.

Gamepad controls (SNES layout assumed):

| button | action |
|---|---|
| D-pad | move the key cursor |
| **A** | press the selected key |
| **B** | back (Apple II programs use the left arrow as backspace) |
| **X** | space |
| **R** | Return |
| **L** | move the whole overlay to the top of the screen (and back) |
| **Select** | cycle transparency (100/75/50/25%) |
| **Start** | show/hide the overlay |

The OSK also has a **CMD** button where the Apple II's RESET key sat, for
the three classic reset chords:

- **WARM** — Ctrl+Reset (warm reboot)
- **COLD** — Ctrl+Open Apple+Reset (the "reboot to the language card" chord)
- **TEST** — Ctrl+Closed Apple+Reset (diagnostics self-test on a //e)

While the OSK is open, gamepad buttons don't leak into Joy-to-Key
mappings (the core zeroes the joy bus during overlay use) — you can't
accidentally trigger game inputs while typing.

## Joystick & gamepad

Plug in a USB gamepad; MiSTer prompts for mapping the first time
(D-pad + A/B/X/Y/L/R/Start/Select). The mapping is stored per-core.

- **OSD → Virtual keyboard → Joystick to keys** (`On`) + an **A2K**
  profile file (from `games/Apple-II/Joy2key/`) turns button presses into
  keystrokes — for keyboard-only games and menus.
- Paddle games (Kaboom!, Lemonade Stand, most edutainment): OSD →
  Hardware → **Paddle as analog** (`X` or `Y`) drives paddle 0 from your
  analog stick; **Analog X center** trims the middle; **Analog X/Y**
  swaps axes for games that wire paddles the other way.
- **Joystick mode** (`Absolute`/`Relative`) changes how pointer-style
  input reports position — Absolute for most games, Relative for software
  that expects mouse-style deltas.

## Mouse

Set **Slot 4** (or Slot 5) → `Mouse` in OSD → Hardware. Works with
Apple-compatible mouse software (GEOS, Mouse Paint, Carmen Sandiego's
mouse releases, Dazzle Draw). A USB mouse maps straight through; no
driver setup needed.

## Two-player notes

The core accepts multiple USB gamepads; player 2 uses the second mapped
controller (joystick_1). Paddle-as-analog currently routes player 1's
stick — for two-player paddle games, use the OSD axis/swap options or
keyboard mappings.

---
*Sources: upstream README (shortcuts, OSK chords), `rtl/keyboard.v`
(PS/2→Apple scancode table), `Apple-II.sv` (`joystick_input` wiring,
joy-bus zeroing during OSK), CONF_STR pages 3-4.*
