#!/usr/bin/env python3
"""Proves that the built place still holds everything of the original, and that what was added is exactly src/.
  python3 tools/verify_place.py [--original FILE] [--result FILE] [--root FOLDER]
1. own decoder: every property of every original instance (class, parent, order among siblings included);
2. identity: unique ids, parents, header;
3. lune (independent reader, LUNE or the TOOLS folder): both places opened and compared value by value, scripts compared byte by byte with src/.
Exit code 0 only if everything is right. Shares no decoding code with build_place.py."""
import argparse, collections, json, os, shutil, struct, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
SCRATCH = os.environ.get("SCRATCH", "/tmp/claude-0/s/791550625914/scratchpad")
try: import zstandard
except ImportError:
    venv = os.environ.get("RBXL_PYTHON", os.path.join(SCRATCH, "venv/bin/python"))
    if os.path.exists(venv) and sys.executable != venv: os.execv(venv, [venv] + sys.argv)
    sys.exit("Python module 'zstandard' is missing:  pip install zstandard")

problems = []
def check(ok, message):
    if not ok: problems.append(message)
    return ok

class Reader:
    """Decodes the whole file; values[referent][property] = (type, bytes or number), old and new values compare with ==."""
    def __init__(self, path):
        data = open(path, "rb").read(); assert data[:16] == b"<roblox!\x89\xff\r\n\x1a\n\0\0"; self.declared = struct.unpack_from("<II", data, 16)
        self.cls, self.service, self.props, self.raw = {}, {}, collections.defaultdict(dict), []; p = 32; self.kept = bytearray(data[:32]); self.dropped = 0
        while True:
            name = data[p:p + 4].rstrip(b"\0").decode(); packed, size = struct.unpack_from("<II", data, p + 4); body = data[p + 16:p + 16 + (packed or size)]; d = body
            if packed: d = zstandard.ZstdDecompressor().decompress(body, max_output_size=size) if body[:4] == b"\x28\xb5\x2f\xfd" else __import__("lz4.block").block.decompress(body, uncompressed_size=size)
            assert len(d) == size, "chunk of the wrong length"; tags = False
            if name == "INST":
                cid, cname, q = self.head(d); n = struct.unpack_from("<I", d, q + 1)[0]; refs = self.refs(d[q + 5:q + 5 + 4 * n]); assert cid not in self.cls; self.cls[cid] = (cname, refs); self.service[cid] = d[q]
                assert len(d) == q + 5 + 4 * n + (n if d[q] else 0)
            elif name == "PROP":
                cid, pname, q = self.head(d); assert pname not in self.props[cid], f"{pname} twice"; self.props[cid][pname] = (d[q], d[q + 1:]); tags = pname == "Tags" and d[q] == 28
            elif name == "PRNT":
                n, = struct.unpack_from("<I", d, 1); self.order = self.refs(d[5:5 + 4 * n]); self.parent = dict(zip(self.order, self.refs(d[5 + 4 * n:]))); assert len(d) == 5 + 8 * n
            else: self.raw.append((name, d))
            if tags: self.dropped += 1
            else: self.kept += data[p:p + 16 + len(body)]
            p += 16 + len(body)
            if name == "END": break
        assert p == len(data), "bytes after the end"
        self.class_of = {r: c for c, (_, refs) in self.cls.items() for r in refs}
    @staticmethod
    def head(d): n, = struct.unpack_from("<I", d, 4); return struct.unpack_from("<I", d)[0], d[8:8 + n].decode(), 8 + n
    @staticmethod
    def refs(d):
        n = len(d) // 4; out = []; total = 0
        for a in zip(d[:n], d[n:2 * n], d[2 * n:3 * n], d[3 * n:]): v = int.from_bytes(bytes(a), "big"); total += v // 2 if v % 2 == 0 else -(v + 1) // 2; out.append(total)
        return out
    def values(self, cid, pname):
        """One comparable value per instance."""
        kind, d = self.props[cid][pname]; n = len(self.cls[cid][1]); width = {2: 1, 3: 4, 4: 4, 6: 8, 7: 16, 9: 1, 10: 1, 11: 4, 12: 12, 13: 8, 14: 12, 18: 4, 26: 3, 27: 8, 28: 4, 31: 16, 33: 8}.get(kind)
        if width: assert len(d) == n * width, f"{pname}: length"; return [d[i::n] for i in range(n)]
        if kind in (1, 29):
            out = []; p = 0
            for _ in range(n): k, = struct.unpack_from("<I", d, p); out.append(d[p + 4:p + 4 + k]); p += 4 + k
            assert p == len(d), f"{pname}: length"; return out
        if kind == 5: assert len(d) == 8 * n; return [d[8 * i:8 * i + 8] for i in range(n)]
        if kind == 19: assert len(d) == 4 * n; return self.refs(d)
        if kind == 34:
            sources = [d[i:4 * n:n] for i in range(n)]; p = 4 * n; lists = []; k, = struct.unpack_from("<I", d, p); p += 4
            for _ in range(k): m, = struct.unpack_from("<I", d, p); lists.append(d[p + 4:p + 4 + m]); p += 4 + m
            uris = iter(lists); rest = d[p:]; check(rest == bytes(8) , f"{pname}: object content"); return [(s, next(uris) if s == b"\0\0\0\2" else None) for s in sources]
        raise NotImplementedError(f"{pname}: type {kind}")

