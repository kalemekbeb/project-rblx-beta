--!strict
-- ConsumableEffects.luau (ModuleScript)
-- SERVER-side effects for quick-slot consumables and throwables. InventoryManager
-- calls ConsumableEffects.use(player, defId, charge, aim) when the player uses
-- their active quick item (aim = the client's crosshair direction for throws);
-- the stack is only consumed when this returns true, so "no
-- effect" situations (full health, busy, unknown item) never waste a charge.
--
-- Effects (values in Config.CONSUMABLES; damage from ItemData wiki stats):
--   bandage / surgical_kit — wrap animation (orbiting bandage, green sparkles,
--                            floating + signs), then heal (15 / full)
--   potion_of_healing      — drink animation, then 20 HP over 20s (wiki)
--   potion_of_protection   — drink, then a 10 HP physical damage shield for 24s
--                            (ShieldHP attribute, consumed by PlayerLoadout)
--   potion_of_invisibility — drink, then invisible for 11s (wiki)
--   throwing_knife / francisca_axe / torch — charge-up throw: hold to charge,
--                            release to fly. Charge scales speed AND gravity
--                            compensation, so a full charge flies straight.
--   ConsumableEffects.torchMelee(player) — non-consuming bash with a held torch.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemData = require(ReplicatedStorage:WaitForChild("ItemData"))
local PlayerLoadout = require(script.Parent:WaitForChild("PlayerLoadout"))

local CFG = Config.CONSUMABLES

local ConsumableEffects = {}

-- One use-sequence (drink/wrap) at a time per player.
local busy: { [Player]: boolean } = {}
-- Heal-over-time generation token: re-drinking restarts the HoT.
local hotToken: { [Player]: number } = {}
-- Torch melee cooldown stamps.
local meleeAt: { [Player]: number } = {}
-- Live protection-shield bubble per player (so a re-drink replaces it).
local shieldBubble: { [Player]: BasePart } = {}

-- The player's live humanoid + root part, or nil when dead/missing.
local function living(player: Player): (Humanoid?, Model?, BasePart?)
	local char = player.Character
	if not char then
		return nil, nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil, nil, nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	return hum, char, (hrp and hrp:IsA("BasePart")) and hrp or nil
end

-- The held consumable Tool (built by SwordGiver), if currently equipped.
local function heldTool(char: Model): Tool?
	local t = char:FindFirstChild("HeldItem")
	return (t and t:IsA("Tool")) and t or nil
end

-- ── Use animations (procedural, server-side) ──────────────────────────────────

-- Tip the held item up toward the face over `duration` (drinking), stepped so it
-- replicates without per-frame churn. Restores the grip after.
local function drinkAnimation(player: Player, duration: number)
	local _, char = living(player)
	local tool = char and heldTool(char :: Model)
	local original = tool and tool.Grip
	local steps = 6
	for i = 1, steps do
		if tool and tool.Parent and original then
			tool.Grip = (original :: CFrame) * CFrame.Angles(math.rad(-15 * i), 0, 0) * CFrame.new(0, 0.05 * i, 0)
		end
		task.wait(duration / steps)
	end
	if tool and tool.Parent and original then
		tool.Grip = original :: CFrame
	end
end

-- Bandage wrap: a strip orbits the torso while green sparkles + floating "+"
-- signs play, for `duration` seconds.
local function wrapAnimation(player: Player, duration: number)
	local _, char, hrp = living(player)
	if not char or not hrp then
		task.wait(duration)
		return
	end
	local torso = (char :: Model):FindFirstChild("Torso") :: BasePart? or hrp

	-- Green healing sparkles on the torso.
	local att = Instance.new("Attachment")
	att.Name = "HealFx"
	att.Parent = torso
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(Color3.fromRGB(110, 230, 120))
	sparkle.Lifetime = NumberRange.new(0.5, 0.9)
	sparkle.Rate = 22
	sparkle.Speed = NumberRange.new(1, 2.5)
	sparkle.SpreadAngle = Vector2.new(70, 70)
	sparkle.Size = NumberSequence.new(0.22)
	sparkle.Transparency = NumberSequence.new(0.25)
	sparkle.LightEmission = 0.6
	sparkle.Parent = att

	-- The orbiting bandage strip.
	local strip = Instance.new("Part")
	strip.Name = "BandageWrap"
	strip.Size = Vector3.new(0.22, 0.22, 1.5)
	strip.Color = Color3.fromRGB(235, 230, 215)
	strip.Material = Enum.Material.Fabric
	strip.Anchored = true
	strip.CanCollide = false
	strip.CastShadow = false
	strip.Parent = char

	-- Floating "+" signs, spawned a few times across the wrap.
	local function plusSign()
		local p = Instance.new("Part")
		p.Size = Vector3.new(0.2, 0.2, 0.2)
		p.Transparency = 1
		p.Anchored = true
		p.CanCollide = false
		p.CFrame = CFrame.new(torso.Position + Vector3.new(math.random(-10, 10) / 10, 0.5, math.random(-10, 10) / 10))
		p.Parent = char
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(40, 40)
		bb.AlwaysOnTop = true
		bb.Parent = p
		local txt = Instance.new("TextLabel")
		txt.BackgroundTransparency = 1
		txt.Size = UDim2.fromScale(1, 1)
		txt.Font = Enum.Font.GothamBold
		txt.TextScaled = true
		txt.Text = "+"
		txt.TextColor3 = Color3.fromRGB(110, 230, 120)
		txt.Parent = bb
		task.spawn(function()
			for _ = 1, 8 do
				if not p.Parent then return end
				p.CFrame += Vector3.new(0, 0.25, 0)
				txt.TextTransparency += 0.12
				task.wait(0.1)
			end
			p:Destroy()
		end)
		Debris:AddItem(p, 1.2)
	end

	-- Orbit loop: circles the torso, drifting up and down like a wrapping motion.
	local t0 = os.clock()
	local nextPlus = 0
	while os.clock() - t0 < duration do
		local elapsed = os.clock() - t0
		if torso.Parent then
			local angle = elapsed * 9
			strip.CFrame = CFrame.new(torso.Position)
				* CFrame.Angles(0, angle, 0)
				* CFrame.new(0, math.sin(elapsed * 5) * 0.55, -1.15)
		end
		if elapsed >= nextPlus then
			nextPlus += duration / 3
			plusSign()
		end
		task.wait(0.05)
	end
	strip:Destroy()
	att:Destroy()
end

-- ── Heals ─────────────────────────────────────────────────────────────────────

-- Bandage / surgical kit: wrap animation, then heal (flat amount, or full when
-- `amount` is nil).
local function makeWrapHeal(amount: number?, duration: number): (Player) -> (boolean, string?)
	return function(player: Player): (boolean, string?)
		local hum = living(player)
		if not hum then
			return false, "No character"
		end
		if hum.Health >= hum.MaxHealth then
			return false, "Health is full"
		end
		if busy[player] then
			return false, "Busy"
		end
		busy[player] = true
		wrapAnimation(player, duration)
		busy[player] = nil
		local hum2 = living(player)
		if not hum2 then
			return false, "No character"
		end
		hum2.Health = if amount then math.min(hum2.MaxHealth, hum2.Health + amount) else hum2.MaxHealth
		return true
	end
end

-- Drink, then run `effect`. Shared guard/sequence for all potions.
local function makeDrink(effect: (Player) -> ()): (Player) -> (boolean, string?)
	return function(player: Player): (boolean, string?)
		local hum = living(player)
		if not hum then
			return false, "No character"
		end
		if busy[player] then
			return false, "Busy"
		end
		busy[player] = true
		drinkAnimation(player, CFG.DRINK_TIME)
		busy[player] = nil
		if not living(player) then
			return false, "No character"
		end
		effect(player)
		return true
	end
end

-- Potion of Healing: 20 HP over 20s (wiki). Re-drinking restarts the effect.
local function healOverTime(player: Player)
	local token = (hotToken[player] or 0) + 1
	hotToken[player] = token
	task.spawn(function()
		local ticks = CFG.HEALING_POTION_DURATION
		local perTick = CFG.HEALING_POTION_TOTAL / ticks
		for _ = 1, ticks do
			task.wait(1)
			if hotToken[player] ~= token or not player.Parent then
				return
			end
			local hum = living(player)
			if not hum then
				return
			end
			hum.Health = math.min(hum.MaxHealth, hum.Health + perTick)
		end
	end)
end

-- Protection bubble: a translucent blue forcefield oval around the drinker for
-- the shield's duration. It's parented to WORKSPACE (not the character) and
-- welded to the root, so the default first-person camera — which hides the
-- local character's OWN parts — leaves it visible to the owner as well.
local function clearShieldBubble(player: Player)
	local bubble = shieldBubble[player]
	if not bubble then
		return
	end
	shieldBubble[player] = nil
	if bubble.Parent then
		-- Fade the inward-facing inner shell out in lockstep with the outer.
		local inner = bubble:FindFirstChild("Inner")
		if inner and inner:IsA("BasePart") then
			TweenService:Create(inner, TweenInfo.new(0.35), { Transparency = 1 }):Play()
			local im = inner:FindFirstChildOfClass("SpecialMesh")
			if im then
				TweenService:Create(im, TweenInfo.new(0.35), { Scale = Vector3.new(-0.5, 0.5, 0.5) }):Play()
			end
		end
		local tw = TweenService:Create(bubble, TweenInfo.new(0.35), {
			Transparency = 1,
			Size = Vector3.new(0.5, 0.5, 0.5),
		})
		tw.Completed:Connect(function()
			bubble:Destroy()
		end)
		tw:Play()
	end
end

local function spawnShieldBubble(player: Player, char: Model, duration: number)
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	-- Replace any prior bubble (re-drink) instantly.
	local prior = shieldBubble[player]
	if prior then
		shieldBubble[player] = nil
		prior:Destroy()
	end

	local bubble = Instance.new("Part")
	bubble.Name = "ProtectionBubble"
	bubble.Shape = Enum.PartType.Ball
	bubble.Color = Color3.fromRGB(80, 150, 255)
	bubble.Material = Enum.Material.ForceField
	bubble.Transparency = 0.3
	bubble.CanCollide = false
	bubble.CanQuery = false -- never block sword / throw raycasts
	bubble.CanTouch = false
	bubble.CastShadow = false
	bubble.Massless = true
	bubble.CFrame = (hrp :: BasePart).CFrame
	bubble.Parent = workspace

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hrp :: BasePart
	weld.Part1 = bubble
	weld.Parent = bubble

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(90, 160, 255)
	light.Brightness = 1.2
	light.Range = 10
	light.Parent = bubble

	-- Inner shell: an INWARD-facing copy of the oval. A normal part/ball is
	-- back-face culled, so when the camera sits inside the bubble (first person)
	-- the outer shell renders nothing. A SpecialMesh sphere with a negated axis
	-- flips the winding so its faces point inward — visible from inside. (Each
	-- shell is culled in the other's view, so they never z-fight.)
	local inner = Instance.new("Part")
	inner.Name = "Inner"
	inner.Size = Vector3.new(1, 1, 1)
	inner.Color = bubble.Color
	inner.Material = Enum.Material.ForceField
	inner.Transparency = 0.45
	inner.CanCollide = false
	inner.CanQuery = false
	inner.CanTouch = false
	inner.CastShadow = false
	inner.Massless = true
	inner.CFrame = (hrp :: BasePart).CFrame
	inner.Parent = bubble
	local innerMesh = Instance.new("SpecialMesh")
	innerMesh.MeshType = Enum.MeshType.Sphere
	innerMesh.Scale = Vector3.new(-0.5, 0.5, 0.5) -- negative X → normals face inward
	innerMesh.Parent = inner
	local innerWeld = Instance.new("WeldConstraint")
	innerWeld.Part0 = hrp :: BasePart
	innerWeld.Part1 = inner
	innerWeld.Parent = inner

	-- Pop-in to a taller-than-wide oval (outer Size + inner mesh Scale together).
	bubble.Size = Vector3.new(0.5, 0.5, 0.5)
	local popIn = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(bubble, popIn, { Size = Vector3.new(7, 8.5, 7) }):Play()
	TweenService:Create(innerMesh, popIn, { Scale = Vector3.new(-7, 8.5, 7) }):Play()

	shieldBubble[player] = bubble
	-- Backstop: if the owner dies (weld breaks) the cleanup logic may miss it.
	Debris:AddItem(bubble, duration + 1)
end

-- Potion of Protection: a flat 10 HP physical shield for 24s (wiki). Stored as a
-- ShieldHP attribute; PlayerLoadout.applyDamage drains it before armour DR. A
-- blue forcefield oval visualises the shield for its duration.
local function protection(player: Player)
	local _, char = living(player)
	if not char then
		return
	end
	local c = char :: Model
	local token = ((c:GetAttribute("ShieldToken") or 0) :: number) + 1
	c:SetAttribute("ShieldToken", token)
	c:SetAttribute("ShieldHP", CFG.PROTECTION_SHIELD_HP)
	spawnShieldBubble(player, c, CFG.PROTECTION_DURATION)
	task.delay(CFG.PROTECTION_DURATION, function()
		if c.Parent and c:GetAttribute("ShieldToken") == token then
			c:SetAttribute("ShieldHP", nil)
			clearShieldBubble(player)
		end
	end)
end

-- Potion of Invisibility: 11s of transparency (wiki duration; the wiki's
-- break-on-action rule is not simulated yet).
local function invisibility(player: Player)
	local _, char = living(player)
	if not char then
		return
	end
	local c = char :: Model
	local token = (c:GetAttribute("InvisToken") or 0) :: number + 1
	c:SetAttribute("InvisToken", token)
	for _, d in c:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			d.Transparency = CFG.INVIS_TRANSPARENCY
		elseif d:IsA("Decal") then
			d.Transparency = 1
		end
	end
	task.delay(CFG.INVIS_DURATION, function()
		if not c.Parent or c:GetAttribute("InvisToken") ~= token then
			return
		end
		for _, d in c:GetDescendants() do
			if (d:IsA("BasePart") and d.Name ~= "HumanoidRootPart") or d:IsA("Decal") then
				(d :: BasePart).Transparency = 0
			end
		end
	end)
end

-- Attach an E "Take" prompt to a landed throwable. Picking it up returns ONE
-- unit of `defId` (the thrown unit was already spent from the stack) to whoever
-- grabs it, then removes the world projectile.
local function addThrowPickup(blade: BasePart, defId: string)
	local def = ItemData.getItem(defId)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = (def and def.displayName) or "Item"
	prompt.ActionText = "Take"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = blade
	local taken = false
	prompt.Triggered:Connect(function(grabber: Player)
		if taken then
			return
		end
		local f = ServerStorage:FindFirstChild("InventoryAddItem")
		if f and f:IsA("BindableFunction") then
			local ok, added = pcall(function()
				return f:Invoke(grabber, defId, 1)
			end)
			if ok and type(added) == "number" and added > 0 then
				taken = true
				blade:Destroy()
			end
		end
	end)
end

-- ── Charge-up throwables ──────────────────────────────────────────────────────
-- charge 0..1 (hold time / CHARGE_TIME, clamped by the server): speed lerps
-- MIN→MAX and an anti-gravity force scales with charge, so a full charge flies
-- fast and dead straight while a quick flick lobs in an arc. On landing a torch
-- drops to the floor and keeps glowing; a knife sticks where it lands. Both can
-- be picked back up with E — unless they hit an enemy, which despawns them.
local function makeThrow(defId: string): (Player, number?, Vector3?) -> (boolean, string?)
	return function(player: Player, charge: number?, aim: Vector3?): (boolean, string?)
		local _, char, hrp = living(player)
		if not char or not hrp then
			return false, "No character"
		end
		if busy[player] then
			return false, "Busy"
		end
		local c = math.clamp(tonumber(charge) or 0, 0, 1)
		local def = ItemData.getItem(defId)
		local damage = (def and def.weapon and def.weapon.physicalBaseDamage) or 10
		local isTorch = defId == "torch"

		-- Aim along the player's CROSSHAIR (camera look, which includes up/down
		-- pitch) so throws from high/low ground travel toward the reticle. Fall
		-- back to the head, then the flat root forward, if no aim was sent. With
		-- gravity compensation scaling by charge, a full charge then flies dead
		-- straight along this line; a weak throw droops below it.
		local look: Vector3
		if typeof(aim) == "Vector3" and aim.Magnitude > 1e-3 then
			look = aim.Unit
		else
			local head = char:FindFirstChild("Head") :: BasePart?
			look = (head and head.CFrame.LookVector) or hrp.CFrame.LookVector
		end
		local blade = Instance.new("Part")
		blade.Name = "Thrown_" .. defId
		blade.Size = if isTorch then Vector3.new(0.25, 0.25, 1.5) else Vector3.new(0.2, 0.2, 1.2)
		blade.CFrame = CFrame.lookAlong(hrp.Position + look * 2.5 + Vector3.new(0, 0.5, 0), look)
		blade.Color = if isTorch then Color3.fromRGB(120, 85, 55) else Color3.fromRGB(175, 180, 190)
		blade.Material = if isTorch then Enum.Material.Wood else Enum.Material.Metal
		blade.CanCollide = false
		blade.Parent = workspace
		blade.AssemblyLinearVelocity = look * (CFG.THROW_SPEED_MIN + (CFG.THROW_SPEED_MAX - CFG.THROW_SPEED_MIN) * c)

		-- A thrown torch keeps burning: flame ball + light travel with it.
		if isTorch then
			local flame = Instance.new("Part")
			flame.Name = "Flame"
			flame.Shape = Enum.PartType.Ball
			flame.Size = Vector3.new(0.45, 0.45, 0.45)
			flame.Color = Color3.fromRGB(255, 150, 50)
			flame.Material = Enum.Material.Neon
			flame.CanCollide = false
			flame.Massless = true
			flame.CFrame = blade.CFrame * CFrame.new(0, 0, -0.75)
			flame.Parent = blade
			local weldF = Instance.new("WeldConstraint")
			weldF.Part0 = blade
			weldF.Part1 = flame
			weldF.Parent = blade
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 170, 80)
			light.Brightness = CFG.TORCH_BRIGHTNESS
			light.Range = CFG.TORCH_RANGE * 0.75
			light.Shadows = false
			light.Parent = flame
		end

		-- Gravity compensation scales with charge: full charge = straight line.
		local mass = blade.AssemblyMass
		local att = Instance.new("Attachment")
		att.Parent = blade
		local force = Instance.new("VectorForce")
		force.Attachment0 = att
		force.RelativeTo = Enum.ActuatorRelativeTo.World
		force.Force = Vector3.new(0, workspace.Gravity * mass * c, 0)
		force.Parent = blade

		local PICKUP_LIFETIME = 30 -- a landed throwable waits this long to be grabbed

		local landed = false
		local hitOnce = false
		blade.Touched:Connect(function(hit: BasePart)
			if hitOnce then
				return
			end
			if hit:IsDescendantOf(char) then
				return -- never collide with the thrower
			end
			local model = hit:FindFirstAncestorOfClass("Model")
			local hum = model and model:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				-- Enemy/player hit: deal damage and despawn (no pickup).
				hitOnce = true
				if Players:GetPlayerFromCharacter(model :: Instance) then
					PlayerLoadout.applyDamage(hum, damage) -- armour applies
				else
					hum:TakeDamage(damage) -- monsters take it raw
				end
				blade:Destroy()
				return
			end
			if not hit.CanCollide then
				return -- pass through non-solid props
			end

			-- Landed on world geometry.
			hitOnce = true
			landed = true
			force:Destroy() -- end the straight-line / anti-gravity assist
			att:Destroy()
			if isTorch then
				-- Torch: fall to the floor under gravity and keep lighting the area.
				blade.CanCollide = true
				-- Kill the horizontal carry so it drops near the impact, not past it.
				blade.AssemblyLinearVelocity = Vector3.new(0, math.min(blade.AssemblyLinearVelocity.Y, 0), 0)
				task.delay(1.5, function()
					if blade.Parent then
						blade.Anchored = true -- settle once it's on the floor
					end
				end)
			else
				-- Throwing knife / axe: stick where it landed.
				blade.Anchored = true
			end
			addThrowPickup(blade, defId)
			Debris:AddItem(blade, PICKUP_LIFETIME)
		end)
		-- A throw that never lands (flew off into the void) despawns after its flight.
		task.delay(CFG.THROW_LIFETIME + (if isTorch then 2 else 0), function()
			if not landed and blade.Parent then
				blade:Destroy()
			end
		end)
		return true
	end
