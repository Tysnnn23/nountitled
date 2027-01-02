# Transformation: shared contract

Roblox game with an island map (19,171 instances). It has **no** combat, gauge, remote or animation system: everything here is new and lives in its own folders. Existing scripts that stay untouched: `ServerScriptService.SeaReturn`, `StarterPlayerScripts.Ambience` (petals, lanterns; reads the player attribute `VfxQ` 1/2/3), `ServerStorage.MapTools`, `ServerStorage.Kit`.
Facts about the place: avatars are **R15**, `StreamingEnabled = true`, legacy chat (so `!trans` uses `Player.Chatted`), `Lighting` Future/Realistic, Bloom threshold 1.6, sea level y = 8, town y = 44, invisible parts named `Collision` are what raycasts touch. Full user specification: `/tmp/claude-0/s/791550625914/scratchpad/game/spec.md` (this step = sections 1 to 4, 10, 11; attacks come later).

## Rules for everybody
- Naming: never write the name of any existing anime, manga, franchise, character or transformation, in code, comments, UI, docs or file names. The character is called "the fighter".
- Luau `--!strict`, English comments (short, only where useful), **French text for what players read**. Style: like the existing scripts (tabs, early returns, small functions).
- Every number that can be tuned goes in `Config.luau` (already written; add keys if needed, do not rename or remove). Curves over time: `Timeline.luau` (already written, pure; same rule).
- Write only in your own files. If you need something from another area, use the interface below exactly.
- Nothing fake: no stub, no TODO. If an asset is missing (not imported yet) degrade cleanly, with one clear `warn` in French.
- Type check: `piece_battleground/tools/check.sh [files]` (luau-lsp with the Roblox API). API facts can be looked up in `/tmp/claude-0/s/791550625914/scratchpad/tools/api.json` (official API dump). `lune` and `luau` are in the same folder. There is no Roblox Studio here: test logic with lune (mocks) and say what could not be tested.
- Machine: 4 cores shared by 6 agents. Keep each command under about a minute, never more than 2 heavy processes at once. Put temporary files in `/tmp/claude-0/s/791550625914/scratchpad/work/<your area>/`. Do not commit, do not push, do not use any paid service or any image/sound generator, do not delete files you did not create.

## Who sees what
State is carried by replicated **attributes**, so a player who joins late or streams in sees the right thing:
- on the `Player`: `TransformState` ("Normal" | "Transforming" | "Transformed"), `TransformStart` (server time at the start), `TransformGauge` (0..528);
- on the `Character`: `Immobilized`, `Ragdolled` (booleans, absent when false).
Clients compute `t = workspace:GetServerTimeNow() - TransformStart`. Remotes (RemoteEvents already in `ReplicatedStorage.Transformation.Remotes`): `Request` client→server `("Transform")`, toggles: starts when Normal, ends early when Transformed; `Notice` server→one client `(text: string)` short French message.
The fighter's body, effects, camera and sound exist **only on the clients**. The server never needs them: hitboxes and distances use the HumanoidRootPart. The player's own avatar stays in place, hidden, and comes back at the end.

