# HANDOFF — Color TV 80-col text offset (simulate in Verilator)

> **RESOLVED 2026-10-03 (ntsc25, `a25b06f`):** root cause = the 8-sample
> cross-path origin difference (composite origin ~26 vs RGB X0 origin 18,
> in every mode — measured from the user's four full-screen captures, box-
> edge feature pairs). Fixed with a composite capture tap −8 for the
> 80-col-grid class (hshift 14 → 6, `video_pipeline.sv`); 80-col is now
> perfectly aligned RGB↔Color TV (hardware-verified). The remainder of this
> file is a pre-fix snapshot, retained for reference. See
> `docs/video/EARLY_VIDEO_DISSECTION.md` §7/§9.

**Date:** 2026-10-03 · **Project:** `Apple-II_MiSTer` (main worktree `E:\MiSTer\Apple-II_FPGAdev\Apple-II_MiSTer`, branch `video-fixes-cb24855`)
**Read first:** repo-root `AGENTS.md` (operating guide, EOL discipline, Verilator environment facts) and this file.

## 1. One-paragraph context

The core's composite ("Color TV") path (raw RGB → NTSC encode → decode → mux in
`rtl/video/video_pipeline.sv`) was re-tuned in commit `4b90480` (composite knob
reorg, decoder geometry fixes, color-killer gate, Lo-Res Text B&W) and is
**hardware-verified good for graphics modes** (HGR/DHGR/T40/80-col stable on the
RGB monitor; DHGR Batman and HGR Situation Critical both correct). One issue
remains, observed by the user on Color TV: **80-col text is shifted one character
to the left** (the user calls it "one letter shift to the left"). It was parked
to finish a separate hardware bisection (HGR frame-capture fault, F-A/F-B —
status in `tools/bisect/README.md`). This task is the parked item: **reproduce
and characterize the 80-col composite offset in Verilator, find the mechanism,
and propose a fix.** No hardware needed until a fix candidate exists.

## 2. What is known (verified facts)

- `HSHIFT_COMP = 14` in `video_pipeline.sv` was tuned 2026-10-02 with
  `tools/tb_hoffset.sv` (bar-ruler test): the comment says "measured: window-
  relative bar centers native vs composite, 2026-10-02, tb_hoffset" — i.e.
  **bar patterns are centered**, but the user sees 80-col *text* off by
  ~1 character (~9 px ≈ 18-20 machine samples at the 912-sample line grid).
  So either (a) the offset is content-dependent (composite line-lock slips on
  text content) or (b) the bar ruler grid and the 80-col character grid have
  different phase and "centered bars" ≠ "centered characters".
- The composite path consumes **raw VIDEO + machine timing** (HBL/VBL/DE/COLR),
  i.e. the stream *before* the vga_controller DE window; but the 80-col raw
  stream and the 72-col stream have different DE/hblank structure, which the
  encoder (`apple_composite.sv`) and decoder (`composite_decoder.sv`) react to.
- Decoder geometry: `FRONT_PORCH=132` (was 124 — purple right-edge seam fix),
  `LAT=11` (was 10), latency-matched B&W bypass `c16_d2`. These were tuned for
  graphics; text mode may have never been re-checked.
- 1 character of 80-col = 9 character pixels; on the 912-sample machine line
  that is ~18-20 samples (verify the exact 80-col character-cell sample width in
  `rtl/apple2.v` 80-col logic rather than assuming).

## 3. Where to work

- **Do NOT touch the staged state in the main tree.** The main worktree has an
  in-flight, uncommitted X0A bisect state (4 modified files: `rtl/apple2.v`,
  `rtl/apple2_top.v`, `rtl/video/vga_controller.v`, `rtl/video/video_pipeline.sv`)
  that the user is about to build/test in hardware. A different agent session is
  running that track.
- **Create your own worktree from the committed state:**
  ```bash
  cd E:/MiSTer/Apple-II_FPGAdev/Apple-II_MiSTer
  git worktree add ../Apple-II_MiSTer_hoffset 4b90480
  ```
  The F-A variants (if you suspect the EARLY window interacts with composite
  80-col behavior) are preserved in `tools/bisect/` (`apple2_fa.v`,
  `vga_fa_windowonly.v`, `apple2_top_fa_lrt.v`, `video_pipeline_fa_lrt.sv`) —
  copy them in if needed for an A/B sim.

## 4. Existing infrastructure

- **`tools/tb_hoffset.sv`** — the offset-measurement TB. It drives video_pipeline
  with a 912-cycle line (352 HBL + 560 active) containing four narrow bars of
  known width at known hcnt positions (a ruler), captures the native RGB line
  and the composite-decoded line, and computes per-bar centroid offsets
  (`off > 0` → composite sits right → timing delay must grow). Extend it with
  an **80-col text pattern** (see plan) rather than writing a new TB.
