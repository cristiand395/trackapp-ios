"""Muscle mask attributes for the MPFB mannequin.

Each muscle is drawn in "limb cylinder" coordinates of a rest-pose bone segment:
t = 0 at the proximal joint and t = 1 at the distal joint, angle 0 = anterior,
+90 = lateral (away from the body), -90 = medial. A muscle is a list of knots
(t, centre_angle, half_width); between knots the outline is interpolated, and a
half width of 0 closes the shape. The result is written to point attributes
'mus_<id>' (0..1, the shader thresholds at 0.5) so the masks deform with the rig.
"""
import numpy as np

SEGMENTS = {
    # (proximal bone, distal bone, vertex groups that gate the segment). Neighbouring
    # groups are included so muscles can cross the joint without a gap.
    'upperarm': ('upperarm01', 'lowerarm01', ['upperarm01', 'upperarm02', 'lowerarm01']),
    'forearm': ('lowerarm01', 'wrist', ['lowerarm01', 'lowerarm02', 'upperarm02']),
    'shoulder': ('upperarm01', 'lowerarm01', ['upperarm01', 'upperarm02']),
}

MUSCLES = {
    # Long and short heads: narrow under the deltoid, belly widest just below mid
    # humerus, lower end tapering to the tendon slightly medial at the elbow crease.
    'biceps': [('upperarm', [(0.14, 2, 0), (0.20, 2, 24), (0.32, 0, 46), (0.50, -2, 62),
                             (0.64, -4, 66), (0.76, -7, 56), (0.85, -10, 38), (0.92, -13, 20),
                             (0.98, -15, 8), (1.03, -16, 0)])],
    # Visible lateral strip between biceps and triceps, plus a small medial strip.
    'braquial': [('upperarm', [(0.44, 80, 0), (0.54, 86, 14), (0.68, 88, 20), (0.82, 82, 20),
                               (0.92, 68, 12), (0.98, 55, 0)]),
                 ('upperarm', [(0.58, -84, 0), (0.72, -86, 12), (0.86, -78, 13), (0.96, -60, 0)])],
    # Brachioradialis: lateral supracondylar ridge down the thumb side of the forearm,
    # belly in the proximal half; flexor mass on the front-medial forearm.
    'antebrazo': [('upperarm', [(0.72, 104, 0), (0.80, 102, 10), (0.90, 94, 16), (1.04, 84, 20)]),
                  ('forearm', [(-0.08, 80, 24), (0.06, 74, 30), (0.24, 68, 28), (0.42, 62, 19),
                               (0.56, 58, 9), (0.66, 56, 0)]),
                  ('forearm', [(-0.04, -44, 16), (0.06, -38, 32), (0.24, -32, 32), (0.40, -27, 18),
                               (0.50, -24, 0)])],
    # Anterior head: front of the shoulder cap narrowing to the deltoid tuberosity.
    'deltoideAnterior': [('shoulder', [(-0.06, 30, 0), (-0.02, 32, 30), (0.06, 38, 36), (0.18, 48, 28),
                                       (0.30, 60, 16), (0.40, 68, 6), (0.45, 70, 0)])],
}


def _ss(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def _frame(bones, b0, b1, sgn):
    o = np.array(bones[b0].head_local)
    a = np.array(bones[b1].head_local) - o
    length = np.linalg.norm(a)
    a /= length
    front = np.array((0, -1, 0.0))
    front -= a * front.dot(a)
    front /= np.linalg.norm(front)
    lat = np.cross(a, front)
    lat *= np.sign(lat.dot((sgn, 0, 0)))
    return o, a, length, front, lat


def _cyl(p, o, a, length, front, lat):
    d = p - o
    t = d @ a / length
    r = d - np.outer(d @ a, a)
    return t, np.degrees(np.arctan2(r @ lat, r @ front))


def _weights(obj, names):
    gid = {g.name: g.index for g in obj.vertex_groups}
    idx = {gid[n] for n in names if n in gid}
    w = np.zeros(len(obj.data.vertices))
    for v in obj.data.vertices:
        for g in v.groups:
            if g.group in idx:
                w[v.index] += g.weight
    return w


def _shape(t, ang, knots, margin=9.0):
    kt = np.array([k[0] for k in knots])
    c = np.interp(t, kt, [k[1] for k in knots])
    w = np.interp(t, kt, [k[2] for k in knots])
    inside_t = (t >= kt[0]) & (t <= kt[-1])
    return np.where(inside_t & (w > 0), _ss(w + margin, np.maximum(w - margin, 0), np.abs(ang - c)), 0.0)


def _smooth(mesh, v, iterations=3):
    e = np.zeros(len(mesh.edges) * 2, dtype=np.int64)
    mesh.edges.foreach_get('vertices', e)
    e = e.reshape(-1, 2)
    n = len(mesh.vertices)
    deg = np.bincount(e.ravel(), minlength=n).astype(float)
    deg[deg == 0] = 1
    for _ in range(iterations):
        s = np.zeros(n)
        np.add.at(s, e[:, 0], v[e[:, 1]])
        np.add.at(s, e[:, 1], v[e[:, 0]])
        v = 0.5 * v + 0.5 * s / deg
    return v


def build(obj, rig, rest, muscles=MUSCLES):
    """Write mus_<id> and mus_fiber attributes on obj from rest-pose positions."""
    mesh = obj.data
    n = len(mesh.vertices)
    bones = rig.data.bones
    out = {k: np.zeros(n) for k in muscles}
    fiber = np.zeros(n)
    for sgn, sd in ((1, 'L'), (-1, 'R')):
        coords = {}
        for seg, (b0, b1, groups) in SEGMENTS.items():
            t, ang = _cyl(rest, *_frame(bones, f'{b0}.{sd}', f'{b1}.{sd}', sgn))
            gate = _ss(0.25, 0.5, _weights(obj, [f'{g}.{sd}' for g in groups]))
            coords[seg] = (t, ang, gate)
        for mid, parts in muscles.items():
            for seg, knots in parts:
                t, ang, gate = coords[seg]
                out[mid] = np.maximum(out[mid], _shape(t, ang, knots) * gate)
        for seg, off in (('upperarm', 0), ('forearm', 400)):
            t, ang, gate = coords[seg]
            m = gate > 0.5
            fiber[m] = ang[m] + off
    for mid, v in out.items():
        v = np.clip(_smooth(mesh, v), 0, 1)
        a = mesh.attributes.get('mus_' + mid) or mesh.attributes.new('mus_' + mid, 'FLOAT', 'POINT')
        a.data.foreach_set('value', v.astype(np.float32))
    a = mesh.attributes.get('mus_fiber') or mesh.attributes.new('mus_fiber', 'FLOAT', 'POINT')
    a.data.foreach_set('value', fiber.astype(np.float32))
    return {k: int((v > 0.5).sum()) for k, v in out.items()}
