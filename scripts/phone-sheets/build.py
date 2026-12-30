"""Turns the landscape summary sheet PDFs into the phone sheets in the app.

Each card is read from the PDF and set again at phone width: same words, same
tables, same diagrams. Needs Python with pymupdf, pillow, numpy and playwright,
and Google Chrome.

    python3 scripts/phone-sheets/build.py <folder of landscape PDFs> <output folder>

It prints any letters that went missing for each sheet (there should be none).
OV lists the parts of a sheet kept whole as a picture.
"""
import sys,io,base64,json,re,os,asyncio
HERE=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,HERE)
from parse import *
import numpy as np
SRC=sys.argv[1].rstrip('/')+'/' if len(sys.argv)>1 else './'; S={'chemistry-aqa':'AQA-GCSE-Chemistry-Summary-Sheets-All.pdf','chemistry-edexcel':'Edexcel-GCSE-Chemistry-Summary-Sheets-All.pdf','chemistry-ocr':'OCR-GCSE-Chemistry-Summary-Sheets-All.pdf','biology-aqa':'GCSE-Biology-Master-Summary-Sheets.pdf','biology-edexcel':'Edexcel-Biology-Master-Summary-Sheets-All-9-Topics.pdf','biology-ocr':'OCR-Biology-A-J247-Master-Summary-Sheets.pdf'}
W=390; INNER=W-20-24
CSS=open(HERE+'/style.css').read()
def png(page,r,z=4):
    p=page.get_pixmap(matrix=pymupdf.Matrix(z,z),clip=r); im=Image.open(io.BytesIO(p.tobytes('png'))).convert('RGB'); return im
def uri(im):
    b=io.BytesIO(); im.quantize(200,method=Image.Quantize.MEDIANCUT,dither=0).save(b,'PNG',optimize=True); return 'data:image/png;base64,'+base64.b64encode(b.getvalue()).decode()
def cutcols(im,r,k,inner,txt,flow=True,framed=False):
    """Split a wide drawing at quiet places so each part is big enough to read."""
    if not(r.width*k>inner*1.25 and r.width/r.height>1.9): return [(im,r.width)]
    a=np.asarray(im).astype(int); bg=np.median(a[:, :6].reshape(-1,3),axis=0); ink=(np.abs(a-bg).sum(2)>60).mean(0); n=2 if r.width*k<inner*2.3 else 3 if r.width*k<inner*3.6 else 4; cuts=[0]
    for j in range(1,n):
        c=int(len(ink)*j/n); w=int(len(ink)*.16); sm=ink[c-w:c+w].copy()
        for l in txt:
            if (l&r).get_area()>0: sm[max(0,int((l.x0-r.x0-1)*4)-(c-w)):max(0,int((l.x1-r.x0+1)*4)-(c-w))]=1
        m=sm.min()
        if m*im.height>(14 if framed else 12 if flow else 1): return None
        def runs_(i):
            v=(np.abs(a[:,c-w+i]-bg).sum(1)>45).astype(int); return int((np.diff(np.concatenate([[0],v,[0]]))==1).sum())
        good=[i for i in range(len(sm)) if sm[i]<=m+.004 and (not flow or framed or runs_(i)<=1)]
        if not good: return None
        i=min(good,key=lambda i:abs(i-w))
        while i-1 in good: i-=1
        cuts.append(c-w+i+1)
    cuts.append(im.width); return [(im.crop((a,0,b,im.height)),r.width*(b-a)/im.width) for a,b in zip(cuts,cuts[1:])]
def trim(im,bg):
    a=np.asarray(im).astype(int); d=np.abs(a-np.array(bg)).sum(2)>22; ys=np.where(d.any(1))[0]; xs=np.where(d.any(0))[0]
    if not len(ys) or len(ys)<10 or len(xs)<10: return None
    return (max(0,xs[0]-5),max(0,ys[0]-5),min(im.width,xs[-1]+6),min(im.height,ys[-1]+6))
