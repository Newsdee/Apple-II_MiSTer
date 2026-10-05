# T80/DHGR RGB corruption fix (2026-10-02)

Worktree: `E:\MiSTer\Apple-II_FPGAdev\Apple-II_MiSTer`, branch
`video-fixes-cb24855`, HEAD `cb24855`. Follow-up to
`VIDEO_FIXES_2026-10-01.md` (the `EARLY_VIDEO` restore / breathing fix).

## Symptom (user hardware report, 2026-10-02)

After the `EARLY_VIDEO` breathing fix (which the user confirmed: "the
breathing is gone", HGR "George" fully visible):

- T80 and DHGR: badly broken image / flicker / corruption **on the RGB
  (color) display path only**. Composite / Color TV works.
- Batman (T80/DHGR, page 1, saturated A2P palette): heavy speckle +
  line-to-line flicker. Same damage visible in the old-era screenshots
  (`E:\MiSTer\a2\screenshots\20261001_*-Batman*.png`) taken with pre-fix
  builds; the user confirmed the old build showed "same - all flicker on
  RGB" on Batman, while Situation Critical (page 0) stayed clean.
- Residual: Color TV picture ~1 px left of RGB (also present pre-fix).

## Root cause

The `GRAY_SEAM_FIX` feature in `vga_controller.v` (present since
`a9498bb`, i.e. in *every* build the user tested - this is a pre-existing
latent defect, not a regression from the breathing fix) rests on a
bit-polarity model: **bit 1 renders white, bit 0 renders black**. That
model is only valid in the monochrome display modes.

`SCREEN_MODE` (top-level, OSD "Display Type") is:
`00 = Color, 01 = B&W, 10 = Green, 11 = Amber`
(`apple2_top.v:179`). In B&W/Green/Amber the top forces
`COLOR_LINE_CONTROL = 0` (`apple2_top.v:473`), so the vga renders all
content through the page-0 white/black path and the bit model holds. In
**Color** display (`00`) page-1 content renders through the A2P/enhanced
palette expansion, where the pixel color is the palette function of the
4-bit nibble and a neutral pixel with an "opposite" bit is *legitimate
content*.

Two pixel-content parts of the feature break in color mode:

1. **Seam fill** (`seam_cleanup`, rules 1-4): repaints "neutral"
   (low-saturation) center pixels using neighbor colors / bit polarity.
   In color mode it repaints legitimate A2P/DHGR pixels - measured with
   the TB FILL-DET ledger on a saturated palette (page 1, line 900):
   ~61 substitutions/line (T80 run-fill branch) and ~45/line (DHGR
   gray-fill branch). Pattern: white + bit 0 -> painted black, dark-blue
   + bit 1 -> painted white, 1-3 px runs erased. Line-dependent firing
   = the flicker.
2. **Pixel-generator transition corner case** (lines ~375/415): with
   `GRAY_SEAM_FIX` the four excluded transition nibble patterns render
   white/black by the pixel's own bit instead of COL5/gray (the
   pre-feature behavior). On colored backgrounds (e.g. Batman red) that
   is a visible white/black speckle at every 1-bit transition.

`RUN_FILL_OK = ~HIRES_MODE | ~DHIRES_MODE` enables the run-fill branch
for T40/T80/HGR/GR and the gray-fill branch for DHGR - both hit by the
page-1 saturated palette case. Page 0 (`COLOR_LINE=0`) gates the fill off
at the output, which is why page-0 programs (Situation Critical, HGR
tests) stayed clean.

## Evidence (tools/tb_machine_line_timing.sv)

TB reproduces the user scenario (page-1 color line, saturated A2P
palette via the 4-beat/entry vga palette ioctl, `+MODE=1 +CL=1` T80,
`+MODE=3 +CL=1 +RUNFILL=0` DHGR):

| config (line 900) | pre-fix | guard only | final (this fix) |
|---|---|---|---|
| T80 CL=1 substitutions | 61 | 29 | **0** |
| DHGR CL=1 substitutions | 45 | 45 | **0** |

