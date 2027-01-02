"""Draws the frames written by dump.luau with the real mesh (see preview.sh for the one-command use).

    python render.py <dump.json> <out.png> [options]              one contact sheet
    python render.py <dump.json> <folder> --movie [--part i/n]    one picture per frame, for ffmpeg

Options
    --view yaw,pitch[;yaw,pitch]   0 = seen from the front, 90 = from the left side of the fighter, 180 = from behind
    --frames a:b:step | 0,8,12     which frames of the dump
    --cols 8 --cell 240            layout of the sheet, size of a picture
    --box x,y,z,height             point looked at and height shown, in studs
    --lens 60                      mm: the smaller, the closer the camera and the stronger the perspective
    --target 0|1                   show the one who is hit, when the scene has one
    --follow 0|1|2                 the camera follows the fighter; 2: also up and down
    --blend fighter_rig.blend      the model (or FIGHTER_BLEND)

"sole" on a picture is the lowest point of the legs, in red when it goes through the ground.
"""
import argparse
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = (
    os.path.join(HERE, "../../../fighter/roblox/fighter_rig.blend"),
    "/tmp/claude-0/s/791550625914/scratchpad/work/assets/out/fighter_rig.blend",
)
SKIN, SHIRT, TROUSERS = (0.90, 0.60, 0.42), (0.75, 0.18, 0.15), (0.16, 0.20, 0.52)


def arguments():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("dump")
    p.add_argument("out")
    p.add_argument("--view", default="-30,6")
    p.add_argument("--frames", default="::")
    p.add_argument("--cols", type=int, default=8)
    p.add_argument("--cell", type=int, default=240)
    p.add_argument("--box", default="0,4.6,0,11.5")
    p.add_argument("--lens", type=float, default=60, help="mm: the smaller, the closer the camera and the stronger the perspective")
    p.add_argument("--follow", type=int, default=1)
    p.add_argument("--target", type=int, default=1)
    p.add_argument("--movie", action="store_true")
    p.add_argument("--part", default="0/1")
    p.add_argument("--samples", type=int, default=6)
    p.add_argument("--blend", default=os.environ.get("FIGHTER_BLEND") or next((m for m in MODELS if os.path.exists(m)), MODELS[-1]))
    words, i = sys.argv[1:], 0
    while i < len(words) - 1:  # "--view -30,6": a value may start with a minus sign
        value = words[i + 1]
        if words[i].startswith("--") and "=" not in words[i] and value[:1] == "-" and value[1:2].isdigit():
            words[i:i + 2] = [words[i] + "=" + value]
        i += 1
    return p.parse_args(words)


def chosen(frames, text):
    if ":" not in text:
        return [frames[int(i)] for i in text.split(",")]
    a, b, step = (text.split(":") + ["", ""])[:3]
    return frames[int(a) if a else None:int(b) if b else None:int(step) if step else None]


# ---------------------------------------------------------------------------- materials
def unlit(name, image=None, colour=(0.008, 0.004, 0.005), outline=False):
    """Flat drawing. An outline shows only the far side of its hull. The returned socket (0 to 1) makes the mesh disappear."""
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    tree = material.node_tree
    tree.nodes.clear()
    new, link = tree.nodes.new, tree.links.new
    out, glow = new("ShaderNodeOutputMaterial"), new("ShaderNodeEmission")
    clear, mix = new("ShaderNodeBsdfTransparent"), new("ShaderNodeMixShader")
    glow.inputs[0].default_value = (*colour, 1)
    mix.inputs[0].default_value = 0
    link(mix.inputs[1], glow.outputs[0])
    link(mix.inputs[2], clear.outputs[0])
    link(out.inputs[0], mix.outputs[0])
    if image:
        picture = new("ShaderNodeTexImage")
        picture.image = image
        link(glow.inputs[0], picture.outputs[0])
    if outline:
        link(mix.inputs[0], new("ShaderNodeNewGeometry").outputs["Backfacing"])
    return material, mix.inputs[0]


def plastic(name, colour):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    surface = material.node_tree.nodes["Principled BSDF"]
    surface.inputs["Base Color"].default_value = (*colour, 1)
    surface.inputs["Emission Color"].default_value = (*colour, 1)
    surface.inputs["Emission Strength"].default_value = 0.35
    return material


def cube(material):
    bpy.ops.mesh.primitive_cube_add(size=1)
    item = bpy.context.object
    item.data.materials.append(material)
    return item


