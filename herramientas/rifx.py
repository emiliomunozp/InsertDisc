"""Lector de contenedores RIFX de Macromedia Director 4/5."""
import struct
class Movie:
    def __init__(s, data, base=0):
        s.d=data; s.base=base
        m=data[base:base+4]
        s.e='>' if m==b'RIFX' else '<'
        s.tagrev = s.e=='<'
        assert s.tag(base+12)=='imap', s.tag(base+12)
        mm=s.u32(base+24)
        # los desplazamientos son absolutos en el fichero
        s.mm=mm
        hl,el,mx,used=struct.unpack_from(s.e+'HHII',data,mm+8)
        s.res=[]
        for i in range(used):
            o=mm+8+hl+i*el
            s.res.append((s.tag(o),s.u32(o+4),s.u32(o+8)))
        s.keys={}
        for i,(t,l,o) in enumerate(s.res):
            if t=='KEY*':
                k=s.chunk(i); es,es2,mxk,u=struct.unpack_from(s.e+'HHII',k,0)
                for j in range(u):
                    p=12+j*es
                    sec,par=struct.unpack_from(s.e+'II',k,p); tg=k[p+8:p+12]
                    if s.tagrev: tg=tg[::-1]
                    s.keys.setdefault(par,{})[tg.decode('latin1')]=sec
    def tag(s,o):
        t=s.d[o:o+4]
        return (t[::-1] if s.tagrev else t).decode('latin1')
    def u32(s,o): return struct.unpack_from(s.e+'I',s.d,o)[0]
    def chunk(s,i):
        t,l,o=s.res[i]
        return s.d[o+8:o+8+l]
    def find(s,t): return [i for i,r in enumerate(s.res) if r[0]==t]
