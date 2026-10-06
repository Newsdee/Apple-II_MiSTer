# NOTES — double pixel clock + selector reframe (2026-10-06, from the sound/pan session)

Cross-session notes from the floppy-sound/pan work (separate worktree), gathered
while reading the staged ntsc32/33 tree and answering hardware marker readouts.
The video session owns the staged tree; nothing here was committed by me.
Each item is tagged **[confirmed]** (verified against RTL/reports in this tree)
or **[hypothesis]** (to verify — do not propagate as fact).

## 1 [confirmed] `EARLY_VIDEO` *is* the core's grid switch — same signal set.

`rtl/timing_generator.v:96` (`LDPS_N_PRE`) loads video bytes at double rate
when **either**:
- `COL80 & ~GR2_G` — term 1, active for 80-col text *and* for graphics with
  DHIRES left set, i.e. any COL80=1 line that is not DHGR;
- `VID7 & ~SEGB & GR2_G` — term 6, DHGR proper (`GR2_G = GR2 & DHIRES_MODE`,
  line 75).

The disjunction is `COL80 | (GR2 & DHIRES)` **exactly** — identical to
`EARLY_VIDEO` (`rtl/apple2.v:453`). So `HGR_MODE = GR2 & ~EARLY_VIDEO & ~TEXT`
(staged selector) is the rate-truthful condition; no `~DHIRES` variant can be,
because COL80 alone switches the grid.

## 2 [confirmed] Hardware readouts (user's marker captures, ntsc32 flashed):

- **Situation Critical (HGR title):** RED ✓ GR2=1, GREEN ✓ TEXT=0,
  BLUE ✓ COL80=0, MAGENTA ✗ **DHIRES=1**, WHITE ✗ HGR_MODE=0.
  → grid switch came from the DHGR term `GR2 & DHIRES`.
- **Batman:** RED ✓ GR2=1, GREEN ✓ TEXT=0, BLUE ✗ **COL80=1**,
  MAGENTA ✓ **DHIRES=0**.
  → grid switch came from the COL80 term (`GR2_G=0` makes term 1 live).
  "DHGR via COL80" in the staged comment is literally what the core does —
  COL80 alone doubles the load grid even for graphics.

Two different accidental paths to the same double-rate grid. **Any** selector
keyed on DHIRES misclassifies both games; only `~EARLY_VIDEO` is correct for
both. This is independent corroboration for the staged ntsc33 selector.

## 3 [confirmed] The OSD "Pixel Clock, Double/Normal" does NOT control the core grid.

`status[16]` (`P2OG,Pixel Clock,Double,Normal;`, `Apple-II.sv:95`) is consumed
at exactly one place: `Apple-II.sv:752 .pixel_clock_double(!status[16])` →
`rtl/osk/virtual_keyboard_overlay.sv:20,61` — coordinate mapping for the OSK
overlay (`video_x = pcd ? source_x : source_x>>1`). The core video path
(`timing_generator`/`video_generator`/`vga_controller`) never sees it.
Per user note: the 2× sampling in `vga_controller` is an artifact-color
computation aid — `shift_reg` samples the serial VIDEO at 14 MHz
(`vga_controller.v:353`) and the color decode uses the 6-bit window with
`hcount[1:0]` phase (line 384). Worth a doc line so the OSD name is not
mistaken for a core behavior switch.

## 4 [polarity rule] Bars are drawn when their CONDITION is true.

`vga_controller.v:449-461`: RED when GR2, GREEN when `!TEXT`, BLUE when
`!COL80`, MAGENTA when `!DHIRES`, WHITE when HGR_MODE. So a *visible* bar
means its (possibly inverted) condition holds (BLUE visible → COL80=0; BLUE
absent → COL80=1) — doc §5's readouts decode correctly under this rule. An
earlier review pass on this thread claimed the §5 rows were inverted; that
claim had the polarity backwards — the handoff is fine as written.

## 5 [lineage check] All byte-identical SC captures are flag-explained — no load-path doubt needed.

Selector lineage: **ntsc28 was already** `HGR_MODE = GR2 & ~EARLY & ~TEXT`
(staged `vga_controller.v:478` comment; `tb_machine_geom_span:71` confirms
"ntsc28's ~EARLY_VIDEO term killed HGR_MODE on HW"). With SC's proven
signature (COL80=0, DHIRES=1): `EARLY` kills ntsc28's selector and `~DHIRES`
kills ntsc31's — **both give HGR_MODE=0 with successful loads**. The
ntsc27..ntsc32 byte-identical SC captures therefore need NO failed-load
hypothesis; the flags explain the whole series. (My earlier "self-defeating"
framing was wrong: ntsc28 never had the COL80-free selector.)

## 6 [minor] `video_calc` citation line drift: doc §4 cites `hps_io.sv ~L897`;
the measured DE/vcnt block is **L854-857** (verified in earlier sessions).

## 7 [open items]

- **ntsc32 rbf MD5/size at boot** not yet reported — §5b's own gate for the
  Batman readout (5-bar signature differs from ntsc30's 4-bar set, so build
  identity looks fine; log MD5s to close §5b formally).
- **Batman WHITE-bar inconsistency (unresolved):** under ntsc32's selector
  (= ntsc31's `GR2 & ~DHIRES & ~TEXT`), Batman (GR2=1, DHIRES=0, TEXT=0)
  computes HGR_MODE=1 → the WHITE bar SHOULD have been visible at x≈380-382
  (consistent with the reported right-clip + HPS breathing — the clip itself
  proves HGR_MODE=1). The readout listed only red/green/magenta. Either white
  blended into bright content at that spot, or ntsc32 carried a different
  selector than doc §3 states. One look at the capture pixels near x≈380
  before ntsc33 compiles would close this.
- **`RUN_FILL_OK` vs DHGR:** `apple2.v:442` disables run-fill only when
  HIRES && DHIRES; a COL80=1 graphics line (Batman-style) loads at 7 MHz yet
  keeps run-fill on. Worth a tb_machine_geom case (GR2=1, COL80=1, DHIRES=0)
  to see if anything visibly doubles when it should not.
- Parked items V1 / H-A / 80-col right-edge recovery unchanged.

## 8 [housekeeping]

- Workspace root `E:/MiSTer/Apple-II_FPGAdev` is **not** a git repo —
  `eol_guard.sh` at the root silently checks nothing (doc §7 says this; root
  note: run it from inside `Apple-II_MiSTer`).
- `tools/osd_alloc.py --free` under-reports: it skips headerless `OQR`-style
  lines and `D0`/`d0`-prefixed lines (prints `?`), so bits 24/25/26/27 look
  free when they are not (RGB Palette / Write Protect). Cross-check `--find`
  against `grep -oE "status\[[0-9]"` in the RTL before allocating.
