# EARLY_VIDEO dissection — content grids, DE windows, and the "fill the screen" goal

**Date:** 2026-10-03 · **State:** post-`7a7ad46` (X0+LRT verified ntsc18; F-A re-integrated with the soft-switch reset fix, pending ntsc19)

## 1. TL;DR

`EARLY_VIDEO` is a **per-line flag from `apple2.v`** that tells `vga_controller`
to use an alternate DE (display-enable) window for lines whose *machine content
grid* is shifted ~7 samples earlier than the 40-col/HGR grid. It was added to
stop left-edge clipping / phase error on 80-col and DHGR (user-verified in
ntsc03). It broke HGR on hardware not because of the window itself, but
because the flag's inputs came from soft-switch state that real games leave
set: `DHIRES_MODE` was `AN[3]` = `soft_switches[7]`, written by `$C05E/$C05F`
— addresses UNDEFINED on a real IIe (upstream-original decode), so legacy
software corrupting the flag was plausible; an early suspect (the unreset
register, fixed in `93489bd`) was confirmed healthy by the ntsc19 capture.
The hardware marker builds (ntsc30/32) then proved the full per-game switch
state (Situation Critical: DHIRES=1; Batman: COL80=1 — see
`HANDOFF_hgr_mode_mystery.md` §1b), and the fix = real-IIe DHIRES decode
(`$C030/$C034`) + the `~EARLY_VIDEO` selector.

The goal — **every graphics mode filling the screen horizontally, no hidden
pixels, no black columns** — is fundamentally a per-mode alignment problem:
*machine content position within the 912-sample line* vs *DE window position
and width*. Section 7 sets up exactly that table.

Note (2026-10-06): the OSD option **"Pixel Clock, Double/Normal"
(`status[16]`)** does NOT control this core's grid — it is consumed only by
the virtual-keyboard overlay's coordinate mapping. The core grid switch is
`EARLY_VIDEO` (machine soft switches), and the `vga_controller`'s 2x
sampling is a color-decode aid, not a grid switch.

## 2. The line grid (measured, `tb_machine_geom` on the real timing_generator)

Every mode, 14.318 MHz:

| quantity | value |
|---|---|
| line | **912 samples** |
| HBL high (blanking) | **352** samples |
| HBL low (machine active) | **560** samples |

`hcount` in `vga_controller` = 0 on the sample after the HBL fall, so
HBL-low = hcount 0..559, HBL-high = hcount 560..911.

## 3. Per-mode content grids (measured, `machine_geom_{t40,hgr,t80,dhgr}.txt`)

First video-RAM load event after the HBL fall:

| mode | content start | loads/line | notes |
|---|---|---|---|
| T40 | **+12** | 65 | 40 chars × 9 samples = 360 visible samples |
| HGR | **+13** | 65 | 280 px × 2 samples = 560 visible (fills the active region) |
| T80 | **+5** | **130** | 80 chars; 2× the T40 load rate |
| DHGR | **+5** | **130** | same early grid as T80 |

So the "early" grids (T80/DHGR) load content **7 samples before** the
T40/HGR grids — this is the machine behavior F-A was built around. Loads
continue through HBL into the next line (prefetch), in every mode.

## 4. The DE path (what the HPS actually sees)

`vga_controller` has **no DE output pin** — the HPS sees
`VGA_HBL = ~filtered_timing_active`. The chain:

```
raw_active (per-mode window, F-A changes this)
  → seam_valid_window[8]          (9-stage shift, seam cleanup pipeline)
  → seam_valid_window[tad_feed_idx]  (5 or 7 — SEAM_RUN_FILL-dependent)
  → timing_active_delay[15:0]     (16-stage shift)
  → seam_timing_active → ... → filtered_timing_active
  → VGA_HBL = ~filtered_timing_active
```

The seam pipeline is a **fixed latency** in samples, so a window moved N
samples moves the final DE by N samples (same for every mode). The measured
DE widths in the histograms (`tb_machine_line_timing`) are the final
`VGA_HBL`-low duration per line:

| build / mode | DE width (typical lines) |
|---|---|
| S0 (F-A+guards) HGR | **559** |
| S0 DHGR | **560** |
| S2a (committed non-early window + EARLY branch + guards) HGR | **560** |
| S2b (unified EARLY window, all modes) HGR | **560** (= DHGR, byte-identical) |

## 5. The two windows, exactly (current code, `vga_controller.v`)

