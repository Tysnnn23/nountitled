"""Maps src/ to Roblox instances (Rojo naming): X.luau ModuleScript, X.server.luau Script, X.client.luau LocalScript, folder with init.* = that script with children,
X.tool/ = Tool, X.remote = RemoteEvent, init.meta.json = properties of its folder (read by build_place.py).  python3 sourcemap.py  writes sourcemap.json for luau-lsp; tree() is used by the place builder."""
import os, json, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); SRC = os.path.join(ROOT, "src")
SERVICES = {"ReplicatedStorage": ["ReplicatedStorage"], "ServerScriptService": ["ServerScriptService"], "ServerStorage": ["ServerStorage"], "StarterPack": ["StarterPack"], "StarterPlayerScripts": ["StarterPlayer", "StarterPlayerScripts"]}
KIND = ((".server.luau", "Script"), (".client.luau", "LocalScript"), (".luau", "ModuleScript"), (".remote", "RemoteEvent"))
def node(path):
    b = os.path.basename(path)
    if os.path.isdir(path):
        kids = sorted(os.listdir(path)); init = next((k for k in kids if k.startswith("init.") and k.endswith(".luau")), None); meta = "init.meta.json" if "init.meta.json" in kids else None; n = dict(name=b[:-5] if b.endswith(".tool") else b, className="Tool" if b.endswith(".tool") else "Folder", children=[])
        if init: n["className"] = next(c for s, c in KIND if init.endswith(s)); n["filePaths"] = [os.path.relpath(os.path.join(path, init), ROOT)]
        if meta: n["filePaths"] = n.get("filePaths", []) + [os.path.relpath(os.path.join(path, meta), ROOT)]
        n["children"] = [x for x in (node(os.path.join(path, k)) for k in kids if k != init) if x]; return n
    for s, c in KIND:
        if b.endswith(s): return dict(name=b[:-len(s)], className=c, filePaths=[os.path.relpath(path, ROOT)], children=[])
def tree(): return {k: node(os.path.join(SRC, k))["children"] for k in SERVICES if os.path.isdir(os.path.join(SRC, k))}
if __name__ == "__main__":
    root = dict(name="PieceBattleground", className="DataModel", children=[])
    for k, kids in tree().items():
        at = root
        for s in SERVICES[k]:
            n = next((c for c in at["children"] if c["name"] == s), None)
            if not n: n = dict(name=s, className=s, children=[]); at["children"].append(n)
            at = n
        at["children"] += kids
    json.dump(root, open(os.path.join(ROOT, "sourcemap.json"), "w"), indent=1); print("sourcemap ok")