def compare(a, b):
    """a = original, b = result."""
    check(a.raw == b.raw, "META/SSTR/END chunks changed"); same_raw = decoded = values = 0
    check(b.declared == (len(b.cls), len(b.order)), f"header says {b.declared}, the file holds {len(b.cls)} classes and {len(b.order)} instances")
    for cid, (cname, refs) in a.cls.items():
        if not check(cid in b.cls and b.cls[cid][0] == cname, f"class {cname} is missing"): continue
        n = len(refs); mine = b.cls[cid][1]; check(mine[:n] == refs, f"{cname}: instances changed"); check(a.service[cid] == b.service[cid], f"{cname}: service flag")
        check(set(a.props[cid]) == set(b.props[cid]), f"{cname}: list of properties changed")
        for pname, old in a.props[cid].items():
            new = b.props[cid].get(pname)
            if new is None: continue
            values += n; check(old[0] == new[0], f"{cname}.{pname}: type changed")
            if len(mine) == n: same_raw += 1; check(old[1] == new[1], f"{cname}.{pname}: bytes changed")
            else: decoded += 1; check(a.values(cid, pname) == b.values(cid, pname)[:n], f"{cname}.{pname}: old values changed")
    check(b.order[:len(a.order)] == a.order, "order of the original instances changed"); moved = [r for r in a.order if b.parent.get(r) != a.parent[r]]; check(not moved, f"{len(moved)} original instances changed parent")
    print(f"[1] {len(a.order)} original instances, {sum(map(len, a.props.values()))} properties, {values:,} values: " + ("identical" if not problems else "DIFFERENT") + f" ({same_raw} byte for byte, {decoded} decoded in the extended classes)")

def names(r):
    out = {}
    for cid, (_, refs) in r.cls.items(): out.update(zip(refs, (v.decode() for v in r.values(cid, "Name"))))
    return out
def added(a, b):
    nm = names(b); old = set(a.order); out = {}
    def path(r):
        parts = []
        seen = set()
        while r != -1: assert r not in seen and r in nm, "broken parent chain"; seen.add(r); parts.append(nm[r]); r = b.parent[r]
        return ".".join(reversed(parts))
    for r in b.order:
        if r in old: continue
        check(b.parent[r] != -1, f"{nm[r]} has no parent"); p = path(r); check(p not in out, f"{p} exists twice"); cid = b.class_of[r]; i = b.cls[cid][1].index(r)
        out[p] = dict(cls=b.cls[cid][0], values={k: (b.props[cid][k][0], b.values(cid, k)[i]) for k in b.props[cid]})
    check(len(set(b.order)) == len(b.order) == len(b.class_of), "duplicated referents"); ids = collections.Counter(); guids = collections.Counter()
    for cid in b.cls:
        ids.update(b.values(cid, "UniqueId")) if "UniqueId" in b.props[cid] else check(False, f"{b.cls[cid][0]} without UniqueId")
        if "ScriptGuid" in b.props[cid]: guids.update(v for v in b.values(cid, "ScriptGuid") if v)
    check(max(ids.values()) == 1 and bytes(16) not in ids, "a UniqueId is used twice or empty"); check(max(guids.values()) == 1, "a ScriptGuid is used twice")
    print(f"[2] {len(out)} instances added, {len(ids)} unique ids all different, header {b.declared[0]} classes / {b.declared[1]} instances")
    return out

def expected(root):
    """What src/ asks for: {path: (class, source or None, properties of its meta.json)}."""
    sys.path.insert(0, HERE); import sourcemap; sourcemap.ROOT, sourcemap.SRC = root, os.path.join(root, "src"); out = {}
    def walk(nodes, at):
        for n in nodes:
            p = at + "." + n["name"]; f = next((f for f in n.get("filePaths", []) if f.endswith(".luau")), None); meta = next((f for f in n.get("filePaths", []) if f.endswith(".json")), None)
            out[p] = (n["className"], open(os.path.join(root, f), "rb").read() if f else None, json.load(open(os.path.join(root, meta), encoding="utf-8")).get("properties", {}) if meta else {}); walk(n["children"], p)
    for k, kids in sourcemap.tree().items(): walk(kids, ".".join(sourcemap.SERVICES[k]))
    return out
