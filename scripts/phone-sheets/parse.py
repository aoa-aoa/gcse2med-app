import pymupdf, re, io, html, base64
from collections import defaultdict
from PIL import Image
R=pymupdf.Rect
def sat(c): return max(c)-min(c)
def near(a,b,t=0.03): return all(abs(x-y)<t for x,y in zip(a,b))
def hexc(c): return '#%02x%02x%02x'%tuple(int(round(x*255)) for x in c)
def inside(a,b,t=1.5): return a.x0>=b.x0-t and a.y0>=b.y0-t and a.x1<=b.x1+t and a.y1<=b.y1+t
def mid(r): return ((r.x0+r.x1)/2,(r.y0+r.y1)/2)
def has(r,pt,t=0): return r.x0-t<=pt[0]<=r.x1+t and r.y0-t<=pt[1]<=r.y1+t

def mk(x,ch):
    if 'Nunito' in (x.get('font') or ''):
        ch=[dict(c,c='fi') if c['c']=='}' else dict(c,c='fl') if c['c']=='~' and i+1<len(ch) and ch[i+1]['c'].isalpha() else c for i,c in enumerate(ch)]
    b=R(ch[0]['bbox'])
    for c in ch: b|=R(c['bbox'])
    y=x['origin'][1] if 'origin' in x else x.get('y'); y=ch[0]['origin'][1]
    return dict(t=''.join(c['c'] for c in ch),z=x.get('size',x.get('z')),f=x.get('font',x.get('f')),c=x.get('color',x.get('c')),r=b,y=y,ch=ch)
def base(l):
    z=max(x['z'] for x in l['sp']); return next(x['y'] for x in l['sp'] if x['z']>z*.93)
def span(sp):
    r=R(sp[0]['r'])
    for x in sp: r|=x['r']
    return r
BOLD=re.compile(r'Bold|Black|-(Extra|Semi)?Bo?')
DBG=[]
class Sheet:
    def __init__(s,page):
        s.p=page; s.W=page.rect.width
        s.dr=[]
        for g in page.get_drawings():
            r=R(g['rect'])
            if r.width>s.W*0.98 : continue
            s.dr.append(dict(r=r,t=g['type'],f=g.get('fill'),c=g.get('color'),k=''.join(i[0] for i in g['items']),o=g.get('fill_opacity')))
        # shapes hidden under a later cover-up patch are not visible, so ignore them
        cov=[(i,d['r']) for i,d in enumerate(s.dr) if d['t']=='fs' and d['k']=='re' and d['c'] and near(d['f'],d['c'],.01) and min(d['f'])>.9 and d['o'] in(None,1.0)]
        s.dr=[d for i,d in enumerate(s.dr) if not any(j>i and inside(d['r'],c,1) for j,c in cov)]
        s.clips=[]
        for g in page.get_drawings(extended=True):
            if g['type']=='clip' and g.get('scissor') is not None:
                r=R(g['scissor'])
                if r.width<s.W*0.97 and r.height>14 and r.width>20 and r not in s.clips: s.clips.append(r)
        s.imgs=[R(i['bbox']) for i in page.get_image_info()]
        s.lines=[]
        for b in page.get_text('rawdict',flags=pymupdf.TEXTFLAGS_RAWDICT & ~pymupdf.TEXT_PRESERVE_IMAGES & ~pymupdf.TEXT_PRESERVE_LIGATURES)['blocks']:
            for l in b.get('lines',[]):
                sp=[mk(x,x['chars']) for x in l['spans'] if x['chars']]
                if 'Nunito' in ''.join(x['f'] for x in sp):
                    for i,x in enumerate(sp):
                        if x['t']==' ' and i and i+1<len(sp) and x['r'].width>.5*x['z'] and re.search(r'(ef|\bre|puri|lique|[Ss]acri)$',sp[i-1]['t']) and re.match(r'uent|ll\)|cation|ed\)|cial',sp[i+1]['t']):
                            g='fl' if sp[i+1]['t'].startswith('uent') else 'fi'; sp[i]=dict(x,t=g,ch=[dict(x['ch'][0],c=g)],f=sp[i-1]['f'])
                if ''.join(x['t'] for x in sp).strip():
                    s.lines.append(dict(sp=sp,r=R(l['bbox']),d=l['dir']))
        # the number in its circle can share a line with the title: give it a line of its own
        for l in list(s.lines):
            a=l['sp'][0]
            if len(l['sp'])>1 and a['c']==0xffffff and re.fullmatch(r'\s*\d+\s*',a['t']) and l['sp'][-1]['c']!=0xffffff:
                rest=l['sp'][1:]
                while rest and not rest[0]['t'].strip(): rest=rest[1:]
                if rest: s.lines.append(dict(sp=[a],r=R(a['r']),d=l['d'])); l['sp']=rest; l['r']=span(rest)
        # superscripts stored apart from their line go back in, at the right letter
        big=[l for l in s.lines]
        for l in list(s.lines):
            t=''.join(x['t'] for x in l['sp']).strip(); z=max(x['z'] for x in l['sp'])
            if len(t)>4 or l['d'][0]<.9: continue
            m=mid(l['r']); best=None
            for h in s.lines:
                hz=max(x['z'] for x in h['sp'])
                if h is l or z>hz*.82 or h['d'][0]<.9: continue
                if h['r'].y0-2.5<m[1]<h['r'].y1+1.5 and h['r'].x0-1<l['r'].x0<h['r'].x1+2.5: best=h
            if best is None: continue
            out=[];done=False
            for x in best['sp']:
                if done or l['r'].x0>=x['r'].x1-.6: out.append(x); continue
                k=next((i for i,c in enumerate(x['ch']) if (c['bbox'][0]+c['bbox'][2])/2>l['r'].x0),len(x['ch']))
                if k: out.append(mk(x,x['ch'][:k]))
                out+=l['sp']; done=True
                if k<len(x['ch']): out.append(mk(x,x['ch'][k:]))
            if not done: out+=l['sp']
            best['sp']=out; best['r']|=l['r']; s.lines.remove(l)
        s.cards()
    def cards(s):
        cand=[d for d in s.dr if d['f'] and d['t']=='fs' and d['r'].width>120 and d['r'].height>34 and min(d['f'])>0.85 and not near(d['f'],(1,1,1),.015)]
        cand=[d for d in cand if not any(o is not d and inside(d['r'],o['r']) and o['r'].get_area()>d['r'].get_area()*1.02 for o in cand)]
        out=[]
        for d in sorted(cand,key=lambda d:-d['r'].get_area()):
            if any((o['r']&d['r']).get_area()>0.5*d['r'].get_area() for o in out): continue
            out.append(d)
        # the practical cards have a green card drawn over a plain one
        for i,d in enumerate(out):
            for g in s.dr:
                if g['c'] and g['c'][1]>g['c'][0]+.15 and sat(g['c'])>.25 and g['r'].width>120 and all(abs(a-b)<3 for a,b in zip(g['r'],d['r'])): out[i]=dict(d,c=g['c'],f=(.914,.957,.933))
        s.cs=out

