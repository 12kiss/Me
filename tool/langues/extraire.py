import re,glob,json,sys
sys.setrecursionlimit(9000)
def scan(s):
    """rend [(debut,fin,texte avec {n})] pour chaque chaine (adjacentes collées)"""
    out=[];i=0;n=len(s)
    def string(i,raw):
        q=s[i:i+3] if s[i:i+3] in("'''",'"""') else s[i]
        i+=len(q);buf=[];parts=[]
        while not s.startswith(q,i):
            c=s[i]
            if c=='\\' and not raw:
                e=s[i+1]
                if e=='u':
                    m=re.match(r'\\u\{([0-9a-fA-F]+)\}|\\u([0-9a-fA-F]{4})',s[i:]);buf.append(chr(int(m.group(1) or m.group(2),16)));i+=m.end();continue
                buf.append({'n':'\n','t':'\t'}.get(e,e));i+=2
            elif c=='$' and not raw:
                if s[i+1]=='{':
                    j=code(i+2,True);buf.append('\x00');i=j+1
                else:
                    m=re.match(r'\$[A-Za-z_]\w*',s[i:]);buf.append('\x00');i+=m.end()
            else: buf.append(c);i+=1
        return i+len(q),''.join(buf)
    def code(i,inner):
        depth=0;last=None
        while i<n:
            c=s[i]
            if s.startswith('//',i): i=s.find('\n',i); 
            elif s.startswith('/*',i): i=s.index('*/',i)+2
            elif c in '\'"':
                raw=s[i-1]=='r' and not re.match(r'\w',s[i-2]);b=i;i,t=string(i,raw)
                if last and s[last[1]:b].strip()=='' : out.remove(last);last=(last[0],i,last[2]+t)
                else: last=(b,i,t)
                out.append(last)
            elif inner and c=='{': depth+=1;i+=1
            elif inner and c=='}':
                if depth==0:return i
                depth-=1;i+=1
            else: i+=1
            if i<0:return n
        return i
    code(0,False);return out
def key(t):
    k=[-1]
    def f(m): k[0]+=1;return '{%d}'%k[0]
    return re.sub('\x00',f,t)
if __name__=='__main__':
    found={}
    for f in sorted(glob.glob('lib/**/*.dart',recursive=True)):
        if re.search('translations|ai_voice_x|/i18n/',f):continue
        s=open(f).read()
        for b,e,t in scan(s):
            pre=s[max(0,b-60):b];post=s[e:e+12]
            lit=re.sub('\x00','',t)
            if not re.search(r"[A-Za-zÀ-ÿ]{2}",lit):continue
            if re.search(r"(RegExp\(\s*r?|\[|\.(rpc|from|select|eq|order|inFilter|gte|lte|lt|gt|or|neq|update|invoke|channel|contains|startsWith|endsWith|parse|getString|setString|getBool|setBool|remove|getInt|setInt)(<[^>]*>)?\(\s*|import |export |part |== |!= |case |headers: \{)$",pre) and not re.search(r"[A-ZÀ-Ý].* |[a-zà-ÿ] [a-zà-ÿ]|^[A-ZÉÀ]",lit):continue
            if re.search(r"(import|export|part)\s+$",pre) or re.match(r"\s*\]",post) and pre.endswith('['):continue
            # clé de table technique, nom de colonne, adresse…
            if re.fullmatch(r"[a-z0-9_\-./:@#%?=&,()*+\[\]{}$|<>!;^\\\x00]+",t):continue
            if re.fullmatch(r"[A-Za-z0-9_\-./:@#%?=&,*+\[\]{}$|<>\x00]*[_/@=.][A-Za-z0-9_\-./:@#%?=&,*+\[\]{}$|<>\x00]*",t) and not t.endswith('.'):continue
            if re.search(r"https?://|^[\w, ()!.*:\x00\"']*\b\w+_\w+\b|\b(id|name), |\.(eq|gte)\.",t):continue
            found.setdefault(key(t),set()).add(f.split('/')[-1][:-5])
    json.dump({k:sorted(v) for k,v in found.items()},open('/tmp/cles.json','w'),ensure_ascii=False,indent=0)
    print(len(found),sum(map(len,found)))