# ---------------------------------------------------------------------------- the two bodies: the fighter, and the avatar made of boxes
class Body:
    targets = True

    def __init__(self, blend):
        bpy.ops.wm.open_mainfile(filepath=blend)
        import addon_utils
        addon_utils.enable("cycles", default_set=True)
        self.parts, self.fade, self.missing, self.boxes = [], {}, set(), {}
        for item in [o for o in bpy.data.objects if o.type == "MESH"]:
            self.take(item)
        for item in [o for o in bpy.data.objects if o.type == "ARMATURE"]:
            bpy.data.objects.remove(item)

    def take(self, item):
        """Reads the points and weights of a mesh, then gives it an unlit material."""
        mesh, count = item.data, len(item.data.vertices)
        points = np.zeros(count * 3)
        mesh.vertices.foreach_get("co", points)
        points = points.reshape(-1, 3)
        points = np.stack([-points[:, 0], points[:, 2], points[:, 1], np.ones(count)], 1)  # file axes -> character axes
        names = [g.name for g in item.vertex_groups]
        weights = np.zeros((count, len(names)))
        for i, vertex in enumerate(mesh.vertices):
            for g in vertex.groups:
                weights[i, g.group] = g.weight
        used = weights.any(0)
        names = [n for n, u in zip(names, used) if u]
        weights = weights[:, used] / np.maximum(weights.sum(1, keepdims=True), 1e-9)
        images = [n.image for m in mesh.materials if m and m.node_tree for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image]
        item.modifiers.clear()
        item.parent = None
        item.matrix_world.identity()
        material, fade = unlit(item.name, images[0] if images else None, outline=item.name.startswith("Ink"))
        mesh.materials.clear()
        mesh.materials.append(material)
        self.fade["Face" if item.name == "Head" else item.name] = (item, fade)  # older model files name the mesh like its bone
        self.parts.append((item, points, weights, names))

    def box(self, name, colour=None):
        """A cube that stands for a part; with a colour, one of the body that is hit."""
        if name in self.boxes:
            return self.boxes[name]
        if colour:
            self.boxes[name] = cube(plastic(name, colour))
            return self.boxes[name]
        bare = name == "Head" or name.endswith(("Hand", "LowerArm", "Foot"))
        item = cube(plastic("box_" + name, SKIN if bare else TROUSERS if "Leg" in name or name == "LowerTorso" else SHIRT))
        bevel = item.modifiers.new("bevel", "BEVEL")
        bevel.width, bevel.segments = 0.08, 3
        self.boxes[name] = item
        if name == "Head":  # a mouth, to see the bite
            mouth = cube(plastic("mouth", (0.05, 0, 0)))
            mouth.scale, mouth.location, mouth.parent = (0.45, 0.18, 0.04), (0, -0.2, -0.5), item
        if not any(o.type == "LIGHT" for o in bpy.data.objects):
            sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
            sun.data.energy, sun.rotation_euler = 2.5, (0.7, 0.5, 2.4)
            bpy.context.scene.collection.objects.link(sun)
        return item

    def pose(self, frame):
        """Places everything for a frame, returns the height of the lowest point of the legs."""
        for item in self.boxes.values():
            for o in (item, *item.children):
                o.hide_render = True
        for name, m in (frame.get("target") or {}).items() if self.targets else ():
            self.place(self.box("target_" + name, (0.85, 0.85, 0.9)), m)
        if frame.get("boxes"):
            return self.avatar(frame["boxes"])
        bones = {name: np.array(m).reshape(3, 4) for name, m in frame["bones"].items()}
        still, low = np.eye(4)[:3], math.inf
        for item, points, weights, names in self.parts:
            self.missing |= {n for n in names if n not in bones}
            moves = np.stack([bones.get(n, still) for n in names])
            posed = np.einsum("vb,bij,vj->vi", weights, moves, points, optimize=True)
            item.data.vertices.foreach_set("co", np.stack([posed[:, 0], -posed[:, 2], posed[:, 1]], 1).ravel())
            item.data.update()
            if item.name.startswith(("Leg", "Fur")):
                low = min(low, posed[:, 1].min())
        for name, (item, fade) in self.fade.items():
            clear = frame["clear"].get(name, 1)  # not in the list: no longer in the model
            item.hide_render = clear >= 0.999 or not frame.get("seen", True)
            if not name.startswith("Ink"):
                fade.default_value = clear
        return low

    @staticmethod
    def place(item, m):
        m = np.array(m).reshape(3, 4)
        item.matrix_world = Matrix((list(m[0]), list(-m[2]), list(m[1]), (0, 0, 0, 1)))
        item.hide_render = False

    def avatar(self, boxes):
        for item, _ in self.fade.values():
            item.hide_render = True
        low = math.inf
        for name, m in boxes.items():
            item = self.box(name)
            self.place(item, m)
            for o in item.children:
                o.hide_render = False
            m = np.array(m).reshape(3, 4)
            if name.endswith("Foot"):
                low = min(low, m[1, 3] - 0.5 * np.abs(m[1, :3]).sum())
        return low