- The guard-only intermediate (polarity-contradiction guard on rules 1/3)
  fixed ~half of T80 but left the rule-2 (v2 polarity search) damage:
  the v2 premise (bit => polarity) is invalid in color mode, so the
  per-rule guard is insufficient - hence the mode gate below.
- DE geometry is bit-identical before/after the fix (T80 de_cnt=560,
  DHGR de_cnt=559, `LINE TIMING: STABLE`, 0 ANOM): the TAD feed chain
  (tad_feed_idx / timing_active_delay[15]) is untouched.
- SNAP-24B diff (T80, saturated palette): the white/black/dark-blue
  corner-case speckles (rel 5/8/12/15/17) now render COL5 `ff2222` and
  blend into the background, as pre-feature.

`tb_hoffset` (bar-centroid alignment of composite vs native inside the
HPS window):

- pre-fix vga + `HSHIFT_COMP=15`: centers coincided (0 px) - but the old
  generator/fill was shifting the *native* bar centroids in that
  measurement, masking a 1-px composite-left residual.
- fixed vga + `HSHIFT_COMP=15`: composite centers 1 px left of native
  (bar2/3/4: 185/287/391 vs 186/288/392) - the true residual, matching
  the user's hardware report ("Color TV ~1 px left of RGB").
- fixed vga + `HSHIFT_COMP=14`: **COMP EDGE ALIGNMENT PASS** - centers
  exactly equal (186/288/392 both paths), right edge
  `decoded=11 visible=11` (no clipping), line-to-line stability PASS.
  (`MONO BLEND: FAIL` is the known pre-existing separate issue.)

## Fix (rtl/video/vga_controller.v + rtl/video/video_pipeline.sv)

Mode-aware gate; the TAD timing chain and `GRAY_SEAM_FIX` localparams are
deliberately untouched (DE geometry preserved):

```verilog
wire mono_screen_mode = (SCREEN_MODE == 2'b01) || (SCREEN_MODE == 2'b11);
```

1. Seam fill outputs (both branches) now require `mono_screen_mode`:
   `seam_rgb <= (seam_color_line_window[5|7] && fill_ok && mono_screen_mode)
   ? fill_rgb : seam_rgb_window[5|7];`
2. Pixel-generator transition corner case gated the same way (both the
   nibble-expansion branch condition and the `2'b01, 2'b10` case), so
   color mode reverts to the pre-feature COL5/gray rendering.
3. The polarity-contradiction guards added to seam rules 1/3 (run and
   gray branches) are kept as defense-in-depth for the mono modes.

Net effect per display mode:

- **Color (00)**: fill off + generator pre-feature => the reported
  corruption is removed; page-0 behavior unchanged (fill was already
  gated off by `COLOR_LINE`).
- **B&W (01) / Amber (11)**: `mono_screen_mode=1` => behavior identical
  to the shipped builds (the bit model is valid there; note
  `COLOR_LINE_CONTROL=0` also already keeps the fill output-gated in
  practice).
- **Green (10)**: treated as color (fill + generator off) - conservative
  niche-mode choice; the shipped green-mode fill was marginal anyway
  (bright green is not "neutral", so rules 1/3 rarely fired and v2 never
  matched it).

`video_pipeline.sv`: `HSHIFT_COMP 15 -> 14` (composite window 1 px
right), with the measured justification in the parameter comment.
`HSHIFT_COMP + HSHIFT_SMOOTH = 14 + 7 = 21 <= 31` still holds;
`HSHIFT_PIPE` derives from the parameter (now 24). The composite path is
otherwise untouched; the native RGB path is untouched by `HSHIFT_COMP`.

## Validation summary

- `tb_machine_line_timing`: T40 / T80 page-0 / T80 page-1 / HGR page-1 /
  DHGR page-1 - all `STABLE`, 0 ANOM, 0 fill substitutions; DE geometry
  identical to the breathing-fix build (559/560/559/560/559).
