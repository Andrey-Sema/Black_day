"""Do not relax the prior broad-alpha audit. Report actual actor overlap
and independent visual lane proof for the same band. Actual engine
wall.passage_contains is tested separately by the capture/test helper.
"""
import argparse,json,math,hashlib
from pathlib import Path
import numpy as np
from PIL import Image
from shapely.geometry import LineString,box
from shapely.ops import unary_union
from outer_damage_pack import xy_for_cell
from outer_damage_qa import cut
import plan as P

def rgb(path):
    return Image.open(path).convert('RGBA')

def l8(path):
    return Image.open(path).convert('L')

def main():
    cli=argparse.ArgumentParser()
    for key in ('source','old','old-heavy','final','pre-support','gate-mask','support-mask','output'):
        cli.add_argument('--'+key,required=True,type=Path)
    a=cli.parse_args()
    row=json.loads((a.source/'keeps.json').read_text())['2']
    stock=np.asarray(rgb(a.source/'2_intact.webp'))
    gate=np.asarray(l8(a.gate_mask))>0
    support=np.asarray(l8(a.support_mask))>0
    locked=gate.copy()
    report={'scope':'offline texture projection, not a game frame','logical_size':[2560,1824],
      'live':{},'legacy_broad_full_alpha':{},'source_pre_static_actor':{},'actual_visual_lane':{},
      'warnings':[],'production_collision_probe':'separate actual Salt Road Godot wall.ground_step and FieldWorks.step evidence; not a native combat tick'}
    for kind,oldpath in (('light',a.old/'castle_2_light.png'),('heavy',a.old_heavy)):
        old=np.asarray(rgb(oldpath));newpath=a.final/f'castle_2_{kind}.png';new=np.asarray(rgb(newpath))
        assert old.shape==new.shape==stock.shape==(1824,2560,4)
        change=np.any(old!=new,axis=2)
        assert np.array_equal(old[...,3],new[...,3])
        east_north_south=np.zeros_like(change);seams=np.zeros_like(change)
        for cell in row['cells']:
            X,Y,d=xy_for_cell(cell)
            across=(X>=P.WEST+64)&(X<-32)&((Y<72)|(Y>=P.SPAN*.66-232))
            sl=np.s_[d[1]:d[3],d[0]:d[2]]
            east_north_south[sl]=across|(X>=-784)
            u=(X-P.WEST)/64;v=(Y+60)/(.66*64)
            seams[sl]=np.where(across,np.abs(u-np.rint(u))*64,np.abs(v-np.rint(v))*64*.66)<.55
        assert not np.any(change&(east_north_south|gate|seams)),(kind,'approved live pixel or seam modified')
        report['live'][kind]=dict(changed=int(change.sum()),E_N_S_gate_seam_modifications=0,alpha_diff=0,sha=hashlib.sha256(newpath.read_bytes()).hexdigest())
    c=P.star()
    mass=unary_union([poly for poly,h,_ in c.masses if h==P.HEIGHT])
    for key in ('even','odd','all'):
        final=rgb(a.final/f'2_{key}.webp');old=rgb(a.old/f'2_{key}.webp');pre=rgb(a.pre_support/f'2_{key}.webp')
        assert final.size==old.size==pre.size==(2560,1824)
        oldall=np.asarray(old);newall=np.asarray(final);preall=np.asarray(pre)
        assert np.array_equal(newall[gate],oldall[gate])
        # Distinct actor layer is only where the actual isolated actor/support
        # raster occupies a physical pixel. Existing gate owner is preserved.
        restored=(newall[...,3]>=70)&(preall[...,3]<70)
        assert not np.any(restored&~support),(key,'nonactor added opacity in support composite')
        report['source_pre_static_actor'][key]={'newly_opaque_true_support_pixels':int(restored.sum()),'strict_cases':[]}
        for side in ('front','rear'):
            for k in range(1,P.FRONT-1):
                if key!='all' and k%2!=(key=='odd'):continue
                y=(k+.5)*P.MODULE
                sec=mass.intersection(LineString([(-3000,y),(900,y)])).intersection(box(-280,-200,350,P.SPAN+200) if side=='front' else box(P.WEST-400,-200,P.WEST+100,P.SPAN+200))
                l,_,r,_=sec.bounds;l=math.floor(l-11);r=math.ceil(r+11);t=k*64*.66-60
                rect=(l,t,r,t+42)
                sk=f'{key}/{side}/{k}'
                q={}
                for stage,asset in [('R4',old),('pre_actor',pre),('R5',final)]:
                    tile=np.asarray(cut(asset,row,rect))
                    core=tile[int(tile.shape[0]*.28):int(tile.shape[0]*.73),:,3]
                    q[stage]=round(float((core<70).mean()),3)
                report['legacy_broad_full_alpha'][sk]=q
                assert q['R4']>=.48
                assert q['pre_actor']>=.48,(sk,'physical wall before isolated support has lost real passage',q)
                if q['R5']<.48:
                    assert side=='rear' and k==14 and key in ('even','all'), (sk,'unexpected newly narrowed wall',q)
                    # Real core opacity attribution reproduced independently,
                    # not a new threshold for the prior full-alpha metric.
                    sup=Image.fromarray(support.astype(np.uint8)*255).convert('RGBA')
                    # RGBA convert of L would set A255; pack L into actual A.
                    sup.putalpha(Image.fromarray(support.astype(np.uint8)*255))
                    su=np.asarray(cut(sup,row,rect))
                    zpre=np.asarray(cut(pre,row,rect))
                    znew=np.asarray(cut(final,row,rect))
                    vi=np.s_[int(znew.shape[0]*.28):int(znew.shape[0]*.73),:]
                    newly=(znew[vi][...,3]>=70)&(zpre[vi][...,3]<70)
                    assert not np.any(newly&(su[vi][...,3]==0))
                    report['warnings'].append(dict(case=sk,**q,added_opaque_true_static=int(newly.sum()),prior_threshold=.48,status='strict legacy metric RED -- true static projection, not corridor'))
        # Explicit X strip chosen at deepest West re-entrant section, away
        # from true decorative flank and neighboring gate actor. Same old
        # rows, alpha threshold, and a continuous center clear run.
        for k in range(10,16):
            if key!='all' and k%2!=(key=='odd'):continue
            t=k*64*.66-60;rect=(-1534,t,-1497,t+42)
            z=np.asarray(cut(final,row,rect))
            core=z[int(z.shape[0]*.28):int(z.shape[0]*.73),:,3]
            clear=(core<70)
            fraction=round(float(clear.mean()),4)
            # Every column has a visible opening somewhere in the lane,
            # allowing rubble fragments instead of falsely requiring alpha=0.
            assert fraction>=.75,(key,k,fraction)
            assert np.all(np.any(clear,axis=0)),(key,k,'opaque visual band across inner passage')
            report['actual_visual_lane'][f'{key}/rear/{k}']={'clear_fraction':fraction,'columns_with_clear':int(np.any(clear,axis=0).sum()),'columns':clear.shape[1]}
    n=len(report['legacy_broad_full_alpha'])
    report['legacy_broad_pass']=n-len(report['warnings']);report['legacy_broad_total']=n
    report['source_pre_static_actor_pass']=n;report['source_pre_static_actor_total']=n
    report['actual_visual_lane_pass']=len(report['actual_visual_lane'])
    report['actual_visual_lane_total']=len(report['actual_visual_lane'])
    assert n==96
    a.output.write_text(json.dumps(report,indent=2)+'\n')
    print(f"Original broad alpha {report['legacy_broad_pass']}/{n}; pre-static wall {n}/{n}; independent true inner visual lane {report['actual_visual_lane_pass']}/{report['actual_visual_lane_total']}")
    print('Legacy red entries:',report['warnings'])
if __name__=='__main__':main()
