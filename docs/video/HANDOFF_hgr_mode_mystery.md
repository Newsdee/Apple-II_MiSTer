# HANDOFF — HGR right-edge fix: the HGR_MODE hardware mystery (2026-10-05/06)

Handover for an expert FPGA engineer. Everything below is evidence-backed;
open items are marked OPEN. **STATUS 2026-10-06: SOLVED on the flag side -
see §1b. Awaiting one hardware confirmation build (ntsc33).**

## 1. The one-sentence problem

The Apple-II MiSTer core's HGR right-edge clip fix (real-machine window
`[25..584]` instead of X0 `[18..577]`, gated by `HGR_MODE`) is **inert on
hardware**: three builds (ntsc28, ntsc29 with a 24-sample debug shift)
produced captures **byte-identical** (0 px diff) to the pre-change build,
while a 720-class 80-col window change in the same `raw_active` mux was
dramatically visible. A hardware marker probe (ntsc30) proved the
`HGR_MODE` select itself is 0 on the real machine in the test game
(Situation Critical, HGR title), despite simulation showing it = 1.

## 2. Evidence chain (all verified)

1. **Reload path works.** ntsc23 rbf (known-bad 720-class T80 window)
   visibly broke 80-col (smeared text, 578-px frame) on the same board/
   workflow. So flash + full power cycle + load is functional.
2. **Byte-identity is physical.** Static screens produce byte-identical
   raw captures from the same running build (same MD5s across hours).
   Three *different* netlists (differing by the HGR window logic only)
   cannot all produce the same HGR frame unless the HGR-gated branch is
   dead.
3. **Compile freshness proven.** Edits land in the tree before each map
   (apple2.v mtime 22:52:48 < map 22:58:17 for ntsc31); rbf sizes/MD5s
   differ per build.
4. **ntsc30 marker build** (5... 4 colored 3-sample vertical bars in
   `vga_controller`, one per flag) on the real Situation Critical title:
   - RED (GR2) present, GREEN (~TEXT_MODE) present
   - BLUE (~EARLY_VIDEO) absent, WHITE (HGR_MODE) absent
   => GR2=1, TEXT_MODE=0, EARLY_VIDEO=1 in the real game.
5. **Root cause (proven by ntsc31 + inference):**
   `EARLY_VIDEO = COL80 | (GR2 & DHIRES_MODE)`. ntsc31 changed the
   selector to `HGR_MODE = GR2 & ~DHIRES_MODE & ~TEXT_MODE` (dropping
   COL80) and the real machine STILL showed HGR_MODE=0 (capture
   byte-identical to ntsc30's — which is what a real ntsc31 board MUST
   produce if DHIRES=1, since both builds give HGR_MODE=0 in that case).
   => In Situation Critical: **COL80 and/or DHIRES_MODE are high**.
   The ntsc30 ~EARLY bar cannot separate them. **OPEN: which one(s)?**
6. **Core soft-switch quirks (from `rtl/apple2.v` decode):**
   - `COL80` (reg) ← individual writes `$C05C`/`$C05D` (A[3:1]=110),
     savestate, reset. NOT the real II's $C050/$C054 mapping.
   - `DHIRES_MODE = AN[3] = soft_switches[7]` ← `$C05E` (A[3:1]=111,
     A[0]=1), savestate, reset. The real II's $C030/$C034 double-hires
     switch is NOT decoded in this core ($C03x = speaker here).
   - So a 1984 game's real-80-col write ($C054) lands on
     `soft_switches[2]` (PAGE2) in this core, and $C050 lands on
     `soft_switches[0]` (TEXT_MODE!) — the switch map is a port-specific
     re-encoding. The game may be "setting DHIRES" by writing an address
     that the real II treats as harmless but this core maps to bit 7.
     **OPEN: which CPU address the game writes (not observable without
     more markers or a CPU trace).**

## 3. Current staged state (ntsc32 probe, sim-verified, NOT committed)

- `HGR_MODE = GR2 & ~DHIRES_MODE & ~TEXT_MODE` (`rtl/apple2.v`) — the
  ntsc31 selector; correct for "HGR art with COL80 left set", wrong for
  "HGR art with DHIRES left set" (both cases exist in this game until
  the probe answers).
