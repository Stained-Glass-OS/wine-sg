#!/usr/bin/env python3
"""series-index.py: rows for patches/INDEX.tsv, read from the patches themselves.

  tools/series-index.py --add      append a row for every patches/sg/<group>/*.patch that has none
  tools/series-index.py --print F  print the row F (patches/sg/<group>/NNNN-name.patch) would get

A row is: id, group, file (relative to patches/), purpose (the patch's subject or description line),
touches (the DLLs, programs and top-level directories the patch changes: where a rebase may conflict),
gates (test/*-gate.sh the patch header names, plus gates whose own header or Makefile comment names the
id), status (applied = in patches/series; anything else, e.g. "unused: never in the series", is
written by hand). Edit a row by hand when the generated purpose or gates are wrong: --add never
rewrites an existing row.
"""
import os, re, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PDIR = os.path.join(HERE, 'patches')
COLS = ['id', 'group', 'file', 'purpose', 'touches', 'gates', 'status']
GATE = re.compile(r'test/[A-Za-z0-9_.+-]+-gate\.sh')


def header(path):
    lines = []
    for line in open(path, encoding='utf-8', errors='replace'):
        if line.startswith('diff --git') or line.startswith('--- a/') or line.startswith('--- /dev/null') \
                or line.startswith('Index: ') or line.rstrip() == '---':
            break
        lines.append(line.rstrip('\n'))
    return lines


def purpose(lines):
    for l in lines:
        m = re.match(r'(?i)^(subject|description):\s*(?:\[PATCH[^\]]*\]\s*)?(.*)', l)
        if m and m.group(2).strip():
            return m.group(2).strip()
    for l in lines:
        if l.strip() and not re.match(r'(?i)^(from|date|author|origin|bug|forwarded|last-update)\b', l):
            return l.strip()
    return ''


def touches(path):
    out = []
    for line in open(path, encoding='utf-8', errors='replace'):
        if line.startswith('+++ ') or line.startswith('--- '):
            t = line[4:].split('\t')[0].strip()
            if t == '/dev/null' or '/' not in t:
                continue
            a = t.split('/')[1:]
            c = a[1] if a[0] in ('dlls', 'programs') and len(a) > 2 else a[0]
            if c not in out:
                out.append(c)
    return ' '.join(sorted(out))


def ids_in(text):
    """Patch ids a comment names: patches/sg/NNNN, "patches NNNN, MMMM", ranges NNNN-MMMM."""
    out = set()
    for m in re.finditer(r'patch(?:es)?(?:/sg/|\s+)((?:\d{4}(?:-\d{4})?(?:,\s*|\s+and\s+|\s*/\s*)?)+)', text):
        for a, b in re.findall(r'(\d{4})(?:-(\d{4}))?', m.group(1)):
            lo, hi = int(a), int(b or a)
            if hi - lo <= 60:
                out.update('%04d' % i for i in range(lo, hi + 1))
    return out


def gate_map():
    """id -> set of gates, from test/*-gate.sh headers and the Makefile's target comments."""
    g = {}
    tdir = os.path.join(HERE, 'test')
    for f in sorted(os.listdir(tdir)):
        if not f.endswith('-gate.sh'):
            continue
        try:
            head = ''.join(open(os.path.join(tdir, f), encoding='utf-8', errors='replace').readlines()[:12])
        except OSError:
            continue
        for i in ids_in(head):
            g.setdefault(i, set()).add('test/' + f)
    comment = []
    for line in open(os.path.join(HERE, 'Makefile'), encoding='utf-8', errors='replace'):
        if line.startswith('#'):
            comment.append(line)
            continue
        if line.startswith('\t') and comment:
            for gate in GATE.findall(line):
                for i in ids_in(''.join(comment)):
                    g.setdefault(i, set()).add(gate)
            continue
        if not re.match(r'^[A-Za-z0-9_-]+:', line):
            comment = []
    return g


def series_set():
    return {l.strip() for l in open(os.path.join(PDIR, 'series'), encoding='utf-8')
            if l.strip() and not l.startswith('#')}


def row(rel, gm, applied):
    lines = header(os.path.join(PDIR, rel))
    pid = os.path.basename(rel)[:4]
    gates = set(GATE.findall('\n'.join(lines))) | gm.get(pid, set())
    gates = {x for x in gates if os.path.exists(os.path.join(HERE, x))}
    p = re.sub(r'\s+', ' ', purpose(lines)).replace('\t', ' ')
    return [pid, rel.split('/')[1], rel, p or os.path.basename(rel)[5:-6].replace('-', ' '),
            touches(os.path.join(PDIR, rel)) or '-', ' '.join(sorted(gates)) or '-',
            'applied' if rel in applied else 'unused']


def main(argv):
    idx = os.path.join(PDIR, 'INDEX.tsv')
    if argv[:1] == ['--print'] and len(argv) == 2:
        print('\t'.join(row(argv[1], gate_map(), series_set())))
        return 0
    if argv != ['--add']:
        print(__doc__)
        return 2
    have = set()
    if os.path.exists(idx):
        for line in open(idx, encoding='utf-8').readlines()[1:]:
            if line.strip():
                have.add(line.split('\t')[2])
    else:
        with open(idx, 'w', encoding='utf-8') as f:
            f.write('\t'.join(COLS) + '\n')
    gm, applied, new = gate_map(), series_set(), []
    sg = os.path.join(PDIR, 'sg')
    for group in sorted(os.listdir(sg)):
        for f in sorted(os.listdir(os.path.join(sg, group))):
            rel = 'sg/%s/%s' % (group, f)
            if f.endswith('.patch') and rel not in have:
                new.append(row(rel, gm, applied))
    with open(idx, 'a', encoding='utf-8') as f:
        for r in new:
            f.write('\t'.join(r) + '\n')
    print('series-index: %d rows added' % len(new))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
