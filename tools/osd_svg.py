#!/usr/bin/env python3
"""osd_svg.py - generate MiSTer OSD page mockups (SVG) from a core's CONF_STR.

Prototype companion to tools/osd_alloc.py: it already parses page structure,
option labels and choices - this renders them so repo documentation can embed
real-looking OSD images that cannot rot (they are generated from the source).

Usage:
  osd_svg.py CONF.sv --all-pages -o OUTDIR        # osd_pN.svg + index.html
  osd_svg.py CONF.sv --page 3 -o p3.svg [--highlight SUBSTR] [--note TEXT]
                        [--set LABEL=VALUE]...    # --set applies to all pages
  osd_svg.py CONF.sv --dump-text                  # console preview (no SVG)

Rendering notes (v1, deliberate):
  - All file slots show "none", all toggles their default choice[0].
  - Action lines (T/R/G/H headers) render without a value, like the real OSD.
  - J/F/p gamepad/file-config lines without a P<page> header are not
    menu items and are skipped.
  - Colours approximate the MiSTer OSD (dark box, cyan page title, white
    labels, amber values). The OSD itself is ARM-side firmware; this tool
    only knows the text - visual styling is our mock theme, tweak COL_*.
"""
import html
import os
import re
import sys

# ---- mock theme (COL_* names stable for easy restyling) ----
CH_W, CH_H, PAD, VAL_COL = 9.0, 24.0, 18, 34
COL_BG = "#0b0f1e"
COL_BORDER = "#3a4152"
COL_TITLE = "#57c7ff"
COL_LABEL = "#e6e6e6"
COL_VALUE = "#ffd75e"
COL_SEP = "#2a3040"
COL_HL = "#20466b"
COL_NOTE = "#7fd0ff"
FONT = "monospace"

_PAGE_RE = re.compile(r"^P(\d)")
_TITLE_RE = re.compile(r"^P(\d)$")
_SEP_RE = re.compile(r"^P(\d)-$")
_LEAD_RE = re.compile(r"^([HhDd])(\d)?P(\d)")  # e.g. d8P5oD
_ACTION_HDR_RE = re.compile(r"^[A-Za-z]{1,4}$")


def extract_strings(text):
    """Quote-aware scan of the CONF_STR block.

    Regex (osd_alloc.py style) breaks on '"' chars inside // comments and on
    \\n escapes; this scanner handles: // comments, \" and \\ escapes, and
    brace termination only outside strings.
    """
    i = text.find("CONF_STR")
    if i < 0:
        block = text
    else:
        j = text.find("{", i)
        block_start = j + 1
        # find matching '}' (outside quotes) and the block content
        q = False
        esc = False
        k = block_start
        end = len(text)
        while k < end:
            c = text[k]
            if esc:
                esc = False
            elif q and c == "\\\\":
                esc = True
            elif c == '"':
                q = not q
            elif c == "}" and not q:
                end = k
                break
            k += 1
        block = text[block_start:end]
    out = []
    buf = []
    in_str = False
    i2 = 0
    n = len(block)
    while i2 < n:
        c = block[i2]
        if not in_str:
            if c == "/" and i2 + 1 < n and block[i2 + 1] == "/":
                while i2 < n and block[i2] != "\n":
                    i2 += 1
                continue
            if c == '"':
                in_str = True
                buf = []
            i2 += 1
            continue
        # inside a string
        if c == "\\\\" and i2 + 1 < n:
            nxt = block[i2 + 1]
            buf.append({"n": "\n", "t": "\t", "\\\\": "\\\\", '"': '"'}.get(nxt, "\\\\" + nxt))
            i2 += 2
            continue
        if c == '"':
            out.append("".join(buf))
            in_str = False
            i2 += 1
            continue
        buf.append(c)
        i2 += 1
    return out