def clusters(rs,g):
    rs=[R(r) for r in rs]; ch=True
    while ch:
        ch=False; out=[]
        while rs:
            a=rs.pop()
            i=0
            while i<len(rs):
                b=rs[i]
                if a.x0-g<=b.x1 and b.x0-g<=a.x1 and a.y0-g<=b.y1 and b.y0-g<=a.y1:
                    a=R(min(a.x0,b.x0),min(a.y0,b.y0),max(a.x1,b.x1),max(a.y1,b.y1)); rs.pop(i); ch=True; i=0
                else: i+=1
            out.append(a)
        rs=out
    return rs

def tables(s,C,dr):
    """Grids from the thin cell borders and coloured header cells."""
    seg=defaultdict(list)
    for d in dr:
        r=d['r']
        if d['f'] and 're' in d['k'] and r.height<1.3 and r.width>12 and min(d['f'])>0.6: seg[round(r.y0,1)].append(d)
    rows=[]
    for y,ds in sorted(seg.items()):
        ds=sorted(ds,key=lambda d:d['r'].x0); run=[ds[0]]
        for d in ds[1:]:
            if abs(d['r'].x0-run[-1]['r'].x1)<1.2: run.append(d)
            else: rows.append((y,run)); run=[d]
        rows.append((y,run))
    rows=[(y,tuple(round(d['r'].x0,1) for d in run)+(round(run[-1]['r'].x1,1),)) for y,run in rows if len(run)>=1]
    heads=[]
    hs=sorted([d for d in dr if d['f'] and 're' in d['k'] and 9<d['r'].height<44 and d['r'].width>12 and sat(d['f'])>0.2 and min(d['f'])<0.6],key=lambda d:(round(d['r'].y0),d['r'].x0))
    i=0
    while i<len(hs):
        run=[hs[i]]; i+=1
        while i<len(hs) and abs(hs[i]['r'].y0-run[0]['r'].y0)<1 and abs(hs[i]['r'].x0-run[-1]['r'].x1)<1.5 and near(hs[i]['f'],run[0]['f']): run.append(hs[i]); i+=1
        heads.append(run)
    used=set(); T=[]
    def match(a,b): return len(a)==len(b) and all(abs(x-y)<1.6 for x,y in zip(a,b))
    def spanok(a,b): return abs(a[0]-b[0])<1.6 and abs(a[-1]-b[-1])<1.6
    for h in heads:
        if len(h)<2: continue
        xs=tuple(d['r'].x0 for d in h)+(h[-1]['r'].x1,); y0=h[0]['r'].y0; y1=max(d['r'].y1 for d in h)
        ys=[]
        for j,(y,x) in enumerate(rows):
            if j in used or y<y1-1.6: continue
            if match(x,xs):
                if y-y1<1.6: used.add(j); continue
                if ys and y-ys[-1]>70: break
                if not ys and y-y1>80: break
                ys.append(y); used.add(j)
        cells=[d['r'] for d in dr if d['f'] and d['k'].strip('re')=='' and d['r'].height>6 and any(abs(d['r'].x0-a)<1.6 and abs(d['r'].x1-b)<1.6 for a,b in zip(xs,xs[1:]))]
        yb=y1; E2=[]
        for _ in range(40):
            nx=[c.y1 for c in cells if abs(c.y0-yb)<1.8]
            if not nx: break
            yb=min(nx); E2.append(yb)
        if E2 and ys and ys[0]-y1>0 and all(any(abs(y-e)<2 for e in E2) for y in ys) or (E2 and not ys): ys=sorted(E2)
        elif E2: ys=sorted(ys+[e for e in E2 if all(abs(e-y)>2 for y in ys) and e>max(ys or [0])])
        body=[d for d in dr if d['f'] and near(d['f'],(1,1,1),.01) and abs(d['r'].x0-xs[0])<3 and abs(d['r'].x1-xs[-1])<3 and d['r'].y0<=y1+1 and d['r'].y1>y1+6]
        end=max([d['r'].y1 for d in body]+[0]); last=ys[-1] if ys else y1
        if end-last>7: ys.append(end)
        if ys: T.append(dict(xs=list(xs),ys=[y0,y1]+ys,head=h[0]['f']))
    # tables with no header
    left=[(j,y,x) for j,(y,x) in enumerate(rows) if j not in used and len(x)>=3]
    while left:
        j,y,x=left.pop(0); ys=[y]; 
        for k in list(left):
            if match(k[2],x) and k[1]-ys[-1]<60: ys.append(k[1]); left.remove(k)
        body=[d['r'] for d in dr if d['f'] and near(d['f'],(1,1,1),.01) and abs(d['r'].x0-x[0])<3 and abs(d['r'].x1-x[-1])<3 and d['r'].y0<ys[0]-2 and d['r'].y1>ys[0]]
        top=min([b.y0 for b in body],default=None)
        if top is None:
            L=[l for l in s.lines if l['r'].x0>=x[0]-2 and l['r'].x1<=x[-1]+2 and l['r'].y1<=ys[0]+3 and l['r'].y1>ys[0]-14]
            top=min([l['r'].y0 for l in L],default=ys[0]-12)
        if any(t['xs'][0]-2<=x[0] and x[-1]<=t['xs'][-1]+2 and t['ys'][0]-1<=top and t['ys'][-1]>=ys[-1]-1 for t in T): continue
        end=max([b.y1 for b in body],default=0)
        if end-ys[-1]>7: ys.append(end)
        if ys[0]-top<4: continue
        T.append(dict(xs=list(x),ys=[top]+ys,head=None))
    for t in T: t['r']=R(t['xs'][0],t['ys'][0],t['xs'][-1],t['ys'][-1])
    out=[]
    for t in sorted(T,key=lambda t:-t['r'].get_area()*(1.2 if t['head'] else 1)):
        if not any((t['r']&o['r']).get_area()>.4*t['r'].get_area() for o in out): out.append(t)
    return out

