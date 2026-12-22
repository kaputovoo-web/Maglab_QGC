"""Blender 5, run with --background --factory-startup --python build_submarine.py.
The 25 m hull points north (+Y). Origin at midships on the hull axis, metres.
"""
import base64
import json
import math
import struct
from pathlib import Path

import bpy
from mathutils import Vector

here = Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.context.preferences.filepaths.save_version = 0
scene.unit_settings.system = 'METRIC'
pi = math.pi
sin, cos = math.sin, math.cos


def material(name, rgb, metal=0.15):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = (*rgb, 1)
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Roughness'].default_value = .38
    mat.metallic = metal
    mat.roughness = .38
    return mat


skin = material("Blue graphite", (.065, .099, .137))
deck = material("Slate", (.15, .21, .26))
dark = material("Acoustic rubber", (.013, .022, .035))
rim = material("Titanium", (.38, .46, .48), .64)
gold = material("Bronze", (.55, .30, .085), .72)
orange = material("Rescue orange", (.96, .26, .035))
glass = material("Optics", (.025, .42, .57), .55)


def mesh(name, vertices, faces, mat, smooth=False):
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    data.materials.append(mat)
    for poly in data.polygons:
        poly.use_smooth = smooth
    return obj


def loft(name, rings, mat, vertical=False, segments=40):
    points, faces = [], []
    for h, radius, length, y in rings:
        for j in range(segments):
            a = j * 2 * pi / segments
            x, t = radius * cos(a), length * sin(a)
            points.append((x, y + t, h) if vertical else (x, h, -t))
    for i in range(len(rings)-1):
        for j in range(segments):
            u = i * segments + j
            v = i * segments + (j+1) % segments
            faces.append((u, v, v+segments, u+segments))
    faces += [tuple(reversed(range(segments))), tuple(range(len(points)-segments, len(points)))]
    obj = mesh(name, points, faces, mat, True)
    for poly in list(obj.data.polygons)[-2:]:
        poly.use_smooth = False
    return obj


def body(name, rings, mat):
    return loft(name, [(y, r, r, 0) for y, r in rings], mat, segments=56)


def rod(name, x, y, z, radius, height, mat):
    obj = loft(name, [(z, radius, radius, y), (z+height, radius, radius, y)], mat, True, 16)
    obj.location.x = x


body("01 • Pressure hull", [(-11.45,.22),(-10.6,.41),(-9.2,.77),(-8,1.05),(-6,1.42),
                            (-4.4,1.59),(-2.6,1.68),(3,1.69),(6.8,1.66),(8.45,1.56),(9.6,1.45)], skin)
body("02 • Nose", [(9.58,1.45),(10.35,1.32),(11,1.12),(11.52,.8),(11.8,.46),(11.91,.18),(11.93,.01)], dark)
for y,r in [(-6,1.42),(-2.6,1.68),(6.8,1.66),(9.59,1.45)]:
    body("Hull seam", [(y-.028,r+.014),(y+.028,r+.014)], deck)
loft("03 • Raised casing", [(1.38,.81,7.6,1.1),(1.68,.60,7,1.1),(1.76,.48,6.7,1.1)], deck, True)
loft("04 • Sail",[(1.65,.63,2.29,1),(1.97,.55,1.9,1.24),(2.4,.49,1.63,1.4),
                  (3.55,.39,1.32,1.6),(3.68,.32,1.21,1.61)], skin, True)
loft("Bridge glazing",[(3.26,.432,1.425,1.55),(3.47,.408,1.36,1.59)], dark, True)
for i,(y,h) in enumerate([(1,1.21),(1.56,.63),(2.05,.92)]):
    rod("Mast",0,y,3.65,.055,h,rim)
    rod("Sensor",0,y,3.65+h-.15,.083,.24,dark)
    rod("Lens",0,y,3.65+h,.086,.05,glass)
for y in [-4.15,4.9,6.6]:
    rod("Hatch",0,y,1.75,.37,.05,dark)
    rod("Hatch ring",0,y,1.8,.307,.027,orange if y==4.9 else rim)
    rod("Hatch lid",0,y,1.827,.24,.02,skin)
