import bpy, sys, importlib, numpy as np
SP = './out/'
if SP not in sys.path:
    sys.path.insert(0, SP)
import muscle_masks, muscle_shader, views
for m in (muscle_masks, muscle_shader, views):
    importlib.reload(m)

INVOLVEMENT = [('biceps', 60), ('braquial', 25), ('antebrazo', 10), ('deltoideAnterior', 5)]


def smoothf(t):
    return t * t * (3 - 2 * t)


def curl(f):
    if f <= 37:
        return smoothf((f - 1) / 36)
    if f <= 49:
        return 1.0
    if f <= 109:
        return 1 - smoothf((f - 49) / 60)
    return 0.0


def run(tag, render=True):
    h = bpy.data.objects['Human']
    rig = bpy.data.objects['Human.rig']
    counts = muscle_masks.build(h, rig, np.load(SP + 'mix.npy'))
    act = muscle_shader.build(bpy.data.materials['Skin'], INVOLVEMENT)
    muscle_shader.key_activation(act, curl, sorted(set(list(range(1, 122, 4)) + [37, 49, 109])))
    if render:
        views.arm_views(tag)
    return counts
