--!strict
-- SwordHitbox.luau (ModuleScript)
-- Server-authoritative sword hitbox. Public surface: SwordHitbox.init().
-- After init: clients fire SwordSwingEvent on Tool.Activated; this module
-- validates the request, runs per-frame raycasts from the attacker's Head in
-- head.LookVector direction for SWING_DURATION seconds, applies damage via
-- Humanoid:TakeDamage, and fires HitFeedbackEvent back to the attacker for
-- client VFX/SFX. Damage is never trusted from the client.
--
-- Head.LookVector reflects the camera pitch on R6 in first-person, so the ray
-- follows the player's crosshair — including up/down aim. Hit zone (base/mid/
-- tip) is classified by distance from origin rather than by which physical
-- HitSegment part was hit; the Tool still carries HitSegment-tagged parts so
-- findEquippedSword can identify swords.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared      = ReplicatedStorage:WaitForChild("Shared")
local Config      = require(Shared:WaitForChild("Config"))
local LobbyShared = ReplicatedStorage:WaitForChild("LobbyShared")
local LobbyConfig = require(LobbyShared:WaitForChild("LobbyConfig"))

local HIT_SEGMENT_TAG = "HitSegment"

local SwordHitbox = {}

-- Per-Player cooldown table. Keyed by the Player Instance — NOT by Tool —
-- so dropping and re-equipping the sword cannot reset the swing cooldown.
local lastSwingTime: { [Player]: number } = {}

-- Per-Player combo step for combo weapons (greatsword). 1 = the next swing
-- chains into the heavy 2nd hit if it lands inside the combo window; 0 = the
-- next swing starts a fresh combo (plain Attack 1). Measured against
-- lastSwingTime so the window matches the client's mirror exactly.
local comboStep: { [Player]: number } = {}

-- Per-run kill count (NPC kills only — co-op players never count). Cleared by
-- GameManager between runs via SwordHitbox.resetKills().
local killsByPlayer: { [Player]: number } = {}

-- RemoteEvent refs assigned during init(); kept as module-scope upvalues so the
-- raycast/swing helpers defined below can fire HitFeedbackEvent post-init.
local SwordSwingEvent: RemoteEvent? = nil
local HitFeedbackEvent: RemoteEvent? = nil

local initialized = false

-- (Re)use a RemoteEvent under ReplicatedStorage.Shared. Centralized so both the
-- inbound swing event and the outbound feedback event live in the same place.
-- params: name
-- returns: the existing or newly-created RemoteEvent
local function getOrCreateSharedRemote(name: string): RemoteEvent
	local existing = Shared:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = Shared
	return event
end

-- True when `tool` is the player's currently-equipped tool (parented to Character,
-- not Backpack). Used as a validation gate and to abort a swing mid-flight if the
-- player un-equips.
-- params: player, tool
-- returns: boolean
local function isToolEquipped(player: Player, tool: Tool?): boolean
	if not tool or not tool:IsA("Tool") then
		return false
	end
	local char = player.Character
	if not char then
		return false
	end
	return tool.Parent == char
end

-- Find the player's currently-equipped sword Tool by scanning Character for a
-- Tool with at least one HitSegment-tagged BasePart descendant.
-- params: player
-- returns: the equipped sword Tool, or nil
local function findEquippedSword(player: Player): Tool?
	local char = player.Character
	if not char then
		return nil
	end
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") then
			for _, descendant in ipairs(child:GetDescendants()) do
				if descendant:IsA("BasePart") and CollectionService:HasTag(descendant, HIT_SEGMENT_TAG) then
					return child
				end
			end
		end
	end
	return nil
end

-- Map a SegmentType attribute string to its Config damage multiplier.
-- params: segmentType
-- returns: multiplier (0 for unknown types — caller treats as no-damage)
local function multiplierFor(segmentType: string): number
	if segmentType == "tip" then
		return Config.SWORD.TIP_MULTIPLIER
	elseif segmentType == "mid" then
		return Config.SWORD.MID_MULTIPLIER
	elseif segmentType == "base" then
		return Config.SWORD.BASE_MULTIPLIER
	end
	return 0
end

