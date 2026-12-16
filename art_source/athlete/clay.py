"""Round the base kit in bind space. Keep piping and rig weights separate."""
import bpy
from math import exp
from mathutils.kdtree import KDTree

def smooth_kit(obj):
    # Project the hand-painted bind weights back onto the unified fabric.
    ctx=bpy.context
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    ctx.view_layer.objects.active=obj
    original=obj.data
    kd=KDTree(len(original.vertices))
    for v in original.vertices:
        kd.insert(v.co,v.index)
    kd.balance()
    shell=obj.modifiers.new("Seam union","REMESH")
    shell.mode='VOXEL'
    shell.voxel_size=.007
    shell.use_smooth_shade=True
    obj.modifiers.move(1,0)
    original=obj.data.copy()
    bpy.ops.object.modifier_apply(modifier=shell.name)
    for kind,amount in [('SMOOTH',7),('DECIMATE',5700 if obj.name=='Jersey' else 6300)]:
        mod=obj.modifiers.new('Finish',kind)
        if kind=='SMOOTH':
            mod.factor=.79
            mod.iterations=amount
        else:
            mod.ratio=min(1,amount/(2*len(obj.data.polygons)))
        obj.modifiers.move(1,0)
        bpy.ops.object.modifier_apply(modifier=mod.name)
    mesh=obj.data
    colors=mesh.color_attributes.get("Color") or mesh.color_attributes.new(name="Color",type='FLOAT_COLOR',domain='POINT')
    for group in obj.vertex_groups:
        group.remove(list(range(len(mesh.vertices))))
    for v in mesh.vertices:
        w={}
        for _,index,d in kd.find_n(v.co,6):
            for g in original.vertices[index].groups:
                w[g.group]=w.get(g.group,0)+g.weight/(.00002+d*d)
        best=sorted(w,key=w.get,reverse=True)[:4]
        total=sum(w[g] for g in best)
        for g in best:
            obj.vertex_groups[g].add([v.index],w[g]/total,'REPLACE')
        x,y,z=v.co
        ao=1-.16*exp(-((z-1.031)/.05)**2)-.14*exp(-((z-1.34)/.065)**2-((abs(x)-.204)/.045)**2)-.10*exp(-((z-.88)/.09)**2-(x/.08)**2)
        colors.data[v.index].color=(ao,ao,ao,1)
    for f in mesh.polygons:
        f.material_index=3
    mesh.shade_smooth()
    bpy.data.meshes.remove(original)
