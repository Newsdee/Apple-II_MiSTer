# Issue B - TB results: replace-in-place mount swallowed by disk_mount latch

**Status: FIXED + HARDWARE-VERIFIED 2026-12-19 (remount-edge sequencer in Apple-II.sv, commit 5126c52; tb_woz_mount +define+MOUNT_FIX: all five events re-parse, E2 0->1; owner board test on Apple-II_wozmore02_20261219.rbf: replace-in-place swap works in Where in the World is Carmen Sandiego - the game from issue #52's side-B comment)**
Companion to `BUG_REPORT_2026-12-17_DISK_WRITE_AND_SWAP.md` (issue B).
Harness: `Apple-II_MiSTer/.validation-tmp/wozmount/tb_woz_mount.sv` (res_final.log).

## Method

Verilator --binary TB chaining the REAL chain:
- hps-style raw `img_mounted` 1-cycle pulse + `img_size` bus
- `Apple-II.sv:991-998` latch logic **verbatim replica** (the file's 3-line
  always block; the TB tests the INTERACTION of the two files)
- REAL `disk_ii_woz` + REAL `woz_floppy_controller` (IS_35_INCH=0 path)
- hps_io-faithful SD host stub serving a minimal valid WOZ1 blob
  (hdr + INFO(ver=1,type=5.25) + TMAP + TRKS; parse completes to IDLE - the
  module's own `WOZ_CTRL: Parsed ... entering IDLE` confirms)

Metric: rising edges into controller `state==S_DETECT` (hierarchical tap),
i.e. "did the core start a fresh header parse?" - a remount is only real if
S_DETECT runs.

## Results

| Event | HPS sequence | S_DETECT entries | Parsed lines | Matches reporter? |
|---|---|---|---|---|
| E1 | mount (fresh slot) | 1 | yes | boots fine ✓ |
| E2 | **replace-in-place** (pulse, new size, no unmount) | **0** | none | **"disk change not acknowledged" ✓ REPRODUCED** |
| E3 | eject (size 0) + mount | 1 | yes | "remove before inserting works" ✓ |
| E4 | DD_RESET while mounted | 1 | yes | "machine reset works" ✓ |
| E5 | counterfactual: unmount-then-mount on replace | 1 | yes | host-side workaround would also fix |

## Root cause (exact)

`Apple-II.sv:991-994` latches the level: `if (img_mounted[x]) disk_mount[x] <=
img_size != 0;`. On replace-in-place `img_size != 0` is already true, so
`disk_mount` **never falls and never rises again** - the pulse is
information-free to downstream logic.

Meanwhile `disk_ii_woz` (its remount_pending dance, ~:200-233) IS written to
handle a rising edge of the level *while already mounted* (`if (mount) ->
drop, remount_pending`) - and `woz_floppy_controller` reacts correctly to any
fall->rise (S_DETECT parse). Both consumers are starving for an edge the
latch structurally cannot deliver. The remount branch is **dead code for
replace-in-place** (it does fire for DD_RESET re-pulse, hence E4 passes).

Note the mismatch is even documented: the latch's own comment says WOZ
"takes IMG_MOUNTED as a LEVEL that stays high while the image is mounted" -
true, but a REPLACE on MiSTer is delivered as a second *pulse* on the same
already-high level.

## Proposed fix (for the follow-up change, NOT applied)

One candidate each (pick in review):

1. **Latch synthesizes the missing falling edge** (smallest diff, localized):
   in `Apple-II.sv`, when `img_mounted[x] && img_size != 0 && disk_mount[x]`
   is already 1, force `disk_mount[x]` low for one cycle then re-high on the
   next (a 1-clk glitch is fine - both consumers are edge-detectors clocked
   by the same clk_sys). Cleanest variant: make the latch a two-state
   sequencer rather than a level: on repeated non-zero-size pulse -> pulse a
   `disk_change` event.
2. **Pass the raw pulse as a separate `IMG_MOUNTED_EVT` input** to
   disk_ii_woz, which already has the remount_pending machinery - fold
   `img_mounted_raw` into its edge condition (`(!mounted_d && mounted_in) ||
   raw_pulse`). More plumbing, no glitch games.
3. (rejected) rely on host unmount-first (E5): MiSTer user_io contract does
   not promise it; core must react.

Test acceptance = re-run this TB: E2 must go 0->1 with the fix, E1/E3/E4/E5
unchanged. TB is committed-ready in `.validation-tmp/wozmount/` (add a
`--define FIX` variant when implementing).

## Side observations (carried to issue A)

- During E2's window the controller still issued sd_rd activity (14 edges):
  idle track-load retry loop for the head-rest track against the STALE parse
  - confirms software would keep seeing OLD disk contents after replace
  (not just "new disk ignored" - any reads hit the previous image's parse
  tables; if same-geometry images are swapped, stale FLUX/TRKS could even
  return wrong data silently, worth mentioning to users until fixed).
- Host stub observation for A: `sd_blk_cnt` is driven `6'd0` OUTSIDE
  S_READ_TRACK (`woz_floppy_controller.sv:422`) - write requests are thus
  always single-block. Whether S_SAVE_TRACK issues one sd_wr per block with
  correct lba stepping is the next thing the write TB must check (A2).
