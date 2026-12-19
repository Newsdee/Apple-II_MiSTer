# Issue A - TB results: core WOZ write-back verified OK; fault zone moves to host .dsk wrap

**Status: core FSM EXONERATED by roundtrip test; investigation re-pointed
at the host conversion path (user_io a2_woz) and image-type specifics.**
Companion: `BUG_REPORT_2026-12-17_DISK_WRITE_AND_SWAP.md`,
`ISSUE_B_TB_RESULTS_2026-12-17.md`. Harness: `tb_a_write.sv` (resw4.log).

## What the TB proves (REAL woz_floppy_controller, v1 blob, direct inst)

Sequence: mount valid WOZ1 blob -> parse -> motor-on + settle -> v1 track
load -> 3 bitstream writes (BRAM entry offsets 512/1024/6000 = data A5/5C/EE)
-> motor OFF (save trigger) -> unmount + remount -> reload -> readback.

Results (resw4.log):
```
after mount: woz_valid=1 state=IDLE
track loaded: ready=1 cur_trk=0
dirty0=1 after bit_we writes
after motor-off: state=IDLE dirty0=0 wr_blocks=14 wrcnt=14 lba seq=1,2..14
HOSTMEM @1032=A5 @1544=5C @6520=EE          <- bytes reached the IMAGE
readback after remount+reload: A5 5C EE     <- full roundtrip
```

Verified core-side contract details:
- Save lba = trks_base_block + entry*13 (+1 block when trks_byte_offset!=0) ✓
  matches the v1 arithmetic at woz_floppy_controller:1055-1063.
- sd_blk_cnt = 0 on every sd_wr request (single-block per hps contract,
  :422 comment "writes ... stay single-block") ✓, ack/stream handshake
  completes 14/14, dirty cleared, FSM returns to IDLE.
- No blk_cnt warnings (would have printed).

Caveats (not covered by this TB):
- v2/v3 bitstream TRKS-directory saves and FLUX-chunk saves untested here.
- img_readonly=1 behavior untested.
- Real hps_io ack latency/pipelining differs from stub (stub H_END gap=4).
- TB stub bug found on the way: dropping sd_buff_wr on the last byte of each
  block desynced the parser by one byte ('RKS' instead of 'TRKS'). Fixed by
  serving all 512 bytes with WR high + dedicated H_END cycle. If anyone
  reuses these stubs: watch that pattern.

## Consequence for the bug report

Issue A (writes fail, reads OK) on the reporter's build is therefore NOT
explained by the core save FSM on a well-formed WOZ. Ranking now:

A1' (UPGRADED to prime): **host-side .dsk->WOZ wrap / write-back routing.**
    Core writes land in whatever the host presents as the image. For .dsk
    mounts MiSTer wraps the file (user_io.cpp: user_io_a2_woz_enabled,
    iigs_woz_write_notify at :3537, a2_woz_fix_crc at :3975). If the wrap
    builds a synthetic WOZ whose TRKS layout/v1-vs-v2 fields do not round-trip
    back to the .dsk sectors on write-notify, core-side writes vanish
    silently - reads unaffected. NOTE: local Main_MiSTer checkout is the
    PRUNED clean_disk_order copy -> cannot audit the full wrap; needs the
    reporter's miosd version + testing against upstream user_io.cpp.
A2' : reporter image type matters (.dsk vs .woz) - MUST ASK (checklist item
    already in the bug report).
A3  : timing/motor-off flush ordering vs the formatter's immediate read-back
    (core flushes on motor-off/500ms timer/seek; DOS formatters verify
    within the same motor spin - covered by the pre-seek save branch, TB
    didn't exercise the 500ms timer path; low risk).
A4  : copy-protected/unusual geometries (v2 FLUX tracks): different save
    branch, untested by this TB.

## Next experiments (no code changes yet)

1. Ask reporter: exact rbf, miosd version, image types (.dsk/.woz), and test
   the SAME write flow on a real .WOZ image (if .woz writes WORK and .dsk
   fail -> A1' confirmed externally; if both fail -> A3/A4 or core corners).
2. Extend tb_a_write with v2-style blob (TRKS directory with explicit
   start/count + FLUX) to exercise the v2 save branch.
3. Cross-check with upstream MiSTer user_io.cpp a2_woz wrap geometry
   (needs a full, unpruned checkout).
4. Verilator full-machine run: `run_verilator.bat --floppy <scratch.dsk>`
   + scripted DOS INIT - this exercises the REAL integration path but note
   the Verilator harness has its own (non-hps) disk model, so it tests the
   core side again, not the host wrap.

## Issue B cross-reference

B1 (replace-in-place swallowed by disk_mount latch) is CONFIRMED separately;
note the interaction: B's stale-parse also means that after a silent disk
SWAP, writes from software would be flushed against the OLD image geometry
(cross-image corruption risk) - fix B first if touching this area.
