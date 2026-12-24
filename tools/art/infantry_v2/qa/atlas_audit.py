"""Independent deterministic visual-package QA for Black Day infantry."""
from argparse import ArgumentParser
from hashlib import sha256
import csv
import json
from pathlib import Path
from collections import Counter
from typing import Any

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

WIDTH, HEIGHT, COLS = 192, 144, 6
VIEWS=('side','front','back')
FACTIONS=('erenwald','sarven')
FACES={'side':'','front':'_front','back':'_back'}
PALETTE={
    'erenwald': ((0x42,0x65,0xB2),(0xE9,0xE1,0xC6)),
    'sarven': ((0xAD,0x3A,0x32),(0xE8,0xBE,0x63)),
}
AXIAL=('idle','walk','ready','attack','reload','climb','hit')
SIDE=('idle','walk','ready','attack','reload','hit','death')
RANGED=frozenset(('archer','crossbowman','arquebusier','musketeer','slinger',
                  'grenadier','witch_hunter','fire_mage','life_mage','curse_mage'))
ACTIVE=frozenset(('walk','attack','attack2','climb','hit','death'))

class Audit:
    def __init__(self, faction, kind, folder, *, ranged=None):
        self.faction=faction
        self.kind=kind
        self.folder=Path(folder)
        self.ranged=kind in RANGED if ranged is None else bool(ranged)
        self.records=[]
        self.flags=[]
        self.images={}
    def flag(self, severity, key, detail):
        self.flags.append({'severity':severity,'test':key,'detail':detail})
    def pair(self, view, variant=False):
        frame_rows=('attack2',) if variant else SIDE if view=='side' else AXIAL
        name='unit_'+self.kind+FACES[view]+('_attack2' if variant else '')
        files=[self.folder/(name+'_atlas.png'),self.folder/(name+'_mask.png')]
        inputs=[]
        key=f"{view}/{'attack2' if variant else 'atlas'}"
        for p in files:
            if not p.is_file():
                self.flag('error',key,'missing '+p.name)
                return
            try:
                with Image.open(p) as im:
                    target=(WIDTH*COLS,HEIGHT*len(frame_rows))
                    if (im.format,im.mode,im.size)!=('PNG','RGBA',target):
                        self.flag('error',key,f'{p.name}: {im.format}/{im.mode}/{im.size}, want PNG/RGBA/{target}')
                        return
                    inputs.append(np.asarray(im).copy())
            except (OSError,ValueError) as ex:
                self.flag('error',key,f'unreadable {p.name}: {type(ex).__name__}')
                return
        art,mask=inputs
        q={
            'view':view,'variant':int(variant),'frames':len(frame_rows)*COLS,'files':{},
            'rows':{},'idle_sole_px':None,'hit_review':None,
        }
        for p in files:
            q['files'][p.name]={'sha256':sha256(p.read_bytes()).hexdigest(),'bytes':p.stat().st_size}
        if not np.array_equal(art[...,3],mask[...,3]):
            self.flag('error',key,f'alpha differs at {np.count_nonzero(art[...,3]!=mask[...,3])} pixels')
        if np.any(mask[...,2]):
            self.flag('error',key,f'nonzero blue mask at {np.count_nonzero(mask[...,2])} pixels')
        color_under_a0=np.count_nonzero(np.any(mask[mask[...,3]==0,:2],axis=1))
        if color_under_a0:
            self.flag('review',key,f'mask R/G on {color_under_a0} transparent pixels; inspect padded edges')
        for r,action in enumerate(frame_rows):
            frames={}
            hashes=set()
            significant=set()
            bboxes=[]
            visible_diff=[]
            previous=None
            for col in range(COLS):
                j=slice(r*HEIGHT,(r+1)*HEIGHT)
                k=slice(col*WIDTH,(col+1)*WIDTH)
                body,cloth=art[j,k],mask[j,k]
                frames[col]=body,cloth
                a=body[...,3]
                rows,cols=np.nonzero(a)
                if not len(rows):
                    self.flag('error',f'{view}/{action}/{col}','empty frame')
                    bboxes.append(None)
                else:
                    bounds=[int(cols.min()),int(rows.min()),int(cols.max()+1),int(rows.max()+1)]
                    m=min(bounds[0],bounds[1],WIDTH-bounds[2],HEIGHT-bounds[3])
                    if m<2:
                        self.flag('error',f'{view}/{action}/{col}',f'≤1px transparent border: {bounds}')
                    bboxes.append(bounds)
                visible=body.copy()
                visible[a==0]=0
                hashes.add(sha256(visible.tobytes()).hexdigest())
                if previous is not None:
                    opaque=np.maximum(a,previous[...,3])>=32
                    delta=np.abs(visible.astype('i2')-previous)
                    visible_diff.append(int(np.count_nonzero(opaque & np.any(delta>16,axis=-1))))
                previous=visible.astype('i2')
                # RGB noise alone may vary; detect at least some changed pose
                # silhouette even after strict opaque thresholding.
                significant.add(sha256(np.packbits(a>=128).tobytes()).hexdigest())
            self.images[(view,action)]=frames
            q['rows'][action]={'distinct_rgba':len(hashes),'distinct_opaque_shapes':len(significant),
                               'bounds':bboxes,'adjacent_effective_pixels':visible_diff}
            active=action in ACTIVE or (self.ranged and action=='reload')
            if active and len(hashes)!=COLS:
                self.flag('error',f'{view}/{action}',f'only {len(hashes)}/6 different rendered frames')
            elif active and len(significant)<3:
                # A closed reload mechanism can move without a body-outline change.
                self.flag('review',f'{view}/{action}','little outline movement; confirm motion is not grain')
            elif active and min(visible_diff,default=0)<8:
                self.flag('review',f'{view}/{action}','near-identical neighbouring frames at gameplay scale')
        if not variant:
            a,m=self.images[(view,'idle')][0]
            coverage=a[...,3]>=128
            if np.any(coverage):
                fraction=np.count_nonzero(coverage&(m[...,0]>=128))/np.count_nonzero(coverage)
                q['idle_team_cloth']=round(fraction,5)
                if not .25<=fraction<=.50:
                    self.flag('review',f'{view}/clothing',f'team cloth {fraction:.1%}, guide 25–50%')
            if not self.ranged:
                for c in range(COLS):
                    a,m=self.images[view,'idle'][c]
                    b,n=self.images[view,'reload'][c]
                    if not np.array_equal(a,b) or not np.array_equal(m,n):
                        self.flag('error',f'{view}/reload/{c}','melee reload must exactly match idle')
            q.update(self.feet(view))
        self.records.append(q)
    def feet(self,view):
        # Foot-only patch: exclude the head, hands and weapon height entirely.
        # Match line coverage against the standing foot band, rejecting upward
        # jump only with matching footwear absent, not because of tall weapons.
        base=self.images[view,'idle'][0][0]
        ref=base[106:133,42:88,3]>=128
        rr,cc=np.nonzero(ref)
        if not len(rr):
            self.flag('error',view+'/feet','no opaque sole in physical support region')
            return {}
        y=int(106+rr.max())
        band=slice(max(106,y-5),y+2)
        expected=base[band,42:88,3]>=128
        has=int(np.count_nonzero(expected))
        if abs(y-121)>2:
            self.flag('error',view+'/sole',f'idle sole y{y}, expected 121 ±2')
        samples=[]
        for c in range(COLS):
            test=self.images[view,'hit'][c][0]
            actual=test[band,42:88,3]>=128
            # Preserve topology at the ankle/foot contact, cannot be replaced
            # by an incidental pole through the band. Similarity is review-only
            # when occlusion may otherwise remove a matching boot.
            overlap=int(np.count_nonzero(expected&actual))/max(1,has)
            lost_bottom=not np.any((test[y-1:y+1,42:88,3]>=128) & (base[y-1:y+1,42:88,3]>=128))
            samples.append({'frame':c,'foot_band_overlap':round(overlap,4),
                            'lost_all_line_contact':bool(lost_bottom)})
            if overlap<.68 or lost_bottom:
                self.flag('review',f'{view}/hit/{c}',f'possible step or jump: contact overlap {overlap:.1%}; confirm Blender support')
        a=base[...,3]>=128
        b=self.images[view,'hit'][5][0][...,3]>=128
        iou=float(np.count_nonzero(a&b)/max(1,np.count_nonzero(a|b)))
        if iou<.86:
            self.flag('review',f'{view}/hit/5',f'last silhouette departs from idle, IoU={iou:.3f}')
        return {'idle_sole_px':y,'hit_foot_contact':samples,'recovery_idle_iou':round(iou,5)}
    def source(self, pose_json):
        if not pose_json:
            self.flag('review','crouch','no Blender pose report; confirm actual pelvis lowers, not head silhouette')
            return None
        path=Path(pose_json)
        try:
            src=json.loads(path.read_text())
            idle=src['idle'][0]
            hit=src['hit']
            if len(hit)!=6:
                raise ValueError('wrong hit frame count')
            drop=[round(idle['pelvis'][2]-v['pelvis'][2],6) for v in hit]
            max_foot=max((float(np.linalg.norm(np.asarray(h[foot])-np.asarray(idle[foot])))
                          for h in hit for foot in ('foot.R','foot.L')))
            if drop[0]<.064 or drop[1]<.044:
                self.flag('error','crouch',f'first two pelvis drops below minimum (64/44 mm): {drop[:2]}')
            if abs(drop[-1])>.03:
                self.flag('review','crouch',f'legs return to idle pelvis height at frame 5? delta {drop[-1]}m')
            if any(v<-.012 for v in drop):
                self.flag('error','crouch',f'pelvis rises above standing during hit: {drop}')
            if max_foot>.015:
                self.flag('review','crouch',f'foot bone shift {1000*max_foot:.1f}mm; confirm soles are planted')
            return {'source_sha256':src.get('source_sha256'),'pose_report_sha256':sha256(path.read_bytes()).hexdigest(),
                    'pelvis_drop_m':drop,'max_foot_shift_m':round(max_foot,6)}
        except (OSError,ValueError,IndexError,KeyError,TypeError) as ex:
            self.flag('error','crouch',f'cannot use supplied pose report: {type(ex).__name__}: {ex}')
            return None
    def safe_crop(self):
        """Independent union and optional lossless upload crop, no artist-file edits."""
        if sum(x['frames'] for x in self.records)!=144:
            return None
        union=[64,121,65,122]
        for report in self.records:
            for row in report['rows'].values():
                for box in row['bounds']:
                    if box is None:
                        return None
                    union=[min(union[0],box[0]),min(union[1],box[1]),max(union[2],box[2]),max(union[3],box[3])]
        x0,y0,x1,y1=max(0,union[0]-2),max(0,union[1]-2),min(WIDTH,union[2]+2),min(HEIGHT,union[3]+2)
        w,h=x1-x0,y1-y0
        check=0
        for frames in self.images.values():
            for body,mask in frames.values():
                for result in (body,mask):
                    zeros=np.zeros_like(result)
                    zeros[y0:y1,x0:x1]=result[y0:y1,x0:x1]
                    if (not np.array_equal(result[...,3],zeros[...,3]) or
                        np.any((result[...,3]>0)&np.any(zeros!=result,axis=-1))):
                        self.flag('error','crop',f'visible pixels changed using {[x0,y0,w,h]}')
                        return None
                    check+=1
        return {'rect':[x0,y0,w,h],'cropped_pivot':[64-x0,121-y0],
                'alpha_roundtrip_pairs':check//2,'relative_cell_area':round(w*h/(WIDTH*HEIGHT),6),
                'full_rgba8_join_24_rows_bytes':WIDTH*HEIGHT*COLS*24*8,
                'crop_rgba8_join_24_rows_bytes':w*h*COLS*24*8}

    def run(self, pose_json=None):
        for v in VIEWS:
            self.pair(v)
            self.pair(v,variant=True)
        for v in VIEWS:
            if (v,'attack') in self.images and (v,'attack2') in self.images:
                a,b=[self.images[v,k][0][0] for k in ('attack','attack2')]
                active=(np.maximum(a[...,3],b[...,3])>=32)
                n=int(np.count_nonzero(active & np.any(np.abs(a.astype('i2')-b)>18,axis=-1)))
                if n==0:
                    self.flag('error',v+'/attack2','same contact image as first attack at effective precision')
                elif n<22:
                    self.flag('review',v+'/attack2',f'only {n} meaningful changed pixels in contact frames')
        pose=self.source(pose_json)
        crop=self.safe_crop()
        return {'faction':self.faction,'kind':self.kind,'ranged':self.ranged,
                'frames_checked':sum(x['frames'] for x in self.records),'records':self.records,
                'crouch_source':pose,'safe_uniform_crop':crop,'flags':self.flags,
                'manual_required':['pelvis and knees','two arms and articulated wrist','real grip, reload and ladder',
                                   'role and faction silhouettes on 0.49 grayscale','art rubric 120/140'],
                'technical_pass':not any(x['severity']=='error' for x in self.flags)}

