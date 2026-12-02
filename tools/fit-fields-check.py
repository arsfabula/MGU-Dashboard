"""Preuve P4 : un .fit d'activite porte-t-il bien les contributions MGU ?

Un .fit est juge par rapport a ce que la SOURCE declare, pas a une liste gravee
ici : les champs attendus sont lus dans source/EbikeFitContributor.mc (createField:
nom, MESG_TYPE, eventuel :nativeNum) et le nombre de fitField dans
resources/fitcontributions.xml. Si le code ajoute un champ, l'outil le demande.

Ce que le juge porte, par fichier .fit :
  identite   : file_id / device_info / developer_data_id (application_id + version)
               -> attribue le .fit a NOTRE app, pas a un captier tiers ;
  definitions: field_description (developer_data_index, field_name, native_field_num)
               -> c'est la preuve que l'app contribue au FIT. Elles sont PRESENTES
               meme pour un .prg copie a la main : §46 a mesure les 11 definitions
               sur tous les .fit d'Edge du 16/10 au 2/12. Ce qui manque en sideload
               est cote Garmin Connect seulement : la copie synchronisee ne reprend
               ni definitions ni valeurs tant que l'app n'est pas au catalogue.
               --expect-none sert a juger cette copie vide comme ce qu'elle est.
  valeurs    : un champ mappe sur un champ NATIF (:nativeNum, donc Cyclist Power /
               Cadence / Motor Power) peut porter sa valeur dans l'emplacement
               developpeur OU dans le champ natif (power / cadence / motor_power) :
               les deux sont mesures. Les fichiers actuels (2/12) ecrivent dans
               l'emplacement developpeur ; celui du 26/11 laissait le developpeur a 0
               et portait power/cadence reels. L'outil regarde les deux et dit lequel
               porte la valeur. Les autres champs (Assistance, Battery, Range, Avg *,
               Min Battery) n'ont que leur emplacement developpeur.

Usage :
    python tools/fit-fields-check.py <activity.fit> [...]
    --definitions-only  ne juge que les definitions (base temoin du 26/11, sortie
                        sans data, tout cas ou les valeurs ne sont pas attendues)
    --expect-none       attendu AUCUNE definition : juger la copie Garmin Connect
                        d'une app non publiee (§46), le cas attendu vide
Code de sortie : 0 si tous les fichiers passent, 1 sinon, 2 si un fichier n'est pas
lisible. fitparse (pip install fitparse) est requis. API : DataMessage.fields est une
liste d'objets .name/.value, pas un dict.

Temoin historique (a ne pas perdre de vue) : la sortie du 26/11
ebike-sandbox/t1-bikepower/logs/25205307891_ACTIVITY.fit porte les 11 definitions
avec les memes field_name que notre createField - elle passe en --definitions-only.
"""
import argparse
import io
import os
import re
import sys

SOURCE = 'source/EbikeFitContributor.mc'
FITXML = 'resources/fitcontributions.xml'

# createField -> le message FIT which carries it (mesgType constant -> fitparse message name)
MESG_OF_CONST = {
    'MESG_TYPE_RECORD': 'record',
    'MESG_TYPE_SESSION': 'session',
    'MESG_TYPE_LAP': 'lap',
}
# :nativeNum values in the source -> the native FIT field that carries the value
NATIVE_FIELD_OF_NUM = {7: 'power', 4: 'cadence', 82: 'motor_power'}


def expected_fields(root):
    """Champs attendus, lus dans la source : (nom, message, nom_du_champ_natif_ou_None)."""
    src = io.open(os.path.join(root, SOURCE), encoding='utf-8').read()
    out = []
    for call in re.findall(r'createField\((.*?)\)\s*;', src, re.S):
        name = re.search(r'"([^"]+)"', call)
        mesg = re.search(r'MESG_TYPE_(\w+)', call)
        if not (name and mesg):
            continue
        native = re.search(r':nativeNum\s*=>\s*([A-Za-z_0-9]+)', call)
        native_name = None
        if native:
            num = native.group(1)
            if not num.isdigit():  # NATIVE_RECORD_POWER etc. : resoudre depuis la source
                lit = re.search(r'const\s+%s\s*=\s*(\d+)' % re.escape(num), src)
                num = lit.group(1) if lit else ''
            native_name = NATIVE_FIELD_OF_NUM.get(int(num)) if num.isdigit() else None
        out.append((name.group(1), MESG_OF_CONST['MESG_TYPE_' + mesg.group(1)], native_name))
    declared = len(re.findall(r'<fitField id=',
                              io.open(os.path.join(root, FITXML), encoding='utf-8').read()))
    return out, declared


