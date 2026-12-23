"""Build the original sleeve/glove and its editable rig in headless Blender."""
import bpy
import csv
import json
import math
import sys
from pathlib import Path
from mathutils import Matrix, Quaternion, Vector

reference, motion_path, output = (Path(value).resolve() for value in sys.argv[sys.argv.index('--')+1:])
output.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.scale_length = .01
bone_positions = {}
bind_rotations = {}
for row in csv.DictReader(reference.open()):
    name = row['bone']
    bone_positions[name] = Vector(tuple(float(row[k]) for k in ('x','y','z')))
    bind_rotations[name] = Quaternion(tuple(float(row[k]) for k in ('qw','qx','qy','qz')))

# Fit only the attachment and joint spacing to the camera's current IK inputs.
# All profiles, cross sections, surfaces, UVs and materials are authored here.
fingers = ('index','middle','ring','pinky','thumb')
parent = {'upperarm_r':None,'lowerarm_r':'upperarm_r','hand_r':'lowerarm_r'}
for finger in fingers:
    for j in range(1,4):
        parent[f'{finger}_0{j}_r'] = 'hand_r' if j==1 else f'{finger}_0{j-1}_r'
names = list(parent)
local_names = {name:name.removesuffix('_r').replace('_0','.') for name in names}
q = bone_positions
shoulder, elbow, wrist = (q[name] for name in names[:3])
knuckles = sum((q[f'{n}_01_r'] for n in fingers[:4]), Vector()) / 4
palm_axis = (knuckles-wrist).normalized()
width_axis = (q['index_01_r']-q['pinky_01_r']).normalized()
normal = width_axis.cross(palm_axis).normalized()
endpoints = {}
for finger in fingers:
    a,b = (q[f'{finger}_0{i}_r'] for i in (2,3))
    endpoints[f'{finger}_03_r'] = b+(b-a)*.75

vertices, faces, weights, face_uvs = [], [], [], []
def at(a,b,t): return a.lerp(b,t)
def loft(rings, axis_hint, atlas_row, sides, variation=0):
    # UV islands are seams cut along the medial side of each loft.
    start = len(vertices)
    for i,(center,wide,deep,weight) in enumerate(rings):
        direction = (rings[min(i+1,len(rings)-1)][0]-rings[max(i-1,0)][0]).normalized()
        cross_axis = (axis_hint-direction*direction.dot(axis_hint)).normalized()
        axis_hint = cross_axis
        up = direction.cross(cross_axis).normalized()
        for s in range(sides):
            theta = math.tau*s/sides
            wrinkle = 1+variation*math.sin(theta*3+i*.88)*math.cos(i*1.4)
            vertices.append(center+wrinkle*(cross_axis*wide*math.cos(theta)+up*deep*math.sin(theta)))
            weights.append(weight)
    lower,upper=atlas_row
    vscale=(upper-lower)/(len(rings)-1)
    for i in range(len(rings)-1):
        for j in range(sides):
            k=(j+1)%sides
            base=start+i*sides
            faces.append((base+j,base+k,base+k+sides,base+j+sides))
            u0,u1=.02+.96*j/sides,.02+.96*(j+1)/sides
            v0,v1=lower+i*vscale,lower+(i+1)*vscale
            face_uvs.append(((u0,v0),(u1,v0),(u1,v1),(u0,v1)))
    for i,reverse in ((0,True),(len(rings)-1,False)):
        ids=range(sides-1,-1,-1) if reverse else range(sides)
        faces.append(tuple(start+i*sides+j for j in ids))
        v=lower+i*vscale
        face_uvs.append(tuple((.5+.46*math.cos(math.tau*j/sides),v+.002*math.sin(math.tau*j/sides)) for j in ids))