- **`run_hoffset_msys.sh`** (worktree root) — MSYS build+run wrapper with AV probe:
  ```bash
  cd E:/MiSTer/Apple-II_FPGAdev/Apple-II_MiSTer_hoffset
  sh run_hoffset_msys.sh          # MSYS2 shell; builds tools/obj_dir_tb_hoffset, runs
  ```
  It builds: `tb_hoffset.sv rtl/video/video_pipeline.sv rtl/video/apple_composite.sv
  rtl/video/composite_decoder.sv rtl/video/vga_controller.v` — all present in the
  worktree. The last stored log was a failed invocation (batch/MSYS mix-up);
  the script itself is the known-good path.
- `tools/tb_comp_regress.sv` (if present in the worktree) — composite regression
  gate, run after any video_pipeline/decoder change.
- `tools/tb_machine_line_timing.sv` — full-machine line-timing histogram harness
  (DE/VBL per line class) if you need machine-level DE geometry numbers.
- Full machine sim: `E:\MiSTer\Apple-II_FPGAdev\Apple-II-Verilog_MiSTer\verilator\`
  (`build_verilator.bat` / `run_verilator.bat --smoke-test`) — only if you need
  real 80-col content from the actual core; note its RTL mirror is separate and
  must be synchronized before use (byte-identical copies of the video files,
  per AGENTS.md "Shared and mirrored RTL").

## 5. Suggested plan

1. **Baseline:** run `sh run_hoffset_msys.sh` on the worktree (4b90480 state).
   Expect bars ≈ centered (HSHIFT_COMP=14 tuning). Record the numbers.
2. **Reproduce with text:** add a stimulus mode to `tb_hoffset.sv` that drives
   an 80-col text line: character cells of the correct 80-col cell width (derive
   from `rtl/apple2.v` COL80 geometry — check how the 720-col/80-char line maps
   onto the 912-sample grid), e.g. alternating black/white cells with 1-cell
   period (worst case for any lock) plus a low-density variant. Measure
   native-vs-composite centroid offset per cell.
3. **Characterize:** is the offset (a) constant for text (fixed N samples) →
   grid-phase/calibration issue: check the exact sample positions of the 80-col
   character grid vs the bar ruler grid; the fix is a mode-conditional shift
   (e.g. HSHIFT_COMP ± N in COL80 mode — video_pipeline already sees `use_composite`;
   add a COL80/TEXT_MODE input if needed) or (b) content-dependent (lock slip)
   → the decoder's line-lock/hb tracking (`composite_decoder.sv`, `LAT`,
   `ALIGN_DLY`, `hb_p` area) reacts to text edge density; the fix is in the
   lock, not a shift.
4. **Fix candidate:** implement, re-run `tb_hoffset` (bars must stay centered!)
   and `tb_comp_regress`, keep the change minimal, lint-clean
   (`verilator_bin --lint-only`), `bash eol_guard.sh` from the workspace root
   after edits. Leave hardware verification to the user (state exactly which
   screen to check: 80-col text on Color TV).
5. Report: measured offsets (bars vs text, per content density), mechanism
   verdict, the fix diff, sim results, and the one hardware check needed.

## 6. Environment facts (from AGENTS.md — do not rediscover)

- MSYS2 UCRT64: `C:\msys64\ucrt64\bin` (verilator_bin 5.050, g++, mingw32-make),
  `VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator`.
- Build dirs on the **E: drive** (e.g. `tools/obj_dir_*`), never MSYS `/tmp`
  (maps to a user-temp dir where the host AV kills freshly linked PEs).
- The make recipe shell must find `sh` (make shim: copy `mingw32-make.exe` to
  `make.exe` in a shim dir on PATH, see `run_hoffset_msys.sh`).
- If a freshly linked exe dies at creation (exit 127 / 0xC0000061, zero
  output) while `g++ -c` probes also fail: AV block — stop, chain
  `rm && make && run` in one command, or retry later; the block flaps.
- Verilator 5.050 on this host: `--binary --timing` for pure self-driving TBs
  (not `--exe`); the 2-arg `$test$plusargs` form is rejected — use `` `ifdef ``.
- EOL discipline: `bash eol_guard.sh` (workspace root) after any edit; preserve
  mixed line endings; never `Set-Content`.
- Do not commit unless asked; do not touch `Apple-II.qsf` (Quartus rewrites it);
  the user does Quartus compiles themselves.

## 7. Parking-lot context (for reference, not this task)

- `tools/bisect/README.md` — full HGR/DHGR bisection history (S0/X0/X0A/S2a),
  feature inventory F-A..F-F, PARKED section (this issue is listed there).
- F-A (EARLY_VIDEO per-mode DE window) / F-B (seam-fill guards) resolution is
  pending in a hardware build on the main tree — if it lands *before* your
  fix, re-base your worktree to the new commit.
