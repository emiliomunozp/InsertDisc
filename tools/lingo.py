"""Lingo disassembler (Director 4 and 5)."""
import struct
OPS={1:'ret',2:'retfactory',3:'push0',4:'mul',5:'add',6:'sub',7:'div',8:'mod',9:'neg',0xa:'join',0xb:'joinpad',0xc:'lt',0xd:'le',0xe:'ne',0xf:'eq',0x10:'gt',0x11:'ge',0x12:'and',0x13:'or',0x14:'not',0x15:'contains',0x16:'starts',0x17:'getchunk',0x18:'hilite',0x19:'ontospr',0x1a:'intospr',0x1b:'getfield',0x1c:'starttell',0x1d:'endtell',0x1e:'list',0x1f:'proplist',0x21:'swap',
0x41:'int',0x42:'argsnoret',0x43:'args',0x44:'cons',0x45:'symb',0x46:'varref',0x48:'getglobal2',0x49:'getglobal',0x4a:'getprop',0x4b:'getparam',0x4c:'getlocal',0x4e:'setglobal2',0x4f:'setglobal',0x50:'setprop',0x51:'setparam',0x52:'setlocal',0x53:'jmp',0x54:'endrepeat',0x55:'jmpifz',0x56:'localcall',0x57:'extcall',0x58:'objcallv4',0x59:'put',0x5a:'putchunk',0x5b:'delchunk',0x5c:'get',0x5d:'set',0x5f:'getmovieprop',0x60:'setmovieprop',0x61:'getobjprop',0x62:'setobjprop',0x63:'tellcall',0x64:'peek',0x65:'pop',0x66:'thebuiltin',0x67:'objcall',0x6d:'pushchunkvarref',0x6e:'int',0x6f:'int',0x71:'float'}
NAMED={0x45,0x46,0x48,0x49,0x4a,0x4e,0x4f,0x50,0x57,0x5f,0x60,0x61,0x62,0x63,0x66,0x67}
def names(c):
    off,n=struct.unpack_from('>HH',c,16); r=[]
    for _ in range(n): l=c[off]; r.append(c[off+1:off+1+l].decode('mac_roman')); off+=1+l
    return r
def script(c,N,d4=False):
    k6=6 if d4 else 8
    g=lambda f,o:struct.unpack_from('>'+f,c,o)[0]
    nm=lambda i:N[i] if 0<=i<len(N) else '?%d'%i
    S=dict(num=g('H',18),flags=g('I',38),cast=g('i',44),factory=g('h',48))
    S['props']=[nm(g('h',g('I',62)+2*i)) for i in range(g('H',60))]
    S['globals']=[nm(g('h',g('I',68)+2*i)) for i in range(g('H',66))]
    L=[];lo=g('I',80);ld=g('I',88)
    for i in range(g('H',78)):
        t,o=(g('H',lo+6*i),g('I',lo+6*i+2)) if d4 else (g('I',lo+8*i),g('I',lo+8*i+4))
        if t==4:L.append(struct.unpack('>i',struct.pack('>I',o))[0]);continue
        n=g('I',ld+o);b=c[ld+o+4:ld+o+4+n]
        L.append(b.rstrip(b'\0').decode('cp1252','replace') if t==1 else ('T%d'%t,b.hex()))
    S['lits']=L;H=[];ho=g('I',74)
    for i in range(g('H',72)):
        nid,vp,cl,co,ac,ao,lc,loff=struct.unpack_from('>hHIIHIHI',c,ho+42*i)
        a=[nm(g('h',ao+2*j)) for j in range(ac)];l=[nm(g('h',loff+2*j)) for j in range(lc)]
        p=co;I=[]
        while p<co+cl:
            q=p;op=c[p];p+=1;v=None
            if op>=0xc0:v=g('i',p);p+=4
            elif op>=0x80:v=g('H',p);p+=2
            elif op>=0x40:v=c[p];p+=1
            k=op if op<0x40 else 0x40+op%0x40
            if op==0x41 and v>127:v-=256
            if op in(0x81,0xae) and v>32767:v-=65536
            if op==0x6e and v>127:v-=256
            s=v
            if k in NAMED:s=nm(v)
            elif k==0x44:s=L[v//k6]
            elif k in(0x4b,0x51):s=a[v//k6] if v//k6<len(a) else v
            elif k in(0x4c,0x52):s=l[v//k6] if v//k6<len(l) else v
            elif k==0x56:s=('H',v)
            elif k in(0x53,0x55):s=q-co+v
            elif k==0x54:s=q-co-v
            I.append((q-co,k,OPS.get(k,'op_%02x'%k),v,s))
        H.append(dict(name=nm(nid),args=a,locals=l,code=I))
    S['handlers']=H
    return S
def text(S):
    o=['script %d cast %d flags %x props %s globals %s'%(S['num'],S['cast'],S['flags'],S['props'],S['globals'])]
    for h in S['handlers']:
        o.append('on %s %s  -- %s'%(h['name'],', '.join(h['args']),h['locals']))
        for a,k,n,v,s in h['code']:
            if k==0x56:s=S['handlers'][v]['name']
            o.append('  %4d %-9s %s'%(a,n,'' if v is None else repr(s)))
    return '\n'.join(o)