## Files and interfaces
```
ReplicatedStorage/Transformation/
  Config, Timeline            done
  GaugeMath.luau              SERVER agent   pure functions, used by server and HUD
  Rig.luau, Poses.luau, AvatarPose.luau      ANIMATION agent
  Fighter (Model), FxAssets (Folder)         appear after the import in Studio (see Setup)
ServerScriptService/Transformation/          SERVER agent
  Main.server.luau, TransformationService.luau, GaugeService.luau, CombatState.luau, DamageService.luau, Commands.luau
StarterPlayerScripts/TransformationClient/   CLIENT agent: init.client.luau, Controller.luau, CameraRig.luau, Hud.luau, Input.luau, Sounds.luau, AvatarVisibility.luau
                                             EFFECTS agent: Fx.luau, FxKit/... (child modules)
StarterPack/Transformation.tool/             CLIENT agent (inventory tool, no handle)
ServerStorage/TransformationSetup.luau       PLACE agent
```
### Rig (ANIMATION agent), client only
```lua
export type Motion = { speed: number, forward: number, right: number, vertical: number, grounded: boolean } -- studs/s, in the character's own axes
Rig.new(template: Model, character: Model): Rig?      -- clones the template into workspace, massless, no collision/query/touch, hidden until t >= SWAP; nil + warn if the model is not usable
rig:Transformation(t: number, dt: number)             -- whole look at time t of the 9 s (pose, growth, coating, markings)
rig:Transformed(dt: number, motion: Motion)           -- idle with its bounce, walk, run, jump, fall, landing; blends in from the last pose
rig:Point(name): CFrame                               -- world frame of "Ground" | "Chest" | "Head" | "LeftShoulder" | "RightShoulder" | "LeftElbow" | "RightElbow" | "LeftFist" | "RightFist" | "LeftFoot" | "RightFoot" | "Back"; looks along the character's facing
rig.landed: number                                    -- counts every landing of the bounce/jump (effects compare it)
rig:SetVisible(alpha: number)                         -- 0 hidden, 1 normal
rig:Destroy()
AvatarPose.new(character: Model): AvatarPose          -- the R15 avatar from 0 to 1 s: avatarPose:Update(t) ; avatarPose:Destroy() gives the joints back
```
Fighter model facts: FBX of skinned meshes, 38 bones with R15 names plus `Root`, `TorsoVolume1-3`, `{Left,Right}ArmVolume1-3`, `{Left,Right}Fist1-4`, `Hat`, `JacketBack`, `SashTail1-3`, **and new** `{Left,Right}LegVolume1-3` (added by the ASSETS agent). Roblox bones cannot scale: a part swells when its volume bones move away from their centre bone (torso: `UpperTorso`; arm: `UpperArm`; fist: `Hand`; leg: `UpperLeg`). Rest pose = mid-air jump pose, left arm folded. After import each MeshPart may hold or share the Bones: collect every `Bone` under the model **by name**, a name can have several instances. The importer may turn or scale the model and give bones any rest orientation: work in character space (right +X, up +Y, forward −Z), detect the facing from the positions of the left and right arm bones, and convert through each bone's rest orientation. 9.4 studs high at scale 1 in the rest pose.
Meshes: `Body_Torso, Face, Eyes, Teeth, Tongue, Hair, Arm_R_Transformed, Arm_L_Transformed, Leg_R_Transformed, Leg_L_Transformed, Jacket, Sash, Shorts, Fur_Cuffs, Rope_Necklace, Straw_Hat, Straw_Hat_Band, Ink_Body, Ink_Limbs, Ink_Clothes`, **and new** bare-skin twins lying 0.01 under the originals: `Arm_R_Bare, Arm_L_Bare, Leg_R_Bare, Leg_L_Bare, Torso_Bare`. Coating = the originals fade in (Transparency 1→0) over the bare twins; once at 0 the twins are hidden. Optional mesh missing → skip it.
### Fx (EFFECTS agent), client only
```lua
Fx.new(ctx: { character: Model, root: BasePart, rig: Rig?, isLocal: boolean, quality: number }): Fx
fx:Transformation(t, dt)    -- called every frame from 0 to 9; must also work when it starts in the middle (late joiner)
fx:Transformed(dt)          -- light permanent smoke around the shoulders, landing puffs
fx:Revert(at: CFrame)       -- puff when the avatar comes back; cleans itself
fx:Destroy()                -- everything gone, at any moment
fx:SetRig(rig)              -- the rig is created at 1 s
```
`FxAssets` (after import) holds MeshParts `FX_*` (ring, swirls, arch...) and image carriers `TEX_*` whose `TextureID` is the uploaded picture to use in emitters and beams. `FxKit/Textures.luau` resolves a name to an id and falls back to built-in `rbxasset://` images.
### Server modules (also the base of the coming attacks)
```lua
GaugeService.add(player, amount) / get / set / onHit(attacker: Player?, victim: Player?, info)   -- regeneration rules
DamageService.deal({ attacker: Player?, target: Model, amount: number, kind: string, givesGauge: boolean? }): boolean   -- teams, self, dead, wall rules; the only place that removes health
CombatState.immobilize(character, token, maxTime) / release(character, token) ; CombatState.ragdoll(character, seconds, velocity: Vector3?) ; CombatState.canAct(character): boolean
TransformationService.request(player) / cancel(player, reason) / state(player)
```
Client-side reaction to `Immobilized`/`Ragdolled` of the local character (jump and tools blocked, humanoid state) belongs to the CLIENT agent (`Input.luau`), the truth to the server.


# Round 2: arms, hovering idle, movement, basic attack, sound
What the developer said after seeing the film: **"the arm is badly placed; the audio is badly chosen; no M1 animation and no movement animation; normally the player in idle never stays on the ground, and jumps less excessively; and there is a steel sound, also present in the 1-minute video".** These six points are the whole job of this round. The model itself is approved and is not touched.

