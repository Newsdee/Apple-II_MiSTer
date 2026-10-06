# Expert review brief — Situation Critical HGR "breathing" + geometry (ntsc35 state)

Self-contained brief for an independent FPGA/video-pipeline expert. No session history
required. Project: `E:\MiSTer\Apple-II_FPGAdev\Apple-II_MiSTer` (branch `video-fixes-cb24855`),
Quartus 17 Lite, Cyclone V 5CSEBA6U23I7, Apple IIe core. The human owner compiles/flashes
hardware in ~20-minute cycles; each wrong build is expensive. The next build is "ntsc36".

## 1. The problem

In the "Situation Critical" (SC) test game (1984 HGR title):
1. **RGB "breathing"**: slow periodic wobble (visible as ~1-frame position/width pulses).
   Color TV mode does NOT breathe. 40-col text, 80-col, and Batman (DHGR) do NOT breathe.
2. **SC colors** differ from the accepted ntsc27-era palette (the user's reference look:
   khaki/green CRITICAL title, blue water). Current = blue-shifted.
3. **SC right edge** must not be clipped (the original bug that started this effort:
   X0 window clipped the last letter of the credits line).
4. **SC content position**: currently at x0..551 in a W=552 frame; user says "the A of Alex
   is too far left" vs the ntsc27-era x7..559 reference.
5. **CTV**: current CTV image shifted too far RIGHT vs ntsc33 ("was perfect before").
6. **Batman / text / 80-col must stay byte-identical** (all HW-verified stable).

## 2. ntsc35 current state (staged tree, HW-tested 2026-10-06 13:18)

- SC runs on the machine **early/720 grid** (the upstream `$C05F` DHIRES quirk is kept live;
  a "real IIe $C030/$C034" root fix was tried and REVERTED — see §4).
- Selectors in `rtl/apple2.v`: `HGR_MODE = GR2 & ~EARLY_VIDEO & ~TEXT_MODE` (pure HGR,
  normal grid → window raw `[0..559]`); `HGR80_MODE = GR2 & ~TEXT_MODE & ~COL80 & DHIRES_MODE`
  (SC quirk state → window raw `[7..566]`, i-space `[32..591]`); everything else X0
  (raw `[0..552] + [905..911]`, i-space `[18..577]`).
- `rtl/video/vga_controller.v`: window select `raw_active` per class; 2x (14.318 MHz) color
  decode: `shift_color = (shift_reg[4:1] << hcount[1:0]) | (shift_reg[4:1] >> (4 - hcount[1:0]))`.
- `rtl/video/video_pipeline.sv`: composite (CTV) tap `hshift_idx = 14 + (smear?7:0) -
  (HGR80 ? 11 : (HGR ? 1 : 8))` → origin = idx + 12. HGR80 currently gets origin 7 — WRONG,
  see candidate (c).
- Debug markers still ON in FPGA builds (5 colored bars at raw hcount 300/320/340/360/380,
  3 samples wide, one per machine flag: GR2, ~TEXT, ~COL80, ~DHIRES, HGR_MODE).

### HW results ntsc35 (SC)
- RGB: W=552 frame; content x0..551; 4 rapid captures: 3 of 4 byte-identical, 1 frame with
  right edge 32px short (x519 vs x551) → periodic correction pulse, not width oscillation.
  Markers: RED/GREEN/BLUE present (SC: GR2=1 TEXT=0 COL80=0 DHIRES=1).
- Colors: CRITICAL title accents measured (32,128,240) blue / (80,128,176) steel — NOT the
  accepted khaki (192,240,112)+green (48,112,0) of the ntsc27 era.
- CTV: shifted too far right vs ntsc33 (origin 25 tap).
- Batman RGB: OK (unchanged, X0 window, correct colors, no breathing).

## 3. Evidence base (verify these before relying on them)

### 3.1 HPS behavior rules (hardware-proven over weeks)
- The HPS frame builder (`video_calc`, `sys/hps_io.sv` ~L854) **freezes frame width from the
  FIRST content line's DE run** of the frame.
