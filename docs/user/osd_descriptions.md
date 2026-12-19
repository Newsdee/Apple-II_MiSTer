# OSD option descriptions (sidecar for tools/osd_svg.py --emit-md)
#
# One section per option, keyed by the CONF_STR header token (the part
# before the first comma, e.g. `## P3o12`). The generator inserts the text
# under "**What it does:**" for the matching option. Keep entries factual;
# cite RTL when the behavior is subtle. Regenerate the reference chapter
# after editing this file:
#
#   python tools/osd_svg.py ../Apple-II.sv --emit-md \
#       --desc docs/user/osd_descriptions.md -o docs/user/06-osd-reference.md

## P0O3
Selects the video output path. **RGB Monitor** renders sharp, VGA-like
pixels; NTSC artifact colors are computed by the core's color model.
**Color TV** runs the video through a full NTSC composite emulation —
encoded to a composite waveform and decoded back, like a 1980s television
wired to the //e's video jack. Games that pick colors via NTSC artifacts
(Lode Runner, Karateka, most HGR titles) look "correct" only in Color TV.
`status[3]`.

## D0P0OOP
The artifact-color palette used in **RGB Monitor** mode: `NTSC //e`
(authentic //e), `Apple IIgs`, `AppleWin` (match those emulators' looks),
or `Custom` (load your own file via the A2P entry below). **F8** cycles
palettes without opening the OSD. Grayed out in Color TV mode (the
composite path has its own controls). `status[25:24]`.

## d0P0O12
Tuning presets for the **Color TV** composite decoder: `Calibrated`
(reference decode), `Eyeballed` (smoothing on — matches how a real TV
softens the picture), `Punchy`, `Muted` (smoothing + sharpness). Grayed
out in RGB Monitor mode. `status[2:1]`.

## P1O5
CPU core selection: **65C02** (default — the CMOS chip in a real //e, and
what the vast majority of software expects) or **6502** (the original NMOS
chip). A handful of early titles rely on 6502 undocumented-opcode timing
and misbehave on a 65C02 — switch here if a game crashes oddly.
`status[5]`.

## P1OM
**NTSC** (60 Hz, default) or **PAL** (50 Hz) machine timing. Some
European releases and demos check or rely on PAL timing. Leave NTSC unless
software asks otherwise. `status[22]`.

## P1oC
When **On**, the emulated machine freezes while the OSD menu is open —
handy for mounting disks in a game that would otherwise keep running (and
keep dying). Off by default. `status[44]`.

## P1ON
Character-generator ROM: **US** (standard //e glyph set) or **LOCAL**
(international/lowercase variant). Affects text rendering only.
`status[23]`.

## P1F1
Load a custom video/character ROM **BIN** file (from
`games/Apple-II/`). Overrides the built-in ROM selected above until reset.

## P2O78
How much of each audio channel bleeds into the other: `none` (hard
stereo), 25/50/100%. 100% = mono summed. Use with Mockingboard stereo
content; most games are mono anyway. `status[8:7]`.

## P2OJK
Monitor phosphor emulation: **Color** (default), **B&W**, **Green**, or
**Amber** monochrome looks. **F9** cycles these live. `status[20:19]`.

## P2FC2
Load a **Custom RGB Palette** file (A2P format) from
`games/Apple-II/Palettes/`. Becomes the `Custom` entry of the RGB palette
option.

## P2OG
**Double** (default): the video pipeline runs pixels at 2× the Apple II's
dot rate (14.3 MHz vs 7.16), which is what makes smooth NTSC artifact
colors possible — this is how the core computes artifact phase. **Normal**
runs native dot rate. Keep Double unless you're experimenting.
`status[16]`.

## P2OL
In **Color TV** mode, decides whether 40-column *text* also goes through
the composite encoder: `Composite` = authentic fringing on text (as a real
TV shows), `Clean` = crisp text with only graphics composited. Default
`Clean`. `status[21]`.

## P2O[125:124]
Fine-tune the composite decoder's color phase in steps of 3 (`0/3/6/9`).
Only meaningful in Color TV mode. Part of the removable NTSC knob block.
`status[125:124]`.

## P2O[123:122]
Composite brightness offset. Color TV mode only. `status[123:122]`.

## P2O[127:126]
Composite color saturation offset. Color TV mode only. `status[127:126]`.

## P2O[121:120]
Composite contrast offset. Color TV mode only. `status[121:120]`.

## P2o0
The two-line vertical comb filter for artifact colors — mimics a real TV's
comb stage (averages chroma across two lines, keeping luma). **On**
(default) = smoother, more authentic artifacts; **Off** = raw decode with
more fringing. Applies to both RGB artifact rendering and Color TV.
Active-low: `~status[32]`.

## P2O9B
Post-processing effects on the scandoubled output: `None`, `HQ2x`
(smoothing upscale), or `CRT 25/50/75%` (scanline darkening). Pure
display taste; no effect on emulation. `status[11:9]`.

## P2OCD
Output aspect: **Original** (4:3-ish, faithful), **Full Screen** (stretch
to display), or two user-configurable ARC slots. `status[13:12]`.

## P2OEF
Scaler mode: `Normal`, `V-Integer` (integer vertical scaling),
`Narrower/Wider HV-Integer`. Standard MiSTer scaler behavior.
`status[15:14]`.

## P3OST
Card in **slot 4**: `Mocking board` (six-voice AY-3-8913 music/speech —
many late-era games require it), `Mouse` (Apple-compatible mouse card),
`Z80 Softcard` (Microsoft SoftCard clone — runs **CP/M** at ~2 MHz with
the Z80 CPU), or `Empty`. `status[29:28]`.

## P3OUV
Card in **slot 5**: `Mouse`, `Mocking board`, `256K Saturn` (Saturn 128K
RAM expansion — 256 KB total language-card RAM; utility disks available
from apple2online.com), or `Empty`. Note: save states are disabled while
the Saturn card occupies slot 5. `status[31:30]`.

## P3O6
Swap the two paddle axes (some games wire paddles differently).
`status[6]`.

## P3OHI
Use a gamepad's **analog stick** as a paddle: `No`, `X` (stick X axis
drives paddle 0), or `Y`. Paddle games (Kaboom!, Lemonade Stand) then play
with modern thumbsticks instead of dial-twirling. `status[18:17]`.

## P3o46
Centering trim for the analog-stick paddle (`0` to `-72`, `+32/+48`).
Adjust if the paddle never reaches one screen edge. `status[38:36]`.

## P3o7
Mouse/paddle reporting mode: `Absolute` (position maps straight to screen
— most games) or `Relative` (motion deltas — some software expects this).
`status[39]`.

## P3o3
Show the on-screen disk-activity LED (drive spinning, read/write, HDD
access). Turn **No** for clean screenshots. `status[35]`.

## P3o12
Synthesized mechanical **drive sounds**: head-step clicks, the track-0
thunk, spindle hum. `Off` (default), `On (2x)`, `On (4x)` volume. Stereo
placement is fixed to match a real desk: **drive 1 → left speaker, drive
2 → right** — dual-drive loading is audibly directional. Engine notes:
events are tapped from the WOZ flux drives (`STEP_EVENT`/`TRACK0_EVENT`),
motor state from `D*_MOTOR_ON`; gain ladder verified by
`tools/tb_sound_ladder.sv` and placement by `tools/tb_sound_pan.sv`.
`status[34:33]`.

## P4oA
Enable the on-screen **virtual keyboard** (also toggled with **F10** or a
mapped gamepad **Start**). Covers every key a PC keyboard can't reach.
`status[42]`.

## P4o89
Virtual-keyboard transparency: 100% (solid) down to 25% (barely there —
play while it hovers). `status[41:40]`.

## P4oB
**Joy-to-keys**: translate gamepad buttons into Apple II keystrokes via a
loaded profile (A2K below) — for games that only accept keyboard.
`status[43]`.

## P4F3
Load a **Joy2Key** profile (A2K file) from `games/Apple-II/Joy2key/`.

## d8P5oD
Master switch for **save states to SD card** (F6 save / F5 restore).
Grayed out when states are unavailable: Saturn card in slot 5, Z80
SoftCard in slot 4, or a state transaction in flight (`allow_ss` gating in
`Apple-II.sv`). States capture CPU + 128 KB RAM; **disk contents are NOT
saved** — like real hardware. `status[45]`.

## P5oEF
Which of the four save-state slots F5/F6 use. Per-game states are keyed by
the mounted disk image. `status[47:46]`.

## P5rG
Action: save state now (same as **F6**). `status[48]` when triggered.

## P5rH
Action: restore state now (same as **F5**). `status[49]` when triggered.

## R0
Action: cold-reset the machine (same as **F2** / the MiSTer user button).
`status[0]` pulses.

## OQR
Write-protect mounted disk images: `None`, `Drive 1`, `Drive 2`, or
`Drive 1 & 2`. Only **WOZ** images persist writes, so this mainly guards
WOZ masters. `status[27:26]`.

## S0
Mount a floppy image into **Drive 1** (slot 6 Disk II). Formats:
WOZ/NIB/DSK/DO/PO. Floppy images auto-boot on mount.

## S2
Mount a floppy image into **Drive 2**. Same formats as Drive 1.

## S1
Mount a **hard-disk image** (HDV, 32 MB ProDOS) on the slot 7 controller.
Does not auto-boot: press F2 or `PR#7` after mounting.