# ---------------------------------------------------------------------------- picture
def stage(scene, cell, samples):
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.max_bounces = 1
    scene.cycles.transparent_max_bounces = 24
    scene.view_settings.view_transform = "Standard"
    scene.render.threads_mode = "FIXED"
    scene.render.threads = int(os.environ.get("CORES", 2))
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.compression = 10
    scene.render.resolution_x = scene.render.resolution_y = cell
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.60, 0.66, 0.74, 1)
    scene.world = world

    bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, -0.01))
    ground = bpy.context.object
    material, _ = unlit("ground")
    tree = material.node_tree
    checker, place = tree.nodes.new("ShaderNodeTexChecker"), tree.nodes.new("ShaderNodeNewGeometry")
    checker.inputs["Scale"].default_value = 0.5
    checker.inputs["Color1"].default_value = (0.50, 0.36, 0.22, 1)
    checker.inputs["Color2"].default_value = (0.56, 0.41, 0.26, 1)
    tree.links.new(checker.inputs["Vector"], place.outputs["Position"])
    tree.links.new(next(n for n in tree.nodes if n.type == "EMISSION").inputs[0], checker.outputs[0])
    ground.data.materials.append(material)

    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    camera.data.lens = 60
    scene.collection.objects.link(camera)
    scene.camera = camera
    return camera


def look(camera, yaw, pitch, at, height):
    a, p = math.radians(yaw), math.radians(pitch)
    way = Vector((-math.sin(a) * math.cos(p), math.cos(a) * math.cos(p), math.sin(p)))
    camera.location = Vector((at[0], -at[2], at[1])) + way * (height * camera.data.lens / 36)
    camera.rotation_euler = (-way).to_track_quat("-Z", "Y").to_euler()


def main():
    from PIL import Image, ImageDraw
    a = arguments()
    with open(a.dump) as file:
        frames = chosen(json.load(file)["frames"], a.frames)
    body, scene = Body(a.blend), bpy.context.scene
    body.targets = bool(a.target)
    camera = stage(scene, a.cell, a.samples)
    camera.data.lens = a.lens
    *centre, height = [float(q) for q in a.box.split(",")]
    views = [[float(q) for q in view.split(",")] for view in a.view.split(";")]
    part, parts = [int(q) for q in a.part.split("/")]
    if a.movie:
        os.makedirs(a.out, exist_ok=True)
    picture, cells = f"{a.out}.{os.getpid()}.png", []
    for i, frame in enumerate(frames):
        if i % parts != part:
            continue
        low = body.pose(frame)
        at = frame["at"] if a.follow else (0, 0, 0)
        for j, (yaw, pitch) in enumerate(views):
            look(camera, yaw, pitch, (centre[0] + at[0], centre[1] + (at[1] if a.follow == 2 else 0), centre[2] + at[2]), height)
            scene.render.filepath = f"{a.out}/{i:05d}_{j}.png" if a.movie else picture
            bpy.ops.render.render(write_still=True)
            if a.movie:
                continue
            cell = Image.open(picture).convert("RGB")
            text = frame["label"] + (f"  sole {low:+.2f}" if j == 0 else "")
            ImageDraw.Draw(cell).text((4, 3), text, fill=(0, 0, 0) if low > -0.05 else (200, 0, 0))
            cells.append((i, j, cell))
    if body.missing:
        print("bones of the mesh without data:", sorted(body.missing))
    if a.movie:
        return
    os.remove(picture)
    rows = math.ceil(len(frames) / a.cols)
    sheet = Image.new("RGB", (a.cols * a.cell, rows * len(views) * a.cell), (40, 40, 40))
    for i, j, cell in cells:
        sheet.paste(cell, (i % a.cols * a.cell, (i // a.cols * len(views) + j) * a.cell))
    sheet.save(a.out)
    print(a.out, sheet.size)


if __name__ == "__main__":
    main()
