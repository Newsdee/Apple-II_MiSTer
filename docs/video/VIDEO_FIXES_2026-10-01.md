# Video fixes on `video-fixes-cb24855` (2026-10-01)

Worktree: `E:\MiSTer\Apple-II_FPGAdev\Apple-II_MiSTer`, branch `video-fixes-cb24855`,
HEAD `cb24855` "Mouse fixes and minor upgrades" (on top of the `92e89ab` v5a feature base).

> Naming note (2026-10-01, same session): the old `v5`/`v5a` identifiers were
> renamed to `comp`/`composite` throughout the code (the legacy decoder is
> gone, so the generation label no longer means anything). In particular
> `HSHIFT_V5` -> `HSHIFT_COMP`, `V5_AXIS`/`V5_Q_NEG` -> `COMP_AXIS`/`COMP_Q_NEG`,
> `v5_hue_st`/`v5_bright_st`/`v5_sat_st`/`v5_contrast_st` -> `comp_*_st`,
> and the decoder instance `u_dec_v5a` -> `u_dec`. The `tb_v5_regress.sv`
> harness was already deleted from the tree; its name is now referenced as
> `tb_comp_regress` where it still appears. This note explains any `v5*` text
> below, which describes the state as it existed before the rename.

## CORRECTION & HARDWARE RESULTS (2026-10-02)

