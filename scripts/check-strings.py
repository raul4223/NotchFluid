#!/usr/bin/env python3
"""Confere as traduções: toda frase em L("…") precisa existir em cada Localizable.strings,
com o mesmo número de %@, e não pode sobrar texto com acento fora de L(…) nas telas."""
import glob, re, subprocess, json, sys

def literals(s):
    """(início, fim, chave) de cada string; \\(…) vira %@. Strings dentro de \\(…) também entram."""
    out, i, n = [], 0, len(s)
    esc = {'n': '\n', 't': '\t', '"': '"', '\\': '\\', "'": "'", '0': '\0', 'r': '\r'}
    def string(i):
        q = '"""' if s.startswith('"""', i) else '"'
        j, key = i + len(q), ''
        while not s.startswith(q, j):
            if s.startswith('\\(', j):
                j, d = j + 2, 1
                while d:
                    if s[j] == '"': j = string(j); continue
                    d += (s[j] == '(') - (s[j] == ')'); j += 1
                key += '%@'
            elif s[j] == '\\':
                key += esc.get(s[j + 1], s[j + 1]); j += 2
            else: key += s[j]; j += 1
        out.append((i, j + len(q), key)); return j + len(q)
    while i < n:
        if s.startswith('//', i): i = s.find('\n', i); i = n if i < 0 else i
        elif s.startswith('/*', i): i = s.find('*/', i) + 2
        elif s.startswith('#"', i): i = s.find('"#', i + 2) + 2
        elif s[i] == '"': i = string(i)
        else: i += 1
    return sorted(out)

if __name__ == '__main__':
    bad, used = 0, {}
    for f in sorted(glob.glob('Sources/**/*.swift', recursive=True)):
        s = open(f).read()
        for a, b, k in literals(s):
            line = f"{f}:{s.count(chr(10), 0, a) + 1}"
            if s[a - 2:a] == 'L(': used.setdefault(k, line)
            elif re.search('[À-ÿ]', k) and '/Views/' in f: print(f"sem L(): {line}  {k[:80]}"); bad += 1
    for t in glob.glob('Resources/*.lproj/Localizable.strings'):
        if 'pt-BR' in t: continue
        d = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', t]))
        for k, line in used.items():
            if k not in d: print(f"sem tradução em {t}: {line}  {k[:80]}"); bad += 1
        for k, v in d.items():
            if k.count('%@') != v.count('%@'): print(f"%@ diferente em {t}: {k[:80]}"); bad += 1
            if k not in used: print(f"sobrando em {t}: {k[:80]}")
    print(f"{len(used)} frases, {bad} problema(s)"); sys.exit(bad > 0)
