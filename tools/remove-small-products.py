"""Retire les 25 produits a limite datafield 32 768 o du manifeste (§44 : le champ
ne peut pas s'y executer, mesure des sondes §44). Ecrit en LF, comme le fichier en
tete — une seule passe ligne par ligne, pas de raccourcis sur les fins de ligne."""
import io
import re

SMALL = {
    'd2air', 'enduro', 'fenix6', 'fenix6s', 'fenixchronos', 'fr245', 'fr55',
    'instinct2', 'instinct2s', 'instinct2x', 'instinct3solar45mm',
    'instinctcrossover', 'instincte40mm', 'instincte45mm',
    'legacyherocaptainmarvel', 'legacyherofirstavenger',
    'legacysagadarthvader', 'legacysagarey', 'venud', 'venusq', 'venusqm',
    'vivoactive3m', 'vivoactive3mlte', 'vivoactive4', 'vivoactive4s',
}

P = 'manifest.xml'
s = io.open(P, encoding='utf-8', newline='').read().replace('\r\n', '\n')
out, removed = [], 0
for line in s.split('\n'):
    m = re.match(r' *<iq:product id="([a-z0-9]+)"/>$', line)
    if m and m.group(1) in SMALL:
        removed += 1
        continue
    out.append(line)
assert removed == len(SMALL), removed
kept = [l for l in out if '<iq:product id=' in l]
assert len(kept) == 114, len(kept)
io.open(P, 'w', encoding='utf-8', newline='\n').write('\n'.join(out))
print('%d produits retires, %d au manifeste' % (removed, len(kept)))