def _shader(body,composite,team):
    rgba=body.astype(float)/255.
    team_mask=composite.astype(float)/255.
    cloth,trim=(np.asarray(q)/255. for q in PALETTE[team])
    luma=rgba[...,:3]@np.array([.3,.6,.1])
    value=np.maximum(.82+1.6*(luma-.56),.18)[...,None]
    dye=cloth*np.minimum(value,1.)+np.array([1.,.97,.9])*np.maximum(value-1,0)*.45
    rgb=rgba[...,:3]*(1-team_mask[...,:1]*.88)+dye*team_mask[...,:1]*.88
    rgb=rgb*(1-team_mask[...,1:2])+trim*np.clip(luma*1.5,0,1)[...,None]*team_mask[...,1:2]
    rgba[...,:3]=rgb
    return Image.fromarray(np.uint8(np.round(np.clip(rgba,0,1)*255)))

def _font(size):
    for f in ('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf','/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf'):
        if Path(f).exists():
            return ImageFont.truetype(f,size)
    return ImageFont.load_default()

def sheets(pair, out, baseline=None):
    if set(pair)!=set(FACTIONS):
        return []
    root=Path(out)
    root.mkdir(parents=True,exist_ok=True)
    role=pair['erenwald'].kind
    phases=(('idle',0),('walk',1),('ready',0),('attack',0),('attack2',0),('reload',2),('hit',0),('climb',1))
    outputs=[]
    old={}
    if baseline:
        paths=[Path(baseline)/f'unit_{role}_{s}.png' for s in ('atlas','mask')]
        if all(p.is_file() for p in paths):
            a,m=[np.asarray(Image.open(p).convert('RGBA')) for p in paths]
            if a.shape==m.shape and a.shape[0]>=HEIGHT*len(SIDE) and a.shape[1]>=COLS*WIDTH:
                for k,st in enumerate(SIDE):
                    old[st]={n:(a[k*HEIGHT:(k+1)*HEIGHT,n*WIDTH:(n+1)*WIDTH],
                                m[k*HEIGHT:(k+1)*HEIGHT,n*WIDTH:(n+1)*WIDTH])
                             for n in range(COLS)}
    leading=1 if old else 0
    for label, scale, gray, use_poses in (
        ('close',3,False,phases),
        ('small',.49,False,phases),
        ('gray',.49,True,phases),
    ):
        cw,ch=round(WIDTH*scale),round(HEIGHT*scale)
        band=40 if scale>1 else 23
        tsize=28 if scale>1 else 13
        fsize=20 if scale>1 else 10
        font=_font(fsize); title=_font(tsize)
        im=Image.new('RGB',((6+leading)*cw+12,len(use_poses)*(band+ch)+band*2),'#242b25')
        d=ImageDraw.Draw(im)
        d.text((8,4),f'{role} / {scale:g}× / '+('grayscale' if gray else 'team approximation')+' / Blender atlas QA, not a game capture',
               font=title,fill='#eee7d7')
        sets=([('old','side',old)] if old else [])+[
            (faction,view,pair[faction].images) for faction in FACTIONS for view in VIEWS]
        for ci,(faction,view,rows) in enumerate(sets):
            x=ci*cw
            xx=x+6
            d.text((xx+4,band+1),f'{faction[:3]} / {view}',font=font,fill='#dfd6c0')
            for k,(action,frame) in enumerate(use_poses):
                y=2*band+k*(band+ch)
                d.rectangle((xx+1,y+band//2,xx+cw-2,y+band//2+ch-2),
                            fill='#6e785f' if not gray else '#717171')
                d.text((xx+4,y),f'{action} #{frame}',font=font,fill='#dfd6c0')
                selected=rows.get(action if faction=='old' else (view,action))
                if selected is None:
                    if action=='climb' and view=='side' or action=='attack2' and faction=='old':
                        d.text((xx+4,y+band), 'not used',font=font,fill='#b5b0a5')
                    else:
                        d.text((xx+4,y+band), 'MISSING',font=font,fill='#feb385')
                    continue
                art,mask=selected[frame]
                dyed=_shader(art,mask,'erenwald' if faction=='old' else faction).resize((cw,ch),
                               Image.Resampling.NEAREST if scale>1 else Image.Resampling.LANCZOS)
                if gray:
                    a=dyed.getchannel('A')
                    dyed=ImageOps.grayscale(dyed).convert('RGBA')
                    dyed.putalpha(a)
                im.paste(dyed,(xx,y+band//2),dyed)
        p=root/f'{role}-{label}.png'
        im.save(p,compress_level=7)
        outputs.append(p.name)
    return outputs

def clips(pair,out):
    """Actual sampled sheets played at 0.49: easy look at cadence and foot contact."""
    if set(pair)!=set(FACTIONS):
        return []
    role=pair['erenwald'].kind
    result=[]
    per_clip={
        'walk-climb':(('walk',100),('climb',100)),
        'attacks':(('ready',125),('attack',84),('ready',125),('attack2',84)),
        'impact':(('idle',100),('hit',84),('idle',100)),
    }
    root=Path(out)
    root.mkdir(parents=True,exist_ok=True)
    font=_font(14)
    tiny=_font(10)
    cw,ch=94,71
    scaler=Image.Resampling.LANCZOS
    for name,sequence in per_clip.items():
        loop=[]
        timing=[]
        for action,duration in sequence:
            for frame in range(COLS):
                board=Image.new('RGB',(6*cw+12,2*ch+51),'#242b25')
                d=ImageDraw.Draw(board)
                d.text((7,4),f'{role} / {action} {frame+1}/6 / Blender 0.49x sprite loop',font=font,fill='#eee7d7')
                for j,faction in enumerate(FACTIONS):
                    for i,view in enumerate(VIEWS):
                        x=(j*3+i)*cw+6
                        d.text((x+3,24),f'{faction[:3]} / {view}',font=tiny,fill='#eee7d7')
                        d.rectangle((x+1,38,x+cw-2,38+ch),fill='#6e785f')
                        rows=pair[faction].images
                        if (view,action) not in rows:
                            msg='not used' if view=='side' and action=='climb' else 'missing'
                            d.text((x+6,72),msg,font=tiny,fill='#eee7d7')
                            continue
                        body,mask=rows[view,action][frame]
                        img=_shader(body,mask,faction).resize((cw,ch),scaler)
                        board.paste(img,(x,38),img)
                loop.append(board)
                timing.append(duration)
        p=root/f'{role}-{name}.gif'
        loop[0].save(p,append_images=loop[1:],save_all=True,duration=timing,loop=0,
                     disposal=2,optimize=False)
        result.append(p.name)
    return result

def unit_table(path):
    if path is None:
        return {}
    with Path(path).open(newline='') as f:
        return {row[0]:row[3]=='ranged' for row in csv.reader(f)
                if len(row)>3 and row[0] and not row[0].startswith('#')
                and row[0] not in ('id','kind')}

def from_cli():
    p=ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path,help='JSON list of faction, kind, directory; optionally ranged and pose_report')
    p.add_argument('--out',type=Path,required=True)
    p.add_argument('--sheets',type=Path)
    p.add_argument('--clips',type=Path)
    p.add_argument('--unit-table',type=Path,help='pinned data/units.csv overrides inferred attack kind')
    p.add_argument('--baseline',type=Path,help='optional existing side atlases for before/after review sheets')
    args=p.parse_args()
    entries=json.loads(args.manifest.read_text())
    rules=unit_table(args.unit_table)
    records=[]
    art={}
    seen=set()
    complete=0
    # Only hold both completed variants for the current role in memory;
    # game-sized RGBA primary+mask materialization would otherwise keep the
    # whole 20-appearance wave (~638 MB) allocated in the audit process.
    roles=sorted({q['kind'] for q in entries})
    for role in roles:
        pair={}
        audits=[]
        for q in sorted((e for e in entries if e['kind']==role),key=lambda v:v['faction']):
            key=q['kind'],q['faction']
            if key in seen or q['faction'] not in FACTIONS:
                raise ValueError(f'duplicate or invalid faction/role: {key}')
            seen.add(key)
            explicit=q.get('ranged')
            if role in rules and explicit is not None and bool(explicit)!=rules[role]:
                raise ValueError(f'{role}: manifest attack type conflicts with actual unit table')
            a=Audit(q['faction'],role,args.manifest.parent/q['directory'],ranged=rules.get(role,explicit))
            record=a.run(args.manifest.parent/q['pose_report'] if q.get('pose_report') else None)
            records.append(record)
            audits.append(record)
            pair[a.faction]=a
        if len(audits)==2 and all(x['technical_pass'] for x in audits):
            complete+=1
        if args.sheets:
            art[role]=sheets(pair,args.sheets,args.baseline)
        if args.clips:
            art.setdefault(role,[]).extend(clips(pair,args.clips))
    by=Counter(i['severity'] for r in records for i in r['flags'])
    summary={'appearances_checked':len(records),'appearances_technical_pass':sum(r['technical_pass'] for r in records),
             'complete_pairs_technical_pass':complete,
             'frames_checked':sum(r['frames_checked'] for r in records),'technical_errors':by['error'],
             'manual_review_flags':by['review'],'sheets':art,
             'note':'Technical checks do not certify visual acceptance or terminal FPS.'}
    args.out.parent.mkdir(parents=True,exist_ok=True)
    args.out.write_text(json.dumps({'summary':summary,'appearances':records},indent=2,sort_keys=True,ensure_ascii=False)+'\n')
    print(json.dumps(summary,ensure_ascii=False,sort_keys=True))
    return int(bool(by['error']) or not records)

if __name__=='__main__':
    raise SystemExit(from_cli())