def runs(line_list,pills,base):
    """Spans joined into HTML, keeping bold, colour, small text, super and subscripts, and tags."""
    out=''; plain=''
    for li,l in enumerate(line_list):
        if li and out and not plain.endswith((' ','-','/','–')) : out+=' '; plain+=' '
        elif li and plain.endswith('-') and re.search(r'\w-$',plain): pass
        L=l['sp']; big=max(x['z'] for x in L); by=[x['y'] for x in L if x['z']>big*0.9][0]
        for x in L:
            if x['z']>big*.9: by=x['y']
            if not x['t'].strip():
                out+=' '; plain+=' '; continue
            t=html.escape(x['t']); st=[]; bold=bool(BOLD.search(x['f'])); 
            pl=next((p for p in pills if has(p['r'],mid(x['r']),.5)),None)
            if pl: 
                t=f'<span class="pill" style="background:{hexc(pl["f"])};color:#{x["c"]:06x}">{t.strip()}</span>'
                if out and not out.endswith(' '): t=' '+t
                t+=' '
            else:
                if x['c'] not in (0x243642,0x2b3a42,0,0x1f2933): st.append(f'color:#{x["c"]:06x}')
                if 'Ital' in x['f']: st.append('font-style:italic')
                sup=x['z']<big*0.82 and x['t'].strip()
                if sup and x['y']<by-1.0: t=f'<sup>{t}</sup>'
                elif sup and x['y']>by+0.4: t=f'<sub>{t}</sub>'
                if bold: t=f'<b>{t}</b>'
                if st: t=f'<span style="{";".join(st)}">{t}</span>'
            out+=t; plain+=x['t']
    return re.sub(r'  +',' ',out).strip(), plain.strip()

def word1(l):
    w=0; go=False; x0=None; x1=0
    for x in l['sp']:
        for c in x.get('ch',[]):
            if c['c'].isspace():
                if go: return x1-x0
                continue
            if x0 is None: x0=c['bbox'][0]
            go=True; x1=c['bbox'][2]
    return (x1-x0) if x0 is not None else 0
def cell_lines(ls):
    ls=sorted(ls,key=lambda l:(round(base(l)),l['r'].x0)); rows=[]
    for l in ls:
        if rows and abs(rows[-1]['y']-base(l))<3.2: rows[-1]['sp']+=[dict(l['sp'][0],t=' ',ch=[])]*(l['r'].x0-rows[-1]['r'].x1>1)+l['sp']; rows[-1]['r']|=l['r']
        else: rows.append(dict(sp=list(l['sp']),r=R(l['r']),y=base(l),d=l['d']))
    return rows

