"""Offline, background Blender conversion. Output contains no scripts, textures or file paths."""
import math
import struct
import sys
from pathlib import Path

import bpy


def convert(source, output):
    ext = source.suffix.lower()
    if ext == ".blend":
        result = bpy.ops.wm.open_mainfile(filepath=str(source), load_ui=False, use_scripts=False)
        if "FINISHED" not in result:
            raise ValueError("open failed")
    else:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        loaders = {
            ".obj": bpy.ops.wm.obj_import,
            ".ply": bpy.ops.wm.ply_import,
            ".glb": bpy.ops.import_scene.gltf,
            ".gltf": bpy.ops.import_scene.gltf,
            ".fbx": bpy.ops.import_scene.fbx,
        }
        if "FINISHED" not in loaders[ext](filepath=str(source)):
            raise ValueError("import failed")
    scene = bpy.context.scene
    unit = scene.unit_settings.scale_length if scene.unit_settings.system != "NONE" else 1
    graph = bpy.context.evaluated_depsgraph_get()
    count = 0
    vertex = struct.Struct("<fff4B")
    with output.open("wb") as stream:
        for inst in graph.object_instances:
            obj = inst.object
            if obj.type not in {"MESH", "SURFACE", "CURVE", "FONT"} or obj.hide_render or not inst.show_self:
                continue
            mesh = obj.to_mesh()
            try:
                mesh.calc_loop_triangles()
                count += len(mesh.loop_triangles)
                if count > 120000:
                    raise ValueError("MAGLAB_FACE_LIMIT")
                colors = []
                for mat in mesh.materials:
                    if not mat:
                        colors.append((135, 161, 178))
                        continue
                    node = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if mat.node_tree else None
                    rgb = node.inputs["Base Color"].default_value if node else mat.diffuse_color
                    colors.append(tuple(round(min(1, max(0, c)) ** (1 / 2.2) * 255) for c in rgb[:3]))
                world = inst.matrix_world
                flip = world.to_3x3().determinant() < 0
                for tri in mesh.loop_triangles:
                    color = colors[tri.material_index] if tri.material_index < len(colors) else (135, 161, 178)
                    indices = list(tri.vertices)
                    if flip:
                        indices.reverse()
                    for i in indices:
                        p = (world @ mesh.vertices[i].co) * unit
                        if not all(math.isfinite(v) for v in p):
                            raise ValueError("invalid vertex")
                        stream.write(vertex.pack(*p, *color, 255))
            finally:
                obj.to_mesh_clear()
    if not count:
        raise ValueError("empty scene")


convert(*(Path(arg) for arg in sys.argv[sys.argv.index("--") + 1:]))
