--!strict
-- PlayerLoadout.luau (ModuleScript)
-- Dungeon-side per-player loadout: what Weapon and Armour each player brought
-- in from the lobby, plus the helpers other systems use to apply that gear.
--
-- Data flow:
--   1. Lobby's LobbyManager packs `equipped` into TeleportData keyed by userId
--      string when starting a run.
--   2. On PlayerAdded here, we read player:GetJoinData().TeleportData.equipped
--      and store the player's Weapon/Armour ids (falling back to STARTER_ITEMS
--      when the player isn't from a teleport — e.g. direct-Studio testing).
--   3. SwordGiver calls getWeaponStats(player) when building the sword Tool so
--      the right tint/damage/reach/cooldown is baked into Tool attributes.
--   4. SkeletonAI and DarknessManager call applyDamage(humanoid, baseDamage)
--      instead of humanoid:TakeDamage so armour reduction applies uniformly.
--   5. On CharacterAdded, we bump Humanoid.MaxHealth by the armour's bonus.
--
-- Public surface:
--   PlayerLoadout.init()
--   PlayerLoadout.getEquipped(player)      -> { Weapon: string?, Armour: string? }
--   PlayerLoadout.getWeaponStats(player)   -> WeaponStats
--   PlayerLoadout.getArmourStats(player)   -> ArmourStats
--   PlayerLoadout.applyDamage(victim, baseDamage)

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LobbyShared = ReplicatedStorage:WaitForChild("LobbyShared")
local ShopCatalog = require(LobbyShared:WaitForChild("ShopCatalog"))

type WeaponStats = ShopCatalog.WeaponStats
type ArmourStats = ShopCatalog.ArmourStats

type Equipped = { Weapon: string?, Armour: string? }

local PlayerLoadout = {}

-- TESTING: force this weapon id for every player, overriding lobby loadout and
-- starter fallback. Lets you playtest a weapon directly in the dungeon without
-- buying/equipping it in the lobby first. Set back to nil before production.
local TEST_FORCE_WEAPON: string? = "stiletto"

local equippedByPlayer: { [Player]: Equipped } = {}
local initialized = false

-- Pick the first starter item matching `slot`, used when no JoinData is
-- available (Studio direct-play, debugging, or first-time lobby teleport that
-- omitted the field).
local function starterFor(slot: string): string?
	for _, itemId in ipairs(ShopCatalog.STARTER_ITEMS) do
		local item = ShopCatalog.byId[itemId]
		if item and item.slot == slot then
			return itemId
		end
	end
	return nil
end

-- Read the player's TeleportData.equipped[userId] payload set by
-- LobbyManager.startGame and produce an Equipped record. Falls back to starter
-- items so a player joining without teleport context still gets a working sword.
local function resolveEquipped(player: Player): Equipped
	local result: Equipped? = nil
	local joinData = player:GetJoinData()
	local td       = joinData and joinData.TeleportData
	if type(td) == "table" and type(td.equipped) == "table" then
		local mine = td.equipped[tostring(player.UserId)]
		if type(mine) == "table" then
			result = {
				Weapon = (type(mine.Weapon) == "string") and mine.Weapon or starterFor("Weapon"),
				Armour = (type(mine.Armour) == "string") and mine.Armour or starterFor("Armour"),
			}
		end
	end
	if not result then
		result = {
			Weapon = starterFor("Weapon"),
			Armour = starterFor("Armour"),
		}
	end
	-- TESTING override (see TEST_FORCE_WEAPON at top of file).
	if TEST_FORCE_WEAPON then
		result.Weapon = TEST_FORCE_WEAPON
	end
	return result
end

-- Return the cached Equipped record for `player`. Populates from JoinData on
-- first access — callers from SwordGiver may run before PlayerAdded finishes.
function PlayerLoadout.getEquipped(player: Player): Equipped
	local existing = equippedByPlayer[player]
	if existing then return existing end
	local fresh = resolveEquipped(player)
	equippedByPlayer[player] = fresh
	return fresh
end

function PlayerLoadout.getWeaponStats(player: Player): WeaponStats
	local equipped = PlayerLoadout.getEquipped(player)
	local id       = equipped.Weapon
	local item     = id and ShopCatalog.byId[id]
	if item and item.weaponStats then
		return item.weaponStats
	end
	return ShopCatalog.DEFAULT_WEAPON_STATS
end

function PlayerLoadout.getArmourStats(player: Player): ArmourStats
	local equipped = PlayerLoadout.getEquipped(player)
	local id       = equipped.Armour
	local item     = id and ShopCatalog.byId[id]
	if item and item.armourStats then
		return item.armourStats
	end
	return ShopCatalog.DEFAULT_ARMOUR_STATS
end

-- Apply armour's damageMultiplier to `baseDamage` and call victim:TakeDamage.
-- Non-player victims (skeletons) bypass the lookup and take full damage. Safe
-- to call when the victim is already dead — TakeDamage is a no-op there.
function PlayerLoadout.applyDamage(victim: Humanoid, baseDamage: number)
	if baseDamage <= 0 then return end
	local mult = 1.0
	local damage = baseDamage
	local char = victim.Parent
	if char then
		-- Potion of Protection (ConsumableEffects): a flat shield pool absorbs
		-- damage BEFORE armour reduction (wiki: blocked damage is unaffected by
		-- Damage Reduction). Set as a character attribute so every damage source
		-- routed through here honours it.
		local shield = (char :: Instance):GetAttribute("ShieldHP")
		if typeof(shield) == "number" and shield > 0 then
			local absorbed = math.min(shield, damage)
			damage -= absorbed
			;(char :: Instance):SetAttribute("ShieldHP", if shield - absorbed > 0 then shield - absorbed else nil)
			if damage <= 0 then return end
		end
		local player = Players:GetPlayerFromCharacter(char :: Instance)
		if player then
			mult = PlayerLoadout.getArmourStats(player).damageMultiplier
		end
	end
	victim:TakeDamage(math.max(0, damage * mult))
end

-- Add the armour's maxHealthBonus to the character's Humanoid and refill HP so
-- the bonus is immediately available. Runs once per character spawn.
local function applyArmourToCharacter(player: Player, character: Model)
	local hum = character:WaitForChild("Humanoid", 5) :: Humanoid?
	if not hum then return end
	local bonus = PlayerLoadout.getArmourStats(player).maxHealthBonus
	if bonus > 0 then
		hum.MaxHealth = hum.MaxHealth + bonus
		hum.Health    = hum.MaxHealth
	end
end

local function onPlayerAdded(player: Player)
	equippedByPlayer[player] = resolveEquipped(player)
	player.CharacterAdded:Connect(function(character)
		applyArmourToCharacter(player, character)
	end)
	if player.Character then
		applyArmourToCharacter(player, player.Character)
	end
end

function PlayerLoadout.init()
	if initialized then return end
	initialized = true
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		equippedByPlayer[player] = nil
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(onPlayerAdded, player)
	end
end

return PlayerLoadout
