-- Gear5Souple : côté joueur, fait onduler nuage, cheveux et écharpe, et plie les bras et jambes comme du caoutchouc.
local RunService, Collection = game:GetService("RunService"), game:GetService("CollectionService")
local PORTEE = 120 -- au-delà, en studs, les os ne bougent plus (performances)
local suivis = {}

local function suivre(skin)
	local os = {}
	for _, b in skin:GetDescendants() do
		if b:IsA("Bone") then
			local nom, n = b.Name:match("^Os_(%a+)(%d*)$")
			n = tonumber(n) or 0
			if nom and (n > 0 or nom:match("^Meche")) then
				local piece = b:FindFirstAncestorWhichIsA("BasePart")
				table.insert(os, {b = b, nom = nom, n = math.max(n, 1), piece = piece, membre = nom:match("^Bras") or nom:match("^Jambe")})
			end
		end
	end
	suivis[skin] = {os = os, pliure = {}}
end
for _, s in Collection:GetTagged("Gear5") do suivre(s) end
Collection:GetInstanceAddedSignal("Gear5"):Connect(suivre)
Collection:GetInstanceRemovedSignal("Gear5"):Connect(function(s) suivis[s] = nil end)

RunService.PreSimulation:Connect(function(dt)
	local camera = workspace.CurrentCamera
	local t = os.clock()
	for skin, s in suivis do
		local torse = skin:FindFirstChild("Torse")
		if torse and camera and (torse.Position - camera.CFrame.Position).Magnitude < PORTEE then
			local elan = torse.CFrame:VectorToObjectSpace(torse.AssemblyLinearVelocity)
			local recul = math.clamp(elan.Z / 60, -0.35, 0.35)
			for _, o in s.os do
				if o.membre then
					-- caoutchouc : le bout du membre suit en retard
					local p = s.pliure[o.piece] or {v = Vector3.zero, x = Vector3.zero, a = o.piece.CFrame.UpVector}
					s.pliure[o.piece] = p
					if o.n == 1 then
						local haut = o.piece.CFrame.UpVector
						local cible = o.piece.CFrame:VectorToObjectSpace(haut - p.a) / math.max(dt, 1 / 240) * 0.045
						p.a = haut
						p.v += ((cible - p.x) * 260 - p.v * 15) * math.min(dt, 1 / 30)
						p.x += p.v * math.min(dt, 1 / 30)
					end
					o.b.Transform = CFrame.Angles(math.clamp(-p.x.Z, -0.5, 0.5), 0, math.clamp(p.x.X, -0.5, 0.5))
				elseif o.nom:match("^Nuage") then
					o.b.Transform = CFrame.Angles(0.10 * math.sin(t * 2.1 - o.n * 0.7) + recul * 0.5, 0.06 * math.sin(t * 1.7 - o.n * 0.6), 0.11 * math.sin(t * 2.6 - o.n * 0.8))
				elseif o.nom:match("^Cheveux") or o.nom:match("^Meche") then
					o.b.Transform = CFrame.Angles(0.05 * math.sin(t * 3.1 - o.n) + recul * 0.4, 0, 0.05 * math.sin(t * 2.3 - o.n))
				else -- écharpe et pans de la veste
					o.b.Transform = CFrame.Angles(0.07 * math.sin(t * 2.7 - o.n * 0.8) + recul, 0, 0.07 * math.sin(t * 2.2 - o.n * 0.9))
				end
			end
		end
	end
end)
