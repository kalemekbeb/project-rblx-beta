--!strict
-- BuffManager.luau (ModuleScript)
-- Applies shrine buffs to a player, SERVER-SIDE. Effects:
--   heal  — instant HP restore
--   swift — +WalkSpeed for `duration`, then reverted
--   regen — HP/sec for `duration`
--   might — sets player attribute "MightMultiplier" for `duration` (SwordHitbox
--           reads it so outgoing damage scales)

local BuffManager = {}

local function getHumanoid(player: Player): Humanoid?
	local char = player.Character
	if not char then
		return nil
	end
	return char:FindFirstChildOfClass("Humanoid")
end

-- params: player, archetype (a ShrineTypes entry)
function BuffManager.applyBuff(player: Player, archetype: any)
	local hum = getHumanoid(player)
	if not hum or hum.Health <= 0 then
		return
	end
	local effect = archetype.effect
	local mag = archetype.magnitude
	local dur = archetype.duration or 0

	if effect == "heal" then
		hum.Health = math.min(hum.MaxHealth, hum.Health + mag)
	elseif effect == "swift" then
		hum.WalkSpeed += mag
		task.delay(dur, function()
			local h = getHumanoid(player)
			if h then
				h.WalkSpeed = math.max(0, h.WalkSpeed - mag)
			end
		end)
	elseif effect == "might" then
		player:SetAttribute("MightMultiplier", mag)
		task.delay(dur, function()
			-- Only clear if still our value, so a newer Might buff isn't cut short.
			if player:GetAttribute("MightMultiplier") == mag then
				player:SetAttribute("MightMultiplier", nil)
			end
		end)
	elseif effect == "regen" then
		task.spawn(function()
			local elapsed = 0
			while elapsed < dur do
				task.wait(1)
				elapsed += 1
				local h = getHumanoid(player)
				if not h or h.Health <= 0 then
					break
				end
				h.Health = math.min(h.MaxHealth, h.Health + mag)
			end
		end)
	end
end

return BuffManager