upper_weight={'upperarm_r':1}
lower_weight={'lowerarm_r':1}
palm_weight={'hand_r':1}
loft([
    (at(shoulder,elbow,-.18),6.2,5.7,upper_weight),
    (shoulder,6.5,5.7,upper_weight),
    (at(shoulder,elbow,.3),6,5.1,upper_weight),
    (at(shoulder,elbow,.72),5.2,4.5,upper_weight),
    (at(shoulder,elbow,.91),4.6,4.2,{'upperarm_r':.82,'lowerarm_r':.18}),
    (elbow,4.8,4.4,{'upperarm_r':.5,'lowerarm_r':.5}),
    (at(elbow,wrist,.12),4.9,4.3,{'upperarm_r':.13,'lowerarm_r':.87}),
    (at(elbow,wrist,.25),5.2,4.5,lower_weight),
    (at(elbow,wrist,.50),4.7,3.9,lower_weight),
    (at(elbow,wrist,.69),4.35,3.65,lower_weight),
    (at(elbow,wrist,.74),4.05,3.35,lower_weight),
    (at(elbow,wrist,.77),4.32,3.62,lower_weight),
    (at(elbow,wrist,.8),3.78,3.24,lower_weight),
    (at(elbow,wrist,.825),3.9,3.45,lower_weight),
    (at(elbow,wrist,.85),3.58,3.08,lower_weight),
    (at(elbow,wrist,.86),3.8,3.28,lower_weight),
    (at(elbow,wrist,.91),3.7,3.15,lower_weight),
    (at(elbow,wrist,.92),3.76,3.21,lower_weight),
    (at(elbow,wrist,.93),3.34,2.85,lower_weight),
    (at(elbow,wrist,.945),3.26,2.74,lower_weight),
    (at(elbow,wrist,.955),3.44,2.83,lower_weight),
    (at(elbow,wrist,.97),3.23,2.67,{'lowerarm_r':.87,'hand_r':.13}),
    (at(elbow,wrist,.995),3.16,2.64,{'lowerarm_r':.68,'hand_r':.32}),
    (at(elbow,wrist,1.04),2.89,2.46,{'lowerarm_r':.35,'hand_r':.65}),
],Vector((0,0,1)),(.03,.46),18,.047)

# Sculpt in centimetres in the camera frame at full contact. The palm
# tapers into the side knuckles. Thumb and finger roots start inside the
# palm to keep the web closed through extension and opposition.
glove_start=len(vertices)
poses=json.loads(motion_path.read_text())
fit=next(p for p in poses if .6<=p['t']<.9)
assert abs(fit['rotation']['Roll']+5)<.01
def profile(rows,axis,uv,sides,variation=0):
    rings=[(Vector((x,y,z)),w,d,palm_weight) for x,y,z,w,d in rows]
    loft(rings,Vector(axis),uv,sides,variation)
