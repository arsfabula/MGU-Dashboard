"""Génère le bloc d'exclusions ANT+ du monkey.jungle, et vérifie le manifeste.

Deux données, pas d'opinion :

* la table du SDK — `com/garmin/monkeybrains/devices/devices.xml` dans
  `monkeybrains.jar` — porte `<app id="datafield" memory_limit="..."/>` par
  produit : c'est la contrainte, et elle explique le pourquoi ;
* l'audit des produits (`tools/memory-audit.py`) porte la taille réellement
  atteinte par CE binaire sur CE produit. Les mêmes sources font 34 867 o sur
  enduro et 25 296 o sur instincte40mm : la table seule ne dit pas qui passe.
  Le bloc exclut les produits mesurés trop grands, pas ceux qui ont une petite
  limite.

    python tools/memory-audit.py --bridge --out %TEMP%\\gate.csv   # la taille AVEC pont
    python tools/memory-gate.py --audit %TEMP%\\gate.csv --write
    python tools/memory-gate.py --audit %TEMP%\\gate.csv --check
    # POSIX : meme commande avec --out /tmp/opencode/gate.csv (SDK sous
    # ~/.Garmin/ConnectIQ/Sdks, detecte automatiquement)

Le check est rouge si un produit à limite datafield <= 32 768 o est au manifeste :
mesure §44, sur ces produits le VM consomme deja ~11 771 o de la reserve avant la
premiere allocation de l'app (sonde de 20 997 o = OOM au premier println), et nos
sources sans pont en font 26 049 — « Failed loading application », sans jamais
atteindre initialize(). Un tel produit ne peut pas heberger CE champ : il doit
sortir du manifeste, aucune exclusion de compilation n'y change rien.
Le check signale aussi, à partir de l'audit, les produits ou la marge entre la
limite et la taille mesuree passerait sous VM_HEADROOM (12 288 o, le 11 771 o
mesure plus la marge) : la taille de compilation n'est pas le budget d'execution.

À rejouer après tout changement de SDK, de source ou de liste de produits
(docs/BUILD.md). Un produit à petite limite qui passe aujourd'hui est rappelé en
commentaire : il garde son pont, mais c'est là que la place manquera en premier.
"""
import argparse
import io
import os
import re
import sys
import time
import zipfile
import xml.etree.ElementTree as ET

MANIFEST = 'manifest.xml'
MARK_BEGIN = '# >>> memory-gate'
MARK_END = '# <<< memory-gate'
DEVICES_IN_JAR = 'com/garmin/monkeybrains/devices/devices.xml'
IQ = '{http://www.garmin.com/xml/connectiq}'
SMALL_LIMIT = 32768
# Le VM d'un produit à 32 768 o consommmait deja 11 771 o de la reserve avant la
# premiere allocation d'app (mesure §44 : sonde de 20 997 o de code+data, OOM au
# premier println). 12 288 = ce chiffre avec une marge de 512 o : en dessous, un
# produit compile mais ne s'executera pas.
VM_HEADROOM = 12288


def default_sdk():
    """Le SDK Connect IQ le plus récent installé (les noms de dossiers sont datés)."""
    # Windows : %APPDATA%\Garmin\ConnectIQ\Sdks ; POSIX : ~/.Garmin/ConnectIQ/Sdks
    if os.name == 'nt':
        root = os.path.join(os.environ['APPDATA'], 'Garmin', 'ConnectIQ', 'Sdks')
    else:
        root = os.path.join(os.path.expanduser('~'), '.Garmin', 'ConnectIQ', 'Sdks')
    sdks = sorted(d for d in os.listdir(root) if d.startswith('connectiq-sdk-'))
    if not sdks:
        raise SystemExit('aucun SDK trouvé dans %s' % root)
    return os.path.join(root, sdks[-1])


def manifest_products(path):
    root = ET.parse(path).getroot()
    return sorted(p.get('id') for p in root.iter(IQ + 'product'))