def parse_region(s,C,box,dr,lines,depth=0):
    """Everything inside one card (or a box in it), as a list of elements with positions."""
    els=[]; used=[]; L0=list(lines)
    if depth==0:
        for v in C.get('ov',[]):
            if not has(box,mid(v),4): continue
            dr=[d for d in dr if not has(v,mid(d['r'])) and not (inside(v,d['r'],3) and d['r'].get_area()<.97*box.get_area())]
            lines=[l for l in lines if not has(v,mid(l['r']))]; C['ovi']=C.get('ovi',[])+[v]
            els.append(dict(k='fig',tiles=[],frames=[],r=R(v),mask=[],bg=C['f']))
    T=tables(s,C,dr)
    inT=lambda r:any(inside(r,t['r'],2.5) for t in T)
    pills=[d for d in dr if d['f'] and 'c' in d['k'] and 6<d['r'].height<19 and (9<d['r'].width<95 or (9<d['r'].width<190 and any((lambda u:u[:1]=='›' or u[-1:]=='›' or u=='→')(''.join(x['t'] for x in l['sp']).strip()) and abs(mid(l['r'])[1]-mid(d['r'])[1])<5 and min(abs(l['r'].x0-d['r'].x1),abs(d['r'].x0-l['r'].x1))<14 for l in lines))) and not near(d['f'],(1,1,1),.01) and (d['r'].height<15 or (abs(d['r'].width-d['r'].height)<1 and any(has(d['r'],mid(l['r'])) and re.fullmatch(r'\s*\d\s*',''.join(x['t'] for x in l['sp'])) for l in lines))) and any(has(d['r'],mid(x['r']),.6) and x['r'].width<=d['r'].width+1 for l in lines for x in l['sp'])]
    for t in T:
        n=len(t['xs'])-1; grid=[]
        for a,b in zip(t['ys'],t['ys'][1:]):
            row=[]
            for k in range(n):
                cr=R(t['xs'][k],a,t['xs'][k+1],b)
                ls=[]
                for l in lines:
                    if not(t['xs'][0]-1<=mid(l['r'])[0]<=t['xs'][-1]+1 and a-.5<mid(l['r'])[1]<=b+.5): continue
                    sp=[x for x in l['sp'] if x['t'].strip() and cr.x0-1<=x['r'].x0+min(2,x['r'].width/2)<cr.x1-.5]
                    # keep the spaces between spans of one cell
                    if sp:
                        i0=l['sp'].index(sp[0]); i1=l['sp'].index(sp[-1]); ls.append(dict(sp=l['sp'][i0:i1+1],r=l['r'],d=l['d']))
                rows=cell_lines(ls)
                for q in rows: q['w']=span([x for x in q['sp'] if x['t'].strip()]).width
                bg=next((d['f'] for d in dr if d['f'] and d['k'].strip('re')=='' and d['r'].height>6 and abs(d['r'].x0-cr.x0)<1.6 and abs(d['r'].x1-cr.x1)<1.6 and abs(d['r'].y0-cr.y0)<2 and not near(d['f'],(1,1,1),.01)),None)
                # a new paragraph where the style changes at the start of a line, as in the original
                parts=[];cur=[]
                for r in rows:
                    if cur:
                        b0=bool(BOLD.search(cur[-1]['sp'][-1]['f'])); b1=bool(BOLD.search(r['sp'][0]['f']))
                        prev=''.join(x['t'] for x in cur[-1]['sp']); lead=cr.x1-cr.x0-cur[-1]['w']; need=cur[-1]['w']+word1(r)+2.2
                        if need<cr.width-9: parts.append(cur); cur=[]
                    cur.append(r)
                if cur: parts.append(cur)
                ctr=False
                if rows:
                    c0=mid(cr)[0]; ctr=all(abs(mid(r['r'])[0]-c0)<2.5 for r in rows) and all(r['r'].x0-cr.x0>8 for r in rows) and n>1
                row.append(dict(h='<br>'.join(runs(p,pills,9)[0] for p in parts),bg=bg and hexc(bg),ctr=ctr,w=cr.width))
            grid.append(row)
        els.append(dict(k='table',r=t['r'],grid=grid,head=t['head'] and hexc(t['head'])))
    lines=[l for l in lines if not inT(l['r'])]
    dots=[d for d in dr if d['f'] and 'c' in d['k'] and d['r'].width<4.2 and d['r'].height<4.2 and any(0<l['r'].x0-d['r'].x1<12 and l['r'].y0-1<mid(d['r'])[1]<l['r'].y1+1 for l in lines)]
    same=lambda a,b:abs(a.x0-b.x0)<2 and abs(a.x1-b.x1)<2 and abs(a.y0-b.y0)<2 and abs(a.y1-b.y1)<2
    # flat patches the same shade as the card carry no meaning
    tint=lambda d:d['f'] and d['t']=='f' and d['k'].strip('re')=='' and near(d['f'],(.83,.91,.86),.03)
    patch=lambda d:tint(d) or d['f'] and d['k'].strip('re')=='' and min(d['f'])>.8 and (near(d['f'],C['f'],.05) or (d['c'] and near(d['f'],d['c'],.01) and sum(abs(a-b) for a,b in zip(d['f'],C['f']))<.45))
    rest=[d for d in dr if not inT(d['r']) and d not in pills and d not in dots and not patch(d) and not any(same(d['r'],p['r']) for p in pills)]
    outline=lambda d:any(o is not d and o['f'] and same(o['r'],d['r']) for o in dr)
    art=[]
    for c in s.clips:
        if not inside(c,box,1.5) or c.get_area()>.93*box.get_area() or any((c&t['r']).get_area()>.3*min(c.get_area(),t['r'].get_area()) for t in T): continue
        ink=[d for d in rest if inside(d['r'],c,3) and d['t'] in('s','fs') and d['c'] and not outline(d) and (d['t']=='s') and max(d['r'].width,d['r'].height)>5]
        if ink and not any(inside(c,a,1) for a in art): art.append(R(c))
    # boxes holding only text
    boxes=[]
    for d in sorted(rest,key=lambda d:-d['r'].get_area()):
        r=d['r']
        if not(d['f'] and r.width>44 and r.height>11 and min(d['f'])>0.84): continue
        if inside(box,r,3) or any(inside(r,a,2) for a in art): continue
        if any(inside(r,b['r'],1) for b in boxes): continue
        inn=[o for o in rest if o is not d and inside(o['r'],r,1.2) and o['r'].get_area()>=0]
        gfx=[o for o in inn if not(o['f'] and inside(r,o['r'],2.6)) and not(o['r'].width<4.5 and o['r'].height>0.6*r.height) and not (o['t']=='s' and inside(r,o['r'],2)) and not(o['f'] and near(o['f'],d['f'],.02)) and not(o['r'].height<1.4)]
        badge=[o for o in gfx if o['f'] and 6<o['r'].width<14 and 6<o['r'].height<14 and any(has(o['r'],mid(l['sp'][0]['r'])) for l in lines)]
        gfx=[o for o in gfx if o not in badge]
        txt=[l for l in lines if inside(l['r'],r,2.5)]
        if gfx or any(has(r,mid(i)) for i in s.imgs) or not txt: continue
        if any(inside(r,c,1) and not inside(c,r,2.5) and not inside(box,c,3) and c.get_area()<0.9*box.get_area() for c in s.clips): continue   # part of a drawing
        # flow boxes in drawings use strong coloured outlines
        if d['c'] and sat(d['c'])>0.15 and d['t']=='fs' and r.height<75 and r.width<150: continue
        bar=next((o for o in rest if o['f'] and o['r'].width<4.6 and abs(o['r'].x0-r.x0)<2 and o['r'].height>0.6*r.height and sat(o['f'])>0.08),None)
        boxes.append(dict(r=r,f=d['f'],c=d['c'],bar=bar and bar['f']))
    # a lone letter or number in a box is part of a drawing (a key on a chart, an element tile)
    def tiny(b): return len(''.join(x['t'] for l in lines if inside(l['r'],b['r'],2.5) for x in l['sp']).strip())<=3 and b['r'].width<130
    boxes=[b for b in boxes if not tiny(b)]
    ib=lambda r:any(inside(r,b['r'],1.5) for b in boxes)
    for b in boxes:
        ls=[l for l in lines if inside(l['r'],b['r'],2.5)]
        sub=parse_region(s,C,b['r'],[d for d in rest+pills+dots if inside(d['r'],b['r'],1) and not inside(b['r'],d['r'],2.6) and not (d['r'].width<4.6 and d['r'].height>.6*b['r'].height)],ls,depth+1) if ls else []
        els.append(dict(k='box',r=b['r'],bg=hexc(b['f']),bd=b['c'] and hexc(b['c']),bar=b['bar'] and hexc(b['bar']),els=sub))
        lines=[l for l in lines if l not in ls]
    rest=[d for d in rest if not ib(d['r'])]
    # drawings: whatever graphics are left, plus drawing viewports
    g=[]
    for d in rest:
        r=d['r']
        if inside(box,r,3) or (r.width<0.3 and r.height<0.3): continue
        if d['f'] and near(d['f'],C['f'],.02) and d['t']=='f' and r.width>0.5*box.width: continue
        if d['f'] and near(d['f'],(1,1,1),.01) and d['t']=='f' and any(inside(e['r'],r,3) for e in els): continue
        if r.height<1.4 and r.width>0.85*box.width: continue
        g.append(R(r.x0-.4,r.y0-.4,r.x1+.4,r.y1+.4))
    for i in s.imgs:
        if has(box,mid(i)) and not any(has(v,mid(i)) for v in C.get('ovi',[])): g.append(R(i)&box)
    F=clusters(g+art,7) if g or art else []
    for c in s.clips:
        if inside(c,box,1) and c.get_area()<0.93*box.get_area() and any(inside(f,c,3) for f in F) and not any((c&e['r']).get_area()>4 for e in els): F.append(R(c))
    F=[f&box for f in clusters(F,3)]
    # labels that belong to a drawing
    for _ in range(3):
        for i,f in enumerate(F):
            for l in lines:
                m=mid(l['r'])
                if l.get('fig'): continue
                svg=any(re.search('Liberation|Inter|DejaVu',x['f']) for x in l['sp'])
                inp=any(has(p['r'],m,.6) for p in pills) and (not has(f,m) or bool(re.fullmatch(r'\s*\d\s*',''.join(x['t'] for x in l['sp']))) and f.get_area()<600)
                if inp: continue
                near3=len(''.join(x['t'] for x in l['sp']).strip())<=3 and has(R(f.x0-6,f.y0-12,f.x1+6,f.y1+12),m)
                if near3 or has(f,m,1) or ((f&l['r']).get_area()>0.3*l['r'].get_area()) or (svg and has(R(f.x0-34,f.y0-14,f.x1+34,f.y1+14),m)) or l['d'][0]<0.9:
                    if l['d'][0]<0.9 and not has(R(f.x0-20,f.y0-20,f.x1+20,f.y1+20),m): continue
                    l['fig']=1; F[i]=f=f|l['r']
        F=clusters(F,1)
    F=[f for f in F if f.width>6 and f.height>6]
    # short captions right against a drawing (axis names, labels) stay with it
    for _ in range(2):
      for i,f in enumerate(F):
        for l in lines:
            t=''.join(x['t'] for x in l['sp']).strip(); m=mid(l['r']); r=l['r']
            if l.get('fig') or len(t)>27 or f.height<34 or any(0<r.x0-d['r'].x1<12 and abs(mid(d['r'])[1]-m[1])<4 for d in dots) or any(has(p['r'],m,1) for p in pills): continue
            if any(o is not l and not o.get('fig') and ((abs(o['r'].y0-r.y0)<3 and (abs(o['r'].x0-r.x1)<9 or abs(o['r'].x1-r.x0)<9)) or (-4<r.y0-o['r'].y1<3.5 and min(o['r'].x1,r.x1)>max(o['r'].x0,r.x0) and (abs(o['r'].x0-r.x0)<16 or len(''.join(x['t'] for x in o['sp']))>27) and len(''.join(x['t'] for x in o['sp']))>len(t))) for o in lines) or re.match(r'\d+\.|•',t): continue
            grp=sum(1 for o in lines if not o.get('fig') and abs(o['r'].x0-r.x0)<20 and abs(o['r'].y0-r.y0)<34)
            under=0<=r.y0-f.y1<11 or 0<=f.y0-r.y1<9 or has(f,m); beside=f.y0<m[1]<f.y1 and (-2<r.x0-f.x1<14 or -2<f.x0-r.x1<14)
            fits=(f.x0-4<m[0]<f.x1+4 and r.x0>f.x0-14 and r.x1<f.x1+14) or abs(m[0]-mid(f)[0])<9 or (len(t)<7 and f.x0-32<m[0]<f.x1)
            if (under and fits) or (beside and grp<=2): l['fig']=1; F[i]=f=f|r
    F=clusters(F,0)
    lines=[l for l in lines if not l.get('fig')]
    tile=lambda f:[R(d['r']) for d in rest if d['f'] and d['r'].width>40 and 17<d['r'].height<80 and inside(d['r'],f,2) and any(has(d['r'],mid(l['r'])) for l in L0)]
    for f in F: els.append(dict(k='fig',tiles=tile(f),frames=[R(d['r']) for d in rest if d['r'].width>.9*f.width],r=R(f),mask=C.setdefault('mask',[]),bg=C['f']))
    M=C.setdefault('mask',[]); M+=[R(e['r']) for e in els if e['k'] in('table','box')]+[R(d['r'].x0-.6,d['r'].y0-.6,d['r'].x1+.6,d['r'].y1+.6) for d in pills+dots if not any(has(f,mid(d['r'])) for f in F) or (d in pills and any(has(d['r'],mid(l['r']),.6) for l in lines))]+[R(l['r']) for l in lines if not l.get('fig')]
    lines=[l for l in lines if not l.get('fig')]
    els+=paras(lines,pills,dots,box,[e['r'] for e in els],depth)
    return els