profile([
    (-8.1,10,-.73,1.88,1.37),(-7.4,9.87,-.65,2.16,1.52),
    (-6.95,9.8,-.6,2.27,1.65),(-6.68,9.74,-.55,2.19,1.6),
    (-6.22,9.61,-.48,2.46,1.79),(-5.93,9.52,-.41,2.4,1.71),
    (-5.3,9.28,-.31,2.76,1.89),(-4.5,9.04,-.19,3.07,1.99),
    (-3.36,8.86,-.08,3.35,1.9),(-2.1,8.79,.02,3.52,1.64),
    (-1.12,8.74,.12,3.6,1.43),(-.42,8.68,.12,3.49,1.26),
    (.12,8.56,.06,3.14,1.14),(.55,8.41,.01,2.83,1.04),
    (.92,8.32,-.1,2.1,.8),(1.14,8.26,-.25,1.36,.64)
],(0,0,1),(.49,.68),20,.018)
# Web of the index wraps the top corner, filling the first dorsal space.
profile([
    (-4.95,8.35,1.31,.75,.71),(-4.22,8.15,1.93,1.31,1.04),
    (-3.58,8.04,2.23,1.49,1.15),(-2.88,8.08,2.34,1.46,1.19),
    (-2.07,8.21,2.45,1.42,1.16),(-1.26,8.37,2.53,1.37,1.11),
    (-.55,8.39,2.56,1.36,1.01),(.15,8.4,2.56,1.28,.92),
    (.72,8.31,2.54,1.05,.71),(1.05,8.12,2.49,.6,.4)
],(0,0,1),(.488,.506),14,.01)
# Each control gives center, radial scale and continuous joint coordinate.
# Positive X faces the lens. The index arches over the grip and the three
# other pads wrap the front at successively shorter reach.
paths={
'thumb':[
(-6.65,9.58,-.95,.61,0),(-6.24,9.34,-.48,1.28,.05),(-5.81,8.93,.06,1.62,.13),
(-5.39,8.49,.74,1.77,.27),(-5.04,8.02,1.49,1.71,.57),
(-4.71,7.48,2.13,1.52,.9),(-4.47,6.99,2.64,1.32,1.23),(-4.28,6.44,3.04,1.13,1.65),
(-4.08,5.93,3.37,1.06,2),(-3.91,5.39,3.71,1.09,2.29),(-3.79,4.99,3.94,1.01,2.76),
(-3.61,4.52,4.16,.97,3),(-3.46,4.08,4.31,.9,3),(-3.35,3.71,4.46,.73,3),
(-3.28,3.44,4.55,.44,3),(-3.24,3.3,4.59,.15,3)],
'index':[
(-1.9,8.84,1.86,1.18,0),(-.98,8.68,2.56,1.22,.22),(-.39,8.46,3.26,1.14,.68),
(.14,8.12,4.12,1.07,1),(.46,7.77,4.84,1.03,1.22),(.55,7.34,5.39,.99,1.62),
(.55,6.88,5.73,.95,2),(.5,6.43,5.88,.92,2.17),(.43,5.97,5.97,.9,2.55),
(.32,5.5,6.01,.85,2.9),(.21,5.07,5.99,.79,3),(.12,4.7,5.93,.73,3),
(.045,4.35,5.92,.55,3),(0,4.12,5.9,.29,3),(-.02,4.04,5.87,.09,3)],
}
for finger,z,r,reach in [('middle',.68,.965,4.69),('ring',-1.06,.91,5.02),('pinky',-2.63,.79,5.5)]:
    taper=(reach-4.69)*.48
    paths[finger]=[
        (-2.05,8.8,z+.31,1.22*r,0),(-1.2,8.84,z+.28,1.29*r,.12),
        (-.44,8.91,z+.25,1.34*r,.28),(.23,8.92,z+.24,1.32*r,.49),
        (1.21,8.74,z+.2,1.2*r,.93),(2.12-taper,8.38,z+.15,r,1.14),
        (2.85-taper,7.94,z+.09,r,1.37),(3.29-taper,7.47,z+.03,r,1.71),
        (3.55-taper*.5,6.99,z,.94*r,2),(3.62-taper*.24,6.48,z-.04,.91*r,2.26),
        (3.61,6.17,z-.05,.94*r,2.62),(3.56,(6.13+reach)/2,z-.04,.88*r,3),
        (3.43,reach,z,.84*r,3),(3.38,reach-.29,z,.72*r,3),
        (3.31,reach-.53,z+.012,.48*r,3),(3.27,reach-.65,z+.026,.18*r,3)]
for i,finger in enumerate(fingers):
    controls=['hand_r']+[f'{finger}_0{j}_r' for j in range(1,4)]
    rings=[]
    for x,y,z,r,t in paths[finger]:
        j=int(t)
        weight={controls[j]:1-(t-j)}
        if t>j: weight[controls[j+1]]=t-j
        rings.append((Vector((x,y,z)),r*(.9 if finger=='thumb' else 1),r,weight))
    uv=.703+i*.055
    loft(rings,Vector((1,0,0) if finger in ('thumb','index') else (0,0,1)),(uv,uv+.047),16 if finger=='thumb' else 14,.008)

def vec(d): return Vector(tuple(d[k] for k in 'XYZ'))
rot=fit['rotation']
frame=(Quaternion((0,0,1),math.radians(rot['Yaw'])) @ Quaternion((0,1,0),-math.radians(rot['Pitch']))
       @ Quaternion((1,0,0),-math.radians(rot['Roll'])))
skin={}
for name in names:
    joint=fit['joints'][name]
    rotation=Quaternion(tuple(joint['rotation'][k] for k in 'WXYZ')) @ bind_rotations[name].inverted()
    skin[name]=Matrix.Translation(vec(joint['position'])) @ rotation.to_matrix().to_4x4() @ Matrix.Translation(-q[name])
