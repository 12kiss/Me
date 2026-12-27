import sys,re; sys.path.insert(0,str(__import__('pathlib').Path(__file__).parent))
from dessin import *
from svgpathtools import parse_path
from shapely.geometry import Polygon,LineString
from shapely.ops import unary_union
from shapely import affinity
R=str(__import__('pathlib').Path(__file__).resolve().parents[2])+'/'
def poly(d): 
    p=parse_path(d); return Polygon([(p.point(t).real,p.point(t).imag) for t in [i/600 for i in range(600)]]).buffer(0)
aile,corps,loin=map(poly,(AILE,CORPS,LOIN)); vide=aile.buffer(JEU); corps2=corps.difference(vide); loin2=loin.difference(vide).difference(corps.buffer(JEU))
def plus_gros(g): return max(g.geoms,key=lambda x:x.area) if g.geom_type=='MultiPolygon' else g
corps2,loin2=map(plus_gros,(corps2,loin2))
oeil=__import__('shapely').geometry.Point(708,372).buffer(16)
fe=[]
for m in re.finditer(r'translate\(([\d.]+) ([\d.]+)\) rotate\((-?[\d.]+)\)" d="(.*?)"',FEU):
    fe.append(affinity.translate(affinity.rotate(poly(m[4]),float(m[3]),origin=(0,0)),float(m[1]),float(m[2])))
q=parse_path(RAMEAU); tige=LineString([(q.point(i/40).real,q.point(i/40).imag) for i in range(41)]).buffer(7)
rameau=unary_union(fe+[tige]); oiseau=unary_union([corps2.difference(oeil),loin2,aile])
def chemin(g,w,h,marge=0,nd=2,tol=.7):
    a,b,c,d=g.bounds; k=min((w-2*marge)/(c-a),(h-2*marge)/(d-b)); tx=(w-k*(c-a))/2-a*k; ty=(h-k*(d-b))/2-b*k; o=''
    for P in (g.geoms if hasattr(g,'geoms') else [g]):
        P=P.simplify(tol)
        for r in [P.exterior,*P.interiors]:
            o+='M'+'L'.join(f'{round(x*k+tx,nd):g} {round(y*k+ty,nd):g}' for x,y in list(r.coords)[:-1])+'Z'
    return o
if __name__=='__main__':
    import pathlib
    # Icône pleine (Android ancien, Windows, web) et couches d'Android récent
    plein=svg(True,1.04); png(plein,1024).convert('RGB').save(R+'assets/colombe_icon.png',optimize=True); Image.open(R+'assets/colombe_icon.png').save(R+'site/assets/colombe_icon.png',optimize=True)
    png(svg(False,.98),1024).save(R+'assets/colombe_icone_avant.png'); png(svg(False,.98,mono='#fff'),1024).save(R+'assets/colombe_icone_mono.png')
    fond=re.sub(r'<g transform="translate\(512.*</g></svg>','</svg>',svg(True),flags=re.S); png(fond,1024).convert('RGB').save(R+'assets/colombe_icone_fond.png')
    rond=png(svg(True,1.06,rx=230),1024)
    for n,s in (('Icon-192.png',192),('Icon-512.png',512)): rond.resize((s,s),Image.LANCZOS).save(R+'web/icons/'+n)
    m=png(svg(True,.84),1024)
    for s in (192,512): m.resize((s,s),Image.LANCZOS).convert('RGB').save(R+f'web/icons/Icon-maskable-{s}.png')
    # Tout petit : la colombe remplit l'icône et le rameau s'efface
    petit=re.sub(r'<g fill="#8FE8AE">.*?stroke-linecap="round"/>','',svg(True,1.26,rx=230,dx=18),flags=re.S); petit=png(petit,1024); petit.resize((64,64),Image.LANCZOS).save(R+'web/favicon.png')
    tailles=[256,128,64,48,32,24,16]; ims=[(rond if s>=48 else petit).resize((s,s),Image.LANCZOS) for s in tailles]; ims[0].save(R+'windows/runner/resources/app_icon.ico',sizes=[(s,s) for s in tailles],append_images=ims[1:])
    for d,s in (('m',48),('h',72),('xh',96),('xxh',144),('xxxh',192)): rond.resize((s,s),Image.LANCZOS).save(R+f'android/app/src/main/res/mipmap-{d}dpi/ic_launcher.png')
    tout=unary_union([oiseau,rameau]); pathlib.Path(R+'android/app/src/main/res/drawable/ic_notification.xml').write_text('<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="24dp"\n    android:height="24dp"\n    android:viewportWidth="24"\n    android:viewportHeight="24">\n    <path\n        android:fillColor="#FFFFFFFF"\n        android:fillType="evenOdd"\n        android:pathData="'+chemin(oiseau,24,24,1.2,2,2.2)+'" />\n</vector>\n')
    p=R+'site/index.html';h=open(p).read(); h,n=re.subn(r'(<symbol id="dove" viewBox="0 0 48 40.7"><path fill="currentColor") d="[^"]*"',lambda x:x[1]+' fill-rule="evenodd" d="'+chemin(oiseau,48,40.7,.2,2,1)+'"',h); assert n==1; open(p,'w').write(h)
    p=R+'web/index.html';h=open(p).read(); a='<span style="font-size:64px;letter-spacing:0">🕊️</span>'; assert a in h
    O=chemin(tout,96,96,2,1,1.2); h=h.replace(a,f'<svg width="92" height="92" viewBox="0 0 96 96" aria-hidden="true"><path fill="#fff" fill-rule="evenodd" d="{O}"/></svg>'); h=h.replace('content="colombe"','content="COLOMBE"'); open(p,'w').write(h)
    print(len(chemin(oiseau,48,40.7,.2,2,1)),oiseau.bounds,rameau.bounds)
