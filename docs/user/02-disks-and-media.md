# Disks & media

The Apple II has a famously messy disk-format history. This chapter is the
map: what to download, what mounts where, and what the core can and cannot
write back.

## Formats

Put images in `/media/fat/games/Apple-II/` (any subfolder; the file browser
remembers where you were).

| ext | what it is | notes |
|---|---|---|
| **.woz** | flux-level bitstream capture of a real disk | **Preferred.** The only format that emulates copy protection faithfully *and* the only one that **persists writes/saves back to the image**. If a WOZ exists for a game, use it. |
| .nib | nibblized track image (raw 6-and-2 encoded sectors) | reads fine; converted on the fly; **no write-back** |
| .dsk | 140 KB logical sector image | ambiguous extension — could be DO *or* PO order (below); **no write-back** |
| .do | DOS 3.3 sector order | same content as a DO-ordered .dsk |
| .po | ProDOS sector order | same content as a PO-ordered .dsk |
| .hdv | 32 MB ProDOS hard-disk image | mounts as the HDD (below) |

**The DO/PO trap:** a `.dsk` is just 140 KB of sectors; whether it's in
DOS 3.3 order (DO) or ProDOS order (PO) isn't recorded in the file. If a
`.dsk` boots to garbage or `?UNABLE TO LOAD`, the order is wrong — rename it
to `.do` or `.po` (the other one) and retry. Most archives label which is
which.

**.2mg files** (as produced by emulators like AppleWin/Catakang) work as HDD
images if you strip the 64-byte header:

```bash
dd if=diskimage.2mg of=diskimage.hdv bs=64 skip=1
```

## Mounting

The OSD (F12) exposes three mount points:

- **Drive 1** and **Drive 2** — the two 5.25" floppy drives (Disk II
  controller in **slot 6**). Accepts woz/nib/dsk/do/po.
- **HDD** — a 32 MB ProDOS hard disk on the **slot 7** controller. Accepts
  hdv.

Floppy images **auto-boot** when mounted. The HDD does *not* stall the
machine waiting for an image, so after mounting an HDV either press **F2**
(RESET) or boot it manually from Applesoft:

```
]PR#7
```

Same trick for re-booting a floppy without a reset:

```
]PR#6
```

(or the monitor route: `]CALL -151` then `*C600G` for floppy, `*C700G` for
HDD — type the CALL twice if the `*` prompt doesn't appear the first time.)

### Write protection

OSD → **Write Protect** (top of the menu): `None / Drive 1 / Drive 2 /
Drive 1 & 2`. Protects the *image file* from modification. Since only WOZ
persists writes anyway, this mainly matters for WOZ games where you want to
keep a pristine master — write-protect it and copy it to a scratch file for
play, or use save states instead.

### Disk LED overlay

OSD → Hardware → **Disk LED overlay** shows drive activity (spinning,
read/write, HDD access) on screen. Turn it off for screenshots/purity.

## Drive sound

OSD → Hardware → **Disk drive sound** (`Off / On (2x) / On (4x)`):
mechanical noises synthesized in hardware — head **step** clicks, the
**track-0 thunk**, spindle **hum**. Placement is hardwired to match a real
desk: **drive 1 → left speaker, drive 2 → right**, so dual-drive loading is
audibly directional. Off by default.

## Multi-disk games

Common patterns:

- **Side B swap**: game says "INSERT SIDE B" → OSD → Drive 1 → mount the
  side-B image. Usually no reset needed; the game continues when you close
  the menu.
- **Save disks**: some games ship a dedicated "save disk" — mount it in
  **Drive 2** and save from in-game, or (for WOZ) let saves persist to the
  game disk itself.
- When in doubt, save states (F6) are the emulator-native answer — see
  [Save states](08-savestates.md) _(planned)_.

## Where to find software

> The legal status of Apple II software varies by title. Many publishers
> abandoned their catalogs and much has been released freely by its authors;
> some remains under copyright. This guide links archives, not files —
> verify rights for your region.

- **Internet Archive — Software Library: Apple II**: the largest curated
  collection, including `.woz` rips of protected titles:
  `https://archive.org/details/softwarelibrary_apple`
- **Juiced.GS** archive disks and public-domain/shareware collections are
  unambiguously free.
- Classic-Apple-II community sites (MUSE-style preserves, WhatIsTheAppleII,
  apple2.org.za) host utilities and PD software. _(TODO: verify current
  links before publish.)_

### A starter shelf (tested on this core)

| title | why | display notes |
|---|---|---|
| Lode Runner (Broderbund) | the platform-puzzle classic | Color TV — artifact colors are the point |
| Karateka (Brøderbund) | cinematic rotoscope art | Color TV |
| The Bard's Tale (Interplay) | 3-D dungeon crawl, multi-disk epic | RGB or Color TV |
| Prince of Persia (Brøderbund) | still astonishing | RGB fine |
| Where in the World is Carmen Sandiego? | accessible, menu-driven | RGB; mouse-capable releases work with the mouse card (Slot 4/5) |
| Situation Critical | HGR arcade action | RGB (verified palette on this fork) |
| Batman: The Caped Crusader | double-hires comic panels | RGB (DHGR) |

_(This table is the seed of the full
[game library guide](03-game-library.md) — community contributions
welcome: one row per game, settings you used, quirks you hit.)_

## Technical footnote (why WOZ is different)

A `.dsk`/`.nib` stores *decoded* data; the core re-encodes it into fake
flux on the fly. A `.woz` stores the **actual flux transitions** read off
the original disk — including copy-protection oddities (half-tracks,
desync'd sectors, weak bits) that re-encoding cannot reproduce. This core
runs WOZ images through a true flux-level Disk II model, which is why
protected titles boot, and why writes can flow back into the image.
See the [WOZ deep-dive](10-advanced-and-compat.md) _(planned)_ for the
machinery.
