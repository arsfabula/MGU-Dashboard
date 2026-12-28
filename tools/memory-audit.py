"""Compile chaque produit déclaré par le manifest et rends compte de la place.

C'est la preuve de publication : un champ de données doit tenir dans la mémoire
réservée au type d'app « datafield » de chaque montre, et cette réserve va de
32 768 o (enduro, fr55, venus…) à 262 144 o (epix2pro51mm) — le « 1 Mo » que
portent certaines tables du SDK est la limite du type widget, pas datafield.
Le chiffre comparé est la ligne `Total:` de `--build-stats`, le même que le
compilateur affiche dans son erreur « PRG generated exceeds the memory limit of
app type 'datafield' … : N bytes used out of M available ».

Attention, ce chiffre est la gate de COMPILATION, pas le budget d'exécution : la
réserve doit aussi loger le VM et le tas de l'app (§44, mesuré ~11,8 ko sur un
produit à 32 768 o). `tools/memory-gate.py` applique ce second seuil.

    python tools/memory-audit.py --out %TEMP%\\gate.csv
    # POSIX : python tools/memory-audit.py --out /tmp/opencode/gate.csv

Sortie : une ligne par produit, `produit,statut,taille,limite,note`, où statut
est `ok`, `DEPASSE` ou `ECHEC-COMPILE`. ~15 min pour 139 produits : à lancer en
arrière-plan. `tools/memory-gate.py` en fait la liste des exclusions du jungle.

Deux questions, deux façons de lancer l'outil :

* « tout tient-il chez nous, tel que publié ? » — l'audit normal, avec le bloc
  d'exclusions du jungle ; la preuve de publication, elle doit sortir 0 dépassement ;
* « quels produits ne tiendraient PAS avec le pont ? » — `--bridge` : le bloc est
  retiré pour la durée de l'audit (tous les produits compilent le pont), et le CSV
  rendu est exactement la liste que `memory-gate.py` doit écrire. C'est la seule
  façon de savoir ce que deviendrait un produit exclu : sa taille actuelle, mesurée
  sans le pont, ne dit rien de sa taille avec.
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
PRG_SIZE = re.compile(r'Total PRG Size: (\d+) bytes')


def default_sdk():
    # Windows : %APPDATA%\Garmin\ConnectIQ\Sdks ; POSIX : ~/.Garmin/ConnectIQ/Sdks
    if os.name == 'nt':
        root = os.path.join(os.environ['APPDATA'], 'Garmin', 'ConnectIQ', 'Sdks')
    else:
        root = os.path.join(os.path.expanduser('~'), '.Garmin', 'ConnectIQ', 'Sdks')
    sdks = sorted(d for d in os.listdir(root) if d.startswith('connectiq-sdk-'))
    if not sdks:
        raise SystemExit('aucun SDK trouvé dans %s' % root)
    return os.path.join(root, sdks[-1])


def bridge_jungle(jungle):
    """Copie du jungle sans les lignes `<produit>.excludeAnnotations = antx`.

    Le `base.excludeAnnotations = noantx` est gardé : sans lui les deux variantes
    de AntBridge seraient compilées ensemble (`Redefinition of '$.AntBridge'`).
    Le fichier est écrit à côté du jungle — les chemins d'un jungle sont relatifs
    à son propre dossier — et porté par .gitignore.
    """
    text = io.open(jungle, encoding='utf-8', newline='').read()
    stripped = re.sub(r'^[a-z0-9]+\.excludeAnnotations = antx\s*$', '', text, flags=re.M)
    path = os.path.join(os.path.dirname(os.path.abspath(jungle)), 'monkey.audit.jungle')
    io.open(path, 'w', encoding='utf-8', newline='').write(stripped)
    return path


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--sdk', default=default_sdk())
    ap.add_argument('--manifest', default='manifest.xml')
    ap.add_argument('--jungle', default='monkey.jungle')
    ap.add_argument('--key', default='developer_key.der')
    ap.add_argument('--out', required=True)
    ap.add_argument('--only', help='n auditer que ces produits (séparés par des virgules)')
    ap.add_argument('--chunk', help='ne traiter qu une part de la liste triee, « k/n » — '
                                    'utile ici : une commande de fond est arrêtée avant la fin '
                                    'd un audit complet, un morceau de ~3 min passe')
    ap.add_argument('--append', action='store_true', help='ajouter au CSV déjà écrit (chunks)')
    ap.add_argument('--bridge', action='store_true',
                    help="auditer la variante AVEC le pont pour tous les produits "
                         "(justifie le bloc d'exclusions du jungle)")
    args = ap.parse_args()

    # Windows : bin\monkeyc.bat ; POSIX : bin/monkeyc (choix par OS : les SDK
    # Linux embarquent aussi un .bat)
    if os.name == 'nt':
        monkeyc = os.path.join(args.sdk, 'bin', 'monkeyc.bat')
    else:
        monkeyc = os.path.join(args.sdk, 'bin', 'monkeyc')
    root = ET.parse(args.manifest).getroot()
    products = sorted(p.get('id') for p in root.iter(IQ + 'product'))
    if args.only:
        wanted = set(args.only.split(','))
        products = [p for p in products if p in wanted]
    if args.chunk:
        k, n = (int(x) for x in args.chunk.split('/'))
        width = -(-len(products) // n)                 # parts à peu près égales
        products = products[(k - 1) * width:k * width]
        print('chunk %d/%d : %d produits (%s…%s)' % (k, n, len(products), products[0], products[-1]))
    probe = args.out + '.probe.prg'
    jungle = bridge_jungle(args.jungle) if args.bridge else args.jungle

    n_over = n_failed = 0
    with io.open(args.out, 'a' if args.append else 'w', encoding='utf-8', newline='') as fh:
        w = csv.writer(fh)
        if not args.append:
            # Provenance : une ligne-commentaire, pas une ligne de données (le lecteur
            # de memory-gate.py saute les lignes à moins de 2 champs).
            w.writerow(['#jungle=%s%s' % (jungle, ' AVEC PONT' if args.bridge else '')])
        for i, product in enumerate(products):
            # Un « A critical error has occurred » du compilateur a été observé, puis
            # reproduit en succès sur le même produit et le même arbre (instincte40mm,
            # 2026-12-02) : c'est un plantage transitoire, pas un état du code. Une
            # seule reprise, et l'échec n'est retenu que s'il se répète.
            for attempt in (1, 2):
                r = subprocess.run([monkeyc, '-d', product, '-f', jungle, '-y', args.key,
                                    '--build-stats', '0', '-o', probe],
                                   capture_output=True, text=True, cwd=os.getcwd())
                out = (r.stdout or '') + (r.stderr or '')
                if OVER.search(out) or TOTAL.search(out) or 'ERROR:' not in out:
                    break
                if attempt == 1:
                    print('%-24s reprise (plantage du compilateur)' % product, flush=True)
            m = OVER.search(out)
            t = TOTAL.search(out)
            p = PRG_SIZE.search(out)
            if m:
                n_over += 1
                w.writerow([product, 'DEPASSE', m.group(2), m.group(3),
                            'prg=%s' % (p.group(1) if p else '')])
                fh.flush()  # un arrêt en cours d'audit laisse ce qui est mesuré
                print('%-24s DEPASSE %s/%s' % (product, m.group(2), m.group(3)), flush=True)
            elif t:
                w.writerow([product, 'ok', t.group(1), '',
                            'prg=%s' % (p.group(1) if p else '')])
                fh.flush()
            else:
                n_failed += 1
                note = ' | '.join(l for l in out.splitlines() if 'ERROR' in l)[:180]
                w.writerow([product, 'ECHEC-COMPILE', '', '', note])
                fh.flush()
                print('%-24s ECHEC: %s' % (product, note), flush=True)
            if (i + 1) % 25 == 0:
                print('... %d/%d' % (i + 1, len(products)), flush=True)
    print('%d produits, %d depassent, %d echecs -> %s' % (len(products), n_over, n_failed, args.out))
    return 1 if (n_over or n_failed) else 0


if __name__ == '__main__':
    sys.exit(main())
