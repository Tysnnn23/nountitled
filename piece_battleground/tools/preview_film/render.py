"""Draws the frames of dump.luau through the camera of the player, one picture per frame, for film.sh.

    python render.py <dump.json> <folder> <width> <height> <part>/<parts>

The body comes from tools/preview/render.py and the effects from tools/preview_fx/render.py, both used as they are. The second
one is a script: it reads a dump, and draws and renders each frame of it. It is given our frames one by one instead of
a file, and when it renders, `shoot` puts the set in place first and keeps the picture.
"""
import importlib.util
import json
import math
import os
import shutil
import sys

import bpy
import numpy as np
from mathutils import Matrix
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
DUMP, FOLDER, WIDTH, HEIGHT = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
PART, PARTS = [int(n) for n in sys.argv[5].split("/")]
SAND, WOOD, PAINT, SHADOW = (0.72, 0.60, 0.40), (0.30, 0.17, 0.09), (0.85, 0.82, 0.74), (0.45, 0.35, 0.22)
DOLL = {"Head": (0.80, 0.56, 0.40), "Hand": (0.80, 0.56, 0.40), "Arm": (0.20, 0.32, 0.55), "UpperTorso": (0.20, 0.32, 0.55)}
TROUSERS = (0.10, 0.11, 0.15)
BRICKS, JOINT = [(0.46, 0.33, 0.26), (0.52, 0.38, 0.30), (0.42, 0.30, 0.25)], (0.60, 0.54, 0.46)
SUN = np.array([0.45, 0.8, 0.4]) / np.linalg.norm([0.45, 0.8, 0.4])
FONTS = ("/usr/share/fonts/opentype/inter/Inter-SemiBold.otf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
FONT = next((f for f in (os.environ.get("FONT"), *FONTS) if f and os.path.exists(f)), None)
CUBE = np.array([(x, y, z) for x in (-0.5, 0.5) for y in (-0.5, 0.5) for z in (-0.5, 0.5)])
SIDES = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]


class Done(Exception):
    """Stops the other script after the last frame, before it puts its contact sheet together."""


def blender(points):  # Roblox axes -> Blender axes
    points = np.asarray(points, float)
    return np.stack([points[..., 0], -points[..., 2], points[..., 1]], -1)


# ---------------------------------------------------------------------------- the set
def flat(material, colour=None):
    """Lit by one sun, without the grain of a real light. Without a colour: the one painted on each face."""
    material.use_nodes = True
    tree = material.node_tree
    tree.nodes.clear()
    new, link = tree.nodes.new, tree.links.new
    out, glow, normal, sun = new("ShaderNodeOutputMaterial"), new("ShaderNodeEmission"), new("ShaderNodeNewGeometry"), new("ShaderNodeVectorMath")
    sun.operation = "DOT_PRODUCT"
    sun.inputs[1].default_value = blender(SUN).tolist()
    light = new("ShaderNodeMapRange")
    light.inputs["To Min"].default_value = 0.55
    link(sun.inputs[0], normal.outputs["Normal"])
    link(light.inputs["Value"], sun.outputs["Value"])
    link(glow.inputs["Strength"], light.outputs["Result"])
    if colour:
        glow.inputs[0].default_value = colour
    else:
        paint = new("ShaderNodeAttribute")
        paint.attribute_name = "paint"
        link(glow.inputs[0], paint.outputs["Color"])
    link(out.inputs[0], glow.outputs[0])
    return material


def solid(name, boxes, material):
    """One object made of boxes: (3x4 matrix of the box, colour)."""
    points, faces, colours = [], [], []
    for matrix, colour in boxes:
        turn, place = matrix[:, :3], matrix[:, 3]
        first = len(points) * 8
        points.append(CUBE @ turn.T + place)
        for side in SIDES:
            faces.append([first + i for i in side])
            colours += [(*colour, 1)] * 4
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(blender(np.concatenate(points)).tolist(), [], faces)
    mesh.attributes.new("paint", "FLOAT_COLOR", "CORNER").data.foreach_set("color", np.array(colours).ravel())
    mesh.materials.append(material)
    item = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(item)
    return item


def box(x, y, z, w, h, d):
    return np.array([(w, 0, 0, x), (0, h, 0, y), (0, 0, d, z)], float)