def values_of(fit, mesg, names):
    """Valeurs non nulles des champs `names` (noms litteraux du .fit) sur `mesg`."""
    got = {}
    for msg in fit.get_messages(mesg):
        for x in msg.fields:
            if x.name in names and x.value is not None and x.value != 0:
                got.setdefault(x.name, []).append(x.value)
    return got


def judge(path, wants, declared_count, expect_none, definitions_only):
    import fitparse
    try:
        fit = fitparse.FitFile(path)
    except Exception as exc:                       # noqa: BLE001 - le verdict est le sujet
        print('%s : ILLISIBLE (%s)' % (path, exc))
        return 2

    print('== %s' % path)
    for m in fit.get_messages('file_id'):
        d = {x.name: x.value for x in m.fields if x.value is not None}
        print('   appareil: %s/%s type=%s' % (d.get('manufacturer'), d.get('product'),
                                              d.get('type')))
    for m in fit.get_messages('developer_data_id'):
        d = {x.name: (','.join(str(v) for v in x.value) if isinstance(x.value, (bytes, tuple))
                      else x.value) for x in m.fields if x.value is not None}
        print('   contributeur: application_id=%s application_version=%s'
              % (d.get('application_id'), d.get('application_version')))

    defs = {}
    for m in fit.get_messages('field_description'):
        d = {x.name: x.value for x in m.fields if x.value is not None}
        defs[d.get('field_name')] = defs.get(d.get('field_name'), 0) + 1
    want_names = {}
    for name, _mesg, _native in wants:
        want_names[name] = want_names.get(name, 0) + 1

    print('   definitions: %d portees par le fichier pour %d attendues (%d fitField au XML)'
          % (sum(defs.values()), len(wants), declared_count))
    missing = [n for n, k in sorted(want_names.items()) if defs.get(n, 0) < k]
    if expect_none:
        ok = not defs
        print('   verdict definitions: %s'
              % ('aucune, comme attendu pour une copie Connect d une app non publiee (§46)'
                 if ok else 'AU MOINS UNE : ce fichier vient de l appareil, pas de Connect'))
        return 0 if ok else 1
    for name in sorted(want_names):
        print('      %-14s %d/%d %s'
              % (name, defs.get(name, 0), want_names[name],
                 'OK' if defs.get(name, 0) >= want_names[name] else 'MANQUANTE'))
    if missing:
        print('   verdict definitions: ECHEC — symptome §46 (sideload ? l\'app doit venir '
              'du store pour ecrire ses champs)')
        return 1
    print('   verdict definitions: OK — l\'app contribue bien au .fit')
    if definitions_only:
        return 0

    bad = []
    for name, mesg, native in wants:
        # Un champ mappe sur un champ natif porte sa valeur dans son emplacement
        # developpeur (fichiers actuels) ou dans le champ natif (fichier du 26/11) :
        # les deux sont mesures, on cherche aux deux et on dit ou elle est.
        places = [name] + ([native] if native else [])
        got = values_of(fit, mesg, places)
        vals = [v for vs in got.values() for v in vs]
        where = ' + '.join(sorted(got)) if got else (
            'developpeur/%s' % native if native else 'developpeur')
        if vals:
            print('      %-14s %-8s %s : %d valeurs, %s…%s'
                  % (name, mesg, where, len(vals), min(vals), max(vals)))
        else:
            print('      %-14s %-8s %s : AUCUNE VALEUR NON NULLE' % (name, mesg, where))
            bad.append(name)
    if bad:
        print('   verdict valeurs: ECHEC — %d champ(s) defini(s) sans valeur: %s'
              % (len(bad), ' '.join(sorted(set(bad)))))
        return 1
    print('   verdict valeurs: OK')
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('fits', nargs='+')
    ap.add_argument('--definitions-only', action='store_true')
    ap.add_argument('--expect-none', action='store_true')
    ap.add_argument('--root', default='.')
    args = ap.parse_args()

    wants, declared = expected_fields(args.root)
    if not wants:
        print('aucun createField trouve dans %s — relancer depuis la racine du depot'
              % SOURCE)
        return 2
    print('%d champs attendus (lus dans %s), %d fitField dans %s'
          % (len(wants), SOURCE, declared, FITXML))
    if declared != len(wants):
        print('ATTENTION: le XML declare un autre nombre de champs que le code')

    worst = 0
    for path in args.fits:
        code = judge(path, wants, declared, args.expect_none, args.definitions_only)
        worst = max(worst, code)
    return worst


if __name__ == '__main__':
    sys.exit(main())
