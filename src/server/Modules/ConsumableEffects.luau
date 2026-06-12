--!strict
-- ConsumableEffects.luau (ModuleScript)
-- SERVER-side effects for quick-slot consumables and throwables. InventoryManager
-- calls ConsumableEffects.use(player, defId) when the player uses their active
-- quick item; the stack is only consumed when this returns true, so "no effect"
-- situations (full health, unknown item) never waste a charge.
--
-- Effects (values in Config.CONSUMABLES; throwable damage from ItemData):
--   bandage / potion_of_healing / surgical_kit — heals
--   potion_of_protection  — temporary incoming-damage reduction (DamageShieldMult
--                           attribute, honoured by PlayerLoadout.applyDamage)
--   potion_of_invisibility — temporary body transparency
--   torch                  — temporary carried light
--   throwing_knife / francisca_axe — straight-line projectile, wiki base damage

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ItemData = require(ReplicatedStorage:WaitForChild("ItemData"))
local PlayerLoadout = require(script.Parent:WaitForChild("PlayerLoadout"))

local CFG = Config.CONSUMABLES

local ConsumableEffects = {}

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

-- ── Heals ─────────────────────────────────────────────────────────────────────
local function healFlat(amount: number): (Player) -> (boolean, string?)
	return function(player: Player): (boolean, string?)
		local hum = living(player)
		if not hum then
			return false, "No character"
		end
		if hum.Health >= hum.MaxHealth then
			return false, "Health is full"
		end
		hum.Health = math.min(hum.MaxHealth, hum.Health + amount)
		return true
	end
end

local function healFull(player: Player): (boolean, string?)
	local hum = living(player)
	if not hum then
		return false, "No character"
	end
	if hum.Health >= hum.MaxHealth then
		return false, "Health is full"
	end
	hum.Health = hum.MaxHealth
	return true
end

-- ── Potion of Protection ──────────────────────────────────────────────────────
-- Sets a DamageShieldMult attribute on the character; PlayerLoadout.applyDamage
-- multiplies incoming damage by it while present. Token guards stacked uses.
local function protection(player: Player): (boolean, string?)
	local _, char = living(player)
	if not char then
		return false, "No character"
	end
	local token = (char:GetAttribute("ShieldToken") or 0) :: number + 1
	char:SetAttribute("ShieldToken", token)
	char:SetAttribute("DamageShieldMult", CFG.PROTECTION_MULT)
	task.delay(CFG.PROTECTION_DURATION, function()
		if char.Parent and char:GetAttribute("ShieldToken") == token then
			char:SetAttribute("DamageShieldMult", nil)
		end
	end)
	return true
end

-- ── Potion of Invisibility ────────────────────────────────────────────────────
local function invisibility(player: Player): (boolean, string?)
	local _, char = living(player)
	if not char then
		return false, "No character"
	end
	local token = (char:GetAttribute("InvisToken") or 0) :: number + 1
	char:SetAttribute("InvisToken", token)
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			d.Transparency = CFG.INVIS_TRANSPARENCY
		elseif d:IsA("Decal") then
			d.Transparency = 1
		end
	end
	task.delay(CFG.INVIS_DURATION, function()
		if not char.Parent or char:GetAttribute("InvisToken") ~= token then
			return
		end
		for _, d in char:GetDescendants() do
			if (d:IsA("BasePart") and d.Name ~= "HumanoidRootPart") or d:IsA("Decal") then
				(d :: BasePart).Transparency = 0
			end
		end
	end)
	return true
end

-- ── Torch ─────────────────────────────────────────────────────────────────────
local function torchLight(player: Player): (boolean, string?)
	local _, char, hrp = living(player)
	if not char or not hrp then
		return false, "No character"
	end
	local old = hrp:FindFirstChild("TorchLight")
	if old then
		old:Destroy() -- re-lighting refreshes the duration
	end
	local att = Instance.new("Attachment")
	att.Name = "TorchLight"
	att.Position = Vector3.new(0, 2, 0)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 170, 80)
	light.Brightness = CFG.TORCH_BRIGHTNESS
	light.Range = CFG.TORCH_RANGE
	light.Shadows = false
	light.Parent = att
	att.Parent = hrp
	Debris:AddItem(att, CFG.TORCH_DURATION)
	return true
end

-- ── Throwables ────────────────────────────────────────────────────────────────
-- Straight-line projectile from the character; damage = the item's wiki
-- physicalBaseDamage. Players take armour-routed damage; monsters take it raw.
local function makeThrow(defId: string): (Player) -> (boolean, string?)
	return function(player: Player): (boolean, string?)
		local _, char, hrp = living(player)
		if not char or not hrp then
			return false, "No character"
		end
		local def = ItemData.getItem(defId)
		local damage = (def and def.weapon and def.weapon.physicalBaseDamage) or 10

		local look = hrp.CFrame.LookVector
		local blade = Instance.new("Part")
		blade.Name = "Thrown_" .. defId
		blade.Size = Vector3.new(0.2, 0.2, 1.2)
		blade.CFrame = CFrame.lookAlong(hrp.Position + look * 2.5 + Vector3.new(0, 0.5, 0), look)
		blade.Color = Color3.fromRGB(175, 180, 190)
		blade.Material = Enum.Material.Metal
		blade.CanCollide = false
		blade.Massless = true
		blade.Parent = workspace
		blade.AssemblyLinearVelocity = look * CFG.THROW_SPEED

		local hitOnce = false
		blade.Touched:Connect(function(hit: BasePart)
			if hitOnce then
				return
			end
			local model = hit:FindFirstAncestorOfClass("Model")
			if not model or model == char then
				return -- don't hit yourself
			end
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				hitOnce = true
				if Players:GetPlayerFromCharacter(model) then
					PlayerLoadout.applyDamage(hum, damage) -- armour applies
				else
					hum:TakeDamage(damage) -- monsters take it raw
				end
				blade:Destroy()
			elseif hit.CanCollide then
				hitOnce = true -- stuck in a wall
				blade.Anchored = true
				Debris:AddItem(blade, 1.5)
			end
		end)
		Debris:AddItem(blade, CFG.THROW_LIFETIME)
		return true
	end
end

-- ── Dispatch ──────────────────────────────────────────────────────────────────
local EFFECTS: { [string]: (Player) -> (boolean, string?) } = {
	bandage = healFlat(CFG.BANDAGE_HEAL),
	potion_of_healing = healFlat(CFG.HEALING_POTION_HEAL),
	surgical_kit = healFull,
	potion_of_protection = protection,
	potion_of_invisibility = invisibility,
	torch = torchLight,
	throwing_knife = makeThrow("throwing_knife"),
	francisca_axe = makeThrow("francisca_axe"),
}

-- Apply the effect for `defId`. Returns (ok, err); the caller only consumes the
-- stack when ok is true, so unusable items never burn a charge.
function ConsumableEffects.use(player: Player, defId: string): (boolean, string?)
	local fx = EFFECTS[defId]
	if not fx then
		return false, "Can't use that"
	end
	return fx(player)
end

return ConsumableEffects
