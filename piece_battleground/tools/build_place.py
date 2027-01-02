#!/usr/bin/env python3
"""Builds the playable place:  python3 tools/build_place.py   (one command: builds, then runs verify_place.py)

Reads the original .rbxl (never modified) and src/ (through sourcemap.tree()), and writes PieceBattleground_Ile_Transformation.rbxl.
New instances are APPENDED at the binary level: chunks of classes that gain nothing are copied as they are, the others keep every old
value and receive one more value per new instance. Nothing is interpreted, so unknown or recent properties cannot be lost.
Format: https://dom.rojo.space/binary.html

Properties: X/init.meta.json next to init.*.luau or inside X.tool/, or X.meta.json next to X.luau:
  {"properties": {"ToolTip": "...", "RequiresHandle": false, "RunContext": 0, "TextureId": "rbxassetid://1", "Size": {"Float32": 1}}}
Options: --original FILE  --out FILE  --root FOLDER (contains src/)  --no-verify
"""
import argparse, hashlib, json, os, struct, subprocess, sys, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SCRATCH = os.environ.get("SCRATCH", "/tmp/claude-0/s/791550625914/scratchpad")
ORIGINAL = os.environ.get("ORIGINAL_PLACE", os.path.join(SCRATCH, "game/original.rbxl"))
OUTPUT = os.path.join(ROOT, "PieceBattleground_Ile_Transformation.rbxl")

def need_zstd():
    """zstandard is the only dependency; when it is missing, run again with the virtual environment that has it."""
    try:
        import zstandard; return zstandard
    except ImportError:
        venv = os.environ.get("RBXL_PYTHON", os.path.join(SCRATCH, "venv/bin/python"))
        if os.path.exists(venv) and os.path.realpath(sys.prefix) != os.path.realpath(os.path.dirname(os.path.dirname(venv))):
            os.execv(venv, [venv] + sys.argv)
        sys.exit("Python module 'zstandard' is missing:  pip install zstandard  (or set RBXL_PYTHON)")

# ---- value types -------------------------------------------------------------------------------------------------------------
STRING, BOOL, INT32, FLOAT32, FLOAT64, COLOR3, VECTOR3, ENUM, REF, INT64, SHARED, BYTECODE, UNIQUE, CAPS, CONTENT = 1, 2, 3, 4, 5, 12, 14, 18, 19, 27, 28, 29, 31, 33, 34
TYPE_NAMES = {"String": STRING, "Bool": BOOL, "Int32": INT32, "Float32": FLOAT32, "Float64": FLOAT64, "Color3": COLOR3, "Vector3": VECTOR3, "Enum": ENUM, "Int64": INT64}
WIDTH = {BOOL: 1, INT32: 4, FLOAT32: 4, COLOR3: 12, VECTOR3: 12, ENUM: 4, INT64: 8, SHARED: 4, UNIQUE: 16, CAPS: 8}  # stored as byte planes

def zigzag(v, bits): return ((v << 1) ^ (v >> (bits - 1))) & ((1 << bits) - 1)
def float32(v):
    u, = struct.unpack(">I", struct.pack(">f", v)); return struct.pack(">I", ((u << 1) | (u >> 31)) & 0xFFFFFFFF)  # sign bit last
def text(v): v = v if isinstance(v, bytes) else v.encode("utf-8"); return struct.pack("<I", len(v)) + v
ENCODE = {
    BOOL: lambda v: b"\1" if v else b"\0", INT32: lambda v: struct.pack(">I", zigzag(v, 32)), ENUM: lambda v: struct.pack(">I", v),
    INT64: lambda v: struct.pack(">Q", zigzag(v, 64)), CAPS: lambda v: struct.pack(">Q", zigzag(v, 64)), SHARED: lambda v: struct.pack(">I", v),
    FLOAT32: float32, COLOR3: lambda v: b"".join(map(float32, v)), VECTOR3: lambda v: b"".join(map(float32, v)), UNIQUE: lambda v: v,
}
ZERO = {STRING: b"", BYTECODE: b"", BOOL: False, INT32: 0, FLOAT32: 0.0, FLOAT64: 0.0, COLOR3: (0, 0, 0), VECTOR3: (0, 0, 0), ENUM: 0, INT64: 0, SHARED: 0, CAPS: 0, CONTENT: None, REF: -1}

def add_planes(old, n, width, rows):
    """Byte planes: byte j of every value, then byte j+1... Each old plane is kept and the new bytes follow it."""
    assert len(old) == n * width, "unexpected length of a property"
    return b"".join(old[j * n:(j + 1) * n] + bytes(r[j] for r in rows) for j in range(width))
