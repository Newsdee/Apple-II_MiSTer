# Bug report: disk writes fail (incl. format); disk change needs eject/reset

- **Date reported:** 2026-12-17 (end-user, via release-build feedback)
- **Status:** NEW - not yet reproduced, no code changes made
- **Severity:** high (write path unusable; workflow issue for disk swap)
- **Affected build:** UNKNOWN - must confirm with reporter (latest release vs
  a phasor test rbf). Note: `git log upstream/master..feature/phasor-ssi263 --
  rtl/woz/ Apple-II.sv floppy files` shows **no branch commits touching the
  floppy path**, so this is very likely a pre-existing issue in the WOZ
  controller lineage, not a phasor regression. Confirm before assuming.

## Verbatim report

> Yes, disk writes (starting from formatting a disk) yield disk errors.
> No issues on disk reads.
>
> There is another bit making testing a bit confusing, in that you can't
> simply switch disks in the Apple II core right now: you have to remove
> before inserting a disk, or reset the machine, for a disk change to be
> acknowledged.

## Issue A - writes fail, reads fine

Symptom shape: any write workload (format/INIT is the loudest case: full-track
writes + read-back verification) reports disk errors; reads are reliable.

### Current write path (verified by reading, 2026-12-17)

Active floppy stack = **WOZ controller** (no `floppy_track.sv`/`disk_ii.v` in
the live path - `Apple-II.sv:1010` "WOZ variant: no floppy_track instances"):

| Stage | File / lines | Notes |
|---|---|---|
| IWM write strobe | `rtl/woz/disk_ii_woz.sv` -> `bit_we/bit_data_in/bit_wr_addr` | feeds controller |
| Dirty marking + track BRAM | `rtl/woz/woz_floppy_controller.sv:158-182` | per-side dirty flags; BRAM port-B address mux (`bit_wr_addr` latched) - comment at :175 documents a known read-modify-write skew trap |
| Write-protect | `:349` `disk_write_protected = woz_valid && (info_wp != 0)`; INFO byte 2 parsed at `:1453-1455`; defaults `8'd0` at `:520/:607` | **.dsk images have no INFO chunk - what is `woz_valid` for them? If a .dsk is accepted as "WOZ-ish" with garbage metadata, WP could latch wrongly** |
| OSD/media protect | `IMG_READONLY` (`Apple-II.sv:653`, from `img_readonly` :228) | independent path; also `hdd_protect` at :954 (HDV, not floppy) |
| Flush/write-back | dirty_flush_timer `:320-323`; motor-off save (`save_is_flush` :172); `sd_wr/sd_lba/sd_ack` handshake `:29-38` | flush-on-verify comment at :321 implies prior read-after-write work |
| HPS channel routing | `Apple-II.sv:218-227` (`sd_lba[3]`, `sd_wr[2:0]`), :636-644: **drive0->ch0, drive1->ch2, HDV->ch1** | `sd_blk_cnt` output comment says "blocks-1 ... (track reads only)" - **write requests' block count handling needs audit** |

### Hypotheses (untested, ordered)

A1. **Non-WOZ image path**: `.dsk`/`.nib` mounts are handled by the WOZ
    controller's fallback (v1/raw) with metadata it never really parsed;
    `woz_valid`/`info_wp`/track-table defaults make writes target wrong image
    offsets or mark WP. Reporter most likely used plain `.dsk` images.
A2. **Write-back handshake**: `sd_blk_cnt` is "track reads only" - if hps_io
    (host) interprets un-stated block counts for `sd_wr`, multi-block track
    write-back could truncate (format = whole tracks => guaranteed failure,
    single-sector writes => occasional).
A3. **Flush timing race**: dirty_flush_timer vs motor-off flush vs next seek
    (`save_is_flush` returns to IDLE "not SEEK" - :172 comment); formatting
    hammers back-to-back track changes.
A4. **bit_wr_addr mux corner**: the RMW skew fix at :174-182 covers the
    documented case; adjacent corners (side switch mid-track, 16->17-bit
    bit_count forms `:1236/:1245`) may still corrupt write addressing.
A5. (low) Genuine physical-style timing: write pulse self-sync loops are CPU
    timing sensitive; `CPU_WAIT` now includes `ssi_wait` on phasor builds
    (`rtl/apple2_top.v:552`) - only relevant IF the reporter's build is a
    phasor one AND native-mode SSI writes occur during disk access (unlikely
    on stock software, rule out by asking their rbf version).

### Repro / triage plan (no RTL changes yet)

1. Ask reporter: rbf filename/version, image format used (.dsk/.woz), which
   formatter (ProDOS, SOS, DOS 3.3 INIT), does a **write to a pre-formatted
   disk from the same image** also fail, OSD write-protect state, both drives?
2. Local repro ladder:
   - Verilator full sim: `run_verilator.bat --floppy "<scratch>.dsk"` +
     scripted DOS 3.3 INIT / ProDOS format on a DISPOSABLE copy (per AGENTS);
     the harness already supports media writes.
   - `module_tests/disk_ii/run_equivalence.ps1` as the controller-logic golden
     (it passed known-good incl. write paths - if it passes, suspicion moves
     to the WOZ controller / hps interface, not IWM emulation).
   - Compare against an UPSTREAM master build (pre-WOZ-merge if applicable) to
     date the regression: was write working in release-20261013?