def parse_line(s):
    """-> (page, kind, label, value, header) or None.
    kind: title | sep | opt | act"""
    s = s.strip().rstrip(";").strip()
    if not s:
        return None
    parts = [p.strip() for p in s.split(",")]
    head, label = parts[0], (parts[1] if len(parts) > 1 else "")
    m = _LEAD_RE.match(head)
    if m:
        head = "P" + m.group(3) + head[m.end():]
    if head == "-":
        return None  # global separator / info-block start (v1: drop)
    m = _PAGE_RE.match(head)
    if not m:
        return None  # non-page lines (J/ p / i) are not menu items
    page = int(m.group(1))
    rest = head[len(m.group(0)):]
    if _TITLE_RE.match(head) or _SEP_RE.match(head):
        pass
    if re.fullmatch(r"P\d", head):
        return page, "title", label, "", head
    if re.fullmatch(r"P\d-", head):
        return page, "sep", "", "", head
    if rest == "" and label:
        # P2F1,BIN -> page digit then junk header with no bits: still an opt
        pass
    if re.fullmatch(r"[Oo]([0-9A-Za-z]{1,2}|\[[0-9:]+\])", rest) \
            or re.fullmatch(r"\[[0-9:]+\]", rest) \
            or re.fullmatch(r"[Oo]?F[0-9A-Za-z]*", rest):
        kind = "opt"          # bit-spec or file-selector header
    elif re.fullmatch(r"[TtRrGgHh][A-Za-z0-9]?", rest):
        kind = "act"          # toggle/action header (rG, t0, T...)
    else:
        kind = "opt"
    # action headers (T/R/G/H...) and 1-char toggles have no choices normally
    values = parts[2:] if len(parts) > 2 else []
    value = values[0] if values else ""
    if head.startswith("P") and rest.startswith("F"):
        value = "none"  # file selector slots (v1 rule); only a LEADING F
    # sanitize whitespace runs (the \n escape legitimately used in labels)
    label = re.sub(r"\s+", " ", label).strip()
    value = re.sub(r"\s+", " ", value).strip()
    return page, kind, label, value, head


def parse_pages(text):
    """-> {page: {'title': str, 'lines': [(kind,label,value,head)]}} in order."""
    pages, cur, order = {}, None, []
    for s in extract_strings(text):
        rec = parse_line(s)
        if rec is None:
            continue
        page, kind, label, value, head = rec
        if page not in pages:
            pages[page] = {"title": "", "lines": []}
            order.append(page)
        cur = pages[page]
        if kind == "title" and not cur["title"]:
            cur["title"] = label
        else:
            cur["lines"].append((kind, label, value, head))
    return pages, order


def apply_sets(pages, sets):
    for key, val in sets:
        for p in pages.values():
            for i, (kind, label, value, head) in enumerate(p["lines"]):
                if kind == "opt" and key.lower() in label.lower():
                    p["lines"][i] = (kind, label, val, head)


def dump_text(pages, order):
    for pn in order:
        p = pages[pn]
        print(f"--- page {pn}: {p['title']} ---")
        for kind, label, value, head in p["lines"]:
            if kind == "sep":
                print("  " + "-" * 52)
            elif kind == "act":
                print(f"  {label}")
            else:
                print(f"  {label:<30}: {value}")
        print()


