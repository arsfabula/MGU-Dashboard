"""Compile chaque produit déclaré par le manifest et rends compte de la place.

C'est la preuve de publication : un champ de données doit tenir dans la mémoire
réservée au type d'app « datafield » de chaque montre, et cette réserve va de
32 768 o (enduro, fr55, venus…) à 1 Mo (Edge). Le chiffre comparé est la ligne
`Total:` de `--build-stats`, le même que le compilateur affiche dans son erreur
« PRG generated exceeds the memory limit of app type 'datafield' … : N bytes
used out of M available ».

    python tools/memory-audit.py --out %TEMP%\\gate.csv

Sortie : une ligne par produit, `produit,statut,taille,limite,note`, où statut
est `ok`, `DEPASSE` ou `ECHEC-COMPILE`. ~15 min pour 139 produits : à lancer en
arrière-plan. `tools/memory-gate.py` en fait la liste des exclusions du jungle.
"""
import argparse
import csv
import io
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

IQ = '{http://www.garmin.com/xml/connectiq}'
OVER = re.compile(r"exceeds the memory limit of app type '\w+' for device id '(\w+)': (\d+) bytes used out of (\d+) available")
TOTAL = re.compile(r'Total: (\d+) bytes')


def default_sdk():
    root = os.path.join(os.environ['APPDATA'], 'Garmin', 'ConnectIQ', 'Sdks')
    sdks = sorted(d for d in os.listdir(root) if d.startswith('connectiq-sdk-'))
    if not sdks:
        raise SystemExit('aucun SDK trouvé dans %s' % root)
    return os.path.join(root, sdks[-1])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--sdk', default=default_sdk())
    ap.add_argument('--manifest', default='manifest.xml')
    ap.add_argument('--jungle', default='monkey.jungle')
    ap.add_argument('--key', default='developer_key.der')
    ap.add_argument('--out', required=True)
    ap.add_argument('--only', help='n auditer que ces produits (séparés par des virgules)')
    args = ap.parse_args()

    monkeyc = os.path.join(args.sdk, 'bin', 'monkeyc.bat')
    root = ET.parse(args.manifest).getroot()
    products = sorted(p.get('id') for p in root.iter(IQ + 'product'))
    if args.only:
        wanted = set(args.only.split(','))
        products = [p for p in products if p in wanted]
    probe = args.out + '.probe.prg'

    n_over = n_failed = 0
    with io.open(args.out, 'w', encoding='utf-8', newline='') as fh:
        w = csv.writer(fh)
        for i, product in enumerate(products):
            r = subprocess.run([monkeyc, '-d', product, '-f', args.jungle, '-y', args.key,
                                '--build-stats', '0', '-o', probe],
                               capture_output=True, text=True, cwd=os.getcwd())
            out = (r.stdout or '') + (r.stderr or '')
            m = OVER.search(out)
            t = TOTAL.search(out)
            if m:
                n_over += 1
                w.writerow([product, 'DEPASSE', m.group(2), m.group(3), ''])
                print('%-24s DEPASSE %s/%s' % (product, m.group(2), m.group(3)), flush=True)
            elif t:
                w.writerow([product, 'ok', t.group(1), '', ''])
            else:
                n_failed += 1
                note = ' | '.join(l for l in out.splitlines() if 'ERROR' in l)[:180]
                w.writerow([product, 'ECHEC-COMPILE', '', '', note])
                print('%-24s ECHEC: %s' % (product, note), flush=True)
            if (i + 1) % 25 == 0:
                print('... %d/%d' % (i + 1, len(products)), flush=True)
    print('%d produits, %d depassent, %d echecs -> %s' % (len(products), n_over, n_failed, args.out))
    return 1 if (n_over or n_failed) else 0


if __name__ == '__main__':
    sys.exit(main())