```verilog
raw_active <= !VBL &&
  ((!EARLY_VIDEO && ((hcount <= 11'd552) ||                       // committed
                     (hcount >= 11'd905 && hcount <= 11'd911))) ||
   (EARLY_VIDEO  && ((HBL && (hblank_cnt >= 10'd345)) ||          // early
                     (!HBL && (hcount < 11'd553)))));
```

- **Committed (non-early):** hcount 0..552 ∪ 905..911 = 560 samples, one run
  wrapping the line boundary (7 samples in the HBL tail + 553 after the fall).
- **Early:** hcount 0..552 ∪ {last HBL samples where `hblank_cnt >= 345`}.
  `hblank_cnt` counts HBL-high samples (1..352). Under Verilog NBA semantics
  the branch reads the *pre-edge* value, which makes the branch = hcount
  905..911 — i.e. **possibly identical to the committed window** (see §8,
  open item 1). The design comment says "opens 7 samples into the HBL tail
  and closes 7 earlier"; the measured 559→560 width change suggests the early
  branch actually lands 1 sample wider/earlier. **This must be nailed with a
  probe before designing the fix** — the whole fix depends on knowing exactly
  how many samples the window moves.

## 6. Why EARLY_VIDEO exists, and how it broke HGR

**Why:** with the single committed window, T80/DHGR (content at +5) got left-
edge clipping / wrong phase — user-verified fixed by the early window in
ntsc03. Excluding DHGR from the flag (2026-10-02) regressed it: "excluding
DHGR gave it the 40-col DE window and clipped its left edge."

**How it broke HGR (the whole bisection story):**
`EARLY_VIDEO = COL80 | (GR2 & DHIRES_MODE)`, `DHIRES_MODE = AN[3]` = bit 7 of
the `soft_switches` register — which had **no reset**. Verilator (two-state)
starts it at 0 → EARLY=0 in HGR in every sim. On the Cyclone V the
uninitialized register powers up (often) 1 → EARLY=1 during HGR on hardware →
HGR took the EARLY window (2-run geometry) → HPS frame-capture mis-lock
(frame displaced top + static). ntsc17 (X0A) was the reproduction; ntsc18
(X0B, no F-A) was clean; the reset fix (`93489bd`) removes the divergence.
This is the canonical "two-state sim vs synthesis reset" divergence — no sim
could ever catch it, only hardware (or a sim that initializes the register to
1).

## 7. Toward "all modes fill the screen, no hidden pixels, no black columns"

Requirement per mode, in samples:

- **No black left column:** DE start ≤ content start (DE may start before
  content; it must not start *after* it, or the first content samples are
  hidden).
- **No hidden right edge:** DE end ≥ content end (DE must cover the full
  visible content span; content past DE-end is clipped by the HPS).
- **No HPS mis-lock:** the DE window should keep the structure the frame
  builder handles (the committed 1-run-wrap geometry has been verified stable
  in HGR; the EARLY 2-run geometry is what mis-locked when it hit HGR).

Per-mode content spans (measured 2026-10-03; i = sample index after the
HBL fall; active region i=0..559, HBL high i=560..911):

| mode | display start | display end | display span | load span (measured) | source |
|---|---|---|---|---|---|
| T40 | +13 | +373 | 360 (40 chars × 9) | +12..+558 | start = load+1 (HGR pattern); span = geometry |
| HGR | **+14** | **+573** | **560** (measured white run) | +13..+559 (measured) | direct (span TB) |
| T80 | +6 | +726 | **720 (80 chars × 9)** — spills 166 into HBL high | +5..+558 (measured) | start = load+1; span = geometry |
| DHGR | **+15** | **+573** | **560** (measured white run) | +5..+558 (measured) | direct (span TB) |

- **T80 = 720 samples wide (9/char), NOT 560** — the load *rate* is 7
  samples/char (130 loads/line) but the display pitch is 9 samples/char
  (80-col geometry). Content runs +6..+726: 166 samples past the HBL rise
  (+560), deep into HBL high. This is the classic 80-col overscan spill.
- Loads span the *full* active region in all modes (end ≈ +558/559) because
  of next-line prefetch; the per-line *display* content is narrower (above).
- Text-mode display spans are **derived** (load start +1 shift, per the
  measured HGR load→display lag; width from documented 9-sample char
  geometry). The span TB's text-mode white runs were a testbench artifact
  (its RAM model feeds the font-ROM char-code path; hi-res results are
  valid — see `tools/span_{mode}.log` + `tools/tb_machine_geom_span.sv`).

Candidate fix shapes (decide after the probe):