def render_svg(page_no, p, highlight=None, note=None):
    rows = []
    if p["title"]:
        rows.append(("title", p["title"], ""))
    for kind, label, value, head in p["lines"]:
        if kind == "sep":
            rows.append(("sep", "", ""))
        elif kind == "act":
            rows.append(("act", label, ""))
        else:
            rows.append(("opt", label, value))
    # width must fit label + gap + value on the widest line (was a fixed
    # 360 that pushed right-aligned values off-canvas - 2026-10-07 fix)
    need = max([len(l) + len(v) + 4 for k, l, v in rows] or [24])
    w = max(360, int(PAD * 2 + CH_W * need))
    h = int(PAD * 2 + CH_H * (len(rows) + 1))
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" '
         'viewBox="0 0 %d %d" font-family="%s" font-size="15">'
         % (w, h, w, h, FONT)]
    o.append('<rect x="1" y="1" width="%d" height="%d" rx="8" fill="%s" '
             'stroke="%s" stroke-width="2"/>' % (w - 2, h - 2, COL_BG,
                                                 COL_BORDER))
    y = PAD
    for idx, (kind, label, value) in enumerate(rows):
        if kind == "sep":
            o.append('<line x1="%d" y1="%.1f" x2="%d" y2="%.1f" stroke="%s" '
                     'stroke-width="1"/>'
                     % (PAD, y + CH_H * 0.55, w - PAD, y + CH_H * 0.55,
                        COL_SEP))
            y += CH_H
            continue
        if highlight and (highlight.lower() in label.lower()
                          or highlight.lower() in value.lower()):
            o.append('<rect x="%d" y="%.1f" width="%d" height="%.1f" rx="4" '
                     'fill="%s"/>' % (6, y - 4, w - 12, CH_H, COL_HL))
        tcol = COL_TITLE if kind == "title" else COL_LABEL
        o.append('<text x="%d" y="%.1f" fill="%s">%s</text>'
                 % (PAD, y + CH_H * 0.7, tcol, html.escape(label)))
        if value:
            o.append('<text x="%d" y="%.1f" fill="%s" text-anchor="end">%s'
                     '</text>'
                     % (w - PAD, y + CH_H * 0.7, COL_VALUE,
                        html.escape(value)))
        y += CH_H
    if note and highlight:
        o.append('<text x="%d" y="%.1f" fill="%s">%s</text>'
                 % (PAD, y + CH_H, COL_NOTE, html.escape(note)))
        y += CH_H
    o.append("</svg>")
    return "\n".join(o)


# ---- markdown emission (--emit-md): OSD reference chapter skeleton ----
_BIT_CHARS = {str(d): d for d in range(10)}
_BIT_CHARS.update({chr(ord("A") + k): 10 + k for k in range(22)})  # A-V


def _char_bit(c):
    return _BIT_CHARS.get(c)


def alloc_of(head):
    """head: first comma field of a CONF_STR line.
    -> (kind, page_or_None, bits_desc). kind:
    title|sep|file|mount|act|opt|invalid"""
    h = head.strip().rstrip(";").strip()
    h = re.sub(r"^([HhDd])(\d)?(?=P)", "", h)  # d8P5.. / D0P0.. / h0P0..
    page = None
    m = re.match(r"P(\d)", h)
    if m:
        page = int(m.group(1))
        h = h[2:]
    if h == "":
        return ("title", page, "")
    if h == "-":
        return ("sep", page, "")
    if h.startswith("F"):
        return ("file", page, "none")
    if re.fullmatch(r"S\d", h):
        return ("mount", page, "none")
    if h[0] in "TtRr" and len(h) <= 2:
        if len(h) == 1:
            return ("act", page, "none")
        off = 0 if h[0].isupper() else 32
        b = _char_bit(h[1])
        return ("act", page, ("status[%d]" % (b + off)) if b is not None
                else "INVALID")
    m = re.fullmatch(r"([Oo])(\[[0-9:]+\]|[0-9A-Za-z]{1,2})", h)
    if m:
        bank = 0 if m.group(1) == "O" else 32
        spec = m.group(2)
        b = re.fullmatch(r"\[(\d+)(?::(\d+))?\]", spec)
        if b:
            hi = int(b.group(1))
            lo = int(b.group(2)) if b.group(2) else hi
            return ("opt", page, "status[%d:%d]" % (hi, lo))
        vals = [_char_bit(c) for c in spec]
        if any(v is None for v in vals):
            return ("opt", page, "INVALID")
        if len(vals) == 1:
            return ("opt", page, "status[%d]" % (vals[0] + bank))
        lo, hi = min(vals), max(vals)
        return ("opt", page, "status[%d:%d]" % (hi + bank, lo + bank))
    m = re.fullmatch(r"\[(\d+)(?::(\d+))?\]", h)
    if m:
        hi = int(m.group(1))
        lo = int(m.group(2)) if m.group(2) else hi
        return ("opt", page, "status[%d:%d]" % (hi, lo))
    return ("invalid", page, "INVALID")


