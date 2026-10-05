import bpy
from mathutils import Vector

OUT = './out/'


def arm_views(tag, frames=(1, 43)):
    sc = bpy.context.scene
    rig = bpy.data.objects['Human.rig']
    cc = bpy.data.objects['CloseCam']
    main = sc.camera
    sc.camera = cc
    sc.render.resolution_percentage = 50
    files = []
    for f in frames:
        sc.frame_set(f)
        bpy.context.view_layer.update()
        P = rig.pose.bones
        ua = P['upperarm01.L']; fa = P['lowerarm01.L']
        mid = rig.matrix_world @ ((ua.head + fa.head) / 2 * 0.6 + fa.head * 0.4)
        ant = (rig.matrix_world.to_3x3() @ ua.matrix.to_3x3() @ Vector((0, 0, 1))).normalized()
        lat = Vector((1, 0, 0))
        uar = P['upperarm01.R']; far_ = P['lowerarm01.R']
        midr = rig.matrix_world @ ((uar.head + far_.head) / 2 * 0.6 + far_.head * 0.4)
        for name, tgt, d in (('lat', mid, (lat * 0.8 + ant * 0.3).normalized()),
                             ('front', mid, (ant + lat * 0.35).normalized()),
                             ('med', midr, (Vector((0.45, -1, 0))).normalized())):
            off = d * 0.7
            tgt = tgt
            cc.location = tgt + off
            cc.rotation_euler = (tgt - cc.location).to_track_quat('-Z', 'Y').to_euler()
            p = OUT + f'{tag}_{f}_{name}.png'
            sc.render.filepath = p
            bpy.ops.render.render(write_still=True)
            files.append(p)
    sc.camera = main
    return files
