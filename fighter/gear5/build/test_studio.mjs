// Runs the real Installer.lua, the module and the client script in Luau against a small fake Studio with true CFrame maths.
//   node test_studio.mjs <luau-web dir> <Installer.lua> <check.json>
import fs from "fs"; import {createRequire} from "module"; import {pathToFileURL} from "url"; import path from "path";
const [,, dir, inst, js] = process.argv; const {LuauState} = await import(pathToFileURL(createRequire(path.resolve(dir) + "/").resolve("luau-web")).href);
const src = fs.readFileSync(inst, "utf8"), J = JSON.parse(fs.readFileSync(js, "utf8"));
const v = a => `Vector3.new(${a.join(",")})`, tab = (o, f) => "{" + Object.entries(o).map(([k, x]) => `["${k}"]=${f(x)}`).join(",") + "}";
const mock = String.raw`
local V={} V.__index=function(a,k) if k=="Magnitude" then return math.sqrt(a.X^2+a.Y^2+a.Z^2) elseif k=="Unit" then return a/a.Magnitude end return V[k] end
Vector3={new=function(x,y,z) return setmetatable({X=x or 0,Y=y or 0,Z=z or 0},V) end}
V.__add=function(a,b) return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end V.__sub=function(a,b) return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
V.__mul=function(a,b) if type(a)=="number" then a,b=b,a end if type(b)=="number" then return Vector3.new(a.X*b,a.Y*b,a.Z*b) end return Vector3.new(a.X*b.X,a.Y*b.Y,a.Z*b.Z) end
V.__div=function(a,b) return Vector3.new(a.X/b,a.Y/b,a.Z/b) end V.__unm=function(a) return a*-1 end
function V.Dot(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end function V.Cross(a,b) return Vector3.new(a.Y*b.Z-a.Z*b.Y,a.Z*b.X-a.X*b.Z,a.X*b.Y-a.Y*b.X) end
Vector3.zero,Vector3.xAxis,Vector3.yAxis,Vector3.zAxis=Vector3.new(),Vector3.new(1,0,0),Vector3.new(0,1,0),Vector3.new(0,0,1)
local C={} CFrame={fromMatrix=function(p,x,y,z) return setmetatable({Position=p,x=x,y=y,z=z or x:Cross(y)},C) end}
function CFrame.new(a,b,c) return CFrame.fromMatrix(type(a)=="number" and Vector3.new(a,b,c) or a or Vector3.zero,Vector3.xAxis,Vector3.yAxis,Vector3.zAxis) end
C.__index=function(s,k) if k=="Rotation" then return CFrame.fromMatrix(Vector3.zero,s.x,s.y,s.z) elseif k=="UpVector" then return s.y end return C[k] end
function C.VectorToWorldSpace(s,v) return s.x*v.X+s.y*v.Y+s.z*v.Z end function C.VectorToObjectSpace(s,v) return Vector3.new(s.x:Dot(v),s.y:Dot(v),s.z:Dot(v)) end
C.__mul=function(a,b) if getmetatable(b)==V then return a.Position+a:VectorToWorldSpace(b) end return CFrame.fromMatrix(a*b.Position,a:VectorToWorldSpace(b.x),a:VectorToWorldSpace(b.y),a:VectorToWorldSpace(b.z)) end
function C.Inverse(s) local r=CFrame.fromMatrix(Vector3.zero,Vector3.new(s.x.X,s.y.X,s.z.X),Vector3.new(s.x.Y,s.y.Y,s.z.Y),Vector3.new(s.x.Z,s.y.Z,s.z.Z)) r.Position=-(r:VectorToWorldSpace(s.Position)) return r end
function C.ToObjectSpace(s,o) return s:Inverse()*o end
function CFrame.Angles(x,y,z) local function R(a,b,t) local c,s=math.cos(t),math.sin(t) local r=CFrame.new() local A={x=r.x,y=r.y,z=r.z} r[a]=A[a]*c+A[b]*s r[b]=A[b]*c-A[a]*s return r end return R("y","z",x)*R("z","x",y)*R("x","y",z) end
Enum={RunContext={Client="Client"}} WARN={} warn=function(...) table.insert(WARN,tostring((...))) end
local BP={MeshPart=1,Part=1} local TAGS,SIG={},{}
local function make(class)
 local o,kids,at={},{},{} local d={ClassName=class,Name=class,Transparency=0,CFrame=CFrame.new(),Size=Vector3.new(1,1,1)} local m={}
 function m.IsA(_,c) return c==class or (c=="BasePart" and BP[class]~=nil) or (c=="JointInstance" and (class=="Weld" or class=="Motor6D")) end
 function m.GetChildren() return table.clone(kids) end function m.GetDescendants() local r={} for _,k in kids do table.insert(r,k) for _,q in k:GetDescendants() do table.insert(r,q) end end return r end
 function m.FindFirstChild(_,n,rec) for _,k in (rec and o:GetDescendants() or kids) do if k.Name==n then return k end end return nil end
 function m.FindFirstAncestor(_,n) local p=d.Parent while p do if p.Name==n then return p end p=p.Parent end return nil end
 function m.FindFirstAncestorWhichIsA(_,c) local p=d.Parent while p do if p:IsA(c) then return p end p=p.Parent end return nil end
 function m.SetAttribute(_,k,x) at[k]=x end function m.GetAttribute(_,k) return at[k] end function m.GetFullName() return d.Name end function m.GetScale() return d.Scale or 1 end
 function m.Destroy() local t=d.Parent and d.Parent.__kids if t then table.remove(t,table.find(t,o)) end d.Parent=nil end
 function m.Clone() local c=make(class) for k,x in d do if k~="Parent" then c[k]=x end end for k,x in at do c:SetAttribute(k,x) end for _,k in kids do k:Clone().Parent=c end return c end
 function m.ScaleTo(_,k) for _,x in o:GetDescendants() do if x:IsA("BasePart") then x.Size=x.Size*k x.CFrame=CFrame.new(x.CFrame.Position*k)*x.CFrame.Rotation elseif x:IsA("Bone") then x.CFrame=CFrame.new(x.CFrame.Position*k)*x.CFrame.Rotation end end end
 return setmetatable(o,{__index=function(_,k) if k=="__kids" then return kids elseif k=="Position" and BP[class] then return o.CFrame.Position elseif k=="AssemblyLinearVelocity" then return Vector3.new(0,0,-16) end
   if k=="CFrame" and BP[class] then for _,w in kids do if w.ClassName=="Weld" and w.Part1==o then return w.Part0.CFrame*w.C0 end end end
   if k=="WorldCFrame" then local p=d.Parent return (p:IsA("Bone") and p.WorldCFrame or p.CFrame)*d.CFrame*(d.Transform or CFrame.new()) end
   if m[k]~=nil then return m[k] end if d[k]~=nil then return d[k] end for _,q in kids do if q.Name==k then return q end end return nil end,
  __newindex=function(_,k,x) if k=="Parent" then if d.Parent then o:Destroy() end d.Parent=x if x then table.insert(x.__kids,o) end else d[k]=x end end})
end
Instance={new=make}
local P,B=${tab(J.P, p => `{c=${v(p.c)},s=${v(p.s)}}`)},${tab(J.B, v)}
-- what an import can look like: any place, any quarter turn, any scale, bones gathered in the first part
function IMPORTER(M,k) local m=make("Model") m.Name="Gear5_R6" local first for n,i in P do local p=make("MeshPart") p.Name=n p.Size=i.s*k p.CFrame=M*CFrame.new(i.c*k) p.Parent=m first=first or p end
 for n,c in B do local b=make("Bone") b.Name=n b.CFrame=first.CFrame:ToObjectSpace(M*CFrame.new(c*k)) b.Parent=first end return m end
function PERSO(M,k) local c=make("Model") c.Scale=k for n,p in {Torso={0,3,0},Head={0,4.5,0},["Left Arm"]={-1.5,3,0},["Right Arm"]={1.5,3,0},["Left Leg"]={-.5,1,0},["Right Leg"]={.5,1,0},HumanoidRootPart={0,3,0}} do local q=make("Part") q.Name=n q.CFrame=M*CFrame.new(Vector3.new(p[1],p[2],p[3])*k) if n=="HumanoidRootPart" then q.Transparency=1 end q.Parent=c end
 local h=make("Model") h.Name="Accessoire" local a=make("Part") a.Name="Handle" a.Transparency=.25 a.Parent=h h.Parent=c local f=make("Decal") f.Name="face" f.Parent=c.Head return c end
local SEL,STO,SSS,CAM={},make("Folder"),make("Folder"),make("Part") CAM.CFrame=CFrame.new(Vector3.new(0,5,10)) workspace={CurrentCamera=CAM} local PRE
game={GetService=function(_,n) if n=="Selection" then return {Get=function() return SEL end} elseif n=="ReplicatedStorage" then return STO elseif n=="ServerScriptService" then return SSS
 elseif n=="CollectionService" then return {AddTag=function(_,o) table.insert(TAGS,o) for _,f in SIG do f(o) end end,GetTagged=function() return TAGS end,GetInstanceAddedSignal=function() return {Connect=function(_,f) table.insert(SIG,f) end} end,GetInstanceRemovedSignal=function() return {Connect=function() end} end}
 elseif n=="RunService" then return {PreSimulation={Connect=function(_,f) PRE=f end}} end end}
local function near(a,b,e) return (a-b).Magnitude<(e or 2e-3) end
local OUT={} local function say(ok,t) table.insert(OUT,(ok and "ok   " or "FAIL ")..t) end
function ESSAI(nom,M,k,PM,pk) SEL={IMPORTER(M,k)} for _,c in STO:GetChildren() do c:Destroy() end WARN={} INSTALLER() local mod=STO.Gear5 say(mod~=nil and #mod.Skin:GetChildren()==13,nom.." : 13 pieces installees, "..#WARN.." avertissement(s)")
 script=mod local G=MODULE() local c=PERSO(PM,pk) local s=G.Mettre(c) local ok,okb,nb=true,true,0
 local flip=CFrame.fromMatrix(Vector3.zero,Vector3.new(-1,0,0),Vector3.yAxis,Vector3.new(0,0,-1))
 for n,i in P do local p=s[n] if not near(p.CFrame.Position,PM*((flip*i.c)*pk)) or not near(p.Size,i.s*pk) or not near(p.CFrame:VectorToWorldSpace(Vector3.zAxis),PM:VectorToWorldSpace(Vector3.new(0,0,-1))) then ok=false end
  for _,b in p:GetDescendants() do if b:IsA("Bone") then nb+=1 if not near(b.WorldCFrame.Position,PM*((flip*B[b.Name])*pk)) then okb=false end end end end
 say(ok,nom.." : chaque piece est a sa place sur le R6, devant = devant, bonne taille") say(okb,nom.." : "..nb.." os a leur place de repos (aucune deformation au repos)")
 say(c.Torso.Transparency==1 and c.Accessoire.Handle.Transparency==1 and c.Head.face.Transparency==1 and s.Tete.Transparency==0 and s.Tete_Rire.Transparency==1,nom.." : corps, accessoires et visage du joueur caches, sourire visible")
 G.Visage(c,"Rire") say(s.Tete.Transparency==1 and s.Tete_Rire.Transparency==0,nom.." : visage Rire")
 TAGS={s} SIG={} SOUPLE() for i=1,90 do c["Left Arm"].CFrame=c["Left Arm"].CFrame*CFrame.Angles(.05*math.sin(i/6),0,.02) PRE(1/60) end local mv,mx=0,0 for _,b in s:GetDescendants() do if b:IsA("Bone") and b.Transform then mv+=1 mx=math.max(mx,(b.Transform.y-Vector3.yAxis).Magnitude) end end say(mv>30 and mx<1 and mx==mx,nom.." : "..mv.." os ondulent, angle max "..string.format("%.2f",mx))
 G.Enlever(c) say(c:FindFirstChild("SkinGear5")==nil and c.Torso.Transparency==0 and c.Accessoire.Handle.Transparency==.25 and c.HumanoidRootPart.Transparency==1,nom.." : Enlever rend le joueur comme avant") TAGS={} end
`;
const grab = n => { const a = src.indexOf(n + ".Source = [==[") , b = n === "module" ? a + "module.Source = [==[".length : src.indexOf("[==[", src.indexOf('"Gear5Souple", Enum')) + 4; return src.slice(b, src.indexOf("]==]", b)); };
const tail = `
INSTALLER=function() ${src}
end
MODULE=function() ${grab("module")}
end
SOUPLE=function() ${grab("souple")}
end
local q=CFrame.Angles(0,math.pi,0)
ESSAI("import droit",CFrame.new(),1,CFrame.new(),1)
ESSAI("import retourne et deplace",CFrame.new(Vector3.new(30,4,-12))*q,1,CFrame.new(Vector3.new(5,10,3))*CFrame.Angles(0,.7,0),1)
ESSAI("import couche, 100 fois trop petit, joueur 1.3",CFrame.new(Vector3.new(1,2,3))*CFrame.Angles(-math.pi/2,0,0),.01,CFrame.new(Vector3.new(-5,2,3))*CFrame.Angles(0,2,0),1.3)
return table.concat(OUT,"\\n")`;
const S = await LuauState.createAsync({}); const r = String(await S.loadstring(mock + tail, "t", true)()); console.log(r); process.exit(/FAIL/.test(r) ? 1 : 0);