def extract_pairs(text):
    """(preceding_comment, content) per CONF_STR entry, order-preserving.

    Line-pairing heuristic: extract_strings() gives exact contents in order;
    this walks source lines, counting quoted strings per line to map them,
    attaching the nearest preceding contiguous // comment block.
    """
    contents = extract_strings(text)
    pairs, pend = [], []
    idx = 0
    in_conf = False
    for line in text.splitlines():
        st = line.strip()
        if "CONF_STR" in st and "{" in st:
            in_conf = True
            continue
        if not in_conf:
            continue
        if st.startswith("}"):
            break
        if st.startswith("//"):
            pend.append(st[2:].strip())
            continue
        n = len(re.findall(r'"((?:[^"\\]|\\.)*)"', st))
        if n:
            comment = " ".join(p for p in pend if p)
            for _ in range(n):
                if idx < len(contents):
                    pairs.append((comment, contents[idx]))
                    idx += 1
                    comment = ""
            pend = []
        elif st:
            pend = []
    while idx < len(contents):        # safety: unpaired tail
        pairs.append(("", contents[idx]))
        idx += 1
    return pairs


_SKIP_HEADS = {"I", "V"}
_SKIP_RE = re.compile(r"^[Jjp][Aa]?[NnPp]?$|^[Jj][Nn]?$")


def load_desc(path):
    """Sidecar descriptions: sections '## <header token>' -> markdown text.
    Kept out of the generated file so regeneration never wipes prose."""
    descs, key, buf = {}, None, []
    for line in open(path, encoding="utf-8").read().splitlines():
        m = re.match(r"^##\s+(\S+)\s*$", line)
        if m:
            if key:
                descs[key] = "\n".join(buf).strip()
            key, buf = m.group(1), []
        elif key is not None:
            buf.append(line)
    if key:
        descs[key] = "\n".join(buf).strip()
    return descs


def emit_md(pairs, srcname, descs=None):
    pages = {}
    order = []
    used = set()
    cur_page = 0
    stop = False
    for comment, s in pairs:
        if stop:
            break
        s = s.strip().rstrip(";").strip()          # trailing ; belongs to the
        parts = [p.strip() for p in s.split(",")]  # CONF_STR entry, not the
        head = parts[0]                             # label
        if ";" in head:                             # core-ID / SS settings line
            continue
        if head in _SKIP_HEADS or _SKIP_RE.match(head):
            if head == "I":
                stop = True
            continue
        kind, page, bits = alloc_of(head)
        if page is None:
            page = cur_page
        cur_page = page
        if page not in pages:
            pages[page] = {"title": "", "lines": []}
            order.append(page)
        p = pages[page]
        label = parts[1] if len(parts) > 1 else ""
        values = parts[2:]
        if kind == "title" and not p["title"]:
            p["title"] = label
            continue
        p["lines"].append((kind, label, values, head, bits, comment))
        m = re.match(r"status\[(\d+)(?::(\d+))?\]", bits)
        if m:
            hi = int(m.group(1))
            lo = int(m.group(2)) if m.group(2) else hi
            used.update(range(lo, hi + 1))
    L = []
    L.append("# OSD reference\n")
    L.append("> Generated by `tools/osd_svg.py --emit-md` from `%s`."
             % srcname)
    L.append("> Regenerate after CONF_STR changes; prose under "
             "**What it does** is hand-written and must survive regen.\n")
    for pn in sorted(pages):
        p = pages[pn]
        L.append("\n## Page %d — %s\n" % (pn, p["title"] or "(no title)"))
        for kind, label, values, head, bits, comment in p["lines"]:
            if kind == "sep":
                L.append("\n---\n")
                continue
            L.append("\n### %s  `%s`\n" % (label or "(unnamed)", head))
            if kind == "opt" and values:
                L.append("- **Choices:** " + " | ".join(
                    ["`%s` **(default)**" % values[0]] +
                    ["`%s`" % v for v in values[1:]]))
            elif kind == "file":
                L.append("- **File selector:** `%s`%s"
                         % (label, " - " + " / ".join(values) if values
                            else " pick a file from the `_Apple2` folder on "
                                 "the SD card."))
            elif kind == "mount":
                L.append("- **Disk mount — %s:** accepts `%s`" %
                         (" / ".join(values) or "(slot)", label))
            elif kind == "act":
                L.append("- **One-shot action**%s."
                         % ((" (`%s`)" % bits) if bits and bits != "none"
                            else ""))
            if bits and bits not in ("none",):
                L.append("- **Status bits:** `%s`" % bits)
            if kind == "invalid":
                L.append("- **WARNING:** header `%s` not classified - fix "
                         "`alloc_of()` before shipping this page." % head)
            if comment:
                L.append("\n> *maintainer note:* %s" % comment)
            d = (descs or {}).get(head)
            if d:
                L.append("\n**What it does:** " + d)
            else:
                L.append("\n**What it does:** _TODO_")
    free = [b for b in range(128) if b not in used]
    L.append("\n## Appendix: status-bit map\n")
    L.append("| header | option | bits |")
    L.append("|---|---|---|")
    for comment, s in pairs:
        parts = [p.strip() for p in s.strip().rstrip(";").split(",")]
        kind, page, bits = alloc_of(parts[0])
        if kind in ("opt", "act", "file", "mount") and bits:
            L.append("| `%s` | %s | %s |" %
                     (parts[0], parts[1] if len(parts) > 1 else "", bits))
    L.append("\nFree bits (0-127): %s" %
             (" ".join(str(b) for b in free) if free else "(none)"))
    return "\n".join(L) + "\n"