def sand(material):
    """Grains and soft dunes: enough to feel the camera move."""
    tree = material.node_tree
    new, link = tree.nodes.new, tree.links.new
    place, mix = new("ShaderNodeNewGeometry"), new("ShaderNodeMath")
    mix.operation = "MULTIPLY_ADD"
    ramp = new("ShaderNodeValToRGB")
    for scale, slot in ((0.12, 0), (1.7, 2)):
        noise = new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = scale
        noise.inputs["Detail"].default_value = 2
        link(noise.inputs["Vector"], place.outputs["Position"])
        link(mix.inputs[slot], noise.outputs[0])
    mix.inputs[1].default_value = 0.8
    low, high = ramp.color_ramp.elements
    low.position, low.color = 0.6, (*[c * 0.78 for c in SAND], 1)
    high.position, high.color = 1.15, (*[min(c * 1.15, 1) for c in SAND], 1)
    link(ramp.inputs[0], mix.outputs[0])
    link(next(n for n in tree.nodes if n.type == "EMISSION").inputs[0], ramp.outputs[0])


def bricks(wall):
    """A wall that faces the one who strikes it, in rows of bricks 4 studs long and 1.5 high."""
    boxes, tall, wide = [(box(0, wall["top"] / 2, wall["z"] - 1.15, 2 * wall["half"], wall["top"], 2), JOINT)], 1.5, 4
    for row in range(round(wall["top"] / tall)):
        at = -wall["half"] - (row % 2) * wide / 2
        n = row
        while at < wall["half"] - 0.01:
            low, high = max(at, -wall["half"]), min(at + wide, wall["half"])
            boxes.append((box((low + high) / 2, (row + 0.5) * tall, wall["z"] - 1, high - low - 0.12, tall - 0.12, 2), BRICKS[n * 7 % 3]))
            at, n = at + wide, n + 1
    return boxes


class Stage:
    def __init__(self, doll, posts, count, wall=None, shirt=None):
        paint = flat(bpy.data.materials.new("paint"))
        if not posts:  # around the transformation; the outer ones stand at the edge of the aura (35 studs)
            angles = [(radius, turn + i * math.tau / 6) for i in range(6) for radius, turn in ((22, 0.9), (35, 0.37))]
            posts = [(radius * math.sin(a), radius * math.cos(a)) for radius, a in angles]
        # 6 studs high, one colour per stud
        solid("posts", [(box(x, n + 0.5, z, 0.7, 1, 0.7), PAINT if n % 2 else WOOD) for x, z in posts for n in range(6)], paint)
        if wall:
            solid("wall", bricks(wall), paint)
        boxes = []
        for name, matrix in doll.items():
            colour = next((c for key, c in DOLL.items() if key in name), TROUSERS)
            if shirt and name.endswith(("Arm", "UpperTorso")):
                colour = shirt
            boxes.append((np.array(matrix).reshape(3, 4), colour))
        self.dolls = [solid("doll", boxes, paint) for _ in range(count)]
        self.shadows = [self.shadow() for _ in range(count + 1)]

    def shadow(self):
        mesh = bpy.data.meshes.new("shadow")
        ring = [(math.cos(a), math.sin(a), 0) for a in np.linspace(0, math.tau, 25)[:-1]]
        mesh.from_pydata(ring, [], [tuple(range(24))])
        material = bpy.data.materials.new("shadow")
        material.use_nodes = True
        tree = material.node_tree
        tree.nodes.clear()
        out, glow = tree.nodes.new("ShaderNodeOutputMaterial"), tree.nodes.new("ShaderNodeEmission")
        glow.inputs[0].default_value = (*SHADOW, 1)
        tree.links.new(out.inputs[0], glow.outputs[0])
        mesh.materials.append(material)
        item = bpy.data.objects.new("shadow", mesh)
        bpy.context.scene.collection.objects.link(item)
        return item

    def place(self, frame):
        spots = []
        for item, m in zip(self.dolls, frame["dolls"]):
            m = np.array(m).reshape(3, 4)
            move = np.eye(4)
            move[:3] = m
            axes = np.array([(1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)], float)
            item.matrix_world = Matrix((axes @ move @ axes.T).tolist())
            centre = m @ (0, 3, 0, 1)
            spots.append((centre[0], centre[2], 1.3, centre[1] - 1))
        at = frame["at"]
        spots.append((at[0], at[2], 2.1 if frame["seen"] else 1.2, at[1]))
        for item, (x, z, size, height) in zip(self.shadows, spots):
            size *= max(1 - 0.08 * max(height, 0), 0.3)
            item.matrix_world = Matrix.Translation((x, -z, -0.004)) @ Matrix.Scale(size, 4)