- `tb_hoffset`: COMP EDGE ALIGNMENT PASS at `HSHIFT_COMP=14`.
- Verilator lint (linetim + video_pipeline closures): no new warnings
  (remaining: pre-existing TB probe width warnings, pre-existing
  TIMESCALEMOD/PINCONNECTEMPTY notes).
- `bash eol_guard.sh`: no CR-count drift; `git diff --check` clean;
  numstat consistent (no EOL churn).

## Remaining (user hardware check, after recompile)

- T80/DHGR RGB (Batman or similar page-1 saturated-palette program):
  speckle + flicker gone; image stable.
- Color TV vs RGB left edge: aligned (1 px correction applied).
- HGR "George" right edge: still fully visible (untouched).
- Composite picture position: unchanged except the 1-px right nudge.
- Known separate issue: `tb_hoffset` MONO BLEND FAIL (pre-existing; not
  addressed here).

## 2026-10-02 (cont.): DHGR-only corruption - measured root cause

User hardware after the seam-fill fix + HSHIFT_COMP=14 rebuild: T80/HGR/
composite fine, but DHGR (Double Hi-Res) on RGB shows a half-size image
(top) + garbage (bottom), "unrelated memory areas", mostly static.

### Measured machine video fetch (tb_machine_line_timing, line 900,
real timing_generator + video_generator)

| Mode | Load window (hcount) | Loads/line | vga window |
|---|---|---|---|
| T40 | 12..910 | 65 | 24..583 |
| T80 | 5..910 | 130 | 18..577 |
| HGR | 12..910 | 65 | 24..583 |
| DHGR | 12..910 | 65 | 24..583 |

- Machine bit rate is mode-dependent (timing_generator VID7M): T80 loads
  every 8 samples (1 bit/sample), T40/HGR/DHGR every 16 samples
  (1 bit/2 samples).
- HGR and DHGR machine fetch are IDENTICAL (65 bytes/line).
- Per-line video address stride (first-load VIDEO_ADDRESS, lines 900-903):
  HGR and DHGR both advance exactly 1024 bytes per screen line.

### Why this is not a regression

`timing_generator.v`, `video_generator.v` and `apple2.v` (video path) are
byte-identical from a9498bb to the present working tree (verified by diff).
The only DHGR-relevant delta between the "breathing" build and the current
build is the 7-sample DE window phase (17..576 vs 24..583) - a phase shift
of the same stream, not a different image. No build has ever displayed
real DHGR correctly on RGB in this core.

### Mechanism (why the symptoms match exactly)

Real DHGR: 560x192, 2 bits/pixel (16 colors), 140 bytes/line from $D000.
This core's DHGR display path:

1. Machine fetches 65 bytes/line with a 1024-byte per-line address stride
   (same as HGR). A real DHGR program's 28K screen (140B/line) is read
   back at 1024B/line: screen line N shows program data ~7.3 lines further
   in; after ~27 display lines the fetch has walked past the program's
   28K into unrelated memory -> "top shows the (compressed) image,
   bottom is garbage / unrelated memory areas".
2. The vga is mode-blind: it renders the stream as 1-bit pixels, 2 samples
   per pixel -> 280 pixels/line. Real DHGR is 560 pixels wide: only half
   the image fits, each displayed pixel covering 2 real pixels ->
   "image at ~1/2 size".
3. 16-color palette nibbles are interpreted as A2P 4-color text colors ->
   wrong colors ("corrupted").

HGR works (B&W) because real HGR is 280 pixels wide - matching the vga's
280-pixel geometry exactly (depth reduced 4-bit -> 1-bit, which the user
accepts: their HGR screenshots are black-and-white). T80 works because it
is 1 bit/pixel text, exactly the vga's native model.

### Verdict

Real DHGR is not supported by this core's video pipeline (no 560px/16-color
vga mode, no 140B/line $D000 fetch map). This is a core feature gap, not a
regression from the breathing fix. Proper DHGR support would be a
significant feature project (machine-side real DHGR fetch + vga-side
2-bit -> 16-color pixel expansion), to be decided by the user.