def against_sources(found, want):
    for p in sorted(set(found) | set(want)):
        if not check(p in found, f"{p} is in src/ but not in the place (built before the last change?)") or not check(p in want, f"{p} is in the place but not in src/"): continue
        check(found[p]["cls"] == want[p][0], f"{p}: class {found[p]['cls']} instead of {want[p][0]}"); source = found[p]["values"].get("Source", (0, None))[1]; check(source == want[p][1], f"{p}: source differs from the file")
        for k, v in want[p][2].items():
            if isinstance(v, (str, bool)) and k != "Enabled": check(found[p]["values"].get(k) == ((1, v.encode()) if isinstance(v, str) else (2, bytes([v]))), f"{p}: {k} is not {v!r}")
        if found[p]["cls"] in ("Script", "LocalScript"): v = found[p]["values"]; flags = " ".join(f"{k}={v[k][1].hex().lstrip('0') or 0}" for k in ("Disabled", "RunContext"))
        elif found[p]["cls"] == "Tool": v = found[p]["values"]; flags = " ".join(f"{k}={(x.decode() if t == 1 else x.hex().lstrip('0') or 0)!s}" for k, (t, x) in sorted(v.items()) if k not in ("Name", "UniqueId", "HistoryId", "SourceAssetId"))
        else: flags = ""
        print(f"      {p}  [{found[p]['cls']}]" + (f"  {len(source):,} bytes" if source is not None else "") + ("  " + flags if flags else ""))

def with_lune(a, b, want):
    lune = os.environ.get("LUNE", os.path.join(os.environ.get("TOOLS", os.path.join(SCRATCH, "tools")), "lune"))
    if not os.path.exists(lune): lune = shutil.which("lune")
    if not check(lune, "lune not found: set LUNE"): return
    with tempfile.TemporaryDirectory() as tmp:
        for n, r in (("old", a), ("new", b)): open(f"{tmp}/{n}.rbxl", "wb").write(bytes(r.kept))  # without the Tags property, the only thing lune cannot read
        run = subprocess.run([lune, "run", os.path.join(HERE, "verify_place.luau"), f"{tmp}/old.rbxl", f"{tmp}/new.rbxl", f"{tmp}/out.json"], capture_output=True, text=True)
        if not check(run.returncode == 0, "lune failed: " + (run.stderr or run.stdout)[-800:]): return
        res = json.load(open(f"{tmp}/out.json"))
    for x in list(res["differences"] or [])[:20]: check(False, "lune: " + x)
    check(res["differenceCount"] == 0, f"lune: {res['differenceCount']} differences"); check(res["instances"] == len(a.order), f"lune compared {res['instances']} instances instead of {len(a.order)}")
    got = {x["path"]: x for x in res["added"]}; check(set(got) == set(want), f"lune: added instances differ from src/: {sorted(set(got) ^ set(want))[:5]}"); scripts = 0
    for p, (cname, source, _) in want.items():
        if p not in got: continue
        check(got[p]["class"] == cname, f"lune: class of {p}")
        if source is not None: scripts += 1; check(got[p].get("source", "").encode() == source, f"lune: source of {p} differs from the file")
    print(f"[3] lune opened both places (only Tags removed, {b.dropped} chunks): {res['instances']} instances and {res['values']:,} values compared, {res['differenceCount']} differences; {scripts} scripts identical to src/")

if __name__ == "__main__":
    p = argparse.ArgumentParser(description="Checks the built place"); p.add_argument("--original", default=os.environ.get("ORIGINAL_PLACE", os.path.join(SCRATCH, "game/original.rbxl"))); p.add_argument("--result", default=os.path.join(ROOT, "PieceBattleground_Ile_Transformation.rbxl")); p.add_argument("--root", default=ROOT); p.add_argument("--no-lune", action="store_true"); o = p.parse_args()
    a, b = Reader(o.original), Reader(o.result); compare(a, b); found = added(a, b); want = expected(os.path.abspath(o.root)); against_sources(found, want)
    if not o.no_lune: with_lune(a, b, want)
    for x in problems[:30]: print("  PROBLEM:", x)
    print("RESULT: " + (f"{len(problems)} problem(s)" if problems else "OK, the original content is intact and the added content is exactly src/")); sys.exit(1 if problems else 0)