**The wobble root-cause theory in this document (below) is DISPROVEN by
hardware.** The user's last verified-good build `ntsc03` (RBF 2026-09-30
12:06) *contained* the `EARLY_VIDEO` per-line window, and the RGB wobble only
appeared in the builds AFTER this document's fix (contiguous `!VBL &&
hcount<=559` window, `HSHIFT_COMP=15`, D=26; ntsc04 onward). The "per-line DE
geometry makes the HPS re-measure oscillate" explanation was never confirmed
by hardware and is inconsistent with the ntsc03 result.

**Action taken (2026-10-02):** the `ntsc03`-era `EARLY_VIDEO` design was
restored verbatim in the current tree (the exact expression from the
2026-09-30 `video_fixes_on_a9498bb.patch`):

- `vga_controller.v`: `raw_active <= (HBL && EARLY_VIDEO && (hblank_cnt >=
  345)) || (!HBL && (EARLY_VIDEO ? (hcount < 553) : (hcount < 560)));` plus
  the new `hblank_cnt` counter (last 7 samples of the 352-sample HBL span).
- `apple2.v`: `assign EARLY_VIDEO = COL80 & ~(GR2 & DHIRES_MODE);` wired
  `apple2 -> apple2_top -> video_pipeline -> vga_controller`.
- The fresh-VBL experiment (`VBL_NOW`/`VBL_FRESH`) was removed (the DE gate
  is HBL-gated, so it is not needed); `timing_generator.v` is back to
  byte-identical HEAD. Composite path untouched by `EARLY_VIDEO`.
- `HSHIFT_COMP` re-tuned 8 -> 15 (tb_hoffset-measured 0 px for the restored
  non-early DE phase 24..582).

**Simulation (tb_machine_line_timing, real T80 run this round):** DE is
line-stable on all 262 lines in both modes - T40/HGR 559 samples (hcount
24..582), T80 560 samples (hcount 16..22 + 24..576; the 7-sample HBL tail
wraps through the ~24-cycle TAD chain with a 1-sample wrap hole at hcount
23 - part of the restored, user-verified design). `LINE TIMING: STABLE` in
both modes; 0 anomalous lines. (Note: all earlier "T80" runs of this TB were
actually T40 - the script takes the mode as a positional arg, and `+MODE=1`
passed as a literal was silently ignored.) `tb_hoffset` at HSHIFT_COMP=15:
`COMP EDGE ALIGNMENT: PASS`, 0 px, decoded==visible (11/11). MONO BLEND FAIL
remains the known pre-existing separate issue.

**Hardware (fresh build, 2026-10-02, user-confirmed):** RGB breathing/
wobble GONE. Still to confirm on hardware: 80-column "Greg George" fully
visible (right edge) with no 1-character left shift; RGB vs Color TV left-
edge alignment; no new right-edge clipping or seam regression.

---

## Reported regressions (after the earlier right-edge/seam WIP)

1. **RGB monitor wobble** — the image "slightly stretches every ~1 s".
2. **Missing right-edge pixels** on both the RGB monitor and the Color TV output.

## Root causes (measured, not inferred)

### RGB wobble + RGB right edge — `vga_controller.v` `raw_active` window

The attempted fix made the DE (active) window *line-dependent*:
`EARLY_VIDEO ? (hcount < 560) : (0..552 + 905..911)`, where
`EARLY_VIDEO = COL80 & ~(GR2 & DHIRES_MODE)` (driven out of `apple2.v`).

Two problems:

- **Per-line DE geometry inconsistency** → the HPS input re-measurement
  oscillates between the two DE patterns (~1 Hz horizontal wobble). No 1 Hz
  state exists inside the 5 modified RTL files (checked `machine_ce`,
  seam_cleanup, comb line buffer, `timing_active_delay`); the HPS
  re-measurement against a varying per-line pattern is the only consistent
  explanation. (Hardware verification pending.)
- **The wrapped pattern clips the right edge in every mode.** With the
  measured 11-sample vga pipeline delay (tb_align_probe native step: input
  edge hcnt 896 → output step hcnt 907) and the raw content extents
  (tb_machine_geom: HGR 14..549, T40 15..556, T80 7..557, DHGR 6..553):
  - wrapped window (0..552 + 905..911) clips HGR 8, T40 ~15, T80 ~27,
    DHGR ~12 raw samples, and shows an HBL-tail stripe artifact;
  - `EARLY_VIDEO` is also simply *wrong for DHGR* (content starts at hcnt 6,
    same as T80, but `COL80 = 0` there) — so DHGR lines kept the wrapped
    window and were clipped too.

### Color TV right edge — v5a sync pipe misalignment

`composite_decoder.sv` takes the decoded HS/HBL out `LAT = 7 + ALIGN_DLY = 10`
stages deep; `video_pipeline.sv` adds `HSHIFT_V5` (+7 when smoothing is on).
The **measured content delay** (tb_hoffset bar-centroid, preset 0, smoothing
off, 2026-10-01): **L ≈ 13 samples** (bar5 decoded center 10 vs input center
909; native ≈ 10; the composite luma lags native by the measured 2-3 sample
`off`). With the original `HSHIFT_V5 = 5` (D = 15) the right edge left ~2
samples blank; with D = 9 (first retune attempt against a bad 8.25-sample
ramp-onset estimate from tb_align_probe) it **clipped 5 samples**
(`FINAL SOURCE SAMPLES: decoded=11 visible=6`, V5A EDGE ALIGNMENT FAIL).
Fix: `HSHIFT_V5 = 4` → **D = 14 ≈ L + 1** (1-sample safety margin).
(An earlier align-probe ramp-onset estimate of 8.25 was wrong — the clean
bar-centroid measurement is authoritative.)

Also verified while in there:

- `FRONT_PORCH = 132` (the WIP's revert from 124) is **correct**: with 124 the
  DE tail decodes the front porch as a purple right-edge seam. Kept.
- B&W luma bypass (`y_lp <= color_line ? y_sum[16:1] : c16_d2`): the leading
  edge of the color path is 3 regs from `c16` (`yc`→`yc_d`→`y_lp`), the B&W
  path 2 → B&W leads by 1 sample (0.5 px). Negligible; not changed.
- v5a v1 re-anchor at `hpos==911` is a no-op in steady state (912-sample line);
  `machine_ce` is non-periodic; neither is the wobble source.

## Fixes applied (this session)

1. **`rtl/video/vga_controller.v`** — single contiguous window on every line:
   `raw_active <= !VBL && (hcount <= 11'd559);` (a9498bb behavior).
   Identical DE geometry on every line → no HPS re-measure oscillation;
   content fits in all modes (right-edge clips: HGR ~0, T40 ~8, T80 ~9,
   DHGR ~5 samples — and the clipped T40/T80 tail is cell black padding).
   Strictly less clipping than the wrapped window in every mode.
2. **`rtl/apple2.v`, `rtl/apple2_top.v`** — removed the `EARLY_VIDEO` output,
   net and connections (both now back at their `cb24855` content).
3. **`rtl/video/video_pipeline.sv`** — removed the `EARLY_VIDEO` port/
   connection; **`HSHIFT_V5` 5 → 4** so total sync delay
   `D = LAT(10) + 4 = 14 ≈ L(13)` (1-sample safety margin at the right
   edge). (The WIP `color_line_k` color-killer and the luma-scaled mono
   phosphor path are preserved unchanged.)
4. **`rtl/video/composite_decoder.sv`** — `LAT = 8 + ALIGN_DLY` (11);
   `FRONT_PORCH = 132` and the B&W bypass are preserved; AGC taps
   `hb_p[LAT-2]`/`hb_p[LAT-6]` = `hb_p[9]`/`hb_p[5]` (one stage later than
   the original LAT=10 — tb_v5_regress must re-confirm phase/hue).

**Calibration history (tb_hoffset, preset 0):** D=9 → 5 right-edge samples
clipped (FAIL); D=14 → edge filled but the gate still FAILed: its bars must
sit at the *same window-relative position as native* (`(cfX-ff)==(caX-fa)`),
and the composite content sat 12 samples right of native in-window. The
native window edge lags native pixels by ~14.5 (window fall 377 vs pixel
delay ~10.5), and the composite luma lags native by ~3 → **D = 26 = LAT 11
+ HSHIFT_V5 15** puts both modes' content at the same display position
(pixel-for-pixel: same left black region, same ~13-14-sample right margin
as the native a9498bb-era look). `hshift_idx` widened 4→5 bits (15+7=22 ≤
31); `HSHIFT_PIPE` = 25. The +7 `HSHIFT_SMOOTH` stays self-consistent for
the smear presets (it tracks the smoothing filter's own delay).

Net effect on `git diff HEAD` (cb24855): `composite_decoder.sv` ~17+/3-,
`vga_controller.v` 10+/2-, `video_pipeline.sv` ~29+/10-; `apple2.v` and
`apple2_top.v` are back at HEAD content (the `EARLY_VIDEO` round-trip
netted to zero).

## Validated this session

- `verilator_bin --lint-only -sv -Wall -Wno-fatal --top tb_hoffset` on the
  video module set: **PASS**, and an A/B lint (pre-fix WIP state vs post-fix)
  shows the unused-signal set is **identical** → the fix adds **no new
  warnings**. (The +3 UNUSEDSIGNAL vs plain HEAD are from the pre-existing
  uncommitted WIP, not this fix.)
- `git diff --check` clean; `eol_guard.sh`: **no CR-count drift** (all five
  files are LF-only at HEAD and stay LF).
- `EARLY_VIDEO` fully removed: zero functional references remain (one comment
  in vga_controller.v mentions it by name).
- `tools/tb_hoffset.sv` is port-compatible with the new `video_pipeline`
  (it never connected `EARLY_VIDEO`; `comp_hfix` is inert — "correction is
  always active").

## tb_hoffset runs (2026-10-01)

- Run 1 (D=9): V5A EDGE ALIGNMENT **FAIL** — `decoded=11 visible=6` (5
  right-edge samples clipped) → measured L ≈ 13.
- Run 2 (D=14): edge filled (`decoded=11 visible=11`) but gate still
  **FAIL** — in-window bar positions 12 samples right of native
  (197 vs 185 etc.). The gate requires exact window-relative equality with
  native → drove the D=26 retune. Re-run pending (expect PASS).
- COMP_HFIX TIMING COMPATIBILITY: PASS; B-C offset 0 (hfix inert, as
  intended); composite content 2-3 samples right of native (luma lag —
  absorbed by the window at D=26).
- MONO BLEND **FAIL** (secondary, not the reported regression): in mono modes
  the B&W bypass (`y_lp = c16_d2`) skips AGC/level normalization, so decoded
  "black" regions land at ~30 gray instead of the K target → luma-scaled
  phosphor produces intermediate greens/whites. Needs a separate pass
  (normalize the bypass level or apply the clamp to it) once the edge
  alignment is green.

- **AV Phase-2 block was active earlier (2026-10-01 00:50), lifted by the
  01:15 run** (tb_hoffset built and ran via `hoffset_build_run.bat`). Per
  AGENTS.md it flaps — if a rebuild later dies at the probe, wait and retry.
- Pending, in order (D=26 state):
  1. Re-run `hoffset_build_run.bat` — expect **V5A EDGE ALIGNMENT PASS**
     (bars 2-4 window-relative == native, `decoded==visible`).
  2. Investigate the MONO BLEND FAIL (B&W bypass level, see above).
  3. `tb_v5_regress` (phase/hue/AGC regression — AGC taps moved to
     `hb_p[9]`/`hb_p[5]`; DE window now 11 samples right of the
     hardware-tuned D=15).
  4. `tb_machine_geom` (window/content fit re-check).
  5. Full Verilator build + `run_verilator.bat --smoke-test` (also verifies
     the `apple2.v`/`apple2_top.v` port removal in context).
  6. Quartus map (user-run): `quartus_map Apple-II` — confirm no new warnings
     and resource delta (HSHIFT_PIPE 15→25 stages; LAT pipe +1).
  7. **Hardware**: (a) RGB wobble gone, (b) RGB right edge complete,
     (c) Color TV right edge complete (all presets, especially Eyeballed),
     (d) no purple seam, (e) mono (green/amber/B&W) right edge,
     (f) RGB vs Color TV same picture position (per-mode shift should be
     gone).

## Known residual

- T40/T80 rightmost ~8-9 raw samples fall outside the 560-sample window
  because machine content (551-557 samples wide) + the 11-sample vga
  pipeline exceeds 560. This matches the a9498bb-era RGB look, is strictly
  better than both the cb24855 wrapped window and the WIP, and the clipped
  tail is usually cell black padding. A full fix would require shortening
  the vga pixel pipeline (risky — seam/comb timing depends on stage counts)
  and is a separate project.
- v5a smear presets (Eyeballed/Muted) assume `HSHIFT_SMOOTH = 7` matches the
  actual smoothing-filter delay; unverified in simulation (TB currently runs
  preset 0).
