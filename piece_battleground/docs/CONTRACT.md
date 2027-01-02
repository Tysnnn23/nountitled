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


# Round 3: Kong Gun
The developer has approved rounds 1 and 2 and asks for the first special attack. What he asked: section 5 of the specification (`/tmp/claude-0/s/791550625914/scratchpad/game/spec.md`, lines "5. KONG GUN"), section 10, and "for now just put it as a tool in the inventory bar". Only this attack is built now; the structure (one table `Config.Attacks`, one id) must welcome the next ones, but nothing of them is written, shown or announced.

What he corrected until now, and that must not come back: an arm that is badly placed or reads like a tube; movements hidden behind the smoke; exaggerated jumps; sounds badly chosen, voices; anything that does not look like his video. **His video is the model: copy its poses, its order, its effects, its sound.** The model of the fighter is approved and is not touched.
The pictures carry titles and subtitles: never copy a word of them anywhere. The only name of the attack is "Kong Gun" (id `KongGun`).

## The reference, V2 (737 s, 60 fps, path above)
Sheets, numbers = hundredths of a second in the video: `/tmp/claude-0/s/791550625914/scratchpad/work/kg/a1.jpg` (288.2-300 s), `a2.jpg` (300.2-312 s), `g.jpg` (the same blow in gameplay, seen from behind, 285.9-287.9 s), `sound.png` (sound 285.5-312 s). `sheet.sh start duration fps columns width out.jpg` in the same folder makes others: make yours, larger, of the moments that concern you.
1. **The arm sinks into itself** (288.5-295.1): forearm raised, fist closed; the forearm is pushed down into the upper arm, thick folds pile up at the wrist like an accordion (black, with a crimson edge), until the fist sits flush on an arm that has become a ball. Teeth clenched, a glare. Sound: **a steel ratchet that speeds up**, over a low tone. In gameplay (286.27-286.66): orange, gold and black burst around him, then the swollen arm held high behind the head, body turned away, knees drawn up.
2. **He springs** (295.2-295.9): toes on the ground, legs wide, knees bent; he is gone: a ring of dust, lines going up, then a white burst. Sound: a spring let go, tone falling from 1000 to 100 Hz at 295.21, then the roar of a jet, 295.7-298.3.
3. **He flies low along the ground toward the enemy** (296.0-303.6): body lying, head first, a large white star bursting behind him, smoke streaming back; one arm forward and low, the other, the loaded one, drawn back behind the shoulder: a black ball with concentric crimson rings where the fist is.
4. **The arm shoots out** (307.8-308.2): the ball is brought beside the target, then the whole arm jumps to its full length in two frames, perfectly straight, longer than normal, the giant fist at the end; white spikes at the contact; the trunk has turned with it (the back is seen), legs trailing. From 309.7: white spikes around the head of the target, then he is thrown far away in a tunnel of blue and white rays.
5. **Follow-through** (308.2-308.7): the blow goes on past the target, low, the trunk turned right round; the other arm flies up behind; smoke draws a loop around him; he comes down and is back in his stance. In gameplay a white star with many points and a ring stand around him at the blow (286.79-287.0).
Sound of the blow: 308.2, 309.12, and the big one at **310.05**, with a long tail. Voices: 299.0-301.2, 302.7-305.5, 307.1-308.4: never use them.

Times of our version: `Config.Attacks.KongGun` (Launch 0.5, At 0.72, Length 1.25): 0-0.5 the arm sinks and he turns; 0.5 he springs; 0.5-0.72 low flight; 0.72 the arm shoots out (full length at most 0.03 s later, held about 0.12 s); until 1.25 follow-through and return. It must read from behind, which is how the player sees it, at small size.

