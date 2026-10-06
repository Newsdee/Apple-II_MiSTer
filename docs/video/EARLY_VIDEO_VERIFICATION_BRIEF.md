# EARLY_VIDEO / HPS mis-lock — verification brief

**Purpose:** independent expert verification of the conclusions below. Facts are
labeled **[V]** (measured/observed, reproducible — command given), **[I]**
(inference, with the evidence chain), **[U]** (unknown/open). Each requested
verification states what result would *refute* the standing conclusion.

**Project:** `Apple-II_MiSTer` (branch `video-fixes-cb24855`, HEAD `0120d56`),
Cyclone V 5CSEBA6U23I7, MiSTer. Read repo-root `AGENTS.md` first.
Companion docs: `docs/video/EARLY_VIDEO_DISSECTION.md` (mechanism),
`tools/bisect/README.md` (full build trail), `docs/video/HANDOFF_color_tv_80col_offset.md`
(parked Color TV 80-col 1-char shift).

## 1. Background (one paragraph)

An Apple II core for MiSTer. A feature (F-A) added a per-line flag
`EARLY_VIDEO` that switches the DE (display-enable) window in
`rtl/video/vga_controller.v` for 80-col/DHGR lines, whose machine content
grid loads 7 samples earlier. After integration, HGR (Situation Critical)
broke on hardware with an HPS frame-capture mis-lock signature (frame
displaced to top ~45% + TV static below). A 9-build bisection (below)
isolated the fault to the **live early window**, not its plumbing, and not
the (initially suspected) unreset `soft_switches` register. Current shipping
baseline (`0120d56`) has the early window force-disabled; all modes verified
good. Two open questions remain: what drove `EARLY_VIDEO=1` in HGR on
hardware (flag misfire source), and why the HPS refused the early window's
DE geometry in this netlist context (HPS-firmware territory).

## 2. Evidence timeline (all on the same board)