References (look at the pictures, then extract your own denser frames with ffmpeg):
- V1, the 1-minute video (74.4 s, 30 fps): `/root/.claude/uploads/7e64568b-3aad-51db-a299-e3cb433ee81e/e24869f5-transformaseedreams.mp4`. Final stance from 64.5 s, seen whole 66.4 to 71.4 s, legs close up 71.4 to 74.4 s.
- V2, gameplay (737 s, 60 fps): `/mnt/user-data/uploads/68d25f8e-2827-45d0-b093-be4e791bf8c9/seedreams reference.mp4`. The fighter seen from behind: 271-276 s (idle, then a fast flight along the ground, arms stretched back in a tunnel of wind), **283.6-287.5 s (idle, then the basic combo: wide alternating swings, off the ground all the time, moving forward)**, 290-345 s in places.
- Sheets already made, in `/tmp/claude-0/s/791550625914/scratchpad/work/v2/`: `f67.png` (THE stance), `cyc.png` (one bob, every 2 frames), `legs.png`, `m1.png` (combo at 10 fps from 284.6 s), `dash.png`, `g_fly.png`, `g_kong.png`, `v1_all.png` (V1 at 2 fps), `idle_now.png` (what we had: WRONG, the right arm sticks out sideways like a tube).
- The approved model from four sides, in its rest pose = the stance: `/home/user/nountitled/fighter/roblox/apercus/2_tous_les_cotes.png`.

What was measured:
- **Stance** = exactly the rest pose of the rig: right arm goes forward and a little down, giant fist in front of him at chest height beside the trunk; left elbow raised to the side, forearm folded up and back, fist beside the head. Knees wide open, toes pointing down.
- **Idle** = he hangs in the air, toes about 1.1 studs above the ground, nearly still, for 0.9 s; drops in 0.12 s, the toes touch the ground for one instant (never longer than 0.07 s), springs back up in 0.38 s with a soft settle. Period 1.47 s. Never standing, never crouching on the ground, never a high jump.
- **The steel sound** rings at each of these touches: V1 69.44, 70.81, 72.31, 73.81 s (click, then a ring near 1 kHz and 1.3 kHz); the same one in V2 at 283.82 and 284.57 s. A second steel sound, a fast ratchet near 3 kHz, plays while the black limbs tighten: V1 59.0-62.2 s, V2 288.6-291 s; a clang with a 3 kHz ring at V1 63.15 s.

Landings are shared by the body, the sound and the effects: `Timeline.LANDINGS` during the 9 seconds, then every `Config.Animation.IdlePeriod`.

## New interfaces
```lua
-- Strikes.luau (STRIKES agent): poses of the basic attack, pure, no state
Strikes.apply(index: number, age: number, pose: Poses.Pose): boolean   -- changes the pose in place, age seconds after the start of the hit; comes from and goes back to whatever the pose was; true once it is over
-- Rig.luau (BODY agent)
rig:Strike(index: number, age: number)        -- starts hit 1 to 4 (Config.Strike.Hits), already `age` seconds old; replaces the one before without a jump; ends by itself
-- Server (SERVER agent)
StrikeService.request(player): boolean        -- the remote Request receives ("Strike"); writes the attributes StrikeIndex then StrikeStart on the character of the attacker; at `At` seconds: hitbox, DamageService, hold or ragdoll
Remotes.Impact  server -> clients near: (attackerUserId: number, index: number, at: Vector3, target: Model)   -- one per enemy really hurt
-- Client (CLIENT agent)
Input.strike(): boolean                       -- click, hold, gamepad, touch button; the local player sees his own hit at once, the attributes of the server show it to the others
-- Sounds.luau (AUDIO agent): one single file, Config.Sound.FileId, cut by Config.Sound.Clips with Sound.PlaybackRegion
Sounds.stock() ; Sounds.play(root, t)         -- as before (the 9 seconds)
Sounds.bounce(root: BasePart, power: number)  -- steel ring of a touch of the ground once transformed (during the 9 seconds it is already in the scene); 0 to 1
Sounds.strike(root: BasePart, index: number)  -- swing
Sounds.impact(at: Vector3, index: number)     -- blow that lands
-- Fx (EFFECTS agent)
fx:Strike(index: number, age: number)         -- white streaks that follow the fist, ends by itself; fx:Transformed(dt) keeps being called every frame
fx:Impact(at: Vector3, index: number)         -- burst on the enemy
```
Files of this round: BODY = `Poses.luau, Rig.luau, Timeline.luau, tests/rig.spec.luau, tests/client_curves.luau, tools/preview/*`; STRIKES = `Strikes.luau, tests/strikes.luau`; SERVER = `ServerScriptService/Transformation/*`, `tests/server*.luau`; CLIENT = `Controller, View, Input, Hud, Motion, CameraRig, init.client`, `tests/client_{input,life,mock}.luau`; AUDIO = `Sounds.luau, tools/cut_audio.py, assets/audio/*, Config.Sound`; EFFECTS = `Fx.luau, FxKit/*, tests/fx*.luau`, `tools/preview_fx/*`. In `Config.luau` everybody edits only his own section, with small replacements (the file is shared: read it again just before).
