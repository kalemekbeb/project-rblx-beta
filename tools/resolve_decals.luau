-- resolve_decals.luau  ★ RUN IN ROBLOX STUDIO (Command Bar), not Lune ★
-- The icons were uploaded as Decal assets; ImageLabel needs the underlying Image
-- (texture) id. This loads each decal, reads its .Texture, and copies a corrected
-- name -> imageId JSON to your clipboard. Paste that back to Claude.
--
-- Prereq: Rojo synced (so ReplicatedStorage.ItemData.IconManifest exists).
-- Paste this whole block into the Studio Command Bar and press Enter.

task.spawn(function()
	local InsertService = game:GetService("InsertService")
	local HttpService = game:GetService("HttpService")
	local manifest = require(game.ReplicatedStorage.ItemData.IconManifest)

	local out, done, fail = {}, 0, 0
	for name, decalId in manifest do
		local ok, model = pcall(function()
			return InsertService:LoadAsset(decalId)
		end)
		if ok and model then
			local tex = model:FindFirstChildWhichIsA("Decal", true)
				or model:FindFirstChildWhichIsA("ImageLabel", true)
			local id = tex and (tex.Texture or tex.Image):match("%d+")
			if id then
				out[name] = tonumber(id)
				done += 1
			else
				fail += 1
				warn("no texture:", name)
			end
			model:Destroy()
		else
			fail += 1
			warn("LoadAsset failed:", name)
		end
		task.wait(0.05)
	end

	local json = HttpService:JSONEncode(out)
	print(string.format("[resolve_decals] converted=%d failed=%d", done, fail))
	local okClip = pcall(function()
		setclipboard(json)
	end)
	if okClip then
		print("[resolve_decals] corrected manifest copied to CLIPBOARD — paste it to Claude.")
	else
		print("[resolve_decals] clipboard unavailable; copy the JSON below:")
		print(json)
	end
end)
