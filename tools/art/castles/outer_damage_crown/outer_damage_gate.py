"""Gate-only physical spalls; use install() just around the canonical castle bake's gates().
Keep rims, door leaves, portcullis and hardware distinct. Shared by wall and gate-pair bakes.
"""
import math
import random


def install(env,grade,detail=True):
    B=env['B']; M=env['M']; V=env['Vector']; plan=env['PLAN'];base=env['BASE']
    old_done=env['done'];old=B._oriented
    def gate(builder):
        p=builder.offset-base
        return min(plan['gates'],key=lambda g:(g['x']-p.x)**2+(g['y']+p.y)**2)
    def settings(g):
        sn=1 if random.Random(round(g['x']*33+g['y']*7)+123).random()<.5 else -1
        return (72,96,sn) if g['face'] in ('east','west') else (g['w'],g['h'],sn)
    def inserted(b,mat,loc,sz,xdir,ydir,variation=None):
        # _oriented is used for single voussoirs; moving such blocks cannot
        # move the opening or duplicate a moving component.
        x,y,z=loc;g=gate(b);w,h,s=settings(g)
        arch=g['face'] not in ('east','west') and abs(y+50.2)<2.5
        if arch and mat==M['dressed'] and s*x>8 and s*x<22 and 39<z<57:
            amount=1.05 if grade==1 else 3.0
            if grade==2 and s*x>15 and z>46: return None
            pos=V(loc)+V((s*.28,amount*.55,-amount*.27))
            shape=(sz[0]*(.79 if grade==1 else .54),sz[1]*.72,sz[2]*(.80 if grade==1 else .62))
            return old(b,mat,pos,shape,xdir,ydir,variation)
        # Recess adjacent face blocks so that broken joints frame the arch on
        # the pierced gate; edge-on paired entries get the same damage to a
        # masonry shoulder, not a new arch painted on a blank projection.
        shoulder=abs(x-s*w*.23) < (7 if grade==1 else 13)
        face=abs(y+(42 if g['face'] in ('east','west') else 48))<3
        zmid=(h-17) if g['face'] in ('east','west') else 56
        if mat==M['body'] and face and shoulder and abs(z-zmid)<(4 if grade==1 else 9):
            pos=V(loc)+V((s*.25,.7 if grade==1 else 2.2,-.38))
            return old(b,mat,pos,tuple(v*(.87 if grade==1 else .69) for v in sz),xdir,ydir,variation)
        return old(b,mat,loc,sz,xdir,ydir,variation)
    def finish(b):
        g=gate(b);w,h,s=settings(g);field=g['face'] in ('east','west')
        for bm,_,mat in b._meshes.values():
            if mat not in (M['body'],M['dressed'],M['mortar'],M['flag']):continue
            for vert in bm.verts:
                x,y,z=vert.co
                ux=abs(x-s*w*.29)/(w*(.21 if grade==1 else .31))
                uy=abs(y+((42 if field else 48)-3))/(19 if grade==1 else 32)
                f=1-max(ux,uy)
                if f<=0 or z<h-13*(1 if grade==1 else 2.35):continue
                amount=(8.5 if grade==1 else 23)*min(1,1.6*f)
                vert.co.z-=amount*max(0,min(1,(z-h+19)/18))
                vert.co.y+=f*(1.2 if grade==1 else 3.2)
        return old_done(b)
    B._oriented=inserted if detail else old; env['done']=finish
    try:env['gates']()
    finally:B._oriented=old;env['done']=old_done
