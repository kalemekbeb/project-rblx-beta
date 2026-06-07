--!strict
-- SkeletonTypes.luau (ModuleScript) — DATA ONLY
-- Every kind of bone-pile enemy in one table. A dungeon "Enemy" marker becomes a
-- dormant BonePile of one of these variants; when a player gets close the pile
-- wakes and assembles into the matching skeleton.
--
-- To add a new enemy: add one entry here. Nothing else needs editing — the
-- Spawner reads the variant name off the marker (or uses DEFAULT), and the
-- BonePileManager reads every value below at runtime.
--
-- Field reference (all distances in studs, all times in seconds):
--   DisplayName     — the Model's name in Workspace (purely cosmetic).
--   Color           — rig tint while it's a live skeleton.
--   Health          — skeleton hit points.
--   Damage          — HP removed per landed attack (server-applied).
--   WalkSpeed       — Humanoid.WalkSpeed while chasing.
--   DetectRadius    — a player this close to the dormant pile wakes it.
--   WakeTime        — telegraph length: the pile rattles for this long BEFORE the
--                     skeleton appears. This is the "skill gap": a player who
--                     reacts can back out of DetectRadius and avoid the fight.
--   AttackRange     — within this range the skeleton swings instead of chasing.
--   AttackCooldown  — minimum time between swings.
--   AttackHitDelay  — delay from swing-start to when damage actually lands (so a
--                     player can still dodge a telegraphed swing).
--   LeashRadius     — measured from the pile's ORIGIN. If EVERY player is beyond
--                     this from the origin, the skeleton gives up, walks home and
--                     reforms into a dormant pile.
--   RepathInterval  — how often the chase recomputes its path (cheaper than every
--                     frame; pathfinding is the costly part).
--   Reform          — on death, rebuild into a dormant pile after RespawnCooldown?
--                     false = the kill is permanent for the run.
--   RespawnCooldown — delay before a Reform=true enemy comes back.
--   ChainWakeRadius — when this pile wakes, also wake any dormant pile within this
--                     radius (makes a room erupt at once). 0 disables chain-waking
--                     so each pile is an independent, isolated threat.

local SkeletonTypes = {}

export type SkeletonDef = {
	DisplayName: string,
	Color: Color3,
	Health: number,
	Damage: number,
	WalkSpeed: number,
	DetectRadius: number,
	WakeTime: number,
	AttackRange: number,
	AttackCooldown: number,
	AttackHitDelay: number,
	LeashRadius: number,
	RepathInterval: number,
	Reform: boolean,
	RespawnCooldown: number,
	ChainWakeRadius: number,
}

-- The name used when a marker doesn't specify an EnemyType.
SkeletonTypes.DEFAULT = "BasicSkeleton"

SkeletonTypes.variants = {
	-- Placeholder values — tune these freely; they're the only thing balance lives in.
	BasicSkeleton = {
		DisplayName = "Skeleton",
		Color = Color3.fromRGB(212, 202, 180),
		Health = 80,
		Damage = 12,
		WalkSpeed = 11,
		DetectRadius = 16,
		WakeTime = 1.1, -- long enough to notice the rattle and back off
		AttackRange = 5.5,
		AttackCooldown = 1.6,
		AttackHitDelay = 0.35,
		LeashRadius = 60,
		RepathInterval = 0.5,
		Reform = true,
		RespawnCooldown = 12,
		ChainWakeRadius = 0, -- independent piles by default
	},
} :: { [string]: SkeletonDef }

-- Resolve a variant name to its definition, falling back to the default.
-- params: name (string?) — an EnemyType marker attribute, or nil
-- returns: SkeletonDef (never nil)
function SkeletonTypes.get(name: string?): SkeletonDef
	if typeof(name) == "string" and SkeletonTypes.variants[name] then
		return SkeletonTypes.variants[name]
	end
	return SkeletonTypes.variants[SkeletonTypes.DEFAULT]
end

return SkeletonTypes
