"""Muscle highlight nodes on the mannequin Skin material.

Reads the 'mus_<id>' point attributes written by muscle_masks.build and colours
each involved muscle by its percentage of involvement. An 'Activation' Value
node (0 relaxed .. 1 contracted) scales the glow and is keyframed per exercise.
"""
import math as _m
import bpy

SKIN = (0.42, 0.43, 0.45, 1.0)
RIM = (0.4, 0.62, 1.0)


def color_for(p):
    if p >= 50:
        return (1.0, 0.10, 0.02)
    if p >= 20:
        return (1.0, 0.32, 0.02)
    if p >= 10:
        return (1.0, 0.55, 0.05)
    return (1.0, 0.75, 0.2)


def _opacity(p):
    return 0.35 if p < 10 else 0.7 if p < 20 else 0.9 if p < 50 else 1.0


def _glow(p):
    return 0.03 if p < 10 else 0.12 if p < 20 else 0.3 if p < 50 else 0.7


def build(mat, involvement):
    """involvement: list of (muscle_id, pct). Rebuilds the tagged nodes."""
    nt = mat.node_tree
    N, L = nt.nodes, nt.links
    for nd in [nd for nd in N if nd.get('mus')]:
        N.remove(nd)
    bsdf = next(nd for nd in N if nd.type == 'BSDF_PRINCIPLED')
    for lk in list(bsdf.inputs['Base Color'].links) + list(bsdf.inputs['Emission Color'].links):
        L.remove(lk)

    def node(t, **kw):
        nd = N.new(t)
        nd['mus'] = 1
        for k, v in kw.items():
            setattr(nd, k, v)
        return nd

    def link(v, sock):
        if isinstance(v, (int, float)):
            sock.default_value = v
        elif isinstance(v, tuple):
            n = len(sock.default_value)
            sock.default_value = v if len(v) == n else (*v, 1)[:n]
        else:
            L.new(v, sock)

    def math(op, a, b=None):
        nd = node('ShaderNodeMath', operation=op)
        link(a, nd.inputs[0])
        if b is not None:
            link(b, nd.inputs[1])
        return nd.outputs[0]

    def vmath(op, a, b=None, scale=None):
        nd = node('ShaderNodeVectorMath', operation=op)
        link(a, nd.inputs[0])
        if b is not None:
            link(b, nd.inputs[1])
        if scale is not None:
            link(scale, nd.inputs['Scale'])
        return nd.outputs[0]

    def smooth(v, a, b):
        nd = node('ShaderNodeMapRange', interpolation_type='SMOOTHSTEP', clamp=True)
        link(v, nd.inputs['Value'])
        nd.inputs['From Min'].default_value = a
        nd.inputs['From Max'].default_value = b
        return nd.outputs['Result']

    def mixc(fac, a, b):
        nd = node('ShaderNodeMix', data_type='RGBA')
        link(fac, nd.inputs['Factor'])
        link(a, nd.inputs[6])
        link(b, nd.inputs[7])
        return nd.outputs[2]

    def attr(name):
        return node('ShaderNodeAttribute', attribute_name=name, attribute_type='GEOMETRY').outputs['Fac']

    act = node('ShaderNodeValue', label='Activation', name='Activation')
    A = act.outputs[0]
    A.default_value = 1.0
    drive = math('ADD', 0.35, math('MULTIPLY', A, 0.65))
    fibre = math('MULTIPLY', smooth(math('SINE', math('MULTIPLY', attr('mus_fiber'), 2 * _m.pi / 7)), 0.55, 1.0), 0.28)
    col, emis, rim = SKIN, (0.0, 0.0, 0.0), None
    for mid, p in sorted(involvement, key=lambda x: x[1]):
        at = attr('mus_' + mid)
        inside = smooth(at, 0.46, 0.54)
        mc = vmath('SCALE', color_for(p), scale=math('SUBTRACT', 1.0, fibre))
        col = mixc(math('MULTIPLY', inside, _opacity(p)), col, mc)
        emis = vmath('ADD', emis, vmath('SCALE', mc, scale=math('MULTIPLY', math('MULTIPLY', inside, _glow(p)), drive)))
        if p >= 50:
            band = math('MULTIPLY', smooth(at, 0.32, 0.47), smooth(at, 0.60, 0.50))
            rim = band if rim is None else math('MAXIMUM', rim, band)
    bsdf.inputs['Base Color'].default_value = SKIN
    link(col, bsdf.inputs['Base Color'])
    if rim is not None:
        emis = vmath('ADD', emis, vmath('SCALE', RIM, scale=math('MULTIPLY', rim, math('ADD', 0.9, math('MULTIPLY', A, 2.4)))))
    L.new(emis, bsdf.inputs['Emission Color'])
    bsdf.inputs['Emission Strength'].default_value = 1.0
    return act


def key_activation(act, curve, frames):
    """curve: frame -> 0..1."""
    s = act.outputs[0]
    for f in frames:
        s.default_value = curve(f)
        s.keyframe_insert('default_value', frame=f)