- `vga_controller`: marker bars now 5 (RED=GR2, GREEN=~TEXT, BLUE=~COL80,
  MAGENTA=~DHIRES, WHITE=HGR_MODE) + ports GR2/TEXT_MODE/COL80/DHIRES_MODE;
  `parameter DEBUG_MARKERS = 1'b1` (FPGA) / `#(.DEBUG_MARKERS(1'b0))` in
  all 7 TBs. Window = ntsc28's HGR `[25..584]` (raw 0..559), all other
  modes X0 `[18..577]`. CTV tap: `-(HGR_MODE ? 5'd1 : 5'd8)`.
- New output ports: `GR2`, `COL80` (reg), `DHIRES_MODE` on `apple2`;
  wires + connections in `apple2_top`; inputs in `video_pipeline`.
- Sim: early-window 16/16; notch + HPS probes unchanged (554/560 X0);
  lint zero new warnings; eol_guard clean.

## 5b. Load-fidelity gate (expert review 2026-10-05, adopted)

Every §5 readout is only valid if the board provably ran the ntsc32 rbf:
MD5/size of the file MiSTer actually loads at boot (console prints it)
== MD5 of the compiled rbf. Static-screen captures cannot distinguish
builds that are behaviorally identical in that game (ntsc30 vs ntsc31
vs ntsc32 all give HGR_MODE=0 here if DHIRES=1 — byte-identical frames
are expected and are NOT evidence of a failed load).

## 5c. Expert-review corrections (2026-10-05)

- **map.rpt check (review §3) is infeasible with this toolchain:**
  Quartus 17 map.rpt/map.cdb store no net names in plaintext — verified
  with positive controls (VGA_HS, TEXT_MODE, EARLY_VIDEO, seam_valid_
  window: 0 hits each). The constant-fold mechanism also fails on its
  own terms: a dead ss[7] would be constant 0 (reset value) so ~DHIRES
  = 1 would make HGR_MODE assert MORE, not fold to 0; and the RED
  marker bar proves GR2 is live on the silicon.
- **The $C05x mapping is upstream-original, not a project regression
  (verified against `Apple-II_MiSTer_newsdee/rtl/old/apple2.vhd`):**
  VHDL L490-491 (softswitches process) + L419 (decoder) — the ONLY live
  write path to soft_switches is $C05x -> ss[A[3:1]] <= A[0]; $C01x
  writes only set READ_KEY (L588). Real software still runs because the
  aux-banking is self-consistent when HIRES=0 (page-2 CPU+video traffic
  both route to aux). Consequences: DHIRES_MODE is set by $C05E/$C05F
  (undefined on a real II — legacy writes there corrupt it; suspected
  root cause for this game), and the real II's DHIRES switch
  ($C030/$C034) is not decoded at all ($C03x = speaker). Option D is
  therefore NOT "make the decode match the real IIe" (core-wide
  behavior change, needs full write-strobe audit + user sign-off) but:
  (a) identify the offending address (CPU trace / more markers) and
  decide per-case, or (b) keep the upstream quirk and route around it
  in the selector.
- **Selector matrix coverage (review §4):** tb_machine_geom_span now
  proves the HGR_MODE truth table: hgr=1, hgrc80=1, dhgr=0, t80=0
  (GR2=0), t40=0. Pure vga TBs drive HGR_MODE as a module input by
  design (module level); the apple2-level selector is covered there only.

## 1b. Resolution (2026-10-06, ntsc32/ntsc33 captures)

The ntsc32 marker build captured BOTH test games on the real machine -
complete flag matrix, no more inference needed:

| Game | GR2 | TEXT | COL80 | DHIRES | machine grid | correct window |
|---|---|---|---|---|---|---|
| pure HGR | 1 | 0 | 0 | 0 | 560 normal | [25..584] |
| Situation Critical | 1 | 0 | 0 | **1** (game writes $C05F - undefined on real IIe, mapped to ss[7] by upstream decode) | 720 early | X0 (or root fix -> [25..584]) |
| **Batman (1988 Data East)** | 1 | 0 | **1** | **0** | 720 early (COL80) | **X0** |
| 80-col text | 0 | 1 | 1 | 0 | 720 early | X0 |
| 40-col text | 0 | 1 | 0 | 0 | 560 | X0 |