def fig(page,e,inner,txt=()):
    from PIL import ImageDraw
    r=e['r']; r=R(r.x0-1.5,r.y0-1.5,r.x1+1.5,r.y1+1.5)&page.rect; im=png(page,r); k=1.55; bg=tuple(int(round(c*255)) for c in e['bg'])
    dr=ImageDraw.Draw(im)
    for m in e['mask']:          # words set as text elsewhere in the card are not repeated in the picture
        q=m&r
        if q.is_empty or q.get_area()<.5 or q.get_area()>.8*r.get_area() and False: continue
        dr.rectangle([(q.x0-r.x0)*4-1,(q.y0-r.y0)*4-1,(q.x1-r.x0)*4+1,(q.y1-r.y0)*4+1],fill=bg)
    t=trim(im,bg)
    if not t: return ''
    if t[2]-t[0]<60 and t[3]-t[1]<60: return ''
    im=im.crop(t); r=R(r.x0+t[0]/4,r.y0+t[1]/4,r.x0+t[2]/4,r.y0+t[3]/4)
    flow=len(e['tiles'])>=3; txt=[R(l.x0,l.y0+3,l.x1,l.y1-3) for l in txt]+e['tiles']
    framed=any(abs(d.x0-r.x0)<4 and abs(d.x1-r.x1)<4 and abs(d.y0-r.y0)<4 and abs(d.y1-r.y1)<4 for d in e['frames'])
    P=cutcols(im,r,k,inner,txt,flow,framed) or (None if flow else [(im,r.width)]); rows=[P] if P else None
    if rows is None:             # cut into rows first, then each row
        a=np.asarray(im).astype(int); quiet=(np.abs(a-np.array(bg)).sum(2)>60).sum(1)<3; rows=[];y=0;bands=[]
        while y<im.height:
            if quiet[y]: y+=1; continue
            y0=y
            while y<im.height and not quiet[y]: y+=1
            bands.append([y0,y])
        rr=[]
        for a0,b0 in bands:
            q=R(r.x0,r.y0+a0/4-.7,r.x1,r.y0+b0/4+.7); rr.append(cutcols(im.crop((0,max(0,a0-3),im.width,min(im.height,b0+3))),q,k,inner,txt) or None)
        rows=[p if p else [(im.crop((0,max(0,a0-3),im.width,min(im.height,b0+3))),r.width)] for p,(a0,b0) in zip(rr,bands)] if len(bands)>1 and any(p and len(p)>1 for p in rr) else [[(im,r.width)]]
    out=''
    for P in rows:
        big=max(w for _,w in P); sc=min(k,inner/big)
        out+=''.join(f'<img src="{uri(i)}" style="width:{w*sc:.0f}px">' for i,w in P)
    return f'<div class="fig">{out}</div>'
def render(els,page,inner,tc):
    h=''; stack=None; E=[]
    for e in els:                # a step number and its heading share a line
        if E and e['k']=='p' and E[-1]['k']=='p' and re.fullmatch(r'\d{1,2}',E[-1]['t']) and abs(e['r'].y0-E[-1]['r'].y0)<9: E[-1]=dict(e,h=E[-1]['h']+' '+e['h'],t='0'+e['t']+' '*60)
        elif E and e['k']=='p' and E[-1]['k']=='p' and ((abs(mid(e['r'])[1]-mid(E[-1]['r'])[1])<4 and -2<e['r'].x0-E[-1]['r'].x1<16) or (E[-1]['t'].strip()[-1:]=='›' and 0<e['r'].y0-E[-1]['r'].y0<24 and 'class="pill"' in e['h'])) and ('class="pill"' in e['h']+E[-1]['h'] or e['t'].strip() in '→›➔➜>' or E[-1]['t'].strip() in '→›➔➜>'):
            p=E.pop(); E.append(dict(p,r=p['r']|e['r'],h=p['h']+' '+e['h'],t=p['t']+' '+e['t']))
        elif E and e['k']=='p' and E[-1]['k'] in('p','row') and abs(e['r'].y0-E[-1]['r'].y0)<4 and e['r'].x0>E[-1]['r'].x1+6 and len(e['t'])+len(E[-1]['t'])<46 and e['t'].strip() not in '→›➔➜>' and E[-1]['t'].strip() not in '→›➔➜>':
            p=E.pop(); it=p.get('it') or [p['h']]; E.append(dict(k='row',r=p['r']|e['r'],t=p['t']+e['t'],it=it+[e['h']]))
        else: E.append(e)
    els=E
    for e in els:
        k=e['k']; tag={'li':'ul','num':'ol'}.get(k)
        if stack and stack!=tag: h+=f'</{stack}>'; stack=None
        if tag:
            if not stack: h+=f'<{tag}{" start="+chr(34)+str(e["n"])+chr(34) if tag=="ol" else ""}>'; stack=tag
            h+=f'<li>{e["h"]}</li>'
        elif k=='p':
            t=e['t'].strip()
            if t in('→','›','➔','⟶','>','➜'): h+='<div class="arrow">↓</div>'
            else: h+=f'<p class="{"sm" if e["z"]<8.35 else ""}{" c" if e["ctr"] and len(t)<60 else ""}">{e["h"]}</p>'
        elif k=='fig': h+=fig(page,e,inner,TXT)
        elif k=='row': h+='<div class="row">'+''.join(f'<span>{x}</span>' for x in e['it'])+'</div>'
        elif k=='box':
            st=f'background:{e["bg"]};'+(f'border-left:4px solid {e["bar"]};' if e['bar'] else f'border:1px solid {e["bd"]};' if e['bd'] else '')
            h+=f'<div class="box" style="{st}">{render(order(e["els"]),page,inner-24,tc)}</div>'
        elif k=='table':
            g=e['grid']; turn=len(g[0])>=6 and len(g)<=4
            if turn: g=[list(c) for c in zip(*g)]; [c.update(w=80) for row in g for c in row]
            g=[row for row in g if any(c['h'].strip() for c in row)] or g
            n=len(g[0]); L=lambda c:len(words(c['h'])); avg=sum(L(c) for row in g[1:] for c in row)/max(1,len(g)-1)
            if e['head'] and not turn and ((n==5 and avg>45) or (n==4 and avg>95) or (n==3 and avg>150) or n>5 and avg>60):
                h+='<div class="recs">'
                for row in g[1:]:
                    h+=f'<table class="n2 rec"><tr><th style="width:27%;background:{e["head"]};color:#fff">{g[0][0]["h"]}</th><th style="background:{e["head"]};color:#fff">{row[0]["h"]}</th></tr>'+''.join(f'<tr><td><b>{a["h"]}</b></td><td>{c["h"]}</td></tr>' for a,c in zip(g[0][1:],row[1:]))+'</table>'
                h+='</div>'; continue
            for ci in range(n):
                g[0][ci]['w']=max(max(L(row[ci]) for row in g),5)**.62
            tot=sum(c['w'] for c in g[0]); h+=f'<table class="n{n}">'
            # widths follow the original, but no column gets too thin to read
            ws=[c['w']/tot for c in g[0]]; t=sum(ws); h+=''
            for i,row in enumerate(g):
                h+='<tr>'
                for ci,c in enumerate(row):
                    hd=e['head'] and (i==0 or (turn and ci==0))
                    st=(f'width:{100*ws[ci]/t:.0f}%;' if i==0 else '')+(f'background:{e["head"]};color:#fff;' if hd else f'background:{c["bg"]};' if c['bg'] else '')+('text-align:center;' if c['ctr'] else '')
                    h+=f'<{"th" if hd else "td"} style="{st}">{c["h"]}</{"th" if hd else "td"}>'
                h+='</tr>'
            h+='</table>'
    if stack: h+=f'</{stack}>'
    return h
