"""Original procedural materials for Black Day infantry. No external inputs."""
import bpy

def srgb_hex(h):
    raw=tuple(int(h[i:i+2],16)/255. for i in (0,2,4))
    return tuple(v/12.92 if v<.04045 else ((v+.055)/1.055)**2.4 for v in raw)

def make_material(name, lo, hi, *, metal=0., rough=.64, relief=.24,
                  pattern='wool', team_r=0., team_g=0.):
    old=bpy.data.materials.get(name)
    if old:
        return old
    colors=srgb_hex(lo),srgb_hex(hi)
    m=bpy.data.materials.new(name)
    m.diffuse_color=(*colors[1],1)
    m['team_r']=team_r
    m['team_g']=team_g
    m['source']='Original procedural Black Day recipe, no dependencies'
    m.use_nodes=True
    nn=m.node_tree.nodes
    lk=m.node_tree.links
    bs=nn.get('Principled BSDF')
    bs.inputs['Metallic'].default_value=metal
    bs.inputs['Roughness'].default_value=rough
    coord=nn.new('ShaderNodeTexCoord')
    patches=nn.new('ShaderNodeTexNoise')
    patches.inputs['Scale'].default_value=12
    patches.inputs['Detail'].default_value=2
    patches.inputs['Roughness'].default_value=.68
    lk.new(coord.outputs['Object'],patches.inputs['Vector'])
    ramp=nn.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].position=.19
    ramp.color_ramp.elements[0].color=(*colors[0],1)
    ramp.color_ramp.elements[1].position=.80
    ramp.color_ramp.elements[1].color=(*colors[1],1)
    lk.new(patches.outputs['Fac'],ramp.inputs[0])
    lk.new(ramp.outputs['Color'],bs.inputs['Base Color'])
    grain=nn.new('ShaderNodeTexNoise')
    grain.inputs['Scale'].default_value=129 if pattern in ('wool','mail') else 94
    grain.inputs['Detail'].default_value=2.4
    grain.inputs['Roughness'].default_value=.73
    lk.new(coord.outputs['Object'],grain.inputs['Vector'])
    b=nn.new('ShaderNodeBump')
    lk.new(grain.outputs['Fac'],b.inputs['Height'])
    b.inputs['Strength'].default_value=relief*.63
    b.inputs['Distance'].default_value=.003 if pattern in ('wool','mail','hide') else .0015
    lk.new(b.outputs['Normal'],bs.inputs['Normal'])
    if pattern=='wool':
        bs.inputs['Sheen Weight'].default_value=.24
        bs.inputs['Sheen Roughness'].default_value=.53
    elif pattern=='steel':
        socket = bs.inputs.get("Anisotropic IOR Level") or bs.inputs.get("Anisotropic")
        if socket is not None:
            socket.default_value=.21
    elif pattern=='hide':
        bs.inputs['Coat Weight'].default_value=.12
        bs.inputs['Coat Roughness'].default_value=.57
    elif pattern=='skin':
        bs.inputs['Subsurface Weight'].default_value=.045
        bs.inputs['Subsurface Radius'].default_value=(.7,.36,.24)
        bs.inputs['Subsurface Scale'].default_value=.035
    return m

def palette(faction='erenwald',tone=0):
    sar=faction.lower() in ('sarven','sarven_union','union')
    name='Sarven' if sar else 'Erenwald'
    def m(n,lo,hi,**kw):
        return make_material(name+' / '+n,lo,hi,**kw)
    skin=[('774b39','c9906b'),('674332','ad7650'),('5d3d2f','a27352')][tone%3]
    return {
        'cloth':m('undyed team wool','696560','8d857a',team_r=1.),
        'trim':m('undyed trim','666157','b5a793',team_g=1.),
        'wool':m('fixed garment','413032','804549') if sar else m('fixed garment','26333a','536779'),
        'lining':m('lining','664b43','91644e') if sar else m('lining','524e36','8d835d'),
        'hose':m('hose','544539','745e4e') if sar else m('hose','3d3c3b','545456'),
        'quilt':m('quilt','554935','9c8450') if sar else m('quilt','4c4a40','887960'),
        'rawhide':m('strap and roll','473329','76513b',rough=.71,pattern='hide'),
        'leather':m('boot hide','322e28','5e4d43' if sar else '4d463c',rough=.61,pattern='hide'),
        'sole':m('oiled leather sole','201915','40332b',rough=.85,pattern='hide'),
        'skin':m(f'skin {tone%3}',*skin,rough=.51,pattern='skin',relief=.1),
        'mouth':m('mouth and eye socket','342023','694038',rough=.53,pattern='skin'),
        'hair':m('hair','272221','654936' if sar else '584335',rough=.76,pattern='wool'),
        'steel':m('worked iron','666365','a6a1a0',metal=.67,rough=.52,relief=.085,pattern='steel'),
        'edge':m('burnished edge','777a7b','ded9cc',metal=.68,rough=.32,relief=.1,pattern='steel'),
        'mail':m('blackened chain','262729','737777',metal=.50,rough=.53,pattern='mail'),
        'rings':m('individual links','454950','a4a6a5',metal=.66,rough=.47,pattern='steel'),
        'brass':m('patinated fitting','605236','bba471',metal=.56,rough=.48,pattern='steel'),
        'wood':m('ash','4d3220','a57547',rough=.67,relief=.18,pattern='hide'),
        'ink':m('deep marking','292324','583536',rough=.78),
    }