3. Waveform-level: log `bit_we -> dirty -> sd_wr burst` counts for one write
   (TB print), and the actual sd_lba values written vs image geometry.

## Issue B - disk change not acknowledged until remove/reset

Verbatim: switching disks (mounting a different image over an occupied slot)
is ignored; unmount-then-mount or machine reset fixes it.

### Current behavior (verified by reading)

- Mount latch: `Apple-II.sv:988-998` - `img_mounted[k]` one-cycle pulse ->
  `disk_mount[] <= img_size != 0`. A remount over a mounted disk DOES pulse
  `img_mounted` with the new size, so the LEVEL updates.
- => The missed event is probably **downstream**: the WOZ controller consumes
  `img_mounted` (`woz_floppy_controller.sv:41`) to (re)load track tables and
  reset its cache. If its mount handling assumes a prior unmount (state
  machine in "track loaded" waits, or it only reloads INFO/TRKS from a clean
  reset), the old track cache/geometry keeps serving reads -> software sees
  the old disk.
- Related: MiSTer hps_io delivers mount pulses per index; note the odd
  channel mapping (`img_mounted[2]` -> drive1, `:995`) - audit that all
  consumers see the same convention.

### Hypotheses

B1. **Missing falling edge on replace-in-place (PRIME, consistent with prior
    analysis).** `Apple-II_woz.sv`/`Apple-II.sv:988` latch: the WOZ engine
    mounts "on the rising edge of that level, with an unmount-first re-parse
    dance". If MiSTer delivers `img_mounted` only for a *fresh* insert (no
    `img_size==0` unmount pulse when overwriting a mounted slot), the level
    never falls -> no rising edge -> the core never re-parses. This matches
    the reporter's workaround exactly (remove-then-insert restores the
    fall->rise sequence; reset clears the latch). Verify first with a sim
    TB that pulses `img_mounted` with new `img_size` WITHOUT an intervening
    size==0 - expect the core to ignore it (bug), vs remove-then-insert
    (works).
B2. Controller mount handler ignores re-mount while a disk is "present"
    (guard like `if (mounted && img_mounted) ...` missing invalidation) -
    subsumed by B1 if the level never falls; still audit the FSM for the
    case where the unmount IS delivered (does the dance complete?).
B3. Track BRAM cache + `bit_position`/side state not reset on remount, so
    the core continues the old track stream even though sd_lba re-reads the
    directory.
B4. hps_io/miosd contract: does the *stock* MiSTer user_io send unmount
    then mount on replace-in-place? (Prior `FLOPPY_REBOOT_EXPERT.md` proved
    the core SELF-HEALS when a re-notify reaches it, and that a failing
    miosd variant existed - but that saga was about CORE REBOOT, not
    disk replace. Different trigger, same latch mechanism. Check which
    miosd the reporter runs.)

### Triage plan

1. Repro in Verilator sim: (a) assert img_mounted mid-session with different
   img_size WITHOUT unmount pulse -> predicted ignored (B1); (b) with size==0
   then new size -> predicted remount works. Log state machine + cache.
2. Ask reporter if OSD shows the new filename after the ignored swap (would
   separate hps_io reporting vs core reaction).
3. Read current `Apple-II.sv` mount dance fully (not just the latch) - the
   2026-09 `FLOPPY_REBOOT_EXPERT.md` analysis predates this build; confirm
   the rising-edge-only assumption still holds post WOZ merge.

## Prior knowledge (read before investigating)

- `docs/floppy/FLOPPY_REBOOT_EXPERT.md` (2026-09-12) - same latch,
  different trigger (core REBOOT): proved in sim that **the core self-heals
  iff a mount re-notify reaches it** (level_2b --reboot PASSES); root cause
  there was the HPS/miosd link after RBF reload. Establishes the core-side
  remount machinery is functional WHEN it sees fall->rise. Issue B here
  presumably differs only in HOW the mount event arrives (or does not).
- `docs/floppy/FLOPPY_BISECT.md` - confstr changes exonerated; bisect log
  for the WOZ build woz12 era.
- `WOZ_MERGE.md` (lives in `Apple-II-Verilog_MiSTer/docs/`, mirrored to
  `Apple-II_harness/untracked_docs/`) - WOZ merge lineage; audit its stated
  write-back limitations FIRST for Issue A.

## Notes

- Both issues likely share the WOZ-merge lineage; check `WOZ_MERGE.md`
  (referenced at `Apple-II.sv:147`) + `docs/` woz notes for stated
  limitations of the merge - some may already list write-back as TODO.
- Do not confuse with the legacy `disk_ii.v` differential harness golden
  (that path is not live in this build).
- Reporter kindly provided exact STR: formatting is the headline case -
  use it verbatim in tests.

## Next actions checklist

- [ ] Get build version + image formats from reporter
- [ ] Verilator repro (format on scratch .dsk; remount mid-session)
- [ ] Audit `sd_blk_cnt`/write-block contract vs hps_io (A2)
- [ ] Audit `woz_valid` semantics for .dsk mounts (A1)
- [ ] Audit remount path in controller FSM (B1/B2)
- [ ] Date the regression (release-20261013 vs current)
- [ ] THEN propose fixes (separate change, one issue per commit)