OV={('biology-ocr',1):[(394,356,776,503)],('biology-ocr',16):[(30,239,282,292),(326,226,464,298),(30,344,201,434)],('biology-ocr',12):[(57,404,363,570)],('biology-ocr',11):[(46,226,398,376)],('biology-ocr',7):[(58,249,236,347),(534,240,658,302),(666,240,778,302)],
('chemistry-aqa',3):[(40,494,312,574),(322,494,562,574),(566,494,806,574)],('chemistry-aqa',8):[(60,505,312,539),(66,540,312,573),(356,505,498,539),(556,505,760,539),(360,540,542,573),(586,540,766,573)],('chemistry-aqa',11):[(31,359,277,392.5),(40,413,266,461)],
('chemistry-edexcel',1):[(512,146,809,264)],('chemistry-edexcel',4):[(46,186,303,250)],('chemistry-edexcel',16):[(282,100,572,151)],('chemistry-edexcel',14):[(35,209,283,256)],
('chemistry-ocr',16):[(55,340,232,440),(52,459,236,561),(542,123,790,158),(542,191,794,226),(536,341,794,374)],('chemistry-ocr',14):[(588,486,808,504),(588,506,808,523),(299,240,568,266)],('chemistry-ocr',19):[(585,479,807,558)]}
def sheet_html(page,name):
    global TXT
    s=Sheet(page); TXT=[l['r'] for l in s.lines]; H=header(s); [c.__setitem__('ov',[R(v) for v in OV.get((name,page.number+1),[])]) for c in s.cs]; cs=[card(s,c) for c in s.cs]
    cs.sort(key=lambda c:(int(c['num']) if c['num'] else 99,c['r'].y0,c['r'].x0))
    logo=next((i for i in s.imgs if i.y1<60 and i.x0>650),None)
    out=f'<section class="{name.split("-")[0]}"><header><h1 style="color:{H["col"]}">{html.escape(H["title"])}</h1><div class="sub">{H["sub"]}</div></header>'
    for c in cs:
        b=''.join(f'<span class="pill" style="background:{f};color:#{t}{";border:1px solid "+bd if bd else ""}">{html.escape(x)}</span>' for x,f,t,bd in c['badges'])
        n=f'<span class="n" style="background:{c["col"]}">{c["num"]}</span>' if c['num'] else ''
        out+=f'<div class="card" style="background:{c["bg"]};border-color:{c["bd"]}"><h2>{n}<span class="t">{c["title"]}</span>{b}</h2>{render(c["els"],page,INNER,c["col"])}</div>'
    for l in leftovers(s):
        if l not in H['lines']: out+=f'<p class="sm foot">{runs([l],[],9)[0]}</p>'
    if logo: out+=f'<div class="logo"><img src="{uri(png(page,logo))}" style="width:110px"></div>'
    return out+'</section>',s,H,cs
