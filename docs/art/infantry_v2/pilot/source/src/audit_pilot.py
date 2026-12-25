"""Gate exact Stage1 frames; deliberately does not assign artistic acceptance or scores."""
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import json,hashlib,numpy as np
ROOT=Path(__file__).resolve().parent.parent
OUT=ROOT/'pilot-canonical';PROOF=ROOT/'pose-preflight'
ROLES=('swordsman','archer','sapper');VIEWS=('side','front','back')
ACTS=[('idle',6),('walk',6),('ready',6),('attack',6),('hit',1)]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def arr(p):return np.array(Image.open(p).convert('RGBA'))
errors=[];rows=[];actstats={}
for role in ROLES:
    actstats[role]={}
    for view in VIEWS:
        actstats[role][view]={}
        for act,n in ACTS:
            digests=[];ae=[]
            for i in range(n):
                stem=f'{view}-{act}-{i}';p=OUT/role/(stem+'.png');m=OUT/role/(stem+'_mask.png')
                if not p.is_file() or not m.is_file():errors.append('missing '+stem+' '+role);continue
                a,b=arr(p),arr(m)
                if a.shape!=(144,192,4)or b.shape!=a.shape:errors.append('size '+str(p));continue
                y,x=np.nonzero(a[:,:,3]>0);yy,xx=np.nonzero(a[:,:,3]>100)
                border=int(min(x.min(),191-x.max(),y.min(),143-y.max()))
                if border<2:errors.append('edge '+str(p))
                if not np.array_equal(a[:,:,3],b[:,:,3]):errors.append('alpha '+str(p))
                if b[:,:,2].any():errors.append('B '+str(m))
                if np.any(a[a[:,:,3]==0,:3])or np.any(b[b[:,:,3]==0,:3]):errors.append('clear RGB '+str(p))
                if not len(yy):errors.append('empty '+str(p))
                dye=float(np.count_nonzero((b[:,:,0]>100)&(b[:,:,3]>100))/len(yy));digests.append(sha(p))
                if i==0 and act=='idle':
                    if yy.max()!=121:errors.append('sole '+str(p))
                    d=arr(OUT/role/(stem+'_body.png'))
                    mid=round(int(yy.min())+.50*int(yy.max()-yy.min()));shin=round(int(yy.min())+.78*int(yy.max()-yy.min()))
                    widths=[int(np.count_nonzero(d[y,:,3]>100))for y in (mid,shin)]
                    if view=='side' and not(widths[0]>=30 and widths[1]>=15):errors.append(f'body widths {role} {widths}')
                    if view=='front' and widths[0]<30:errors.append(f'front width {role} {widths[0]}')
                rows.append({'role':role,'view':view,'action':act,'frame':i,'color':str(p.relative_to(ROOT)),'mask':str(m.relative_to(ROOT)),'color_sha256':sha(p),'mask_sha256':sha(m),'bounds_alpha100':[int(xx.min()),int(yy.min()),int(xx.max()),int(yy.max())],'edge_alpha>0':border,'cloth_fraction_alpha100':round(dye,4)})
                ae.append(dye)
            if act in ('walk','attack') and len(set(digests))!=n:errors.append('nonunique '+role+' '+view+' '+act)
            actstats[role][view][act]={'unique_colors':len(set(digests)),'count':n,'min_dye':round(min(ae),4)if ae else None}
proof={}
for role in ROLES:
    q=json.loads((OUT/role/'pose-proof.json').read_text());z=json.loads((PROOF/role/'pose-proof.json').read_text())
    if q!=z:errors.append('actual render pose differs from independent preflight '+role)
    all_grips=[g for pose in q for g in pose['mesh_grips']]
    hit=q[-1];idle=q[0]
    if len(q)!=25 or any(g['triangle_overlaps']<=0 or g['actual_alignment_mm']>.01 for g in all_grips):errors.append('physical hand contact '+role)
    if any(abs(hit['soles'][s]['min_z_mm'])>.01 for s in ('L','R'))or not hit['pelvis'][2]<idle['pelvis'][2]:errors.append('hit grounding '+role)
    saved=json.loads((ROOT/'editable'/role/'saved-pose-match.json').read_text())
    if saved['max_matrix_delta']>1e-5 or saved['max_draw_delta_mm']>.005:errors.append('editable source '+role)
    hd=json.loads((ROOT/'editable'/role/'projected-head.json').read_text())
    if any(hd['hit'][v]['bare_cranium_top_y']<=hd['idle'][v]['bare_cranium_top_y'] for v in VIEWS):errors.append('head recoil '+role)
    proof[role]={'all_actual_grips':len(all_grips),'minimum_triangular_contacts':min(g['triangle_overlaps']for g in all_grips),'max_actual_alignment_error_mm':max(g['actual_alignment_mm']for g in all_grips),'hit_drop_m':idle['pelvis'][2]-hit['pelvis'][2],'head_projection':hd,'source_sha256':saved['sha256'],'saved_pose_max_delta':saved['max_matrix_delta']}
# Actual fresh pilot samples vs earlier independent R8 idle render.
repeat=[]
for role in ROLES:
    for view in VIEWS:
        for suf in ('','_mask','_body'):
            fi=role+'/'+view+'-idle-0'+suf+'.png'
            ok=sha(OUT/fi)==sha(ROOT/('sword-probe-canonical' if role=='swordsman' else 'idle-canonical-r8')/fi)
            repeat.append({'file':fi,'identical_bytes':ok})
            if not ok:errors.append('non-deterministic '+fi)
report={'scope':'Stage1 Erenwald only; no visual approval/score, no production replacement.',
        'cells':len(rows),'rows':rows,'action_stats':actstats,'physical_pose':proof,'repeat':repeat,'errors':errors}
(OUT/'technical-gates.json').write_text(json.dumps(report,indent=2)+'\n')
print('cells',len(rows),'repeat',sum(x['identical_bytes']for x in repeat),'/',len(repeat),'errors',errors)
if len(rows)!=225 or errors:raise SystemExit(1)