**Per-mode 1-run DE windows (concrete, from the measured table):**

| mode | DE window (i-coord) | width | raw window (hcount, DE = raw+25) |
|---|---|---|---|
| T40 | [18..577] | 560 | `hcount <= 552 \|\| (hcount >= 905 && hcount <= 911)` (X0) |
| HGR | [18..577] | 560 | same (X0) |
| DHGR | [18..577] | 560 | same (X0) |
| T80 | [18..577] | 560 | same (X0) - see below: 720 is NOT HPS-safe |

**FINAL (2026-10-04, after SIX hardware iterations — ntsc25 shipped, ntsc26 staged):**

The goal evolved mid-way. ntsc21-23 chased "reveal every pixel"; the
user's four full-screen captures (2026-10-03) reframed the real complaint:
**each mode should sit at the same position in RGB and Color TV**.
Measured from box-edge feature pairs: the Color TV composite origin sits
**8 samples right of the RGB (X0) origin in every mode** (80-col box
border −8.0 / top title −8.3 samples; HGR features −6.1..−8.3, soft-edge
smear). One fixed origin per display type cannot satisfy all modes —
hence per-mode origins ("decouple the centering").

Hardware evidence:
- **ntsc21** (per-mode 560/720 windows): 560-class content shifted right
  (revealed hidden left pixels) - user rejected; HGR "e" on the DE edge,
  barely visible; T80 status not specifically checked.
