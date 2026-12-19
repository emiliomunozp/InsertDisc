"""Crea demo/DEMO.DIR: una película de Director 5 hecha desde cero, sin material de ningún juego.
Sirve para probar el motor (imagen, texto, clic, Lingo y sonido) sin tener un juego original.
Uso: python3 tools/make_demo.py"""
import math, os, struct
W, H = 640, 480
u16 = lambda *v: struct.pack('>%dH' % len(v), *[x & 0xffff for x in v])
u32 = lambda *v: struct.pack('>%dI' % len(v), *v)
rects = lambda t, l, b, r: u16(t, l, b, r)
chunks = []                                   # (etiqueta, datos)
def add(tag, d): chunks.append((tag, d)); return len(chunks) + 2   # 0-2: RIFX, imap, mmap
keys = []
def cast(tipo, nombre, esp, flags=0, hijo=None):
    n = bytes([len(nombre)]) + nombre.encode('cp1252')
    info = u32(20, 0, 0, flags, 0) + u16(2) + u32(0, 0, len(n)) + n
    i = add(b'CASt', u32(tipo, len(info), len(esp)) + info + esp)
    if hijo: keys.append((add(*hijo), i, hijo[0]))
    return i
def rgb(r, g, b): return (5 - r) * 36 + (5 - g) * 6 + (5 - b)      # cubo 6x6x6 de la paleta de Mac

# 1: un CD dibujado con fórmulas
N = 240; px = bytearray(N * N)
for y in range(N):
    for x in range(N):
        d = math.hypot(x - 119.5, y - 119.5); a = math.degrees(math.atan2(y - 119.5, x - 119.5)) % 180
        if d > 118: continue
        c = 255
        if d < 114:
            c = 246 + 1
            if 50 < d < 108: c = {1: rgb(5, 5, 0), 2: rgb(0, 5, 0), 3: rgb(0, 5, 5), 7: rgb(5, 0, 5)}.get(int(a // 18), c)
        if d < 40: c = 252
        if d < 32: c = 245
        if d < 16: c = 255
        px[y * N + x] = c
def empaquetar(b):                            # PackBits solo con tramos literales
    return b''.join(bytes([len(b[i:i+128]) - 1]) + b[i:i+128] for i in range(0, len(b), 128))
bitmap = cast(1, 'disc', u16(0x8000 | N) + rects(0, 0, N, N) + bytes(8) + u16(N // 2, N // 2) + bytes([0, 8, 0, 0, 0, 0]), hijo=(b'BITD', empaquetar(px) if len(empaquetar(px)) < N * N else bytes(px)))
def texto(nombre, t, tam):
    t = t.encode('cp1252')
    st = u32(12, len(t), 22) + t + u16(1) + u32(0) + u16(tam + 4, tam, 3) + bytes([1, 0]) + u16(tam, 0, 0, 0)
    return cast(3, nombre, u16(0, 0, 1) + bytes(8) + rects(0, 0, 70, 560) + u16(70, 0, 0), hijo=(b'STXT', st))
t1 = texto('one', 'Click the disc', 36)
t2 = texto('two', 'It works! Click again', 36)
n = 11025; onda = bytes(int(128 + 90 * math.sin(i * 2 * math.pi * 880 / 22050) * (1 - i / n)) for i in range(n))
son = cast(6, 'ding', b'', 16, (b'snd ', u16(1, 1, 5, 0, 0, 1, 0x8051, 0) + u32(20) + u32(0, n, 22050 << 16, 0, 0) + bytes([0, 60]) + onda))
g1 = cast(11, '', u16(1)); g2 = cast(11, '', u16(1))

nombres = ['exitFrame', 'frame', 'go', 'mouseUp', 'puppetSound']
nt = b''.join(bytes([len(s)]) + s.encode() for s in nombres)
add(b'Lnam', u32(0, 0, 20 + len(nt), 20 + len(nt)) + u16(20, len(nombres)) + nt)
def lscr(miembro, nombre, cod, lits=()):
    ld = b''.join(u32(len(s) + 1) + s.encode() + b'\0' for s in lits)
    ho = 92; co = ho + 42; lo = co + len(cod) + len(cod) % 2; dd = lo + 8 * len(lits)
    cab = bytearray(92); cab[44:48] = u32(miembro); cab[72:74] = u16(1); cab[74:78] = u32(ho)
    cab[78:80] = u16(len(lits)); cab[80:84] = u32(lo); cab[84:88] = u32(len(ld)); cab[88:92] = u32(dd)
    h = bytearray(42); h[0:2] = u16(nombre); h[4:8] = u32(len(cod)); h[8:12] = u32(co)
    add(b'Lscr', bytes(cab) + bytes(h) + cod + bytes(len(cod) % 2) + (u32(1, 0) if lits else b'') + ld)
lscr(5, 0, bytes([0x43, 0, 0x66, 1, 0x42, 1, 0x57, 2, 1]))                                   # go the frame
lscr(6, 3, bytes([0x41, 1, 0x44, 0, 0x42, 2, 0x57, 4, 0x41, 3, 0x43, 0, 0x66, 1, 6, 0x42, 1, 0x57, 2, 1]), ['ding'])  # puppetSound 1,"ding" / go 3 - the frame
add(b'CAS*', u32(bitmap, t1, t2, son, g1, g2))
cf = bytearray(80); cf[4:12] = rects(0, 0, H, W); cf[12:16] = u16(1, 6); cf[26:28] = u16(rgb(0, 1, 3)); cf[36:38] = u16(0x4c1); cf[54:56] = u16(15)
add(b'VWCF', bytes(cf))
def sprite(m, ink, g, x, y, w, h, fg=255): return bytes([1, ink, 0, 0]) + u16(m, 0, g) + bytes([fg, 0]) + u16(y, x, h, w) + bytes(4)
marcos = b''
for y, t in ((190, 2), (250, 3)):
    f = bytearray(50 * 24); f[2:4] = u16(5); f[48:72] = sprite(1, 8, 6, 320, y, N, N); f[72:96] = sprite(t, 0, 0, 40, 395, 560, 70)
    marcos += u16(len(f) + 6, len(f), 0) + f
add(b'VWSC', u32(20 + len(marcos), 20, 2) + u16(7, 24, 50, 0) + marcos)
add(b'KEY*', u16(12, 12) + u32(len(keys), len(keys)) + b''.join(u32(c, p) + t for c, p, t in keys))

total = len(chunks) + 3; mm = 12 + 8 + 24; off = mm + 8 + 24 + 20 * total
mapa = u16(24, 20) + u32(total, total) + b'\xff' * 12; cuerpo = b''
ent = []
for t, d in chunks:
    ent.append(t + u32(len(d), off + len(cuerpo)) + bytes(8)); cuerpo += t + u32(len(d)) + d + bytes(len(d) % 2)
fin = off + len(cuerpo)
mapa += b'RIFX' + u32(fin - 8, 0) + bytes(8) + b'imap' + u32(24, 12) + bytes(8) + b'mmap' + u32(24 + 20 * total, mm) + bytes(8) + b''.join(ent)
out = b'RIFX' + u32(fin - 8) + b'MV93' + b'imap' + u32(24, 1, mm, 0x4c1, 0, 0, 0) + b'mmap' + u32(len(mapa)) + mapa + cuerpo
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'demo', 'DEMO.DIR')
open(p, 'wb').write(out); print('demo/DEMO.DIR', len(out))
