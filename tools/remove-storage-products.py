"""Retire les 4 produits dont la capacite de stockage d'app (app_storage_capacity
de la table du SDK) est plus petite que leur .prg mesure (§44 suite, decision du
partenaire 2026-12-02) : descentmk1, gpsmap66, gpsmap67, montana7xx — 131 072 o
de place pour des binaires de 165 820 a 175 004 o. Ils compilent (limite
datafield 131 072 o) mais l'appareil ne peut pas les installer.

Le controle est depuis dans memory-gate.py (--check rouge) ; ce script n'est que
la trace du retrait, avec ses comptes d'assertion."""
import io
import re

RETIRES = {'descentmk1', 'gpsmap66', 'gpsmap67', 'montana7xx'}

P = 'manifest.xml'
s = io.open(P, encoding='utf-8', newline='').read().replace('\r\n', '\n')
out, removed = [], 0
for line in s.split('\n'):
    m = re.match(r' *<iq:product id="([a-z0-9]+)"/>$', line)
    if m and m.group(1) in RETIRES:
        removed += 1
        continue
    out.append(line)
assert removed == len(RETIRES), removed
kept = [l for l in out if '<iq:product id=' in l]
assert len(kept) == 110, len(kept)
io.open(P, 'w', encoding='utf-8', newline='\n').write('\n'.join(out))
print('%d produits retires, %d au manifeste' % (removed, len(kept)))