Key findings:
1. **Batman's "DHGR" in this core is COL80-driven, NOT DHIRES-driven**
   (its real-IIe $C034 write beeps the speaker here but sets no switch).
   So the ntsc31 selector (`~DHIRES`) mis-classified Batman: white bar
   HGR_MODE=1 on hardware + [25..584] window on 720-grid content =
   right clip + HPS breathing (user-observed wobble, first seen on
   Batman in ntsc32; absent in every pre-ntsc28 build).
2. **The correct selector is the ntsc28 form**:
   `HGR_MODE = GR2 & ~EARLY_VIDEO & ~TEXT_MODE` - EARLY_VIDEO =
   `COL80 | (GR2 & DHIRES_MODE)` is exactly the machine's 720-grid
   condition, so it discriminates every row of the table.
3. **Situation Critical's DHIRES=1 is a core defect** (upstream-original,
   verified against the VHDL reference): $C05F (undefined on a real IIe)
   maps to soft_switches[7] -> DHIRES, while the real IIe DHIRES pair
   $C030/$C034 is speaker-only. Fix = `DHIRES_SW` latch with the real-IIe
   decode (staged in rtl/apple2.v, see §3b).

## 3b. Stage 2 root fix (staged 2026-10-06, rtl/apple2.v)

- `reg DHIRES_SW;` - reset 0; $C030 write -> 0, $C034 write -> 1
  (speaker beep on those writes stays - real IIe beeps too);
  savestate: restored from ss_wdata[7], readback at bit 7
  (`{DHIRES_SW, soft_switches[6:0]}`).
- `assign DHIRES_MODE = DHIRES_SW;` (was `AN[3]` = ss[7]).
- The $C05x -> soft_switches write path is untouched (savestate bit
  compat); ss[7] simply no longer drives DHIRES.
- Effect: SC -> DHIRES=0 -> EARLY=0 -> 560 normal grid -> HGR_MODE=1 ->
  [25..584] -> FIXED. Batman (COL80=1) -> EARLY=1 -> X0 -> unchanged.
  Real IIe DHGR games get a working switch for the first time.
- RUN_FILL_OK check: `~HIRES | ~DHIRES` - real software never sets HIRES
  (its $C016 writes are dead in this core, upstream quirk - out of
  scope), so RUN_FILL_OK stays 1 for every real game regardless of
  DHIRES_SW: no seam-fill behavior change.
- Verification: lint zero-new; decode verified by hardware (SC capture -
  no apple2-level TB exists in tools/; the machine TBs drive DHIRES_MODE
  directly into timing_generator and are unaffected). The 4-line latch
  mirrors the adjacent COL80 pattern exactly.

## 3c. ntsc33 expected hardware readout (the confirmation build)

- **Situation Critical (RGB):** RED, GREEN, BLUE, MAGENTA present; WHITE
  present (HGR_MODE=1); credits line x 0..552 (right edge fixed, "e"
  visible); no wobble.
- **Batman (RGB):** RED, GREEN, MAGENTA present; BLUE absent (COL80=1);
  WHITE absent (HGR_MODE=0 -> X0 window); full-width art; no wobble
  (geometry byte-identical to ntsc27 for this game).
- Any HGR game without quirk switches: WHITE present, right edge fixed.
- 80-col/40-col/text: WHITE absent, geometry byte-identical to ntsc27.

## 1c. Expert review 2026-10-06 (NOTES_double_pixel_clock_and_selector_2026-10-06.md) - corroboration + resolutions

- **EARLY_VIDEO is the timing_generator's grid switch, verbatim** [confirmed,
  cross-session]: `timing_generator.v` `LDPS_N_PRE` (double-rate video
  load) = term `COL80 & ~GR2_G` (80-col text + any COL80-set graphics) OR
  term `VID7 & ~SEGB & GR2_G` (true DHGR, `GR2_G = GR2 & DHIRES_MODE`) -
  the disjunction is exactly `COL80 | (GR2 & DHIRES)` = `EARLY_VIDEO`.
  So only the `~EARLY_VIDEO` selector is rate-truthful; any `~DHIRES`
  variant mis-classifies the COL80-driven games (Batman) and any COL80-
  dependent variant mis-classifies SC.
