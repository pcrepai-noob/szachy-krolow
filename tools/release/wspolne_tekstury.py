#!/usr/bin/env python3
"""Rozpakowuje figury USDZ w gotowym pakiecie i zostawia po jednym egzemplarzu wspólnych tekstur.

Dane są przenoszone bez zmian. Figura, której tekstura ma tę samą nazwę co cudza, ale inną
zawartość, zostaje w USDZ. Użycie: wspolne_tekstury.py <katalog z plikami usdz> [...]
Skrypt działa na pakiecie aplikacji, nigdy na Assets-private.
"""
import collections, hashlib, os, sys, zipfile

def model(z):
    names = [n for n in z.namelist() if n.endswith('.usdc')]
    return names[0] if len(names) == 1 and '/' not in names[0] else None

for folder in sys.argv[1:]:
    assert '.app/' in os.path.abspath(folder) + '/', 'tylko pakiet aplikacji'
    files = sorted(f for f in os.listdir(folder) if f.endswith('.usdz'))
    textures, versions = {}, collections.defaultdict(collections.Counter)
    for f in files:
        with zipfile.ZipFile(os.path.join(folder, f)) as z:
            textures[f] = {n: hashlib.sha256(z.read(n)).hexdigest() for n in z.namelist() if not n.endswith('.usdc')}
            for n, h in textures[f].items():
                assert '..' not in n and not n.startswith('/')
                versions[n][h] += 1
    shared = {n: c.most_common(1)[0][0] for n, c in versions.items()}
    before = after = kept = 0
    for f in files:
        path = os.path.join(folder, f)
        before += os.path.getsize(path)
        with zipfile.ZipFile(path) as z:
            root = model(z)
            if not root or any(shared[n] != h for n, h in textures[f].items()):
                kept += 1
                after += os.path.getsize(path)
                continue
            for n in textures[f]:
                target = os.path.join(folder, n)
                if not os.path.exists(target):
                    os.makedirs(os.path.dirname(target), exist_ok=True)
                    with open(target, 'wb') as out: after += out.write(z.read(n))
            with open(path[:-1] + 'c', 'wb') as out: after += out.write(z.read(root))
        os.remove(path)
    print(f'{os.path.basename(folder)}: {before / 1e6:.0f} -> {after / 1e6:.0f} MB, bez zmian {kept} z {len(files)}')