-- True when victimHumanoid belongs to a different Player than attacker.
-- Co-op only: any other Player counts as friendly when FRIENDLY_FIRE is off.
-- Phase 3+ should replace this with a PlayerData.team check from Types.
-- params: attacker, victimHumanoid
-- returns: boolean
local function isFriendlyPlayer(attacker: Player, victimHumanoid: Humanoid): boolean
	local victimChar = victimHumanoid.Parent
	if not victimChar then
		return false
	end
	local victimPlayer = Players:GetPlayerFromCharacter(victimChar :: Instance)
	if not victimPlayer or victimPlayer == attacker then
		return false
	end
	return true
end

-- Read a positive number Tool attribute or fall back to the default. Used to
-- pull SwordGiver's per-weapon multipliers (DamageMultiplier / ReachMultiplier
-- / CooldownMultiplier) without crashing on swords built before this change.
-- params: tool, name, default
-- returns: number
local function readMult(tool: Tool, name: string, default: number): number
	local v = tool:GetAttribute(name)
	if typeof(v) == "number" and v > 0 then
		return v
	end
	return default
end

-- Classify a hit by distance from the attacker's head. Mirrors the legacy
-- segment offsets so TIP_MULTIPLIER/MID_MULTIPLIER/BASE_MULTIPLIER still mean
-- the same thing: far hits = tip (max reward), close hits = base.
-- Thresholds scale with reachMult so weapons with shorter reach (dagger) still
-- have proportional tip/mid/base zones.
-- params: distance, reachMult
-- returns: "base" | "mid" | "tip"
local function classifyZone(distance: number, reachMult: number): string
	if distance > 2.8 * reachMult then
		return "tip"
	elseif distance > 1.5 * reachMult then
		return "mid"
	end
	return "base"
end