def weighted(assignment):
    result=Matrix(((0,)*4,)*4)
    for n,w in assignment.items():result+=skin[n]*w
    return result
posed=[]
for i,v in enumerate(vertices):
    m=weighted(weights[i])
    if i>=glove_start:
        local=(vec(fit['position'])+frame@v-Vector((-1,-2,-123)))/.75
        vertices[i]=m.inverted() @ Vector((-local.y,local.x,local.z))
    posed.append(m@vertices[i])

def mirror(v): return Vector((v.x,-v.y,v.z))
geo=bpy.data.meshes.new('Original glove and sleeve mesh')
geo.from_pydata([mirror(v) for v in vertices],[],[f[::-1] for f in faces])
geo.update()
obj=bpy.data.objects.new('Camera operator • right sleeve and glove',geo)
scene.collection.objects.link(obj)
for face,uv in zip(geo.polygons,face_uvs):
    face.use_smooth=len(face.vertices)==4
    if not geo.uv_layers:geo.uv_layers.new(name='Cloth atlas')
    for loop,coord in zip(face.loop_indices,uv[::-1]):geo.uv_layers.active.data[loop].uv=coord

# Derive shading normals in the fitted pose before undoing skinning.
surface=bpy.data.meshes.new('Fitted shading')
surface.from_pydata([mirror(v) for v in posed],[],[f[::-1] for f in faces])
surface.update()
fitted_normals=[(weighted(weights[i]).to_3x3().inverted()@mirror(v.normal)).normalized()
                for i,v in enumerate(surface.vertices)]
bpy.data.meshes.remove(surface)
import numpy as np
width,height=1024,2048
y,x=np.mgrid[0:height,0:width].astype(np.float32)
u,v=x/(width-1),y/(height-1)
cloth=np.empty((height,width,4),dtype=np.float32)
# The player's jacket reads as shadowed moss canvas, with broad folded
# bands rather than bright thread. Paint the sleeve and glove in UV space
# so markings stay on the same panels throughout pronation.
cloth[:,:,3]=1.
cloth[:,:,:3]=(.143,.151,.149)
def paint(mask,color):cloth[mask,:3]=color
def shade(mask,value):cloth[mask,:3]+=value
def panel(a,b,width,height,cut=.21):
    # Clipped corners and a narrow contact shadow on the rubber binding.
    ax,ay=abs(a/width),abs(b/height)
    return np.maximum(np.maximum(ax,ay),(ax+ay)/(2-cut))
def patch(dist,mask,color):
    paint(mask&(dist<1.04),(.118,.128,.126))
    paint(mask&(dist<1),color)
    shade(mask&(dist<1)&(dist>.973),.016)
    shade(mask&(dist<.96)&(dist>.925),-.009)

sleeve=v<.386
paint(sleeve,(.253,.265,.217))
hem=v+.005*np.sin(2*math.tau*u+.7)
paint(sleeve&(hem>.307),(.234,.249,.199))
paint((v>=.386)&(v<.48),(.166,.175,.16))
for edge,breadth in [(.183,.004),(.258,.004),(.321,.003),(.379,.003)]:
    band=hem-edge
    paint(sleeve&(abs(band)<breadth),(.171,.188,.144))
    paint(sleeve&(abs(band-breadth)<.0016),(.297,.309,.267))
    shade(sleeve&(abs(band+breadth)<.0016),-.041)
for a in (.20,.72):
    trim=abs(u-a-.022*np.sin(16*v))
    shade(sleeve&(trim<.015),-.041)
    shade(sleeve&(trim<.003),.092)

# Graphite fabric inset in a nearly black flexible glove. The large heel
# patches leave a diagonal strip across the palm. Edges wrap at the UV cut.
pad=(.267,.275,.263)
back=(.24,.251,.246)
palm=(v>=.48)&(v<.694)
pv=(v-.49)/.19
for center in (.26,.745):
    du=u-center
    patch(panel(du+.047*(pv-.3),pv-.375-.66*du,.177,.206,.37),palm,back)
    patch(panel(du-.04*(pv-.7),pv-.818-.55*du,.19,.17,.38),palm,pad)
