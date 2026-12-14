local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Hitbox = {}

local connection
local originals = setmetatable({}, { __mode = "k" })

local function restore(part)
	local saved = originals[part]
	if saved and part.Parent then
		part.Size = saved.Size
		part.Transparency = saved.Transparency
		part.CanCollide = saved.CanCollide
		part.Massless = saved.Massless
	end
	originals[part] = nil
end

function Hitbox.start(cfg)
	if connection then
		return
	end
	connection = RunService.Heartbeat:Connect(function()
		for part in pairs(originals) do
			local model = part:FindFirstAncestorOfClass("Model")
			local humanoid = model and model:FindFirstChildOfClass("Humanoid")
			if not part.Parent or not humanoid or humanoid.Health <= 0 then
				restore(part)
			end
		end
		local size = math.clamp(cfg.Size, 1, cfg.MaxSize)
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= Players.LocalPlayer and not (cfg.TeamCheck and player.Team ~= nil and player.Team == Players.LocalPlayer.Team) then
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local part = character and character:FindFirstChild(cfg.Part)
				if part and humanoid and humanoid.Health > 0 then
					if not originals[part] then
						originals[part] = {
							Size = part.Size,
							Transparency = part.Transparency,
							CanCollide = part.CanCollide,
							Massless = part.Massless,
						}
					end
					-- Reapplied every frame in case the game resets them, but only
					-- written when actually different (property writes are not free).
					local wantSize = Vector3.new(size, size, size)
					if part.Size ~= wantSize then part.Size = wantSize end
					if part.Transparency ~= cfg.Transparency then part.Transparency = cfg.Transparency end
					if part.CanCollide then part.CanCollide = false end
					if not part.Massless then part.Massless = true end
				end
			end
		end
	end)
end

function Hitbox.stop()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	for part in pairs(originals) do
		restore(part)
	end
end

return Hitbox