end

-- ── Torch melee (LMB bash; does NOT consume the torch) ───────────────────────
function ConsumableEffects.torchMelee(player: Player): (boolean, string?)
	local _, char, hrp = living(player)
	if not char or not hrp then
		return false, "No character"
	end
	if busy[player] then
		return false, "Busy"
	end
	local now = os.clock()
	if now - (meleeAt[player] or 0) < CFG.TORCH_MELEE_COOLDOWN then
		return false, "Too soon"
	end
	meleeAt[player] = now

	-- Quick swing on the held tool for feedback.
	task.spawn(function()
		local tool = heldTool(char :: Model)
		local original = tool and tool.Grip
		if tool and original then
			tool.Grip = (original :: CFrame) * CFrame.Angles(math.rad(-55), 0, 0)
			task.wait(0.12)
			if tool.Parent then
				tool.Grip = original :: CFrame
			end
		end
	end)

	local def = ItemData.getItem("torch")
	local damage = (def and def.weapon and def.weapon.physicalBaseDamage) or 9

	-- Box sweep in front of the character.
	local look = hrp.CFrame.LookVector
	local center = CFrame.lookAlong(hrp.Position + look * (CFG.TORCH_MELEE_RANGE / 2), look)
	local parts = workspace:GetPartBoundsInBox(center, Vector3.new(4.5, 4.5, CFG.TORCH_MELEE_RANGE))
	local hitHumanoids: { [Humanoid]: boolean } = {}
	for _, p in parts do
		local model = p:FindFirstAncestorOfClass("Model")
		if model and model ~= char then
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and not hitHumanoids[hum] then
				hitHumanoids[hum] = true
				if Players:GetPlayerFromCharacter(model) then
					PlayerLoadout.applyDamage(hum, damage)
				else
					hum:TakeDamage(damage)
				end
			end
		end
	end
	return true