edge=np.minimum(abs(u-.02),abs(u-.98))
patch(panel(edge,pv-.617,.08,.23,.4),palm,back)

# Dark joint channels and broad grips continue around the sides of each
# finger. Keep the dorsal thumb pad continuous across the pinched web.
for i in range(5):
    lo=.703+i*.055
    t=(v-lo)/.047
    strip=(t>-.08)&(t<1.08)
    phase=.5+.48*np.cos((u-.02)*math.tau/.96)
    face=phase-.5
    if i==4:
        patch(panel(u-.63+.115*(t-.45),t-.399-.22*(u-.63),.224,.233,.4),strip,pad)
        patch(panel(u-.58+.12*(t-.7),t-.848,.254,.18,.32),strip,back)
        paint(strip&((u<.23)|(u>.91))&(t>.13),back)
    else:
        paint(strip & (face>-.08)&(t<.585),back)
        for center in (.26,.74):
            du=u-center
            patch(panel(du,t-.359-.23*du,.168,.21,.37),strip,pad)
            patch(panel(du,t-.787+.12*du,.187,.17,.39),strip,back)
        paint(strip&(t>.92),back)

# Uneven dye and subdued canvas folds survive downsampling at gameplay scale.
rng=np.random.default_rng(29)
def mottling(cells):
    knots=rng.normal(0,1,(cells+1,cells+1))
    knots[:,-1]=knots[:,0]
    p,q=u*cells,v*cells
    i,j=np.minimum(p.astype(int),cells-1),np.minimum(q.astype(int),cells-1)
    tx,ty=p-i,q-j
    tx,ty=tx*tx*(3-2*tx),ty*ty*(3-2*ty)
    return ((1-tx)*knots[j,i]+tx*knots[j,i+1])*(1-ty)+((1-tx)*knots[j+1,i]+tx*knots[j+1,i+1])*ty
# Filter panel edges along the narrow finger islands before adding grain.
for axis in (0,0,0,1,1):
    cloth=(np.roll(cloth,1,axis)+2*cloth+np.roll(cloth,-1,axis))*.25
wash=.011*mottling(12)+.007*mottling(43)+.004*mottling(113)
folds=.023*np.sin(hem*190+3*np.sin(11*u))+.013*np.sin(hem*344+5*u)
grain=rng.normal(0,.007,u.shape)
weave=.007*np.sin(math.tau*(x+y)/5)+.004*np.sin(math.tau*(x-y)/4)
cloth[:,:,:3]+=(grain+weave+np.where(sleeve,folds+wash*1.5,wash*.87))[:,:,None]
pixels=cloth.clip(0,1).ravel()
atlas=bpy.data.images.new('Cloth and glove albedo',width,height,alpha=False)
atlas.pixels.foreach_set(pixels)
atlas.filepath_raw=str(output/'arm-albedo.png')
atlas.file_format='PNG';atlas.save();atlas.pack()
mat=bpy.data.materials.new('Olive canvas / charcoal glove')
mat.use_nodes=True
nodes=mat.node_tree.nodes
tex=nodes.new('ShaderNodeTexImage');tex.image=atlas
shader=nodes.get('Principled BSDF')
shader.inputs['Roughness'].default_value=.86
mat.node_tree.links.new(tex.outputs['Color'],shader.inputs['Base Color'])
geo.materials.append(mat)

armature=bpy.data.armatures.new('Operator right arm controls')
rig=bpy.data.objects.new('Operator rig',armature)
scene.collection.objects.link(rig);rig.show_in_front=True
bpy.context.view_layer.objects.active=rig;rig.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
for name in names:
    bone=armature.edit_bones.new(local_names[name])
    bone.head=mirror(q[name])
    child=next((candidate for candidate in names if parent[candidate]==name),None)
    tail=endpoints[name] if name in endpoints else knuckles if name=='hand_r' else q[child]
    bone.tail=mirror(tail)
    if parent[name]:bone.parent=armature.edit_bones[local_names[parent[name]]]
