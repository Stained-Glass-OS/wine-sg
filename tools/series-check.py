#!/usr/bin/env python3
"""series-check.py: the patch series is consistent, applies, and (optionally) builds the same tree as another.

  tools/series-check.py --index-only
      Fast (make lint): patches/series, the group directories and patches/INDEX.tsv agree.
        * every series entry exists, once; every patches/sg/<group>/*.patch is in the series or is an
          INDEX row whose status is not "applied";
        * our patches live in patches/sg/<group>/ and the series lists each group in one section,
          headed "# == group: <group>", in which only that group's patches appear;
        * patch ids (the NNNN of NNNN-name.patch) are unique; INDEX.tsv has exactly one row per patch
          file, with that file's group and path.
        * INDEX status: "applied" or "ported-12" (rebased onto a newer Wine by hand) = in the series;
          "unused" = a file kept out of the series; "dropped" = upstream made it unnecessary: the file
          is gone from patches/sg and the series, and patches/DROPPED.tsv has its row (id, evidence).

  tools/series-check.py [--against REF] [--keep DIR]
      Also unpacks the upstream tarball (wine-version) and applies the series with
      patch -p1 --fuzz=0: a patch that needs fuzz or fails is an error (an offset is fine).
      With --against REF (a git ref of this repo, e.g. origin/main or a commit before a series
      reorganisation), REF's own series is applied too, the way build.sh applies it, and the two
      trees must be byte-identical, file modes included. An identical tree is an identical build:
      moving, regrouping or refreshing patches with this passing changes no behaviour.

Exit 0 = all good. Trees are made under ${TMPDIR:-/var/tmp} and removed unless --keep DIR.
"""
import argparse, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ID = re.compile(r'^(\d{4})-[A-Za-z0-9._+-]+\.patch$')
INDEX_COLS = ['id', 'group', 'file', 'purpose', 'touches', 'gates', 'status']
IN_SERIES = {'applied', 'ported-12'}     # the patch is in the series
STATUSES = IN_SERIES | {'unused', 'dropped'}


def read_series(text):
    """[(lineno, entry, group-section-or-None)] for the series text."""
    out, section = [], None
    for no, line in enumerate(text.splitlines(), 1):
        s = line.strip()
        m = re.match(r'#\s*==\s*group:\s*([A-Za-z0-9._-]+)', s)
        if m:
            section = m.group(1)
            continue
        if not s or s.startswith('#'):
            continue
        out.append((no, s, section))
    return out


def read_index(path):
    rows = []
    with open(path, encoding='utf-8') as f:
        head = f.readline().rstrip('\n').split('\t')
        if head != INDEX_COLS:
            raise SystemExit('%s: header must be: %s' % (path, '\t'.join(INDEX_COLS)))
        for no, line in enumerate(f, 2):
            line = line.rstrip('\n')
            if not line:
                continue
            cols = line.split('\t')
            if len(cols) != len(INDEX_COLS):
                raise SystemExit('%s:%d: %d columns, want %d' % (path, no, len(cols), len(INDEX_COLS)))
            rows.append((no, dict(zip(INDEX_COLS, cols))))
    return rows


def read_dropped(path):
    """ids listed in patches/DROPPED.tsv (absent file = none)."""
    ids = set()
    if os.path.exists(path):
        with open(path, encoding='utf-8') as f:
            for line in f:
                c = line.rstrip('\n').split('\t')
                if c[0] and c[0] != 'id' and not c[0].startswith('#'):
                    ids.add(c[0])
    return ids