## Interfaces
```lua
-- Attacks/KongGun.luau, in ReplicatedStorage/Transformation (BODY): pure, no state, like Strikes.luau
KongGun.apply(age: number, pose: Poses.Pose): boolean     -- lays the attack over the pose; true once it is over (Length + Settle)
-- Poses.luau (BODY): new parameters RReach, LReach = (upper arm, forearm, 0), length compared with the built one: 1 = as built, 0.25 = sunk into the arm, 2 = stretched
-- Rig.luau (BODY)
rig:Attack(id: string, age: number)           -- starts it, already `age` seconds old; replaces a hit or an attack without a jump
rig:StopAttack()                              -- it was interrupted: melts away
-- rig:Point("RightFist"), "RightElbow", "RightShoulder" follow the arm whatever its length
-- Server (SERVER)
AttackService.request(player, id: unknown): boolean       -- remote Request receives ("Attack", id); the client gives nothing else. Writes AttackName then AttackStart on the character and Ready_<id> on the player
AttackService.isBusy(player): boolean                     -- no basic attack meanwhile; starting an attack ends the running series of basic hits once its blow has landed (a hit can be continued by Kong Gun), never erases a blow already due
Remotes.AttackImpact  server -> clients near: (attackerUserId: number, id: string, at: Vector3, way: Vector3, target: Model?, isHit: boolean)   -- way: unit, where the blow goes. One per enemy really hurt; when nobody is hit but a wall stands in the box, one with target nil, isHit false and `at` on the wall. target also arrives as nil when his body is not loaded on that client: isHit tells the two apart
-- The server puts a copy of each tool of ReplicatedStorage.Transformation.Tools in the Backpack when the 9 seconds are over, in Order, and takes them back when the transformation ends, whatever the reason
-- Client (CLIENT)
Input.attack(id: string): boolean             -- tool chosen in the bar (starts at once, then the tool is put away, so that the left click stays the basic attack), touch button, gamepad (Config.Keys.GamepadAttack); the local player sees his attack at once, the attributes of the server show it to the others and correct him
-- src/ReplicatedStorage/Transformation/Tools/Kong Gun.tool/   same format as src/StarterPack/Transformation.tool
-- Sounds.luau (AUDIO)
Sounds.attack(root: BasePart, id: string, age: number): Playing?    -- ratchet, spring, flight and swing in one clip whose time 0 is the start of the attack; fades at once with Sounds.Fade/Destroy when it is interrupted
Sounds.attackImpact(at: Vector3, id: string, isHit: boolean)
-- Fx.luau (EFFECTS)
fx:Attack(id: string, age: number) ; fx:StopAttack() ; fx:AttackImpact(id: string, at: Vector3, way: Vector3, isHit: boolean)
```
Files: BODY = `Attacks/KongGun.luau, Poses.luau, Rig.luau, Strikes.luau` only if the new parameters ask for it, `tests/kong_gun.luau, tests/rig.spec.luau, tests/client_curves.luau, tools/preview/*`. SERVER = `ServerScriptService/Transformation/*, tests/server*.luau, tools/build_place.py, tools/verify_place.*, tools/sourcemap.py` (a `.tool` folder inside ReplicatedStorage). CLIENT = `Controller, View, Input, Hud, Series, Lunge, CameraRig, Motion, init.client, StarterPack, ReplicatedStorage/Transformation/Tools, tests/client_{input,life,mock}.luau`. AUDIO = `Sounds.luau, tools/cut_audio.py, assets/audio/*, Config.Sound, tests/sounds.luau`. EFFECTS = `Fx.luau, FxKit/*, assets/transformation_fx.fbx, assets/build/*, assets/textures/*, Config.Effects, tests/fx*.luau, tools/preview_fx/*`. In `Config.luau` only your own section and the keys you need in `Config.Attacks.KongGun`, with small replacements (read it again just before). Everything that worked before still works: the old tests must pass.

## Corrections after the first film (they win over what is written above)
Frames of the reference to look at: `/tmp/claude-0/s/791550625914/scratchpad/work/kg/lead/r1.jpg` (gameplay, 30 pictures a second), `r2.jpg` (the blow, 307.8-308.8 s), `r3.jpg` (301-308 s). Ours, first film: `t1.jpg` (player's camera), `t2.jpg` (side), `t3.jpg` (slow), `t4.jpg` (after basic hits, then a wall), same folder; the film is in `../film/kong.mp4`.
1. **He strikes with the LEFT arm.** In r2.jpg he flies to the left of the picture with his chest to us and the loaded arm on top, then shows his back with the stretched arm at the bottom: both can only be the left one. The whole attack is mirrored: wind-up, flight (the RIGHT arm forward and low), blow, follow-through (the RIGHT arm flies up behind). His stance already holds the left arm raised beside the head: the wind-up starts from there.
2. **The forearm is what shoots out.** In r2.jpg the upper arm stays a big round black ball at the shoulder, the sleeve of the jacket does not stretch, and the forearm with its fist makes the length. Same total reach as now.
3. **The fist lands on the enemy.** At its full length the fist is on his axis (less than 1 stud aside) and at the height of the chest of an ordinary avatar (its centre 3 to 3.8 studs above the ground), its front at `Gap` (11.5 studs from his middle). An enemy who is nearer than Gap is run through for one or two pictures and leaves with the fist; the arm is not shortened for him.
4. **The fist stops on a wall.** `rig.room` (number, studs from the middle of the body straight ahead to the wall, math.huge = none; written by View before rig:Update, for every fighter that it shows) limits the length of the arm: the front of the fist stays on the wall, the arm between the two keeps the volume it would lose in length. KongGun.apply(age, pose, room: number?).
5. **The flight has no dead stop.** The speed is chosen so that he arrives at Gap when the arm shoots out, never more than Dash; same before a wall. On slopes and stairs that somebody can walk up, he follows the ground.
6. **The player has to see his blow.** From his own camera the body hid the enemy and the arm. The camera may move a little aside and up during the attack, smoothly, and come back.
7. Throw = 125, Lift = 55: who is thrown rises above the horizon and can be seen over the fighter.
8. The tunnel of rays starts at the point of impact and goes away from him: nothing of it behind this point, in front of his legs or of his belly. On a wall the cracks are larger than he is, so that they are seen around him from behind.
9. Sound: the swing gives way to the blow; both together, with the volumes of Config, stay under full scale.

## Asked afterwards by the developer
- A mannequin with endless health to try the attacks on: `ServerScriptService/Transformation/Mannequins.luau`, `Config.Mannequin` (done by the lead, with its tests). It is a target like any other.
- Later, not now: attacks for who is not transformed (Jet Pistol, Jet Gatling, Red Hawk, Elephant Gun, Grizzly Magnum), then the other attacks of the transformation.
