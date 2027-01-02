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
	MinUse = 60, -- seconds of gauge that a transformation costs at least, even interrupted or ended early; 0: nothing
	LandReach = 12, -- studs: who starts in the middle of a jump is put on the ground just below; higher, he has to land first
}

Config.Aura = { -- what the 9 seconds do to the enemies around
	Radius = 35,
	Damage = 5, -- once per enemy
	ScanEvery = 0.2, -- an enemy who walks in during the 9 seconds is caught too
	Knockback = 75, -- studs per second, outward
	Lift = 38, -- studs per second, upward
	RagdollTime = 2.2,
	MaxLock = 10, -- one aura can never hold an enemy longer than this, whatever happens
	TargetTag = "CombatTarget", -- tagged non-player models (training dummies) are enemies too
}

Config.Ragdoll = {
	Tumble = 3, -- radians per second: the body tips over in the direction it is thrown
	Friction = 20, -- torque that slows the limbs down
}

-- The basic attack (left click), only once transformed: four hits that follow each other when the player keeps clicking or holds.
-- Seconds count from the start of each hit. Box: width, height, depth in studs, its near side at the chest of the attacker.
Config.Strike = {
	Hits = {
		{ Length = 0.43, At = 0.17, Damage = 5, Box = Vector3.new(10, 9, 11), Lunge = 16 },
		{ Length = 0.43, At = 0.17, Damage = 5, Box = Vector3.new(10, 9, 11), Lunge = 16 },
		{ Length = 0.43, At = 0.17, Damage = 5, Box = Vector3.new(10, 9, 11), Lunge = 18 },
		{ Length = 0.72, At = 0.3, Damage = 9, Box = Vector3.new(11, 10, 14), Lunge = 26, Throw = 70, Lift = 30, RagdollTime = 1.2 }, -- the last one sends flying
	} :: { { Length: number, At: number, Damage: number, Box: Vector3, Lunge: number, Throw: number?, Lift: number?, RagdollTime: number? } },
	Settle = 0.32, -- after a hit that nothing follows, the body takes this long to come back to what it was doing
	Window = 0.5, -- after a hit, a click within this time goes on with the next one; later, the series starts again
	Buffer = 0.25, -- a click this long before the end of a hit is kept for the next one
	Rest = 0.35, -- after the last hit, before a new series
	Hold = 0.6, -- an enemy who is hit cannot move for this long: a little more than the time between two blows (0.43, then 0.56 before the last one)
	MaxHold = 2, -- seconds during which one enemy can be held in all by hits that follow each other, whoever gives them; then he is left alone for FreeTime
	FreeTime = 1.5, -- after the last hit of a series an enemy cannot be held again for this long: nobody is locked for ever
	Lead = 0.1, -- seconds: the box reaches further by the way he travels in this time, his own screen is ahead of the server
	MaxLead = 5, -- studs, at most
	Chest = 3, -- studs from the middle of the avatar to the chest of the fighter: a lower obstacle does not stop his fists
	LungeTime = 0.16, -- the attacker slides forward at Lunge studs per second during this time
	MaxTargets = 8,
	HearDistance = 300, -- studs: clients further away are not told about an impact
}

