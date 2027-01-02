"""Looks at the delivered FBX itself:  python roblox_preview.py <fbx> <out prefix> <shot> ...
shots: name:yaw,pitch,x,y,z,height[,pose]   poses: rest run punch idle"""
import sys, os, math, time
import bpy
from mathutils import Vector, Matrix, Euler
D = math.radians
# rotations in Roblox axes (X right of the viewer when the character looks at us = character's left, Y up, Z front), degrees
POSES = dict(
    rest={},
    idle=dict(UpperTorso=(4, 8, 0), Head=(-4, -6, 0), LeftUpperArm=(-12, 0, -8), RightUpperArm=(14, 0, 8), LeftLowerArm=(-28, 0, 0), RightLowerArm=(-22, 0, 0)),
    run=dict(LowerTorso=(12, 0, 0), UpperTorso=(6, 12, 0), Head=(-12, -8, 0), LeftUpperArm=(48, 0, 0), LeftLowerArm=(-62, 0, 0), RightUpperArm=(-55, 0, 0), RightLowerArm=(-70, 0, 0), RightUpperLeg=(28, 0, 0), RightLowerLeg=(55, 0, 0), LeftUpperLeg=(-62, 0, 0), LeftLowerLeg=(58, 0, 0)),
    punch=dict(LowerTorso=(6, -22, 0), UpperTorso=(4, -28, 0), Head=(-2, 40, 0), RightUpperArm=(-88, 0, 6), RightLowerArm=(-6, 0, 0), LeftUpperArm=(-30, 0, -20), LeftLowerArm=(-105, 0, 0), LeftUpperLeg=(-32, 0, 0), LeftLowerLeg=(34, 0, 0), RightUpperLeg=(24, 0, 0), RightLowerLeg=(14, 0, 0)))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=sys.argv[1])
sc = bpy.context.scene
arm = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
for m in bpy.data.materials:
    m.use_backface_culling = True
    m.use_backface_culling_shadow = True
sun = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN"))
sun.data.energy, sun.data.angle = 1.7, .02
sc.collection.objects.link(sun)
w = sc.world = bpy.data.worlds.new("w")
w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = .62
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
cam.data.type = "ORTHO"
sc.collection.objects.link(cam)
sc.camera = cam
sc.render.engine, sc.eevee.taa_render_samples = "BLENDER_EEVEE", 8
sc.view_settings.view_transform = "Standard"
sc.render.film_transparent = True
for a in sys.argv[3:]:
    n, v = a.split(":")
    v = v.split(",")
    yaw, pitch, x, y, z, h = map(float, v[:6])
    if arm:
        for pb in arm.pose.bones:
            r = POSES[v[6] if len(v) > 6 else "rest"].get(pb.name, (0, 0, 0))
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = tuple(D(q) for q in r)
    yw, p = D(yaw), D(pitch)
    d = Vector((math.sin(yw) * math.cos(p), -math.cos(yw) * math.cos(p), math.sin(p)))
    cam.location, cam.rotation_euler, cam.data.ortho_scale = Vector((x, y, z)) + d * 20, (-d).to_track_quat("-Z", "Y").to_euler(), h
    s = Vector((math.sin(yw - .6) * .6, -math.cos(yw - .6) * .6, .8))
    sun.rotation_euler = (-s).to_track_quat("-Z", "Y").to_euler()
    sc.render.resolution_x = sc.render.resolution_y = 900
    sc.render.filepath = os.path.abspath(f"{sys.argv[2]}{n}.png")
    bpy.ops.render.render(write_still=True)