def paras(lines,pills,dots,box,stops=(),deep=0):
    ls=[]
    for l in sorted(lines,key=lambda l:-l['r'].x0):
        if any(has(p['r'],mid(l['r']),.6) for p in pills):
            n=[o for o in lines if o is not l and abs(base(o)-base(l))<5 and -1<o['r'].x0-l['r'].x1<14]
            if n:
                n=min(n,key=lambda o:abs(o['sp'][0]['y']-l['sp'][0]['y'])); y=n['sp'][0]['y']; l['sp']=[dict(x,y=y) for x in l['sp']]; l['r']=R(l['r'].x0-3,n['r'].y0,n['r'].x0-3,n['r'].y1)
    # pieces of one visual line come as separate lines; join if close together
    for l in sorted(lines,key=lambda l:(round(base(l)/2),l['r'].x0)):
        p=ls[-1] if ls else None
        if p and abs(p['y']-base(l))<2.6 and -1<l['r'].x0-p['r'].x1<7.5: 
            p['sp']+=[dict(l['sp'][0],t=' ',ch=[])]*(l['r'].x0-p['r'].x1>1.5)+l['sp']; p['r']|=l['r']
        else: ls.append(dict(sp=list(l['sp']),r=R(l['r']),y=base(l),d=l['d']))
    out=[]
    for l in ls:
        t=''.join(x['t'] for x in l['sp']); dot=next((d for d in dots if -1<l['r'].x0-d['r'].x1<13 and l['r'].y0-1<mid(d['r'])[1]<l['r'].y1+1),None)
        m=re.match(r'\s*[•▪]\s*',t); n=re.match(r'\s*(\d{1,2})\.\s+',t)
        l['li']=bool(dot or m); l['num']=n and n.group(1); l['x']=l['r'].x0
        if m:
            k=len(m.group(0)); sp=[]
            for x in l['sp']:
                if k>=len(x['t']): k-=len(x['t']); continue
                sp.append(dict(x,t=x['t'][k:])); k=0
            l['sp']=sp or l['sp']; l['x']=l['sp'][0]['r'].x0 if len(sp)>1 or True else l['x']
            l['x']=l['r'].x0+ (6 if l['x']==l['r'].x0 else 0) if l['x']==l['r'].x0 else l['x']
        z=max(x['z'] for x in l['sp']); l['z']=z; c0=l['sp'][0]['c']
        hit=None
        for p in reversed(out):
            q=p['ls'][-1]; gap=l['r'].y0-q['r'].y1
            if gap<-l['r'].height*.7 : continue
            if gap>l['r'].height*.42: continue
            same=abs(q['z']-z)<0.75
            xo=min(q['r'].x1,l['r'].x1)-max(q['r'].x0,l['r'].x0)
            if xo<=0: continue
            lx=abs(l['r'].x0-p['x'])<5.6 or abs(l['r'].x0-q['r'].x0)<3 or ((p['li'] or p['num'] or p['tag']) and -1<l['r'].x0-p['ls'][0]['r'].x0<19) or abs(mid(l['r'])[0]-mid(q['r'])[0])<3
            tag=any(has(p2['r'],mid(l['sp'][0]['r']),.6) for p2 in pills)
            if same and xo>0 and lx and not tag and not l['li'] and not l['num']:
                # does the line above look full? otherwise this is a new paragraph
                fw=max(word1(l),7)
                right=max(p['right'],q['r'].x1)
                lim=min([e.x0-12 for e in stops if e.x0>q['r'].x1-3 and e.y0<q['r'].y1 and e.y1>q['r'].y0]+[box.x1-9])
                near_=q['r'].x1+fw+3>=lim-7; t0=''.join(x['t'] for x in l['sp']).strip()[:1]
                full=near_ if deep else (near_ or (q['r'].x1+fw+3>=right-4 and (t0.islower() or t0=='(')))
                if p['li'] or p['num'] or full: hit=p
                break
            break
        if DBG and l['sp'] and any(k in ''.join(x['t'] for x in l['sp']) for k in DBG): print('PARA',''.join(x['t'] for x in l['sp'])[:30],[ (''.join(x['t'] for x in p['ls'][-1]['sp'])[:20],p['right'],p['x'],[round(v,1) for v in p['ls'][-1]['r']],p['ls'][-1]['z']) for p in out[-2:]],[round(v,1) for v in l['r']],l['z'],0)
        if hit: hit['ls'].append(l); hit['r']|=l['r']; hit['right']=max(hit['right'],l['r'].x1)
        else:
            sib=[o['r'].x1 for o in ls if abs(o['r'].x0-l['r'].x0)<14 and abs(o['r'].y0-l['r'].y0)<60]
            out.append(dict(ls=[l],r=R(l['r']),li=l['li'],num=l['num'],tag=any(has(p2['r'],mid(l['sp'][0]['r']),.6) for p2 in pills),x=l['x'],right=max(sib)))
    els=[]
    for p in out:
        h,t=runs(p['ls'],pills,9)
        if p['num']: h=re.sub(r'^((?:<[^>]+>)*)\s*\d+\.\s*',r'\1',h)
        r=p['r']
        if p['li']: r=R(r.x0-6,r.y0,r.x1,r.y1)
        els.append(dict(k='li' if p['li'] else 'num' if p['num'] else 'p',n=p['num'],r=r,h=h,t=t,z=p['ls'][0]['z'],ctr=abs(mid(p['r'])[0]-mid(box)[0])<4 and p['r'].x0-box.x0>14))
    return els