def datafield_limits(sdk_dir):
    """{produit: limite datafield} — la contrainte, lue dans la table du compilateur."""
    jar = os.path.join(sdk_dir, 'bin', 'monkeybrains.jar')
    src = zipfile.ZipFile(jar).read(DEVICES_IN_JAR).decode('utf-8', 'replace')
    src = re.sub(r'<!DOCTYPE[^>]*>', '', src, count=1)
    limits = {}
    for device in ET.fromstring(src).iter('device'):
        for app in device.iter('app'):
            if app.get('id') == 'datafield':
                limits[device.get('id')] = int(app.get('memory_limit'))
    return limits


def storage_limits(sdk_dir):
    """{produit: capacite de stockage d'app} — la place ou l'appareil doit LOGER le
    .prg, distincte de la memoire d'execution. Un .prg plus gros ne s'installe pas
    (mesure §44: descentmk1 165 820 o pour 131 072 o de capacite)."""
    jar = os.path.join(sdk_dir, 'bin', 'monkeybrains.jar')
    src = zipfile.ZipFile(jar).read(DEVICES_IN_JAR).decode('utf-8', 'replace')
    src = re.sub(r'<!DOCTYPE[^>]*>', '', src, count=1)
    limits = {}
    for device in ET.fromstring(src).iter('device'):
        for cap in device.iter('app_storage_capacity'):
            if cap.text and device.get('id') not in limits:
                limits[device.get('id')] = int(cap.text)
    return limits


def measured(audit_path):
    """Le résultat de memory-audit.py : (dépassants, échecs, tailles code+data,
    tailles de .prg)."""
    over, failed, sizes, prgs = [], [], {}, {}
    for line in io.open(audit_path, encoding='utf-8'):
        row = line.strip().split(',')
        if len(row) < 2:
            continue
        product, status = row[0], row[1]
        if status == 'DEPASSE':
            over.append(product)
        elif status == 'ECHEC-COMPILE':
            failed.append(product)
        elif status == 'ok' and len(row) > 2 and row[2].isdigit():
            sizes[product] = int(row[2])
            if len(row) > 4 and row[4].startswith('prg='):
                prgs[product] = int(row[4][4:])
    return sorted(over), sorted(failed), sizes, prgs


def build_block(sdk_dir, products, limits, over, failed, sizes, storage, prgs, today, audit_path):
    """Le bloc à écrire, et le compte rendu de ce qu'il dit."""
    small = [p for p in products if limits.get(p, 1 << 30) <= SMALL_LIMIT]
    thin = [p for p in products
            if p not in small and p in limits and p in sizes
            and limits[p] - sizes[p] < VM_HEADROOM]
    # Un .prg plus gros que la capacite de stockage de l'appareil ne s'installe
    # pas, meme si tout compile (§44: descentmk1 165 820 o pour 131 072 o).
    nostore = [p for p in products if p in prgs and p in storage and prgs[p] > storage[p]]
    unknown = [p for p in products if p not in limits]
    lines = [
        MARK_BEGIN,
        '# genere le %s par tools/memory-gate.py — SDK %s, audit %s'
        % (today, os.path.basename(sdk_dir.rstrip(os.sep)), os.path.basename(audit_path)),
        '# Les produits ci-dessous sont MESURES trop grands pour leur limite memoire du type',
        "# d'app « datafield » (memory-audit.py) : le bloc ANT+ (:antx) est exclu de leur",
        '# compilation, la variante vide (source/AntBridgeNo.mc, :noantx) est exclue ailleurs.',
    ]
    if small:
        lines.append("# ALERTE, limite datafield <= %d octets au manifeste — le champ ne peut pas" % SMALL_LIMIT)
        lines.append('# s\'y executer (§44), ces produits doivent sortir du manifeste :')
        lines.append('#   %s' % ' '.join('%s=%d' % (p, sizes.get(p, -1)) for p in small))
    if nostore:
        lines.append('# ALERTE, .prg plus gros que la capacite de stockage de l\'appareil — pas')
        lines.append('# installable, doit sortir du manifeste (§44) :')
        lines.append('#   %s' % ' '.join('%s=%d/%d' % (p, prgs[p], storage[p]) for p in nostore))
    if thin:
        lines.append("# ALERTE, marge sous la limite inferieure a %d octetes (reserve du VM," % VM_HEADROOM)
        lines.append('# mesuree 11 771 o) : la place manque pour vivre, pas pour compiler :')
        lines.append('#   %s' % ' '.join('%s=%d/%d' % (p, sizes[p], limits[p]) for p in thin))
    if unknown:
        lines.append('# attention, sans table dans ce SDK : %s' % ' '.join(unknown))
    if failed:
        lines.append("# echecs de compilation a l'audit (a regler avant publication) : %s" % ' '.join(failed))
    lines.append('base.excludeAnnotations = noantx')
    for p in over:
        lines.append('%s.excludeAnnotations = antx' % p)
    lines.append(MARK_END)
    stats = {'exclus': len(over), 'petite_limite': len(small), 'marge_mince': len(thin),
             'sans_stockage': len(nostore), 'sans_table': len(unknown), 'echecs': len(failed)}
    return '\n'.join(lines), stats