| build | netlist (vs `4b90480` = X0: composite reorg + LRT) | HGR | DHGR | 80-col | other |
|---|---|---|---|---|---|
| ntsc03 (era, pre-bisect) | local tree: S0 vga (`vga_s0_current.v`: non-early window = `hcount<560`; early branch **identical to today's**; + mono gate G3, seam guards F-B) | good | good (user-verified — this was F-A's original win) | good (80-col phase fix verified) | — |
| ntsc17 | X0A = +F-A live (no reset fix) | **BAD** (mis-lock) | not recorded | not recorded | LRT verified working (on Color TV) |
| ntsc18 | X0B = pure `4b90480` (no F-A) | **good** | good | good | all clean |
| ntsc19 | X0A + `soft_switches` reset fix (`93489bd`,`7a7ad46`) | **BAD** (same mis-lock) | **BAD** | not recorded | LRT good |
| (failed 16:04) | X0A-0 first attempt: Quartus Error 10663 — constant `1'b0` on apple2's *output* port `EARLY_VIDEO` (Verilator lint does not catch this) | — | — | — | fixed: output back on a net |
| ntsc20 | X0A-0 = F-A plumbing present, `EARLY_VIDEO` force-0 at video_pipeline input | **good** (RGB **and** Color TV) | **good** | **good** | all clean |
| ntsc21-23 | per-mode 1-run *reveal* windows (560-class head = content start; T80 w720/w724 wrap) | good (look rejected: shifted right) | — | **glitch** (22, 23: 80-col shift/snow) | 560-class shift user-rejected |
| ntsc24 | revert to all-X0 + warning hygiene (`c42a0ff`) | **good** | **good** | **good** (glitch gone) | all working; Color TV 80-col 1-char-left + RGB HGR left-black reported |
| ntsc25 | per-mode **origins** (`a25b06f`): 80-col class = X0 + CTV tap −8; 40-col/HGR class = [26..585] non-wrapping | **good** (8px right, accepted) | **good** | **good** — 80-col RGB↔Color TV **perfectly aligned** | all working; user checkpoint. **2026-10-04: 40-col TEXT on RGB developed horizontal "breathing" on static screens (boot logo, DOS 3.3); ntsc24 clean on same screens** |
| ntsc26 | RGB = X0 [18..577] in ALL modes; CTV tap −8 unconditional (all-mode CTV origin 18 = RGB origin 18) — staged 2026-10-04, uncommitted | (expected: ntsc24-clean) | (expected: aligned) | T80/DHGR identical to ntsc25 (aligned); T40/HGR CTV shifts 8 left (new) | sim gate PASS 32/32; awaiting HW: text breathing gone? CTV 40-col/HGR alignment? |
| ntsc27 = ntsc26 HW (2026-10-05) | (same as ntsc26) | **good — breathing gone, DOS 3.3 solid** | **good — 40-col + 80-col RGB↔CTV perfectly aligned** | **good — HGR exact old look** | **ALL GOOD — committed** (`36d6405`, `869a6ac`, `d6b0453`) |
| ntsc28 | HGR-ONLY real-machine window `[25..584]` (= raw 0..559, the machine's own active-560) + HGR CTV tap 13 (origin 25); all other modes byte-identical to ntsc26 — staged 2026-10-05, uncommitted | (expected: HGR right edge recovered, credits line visible) | (expected: HGR aligned at origin 25 both paths) | T40/T80/DHGR unchanged (X0 + tap 6) | sim gate PASS (HGR/X0 steady windows exact); **HW: INERT** — ntsc28 and ntsc29 (24-sample debug shift) captures byte-identical to ntsc27 |
| ntsc30 | marker build: 4 colored state bars in vga_controller (red=GR2, green=~TEXT, blue=~EARLY, white=HGR_MODE); geometry = ntsc28 (HGR [25..584]) | **HW (2026-10-05 22:50, Situation Critical): red ✓ green ✓ blue ✗ white ✗** → GR2=1, TEXT=0, EARLY=1 → game leaves COL80 set; ntsc28 selector killed HGR_MODE | n/a (probe) | unchanged | root cause found |
| ntsc31 | selector fix: `HGR_MODE = GR2 & ~DHIRES & ~TEXT` (COL80 dropped — HGR art ignores it); window [25..584] + tap 13 unchanged; markers kept | (expected: white bar now appears; blue stays absent = correct) | (expected: HGR right edge recovered, CTV aligned at 25) | T40/T80/DHGR unchanged | machine probe: HGRMODE=1 in HGR+COL80=1 ✓; sim gates PASS; awaiting one HW capture |

Pre-bisect variants (sim-only unless noted): S2a (F-A window + guards,
non-early = committed window) and S2b (unified early window, all modes) both
broke HGR on hardware historically ("it still happens" — S2a build).

## 3. Commits (HEAD = `a25b06f`)

```
a25b06f video: ntsc25 per-mode frame origins - align RGB and Color TV per mode
c42a0ff video: behavior-neutral warning fixes (ntsc24 hardware-verified)
0120d56 Disable the EARLY window (force EARLY_VIDEO=0) - ntsc20-verified baseline
7a7ad46 Re-integrate the EARLY_VIDEO per-mode DE window (F-A)
93489bd apple2: deterministic reset for soft_switches (fixes sim/HW divergence)
4b90480 Apple-II: composite reorg + color-killer + Lo-Res Text B&W (hardware-verified)
```

`93489bd` is retained as hygiene regardless of the F-A outcome (sim/HW reset
divergence class). `0120d56` = shipping baseline: committed DE window in all
modes + LRT + reset; F-A plumbing present but dormant (dead logic).

## 4. Verified facts (reproduce commands in §8)

- **[V] Line geometry** (all modes, 14.318 MHz): 912 samples = 560 HBL-low
  (machine active) + 352 HBL-high (blanking). Measured with
  `tools/tb_machine_geom.sv` on the real `timing_generator` +
  `video_generator` (dumps `machine_geom_{t40,hgr,t80,dhgr}.txt`; parse
  recipe in `docs/video/EARLY_VIDEO_DISSECTION.md` §2).
- **[V] Content-load start after HBL fall:** T40 **+12**, HGR **+13**,
  T80 **+5**, DHGR **+5**; loads/line 65 (T40/HGR) vs **130 (2×, T80/DHGR)**.
  Same dumps.
- **[V] DE path:** `raw_active` → 9-stage `seam_valid_window` → tap
  `tad_feed_idx` (5 or 7) → 16-stage `timing_active_delay` → stage-15 select
  (`seam_timing_active <= timing_active_delay[15]`; the `[13]` select is dead
  code behind `GRAY_SEAM_FIX=1`) → registers → `VGA_HBL = ~filtered_timing_active`.
  Net measured delay ≈ **25 samples**. No mid-pipeline conditional stage
  switching on the live path (checked `vga_controller.v` ~L690–790).
- **[V] Final DE geometry** (`tools/tb_early_window.sv`, vga_controller level,
  synthetic 912 line, EARLY toggled per 8-line block):
  - committed window (EARLY=0): **1 run** `[18..577]` (560 samples; offsets
    after HBL fall).
  - early branch (EARLY=1): **2 runs** `[17..23]` + **1-sample hole at 24** +
    `[25..577]` (559–560 samples).
- **[V] Raw windows (back-solved from the above with the 25-sample delay):**
  committed = `hcount 905..911 ∪ 0..552` (continuous across the line
  boundary); early = `hcount 904..910 ∪ 0..552` — the HBL-tail term
  (`HBL && hblank_cnt >= 345`) lands **one hcount earlier** than the
  committed tail while the head term (`!HBL && hcount < 553`) is unchanged →
  raw sample **911 (the sample just before the HBL fall) falls out** → the
  hole. The design comment's "shifts the active window 7 samples left" is
  **not what the code does** (1-sample tail jump + hole; head unshifted).
- **[V] `soft_switches` had no reset** (`rtl/apple2.v`, 8-bit register:
  bit3=HIRES_MODE, bit7=AN[3]=DHIRES_MODE; driven only by CPU soft-switch
  writes). Fixed by `93489bd` (`if (reset) soft_switches <= 8'h00;`).
  Sim behavior unchanged (Verilator 2-state already starts at 0).
- **[V] Quartus "Power-Up Don't Care: On"** in `output_files/Apple-II.map.rpt`
  (device-level: registers without reset/initial power up random; QSF does
  not override). Pre-existing warnings: 36× `flux_drive` `bit_timer`
  registers converted to latches ("power-up to an undefined state") —
  pre-existing Woz code, untouched. New-from-our-files warnings (all benign,
  hardware-verified, fixes pending as hygiene): 10259 ×3
  (`composite_decoder.sv` `-16'sd32768` literals), 10236 (implicit net
  `use_composite` in `Apple-II.sv`), 10230 (18→16 trunc
  `apple_composite.sv:118`).
- **[V] Quartus 10663** rejected a constant on an output port (X0A-0 first
  build); Verilator lint passed the same code — a sim-vs-synthesis rule
  divergence to add to `docs/lessons_learned.md`.

## 5. Hypotheses and their fate

| hypothesis | status | evidence |
|---|---|---|
| H1: unreset `soft_switches` → random `DHIRES_MODE` on power-up → EARLY=1 in HGR | **Refuted as the HGR mechanism** | ntsc19 = X0A + reset fix, still bad. (H1's fix retained as hygiene.) |
| H2: F-A plumbing (net/counter/mux) perturbs HPS-interface timing | **Refuted** | ntsc20 = X0A-0: all plumbing present, window dormant → all modes good. |
| H3: the **live early window** is required for the break | **Supported (necessary condition proven)** | ntsc17/ntsc19 bad (window live where EARLY=1); ntsc18/ntsc20 good (window never live). |
| H4: the early branch's DE geometry (2-run, 1-sample hole at +24) is what the HPS refuses in the current context | **Supported, mechanism unproven** | Measured geometry (§4); but **ntsc03 paradox**: the identical early branch (same hole) was user-verified good in the ntsc03-era netlist → HPS tolerance is context-dependent; context delta not yet enumerated. |
| H5: `EARLY_VIDEO` was actually 1 in HGR on hardware (flag misfire) | **Unproven (downgraded 2026-10-03 after V2 audit)** | Old flag in HGR = `COL80 \| DHIRES` (GR2=1 per line). V2: both are CPU-only settable ($C006 / $C05E/$C05F) — a misfire is *possible* (boot-left COL80 most likely), but a stuck COL80 would freeze `VID7M` (constant term in `VID7M_PRE`, timing_generator.v:95) and stuck DHIRES would switch HGR to the DHGR clock — both are *visible machine breaks*, not the mild mis-lock observed. So the ntsc20 result has two live candidates: (a) flag misfire (sim probe pending), or (b) the live-vs-dead EARLY mux at the video_pipeline input perturbing the HPS interface (H2 revived). Distinguisher: full-machine sim flag trace (below). |
| H6: LRT (Lo-Res Text B&W) contributed | **Refuted** | LRT is composite-path-only (mux-isolated from RGB), `TEXT_MODE=0` in graphics; ntsc18 (X0B, with LRT) good; LRT itself verified working on Color TV in ntsc17/19. |

## 6. Current state

- **Shipping state (until ntsc28 verified): ntsc27 = commits `36d6405` +
  `869a6ac`** (2026-10-05 HW-verified all-good): all-X0 RGB +
  unconditional CTV −8 (origin 18 both paths, all modes) + fporch notch
  fix. No breathing, 80-col and 40-col RGB↔CTV aligned, HGR exact old
  look.
- **ntsc28 STAGED (2026-10-05, uncommitted; awaiting HW)**: last open
  item — regular HGR's clipped right edge (Situation Critical credits
  line "Alex Stern=Peter Rokitski=Greg George" spans i~25..584; X0
  [18..577] clips the final 'e'; measured in the 2026-10-05 screenshots
  AND the known-good 2026-10-01 reference — pre-existing in every X0
  build). Fix: `HGR_MODE = GR2 & ~EARLY_VIDEO & ~TEXT_MODE` (exactly
  regular HGR) gets the real-machine window raw 0..559 = i [25..584]
  (non-wrapping, Δ0 first line, the ntsc25 class HW-stable on HGR) + CTV
  tap 13 (origin 25 == RGB origin 25). All other modes byte-identical to
  ntsc26/27. Selector correctness: T40 (GR2=0), T80 (COL80=1), DHGR
  (DHIRES=1→EARLY=1), 40-col Hi-Res text (TEXT_MODE=1) all excluded.
- EARLY_VIDEO is **live** (un-forced at the `video_pipeline` input in
  `rtl/apple2_top.v`) — it now selects the RGB window class and the
  composite hshift term.
- Known accepted look: HGR/T40 sit 8 samples right of the old X0 look in
  both display types (symmetric; re-tune lever documented in the
  dissection §7: move both origins together, 18..25 keeps the first-line
  mismatch ≤ 7).
- Still open: 80-col right-edge recovery (~16 columns) — blocked at the
  core-DE level (width-mismatch mechanism + HBL-high question; V1).
- Border classification (Q0/H-A) and the HPS-firmware confirmation of the
  width-mismatch mechanism remain the main open items (§7).

## 7. Open questions

0. **[U-new] Border classification (expert H-A):** how much of any observed
   black border/letterbox is HPS *scaler* (MiSTer.ini: crop/overscan/aspect)
   vs *core-box* (DE-derived, H-B/H-C)? Unmeasured. Step 1 of the
   recommended sequence (§11) resolves this before any RTL change.
1. **[U]** What sets `EARLY_VIDEO=1` in HGR on the real machine? (H5 source.)
   **V2 audit 2026-10-03:** only CPU writes ($C006 COL80 / $C05E/$C05F
   DHIRES) or savestate; all reset to 0; no crosstalk; GR2 is a
   per-line current-mode signal, not sticky. Boot-left COL80 (IIe ROM /
   AppleSoft 80-col setup) is the leading candidate — but see H5:
   a stuck COL80/DHIRES in HGR would visibly break the machine clock,
   which was NOT observed, so the flag-misfire theory is unproven.
   **Distinguisher probe:** full-machine sim (`Apple-II-Verilog_MiSTer`)
   through ROM boot, watching COL80/DHIRES/EARLY_VIDEO over time: flags
   set in HGR → misfire theory; flags clean → the live-vs-dead EARLY mux
   (H2) explains ntsc20.
2. **[U]** Why does the HPS frame builder reject the early-window DE in the
   ntsc17/19 context but accept the identical geometry in the ntsc03 context?
   (H4 mechanism — HPS firmware territory; requires MiSTer HPS/ARM code
   review, not available in this repo.)
3. **[U-RESOLVED] Per-mode content spans (2026-10-03, brief V5):** display
   spans after HBL fall — T40 [13..373] (360), HGR [14..573] (560, measured),
   T80 [6..726] (**720** — 80 chars × 9 samples; spills 166 into HBL high),
   DHGR [15..573] (560, measured). Load spans: T40 +12..+558, HGR
   +13..+559, T80/DHGR +5..+558 (loads fill the active region via
   next-line prefetch). Text display spans are derived (load start +1, the
   measured HGR load→display lag; width from 9-sample char geometry);
   hi-res spans measured directly. Consequence: per-mode 1-run windows
   T80 [6..725] w720 / T40-HGR-DHGR = X0 [18..577] w560 (see §7 note -
   intermediate/720-class wrap widths broke the HPS frame builder; the
   first-line width-mismatch mechanism and the ntsc25 outcome are in
   `EARLY_VIDEO_DISSECTION.md` §7) — T80's 720-wide window needs DE active
   166 samples inside HBL high (HPS tolerance unverified → V1).
4. **[U]** Exact cycle alignment of `hcount` vs `hblank_cnt` vs the HBL
   input (behaviorally pinned to ±1 sample via the DE measurements; not
   proven cycle-exact).
5. **[U]** Was the ntsc03 build's vga byte-identical to
   `tools/bisect/vga_s0_current.v` (assumed: it was the unmodified local vga
   at bisect start; not proven — no snapshot of the ntsc03 build folder).

## 8. Requested expert verifications

Priority order; each states the refutation condition.

**V1 — HPS firmware review (highest value, only outside-expert item).**
Review the MiSTer HPS video/frame-builder code (ARM side of the standard
MiSTer HPS, `hps_arduino`/video capture path) for: (a) how it treats a DE
line that is 2-runs with a 1-sample mid-line hole; (b) any per-frame state
(line counts, VBL heuristics) that could make DE tolerance *context-*
dependent (the ntsc03 paradox). **Refutes H4-if** the firmware provably
tolerates 2-run-1-hole lines unconditionally. If the HPS source isn't
available, state that and rate H4 accordingly.

**V2 — Flag-misfire source audit. DONE 2026-10-03 (in-repo code audit).**
Every write path traced; no sticky-hardware route exists:

- `soft_switches` (apple2.v:422-429): reset→0 (93489bd); single-bit write
  `soft_switches[A[3:1]] <= A[0]` under `SOFTSWITCH_SELECT` = $C050-$C05F
  only (decode verified apple2.v:358); plus savestate restore
  (`ss_wren && ss_addr==3`). No crosstalk (exactly one bit per write).
  Mapping: $C050/51→TEXT, $C052/53→MIXED, $C054/55→PAGE2, $C056/57→HIRES,
  $C058..$C05F→AN[0..3] — **DHIRES (bit 7) is reachable only via
  $C05E/$C05F**, an address no conventional software touches.
- `COL80` (IIe register, apple2.v:488+): own reset (0); 6502 write via
  **$C006** (KEYBOARD_SELECT, `3'b110: COL80 <= A[0]` — the authentic IIe
  80-col address) or savestate.
- `GR2` (timing_generator.v:125-137): re-latched from GR1 every RASRISE1
  (≈ per line); GR1 = ~(TEXT_MODE|…) — a *current-mode* signal, not sticky.
- $C010-$C01F are read-only status on this core (writes ignored) — mode
  bits live in the $C05x/$C00x map above.

**Conclusion:** old flag `EARLY = COL80 | (GR2 & DHIRES)` was 1 in HGR on
ntsc17/19 only if the **CPU left COL80 ($C006) or DHIRES ($C05E/$C05F) set**.
**ROM scan (2026-10-03):** `rtl/roms/apple2e.hex` (16KB) contains exactly
two C0xx-range stores: `STA $C000,X` (`FE 00 C0` — can reach $C006 with
X=6, i.e. the ROM *can* set COL80 via its 80-col setup) and `STA $C0A0,Y`
(`FC A0 C0`). **Zero ROM writes to $C05E/$C05F (DHIRES is ROM-clean).**
So the misfire candidates, ranked: (1) ROM/game COL80 left set after an
80-col text sequence (game most likely — the ROM's single indexed store
is one-shot at boot); (2) DHIRES — no ROM writer, only game code; (3)
hardware — excluded (all paths clean above). **Not resolvable from the
ROM alone** — a full-machine sim with the actual game image watching
COL80/DHIRES/EARLY_VIDEO would settle it, but the design below no longer
depends on the answer.

**New per-mode selection (TEXT_MODE/HIRES_MODE/COL80) is robust to the
misfire:** it never references AN/DHIRES; a stuck COL80 in HGR merely picks
the DHGR window (1-sample shift); a stuck COL80 in T40 picks the 720-wide
T80 window (same verified 1-run class T80 itself uses). The catastrophic
2-run geometry is unreachable from any flag combination.

**V3 — DE-geometry re-derivation + corrected windows.** Independently
re-derive the raw→final DE mapping (25-sample pipeline delay, raw-911 hole
at final +24) and verify the **concrete per-mode 1-run windows** in
`EARLY_VIDEO_DISSECTION.md` §7: T40 `hcount>=900 || hcount<548` → DE
[13..572]; HGR `hcount>=901 || hcount<549` → [14..573]; DHGR
`hcount>=902 || hcount<550` → [15..574]; T80 `hcount>=893 || hcount<701` →
[6..725].
**DONE 2026-10-03 (final after FOUR hardware iterations - all modes X0):**
per-mode windows were sim-verified (`tools/tb_pmode_window.sv`, PASS=32)
then hardware-REJECTED: ntsc22 (widths 565/564/563/724) 80-col snow;
ntsc23 (T80 w720 + X0 others) 80-col still glitched. Conclusion:
any T80 window with ~166 samples of DE inside HBL-high (720/724-class)
mis-locks the HPS frame builder; only the X0 w560 geometry is proven
glitch-free (ntsc18 "all clean", ntsc20 "all good"). **Shipped state =
`0120d56` + behavior-neutral warning fixes** (Apple-II.sv wire decl,
apple_composite.sv `[19:7]`, composite_decoder.sv x3 `16'sh8000`).
The 80-col column-recovery goal is BLOCKED at core-DE level - needs the
HPS-side work (V1). Independent re-derivation of the +25 pipeline delay
remains open for the expert, as does the HPS frame-builder review (V1)
which must explain: (a) why w720/w724 T80 mis-locks while w560 locks,
(b) the DE-edge nibble of the last content column, (c) the ntsc03
one-time 2-run lock.

**V4 — ntsc03 context delta.** Enumerate the netlist differences between the
S0-era vga (`tools/bisect/vga_s0_current.v`: non-early window `hcount<560`,
+G3 mono gate, +F-B guards) and the current vga (non-early = committed wrap
window, no G3/F-B), and state which differences could plausibly change HPS
lock *context* for an all-early frame (e.g., different VBL-line DE behavior,
different first-frame behavior, pixel-level seam-fill changes affecting any
HPS content-based heuristics). **Refutes the "context unknown" status-if**
you find a specific mechanism explaining the paradox.

**V5 — Per-mode content spans.** Extend `tools/tb_machine_geom.sv` (fixed
pattern: first char/px white, rest black) to measure first→last *visible*
sample per mode, including spill into HBL. Fills §7-Q3 (the table in
`docs/video/EARLY_VIDEO_DISSECTION.md` §7).

**V6 — Warning-hygiene confirmation.** Confirm the §4 warning list: the
three 10259 literals synthesize to the intended values (decoder is
hardware-verified — expect "benign, fix with `16'sh8000`"), the implicit
`use_composite` net is driven and used (not floating), the 18→16 trunc is
unreachable in the knob range, and the `flux_drive` latch power-up state is
self-clearing in practice (or identify a concrete first-access risk).

**V7 (optional) — Power-up audit.** With "Power-Up Don't Care: On" active,
audit the core for any *other* reset-less register that influences visible
behavior (`grep` for `always @(posedge` blocks without reset terms in
`rtl/`, prioritizing `apple2.v`/`apple2_top.v`/video path). `soft_switches`
was the one that surfaced; there may be quieter ones.

## 9. File index

| what | where |
|---|---|
| dissection (mechanism, tables, fix design space) | `docs/video/EARLY_VIDEO_DISSECTION.md` |
| full build/hypothesis trail + PARKED issues | `tools/bisect/README.md` |
| Color TV 80-col parked issue handoff | `docs/video/HANDOFF_color_tv_80col_offset.md` |
| DE-geometry probe TB (reproducible) | `tools/tb_early_window.sv` |
| machine content-grid TB + dumps | `tools/tb_machine_geom.sv`, `machine_geom_{t40,hgr,t80,dhgr}.txt` |
| line-timing histogram TB | `tools/tb_machine_line_timing.sv` |
| F-A variants (all bisect builds) | `tools/bisect/` (`vga_s0_current.v`, `vga_fa_windowonly.v`, `vga_g1a_nonearly_head.v`, `vga_g1a_unified_early.v`, `apple2_fa*.v`, `apple2_top_fa*.v`, `video_pipeline_fa*.sv`) |
| current source of truth | `rtl/apple2.v`, `rtl/apple2_top.v`, `rtl/video/vga_controller.v`, `rtl/video/video_pipeline.sv`, `rtl/timing_generator.v` |
| Quartus reports (ntsc18-era) | `output_files/Apple-II.{map,fit,sta}.{rpt,summary}` |

## 10. Environment notes (for whoever runs the sims)

MSYS2 UCRT64 under `C:\msys64`; `verilator_bin.exe` 5.050 with
`VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator`; make-shim for
`--binary` link steps; build dirs on E: drive (never MSYS `/tmp`); host AV
can kill freshly linked PEs (chain `rm && make && run` in one command; the
block flaps). Full details: AGENTS.md "Verilator validation" +
`run_hoffset_msys.sh` as a working wrapper. Quartus 17.0.2 Lite compiles are
run by the project owner, not by agents.

## 11. Recommended investigation sequence (agreed 2026-10-03, before any RTL change)

**Status 2026-10-05 (post-ntsc31):** ntsc27 (= ntsc26) shipped (HW all-good,
committed `36d6405`/`869a6ac`/`d6b0453`); the text-breathing thread is
CLOSED (V1 case 2 resolved by the window revert). ntsc28's HGR fix was
INERT on hardware (captures byte-identical to ntsc27 across ntsc28/ntsc29
builds, while the ntsc23 T80 change was visibly live — reload path
proven). The ntsc30 marker build interrogated the real machine and found
it: **Situation Critical leaves COL80 set**, so the ntsc28 selector's
`~EARLY_VIDEO` term (EARLY = COL80 | (GR2 & DHIRES)) kept HGR_MODE low.
**ntsc31** fixes the selector: `HGR_MODE = GR2 & ~DHIRES_MODE & ~TEXT_MODE`
(HGR art ignores COL80; only DHGR + color text excluded) — machine probe
now proves HGRMODE=1 in the HGR+COL80=1 scenario; markers stay in for one
confirming HW capture (expected: red+green+white bars, blue absent). If
verified: commit ntsc31 geometry + selector, strip markers. Parked per
user 2026-10-05: 80-col right-edge recovery, V1 (HPS firmware review),
step 1/H-A (border classification) — all deferred.

1. **HPS log first (cheapest, highest value — tests border hypothesis H-A).**
   Boot each mode; capture the HPS-reported active H/V resolution (UART or
   OSD video-timing readout). Classify every observed border as **core-box**
   (DE-derived, H-B/H-C) vs **scaler letterbox** (H-A, lives in
   `MiSTer.ini` — crop/overscan/aspect settings). *Do not tune the DE box
   for a problem that lives in MiSTer.ini.*
2. **Per-mode content spans** (V5 / Q3 — **DONE 2026-10-03**, see §7 Q3 and
   `EARLY_VIDEO_DISSECTION.md` §7 table).
3. **Re-derive DE for corrected per-mode windows** (V3 — windows now
   concrete: 1-run, per mode, in `EARLY_VIDEO_DISSECTION.md` §7). Target rule:
   **never synthesize a 2-run DE line**; per mode pick a 1-run window with
   head ≤ content start and tail ≥ content end, *constant width across modes
   sharing a tap index* (the seam pipeline tap/delay is shared).
4. **Hardware-verify DE structure first** (frame locks? no static?) —
   structural correctness before any aesthetic judgment of black columns.
5. **Then** address Color-TV alignment (parked 80-col 1-char shift) via
   `tb_hoffset` + `HSHIFT_COMP`, re-validating both sides (RGB and composite).