end

-- ── Dispatch ──────────────────────────────────────────────────────────────────
local EFFECTS: { [string]: (Player, number?, Vector3?) -> (boolean, string?) } = {
	bandage = function(player, _charge)
		return makeWrapHeal(CFG.BANDAGE_HEAL, CFG.BANDAGE_TIME)(player)
	end,
	surgical_kit = function(player, _charge)
		return makeWrapHeal(nil, CFG.BANDAGE_TIME * 1.6)(player)
	end,
	potion_of_healing = function(player, _charge)
		return makeDrink(healOverTime)(player)
	end,
	potion_of_protection = function(player, _charge)
		return makeDrink(protection)(player)
	end,
	potion_of_invisibility = function(player, _charge)
		return makeDrink(invisibility)(player)
	end,
	throwing_knife = makeThrow("throwing_knife"),
	francisca_axe = makeThrow("francisca_axe"),
	torch = makeThrow("torch"), -- RMB charge-throw; LMB melee is torchMelee()
}

-- Apply the effect for `defId`. Returns (ok, err); the caller only consumes the
-- stack when ok is true, so unusable items never burn a charge.
function ConsumableEffects.use(player: Player, defId: string, charge: number?, aim: Vector3?): (boolean, string?)
	local fx = EFFECTS[defId]
	if not fx then
		return false, "Can't use that"
	end
	return fx(player, charge, aim)
end

Players.PlayerRemoving:Connect(function(player)
	busy[player] = nil
	hotToken[player] = nil
	meleeAt[player] = nil
	local bubble = shieldBubble[player]
	if bubble then
		bubble:Destroy()
	end
	shieldBubble[player] = nil
end)

return ConsumableEffects