def check_index(root):
    errs = []
    pdir = os.path.join(root, 'patches')
    series = read_series(open(os.path.join(pdir, 'series'), encoding='utf-8').read())
    seen, sections_done, last_section = {}, set(), None
    for no, e, section in series:
        if e in seen:
            errs.append('series:%d: %s listed twice (first at line %d)' % (no, e, seen[e]))
        seen[e] = no
        if not os.path.isfile(os.path.join(pdir, e)):
            errs.append('series:%d: %s does not exist' % (no, e))
        parts = e.split('/')
        if parts[0] == 'sg':
            if len(parts) != 3:
                errs.append('series:%d: %s: our patches live in sg/<group>/NNNN-name.patch' % (no, e))
                continue
            if section != parts[1]:
                errs.append('series:%d: %s is in the section of group %s' % (no, e, section))
            if section != last_section:
                if section in sections_done:
                    errs.append('series:%d: group %s has a second section' % (no, section))
                if last_section:
                    sections_done.add(last_section)
                last_section = section
    files = {}
    sgdir = os.path.join(pdir, 'sg')
    for group in sorted(os.listdir(sgdir)):
        gdir = os.path.join(sgdir, group)
        if not os.path.isdir(gdir):
            errs.append('patches/sg/%s: only group directories belong in patches/sg' % group)
            continue
        for f in sorted(os.listdir(gdir)):
            if not ID.match(f):
                errs.append('patches/sg/%s/%s: not NNNN-name.patch' % (group, f))
                continue
            files['sg/%s/%s' % (group, f)] = group
    ids = {}
    for rel in files:
        i = os.path.basename(rel)[:4]
        if i in ids:
            errs.append('patch id %s used twice: %s and %s' % (i, ids[i], rel))
        ids[i] = rel
    rows = read_index(os.path.join(pdir, 'INDEX.tsv'))
    dropped_ids = read_dropped(os.path.join(pdir, 'DROPPED.tsv'))
    indexed = {}
    for no, r in rows:
        rel = r['file']
        if rel in indexed:
            errs.append('INDEX.tsv:%d: %s has a second row' % (no, rel))
        indexed[rel] = r
        if r['status'] not in STATUSES:
            errs.append('INDEX.tsv:%d: %s: unknown status "%s" (%s)' % (no, rel, r['status'], ', '.join(sorted(STATUSES))))
            continue
        if r['status'] == 'dropped':
            # upstream made it unnecessary: no file, not in the series, a DROPPED.tsv row says why
            if rel in files:
                errs.append('INDEX.tsv:%d: %s is "dropped" but the file is still in patches/' % (no, rel))
            if rel in seen:
                errs.append('INDEX.tsv:%d: %s is "dropped" but still in the series' % (no, rel))
            if r['id'] not in dropped_ids:
                errs.append('INDEX.tsv:%d: %s is "dropped" with no patches/DROPPED.tsv row' % (no, rel))
            if not r['purpose']:
                errs.append('INDEX.tsv:%d: %s has no purpose' % (no, rel))
            continue
        if rel not in files:
            errs.append('INDEX.tsv:%d: %s does not exist' % (no, rel))
            continue
        if r['group'] != files[rel] or r['id'] != os.path.basename(rel)[:4]:
            errs.append('INDEX.tsv:%d: id/group do not match the file %s' % (no, rel))
        applied = rel in seen
        if applied != (r['status'] in IN_SERIES):
            errs.append('INDEX.tsv:%d: %s status "%s" but it is %sin the series'
                        % (no, rel, r['status'], '' if applied else 'not '))
        if not r['purpose']:
            errs.append('INDEX.tsv:%d: %s has no purpose' % (no, rel))
    for rel in files:
        if rel not in indexed:
            errs.append('%s has no INDEX.tsv row (tools/series-index.py --add)' % rel)
    return errs, [e for _, e, _ in series]


def tarball(root):
    env = {}
    for line in open(os.path.join(root, 'wine-version')):
        m = re.match(r'(\w+)="?([^"\n]*)"?', line)
        if m:
            env[m.group(1)] = m.group(2)
    tb = os.path.join(HERE, 'build', 'wine-%s.tar.xz' % env['WINE_VERSION'])
    if not os.path.exists(tb):
        os.makedirs(os.path.dirname(tb), exist_ok=True)
        subprocess.run(['curl', '-fsSL', '--retry', '5', '--retry-delay', '10', '--retry-all-errors',
                        '--connect-timeout', '20', '-o', tb + '.tmp', env['WINE_TARBALL_URL']], check=True)
        os.rename(tb + '.tmp', tb)
    out = subprocess.run(['sha256sum', tb], capture_output=True, text=True, check=True).stdout.split()[0]
    if out != env['WINE_SHA256']:
        raise SystemExit('%s: sha256 %s, wine-version says %s' % (tb, out, env['WINE_SHA256']))
    return tb, env['WINE_VERSION']


