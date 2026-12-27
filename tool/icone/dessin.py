import cairosvg,io,sys
from PIL import Image
# Dessin sur 1024. La colombe vole vers la droite et vers le haut.
CORPS="M806 404 C790 382 772 370 754 364 C740 318 698 294 654 304 C602 316 578 362 564 410 C546 470 500 520 430 552 C352 588 262 604 172 596 C200 622 230 635 262 641 C234 660 206 670 174 674 C214 697 254 700 294 693 C276 713 258 727 236 740 C302 751 358 732 400 701 C472 717 562 707 634 653 C714 593 754 512 758 432 C778 428 794 418 806 404 Z"
# aile proche : bord d'attaque lisse, quatre plumes au bord de fuite
AILE="M612 520 C616 420 560 300 452 216 C390 168 318 138 236 128 C242 172 258 208 284 238 C262 236 240 232 220 224 C232 268 258 304 296 330 C276 332 258 330 240 326 C262 372 302 404 350 420 C336 426 322 428 308 428 C350 486 430 530 520 540 C556 544 590 538 612 520 Z"
LOIN="M624 380 C668 290 676 190 650 84 C610 108 576 140 552 176 C552 152 548 130 540 108 C508 148 488 196 482 262 C520 300 580 350 624 380 Z"
JEU=15
RAMEAU="M796 408 C836 420 868 450 884 494"
def feuille(x,y,a,l=62,w=22): return f'<path transform="translate({x} {y}) rotate({a})" d="M0 0 C{l*.25} {-w} {l*.75} {-w} {l} 0 C{l*.75} {w} {l*.25} {w} 0 0 Z"/>'
FEU=feuille(826,419,-42,74,26)+feuille(842,430,104,70,25)+feuille(866,458,-16,74,26)+feuille(882,488,74,76,27)
def svg(fond=True,k=1.0,mono=None,rx=0,dx=0,dy=0):
    b='' if not fond else f'<rect width="1024" height="1024" rx="{rx}" fill="url(#f)"/><rect width="1024" height="1024" rx="{rx}" fill="url(#h)"/>'
    c=(lambda n:mono) if mono else (lambda n:f'url(#{n})')
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs>
<linearGradient id="f" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6A4CF0"/><stop offset=".5" stop-color="#2B5FE8"/><stop offset="1" stop-color="#0A8FC0"/></linearGradient>
<radialGradient id="h" cx=".3" cy=".16" r=".75"><stop offset="0" stop-color="#fff" stop-opacity=".2"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<linearGradient id="c" x1="1" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff"/><stop offset=".55" stop-color="#fff"/><stop offset="1" stop-color="#CFE2FF"/></linearGradient>
<linearGradient id="a" x1=".9" y1="1" x2=".2" y2="0"><stop offset="0" stop-color="#EAF2FF"/><stop offset=".35" stop-color="#fff"/><stop offset="1" stop-color="#fff"/></linearGradient>
<linearGradient id="l" x1=".5" y1="0" x2=".5" y2="1"><stop offset="0" stop-color="#BFE9FF"/><stop offset="1" stop-color="#8DB8FF"/></linearGradient></defs>
<mask id="m" maskUnits="userSpaceOnUse" x="-200" y="-200" width="1500" height="1500"><rect x="-200" y="-200" width="1500" height="1500" fill="#fff"/><path d="{AILE}" fill="#000" stroke="#000" stroke-width="{JEU*2}" stroke-linejoin="round"/></mask>
<mask id="n" maskUnits="userSpaceOnUse" x="-200" y="-200" width="1500" height="1500"><rect x="-200" y="-200" width="1500" height="1500" fill="#fff"/><path d="{AILE}" fill="#000" stroke="#000" stroke-width="{JEU*2}" stroke-linejoin="round"/><path d="{CORPS}" fill="#000" stroke="#000" stroke-width="{JEU*2}" stroke-linejoin="round"/></mask>
{b}<g transform="translate({512+dx} {512+dy}) scale({k}) translate(-532 -418)">
<path d="{LOIN}" fill="{c('l')}" mask="url(#n)"/><path d="{CORPS}" fill="{c('c')}" mask="url(#m)"/><path d="{AILE}" fill="{c('a')}"/>
{'' if mono else '<circle cx="708" cy="372" r="14" fill="#17307F"/>'}
<g fill="{mono or '#8FE8AE'}">{FEU}</g><path d="{RAMEAU}" fill="none" stroke="{mono or '#8FE8AE'}" stroke-width="12" stroke-linecap="round"/></g></svg>'''
import subprocess,tempfile,os
def png(t,n):
    d=tempfile.mkdtemp(); open(d+'/a.html','w').write(f'<body style="margin:0;background:transparent">'+t.replace('<svg ',f'<svg width="{max(n,512)}" height="{max(n,512)}" style="display:block" ',1)); m=max(n,512)
    subprocess.run(['google-chrome','--headless','--no-sandbox','--default-background-color=00000000',f'--window-size={m},{m}',f'--screenshot={d}/a.png',d+'/a.html'],capture_output=True)
    im=Image.open(d+'/a.png').convert('RGBA').crop((0,0,m,m)); return im if m==n else im.resize((n,n),Image.LANCZOS)
if __name__=='__main__':
    S=Image.new('RGBA',(1500,820),'#e8ebf3'); g=png(svg(True,1.02,rx=225),760); S.alpha_composite(g,(30,30))
    x=820
    for n in (192,96,48,32,24):
        i=png(svg(True,1.02,rx=225),n); S.alpha_composite(i,(x,40)); x+=n+24
    S.alpha_composite(png(svg(False,1.05,mono='#0c1236'),300),(830,300)); d=Image.new('RGBA',(300,300),'#090d18'); d.alpha_composite(png(svg(False,1.05,mono='#fff'),300)); S.alpha_composite(d,(1160,300))
    S.convert('RGB').save('v.png')
