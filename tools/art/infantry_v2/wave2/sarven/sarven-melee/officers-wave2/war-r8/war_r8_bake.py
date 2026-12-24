"""R8 war captain physical cloth reveal; original R7 anatomy and moves."""
from pathlib import Path
import sys,bpy
P=Path(__file__).resolve().parent
sys.path.insert(0,str(P.parent))
import bake_officers as base
from sarven_officers import loft,ringpoints,tube,add_solid
r7_author=base.author

def author(role="war_captain",samples=24,ss=2):
    r=r7_author(role,samples,ss)
    if role!="war_captain":
        return r
    wool=next(m for m in bpy.data.materials if m.name.startswith("SU_TEAM_officer_drab_wool"))
    piping=next(m for m in bpy.data.materials if m.name.startswith("SU_TRIM_officer_weave"))
    for name,a,b in (("L",.16,2.01),("R",4.27,6.10)):
        # Distinct cloth under the existing armor: genuine team wool, not
        # a reclassification of iron. Panel rises under the lower steel
        # shell, then flares at the hip to visible turned hem. At high
        # thigh/knee angles the two independent vents deform with the leg.
        z=.748 if name=="L" else .775
        rows=[(z,.229,.178,.012,0),(z+.051,.241,.188,.015,0),
              (.845,.238,.186,.017,0),(.912,.218,.152,.013,0),(.96,.201,.130,0,0)]
        coat=loft("Visible wool skirt of the armored war coat "+name,rows,wool,a0=a,a1=b,
                  count=32,cap=False,wave=.056)
        trim=tube("Tailored heavy skirt turned hem "+name,
                 ringpoints(.231,.180,z-.001,(0,.013),a,b,n=31),.0047,piping,7)
        # Anchor high edge to pelvis, low hem partially to its own leg.
        for o in (coat,trim):
            weights={v.index:min(.64,max(0.,(.922-v.co.z)/(.922-z)*.64)) for v in o.data.vertices}
            r.add_weighted_mesh(o,{"pelvis":{i:1-w for i,w in weights.items()},"thigh."+name:weights})
        add_solid(coat,.012,.003)
    return r

if __name__=="__main__":
    base.author=author
    base.main()
