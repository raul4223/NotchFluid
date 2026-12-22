#!/usr/bin/env python3
"""Grava o .DS_Store de um volume montado: tamanho da janela, posição dos ícones e fundo.
Escreve o formato direto (o Finder só lê), sem precisar controlar o Finder nem instalar pacotes.
Uso: dmg-layout.py /Volumes/NotchFluid"""
import ctypes as C, os, plistlib, struct, sys

WINDOW, ICON = (660, 440), 112
PLACES = {'NotchFluid.app': (165, 215), 'Applications': (495, 215)}
HIDDEN = {'.background': (165, 900), '.DS_Store': (330, 900), '.VolumeIcon.icns': (495, 900), '.fseventsd': (660, 900)}

def alias(path):
    """Registro de alias do fundo, criado pelo próprio macOS."""
    cs = C.CDLL('/System/Library/Frameworks/CoreServices.framework/CoreServices')
    ref, h, d = C.create_string_buffer(80), C.c_void_p(), C.c_ubyte()
    cs.GetAliasSize.restype = C.c_long; cs.GetAliasSize.argtypes = [C.c_void_p]
    if cs.FSPathMakeRef(path.encode(), ref, C.byref(d)) or cs.FSNewAlias(None, ref, C.byref(h)): sys.exit('alias do fundo falhou')
    return C.string_at(C.cast(h, C.POINTER(C.c_void_p))[0], cs.GetAliasSize(h))

def records(vol):
    icvp = dict(viewOptionsVersion=1, backgroundType=2, backgroundImageAlias=alias(vol + '/.background/background.tiff'),
                backgroundColorRed=1.0, backgroundColorGreen=1.0, backgroundColorBlue=1.0, gridOffsetX=0.0, gridOffsetY=0.0, gridSpacing=100.0,
                arrangeBy='none', showIconPreview=True, showItemInfo=False, labelOnBottom=True, textSize=13.0, iconSize=float(ICON), scrollPositionX=0.0, scrollPositionY=0.0)
    bwsp = dict(ShowStatusBar=False, ShowToolbar=False, ShowTabView=False, ShowPathbar=False, ShowSidebar=False, ContainerShowSidebar=False,
                PreviewPaneVisibility=False, SidebarWidth=0, WindowBounds='{{240, 160}, {%d, %d}}' % (WINDOW[0], WINDOW[1] + 28))
    blob = lambda b: b'blob' + struct.pack('>I', len(b)) + b
    pl = lambda d: blob(plistlib.dumps(d, fmt=plistlib.FMT_BINARY))
    r = [('.', b'bwsp', pl(bwsp)), ('.', b'icvp', pl(icvp)), ('.', b'icvl', b'typeicnv'), ('.', b'vSrn', b'long' + struct.pack('>I', 1))]
    for n, (x, y) in {**PLACES, **HIDDEN}.items(): r.append((n, b'Iloc', blob(struct.pack('>II', x, y) + b'\xff' * 6 + b'\0\0')))
    r.sort(key=lambda t: (t[0].lower(), t[1]))
    return [struct.pack('>I', len(n)) + n.encode('utf-16-be') + k + v for n, k, v in r]

def store(recs):
    free = {i: [] for i in range(32)}; free[31] = [0]
    def alloc(size):                                   # alocador "buddy" do formato
        w = max(5, (size - 1).bit_length()); k = next(i for i in range(w, 32) if free[i]); at = free[k].pop(0)
        while k > w: k -= 1; free[k].append(at + (1 << k))
        return at | w
    alloc(32)                                          # cabeçalho
    leaf = struct.pack('>II', 0, len(recs)) + b''.join(recs)
    assert len(leaf) <= 4096, 'registros demais para uma página'
    info_at, head_at, leaf_at = alloc(2048), alloc(20), alloc(4096)
    info = struct.pack('>II', 3, 0) + struct.pack('>256I', info_at, head_at, leaf_at, *[0] * 253) + struct.pack('>IB4sI', 1, 4, b'DSDB', 1)
    for i in range(32): info += struct.pack('>I', len(free[i])) + b''.join(struct.pack('>I', o) for o in sorted(free[i]))
    out = bytearray(4 + max((a & ~31) + (1 << (a & 31)) for a in (info_at, head_at, leaf_at)))
    def put(at, b): o = 4 + (at & ~31); out[o:o + len(b)] = b
    out[:4] = struct.pack('>I', 1); off = info_at & ~31
    out[4:36] = b'Bud1' + struct.pack('>III', off, 1 << (info_at & 31), off) + bytes.fromhex('0000100c0000008700002000b0000000')[:16]
    put(info_at, info); put(head_at, struct.pack('>5I', 2, 0, len(recs), 1, 4096)); put(leaf_at, leaf)
    return bytes(out)

if __name__ == '__main__':
    vol = sys.argv[1].rstrip('/')
    open(vol + '/.DS_Store', 'wb').write(store(records(vol)))