def read_refs(raw, n):
    out, a = [], 0
    for i in range(n):
        x = raw[i] << 24 | raw[i + n] << 16 | raw[i + 2 * n] << 8 | raw[i + 3 * n]; a += (x >> 1) ^ -(x & 1); out.append(a)
    return out
def add_refs(old, n, new):
    last = read_refs(old, n)[-1] if n else 0; rows = []
    for v in new: rows.append(struct.pack(">I", zigzag(v - last, 32))); last = v
    return add_planes(old, n, 4, rows)
def add_content(old, n, new):
    assert all(v is None for v in new), "Content values are only supported through the matching text property (TextureId...)"
    return add_planes(old[:4 * n], n, 4, [b"\0\0\0\0"] * len(new)) + old[4 * n:]
def add_values(kind, old, n, new):
    if kind in (STRING, BYTECODE): return old + b"".join(map(text, new))
    if kind in WIDTH: return add_planes(old, n, WIDTH[kind], [ENCODE[kind](v) for v in new])
    if kind == FLOAT64: return old + b"".join(struct.pack("<d", v) for v in new)
    if kind == REF: return add_refs(old, n, new)
    if kind == CONTENT: return add_content(old, n, new)
    raise SystemExit(f"Property type {kind} is not supported for an added instance")

# ---- the file ----------------------------------------------------------------------------------------------------------------
class Place:
    def __init__(self, path):
        self.zstd = need_zstd(); data = open(path, "rb").read()
        assert data[:16] == b"<roblox!\x89\xff\r\n\x1a\n\0\0", "not a binary Roblox place"
        self.head = bytearray(data[:32]); self.chunks = []; p = 32  # chunk = [name, stored bytes, content or None when only copied]
        while p < len(data):
            name, packed, size, _ = struct.unpack_from("<4sIII", data, p); end = p + 16 + (packed or size); self.chunks.append([name, data[p:end], None]); p = end
            if name == b"END\0": break
        assert p == len(data) and self.chunks[-1][0] == b"END\0", "damaged file"
        self.classes, self.refs, self.index, self.props, self.parents = {}, {}, {}, {}, {}
        for i, (name, _, _) in enumerate(self.chunks):
            if name == b"INST":
                d = self.content(i); cid, n = struct.unpack_from("<II", d); cname = d[8:8 + n].decode(); service = d[8 + n]; count, = struct.unpack_from("<I", d, 9 + n)
                self.classes[cname] = cid; self.refs[cid] = read_refs(d[13 + n:], count); self.index[cid] = (i, service)
            elif name == b"PROP":
                d = self.content(i); cid, n = struct.unpack_from("<II", d); self.props.setdefault(cid, {})[d[8:8 + n].decode()] = i
            elif name == b"PRNT":
                d = self.content(i); n, = struct.unpack_from("<I", d, 1); self.prnt = i; self.order = read_refs(d[5:], n); self.parents = dict(zip(self.order, read_refs(d[5 + 4 * n:], n)))
            elif name == b"SSTR":
                d = self.content(i); assert struct.unpack_from("<I", d, 24)[0] == 0, "the first shared string is not the empty one"
        assert struct.unpack_from("<II", self.head, 16) == (len(self.classes), len(self.order)), "header counts do not match"

    def content(self, i):
        name, raw, _ = self.chunks[i]; _, packed, size, _ = struct.unpack_from("<4sIII", raw); body = raw[16:]
        if packed == 0: return body
        if body[:4] == b"\x28\xb5\x2f\xfd": return self.zstd.ZstdDecompressor().decompress(body, max_output_size=size)
        import lz4.block; return lz4.block.decompress(body, uncompressed_size=size)
    def pack(self, name, body):
        small = self.zstd.ZstdCompressor(level=19).compress(body); return [name, struct.pack("<4sIII", name, len(small), len(body), 0) + small, None]
    def prop(self, cid, pname):
        """(type, raw values) of one property."""
        d = self.content(self.props[cid][pname]); p = 8 + len(pname.encode()); return d[p], d[p + 1:]
    def strings(self, cid, pname):
        _, d = self.prop(cid, pname); out = []; p = 0
        for _ in self.refs[cid]: n, = struct.unpack_from("<I", d, p); out.append(d[p + 4:p + 4 + n]); p += 4 + n
        return out
    def find(self, path):
        """Referent of an existing instance, from the class names of services and StarterPlayerScripts."""
        at = -1
        for cname in path:
            at = next((r for r in self.refs.get(self.classes.get(cname), []) if self.parents[r] == at), None)
            if at is None: sys.exit(f"{'.'.join(path)} does not exist in the original place")
        return at

# ---- the new instances -------------------------------------------------------------------------------------------------------
class New:
    def __init__(self, node, parent, path): self.name, self.cls, self.parent, self.path, self.ref, self.values, self.node = node["name"], node["className"], parent, path, None, {}, node