def words(t): 
    t=re.sub(r'<br>|</p>|</li>|</td>|</th>|</h\d>|</div>',' ',t); t=html.unescape(re.sub(r'<[^>]+>','',t)); return t
def norm(t): return re.sub(r'[\s\u200b]+','',t)
FIT='''()=>{for(const t of document.querySelectorAll("table")){const A=t.clientWidth-1,c=[...t.rows[0].cells];if(c.length!=Math.max(...[...t.rows].map(r=>r.cells.length)))continue;
const w=c.map(x=>parseFloat(x.style.width)||0);if(w.some(x=>!x))continue;c.forEach(x=>x.style.width="");t.style.width="1px";const m=c.map(x=>x.getBoundingClientRect().width+.5);t.style.width="";
if(m.reduce((a,b)=>a+b)>A)continue;let fix=new Set(),x=[];for(let k=0;k<9;k++){const left=A-[...fix].reduce((a,i)=>a+m[i],0),tw=w.reduce((a,v,i)=>a+(fix.has(i)?0:v),0);x=w.map((v,i)=>fix.has(i)?m[i]:left*v/tw);const bad=x.findIndex((v,i)=>!fix.has(i)&&v<m[i]);if(bad<0)break;fix.add(bad)}
t.style.tableLayout="fixed";c.forEach((e,i)=>e.style.width=x[i]+"px")}}'''
async def main(names,pages=None,preview=None):
    from playwright.async_api import async_playwright
    async with async_playwright() as pw:
        b=await pw.chromium.launch(executable_path=CHROME); rep=[]
        for name in names:
            d=pymupdf.open(SRC+S[name]); out=pymupdf.open(); hs=[]
            for i,p in enumerate(d):
                if pages and i+1 not in pages: continue
                h,s,H,cs=sheet_html(p,name)
                # nothing lost: every character outside a drawing must be in the new sheet
                a=defaultdict(int)
                figs=[]
                def col(els):
                    for e in els:
                        if e['k']=='fig': figs.append(R(e['r']))
                        if e['k']=='box': col(e['els'])
                for c in cs: col(c['els'])
                src=''.join(''.join(x['t'] for x in l['sp']) for l in s.lines if not any(has(f,mid(l['r']),2.5) for f in figs))
                from collections import Counter
                strip=lambda t:Counter(re.sub(r'[\s•▪→›↓.]','',t)); A=strip(src);B=strip(words(h)); lost=A-B; extra=B-A
                nl=sum(lost.values()); ne=sum(extra.values())
                rep.append((name,i+1,len(cs),nl,ne,''.join(lost.elements())[:60],''.join(extra.elements())[:40],len(figs)))
                hs.append((i,h))
            for i,h in hs:
                pg=await b.new_page(viewport=dict(width=W,height=800)); await pg.set_content(f'<!doctype html><meta charset=utf8><style>{CSS}</style>{h}'); await pg.wait_for_timeout(60)
                await pg.evaluate('document.fonts.ready'); await pg.evaluate(FIT); H=await pg.evaluate('Math.ceil(document.querySelector("section").getBoundingClientRect().height)')
                o=await pg.evaluate('[...document.querySelectorAll("table,img,.box")].filter(e=>e.getBoundingClientRect().right>innerWidth-8||e.scrollWidth>e.clientWidth+1).length')
                if o: print('OVERFLOW',name,i+1,o)
                if preview: await pg.set_viewport_size(dict(width=W,height=H)); await pg.screenshot(path=f'{preview}/{name}-{i+1:02d}.png',full_page=True)
                f=await pg.pdf(width=f'{W}px',height=f'{H+2}px',print_background=True,margin=dict(top='0',bottom='0',left='0',right='0')); q=pymupdf.open('pdf',f)
                if len(q)!=1: print('PAGES',name,i+1,len(q))
                out.insert_pdf(q,from_page=0,to_page=0); await pg.close()
            os.makedirs(OUT,exist_ok=True); out.save(f'{OUT}/{name}.pdf',garbage=4,deflate=True)
        await b.close()
        for r in rep: print(r)
CHROME=os.environ.get('CHROME','/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
if __name__=='__main__':
    OUT=sys.argv[2]; asyncio.run(main(list(S)))
