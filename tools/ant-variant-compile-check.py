"""Compile la variante SANS pont — meme apres le retrait des produits a 32 768 o.

La machine noantx est conservee comme assurance (§44) : elle doit donc rester
compilee et testee, sinon c'est du code mort non verifie. Or depuis le retrait,
plus aucun produit du manifest n'exclut « antx », et monkeyc refuse « enduro » :
« Target device id 'enduro' is not enabled in the application manifest file ».

Ce outil ecrit deux fichiers jetables (ignores) — un manifest qui remet deux
produits a 32 768 o, un jungle qui leur impose l'exclusion — et compile les tests
des deux variantes : « enduro » sans pont, « edge1060 » avec.

    python tools/ant-variant-compile-check.py
"""
import os
import subprocess
import sys

MANIFEST = 'manifest.xml'
TMP_MANIFEST = 'manifest.noantx-check.xml'
TMP_JUNGLE = 'monkey.noantx-check.jungle'
PRODUCTS = ['enduro', 'fr55']          # deux produits a 32 768 o, hors manifest


def default_sdk():
    # Windows : %APPDATA%\Garmin\ConnectIQ\Sdks ; POSIX : ~/.Garmin/ConnectIQ/Sdks
    if os.name == 'nt':
        root = os.path.join(os.environ['APPDATA'], 'Garmin', 'ConnectIQ', 'Sdks')
    else:
        root = os.path.join(os.path.expanduser('~'), '.Garmin', 'ConnectIQ', 'Sdks')
    sdks = sorted(d for d in os.listdir(root) if d.startswith('connectiq-sdk-'))
    return os.path.join(root, sdks[-1])


def monkeyc_of(sdk):
    # Windows : bin\monkeyc.bat ; POSIX : bin/monkeyc (script shell). Le choix se
    # fait par OS, pas par présence : les SDK Linux embarquent aussi un .bat.
    if os.name == 'nt':
        return os.path.join(sdk, 'bin', 'monkeyc.bat')
    return os.path.join(sdk, 'bin', 'monkeyc')


def scratch_dir():
    # Windows : %TEMP%\opencode ; POSIX : /tmp/opencode
    if os.name == 'nt':
        base = os.path.join(os.environ['TEMP'], 'opencode')
    else:
        base = os.path.join('/tmp', 'opencode')
    os.makedirs(base, exist_ok=True)
    return base


def main():
    sdk = default_sdk()
    monkeyc = monkeyc_of(sdk)

    with open(MANIFEST, encoding='utf-8') as fh:
        manifest = fh.read()
    anchor = '            <iq:product id="edge1050"/>\n'
    assert manifest.count(anchor) == 1, 'point d\'ancrage du manifest introuvable'
    for p in PRODUCTS:
        assert '<iq:product id="%s"/>' % p not in manifest, '%s est deja au manifest' % p
    extra = ''.join('            <iq:product id="%s"/>\n' % p for p in PRODUCTS)
    with open(TMP_MANIFEST, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(manifest.replace(anchor, anchor + extra))
    with open(TMP_JUNGLE, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write('project.manifest = %s\n' % TMP_MANIFEST)
        fh.write('base.excludeAnnotations = noantx\n')
        for p in PRODUCTS:
            fh.write('%s.excludeAnnotations = antx\n' % p)

    try:
        fails = 0
        for device, want in [('edge1060', 'avec pont'), ('enduro', 'sans pont')]:
            out = os.path.join(scratch_dir(), 'noantx-check-%s.iq' % device)
            r = subprocess.run([monkeyc, '-d', device, '-f', TMP_JUNGLE, '-t', '-l', '2',
                                '-y', 'developer_key.der', '-o', out],
                               capture_output=True, text=True, cwd=os.getcwd())
            log = (r.stdout or '') + (r.stderr or '')
            errs = [l.strip() for l in log.splitlines() if 'ERROR' in l][:4]
            built = os.path.exists(out) and os.path.getsize(out) > 0
            status = 'OK' if (built and not errs) else 'ROUGE'
            print('%-9s variante %s : %s (%s o)'
                  % (device, want, status, os.path.getsize(out) if built else 0))
            for e in errs:
                print('    %s' % e)
            fails += status == 'ROUGE'
        return 1 if fails else 0
    finally:
        for f in (TMP_MANIFEST, TMP_JUNGLE):
            if os.path.exists(f):
                os.remove(f)


if __name__ == '__main__':
    sys.exit(main())