def order(els):
    """Reading order: cut into rows at horizontal gaps, then rows into columns at vertical gaps."""
    if len(els)<2: return els
    def cut(els,a,b,t):
        s=sorted(els,key=lambda e:getattr(e['r'],a)); g=[[s[0]]]; e=getattr(s[0]['r'],b)
        for x in s[1:]:
            if getattr(x['r'],a)>=e-t: g.append([x])
            else: g[-1].append(x)
            e=max(e,getattr(x['r'],b))
        return g
    y=cut(els,'y0','y1',2.2); x=cut(els,'x0','x1',-4)
    if len(x)>1 and all(len(g)>1 for g in x) and len(y)>1:
        # real side-by-side columns: read each one down
        return [e for g in x for e in order(g)]
    if len(y)>1: return [e for g in y for e in order(g)]
    x=cut(els,'x0','x1',5)
    if len(x)>1: return [e for g in x for e in order(g)]
    return sorted(els,key=lambda e:(round(e['r'].y0/4),e['r'].x0))

def card(s,C):
    r=C['r']; lines=[dict(l) for l in s.lines if has(r,mid(l['r']))]; dr=[d for d in s.dr if inside(d['r'],r,1) and d is not C and not inside(r,d['r'],2)]
    top=r.y0+26
    circ=next((d for d in dr if d['f'] and 'c' in d['k'] and 8<d['r'].width<17 and 8<d['r'].height<17 and d['r'].y0<top and d['r'].x0<r.x0+22 and any(has(d['r'],mid(l['r'])) and re.fullmatch(r'\s*\d+\s*',''.join(x['t'] for x in l['sp'])) for l in lines)),None)
    num='';title=[];col=None
    if circ:
        nl=next(l for l in lines if has(circ['r'],mid(l['r'])) and re.fullmatch(r'\s*\d+\s*',''.join(x['t'] for x in l['sp'])))
        num=''.join(x['t'] for x in nl['sp']).strip(); lines.remove(nl); dr.remove(circ); col=hexc(circ['f'])
    pill=[d for d in dr if d['f'] and 'c' in d['k'] and 6<d['r'].height<16 and 9<d['r'].width<100 and d['r'].y0<r.y0+24 and any(has(d['r'],mid(l['r']),.6) for l in lines)]
    badges=[]
    for d in sorted(pill,key=lambda d:d['r'].x0):
        for l in list(lines):
            if has(d['r'],mid(l['r']),.6) and l['r'].width<=d['r'].width+2 and l['r'].y0<r.y0+22:
                badges.append((''.join(x['t'] for x in l['sp']).strip(),hexc(d['f']),'%06x'%l['sp'][0]['c'],d['c'] and hexc(d['c']))); lines.remove(l); 
                if d in dr: dr.remove(d)
    hz=[l for l in lines if l['r'].y0<top and l['r'].x0>r.x0+(14 if circ else 2)]
    if hz:
        a=min(hz,key=lambda l:(round(l['r'].y0/3),l['r'].x0)); z=a['sp'][0]['z']; c=a['sp'][0]['c']
        rgb=((c>>16)/255,((c>>8)&255)/255,(c&255)/255)
        if BOLD.search(a['sp'][0]['f']) and (circ or sat(rgb)>.15):
            title=[a]; 
            for l in sorted(lines,key=lambda l:l['r'].y0):
                if l is not a and abs(l['sp'][0]['z']-z)<.3 and l['sp'][0]['c']==c and BOLD.search(l['sp'][0]['f']) and l['r'].y0<title[-1]['r'].y1+3 and l['r'].y0>=a['r'].y0-1 and l['r'].y0<a['r'].y0+22 and (abs(l['r'].x0-a['r'].x0)<4 or abs(l['r'].y0-a['r'].y0)<3): title.append(l)
            for l in title: lines.remove(l)
    C['mask']=[R(l['r']) for l in title]+([R(circ['r'].x0-1,circ['r'].y0-1,circ['r'].x1+1,circ['r'].y1+1)] if circ else [])+[R(d['r'].x0-1,d['r'].y0-1,d['r'].x1+1,d['r'].y1+1) for d in pill]
    th,tt=runs(title,[],12) if title else ('','')
    # tags sitting in the title line
    hb=[d for d in dr if d['f'] and 'c' in d['k'] and 6<d['r'].height<15 and title and abs(mid(d['r'])[1]-mid(title[0]['r'])[1])<4]
    box=R(r.x0+2,(max([l['r'].y1 for l in title])-1) if title else r.y0,r.x1-2,r.y1)
    els=order(parse_region(s,C,box,dr,lines))
    return dict(num=num,title=th,plain=tt,badges=badges,col=col,bg=hexc(C['f']),bd=hexc(C['c']),els=els,r=r)

def header(s):
    top=min(c['r'].y0 for c in s.cs); L=[l for l in s.lines if l['r'].y1<top+1]
    big=max(L,key=lambda l:l['sp'][0]['z']); rest=[l for l in L if l is not big]
    pills=[d for d in s.dr if d['f'] and d['r'].y1<top and 'c' in d['k'] and 6<d['r'].height<18 and d['r'].width<260]+[dict(d,f=(1,1,1)) for d in s.dr if d['t'] in('s',) and d['r'].y1<top and 6<d['r'].height<18 and d['r'].width<260]
    out=[]
    for l in sorted(cell_lines(rest),key=lambda l:l['r'].x0): out.append(runs([l],pills,9)[0])
    return dict(title=''.join(x['t'] for x in big['sp']).strip(),col='#%06x'%big['sp'][0]['c'],sub=' '.join(out),lines=L)
def leftovers(s):
    return [l for l in s.lines if not any(has(c['r'],mid(l['r'])) for c in s.cs)]
