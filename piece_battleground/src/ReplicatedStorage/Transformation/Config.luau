--!strict
-- Every value that can be tuned. Shared by the server and the clients; the server alone decides what is true.
local Config = {}

Config.Gauge = {
	Max = 528,
	DrainPerSecond = 1.6, -- 528 / 1.6 = 330 seconds
	RegenShare = 0.002, -- 0.2 % of Max for each hit dealt and each hit received
	StartValue = 0,
	NeededToTransform = 528, -- the bar must be full
	ReplicateEvery = 0.2, -- seconds between two updates of the bar for the clients
	PairCooldown = 0.25, -- the same attacker and victim give gauge at most once in this time
}

Config.Transformation = {
	Duration = 9, -- exact
	SwapTime = 1, -- the avatar gives way to the fighter, hidden by the first burst of smoke
	CancelOnDeath = true,
	LandReach = 12, -- studs: who starts in the middle of a jump is put on the ground just below
}

Config.Aura = { -- what the 9 seconds do to the enemies around
	Radius = 35,
	Damage = 5, -- once per enemy
	ScanEvery = 0.2, -- an enemy who walks in during the 9 seconds is caught too
	Knockback = 75, -- studs per second, outward
	Lift = 38, -- studs per second, upward
	RagdollTime = 2.2,
	MaxLock = 10, -- an enemy can never stay locked longer than this, whatever happens
	TargetTag = "CombatTarget", -- tagged non-player models (training dummies) are enemies too
}

Config.Ragdoll = {
	Tumble = 3, -- radians per second: the body tips over in the direction it is thrown
	Friction = 20, -- torque that slows the limbs down
}

Config.Requests = { MinInterval = 0.25 } -- seconds between two calls of the remote by one player; faster ones are dropped

Config.Dummy = { Max = 5, Distance = 12, Health = 100, RemoveAfter = 4 } -- training dummies of the Studio command

Config.Command = {
	Text = "!trans",
	AllowedUserIds = {} :: { number }, -- besides the owner of the experience, and everybody in Studio
	Cooldown = 1,
	DummyText = "!dummy", -- Studio only: a training dummy in front of the player
}

Config.Sound = {
	TransformationId = 0, -- asset id of transformation_A.ogg once uploaded; 0 = silent
	Volume = 1,
	RollOffMin = 20,
	RollOffMax = 220,
}

Config.Look = {
	StartScale = 0.66, -- size of the fighter when it replaces the avatar; the rest of the growth is muscular
	CameraHeight = 3, -- studs added to the camera focus once transformed
	RevertTime = 0.6,
}

Config.Animation = { -- body of the fighter, once transformed
	IdlePeriod = 1.44, -- seconds between two landings of the bounce
	WalkStride = 6.4, -- studs travelled by one full walking cycle (two steps)
	RunStride = 13.5,
	WalkSpeed = 9, -- below: walk; above RunSpeed: run; a mix in between
	RunSpeed = 14,
	BlendTime = 0.24, -- seconds to go from one kind of movement to another
	FarDistance = 150, -- studs; beyond it the pose is refreshed less often (the body still follows the player every frame)
	FarInterval = 1 / 15,
}

Config.Effects = { -- smoke, ink, wind and shockwave, drawn by each client for every transformed player near its camera
	MaxDistance = 300, -- studs from the camera; nothing is drawn beyond
	ThinDistance = 150, -- half of the particles beyond
	LiveParticles = { 95, 190, 380 }, -- most particles alive at once for one transformation, by quality 1 to 3
	BurstLead = 0.12, -- the smoke of the swap starts this long before SwapTime, to be closed in time
	BurstHold = 0.35, -- seconds during which nothing shows through it
	Linger = 3.4, -- seconds after the shockwave leaves: the last crack is gone
	RevertTime = 2.2, -- the puff that gives the avatar back, until its last speck
	RestSmoke = 0.34, -- smoke kept around the shoulders once transformed, 0 to 1
	FlashSize = 0.3, -- height of the flash of the shockwave, as a share of the screen
	RimStrength = 0.9, -- red light on the edge of the coated limbs, 0 to 1
	Distortion = true, -- thin rings of glass that bend the picture behind them (quality 2 and 3)
	BeamTopFirst = true, -- the top of a picture lies at Attachment0 of a Beam; set to false if the smoke ribbons fly tail first
	Colors = { -- hex strings
		Smoke = "#FFFFFF",
		Wind = "#D8EBFF",
		Ink = "#120D14",
		Crimson = "#E21E2C",
		Dust = "#D2C6B6", -- mixed with the colour of the ground
		Water = "#E6F4FF", -- instead of dust on the sea
	},
}

Config.Keys = { Transform = Enum.KeyCode.G, GamepadTransform = Enum.KeyCode.ButtonL3 }

-- Names used on both sides of the network. State is carried by attributes of the Player, so late joiners see it too.
Config.Attributes = {
	State = "TransformState", -- "Normal" | "Transforming" | "Transformed"
	Start = "TransformStart", -- workspace:GetServerTimeNow() at the start of the 9 seconds
	Gauge = "TransformGauge", -- number
	Immobilized = "Immobilized", -- on the character: true while locked; blocks every ability
	Ragdolled = "Ragdolled", -- on the character
}
Config.Remotes = { Request = "Request", Notice = "Notice" } -- RemoteEvents in ReplicatedStorage.Transformation.Remotes
Config.FighterName = "Fighter" -- the rigged model, in ReplicatedStorage.Transformation
Config.FxAssetsName = "FxAssets" -- meshes and images of the effects, same place

return Config