- Tolerance precedent: X0-class first line = 554 (Δ7 vs steady 560) → HPS TOLERATES (text and
  Batman are HW-stable). Non-wrapping windows with Δ≤7 are safe; wrap-720-class Δ19 visibly
  failed; a Δ0 class once destabilized static text (ntsc25); Δ8 (552, the current HGR80
  first line on the real machine) → HPS locks 552 and hunts → "breathing" (hypothesis:
  tolerance boundary ≈ 7 samples; UNPROVEN but consistent with all data).
- Steady core DE for the HGR80 window = 560 in simulation (`tools/tb_hps_probe.sv` scenario 5:
  first_run=560 max_run=560 hcnt=560, stable) — the real-machine first-line transient (552)
  is NOT reproduced in sim.
- HPS C++ is walled off (owner-parked "V1"); core-side fixes only.

### 3.2 Color / palette (measured across builds, same SC screen)
| build | machine grid | window origin (raw) | measured accent colors |
|---|---|---|---|
| ntsc27-era (accepted) | early | 18 (X0) | khaki (192,240,112) + green (48,112,0) |
| ntsc33 | normal | 25 (HGR) | purple (208,48,224) |
| ntsc34 (1-tap +1) | normal | 25+tap | orange (208,96,0) — user: "red/blue inverted" |
| ntsc35 | early | 7 (HGR80) | blue (32,128,240) |

- The 2x color decode is hcount-anchored: a display pixel's color = f(4-bit window,
  hcount[1:0]). The window **origin** changes both where the art is displayed AND which
  hcount phase each art pixel is decoded at → origin determines color phase.
  Observed: 1 origin step = 1 palette step (ntsc34 tap). 18→7 = 11 steps = 3 mod 4.