- **Byte-identical SC capture series fully flag-explained** [confirmed]:
  ntsc27..ntsc32 all give HGR_MODE=0 for SC's proven signature
  (COL80=0, DHIRES=1 kills both the ntsc28-form and ntsc31 selectors) -
  NO failed-load hypothesis needed for that series. The §5b MD5 gate
  remains good practice for new builds (ntsc32's boot MD5 still not
  logged by the user; the 5-bar signature itself distinguishes ntsc32
  from ntsc30's 4-bar set, so build identity is effectively established).
- **Batman WHITE-bar open item CLOSED**: the ntsc32 Batman capture
  (20261006_081738, MD5 3534de4c...) DOES show the white bar at
  x=363-365 (pixel probe: 240,240,240 columns; earlier full-bar scan
  caught it at threshold 0.3, the 0.5 scan at 365 only) - consistent
  with the ntsc31 selector computing HGR_MODE=1 for Batman
  (GR2=1, DHIRES=0, TEXT=0). The expert's §2 readout list simply omitted
  it. This is the proof that the ntsc31 selector mis-windowed Batman.
- **Marker polarity rule** [confirmed]: bars are drawn when their
  (possibly inverted) CONDITION holds (BLUE visible -> COL80=0,
  BLUE absent -> COL80=1, etc.) - handoff §5 rows decode correctly as
  written; an earlier review pass claiming §5 rows were inverted had
  the polarity backwards.
- **OSD "Pixel Clock, Double/Normal" (status[16]) does NOT control the
  core grid** [confirmed]: consumed only at Apple-II.sv ->
  virtual_keyboard_overlay (OSK coordinate mapping). The vga_controller
  2x sampling is an artifact-color computation aid (shift_reg at
  14 MHz + hcount[1:0] phase window), not a grid switch.
- **RUN_FILL_OK vs COL80-graphics open item - covered by existing
  gates**: machine side = `hgrc80` span scenario (TEXT=0 HIRES=1
  COL80=1 DHIRES=0: span first=7 last=566 w=560, EARLY=1);
  vga fill side = tb_dhgr_gray (DHGR gray seam fill with EARLY=1,
  PASS) - and the shipped Batman gray look is user-verified in the
  2026-10-01/02 captures built with exactly this fill path.
- **osd_alloc.py --free under-reports** [housekeeping]: skips
  headerless `OQR`-style lines and `D0`/`d0`-prefixed lines, so bits
  24/25/26/27 look free when RGB Palette / Write Protect own them.
  Cross-check `--find` against `grep -oE "status\[[0-9]"` in the RTL
  before allocating. (Note added to workspace AGENTS.md.)

## 3d. ntsc33 hardware results (2026-10-06, 10:44/10:45 captures) and ntsc34 color fix

ntsc33 = staged tree (final selector + DHIRES root fix), captured:
- **SC RGB**: RED/GREEN/BLUE/MAGENTA present (DHIRES=0 - root fix works),
  credits line x 0..558 (right edge FIXED, no left sliver), frame W=559.
  Colors systematically rotated vs the accepted ntsc27-era palette
  (orange CRITICAL title -> green; blue water -> purple).
- **SC CTV**: geometry perfect (same 7-sample origin), colors rotated too.
- **SC RGB "breathing"**: user-reported; W=559 = HPS froze width from a
  real-machine first-line DE transient (sim of the HGR window settles at
  560/Δ0 - the window class is clean; the transient is machine/HPS-side).
- **Batman RGB**: RED/GREEN/MAGENTA present, correct colors, NO breathing
  -> HGR_MODE=0 (EARLY=COL80=1) -> X0 window = the correct class for its
  720-grid content. NOTE: magenta present = DHIRES_SW=0 -> Batman does NOT
  write $C034 (pure COL80-driven DHGR).
- The white marker bar was never actually observed in any capture
  (full-height-column scan: absent in Batman too; the earlier "white bar
  at 363-365" was bright content at threshold 0.3, only 103/192 rows).
  HGR_MODE=1 is proven by the window offset (-7 bar shift) + CTV origin 25,
  not by the bar.

**ntsc34 color fix (staged):** the grid change moved the 2x color-decode
phase by 7 samples = a 7-step slide of the 4-bit window = rot3 of the
palette index. `vga_controller.v`: `wire [3:0] color_win = HGR_MODE ?
shift_reg[5:2] : shift_reg[4:1];` (1-sample-delayed tap = rot1, restores
the pre-change phase for HGR content; all other modes keep [4:1] and are
byte-identical). No new registers; lint zero-new; early-window 16/16;
HPS-probe scenario 4 (HGR window): first_run=560 max_run=560 hcnt=560
(Δ0 class, clean).

Expected ntsc34 readout: SC RGB = ntsc27-era palette (orange title, blue
water) + fixed right edge; Batman byte-identical to ntsc33 (HGR_MODE=0
keeps [4:1]). If SC colors come out still shifted, the residue is rot3
not rot1 -> extend shift_reg 6->7 bits and use tap [7:4] (one-line
follow-up).

## 3e. Color-tap experiments (ntsc34/35) - dead end, reverted

ntsc34 HW result (2026-10-06 11:37): SC RGB colors changed (violet->orange
on the CRITICAL line) but NOT to the ntsc27-era palette; user: "red and
blue inverted"; breathing still present; CTV unchanged (its decode is in
apple_composite - the vga tap never touched it). SITUATION line identical
B/C (the 18px red/green hits in both are the marker bars, not content).

Phase bookkeeping (display pixel P at hcount D, tap [a:b] reads stream
D-a..D-b): early grid (A, accepted): window = P+3,P+4 (bits 7..10 after
P). Normal grid [4:1] (B): P,P-1. [5:2] (C): P-1..P+1. [11:8]: P-2..P-4.
A's window reads FUTURE bits relative to the displayed pixel in the normal
grid - they have not shifted into the register yet at display time. NO
tap, no register size, can restore the ntsc27-era palette on the normal
grid. Both ntsc34/35 tap experiments REVERTED (color path byte-identical
to HEAD; 6-bit shift_reg restored).

## 3f. Plan (e) - quirk-state window (staged, sim-verified)

The old palette REQUIRES the early machine grid (SC's DHIRES=1 quirk).
So: (1) DHIRES_SW root fix REVERTED (DHIRES_MODE = AN[3] = ss[7] again;
$C05x write path, savestate bit, and all non-SC behavior identical to
HEAD); (2) new select HGR80_MODE = GR2 & ~TEXT & ~COL80 & DHIRES (the
"HGR art loaded on the 720 grid" state - SC's quirk signature, mutually
exclusive with HGR_MODE); (3) HGR80 window raw [7..566] (i [32..591])
displays the early-grid content (raw 7..566) at frame 0..559 = full
width, right edge fixed, WITH the early-grid color phase (same stream,
same hcount phase, same decode as ntsc27 era - only the displayed sample
range differs); (4) third CTV tap idx 3 (origin 7) aligns CTV with RGB
(pipe stage 3 exists; formula limit was the only constraint).

Effects: SC = old palette + fixed right edge (RGB+CTV). Pure HGR keeps
[0..559] + new palette (unchanged from ntsc33). Batman/T80/text = X0
(unchanged, Batman HW-verified). Real-IIe $C034 DHGR goes back to
speaker-only (pre-ntsc33 behavior) - the documented trade for the
accepted look.

Gates (all 2026-10-06): hps_probe sc5 ([7..566]): first_run=560
max_run=560 vc hcnt=560 (D0 class, same as proven HGR window), stable
fr19-22. early-window 16/16 PASS. geom-span: sc scenario HGR80=1,
hgrc80/dhgr HGR80=0, hgr HGRMODE=1 (classification correct). line-timing
MODE 0/2/3/4: CORE STABLE / LINE TIMING UNSTABLE (mode-independent
baseline, unchanged). lint: only the 3 known MODLESSING. eol_guard clean.

Expected ntsc35 readout (SC RGB): markers RED+GREEN+BLUE present,
MAGENTA+WHITE absent (DHIRES=1 back = ntsc32 signature), credits line
~x0..559, colors = ntsc27-era (orange CRITICAL, blue water). CTV: same
geometry, aligned to RGB origin 7 (5px left of the other modes' CTV -
same kind of per-mode origin the user already accepts on RGB).
Breathing: NOT addressed by design (sim D0 class) - if it persists on HW
with two time-separated captures byte-different, it is HPS-side (V1).
If SC colors are the accepted ones but geometry is off, the window origin
is off by a small constant - measure the credits line and shift [7..566]
by the same amount.

## 4. HPS constraints (hardware-proven, must not be violated)

- `video_calc` (sys/hps_io.sv L854, module `video_calc`) reports frame width from the FIRST
  content line's DE count only. First-line width must equal steady width
  (Δ0) or differ by the tolerated Δ7 (X0: 554 vs 560, ridden glitch-free
  every build). A 720-class wrap window (Δ19) destabilized the HPS
  (static/glitch) — do not re-introduce.
- Non-wrapping Δ0 windows are the only safe class: X0 `[18..577]` (all
  modes, shipped) and `[25..584]` (HGR, the real-machine window; the
  ntsc25 class that ran stably on HGR on hardware).
- Mode-window switches happen per line in simulation TBs, but on
  hardware they occur at mode changes (vsync) — HPS re-locks per frame;
  this class of transient shipped fine in ntsc25.
- Never synthesize a 2-run DE line.
- HPS C++ (`Main_MiSTer/video.cpp`) is walled off — fixes must be
  core-side. (Firmware review = parked item V1.)

## 5. Decision tree (after ntsc32 capture)

Capture Situation Critical RGB; read bars (x≈291/311/331/351/371 in the
560-wide capture — positions drift ~-34 vs nominal; read by color):

- **BLUE present, MAGENTA present** (both switches low): excluded by the
  ntsc30 evidence — the ntsc30 ~EARLY bar was ABSENT (EARLY=1); both-low
  would give EARLY = 0 | (GR2 & 0) = 0, contradiction. (A *dead* DHIRES
  net would be constant 0 after reset, i.e. bar PRESENT — still
  contradicted.) See §5b for the load-fidelity gate on all readouts.
- **BLUE absent, MAGENTA present** → COL80=1, DHIRES=0: ntsc31 selector
  is CORRECT; the "still inert" ntsc31 captures must have been boards not
  running ntsc31 (load-path fluke). Re-flash ntsc31 (or ntsc32), verify
  WHITE appears + 7-px shift; ship.
- **BLUE present, MAGENTA absent** → DHIRES=1, COL80=0: the hard case.
  See §6.
- **Both absent** → both switches set: hard case, §6.

## 6. The hard case (DHIRES=1 in an HGR game) — design options

The flag signature (GR2=1, TEXT=0, DHIRES=1, [COL80=1]) is identical for
"HGR art with a port-quirk switch left set" (content 560 wide) and real
DHGR (content 720 wide on the early grid). Options, with risks:

- **A. Per-frame content-span detector**: measure first/last active
  video sample of a sampled line, latch at vsync, select 560-class vs
  80-col-class window per frame. Proves correct for all cases. Risk:
  new logic, first-line/HPS interaction (latch changes only per frame —
  probably OK, but unproven), sampling must not alias short content.
- **B. Ship the flag-based selector as-is** (ntsc31): games that leave
  DHIRES set keep the clip (Situation Critical does); everything else is
  fixed. Zero risk; the test game stays un-fixed.
- **C. Treat "GR2 & ~TEXT" as HGR (drop the DHIRES exclusion)**: fixes
  the game, but real DHGR (Batman) would get the 560 window and lose its
  right 160 samples. NOT acceptable without a DHGR-distinguishing signal.
- **D. Deep-dive the game's actual writes** (CPU trace markers, or
  decode which address sets soft_switches[7] in this core and whether
  that mapping itself is a port bug worth fixing at the source — i.e.
  make $C030/$C034 (real DHIRES) drive DHIRES_MODE and re-map the
  $C05x group): a core-correctness fix, bigger scope, needs the user.

## 7. Environment / process facts

- User compiles in Quartus 17.0.2 (`quartus_sh --flow compile Apple-II`
  from `Apple-II_MiSTer/`); assistant has no Quartus access. ~20 min
  per build. Board loads the rbf at power-on ONLY — full power cycle
  required per flash; verify with rbf MD5/size.
- rbf fingerprints: ntsc27 `0c82d635...` 4,225,212 B; ntsc30
  `52416d7a...` 4,233,068 B; ntsc31 `6a063395...` 4,257,992 B.
  ntsc32 = rebuild after the staged tree.
- Capture baseline (ntsc27/30/31 image of this screen, MD5
  `46829806...`/`0f833653...`): credits line x 7..559, sliver left,
  "e" clipped. Fixed geometry would be x 0..552 + white bar.
- Verilator 5.050 (ucrt64), MSYS2; `sh tools/run_*.sh` wrappers;
  `bash eol_guard.sh` from inside `Apple-II_MiSTer` (NOT the workspace
  root — the root is not a git repo and the guard silently checks
  nothing there). The edit tool normalizes files to CRLF — re-strip with
  `tr -d '\r'` and re-run the guard after edits.
- Do not commit without the user's ask. Parked: 80-col right-edge
  recovery, V1 (HPS firmware), H-A (border classification).

## 8. Immediate next step

User compiles the staged tree (ntsc32), flashes, power-cycles, loads
Situation Critical, captures RGB. Read the 5 bars per §5. Then per the
decision tree: ship (simple case) or choose §6 option (hard case —
delegate to expert with this file).

---

## 7. Resolution (2026-10-07)

The dedicated-window line (ntsc28-ntsc36) is RETIRED. Working tree restored
byte-exact to the committed ntsc27 reference (all-X0 window, unconditional CTV
-8 tap, no markers). The full dedicated-window diff is preserved at
`docs/video/ntsc28-36_dedicated_window_line.patch` (675 lines, recoverable).

HW verification of the restored build (capture 20261007_010250, Situation
Critical RGB): **MD5-identical to the accepted ntsc27-era reference capture
(20261005_091206)** — W=560, content x5..559, khaki palette. Colors OK,
markers gone (user-confirmed).

### Why the dedicated-window line failed (evidence chain)

1. The HPS frame builder re-anchors the frame (width + origin) per window
   class; a fixed machine-offset model (x = i - C) does not hold across
   classes. Measured: X0 class -> W=560, content x5; HGR [25..584] -> W=559,
   x0; HGR80 [32..591] -> W=552, x0. Only the X0 class reproduces the
   accepted frame geometry.
2. The "delta-7 HPS tolerance" model was a 3-point fit and was discarded
   (external expert objection: the outlier frame showed delta 32, not 8).
3. Color phase is NOT (window i-origin) mod 4 as modeled. Data: i-origin
   18 (X0) = khaki (accepted); 25 (HGR) = purple; 25+1 tap = orange; 32
   (HGR80) = blue. i-origin 18 and 26 share a mod-4 class but gave different
   colors (khaki vs orange) -> the mod-4 rule is falsified; the decode phase
   depends on the machine grid (early vs normal) as well as the window
   origin. No dedicated window was measured to reproduce the accepted
   khaki palette.
4. Breathing (HPS retime hunting, RGB-only) was not fixed by any dedicated
   window (ntsc33/34/35 all breathed). Its mechanism remains an HPS-firmware
   question (V1, parked).

### Owner's target state (stated 2026-10-07)

The user's "perfect before" alignment is the ntsc33-era look, NOT the ntsc27
era: RGB content at x0 with the full right edge visible (ntsc33 RGB: W=559,
x0..558) AND CTV content at x0 (ntsc33 CTV: W=560, x0..559; the current
reverted CTV sits at x6, 6 samples right of it), combined with the ntsc27-era
khaki colors and no breathing. Achieving that combination is the open problem:
no window class has been measured to give (x0 alignment + full right edge +
khaki palette + HPS-stable). Any next attempt must be designed against the
measured window-class table above, not against the fixed-offset or mod-4
models.