for side in [-1,1]:
    for i in range(14):
        obj = loft("Flood port",[(1.5,.067,.147,-2.2+i*.38),(1.55,.067,.147,-2.2+i*.38)],dark,True,10)
        obj.location.x=side*.70


def fin(name, y, z, span, chord, angle):
    verts, faces = [], []
    for x,k,sweep in [(0,1,0),(.7,.74,.21),(1,.42,.45)]:
        for j in range(16):
            a=j*pi/8
            u=x*span
            v=sin(a)*chord*.085*k
            verts.append((u*cos(angle)-v*sin(angle),y+chord*(cos(a)*.50*k-sweep),z+u*sin(angle)+v*cos(angle)))
    for i in range(32):
        b=i//16*16+(i+1)%16
        faces.append((i,b,b+16,i+16))
    faces.append(tuple(range(32,48)))
    mesh(name,verts,faces,deck,True)


for angle in [0,pi]:
    fin("Sail plane",2.1,2.75,2.55,1.0,angle)
for i in range(4):
    fin("X rudder",-9.2,0,2.7,1.97,pi*(.25+i*.5))
body("Propulsor hub",[(-12.34,.04),(-12.23,.2),(-11.78,.29),(-11.43,.21)],gold)
for i in range(7):
    verts, faces = [], []
    for j in range(7):
        t=j/6
        a=i*2*pi/7+.62*t*t
        for k in range(10):
            b=k*pi/5
            r=.2+t*1.06
            w=(.095+.23*sin(t*pi*.84))*cos(b)
            verts.append((r*cos(a)-w*sin(a),-11.9+.48*w+.04*sin(b),r*sin(a)+w*cos(a)))
    for j in range(60):
        v=j//10*10+(j+1)%10
        faces.append((j,j+10,v+10,v))
    faces.append(tuple(reversed(range(60,70))))
    mesh("Skew blade",verts,faces,gold,True)

# Quantized local mesh. Flat face normals are retained at rims and caps.
vertices, indices, lookup = bytearray(),bytearray(),{}
for obj in list(scene.objects):
    data=obj.data
    data.calc_loop_triangles()
    rgb=[round(x*255) for x in data.materials[0].diffuse_color[:3]]
    for tri in data.loop_triangles:
        for idx in tri.vertices:
            v=data.vertices[idx]
            n=v.normal if data.polygons[tri.polygon_index].use_smooth else tri.normal
            row=struct.pack('<3h3b3B',*(round(c*1000) for c in (v.co+obj.location)),*(round(c*127) for c in n),*rgb)
            if row not in lookup:
                lookup[row]=len(lookup)
                vertices.extend(row)
            indices.extend(struct.pack('<H',lookup[row]))
payload=[base64.b64encode(data).decode() for data in (vertices,indices)]
(here/'SubmarineData.js').write_text('// Generated by tools/maglab/Blender/Submarine/build_submarine.py\nwindow.MagTwinSubmarine='+json.dumps(payload)+';\n')
bpy.ops.object.camera_add(location=(28,18,15))
camera=bpy.context.object
camera.rotation_euler=(Vector((0,0,.6))-camera.location).to_track_quat('-Z','Y').to_euler()
camera.data.type='ORTHO'
camera.data.ortho_scale=25
scene.camera=camera
scene.render.engine='CYCLES'
scene.cycles.samples=14
scene.world=bpy.data.worlds.new('Studio')
scene.world.use_nodes=True
scene.world.node_tree.nodes['Background'].inputs[0].default_value=(.24,.34,.42,1)
for loc,power in [((7,3,14),3400),((-10,-6,9),2700),((0,-13,3),950)]:
    bpy.ops.object.light_add(type='AREA',location=loc)
    lamp=bpy.context.object
    lamp.rotation_euler=(-lamp.location).to_track_quat('-Z','Y').to_euler()
    lamp.data.energy=power
    lamp.data.shape='DISK'
    lamp.data.size=10
scene.render.resolution_x=1050
scene.render.resolution_y=530
scene.render.resolution_percentage=100
scene.render.filepath=str(here/'Submarine.png')
bpy.ops.wm.save_as_mainfile(filepath=str(here/'Submarine.blend'),compress=True)
bpy.ops.render.render(write_still=True)
