"""Preuve de complétude du bloc ANT+ exclu.

Toute déclaration top-level des fichiers ANT+ (`source/Ant*.mc`, sauf la variante
vide `AntBridgeNo.mc`) doit porter l'annotation `(:antx)` — seule ou avec `:test`.
Un oubli ne se voit pas à la compilation : il part dans les produits où tout le
reste du bloc est pourtant exclu, et il y occupe de la place. C'est exactement
comme ça que `_speed` (AntPages.mc) a été trouvé, dans un `.prg.debug.xml` d'enduro.

La liste des fichiers n'est pas écrite à la main : c'est `source/Ant*.mc`. Un
quatrième fichier ANT+ est donc vérifié dès qu'il existe — c'est la raison d'être
de cet outil, pas sa première version.

    python tools/ant-annotations-check.py

Sort 1 et nomme chaque déclaration oubliée. Les méthodes ne sont pas vérifiées :
elles suivent l'annotation de leur classe.
"""
import glob
import io
import os
import re
import sys

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'source')
STUB = 'AntBridgeNo.mc'          # la variante :noantx, elle doit l'être
KIND = r'(?:class|const|function|mixin|enum)'
BARE = re.compile(r'^%s\s' % KIND)                     # déclaration non annotée
INLINE = re.compile(r'^\(:[^)]*\)\s*%s\s' % KIND)      # annotation sur la même ligne
STANDALONE = re.compile(r'^\(:[^)]*\)\s*$')            # annotation sur sa propre ligne


def covers(annotation_line, line, want):
    """L'annotation qui couvre cette déclaration porte-t-elle `want`
    (« antx » ou « noantx ») ? `(?<!no)` empêche « antx » de se lire dans « noantx »."""
    m = re.search(r'\(:[^)]*\)', line) if INLINE.match(line) else None
    if m is None:
        if annotation_line is None or not STANDALONE.match(annotation_line):
            return False
        m = re.search(r'\(:[^)]*\)', annotation_line)
    return m is not None and re.search(r'(?<!no)%s' % want, m.group(0)) is not None


def declaration_annotation(lines, i):
    """L'annotation qui précède une déclaration non annotée (commentaires sautés)."""
    j = i - 1
    while j >= 0 and (not lines[j].strip() or lines[j].strip().startswith(('//', '/*', '*'))):
        j -= 1
    return lines[j] if j >= 0 else None


def check_file(path, want):
    """Renvoie (fichier, nombre couvert, oublis) pour l'annotation attendue."""
    lines = io.open(path, encoding='utf-8', newline='').read().replace('\r\n', '\n').split('\n')
    name = os.path.basename(path)
    ok, bad = 0, []
    for i, line in enumerate(lines):
        if not (BARE.match(line) or INLINE.match(line)):
            continue
        if covers(declaration_annotation(lines, i), line, want):
            ok += 1
        else:
            bad.append('%s:%d %s' % (name, i + 1, line.strip()[:60]))
    return name, ok, bad


def main():
    files = sorted(glob.glob(os.path.join(SRC, 'Ant*.mc')))
    if not files:
        print('aucun fichier ANT+ trouvé dans %s' % SRC)
        return 1
    misses = []
    for path in files:
        stub = os.path.basename(path) == STUB
        name, ok, bad = check_file(path, 'noantx' if stub else 'antx')
        print('%-16s déclarations couvertes: %-3d (%s)'
              % (name, ok, ':noantx' if stub else ':antx'))
        misses += bad
    if misses:
        print('sans annotation:')
        for m in misses:
            print('  ' + m)
        return 1
    print('OK — %d fichiers, aucune déclaration top-level sans annotation' % len(files))
    return 0


if __name__ == '__main__':
    sys.exit(main())
