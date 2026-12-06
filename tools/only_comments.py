#!/usr/bin/env python3
"""Prove an edit changed only comments, not logic.

Compares the CODE STREAM of two files: every `//` tail is stripped, blank and
comment-only lines are dropped, and runs of whitespace are collapsed. If the
resulting sequences are identical, no logic changed -- which is what lets you
fold a comment rewrite into an existing commit without re-running the
simulation harnesses.

Usage:
    python tools/only_comments.py <before> <after>

Exit 0 = comment-only. Exit 1 = code changed, with the first differing lines
printed (line numbers are CODE-STREAM indices, not file line numbers).

Limits: strips `//` only. It does not parse `/* */` block comments, and it
ignores a `//` inside a string literal; for Verilog that means a CONF_STR-style
string containing `//` would be truncated. Both are safe for the RTL in this
repo, which uses `//` throughout and has no `//` inside string data.
"""
import sys, re


def code_only(path):
    out = []
    for line in open(path, 'rb').read().decode('utf-8', 'replace').splitlines():
        i = line.find('//')
        if i >= 0:
            line = line[:i]
        line = line.strip()
        if line:
            out.append(re.sub(r'\s+', ' ', line))
    return out


def main():
    if len(sys.argv) != 3:
        print("usage: python tools/only_comments.py <before> <after>")
        return 2
    a, b = code_only(sys.argv[1]), code_only(sys.argv[2])
    if a == b:
        print("COMMENT-ONLY OK: code streams identical (%d code lines)" % len(a))
        return 0
    print("CODE CHANGED (%d -> %d):" % (len(a), len(b)))
    n = 0
    for i in range(max(len(a), len(b))):
        x = a[i] if i < len(a) else '<absent>'
        y = b[i] if i < len(b) else '<absent>'
        if x != y:
            print("  @%d\n    before: %s\n    after : %s" % (i + 1, x, y))
            n += 1
            if n >= 8:
                print("  ...")
                break
    return 1


if __name__ == '__main__':
    sys.exit(main())