-- The special attacks, only once transformed, by id. Each one is a tool in the inventory bar: choosing it starts the attack.
-- Seconds count from the start of the attack. Box: width, height, depth in studs, its near side at the middle of the attacker.
Config.Attacks = {
	KongGun = {
		Name = "Kong Gun", -- what players read
		Order = 1, -- place among the attacks
		Cooldown = 6, -- from the start; an attack that was interrupted costs it too
		Launch = 0.5, -- before: he stops and the arm sinks into itself; then he springs forward
		Jerks = { 0.1, 0.24, 0.36, 0.45 }, -- the arm sinks in so many jerks; each one piles up a thick fold on it
		At = 0.72, -- the arm shoots out: the only moment that can hurt
		Length = 1.25, -- then he is free again
		Settle = 0.35, -- the body takes this long to come back to what it was doing
		Enter = 0.14, -- and this long to leave it
		Land = 1.07, -- his toes touch the ground again
		Dash = 80, -- studs per second, from Launch to At
		Gap = 11.5, -- studs: he arrives this far from an enemy or a wall just when the arm shoots out: the front of the fist at its full length
		Box = Vector3.new(9, 10, 16), -- a little deeper than Gap: the server sees him later than his own screen does
		Damage = 30,
		Throw = 125, -- studs per second, straight ahead of the attacker
		Lift = 55,
		RagdollTime = 2,
		Respite = 1.5, -- seconds on his feet before the one who was thrown can be held or thrown again, whoever attacks: nobody is locked for ever
		MaxTargets = 1, -- the nearest enemy of the box
		MaxTravel = 34, -- studs from the place where it started: further, the blow is refused
		HitKick = 0.7, -- bump of the camera for who gives or takes it, 0 to 1
		Stand = 0.12, -- seconds after the blow during which he keeps facing it, arm stretched: then he walks again
		Camera = { -- of the attacker
			Back = 2, Narrow = 6, -- studs back and degrees less while the arm sinks
			Forward = 2.6, Wide = 14, Return = 0.5, -- studs forward and degrees more at the spring, seconds from there until nothing is left of them
			Aside = 3, Up = 3, -- studs to his right (below 0: to his left) and up, little by little until the spring: his body no longer hides the fist and the enemy
			Stay = 0.4, Home = 0.32, -- seconds after the spring during which it stays there, then to come back
		},
	},
}

Config.Requests = { -- seconds
	MinInterval = 0.25, -- between two calls of the remote by one player; faster ones are dropped
	StrikeInterval = 0.04, -- the same for the clicks of the basic attack, which have their own count
	AttackInterval = 0.1, -- the same for the special attacks
	EndGrace = 2, -- once transformed, the same button does nothing for this long: the presses of the 9 seconds are over
	EndConfirm = 3, -- then a first press only warns; a second one within this time ends the transformation
}

Config.Dummy = { Max = 5, Distance = 12, Health = 100, RemoveAfter = 4 } -- training dummies of the Studio command

-- Training mannequins with endless health, in front of the spawn points.
Config.Mannequin = {
	Enabled = true, -- false: none in the game
	Distance = 22, -- studs from the spawn point, straight ahead of it, or the nearest free place
	Health = 1000000, -- given back after every hit
	Near = 250, -- studs: one stands at each spawn point that has a player this near...
	Far = 320, -- ...until nobody is nearer than this
	Series = 3, -- seconds without a hit before the total above its head starts again from 0
	ReturnAfter = 2.5, -- seconds after the last hit, once on its feet, before it is back at its place
	Depth = 60, -- studs under its place: it is brought back at once
}

Config.Command = {
	Text = "!trans",
	AllowedUserIds = {} :: { number }, -- besides the owner of the experience, and everybody in Studio
	Cooldown = 1,
	DummyText = "!dummy", -- Studio only: a training dummy in front of the player
}