- **ntsc22** (heads at content start, X0 tails; 565/564/563/**724**):
  80-col shifted/blinked into snow; e still clipped.
- **ntsc23** (T80 [6..725] **w720** + X0 for the other three): 80-col
  **still glitched** (reproducible). Both w720 and w724 failed; only the
  w560 X0 geometry (ntsc18 "all clean", ntsc20 "all good" incl. 80-col)
  was proven glitch-free *among the wrap windows tried*.
- **ntsc24** (revert to all-X0 + warning hygiene `c42a0ff`): all modes
  working, 80-col glitch gone — the proven base for ntsc25.
- **ntsc25** (shipped `a25b06f`): 80-col RGB↔Color TV **perfectly
  aligned** (user-verified), but 40-col TEXT on RGB developed horizontal
  "breathing" (image shifts back and forth) on static screens (Apple II
  boot logo, DOS 3.3); ntsc24 (all-X0) is **perfectly clean** on the same
  screens → the `[26..585]` 40-col/HGR window class is HPS-unstable for
  static content. Core signal proven frame-stable (machine probe:
  768 lines / 4 frames, zero drift; `video_calc`: 560/560 every frame;
  DE is a pure window — seam logic touches RGB only) → mechanism lives
  in HPS firmware, not the core. HGR's constant motion likely masks the
  same jitter ("HGR stable" is not proof of stability).
- **ntsc26** (staged 2026-10-04, uncommitted): RGB = X0 `[18..577]` in
  ALL modes (the HPS-proven class) + composite tap −8 **unconditional**
  (Color TV origin 26→18 in every mode == RGB X0 origin 18). The 80-col
  class is behavior-identical to ntsc25 (user's "perfectly aligned"
  result preserved); T40/HGR RGB reverts to the breathing-free X0 look;
  T40/HGR Color TV shifts 8 left (new, needs HW check). Sim gate
  `tools/tb_early_window.sv` PASS 32/32 (all lines, both EARLY classes,
  1-run w560 [18..577]); notch TB + HPS probe unchanged from proven
  signatures.
- **ntsc27 = ntsc26 on hardware (2026-10-05, ALL GOOD)**: breathing
  gone, DOS 3.3 solid, 80-col RGB↔Color TV perfectly aligned, 40-col
  text RGB↔Color TV perfectly aligned, HGR back to the exact old look.
  Committed: `36d6405` (fporch notch fix) + `869a6ac` (ntsc26 geometry)
  + `d6b0453` (docs).
- **ntsc28** (staged 2026-10-05, uncommitted): the last open item —
  regular HGR's clipped right edge (Situation Critical credits line
  "...Greg George" runs i~25..584; X0 [18..577] clips it, and the same
  clipping exists in the known-good 2026-10-01 reference — pre-existing
  in every X0 build). Fix = HGR-ONLY real-machine window: `HGR_MODE =
  GR2 & ~EARLY_VIDEO & ~TEXT_MODE` (exactly regular HGR — not T40, T80,
  DHGR, or 40-col Hi-Res text) gets raw 0..559 = i `[25..584]` (the
  machine's own active-560: non-wrapping, first-line == steady, the
  ntsc25 class that HW-ran stably on HGR) + composite tap 13 (CTV
  origin 25 == RGB origin 25, aligned). Every other mode stays
  byte-identical to ntsc26. Sim: window gate PASS (HGR [25..584] / X0
  [18..577] steady, 1-line switch transients exempted as pmode
  precedent); notch + HPS probes unchanged for the X0 class.
- **ntsc29/ntsc30/ntsc31 — the HGR_MODE hardware mystery (2026-10-05):**
  ntsc28 and the ntsc29 debug build (HGR window shifted to [100..659], a
  24-sample move) both produced captures BYTE-IDENTICAL to ntsc27
  (0-pixel diff, same MD5s across three builds) — while the ntsc23
  720-class T80 window change was dramatically visible (80-col smear,
  578-px frame), proving the flash/reload path works. Conclusion: the
  HGR_MODE-gated branch was inert on hardware. **ntsc30 marker build**
  (4 colored 3-px state bars in vga_controller, one per flag; GR2 red,
  ~TEXT green, ~EARLY blue, HGR_MODE white; all other geometry =
  ntsc27) interrogated the REAL machine: on the Situation Critical
  title, red+green present, blue+white ABSENT → GR2=1, TEXT_MODE=0,
  **EARLY_VIDEO=1**. Root cause: **the game leaves the COL80 soft
  switch set at boot** (harmless for HGR art, but `EARLY_VIDEO = COL80 |
  (GR2 & DHIRES)` = 1, so `~EARLY_VIDEO` killed HGR_MODE forever). Our
  machine TBs drove COL80=0, so simulation never saw it. **ntsc31 fix:**
  `HGR_MODE = GR2 & ~DHIRES_MODE & ~TEXT_MODE` (HGR art ignores COL80 in
  rendering — same 560-wide grid; only DHGR and color text must be
  excluded). Machine probe now includes the HGR+COL80=1 scenario:
  GR2=1 EARLY=1 **HGRMODE=1** ✓. Awaited HW check: white bar present
  (blue expected ABSENT — COL80 is set, that is now correct), HGR
  frame shows the 7-px fix (left sliver gone, final 'e' complete), all
  other modes unchanged.

**Width-mismatch mechanism (found 2026-10-03, code-verified in
`sys/hps_io.sv`):** `video_calc` reports the frame width from the
**first content line only** (DE samples counted after vsync-fall, frozen
at the first DE-fall). Every wrap window loses its DE head on that first
line: head samples (final i < 25) are fed through the 25-stage pipeline
from the *previous* line's hcount 893..911, which is VBL on the first
line. First-line vs steady mismatch: X0 = **7** (553 vs 560) — ridden
glitch-free in every X0 build; T80 wrap-720 = **19** (701 vs 720) —
ntsc22/23 shift/snow. The external pmode review
(`HANDOFF_pmode_review_2026-10-03.md`, workspace root) measured the same
702-vs-720 with a real-vga + real-`video_calc` probe and flagged it
(G1). Two candidate mechanisms for the T80 failures — (a) first-line
width mismatch, (b) ~166 samples of DE inside HBL-high — were both
eliminated by ntsc25's window class, so "which one bit us" is no longer
blocking; HPS-firmware confirmation remains brief V1.

**ntsc25 (`a25b06f`, hardware-verified 2026-10-03) — SHIPPED STATE:**
per-mode origins; RGB and Color TV agree per mode class:
- RGB (`vga_controller` raw_active, keyed on the live `EARLY_VIDEO` =
  COL80 | GR2&DHIRES — un-forced at the pipeline): the 80-col-grid class
  (T80/DHGR) keeps the X0 window **[18..577]** (user's "expected image");
  the 40-col/HGR class moves to **[26..585]** — non-wrapping (raw hcount
  1..560) so first line == steady line == HPS-reported width (zero
  mismatch), 25 samples of HBL-high excursion (X0: 17).
- Color TV (`video_pipeline` composite tap): the 80-col-grid class gets
  **hshift 14 → 6** (−8; index range 6..21, 5-bit safe) so its origin
  matches the RGB origin; the 40-col/HGR class is unchanged (origin ~26 —
  the user-preferred "centered" look).
- Result (user): 80-col in RGB and Color TV **perfectly aligned**; HGR/T40
  RGB now matches the Color TV look (the old "left black column in RGB
  HGR" is gone). Accepted consequence: HGR/T40 sit 8 samples right of the
  old X0 look in **both** display types (symmetric; if ever re-tuned,
  move both origins together — any origin in 18..25 keeps the first-line
  mismatch ≤ 7, the X0-proven class).
- Sim: `tools/tb_early_window.sv` PASS 24/24 (exact 1-run windows per
  class; 1-line class-switch transients reported, not gated — ntsc03
  precedent). Lint clean, eol_guard clean.
- "Recover the ~16 missing 80-col right columns" is **still open and
  still blocked at the core-DE level** (T80 keeps the X0 window): any
  720-class DE window must re-qualify against the width-mismatch
  mechanism (first line == steady required) and the HBL-high question
  (brief V1). Do not ship another unproven T80 window.

**SHIPPED STATE = `a25b06f`** (= `0120d56` + `c42a0ff` warning hygiene,
ntsc24-verified + `a25b06f` ntsc25 per-mode origins, hardware-verified
2026-10-03). (The earlier per-mode *reveal* design survives as an
experiment record in `tools/bisect/vga_pmode.sv` +
`tools/tb_pmode_window.sv`, sim-verified PASS=32 but hardware-rejected
by ntsc22/23; superseded by the ntsc25 origin-matching design.)

- Width classes: {T40,HGR,DHGR} = 560 (the authentic 560-sample grid; T40's
  right margin is authentic black — keep it, do not crop to 360, that would
  change the HPS-scaled aspect). {T80} = 720 (authentic 80-col width).
- All 1-run, single class per mode. (Per-mode head/tail *reveal* tuning
  was tried and hardware-rejected — see FINAL; shipped geometry is the
  X0 [18..577] window for the 80-col class and the non-wrapping [26..585]
  for the 40-col/HGR class.)
- **T80 lesson (hardware-proven, ntsc22/23, refined 2026-10-03):** any
  720-class *wrap* DE window mis-locked the HPS frame builder (shift/
  snow). Two candidate mechanisms, both eliminated by the ntsc25 window
  class: (a) first-line/steady width mismatch (`video_calc` reports the
  first line; wrap heads are VBL-fed on line 1 — X0 = 7 tolerated, T80
  wrap = 19 failed) and (b) ~166 samples of DE inside HBL-high. Until
  the HPS side is understood (brief V1), new windows must keep the first
  line == steady line and the HBL-high excursion near the X0 level
  (≤ ~25 samples).
- Every new window must be probe-TB verified (1-run, edges exact) and then
  hardware-verified for frame lock (structure first, then look).

**Do not** tune the HPS/scandoubler side to paper over per-mode DE
misalignment — the HPS frame builder's tolerance is the fragility that bit us.

## 8. Open measurements (probe TB — small, ~1 hour)

1. ~~**Exact early-branch geometry**~~ **DONE 2026-10-03**
   (`tools/tb_early_window.sv`): committed DE = 1-run [18..577]; early DE =
   2-run [17..23]+[25..577] with a 1-sample hole at +24 (raw 911 falls out;
   tail `hblank_cnt>=345` lands at hcount 904..910, one early vs committed
   905..911, head unchanged). The "7 samples left" comment was never what
   the code did.
2. ~~**Content span per mode**~~ **DONE 2026-10-03** — see §7 table
   (`tools/tb_machine_geom_span.sv` + load-span parse of the
   `machine_geom_{mode}.txt` dumps; text spans derived, hi-res measured).
3. ~~**T80 visible width**~~ **RESOLVED: 720 samples (9/char)** — loads are
   7/char, display is 9/char. T80 needs a 720-wide DE window (see §7).

Files: `tools/tb_machine_geom.sv` (extend), `tools/tb_machine_line_timing.sv`
(DE-edge variant), `tools/tb_hoffset.sv` (composite side). Build recipes in
`tools/bisect/README.md` + AGENTS.md (MSYS/Verilator facts).

## 9. Related issue (RESOLVED 2026-10-03)

Color TV 80-col 1-character-left shift (user-observed; parked in
`docs/video/HANDOFF_color_tv_80col_offset.md`): root cause = the
8-sample cross-path origin difference measured in §7 (composite origin
~26 vs RGB X0 origin 18, in every mode). Fixed in ntsc25 (`a25b06f`):
composite tap −8 for the 80-col-grid class — 80-col is now perfectly
aligned RGB↔Color TV (hardware-verified). If the composite alignment is
ever re-tuned, re-run `tb_hoffset` (bars + an 80-col text pattern)
before hardware.