def current_block(text):
    i = text.find(MARK_BEGIN)
    if i < 0:
        return None
    j = text.find(MARK_END, i)
    return None if j < 0 else text[i:j + len(MARK_END)]


def body_of(block_text):
    """Le bloc sans son entête daté : la date ne rend pas le bloc faux."""
    return block_text.split('\n')[1:]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--sdk', default=default_sdk())
    ap.add_argument('--jungle', default='monkey.jungle')
    ap.add_argument('--manifest', default=MANIFEST)
    ap.add_argument('--audit', required=True, help='CSV produit par tools/memory-audit.py')
    ap.add_argument('--today', default=time.strftime('%Y-%m-%d'),
                    help="date rappelée dans l'en-tête du bloc (défaut : aujourd'hui)")
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument('--write', action='store_true')
    mode.add_argument('--check', action='store_true')
    args = ap.parse_args()

    products = manifest_products(args.manifest)
    over, failed, sizes, prgs = measured(args.audit)
    limits = datafield_limits(args.sdk)
    want, stats = build_block(args.sdk, products, limits, over, failed, sizes,
                              storage_limits(args.sdk), prgs, args.today, args.audit)
    text = io.open(args.jungle, encoding='utf-8', newline='').read()
    have = current_block(text)

    # Le manifeste d'abord : un produit a petite limite, ou trop petit pour stocker
    # son propre .prg, n'est pas un probleme de compilation qu'on exclurait — c'est
    # un produit qui ne peut pas heberger le champ (§44). Le bloc ne peut rien pour lui.
    blocking = []
    if stats['petite_limite']:
        blocking.append('manifeste — des produits a limite datafield <= %d o, le champ ne peut pas '
                        's\'y executer (§44)' % SMALL_LIMIT)
    if stats['marge_mince']:
        blocking.append('marge sous la reserve du VM (< %d o) pour des produits mesures' % VM_HEADROOM)
    if stats['sans_stockage']:
        blocking.append('.prg plus grand que la capacite de stockage pour des produits mesures (§44)')

    if args.check:
        if have is None:
            print('ABSENT — aucun bloc memory-gate dans %s' % args.jungle)
            return 1
        if body_of(have) != body_of(want):
            print("PEIME — le bloc ne correspond plus à l'audit")
            for a, b in zip(body_of(have), body_of(want)):
                if a != b:
                    print('  jungle : %s' % a)
                    print('  attendu: %s' % b)
                    break
            return 1
        if blocking:
            for reason in blocking:
                print('ROUGE — %s' % reason)
            return 1
        print('OK — %(exclus)d produits exclus, %(petite_limite)d a petite limite, '
              '%(marge_mince)d a marge mince, %(sans_stockage)d sans stockage, '
              '%(echecs)d echecs, %(sans_table)d sans table' % stats)
        return 0

    body = text.replace(have, want) if have else text.rstrip('\r\n') + '\n\n' + want + '\n'
    io.open(args.jungle, 'w', encoding='utf-8', newline='').write(body)
    print('écrit — %(exclus)d produits exclus, %(petite_limite)d a petite limite, '
          '%(marge_mince)d a marge mince' % stats)
    return 1 if blocking else 0


if __name__ == '__main__':
    sys.exit(main())