Config.Sound = {
	FileId = 0, -- asset id of fighter_sounds.ogg once uploaded: one file holds every sound; 0 = silent
	Volume = 1, -- of everything
	RollOffMin = 20,
	RollOffMax = 220,
	Volumes = { -- of each kind, multiplied by Volume. What plays at the same time adds up: after a change run tools/cut_audio.py, it stops when a sum is too loud
		Scene = 1, -- the 9 seconds
		Steel = 0.3, -- the steel ring each time the toes touch the ground, once transformed: it comes back every 1.47 s
		Swing = 0.45, -- basic attack
		Blow = 0.75, -- a hit that lands
		LastBlow = 0.76, -- the last one of the series, a heavier sound than the others
		Attack = 0.65, -- a special attack, from its start
		AttackBlow = 0.8, -- a special attack that lands on somebody: the loudest of all
		AttackWall = 0.7, -- on a wall, when nobody is hit
	},
	Vary = 0.025, -- each sound is played a little higher or lower, by this share at most
	MostAtOnce = 10, -- short sounds alive at the same time on one client; the oldest gives way
	Steel = { "Steel1", "Steel2", "Steel3", "Steel4" }, -- never the same twice in a row
	Swings = { "Swing1", "Swing2", "Swing3", "Swing4" }, -- by number of the hit
	Blows = { "Blow1", "Blow2", "Blow1", "Blow3" },
	Attacks = { -- by id of Config.Attacks. Body: the whole attack, its time 0 is the start; Blow: it lands on somebody; Wall: on a wall
		KongGun = { Body = "KongGun", Blow = "KongBlow", Wall = "KongWall" },
	} :: { [string]: { Body: string, Blow: string, Wall: string } },
	Clips = { -- where each sound lies in the file: start and stop in seconds, printed and checked by tools/cut_audio.py
		Scene = { 0, 9.6 },
		Steel1 = { 9.8, 10.6 },
		Steel2 = { 10.8, 11.6 },
		Steel3 = { 11.8, 12.6 },
		Steel4 = { 12.8, 13.6 },
		Swing1 = { 13.8, 14.24 },
		Swing2 = { 14.5, 14.9 },
		Swing3 = { 15.1, 15.54 },
		Swing4 = { 15.8, 16.54 },
		Blow1 = { 16.8, 17.3 },
		Blow2 = { 17.5, 18.05 },
		Blow3 = { 18.3, 19.4 },
		KongGun = { 19.6, 21.2 },
		KongBlow = { 21.4, 23.3 },
		KongWall = { 23.5, 24.9 },
	} :: { [string]: { number } },
}

Config.Look = {
	StartScale = 0.66, -- size of the fighter when it replaces the avatar; the rest of the growth is muscular
	CameraHeight = 1.6, -- studs added to the camera focus once transformed
	CameraReturn = 88, -- degrees per second at most, when the camera goes back behind the player after the shockwave
	HitKick = 0.3, -- bump of the camera for a blow given or taken, 0 to 1: far below the shockwave
	LastHitKick = 0.6, -- the same for the last hit of a series
	RevertTime = 0.6,
	PaintName = "FlatLight", -- name of the SurfaceAppearance that the Setup puts on the drawn meshes of the body
	PaintTint = 0.48, -- brightness of the drawn colours of the body. Too dark in the game: raise it; too bright: lower it, 0.2 at the lowest
	PaintGlow = 4, -- the higher, the less the light of the game changes the drawn colours; PaintTint goes down when this goes up
	CoatSteps = 12, -- the dark coating appears in so many steps; 1 = all at once, if limbs ever flash while it comes
	GrowthStep = 0.02, -- the meshes are resized each time the body has grown by this share; the skeleton grows every frame
}

Config.Animation = { -- body of the fighter, once transformed
	IdlePeriod = 1.47, -- seconds between two dips of the hovering bounce
	HoverHeight = 1.1, -- studs between the toes and the ground while he hangs in the air; he only touches it for an instant. Much higher, the arms whip at each touch
	GlideHeight = 0.62, -- the same at full speed: long bounds that graze the ground
	WalkStride = 10.5, -- studs travelled by one full cycle (two bounds) when he moves slowly
	RunStride = 20,
	ShortestBound = 0.5, -- seconds: however fast he goes, two touches of the ground never follow each other sooner
	WalkSpeed = 9, -- below: slow drift; above RunSpeed: long bounds; a mix in between
	RunSpeed = 14,
	BlendTime = 0.28, -- seconds to go from one kind of movement to another
	FarDistance = 150, -- studs; beyond it the pose is refreshed less often (the body still follows the player every frame)
	FarInterval = 1 / 15,
}

