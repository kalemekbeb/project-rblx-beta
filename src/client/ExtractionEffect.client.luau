--!strict
-- ExtractionEffect.client.luau
-- Plays the EXTRACTION cinematic when the server says this player walked through
-- the final-zone portal: the screen fades to black, then BIG yellow
-- "EXTRACTION SUCCESSFUL" appears with a smaller "transferring to safe-zone"
-- subtitle underneath. The actual teleport to the lobby is fired server-side
-- (ExtractionPortal) after FADE_TIME + HOLD_TIME, so this just needs to be on
-- screen by then. Purely visual — no game state lives here.

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared  = ReplicatedStorage:WaitForChild("Shared")
local Config  = require(Shared:WaitForChild("Config"))
local EX      = Config.EXTRACTION

local FADE_TIME = EX.FADE_TIME
local TITLE     = EX.TITLE_TEXT
local SUBTITLE  = EX.SUBTITLE_TEXT
local YELLOW    = Color3.fromRGB(255, 221, 64)

-- ── Build the (hidden) overlay once ───────────────────────────────────────────
local gui = Instance.new("ScreenGui")
gui.Name = "ExtractionOverlay"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
gui.Enabled = false
gui.Parent = playerGui

local black = Instance.new("Frame")
black.Size = UDim2.fromScale(1, 1)
black.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
black.BackgroundTransparency = 1
black.BorderSizePixel = 0
black.ZIndex = 1
black.Parent = gui

local title = Instance.new("TextLabel")
title.AnchorPoint = Vector2.new(0.5, 0.5)
title.Position = UDim2.fromScale(0.5, 0.46)
title.Size = UDim2.fromScale(0.9, 0.14)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBlack
title.TextScaled = true
title.Text = TITLE
title.TextColor3 = YELLOW
title.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
title.TextStrokeTransparency = 1
title.TextTransparency = 1
title.ZIndex = 2
title.Parent = gui

-- Keep the title from scaling absurdly large on tall screens.
local titleConstraint = Instance.new("UITextSizeConstraint")
titleConstraint.MaxTextSize = 72
titleConstraint.Parent = title

local subtitle = Instance.new("TextLabel")
subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
subtitle.Position = UDim2.fromScale(0.5, 0.56)
subtitle.Size = UDim2.fromScale(0.6, 0.05)
subtitle.BackgroundTransparency = 1
subtitle.Font = Enum.Font.Gotham
subtitle.TextScaled = true
subtitle.Text = SUBTITLE
subtitle.TextColor3 = Color3.fromRGB(225, 225, 225)
subtitle.TextTransparency = 1
subtitle.ZIndex = 2
subtitle.Parent = gui

local subtitleConstraint = Instance.new("UITextSizeConstraint")
subtitleConstraint.MaxTextSize = 22
subtitleConstraint.Parent = subtitle

-- ── Play on the server's cue ──────────────────────────────────────────────────
local function playExtraction()
	gui.Enabled = true
	black.BackgroundTransparency = 1
	title.TextTransparency = 1
	subtitle.TextTransparency = 1

	-- 1) Fade to black.
	TweenService:Create(black, TweenInfo.new(FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0,
	}):Play()

	-- 2) Once black, reveal the yellow title + subtitle.
	task.delay(FADE_TIME, function()
		TweenService:Create(title, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextTransparency = 0,
			TextStrokeTransparency = 0.4,
		}):Play()
		TweenService:Create(subtitle, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextTransparency = 0.1,
		}):Play()
	end)
end

local ExtractionStarted = Shared:WaitForChild("ExtractionStarted")
;(ExtractionStarted :: RemoteEvent).OnClientEvent:Connect(playExtraction)