def main(argv):
    args = argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return 2
    infile = args[0]
    opts = {}
    i = 1
    while i < len(args):
        a = args[i]
        if a in ("--page", "--highlight", "--note", "-o", "--set"):
            if a == "--set":
                i += 1
                opts.setdefault("sets", []).append(args[i].split("=", 1))
            else:
                if a == "-o":
                    opts["out"] = args[i + 1]
                else:
                    opts[a[2:]] = args[i + 1]
            i += 2
            continue
        if a == "--all-pages":
            opts["all"] = True
        elif a == "--dump-text":
            opts["dump"] = True
        elif a == "--emit-md":
            opts["md"] = True
        elif a == "--desc":
            i += 1
            opts["desc"] = args[i]
        i += 1
    text = open(infile, encoding="utf-8", errors="replace").read()
    pages, order = parse_pages(text)
    apply_sets(pages, opts.get("sets", []))

    if opts.get("dump"):
        dump_text(pages, order)
        return 0

    if opts.get("md"):
        pairs = extract_pairs(
            open(infile, encoding="utf-8", errors="replace").read())
        descs = load_desc(opts["desc"]) if opts.get("desc") else None
        md = emit_md(pairs, os.path.basename(infile), descs)
        if opts.get("out"):
            open(opts["out"], "w", encoding="utf-8").write(md)
            print(opts["out"])
        else:
            print(md)
        return 0

    if opts.get("all"):
        outdir = opts.get("out", ".")
        os.makedirs(outdir, exist_ok=True)
        for pn in order:
            path = os.path.join(outdir, "osd_p%d.svg" % pn)
            open(path, "w", encoding="utf-8").write(render_svg(pn, pages[pn]))
            print(path)
        idx = ["<html><head><meta charset='utf-8'><title>OSD mock preview"
               "</title><style>body{background:#222;font-family:sans-serif;}"
               "img{margin:12px;box-shadow:0 4px 18px #000}</style></head><body>"]
        for pn in order:
            idx.append("<h3>page %d: %s</h3><img src='osd_p%d.svg'>"
                       % (pn, html.escape(pages[pn]["title"]), pn))
        idx.append("</body></html>")
        path = os.path.join(outdir, "index.html")
        open(path, "w", encoding="utf-8").write("\n".join(idx))
        print(path)
        return 0

    pn = int(opts["page"])
    if pn not in pages:
        print("no such page %d (have: %s)" % (pn, order), file=sys.stderr)
        return 2
    svg = render_svg(pn, pages[pn], opts.get("highlight"), opts.get("note"))
    if opts.get("out"):
        open(opts["out"], "w", encoding="utf-8").write(svg)
        print(opts["out"])
    else:
        print(svg)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