def apply(pdir, entries, tb, version, dest, strict):
    os.makedirs(dest)
    subprocess.run(['tar', '-C', dest, '-xf', tb], check=True)
    tree = os.path.join(dest, 'wine-' + version)
    bad, offsets = [], 0
    for e in entries:
        cmd = ['patch', '-d', tree, '-p1', '--no-backup-if-mismatch', '-i', os.path.join(pdir, e)]
        if strict:
            cmd.insert(1, '--fuzz=0')
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode:
            bad.append('%s does not apply:\n%s' % (e, r.stdout + r.stderr))
            break
        if strict and 'fuzz' in r.stdout:
            bad.append('%s applies only with fuzz' % e)
        offsets += r.stdout.count('offset')
    return tree, bad, offsets


def compare(a, b):
    r = subprocess.run(['diff', '-rq', '--no-dereference', a, b], capture_output=True, text=True)
    diffs = [l for l in r.stdout.splitlines() if l]

    def modes(t):
        m = {}
        for d, _, fs in os.walk(t):
            for f in fs:
                p = os.path.join(d, f)
                if not os.path.islink(p):
                    m[os.path.relpath(p, t)] = os.stat(p).st_mode & 0o111 != 0
        return m
    ma, mb = modes(a), modes(b)
    diffs += ['mode differs: %s' % f for f in sorted(set(ma) & set(mb)) if ma[f] != mb[f]]
    return diffs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--index-only', action='store_true')
    ap.add_argument('--against')
    ap.add_argument('--keep')
    a = ap.parse_args()
    errs, entries = check_index(HERE)
    for e in errs:
        print('series-check: ' + e)
    if errs:
        print('series-check: FAIL (%d)' % len(errs))
        return 1
    if a.index_only:
        print('series-check: series, groups and INDEX.tsv agree (%d patches)' % len(entries))
        return 0
    tb, version = tarball(HERE)
    work = a.keep or tempfile.mkdtemp(prefix='sg-series-check-', dir=os.environ.get('TMPDIR', '/var/tmp'))
    os.makedirs(work, exist_ok=True)
    try:
        new, bad, offsets = apply(os.path.join(HERE, 'patches'), entries, tb, version, os.path.join(work, 'new'), True)
        for b in bad:
            print('series-check: ' + b)
        if bad:
            print('series-check: FAIL: the series does not apply cleanly to Wine %s' % version)
            return 1
        print('series-check: %d patches apply to Wine %s with no fuzz (%d hunks at an offset)'
              % (len(entries), version, offsets))
        if a.against:
            old = os.path.join(work, 'against')
            os.makedirs(old)
            arch = subprocess.run(['git', '-C', HERE, 'archive', a.against, 'patches', 'wine-version'],
                                  capture_output=True, check=True).stdout
            subprocess.run(['tar', '-C', old, '-xf', '-'], input=arch, check=True)
            otb, oversion = tarball(old)
            oentries = [e for _, e, _ in read_series(open(os.path.join(old, 'patches', 'series')).read())]
            otree, obad, _ = apply(os.path.join(old, 'patches'), oentries, otb, oversion, os.path.join(old, 'tree'), False)
            if obad:
                print('series-check: %s\'s own series does not apply: %s' % (a.against, obad[0]))
                return 1
            diffs = compare(new, otree)
            for d in diffs[:200]:
                print('series-check: ' + d.replace(work + '/', ''))
            if diffs:
                print('series-check: FAIL: %d differences from %s\'s tree' % (len(diffs), a.against))
                return 1
            print('series-check: the tree is byte-identical to %s\'s (%d patches there), file modes included'
                  % (a.against, len(oentries)))
        return 0
    finally:
        if not a.keep:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
