"""Independent localized root/garden art delta, no score inflation.

Assert the two live assets, even zero/mask, support actor, gate, and all
unowned pixels retain exact pre-garden Star R5 bytes; the only changes in
odd/all are backed by actual masked native rim alpha.
"""
import argparse,hashlib,json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import numpy as np
from outer_damage_pack import xy_for_cell
from review_star_r5_walls import images,patch

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def main():
    c=argparse.ArgumentParser()
    for k in ('source','before','after','gate-mask','support-mask','gates','out'):
        c.add_argument('--'+k,required=True,type=Path)
    a=c.parse_args();row=json.loads((a.source/'keeps.json').read_text())['2']
    gate=np.asarray(Image.open(a.gate_mask).convert('L'))>0
    support=np.asarray(Image.open(a.support_mask).convert('L'))>0
    meta=json.loads(a.gates.read_text())
    rect=np.zeros(gate.shape,bool)
    for cell in row['cells']:
        X,Y,d=xy_for_cell(cell);sl=np.s_[d[1]:d[3],d[0]:d[2]]
        for spec in meta['gates'].values():
            x,y,w,h=spec['world_rect']
            rect[sl]|=(X>=x)&(X<x+w)&(Y>=y)&(Y<y+h)
    stable=('castle_2_light.png','castle_2_heavy.png','2_even.webp','cutaway_even.png')
    assert all(sha(a.before/n)==sha(a.after/n) for n in stable)
    report={'scope':'only real native rim alpha, offline not game screenshot',
            'unchanged_exact_bytes':list(stable),'variants':{},'zero_gate_actor_modifications':0}
    for key in ('even','odd','all'):
        before=np.asarray(Image.open(a.before/f'2_{key}.webp').convert('RGBA'))
        after=np.asarray(Image.open(a.after/f'2_{key}.webp').convert('RGBA'))
        maskfile=a.after/f'west_garden_rim_{key}_native_L8.png'
        mask=np.asarray(Image.open(maskfile).convert('L'))
        nonzero=mask>0
        changes=np.any(before!=after,axis=2)
        m1=np.asarray(Image.open(a.before/f'cutaway_{key}.png').convert('L'))
        m2=np.asarray(Image.open(a.after/f'cutaway_{key}.png').convert('L'))
        assert np.array_equal(before[gate|support],after[gate|support])
        assert not np.any((changes|(m1!=m2))&~nonzero),(key,'changed beyond alpha evidence')
        assert not np.any(nonzero&(gate|support)), (key,'mask overlaps actual actor')
        assert np.all(m2[nonzero]==255)
        pair_count=int((nonzero&rect).sum())
        assert pair_count<=746
        if key=='even':
            assert not nonzero.any() and not changes.any()
        else:
            assert int(changes.sum())>0,(key,'geometry did not affect texture')
        report['variants'][key]={'new_physical_alpha_px':int(nonzero.sum()),
          'changed_rgba_px':int(changes.sum()),'changed_cutaway_px':int((m1!=m2).sum()),
          'native_mask_sha256':sha(maskfile),'gate_background_only_px':pair_count,
          'all_actor_pixels_preserved':True,'changes_confined_to_true_alpha':True}
    before_qa=json.loads((a.before/'wall-qa.json').read_text())
    after_qa=json.loads((a.after/'wall-qa.json').read_text())
    assert before_qa['legacy_broad_full_alpha']==after_qa['legacy_broad_full_alpha'], 'rim changes legacy passage metric'
    report['96_legacy_width_measurements_byte_equal']=True
    # Exact projection sheet of the same local west garden case and actual
    # neighboring ruined band; never imply a game capture.
    stock=Image.open(a.source/'2_intact.webp').convert('RGBA')
    A=images(a.before,stock);B=images(a.after,stock)
    f='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
    font=ImageFont.truetype(f,14);hfont=ImageFont.truetype(f,19)
    world=(-1725,423,-1480,602)
    for zoom in (.65,1.05):
        w=round((world[2]-world[0])*zoom)+12
        h=round((world[3]-world[1])*zoom)+12
        sheet=Image.new('RGB',(90+w*2+8,60+h*2+8),'#242923')
        d=ImageDraw.Draw(sheet)
        d.text((8,5),f'Star W garden {zoom}x · source projection only',font=hfont,fill='#e5dac6')
        d.text((94,36),'Before local rim',font=font,fill='#e8d1af')
        d.text((94+w+4,36),'After physical rim',font=font,fill='#e8d1af')
        for i,case in enumerate(('breach','double')):
            y=60+i*(h+4);d.text((3,y+8),'W13' if i==0 else 'W13+14',font=font,fill='#e8d1af')
            for j,files in enumerate((A,B)):
                im=patch(files,'rear',13,world,case,row)
                im=im.resize((round(im.width*zoom/1.5),round(im.height*zoom/1.5)),Image.Resampling.LANCZOS)
                x=90+j*(w+4);d.rectangle((x,y,x+w-1,y+h-1),fill='#6e785f')
                sheet.paste(im,(x+(w-im.width)//2,y+(h-im.height)//2),im)
        sheet.save(a.out/f'star-r5-garden-rim-{zoom}.png')
    (a.out/'STAR_R5_GARDEN_DELTA_QA.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps(report,indent=2))
if __name__=='__main__':main()
