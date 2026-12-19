"""Pasa el Lingo compilado de películas .DXR a pseudocódigo legible.
Uso: python3 decomp.py <carpeta con .DXR> <carpeta de salida>"""
import sys,glob,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from rifx import Movie; import lingo
SP='- type backColor bottom castNum constraint cursor foreColor height immediate ink left lineSize locH locV movieRate movieTime pattern puppet right startTime stopTime stretch top trails visible volume width blend scriptNum moveableSprite editableText scoreColor loc rect memberNum castLibNum member'.split()
BIN={'mul':'*','add':'+','sub':'-','div':'/','mod':'mod','join':'&','joinpad':'&&','lt':'<','le':'<=','ne':'<>','eq':'=','gt':'>','ge':'>=','and':'and','or':'or','contains':'contains','starts':'starts'}
def dec(S,h):
    st=[];o=[];lab={s for a,k,n,v,s in h['code'] if n in('jmp','jmpifz','endrepeat')}
    pop=lambda:st.pop() if st else '??'
    for a,k,n,v,s in h['code']:
        if a in lab:o.append('%d:'%a)
        if n=='int':st.append(str(v))
        elif n=='push0':st.append('0')
        elif n=='cons':st.append(repr(s))
        elif n=='symb':st.append('#'+s)
        elif n in('getglobal','getglobal2','getprop','getparam','getlocal'):st.append(str(s))
        elif n in('setglobal','setglobal2','setprop','setparam','setlocal'):o.append('  %s = %s'%(s,pop()))
        elif n in BIN:b=pop();x=pop();st.append('(%s %s %s)'%(x,BIN[n],b))
        elif n in('not','neg'):st.append('%s(%s)'%(n,pop()))
        elif n in('args','argsnoret'):
            L=[pop() for _ in range(v)][::-1];st.append((L,n=='args'))
        elif n in('list','proplist'):st.append('['+', '.join(pop()[0])+']')
        elif n in('extcall','localcall','tellcall','thebuiltin','objcall'):
            L,r=pop();nm=S['handlers'][v]['name'] if n=='localcall' else s
            t='the '+nm if n=='thebuiltin' else '%s(%s)'%(nm,', '.join(L))
            if n=='tellcall':t='TELL '+t
            if r:st.append(t)
            else:o.append('  '+t)
        elif n=='get':
            p=pop()
            if v==6:st.append('the %s of sprite(%s)'%(SP[int(p)],pop()))
            elif v==7:st.append('the anim%s'%p)
            else:st.append('get%d:%s(%s)'%(v,p,pop()))
        elif n=='set':
            p=pop();val=pop()
            if v==6:o.append('  the %s of sprite(%s) = %s'%(SP[int(p)],pop(),val))
            elif v in(7,0,8):o.append('  set%d:%s = %s'%(v,p,val))
            elif v in(9,10,11):c=pop();m=pop();o.append('  set%d:%s of (%s,lib %s) = %s'%(v,p,m,c,val))
            else:o.append('  set%d:%s = %s'%(v,p,val))
        elif n=='getmovieprop':st.append('movie.'+s)
        elif n=='setmovieprop':o.append('  movie.%s = %s'%(s,pop()))
        elif n=='getobjprop':st.append('%s.%s'%(pop(),s))
        elif n=='setobjprop':val=pop();o.append('  %s.%s = %s'%(pop(),s,val))
        elif n=='jmp':o.append('  goto %s'%s)
        elif n=='endrepeat':o.append('  loop %s'%s)
        elif n=='jmpifz':o.append('  ifnot %s goto %s'%(pop(),s))
        elif n=='ret':o.append('  return')
        elif n=='starttell':o.append('  tell '+str(pop()))
        elif n=='intospr':b=pop();x=pop();st.append('sprite %s within %s'%(x,b))
        else:o.append('  <%s %s>'%(n,s))
    if o and o[-1]=='  return':o.pop()
    return o
if __name__=='__main__':
    if len(sys.argv)!=3: sys.exit(__doc__)
    entrada,salida=sys.argv[1:]; os.makedirs(salida,exist_ok=True)
    for f in sorted(glob.glob(os.path.join(entrada,'**','*.DXR'),recursive=True)):
        m=Movie(open(f,'rb').read());o=[]
        nombres=[i for i in m.find('Lnam') if m.res[i][1]]
        if not nombres: continue
        N=lingo.names(m.chunk(nombres[-1]))
        for i in m.find('Lscr'):
            if not m.res[i][1]: continue
            S=lingo.script(m.chunk(i),N)
            for h in S['handlers']:
                o.append('[%d:%d] on %s %s'%(S['cast']>>16,S['cast']&65535,h['name'],','.join(h['args'])))
                o+=dec(S,h)
        open(os.path.join(salida,os.path.basename(f)[:-4]+'.txt'),'w').write('\n'.join(o))