KNOWN = {"ToolTip": STRING, "TextureId": STRING, "RequiresHandle": BOOL, "CanBeDropped": BOOL, "ManualActivationOnly": BOOL, "Enabled": BOOL, "Disabled": BOOL, "RunContext": ENUM, "ModelStreamingMode": ENUM, "LevelOfDetail": ENUM}

def read_properties(item, root):
    """File content + meta.json of one source node -> {property: (type or None, value)}."""
    files = [os.path.join(root, f) for f in item.node.get("filePaths", [])]; out = {}; metas = [f for f in files if f.endswith(".json")]
    for f in files:
        if f.endswith(".luau"):
            source = open(f, "rb").read(); source.decode("utf-8"); out["Source"] = (STRING, source)
            if len(source) > 199999: print(f"  warning: {f} is longer than the 199,999 characters Studio can edit")
            side = f.replace(".server.luau", "").replace(".client.luau", "").replace(".luau", "") + ".meta.json"
            if not os.path.basename(f).startswith("init.") and os.path.exists(side): metas.append(side)
    if item.cls == "Tool": out.update(RequiresHandle=(BOOL, False), CanBeDropped=(BOOL, False))  # an ability, not an object
    for f in metas:
        meta = json.load(open(f, encoding="utf-8")); extra = set(meta) - {"properties"}
        if extra: sys.exit(f"{f}: only \"properties\" is supported, found {sorted(extra)}")
        for k, v in meta.get("properties", {}).items():
            kind = KNOWN.get(k)
            if isinstance(v, dict):
                (kind_name, v), = v.items(); kind = TYPE_NAMES.get(kind_name) or sys.exit(f"{f}: unknown type {kind_name}")
            elif isinstance(v, bool): kind = BOOL
            elif isinstance(v, str): kind = STRING
            elif isinstance(v, (int, float)) and kind is None: pass  # decided by the class already in the file, see add_class
            elif kind is None: sys.exit(f"{f}: cannot guess the type of {k}, write {{\"Vector3\": [...]}} for example")
            if k == "Enabled" and item.cls in ("Script", "LocalScript"): k, v = "Disabled", not v  # the file stores the opposite
            out[k] = (kind, v)
    return out

def collect(nodes, parent, path, out):
    names = set()
    for node in nodes:
        full = path + "." + node["name"]
        if node["name"] in names: sys.exit(f"two instances are called {full}")
        names.add(node["name"]); item = New(node, parent, full); out.append(item); collect(node["children"], item, full, out)
    return out

def build(original, output, root):
    sys.path.insert(0, HERE); import sourcemap
    sourcemap.ROOT, sourcemap.SRC = root, os.path.join(root, "src"); place = Place(original); items = []
    names = {r: n for cid in place.refs for r, n in zip(place.refs[cid], place.strings(cid, "Name"))}; taken = {(p, names[r]) for r, p in place.parents.items()}
    for service, kids in sourcemap.tree().items():
        at = place.find(sourcemap.SERVICES[service]); mine = collect(kids, at, ".".join(sourcemap.SERVICES[service]), []); items += mine
        for it in mine:
            if it.parent == at and (at, it.name.encode()) in taken: sys.exit(f"{it.path} already exists in the original place: nothing was written")
    if not items: sys.exit("nothing to add: src/ is empty")
    old_total = len(place.order)
    for i, it in enumerate(items): it.ref = old_total + i; it.values = read_properties(it, root)

    # Identity: index after the highest one of the file, and a session of its own (time, random) so a UniqueId can never meet another one.
    used = set()
    for cid, props in place.props.items():
        for p in props:
            kind, raw = place.prop(cid, p)
            if kind == UNIQUE: n = len(place.refs[cid]); used |= {bytes(raw[i::n]) for i in range(n)}
    top = max(int.from_bytes(u[:4], "big") for u in used); when = max(int.from_bytes(u[4:8], "big") for u in used) + 3600
    session = struct.pack(">I", when) + struct.pack(">Q", (int.from_bytes(hashlib.sha256(b"piece battleground transformation").digest()[:8], "big") >> 2) << 1)
    for i, it in enumerate(items):
        uid = struct.pack(">I", top + 1 + i) + session; assert uid not in used; used.add(uid)
        it.values.update(Name=(STRING, it.name), UniqueId=(UNIQUE, uid), HistoryId=(UNIQUE, bytes(16)), SourceAssetId=(INT64, -1), ScriptGuid=(STRING, "{" + str(uuid.uuid5(uuid.NAMESPACE_URL, "piece-battleground/" + it.path)).upper() + "}"))

    by_class = {}
    for it in items: by_class.setdefault(it.cls, []).append(it)
    new_inst, new_prop = [], []
    for cname, group in sorted(by_class.items()):
        add_class(place, cname, group, new_inst, new_prop)
    body = place.content(place.prnt); n = old_total; post = []
    def walk(parent):  # children first, as Studio writes them
        for it in items:
            if it.parent is parent or it.parent == parent and not isinstance(parent, New): walk(it); post.append(it)
    for at in dict.fromkeys(it.parent for it in items if not isinstance(it.parent, New)): walk(at)
    assert len(post) == len(items)
    body = body[:1] + struct.pack("<I", n + len(post)) + add_refs(body[5:5 + 4 * n], n, [it.ref for it in post]) + add_refs(body[5 + 4 * n:], n, [it.parent.ref if isinstance(it.parent, New) else it.parent for it in post])
    place.chunks[place.prnt] = place.pack(b"PRNT", body)
    last_inst = max(i for i, c in enumerate(place.chunks) if c[0] == b"INST"); chunks = place.chunks[:last_inst + 1] + new_inst + place.chunks[last_inst + 1:place.prnt] + new_prop + place.chunks[place.prnt:]
    struct.pack_into("<II", place.head, 16, len(place.classes), n + len(items))
    os.makedirs(os.path.dirname(os.path.abspath(output)), exist_ok=True); tmp = output + ".tmp"
    with open(tmp, "wb") as f: f.write(bytes(place.head)); f.writelines(c[1] for c in chunks)
    os.replace(tmp, output)
    print(f"original : {original}  ({old_total} instances, {os.path.getsize(original):,} bytes)")
    print(f"added    : {len(items)} instances  " + ", ".join(f"{len(g)} {c}" for c, g in sorted(by_class.items())))
    print(f"written  : {output}  ({os.path.getsize(output):,} bytes)")