# ---------------------------------------------------------------------------- frames
def calm(done):
    """The boxes of the avatar get the light of the set."""
    for material in bpy.data.materials:
        if material.name.startswith(("box_", "mouth")) and material not in done:
            done.add(material)
            flat(material, tuple(material.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value))


def visible(frame):
    """Leaves out the particles that are behind the camera, beside the picture or too faint to be seen."""
    c = np.array(frame["camera"])
    eye, turn = c[:3], c[3:].reshape(3, 3)
    tall = math.tan(math.radians(frame["fov"]) / 2)
    wide = tall * WIDTH / HEIGHT
    kept = []
    for q in frame["particles"]:
        x, y, z = (np.array(q["at"]) - eye) @ turn
        reach = q["size"] * 0.75
        depth = -z + reach
        if q["alpha"] > 0.01 and depth > 0.1 and abs(x) < wide * depth + reach * 1.5 and abs(y) < tall * depth + reach * 1.5:
            kept.append(q)
    return kept


def finish(source, goal, frame):
    """Writes the caption at the bottom left, and keeps the picture."""
    if "caption" not in frame:
        return shutil.copyfile(source, goal)
    text, strength = frame["caption"]
    picture = Image.open(source).convert("RGBA")
    layer = Image.new("RGBA", picture.size, (0, 0, 0, 0))
    size = HEIGHT / 18
    font = ImageFont.truetype(FONT, round(size)) if FONT else ImageFont.load_default(round(size))
    at, edge = (round(0.9 * size), HEIGHT - round(0.9 * size)), max(round(size / 12), 1)
    ImageDraw.Draw(layer).text(at, text, font=font, anchor="ls", fill=(255, 255, 255, round(255 * strength)),
                               stroke_width=edge, stroke_fill=(20, 16, 24, round(220 * strength)))
    Image.alpha_composite(picture, layer).convert("RGB").save(goal, compress_level=1)


def main():
    with open(DUMP) as file:
        data = json.load(file)
    numbered = list(enumerate(data["frames"]))[::int(os.environ.get("EACH", 1))][PART::PARTS]
    numbered = [(n, f) for n, f in numbered if not os.path.exists(os.path.join(FOLDER, f"{n:05d}.png"))]  # goes on where it stopped
    if not numbered:  # fewer pictures than processes, or all drawn before
        return
    os.makedirs(FOLDER, exist_ok=True)
    work = os.path.join(FOLDER, f"part{PART}")
    current, calmed = {}, set()

    def feed():
        for number, frame in numbered:
            frame["particles"] = visible(frame)
            current.update(number=number, frame=frame)
            yield frame
        raise Done

    def shoot(**_):
        scene, frame = bpy.context.scene, current["frame"]
        if "stage" not in current:
            current["stage"] = Stage(data["doll"], data["posts"], len(frame["dolls"]), data.get("wall"), data.get("shirt"))
            sand(bpy.data.objects["fx"].data.materials[0])
            scene.camera.data.clip_end = 2000
            scene.render.resolution_x, scene.render.resolution_y = WIDTH, HEIGHT
            scene.render.threads = int(os.environ.get("CORES", 1))
            # Followed to the end, the layers of smoke give no grain: a few samples are then enough for clean edges.
            scene.cycles.samples = int(os.environ.get("SAMPLES", 5))
            scene.cycles.min_transparent_bounces = 16
            scene.render.image_settings.compression = 10
            scene.render.image_settings.color_mode = "RGB"
        current["stage"].place(frame)
        calm(calmed)
        ops.render.render(write_still=True)
        finish(scene.render.filepath, os.path.join(FOLDER, f"{current['number']:05d}.png"), frame)

    ops = bpy.ops

    class Ops:
        render = type("render", (), {"render": staticmethod(shoot)})

        def __getattr__(self, name):
            return getattr(ops, name)

    bpy.ops = Ops()
    json.load = lambda file: {"frames": feed()}
    script = os.path.join(HERE, "../preview_fx/render.py")
    sys.argv = [script, DUMP, work, "1", str(WIDTH)]
    spec = importlib.util.spec_from_file_location("effects", script)
    try:
        spec.loader.exec_module(importlib.util.module_from_spec(spec))
    except Done:
        os.remove(work + ".tmp.png")


main()