- **Proven limit** (analysis + ntsc34/35 HW): on the NORMAL grid the old palette is
  information-theoretically unreachable — the old phase reads FUTURE bits relative to the
  displayed pixel (no delay tap can supply them). Restoring the old palette REQUIRES the
  early grid (SC's quirk state), which ntsc35 has.
- **Open prediction (UNVERIFIED)**: palette phase cycles every 4 origin samples
  (4-step hcount[1:0] rotation), so origin 6 (18−6=12 ≡ 0 mod 4) should reproduce the
  accepted palette. If the true cycle is 8 or 16 (pixel-pairing effects), origin 6 fails
  and the closest X0-compatible origins are {2, 10, 14, ...}. Window [6..565] (origin 6)
  displays early-grid content (raw 7..566) at frame 1..560 → 1px left margin + 1px right
  clip (vs 7px/7px for X0, vs 0/0 for origin 7 with wrong palette).

### 3.3 Machine/timing facts (code + sim)
- `vga_controller.v` ~L325: `hcount` (the vga line grid) resets on the **machine HBL rising
  edge** (`last_hbl && !HBL`). The machine `HBLANK` output is latched from combinational
  `HBL` (H-counter based) **at RASRISE1** (`timing_generator.v` ~L131) — i.e. the vga grid
  phase inherits the machine orbit's RAS phase.
- Sim (`tools/tb_machine_line_timing.sv`, real machine+core, forced machine states):
  first-line-after-VBL DE anomaly per frame: normal-grid HGR state DE 536/offset 24; text
  state DE 542/offset 370; COL80/DHIRES early states: NO anomaly. Yet HW SC (early state)
  still breathes → the sim matrix does NOT fully predict HW (real 6502 + game code during
  VBL differs from the synthetic orbit).
- Seam/TAD pipeline: DE is raw_active delayed through a 9-stage seam window + 13/16-stage
  TAD chain (content-independent delay).

## 4. Candidate fixes for ntsc36

(a) **HGR80 window origin 7 → 6**: `raw [7..566]` → `raw [6..565]` in `vga_controller.v`
    (window select) + CTV tap origin 7→6 (idx 12−... see (c)). Restores accepted-palette
    class (if the 4-cycle model holds), keeps ~full width (1px clip), content at x1..559.
    Tiny constant change.
(b) **First-line DE stabilization** in `vga_controller.v`: detect the first active line
    after VBL (scoped to HGR/HGR80 classes only) and force that line's DE to exactly the
    steady-state geometry (560 wide, steady position) so the HPS locks 560 instead of 552.
    Risks: 1 line of possibly-transient pixels at frame top; does NOT fix breathing if the
    HPS is actually chasing per-frame HS/DE outlier lines rather than the frozen width;
    must not create a 2-run DE line (hard project rule: HPS mis-locks on those).
(c) **CTV tap fix**: HGR80 i-space window origin is 32 (raw 7 + 25 pipeline), so
    `hshift_idx` should be 20 (origin = idx+12) for HGR80, not 3; if origin 6 is chosen in
    (a), i-origin 31 → idx 19. Requires `HSHIFT_PIPE` ≥ 27 (currently 24) to survive
    smear(+7): idx 20+7=27. Composite pipe stages already exist up to 24 — extend param.
(d) **Accept W=552** (trim core DE to 552) — REJECTED (re-clips right edge = original bug).
(e) **HPS C++ (V1)** — owner-parked, off the table.

## 5. Hard constraints

- No HPS C++ changes. No re-tuning of stable modes (text/80-col/Batman byte-identical).
- No 2-run DE lines. Non-wrapping window classes only. Markers stay ON for one more
  readout (stripped in the build after). No savestate format changes.
- EOL discipline: LF-only repo files; preserve line endings on edits.
- Sim gates available: `tools/run_early_window.sh` (16 checks), `tools/run_hps_probe.sh`
  (HPS first-line class), `tools/run_machine_geom_span.sh`, Verilator lint.

## 6. The decision requested

1. Which of (a)/(b)/(c) belong in ntsc36, and in what combination (recommend ONE build)?
2. Is the mod-4 color-cycle model sound (check the decode in `vga_controller.v`), or is
   origin 6 a gamble? If a gamble, what origin/plan makes colors deterministic?
3. Is the Δ8-vs-Δ7 tolerance hypothesis the most likely breathing mechanism, or is the
   per-frame machine-orbit slip more likely — and does that change the build contents?
4. Can (b) be implemented without a 2-run DE line or steady-line disturbance?
5. For each part of the recommendation: what hardware readout (from the marker-bar
   captures) would falsify it?

## 7. Key files

- `rtl/apple2.v` — selectors (`HGR_MODE`, `HGR80_MODE`, `EARLY_VIDEO`, DHIRES state)
- `rtl/video/vga_controller.v` — window select (~L490-515), 2x color decode (~L355-435),
  hcount reset (~L320-335), seam/TAD pipeline (~L515-560, ~L755-850), markers
- `rtl/video/video_pipeline.sv` — CTV `hshift_idx`/`HSHIFT_PIPE` (~L295-325)
- `rtl/timing_generator.v` — HBL/HBLANK/VBL generation (~L100-210)
- `docs/video/HANDOFF_hgr_mode_mystery.md` — full evidence chain (§3d/3e/3f = color dead-end,
  plan (e), breathing findings)
- `docs/video/NOTES_double_pixel_clock_and_selector_2026-10-06.md` — expert notes corroboration
- Captures: `E:\MiSTer\a2\screenshots\20261006_131757..131808-Situation- Critical.png`
  (ntsc35, 4 rapid RGB frames); `20261005_091206-...png` (ntsc27-era reference);
  `20261006_104507-...png` (ntsc33 CTV)

## 8. Key code excerpts (verbatim, from the current staged tree)

`rtl/video/vga_controller.v` — window select (the three window classes):
```verilog
raw_active <= (HGR80_MODE && !VBL) ? (hcount >= 11'd7 && hcount <= 11'd566)
           : ((HGR_MODE && !VBL) ? (hcount <= 11'd559)
           : (!VBL &&
    ((hcount <= 11'd552) || (hcount >= 11'd905 && hcount <= 11'd911))));
```
(raw-space window; i-space = raw + 25 pipeline stages: HGR80 = [32..591],
HGR = [25..584], X0 = [18..577].

`rtl/video/vga_controller.v` — vga line grid reset:
```verilog
if (last_hbl && !HBL) begin        // machine HBL rising edge
    hcount <= 0;
    ...
end else hcount <= hcount + 1'b1;
```

`rtl/video/vga_controller.v` — 2x (14.318 MHz) color decode (artifact palette
path, active when COLOR_LINE=1, i.e. graphics):
```verilog
shift_reg <= {VIDEO, shift_reg[5:1]};          // 6-bit stream register
...
shift_color = (shift_reg[4:1] << hcount[1:0]) |
              (shift_reg[4:1] >> (4 - hcount[1:0]));   // 4-bit window + parity rotation
```
(1 machine pixel = 2 of these samples; the 4-bit window spans 2 pixels;
hcount[1:0] rotates the window within the 2-sample pixel cell.)

`rtl/video/video_pipeline.sv` — composite (CTV) horizontal tap:
```verilog
localparam HSHIFT_PIPE = HSHIFT_MAX + HSHIFT_SMOOTH + 3;  // = 14+7+3 = 24
wire [4:0] hshift_idx = HSHIFT_COMP[4:0]                  // HSHIFT_COMP = 14
                + ((p_smear != 4'd0) ? {1'b0, HSHIFT_SMOOTH} : 5'd0)  // +7 when smear on
                - (HGR80_MODE ? 5'd11 : (HGR_MODE ? 5'd1 : 5'd8));
```
(Measured: hshift idx 6 -> CTV origin 18, idx 13 -> origin 25, i.e.
**origin = idx + 12**; the pipe has stages 0..24, so idx must stay <= 24,
or 27 with smear on => HSHIFT_PIPE must be extended for idx 19/20+smear.)

`rtl/apple2.v` — mode selectors (current staged tree):
```verilog
assign EARLY_VIDEO = COL80 | (GR2 & DHIRES_MODE);          // machine 720-grid condition
assign HGR_MODE    = GR2 & ~EARLY_VIDEO & ~TEXT_MODE;      // pure HGR (normal grid)
assign HGR80_MODE  = GR2 & ~TEXT_MODE & ~COL80 & DHIRES_MODE;  // SC quirk (early grid)
assign DHIRES_MODE = AN[3];   // AN = soft_switches[7:4]; upstream $C05x quirk kept live
```

Real-machine flag states (HW-proven via marker bars):
```text
SC (Situation Critical): GR2=1 TEXT=0 COL80=0 DHIRES=1  -> HGR80 class
Batman (DHGR):           GR2=1 TEXT=0 COL80=1 DHIRES=0  -> X0 class (COL80)
pure HGR games:          GR2=1 TEXT=0 COL80=0 DHIRES=0 -> HGR class
80-col text:             GR2=0 TEXT=1 COL80=1 DHIRES=0 -> X0 class
40-col text:             GR2=0 TEXT=1 COL80=0 DHIRES=0 -> X0 class
```

## 9. What a good answer looks like

- A single recommended ntsc36 content list (exact constants: window bounds,
  hshift idx, HSHIFT_PIPE, and any new always-block for first-line forcing with
  its exact trigger condition), or a two-part build if (b) is too risky to mix.
- A verdict on the mod-4 palette-cycle model with the reasoning (sound /
  unsound / needs-X-to-decide), and the fallback if it is a gamble.
- The single most likely breathing mechanism, stated as a falsifiable
  prediction: "if ntsc36 shows <capture observation>, the mechanism is X; if
  <other observation>, it is Y."
- Explicit list of what must NOT change (Batman/text/80-col byte-identity,
  no 2-run DE lines, markers stay on).
- Under ~800 words total; no preamble; cite the section numbers of this brief.