-- Run a full swing: each Heartbeat frame, raycast forward from the player's
-- Head in head.LookVector direction (R6 head Motor6D follows the camera pitch
-- in first-person, so this aims where the crosshair points). Aborts cleanly
-- if the player un-equips, dies, or the tool is destroyed mid-swing.
-- Per-weapon damage/reach multipliers are baked onto the Tool by SwordGiver —
-- defaults to 1.0 for swords that lack them.
-- `swingDamageMult` is an extra per-swing multiplier (1 for a normal swing, the
-- weapon's Attack2Damage for the combo payoff hit) applied on top of the
-- weapon's base damage multiplier.
-- params: attacker, tool, swingDamageMult
-- returns: nothing
local function runSwing(attacker: Player, tool: Tool, swingDamageMult: number)
	local attackerChar = attacker.Character
	if not attackerChar then
		return
	end

	-- Player buff: a Might shrine sets a temporary MightMultiplier attribute.
	local mightMult        = (attacker:GetAttribute("MightMultiplier") :: number?) or 1
	local weaponDamageMult = readMult(tool, "DamageMultiplier", 1) * swingDamageMult * mightMult
	local weaponReachMult  = readMult(tool, "ReachMultiplier", 1)
	local maxReach         = Config.SWORD.SEGMENT_RAY_LENGTH * weaponReachMult

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.FilterDescendantsInstances = { attackerChar }
	raycastParams.IgnoreWater = true

	local alreadyHit: { [Humanoid]: boolean } = {}
	local deadline = os.clock() + Config.SWORD.SWING_DURATION

	while os.clock() < deadline do
		if not isToolEquipped(attacker, tool) then
			break
		end
		local char = attacker.Character
		local hum  = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			break
		end
		local head = char and char:FindFirstChild("Head") :: BasePart?
		if not head then
			break
		end

		local origin    = head.Position
		local direction = head.CFrame.LookVector * maxReach
		local result    = workspace:Raycast(origin, direction, raycastParams)
		if result and result.Instance then
			local model  = result.Instance:FindFirstAncestorOfClass("Model")
			local victim = model and model:FindFirstChildOfClass("Humanoid")
			if victim
				and victim.Health > 0
				and not alreadyHit[victim]
				and (Config.SWORD.FRIENDLY_FIRE or not isFriendlyPlayer(attacker, victim))
			then
				local distance = (result.Position - origin).Magnitude
				local zone     = classifyZone(distance, weaponReachMult)
				local damage   = Config.SWORD.BASE_DAMAGE * multiplierFor(zone) * weaponDamageMult
				if damage > 0 then
					victim:TakeDamage(damage)
					alreadyHit[victim] = true
					-- Last-hit kill credit: only for NPC victims (players never
					-- count as kills even with FRIENDLY_FIRE). On lethal hit,
					-- bump the per-run counter and tag the feedback event so
					-- the client knows to pop a coin number alongside the
					-- damage number.
					local killReward: number? = nil
					if victim.Health <= 0
						and not Players:GetPlayerFromCharacter(victim.Parent :: Instance)
					then
						killsByPlayer[attacker] = (killsByPlayer[attacker] or 0) + 1
						killReward = LobbyConfig.COIN_PER_KILL
					end
					if HitFeedbackEvent then
						HitFeedbackEvent:FireClient(attacker, result.Position, zone, damage, killReward)
					end
				end
			end
		end

		RunService.Heartbeat:Wait()
	end
end

-- Validate a swing request from the client and dispatch the swing.
-- All three checks (alive, equipped, cooldown elapsed) must pass; reject silently otherwise.
-- params: player (Player is trusted from OnServerEvent; no client args accepted)
-- returns: nothing
local function onSwingRequested(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local tool = findEquippedSword(player)
	if not tool or not isToolEquipped(player, tool) then
		return
	end

	local now  = os.clock()
	local last = lastSwingTime[player] or -math.huge
	local cooldown    = Config.SWORD.SWING_COOLDOWN * readMult(tool, "CooldownMultiplier", 1)
	local comboWindow = readMult(tool, "ComboWindow", 0)

	-- Combo resolution (combo weapons only). The heavy Attack 2 is a valid chain
	-- when the previous swing was Attack 1 and this one lands inside the combo
	-- window. A valid finisher bypasses the normal swing cooldown — the chain is
	-- meant to flow faster than the cooldown — but it still can't be spammed:
	-- it requires a preceding Attack 1 and resets the combo afterward, so DPS is
	-- bounded by Attack 1's cooldown either way. Anything else is a normal swing
	-- and must respect the cooldown.
	local swingDamageMult = 1
	local isComboFinisher = comboWindow > 0
		and comboStep[player] == 1
		and (now - last) <= comboWindow

	if isComboFinisher then
		swingDamageMult  = readMult(tool, "Attack2Damage", 1)
		comboStep[player] = 0  -- payoff spent; next swing starts a fresh combo
	else
		-- Cooldown is keyed by Player, not Tool: dropping and re-equipping the
		-- sword intentionally does NOT reset cooldown. Stops an exploiter from
		-- spamming equip/unequip to bypass the swing-rate cap.
		if now - last < cooldown then
			return
		end
		comboStep[player] = (comboWindow > 0) and 1 or 0  -- Attack 1 arms the combo
	end

	lastSwingTime[player] = now

	print(string.format("[SwordHitbox] %s swings (tool=%s, dmgx=%.2f)", player.Name, tool.Name, swingDamageMult))
	task.spawn(runSwing, player, tool, swingDamageMult)
end

-- Read the per-run kill count for `player`. Returns 0 if no kills recorded.
-- GameManager calls this in cleanupRun to bundle kills into TeleportData.
function SwordHitbox.getKills(player: Player): number
	return killsByPlayer[player] or 0
end

-- Clear the kill counter for every player. GameManager calls this at the
-- start of a fresh run so kills don't accumulate across runs in the same
-- server (Studio loop testing).
function SwordHitbox.resetKills()
	killsByPlayer = {}
end

-- Public entry point. Wires the RemoteEvents and server listeners.
-- Safe to call multiple times; subsequent calls are no-ops.
-- params: none
-- returns: nothing
function SwordHitbox.init()
	if initialized then
		return
	end
	initialized = true

	SwordSwingEvent = getOrCreateSharedRemote("SwordSwingEvent")
	HitFeedbackEvent = getOrCreateSharedRemote("HitFeedbackEvent")
	local swingEvent = SwordSwingEvent :: RemoteEvent
	swingEvent.OnServerEvent:Connect(onSwingRequested)
	Players.PlayerRemoving:Connect(function(player)
		lastSwingTime[player] = nil
		killsByPlayer[player] = nil
		comboStep[player]     = nil
	end)
end

return SwordHitbox
