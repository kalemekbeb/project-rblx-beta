--!strict
-- Types.luau
-- Shared Luau type definitions used across server and client modules.

export type PlayerData = {
	userId: number,
	team: string,
	isAlive: boolean,
}

export type HitResult = {
	hit: boolean,
	damage: number,
	hitPart: BasePart?,
}

export type RoomData = {
	position: Vector3,
	size: Vector2,
	connected: { RoomData },
}

export type DungeonGenResult = {
	spawnCFrame: CFrame,
	exitPart: BasePart,
	wallStartCFrame: CFrame?,  -- west-column CFrame passed to DarknessManager.start()
}

return {}
