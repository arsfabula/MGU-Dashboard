"""Complétude des ids de chaines par langue : toute id de resources/strings.xml
doit exister dans chaque langue declaree au manifest (deu/fre/ita), sinon le
compilateur avertit « String id ... undefined for language ... » et l'appareil
melange deux langues dans le meme menu."""
import io
import re
import sys

base = set(re.findall(r'<string id="(\w+)"',
                      io.open('resources/strings.xml', encoding='utf-8').read()))
bad = 0
for lang in ('resources-deu', 'resources-fre', 'resources-ita'):
    have = set(re.findall(r'<string id="(\w+)"',
                          io.open(lang + '/strings.xml', encoding='utf-8').read()))
    missing, extra = sorted(base - have), sorted(have - base)
    print('%-14s manquants: %s  en trop: %s'
          % (lang, ' '.join(missing) or 'aucun', ' '.join(extra) or 'aucun'))
    bad += len(missing) + len(extra)
sys.exit(1 if bad else 0)
