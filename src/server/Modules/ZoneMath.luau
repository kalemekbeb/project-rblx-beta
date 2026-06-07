--!strict
-- ZoneMath.luau (ModuleScript)
-- Pure, side-effect-free geometry for the battle-royale zone. Works on plain
-- X/Z number pairs (NOT Vector3) so it stays dependency-free and unit-testable in
-- the headless lune harness, the same way Spawner's planning logic is. ZoneController
-- wraps these with Vector3 at the call site.
--
-- The zone is a circle in the XZ plane (Y is irrelevant for in/out checks).

local ZoneMath = {}

-- Pick a randomized center for the NEXT (smaller) circle so it is fully contained
-- inside the current circle: the offset magnitude is capped at
-- (currentRadius - nextRadius), guaranteeing offset.Magnitude + nextRadius <= currentRadius.
-- params: cx, cz       — current circle center (studs, XZ)
--         currentRadius, nextRadius — radii (studs); nextRadius should be <= currentRadius
--         rng          — a Random (or harness shim) exposing NextNumber()
-- returns: (nx, nz) — the next circle's center components
function ZoneMath.randomNextCircle(cx: number, cz: number, currentRadius: number, nextRadius: number, rng): (number, number)
	local maxOffset = currentRadius - nextRadius
	if maxOffset <= 0 then
		-- Next circle is as big as (or bigger than) the current one: keep it centered.
		return cx, cz
	end
	local angle = rng:NextNumber() * math.pi * 2
	local dist = rng:NextNumber() * maxOffset
	return cx + math.cos(angle) * dist, cz + math.sin(angle) * dist
end

-- Smoothly interpolate a circle (center + radius) from A to B by t (clamped 0..1).
-- Used during SHRINK phases to move + shrink toward the pending target.
-- params: ax, az, aRadius — start circle; bx, bz, bRadius — target circle; t — progress
-- returns: (nx, nz, nRadius)
function ZoneMath.lerpCircle(
	ax: number, az: number, aRadius: number,
	bx: number, bz: number, bRadius: number,
	t: number
): (number, number, number)
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end
	return ax + (bx - ax) * t, az + (bz - az) * t, aRadius + (bRadius - aRadius) * t
end

-- True when point (px,pz) lies OUTSIDE the circle centered at (cx,cz) with `radius`.
-- Squared-distance comparison avoids a sqrt. Points exactly on the edge are inside.
-- params: px, pz — point; cx, cz — center; radius — circle radius
-- returns: boolean
function ZoneMath.isOutside(px: number, pz: number, cx: number, cz: number, radius: number): boolean
	local dx = px - cx
	local dz = pz - cz
	return (dx * dx + dz * dz) > (radius * radius)
end

return ZoneMath