Config.Effects = { -- smoke, ink, wind and shockwave, drawn by each client for every transformed player near its camera
	MaxDistance = 300, -- studs from the camera; nothing is drawn beyond
	ThinDistance = 150, -- half of the particles beyond
	LiveParticles = { 95, 190, 380 }, -- most particles alive at once for one transformation, by quality 1 to 3
	BurstLead = 0.19, -- the smoke of the swap starts this long before SwapTime: it swells for 0.15 s, then it is closed
	BurstHold = 0.35, -- seconds during which nothing shows through it
	Linger = 3.4, -- seconds after the shockwave leaves: the last crack is gone
	RevertTime = 2.2, -- the puff that gives the avatar back, until its last speck
	RestSmoke = 0.34, -- smoke kept around the shoulders after the shockwave, 0 to 1, until the scarf takes over
	ScarfSize = 1, -- thickness of the white scarf of smoke around the shoulders and the hips once transformed; 0: none
	StreakLife = 0.19, -- seconds that the white cut of a blow stays in the air once the fist has stopped
	StrikeFists = { "RightFist", "LeftFist", "RightFist", "RightFist" }, -- the one that gives each hit of Strikes.luau
	FlashSize = 1.9, -- height of the flash of the shockwave, as a share of the screen: it stands behind the body and must pass its edge
	RimStrength = 0.9, -- red light on the edge of the coated limbs, 0 to 1
	Distortion = true, -- bright edge of a bubble of pressed air that swells behind him for a third of a second at the release
	KongGun = {
		FoldSize = 1, -- thickness of the folds that pile up on the arm; 0: none
		BurstSize = 19, -- studs: orange and gold star behind him at the start
		FlightSize = 20, -- white star that bursts behind him when he springs
		StarSize = 22, -- white star with many points around him at the blow
		RingSize = 6.5, -- radius of the ring of air that stands across the way of the fist
		HitStarSize = 17, -- white spikes around the place of the blow
		HitRingSize = 10, -- radius of the second ring, there
		TunnelLength = 36, -- studs: blue and white rays that go away with the enemy
		TunnelTime = 0.5, -- seconds
		CrackTime = 2, -- seconds that the cracks stay on a wall
	},
	BeamTopFirst = true, -- the top of a picture lies at Attachment0 of a Beam; set to false if the smoke ribbons fly tail first
	Colors = { -- hex strings
		Smoke = "#FFFFFF",
		Wind = "#D8EBFF",
		Azure = "#7CCBFF", -- soft lights beside the body once transformed
		Warm = "#FF8A2E", -- heart of the last blow
		Cream = "#FFF0CC", -- its rays and its ring
		Gold = "#FFC02E", -- first burst of the Kong Gun
		Deep = "#3A7DF0", -- darkest rays behind an enemy who is thrown away
		Ink = "#120D14",
		Crimson = "#E21E2C",
		Dust = "#D2C6B6", -- mixed with the colour of the ground
		Water = "#E6F4FF", -- instead of dust on the sea
	},
}

Config.Keys = { Transform = Enum.KeyCode.G, GamepadTransform = Enum.KeyCode.DPadUp, GamepadStrike = Enum.KeyCode.ButtonR2, GamepadAttack = Enum.KeyCode.ButtonX } -- not a stick: it clicks by accident while running

-- Names used on both sides of the network. State is carried by attributes of the Player, so late joiners see it too.
Config.Attributes = {
	State = "TransformState", -- "Normal" | "Transforming" | "Transformed"
	Start = "TransformStart", -- workspace:GetServerTimeNow() at the start of the 9 seconds
	Gauge = "TransformGauge", -- number
	StrikeIndex = "StrikeIndex", -- on the character: 1 to 4, the last hit that was started
	StrikeStart = "StrikeStart", -- on the character: server time at which it started; always written after StrikeIndex
	AttackName = "AttackName", -- on the character: id of the special attack that is running; both are removed when it ends or is interrupted
	AttackStart = "AttackStart", -- on the character: server time at which it started; always written after AttackName
	ReadyPrefix = "Ready_", -- on the player, followed by the id of an attack: server time from which it can be used again
	Immobilized = "Immobilized", -- on the character: true while locked; blocks every ability
	Ragdolled = "Ragdolled", -- on the character
}
Config.Remotes = { Request = "Request", Notice = "Notice", Impact = "Impact", AttackImpact = "AttackImpact" } -- RemoteEvents in ReplicatedStorage.Transformation.Remotes
Config.FighterName = "Fighter" -- the rigged model, in ReplicatedStorage.Transformation
Config.FxAssetsName = "FxAssets" -- meshes and images of the effects, same place

return Config