bpy.ops.object.mode_set(mode='OBJECT')
obj.parent=rig
mod=obj.modifiers.new('Weighted sleeve and fingers','ARMATURE');mod.object=rig
groups={name:obj.vertex_groups.new(name=local_names[name]) for name in names}
for index,assignment in enumerate(weights):
    assert abs(sum(assignment.values())-1)<1e-6
    for name,weight in assignment.items():groups[name].add([index],weight,'REPLACE')

# Motion review is driven by the camera's own sampled wrist/arm/finger targets.
# Blender FK remains editable and its rest rig is independent of game assets.
rest={name:armature.bones[local_names[name]].matrix_local.copy() for name in names}
scene.render.fps=30;scene.frame_end=len(poses)
for frame,pose in enumerate(poses,1):
    scene.frame_set(frame)
    world={}
    for name in names:
        transform=pose['joints'][name]
        t=transform['position'];r=transform['rotation']
        local=Quaternion((r['W'],r['X'],r['Y'],r['Z'])) @ bind_rotations[name].inverted()
        delta=Quaternion((local.w,-local.x,local.y,-local.z)).to_matrix().to_4x4()
        bind=rest[name].copy();bind.translation=Vector()
        world[name]=Matrix.Translation(mirror(Vector((t['X'],t['Y'],t['Z'])))) @ delta @ bind
        local_matrix=rest[name].inverted() @ world[name]
        if parent[name]:
            prior=parent[name]
            local_matrix=rest[name].inverted() @ rest[prior] @ world[prior].inverted() @ world[name]
        bone=rig.pose.bones[local_names[name]]
        bone.rotation_mode='QUATERNION';bone.matrix_basis=local_matrix
        bone.keyframe_insert(data_path='rotation_quaternion',frame=frame)
        bone.keyframe_insert(data_path='location',frame=frame)
scene.frame_set(60)
rig.animation_data.action.name='Camera carry · equip through sprint'
for label,frame in [('Equip',1),('Carry',29),('Walk',60),('Jog',120),('Sprint',240),('Rest',327)]:
    scene.timeline_markers.new(label,frame=frame)
scene.render.engine='BLENDER_WORKBENCH'
scene.display.shading.color_type='MATERIAL'
mat.diffuse_color=(.24,.26,.19,1)
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        area.spaces.active.region_3d.view_distance=85
        area.spaces.active.region_3d.view_location=mirror((wrist+elbow)/2)
bpy.ops.wm.save_as_mainfile(filepath=str(output/'operator-arm.blend'))

# Expand seams for the runtime indexed mesh and preserve the authored UVs.
geo.calc_loop_triangles()
def number(x): return f'{float(x):.7g}'
def vector(v): return '{'+','.join(map(number,v))+'}'
runtime=[]
indices=[]
lookup={}
for tri in geo.loop_triangles:
    # The Unreal procedural renderer's clockwise front face uses the Blender
    # loop order after copying the positions into the opposite handed basis.
    for loop in tri.loops:
        corner=geo.loops[loop]
        index=corner.vertex_index
        uv=geo.uv_layers.active.data[loop].uv
        smooth=mirror(fitted_normals[index])
        key=(index,*[round(v,5) for v in (*uv,*smooth)])
        if key not in lookup:
            lookup[key]=len(runtime)
            support=','.join('{'+f'{names.index(bone)+1},{number(weight)}'+'}' for bone,weight in weights[index].items())
            runtime.append('{'+','.join((vector(vertices[index]),vector(mirror(smooth)),vector((uv.x,1-uv.y)),'{'+support+'}'))+'}')
        indices.append(lookup[key])
data='return {bones={'+','.join(json.dumps(name) for name in names)+'},\nvertices={\n'+',\n'.join(runtime)+'\n},\ntriangles={'+','.join(map(str,indices))+'}}\n'
(output/'arm-data.lua').write_text(data)
rig.select_set(True);obj.select_set(True)
bpy.ops.export_scene.fbx(filepath=str(output/'operator-arm.fbx'),use_selection=True,add_leaf_bones=False,
    path_mode='COPY',embed_textures=True,bake_anim=True,bake_anim_use_all_actions=False)
print('Original arm ready:',len(vertices),'editable vertices,',len(runtime),'runtime vertices,',len(indices)//3,'triangles,',len(names),'bones')