def add_class(place, cname, group, new_inst, new_prop):
    k = len(group); refs = [it.ref for it in group]
    if cname in place.classes:  # one more value in every property chunk of the class
        cid = place.classes[cname]; n = len(place.refs[cid]); i, service = place.index[cid]; assert not service
        d = place.content(i); p = 9 + struct.unpack_from("<I", d, 4)[0]; place.chunks[i] = place.pack(b"INST", d[:p] + struct.pack("<I", n + k) + add_refs(d[p + 4:], n, refs))
        for pname, at in place.props[cid].items():
            kind, raw = place.prop(cid, pname); new = []
            for it in group:
                asked, v = it.values.get(pname, (kind, ZERO.get(kind)))
                if asked is not None and asked != kind and {asked, kind} != {STRING, BYTECODE}: sys.exit(f"{it.path}: {pname} has type {kind} in the place, not {asked}")
                new.append(v)
            d = place.content(at); head = len(d) - len(raw); place.chunks[at] = place.pack(b"PROP", d[:head] + add_values(kind, raw, n, new))
        present = set(place.props[cid])
    else:  # a class the place does not have yet: only what differs from the engine's defaults
        cid = max(place.refs) + 1; n = 0; place.classes[cname] = cid; place.refs[cid] = []; present = set()
        new_inst.append(place.pack(b"INST", struct.pack("<I", cid) + text(cname) + b"\0" + struct.pack("<I", k) + add_refs(b"", 0, refs)))
    for pname in sorted({p for it in group for p in it.values} - present):
        if pname == "ScriptGuid" and "Script" not in cname: continue
        if n: sys.exit(f"{cname}.{pname} is not stored by this place and has other instances: cannot set it safely")
        kinds = {it.values[pname][0] for it in group if pname in it.values}
        if len(kinds) != 1 or None in kinds: sys.exit(f"{cname}.{pname}: write the type, for example {{\"Float32\": 1}}")
        kind, = kinds; missing = [it.path for it in group if pname not in it.values]
        if missing: sys.exit(f"{cname}.{pname} is set on some instances only, add it to: {missing}")
        new_prop.append(place.pack(b"PROP", struct.pack("<I", cid) + text(pname) + bytes([kind]) + add_values(kind, b"", 0, [it.values[pname][1] for it in group])))

if __name__ == "__main__":
    a = argparse.ArgumentParser(description="Adds src/ to the original place"); a.add_argument("--original", default=ORIGINAL); a.add_argument("--out", default=OUTPUT); a.add_argument("--root", default=ROOT); a.add_argument("--no-verify", action="store_true")
    o = a.parse_args(); need_zstd(); build(o.original, o.out, os.path.abspath(o.root)); sys.stdout.flush()
    if not o.no_verify: sys.exit(subprocess.call([sys.executable, os.path.join(HERE, "verify_place.py"), "--original", o.original, "--result", o.out, "--root", os.path.abspath(o.root)]))
