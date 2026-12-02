"""Preuve de complétude : toute déclaration top-level des trois fichiers ANT+
doit porter l'annotation `(:antx)` (seule ou avec `:test`)."""
import io
import re

SRC = r'C:\Users\greg\git\ebike-df\source'
FILES = ['AntBridge.mc', 'AntChannel.mc', 'AntPages.mc']
DECL = re.compile(r'^(class|const|function)\s')
ANN = re.compile(r'^\(:[^\n]*antx[^\n]*\)\s*$')
ANN_INLINE = re.compile(r'^\(:[^\n]*antx[^\n]*\)\s+(class|const|function)\s')

bad = []
for name in FILES:
    lines = io.open(SRC + '\\' + name, encoding='utf-8').read().split('\n')
    n_ok = 0
    for i, line in enumerate(lines):
        if ANN_INLINE.match(line):
            n_ok += 1
            continue
        if not DECL.match(line):
            continue
        j = i - 1
        while j >= 0 and (not lines[j].strip() or lines[j].strip().startswith(('//', '/*', '*'))):
            j -= 1
        if j >= 0 and ANN.match(lines[j]):
            n_ok += 1
        else:
            bad.append('%s:%d %s' % (name, i + 1, line.strip()[:60]))
    print('%-14s declarations antx: %d' % (name, n_ok))
print('sans annotation:', bad if bad else 'aucune')
raise SystemExit(1 if bad else 0)
