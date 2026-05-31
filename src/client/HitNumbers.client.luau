--!strict
-- HitNumbers.client.luau
-- Floating damage / coin numbers above whatever the local player hits with the
-- sword. Listens for HitFeedbackEvent (server → attacker client only) and
-- spawns a short BillboardGui that rises a couple of studs and fades out.
--
-- Server payload: (position: Vector3, zone: string, damage: number, killReward: number?)
--   - damage: shown red (tip = larger, bolder font for tip crits)
--   - killReward: optional; if present, also pops a gold coin number slightly
--     delayed so the two don't overlap

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local SoundService      = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")

-- ── Hit sound pool ──────────────────────────────────────────────────────────
-- Multiple blood/flesh impact sounds rotated randomly with slight pitch
-- variation so hits don't all sound identical. Volume is kept very faint.
local HIT_SOUND_IDS = {
	"rbxassetid://3626677712",   -- blood splatter 1
	"rbxassetid://4398938641",   -- blood splatter 2
	"rbxassetid://8164951181",   -- blood splatter sfx
}
local HIT_VOLUME     = 0.12     -- very faint
local HIT_PITCH_MIN  = 0.85
local HIT_PITCH_MAX  = 1.15

-- Play a random blood-hit sound at the given world position.
-- params: position (Vector3)
local function playHitSound(position: Vector3)
	local soundId = HIT_SOUND_IDS[math.random(1, #HIT_SOUND_IDS)]

	local part          = Instance.new("Part")
	part.Size           = Vector3.new(0.1, 0.1, 0.1)
	part.Transparency   = 1
	part.CanCollide     = false
	part.CanQuery       = false
	part.CanTouch       = false
	part.Anchored       = true
	part.Position       = position
	part.Parent         = workspace

	local sound         = Instance.new("Sound")
	sound.SoundId       = soundId
	sound.Volume        = HIT_VOLUME
	sound.PlaybackSpeed = HIT_PITCH_MIN + math.random() * (HIT_PITCH_MAX - HIT_PITCH_MIN)
	sound.RollOffMaxDistance = 60
	sound.Parent        = part

	sound:Play()
	sound.Ended:Connect(function()
		part:Destroy()
	end)
	-- Safety cleanup if the sound never fires Ended (e.g. failed to load).
	task.delay(3, function()
		if part.Parent then part:Destroy() end
	end)
end

local POPUP_DURATION = 0.9
local RISE_DISTANCE  = 2.5
local COIN_DELAY     = 0.12  -- coin pops slightly after damage so both are legible

local DAMAGE_COLOR    = Color3.fromRGB(245, 80, 80)
local TIP_COLOR       = Color3.fromRGB(255, 200, 60)  -- gold flash for tip crits
local COIN_COLOR      = Color3.fromRGB(255, 215, 80)

-- Spawn a floating BillboardGui at `position` showing `text`. The Part is
-- temporary, anchored, invisible, parented to workspace; cleaned up after
-- POPUP_DURATION.
-- params: position, text, color, textSize
local function popNumber(position: Vector3, text: string, color: Color3, textSize: number)
	local anchor          = Instance.new("Part")
	anchor.Size           = Vector3.new(0.1, 0.1, 0.1)
	anchor.Transparency   = 1
	anchor.CanCollide     = false
	anchor.CanQuery       = false
	anchor.CanTouch       = false
	anchor.Anchored       = true
	anchor.Position       = position + Vector3.new(0, 1, 0)
	anchor.Parent         = workspace

	local gui             = Instance.new("BillboardGui")
	gui.Size              = UDim2.new(0, 80, 0, 40)
	gui.AlwaysOnTop       = true
	gui.LightInfluence    = 0
	gui.Adornee           = anchor
	gui.Parent            = anchor

	local label                  = Instance.new("TextLabel")
	label.Size                   = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text                   = text
	label.TextColor3             = color
	label.TextStrokeColor3       = Color3.fromRGB(0, 0, 0)
	label.TextStrokeTransparency = 0
	label.Font                   = Enum.Font.GothamBold
	label.TextSize               = textSize
	label.Parent                 = gui

	local startTime = os.clock()
	local startPos  = anchor.Position
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - startTime) / POPUP_DURATION
		if t >= 1 then
			if conn then conn:Disconnect() end
			anchor:Destroy()
			return
		end
		anchor.Position             = startPos + Vector3.new(0, t * RISE_DISTANCE, 0)
		label.TextTransparency       = t * t  -- ease-in fade so it lingers at full opacity
		label.TextStrokeTransparency = t * t
	end)
end

local HitFeedbackEvent = Shared:WaitForChild("HitFeedbackEvent", 30) :: RemoteEvent?
if not HitFeedbackEvent then
	warn("[HitNumbers] HitFeedbackEvent not found — damage numbers disabled")
	return
end

HitFeedbackEvent.OnClientEvent:Connect(function(position: Vector3, zone: string, damage: number, killReward: number?)
	if typeof(position) ~= "Vector3" or type(damage) ~= "number" then
		return
	end
	-- Faint blood-hit sound at the impact position
	playHitSound(position)

	local color    = zone == "tip" and TIP_COLOR or DAMAGE_COLOR
	local textSize = zone == "tip" and 28 or 22
	popNumber(position, "-" .. tostring(math.floor(damage + 0.5)), color, textSize)
	if type(killReward) == "number" and killReward > 0 then
		task.delay(COIN_DELAY, function()
			popNumber(position, "+" .. tostring(killReward) .. "c", COIN_COLOR, 24)
		end)
	end
end)
