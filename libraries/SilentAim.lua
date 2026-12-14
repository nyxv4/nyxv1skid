local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Core = (...)

local SilentAim = { target = nil, part = nil }

local connection
local hooked = false
local oldNamecall
local oldIndex
local cfg

local function solve(origin)
	local part = SilentAim.part
	if not part or not part.Parent or typeof(origin) ~= "Vector3" then
		return nil
	end
	if cfg.HitChance < 100 and math.random(1, 100) > cfg.HitChance then
		return nil
	end
	return Core.aimPoint(origin, part, cfg)
end

local lastPick = 0
local function refresh()
	-- Sample the current part every heartbeat (cheap, feeds motion history),
	-- but throttle full target selection + ping polling to ~30Hz: pickTarget
	-- walks every player and raycasts visibility for the sticky target.
	if SilentAim.part and SilentAim.part.Parent then
		Core.sample(SilentAim.part)
	end
	local now = os.clock()
	if now - lastPick < 0.033 then
		return
	end
	lastPick = now
	Core.updatePing()
	local target, part = Core.pickTarget(cfg, SilentAim.target)
	SilentAim.target = target
	SilentAim.part = part
	if part then
		Core.sample(part)
	end
end

local function installHooks()
	if hooked then
		return true
	end
	if not (hookmetamethod and getnamecallmethod and checkcaller and newcclosure) then
		warn("[SilentAim] executor lacks hookmetamethod/getnamecallmethod/checkcaller/newcclosure, disabled")
		return false
	end
	local mouse = Players.LocalPlayer:GetMouse()

	oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
		if SilentAim.part and self == workspace and not checkcaller() then
			local method = getnamecallmethod()
			local count = select("#", ...)
			if method == "Raycast" then
				local args = { ... }
				local origin, direction = args[1], args[2]
				if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" and direction.Magnitude >= cfg.MinRayLength then
					local point = solve(origin)
					if point and (point - origin).Magnitude > 0.001 then
						args[2] = (point - origin).Unit * direction.Magnitude
						return oldNamecall(self, table.unpack(args, 1, count))
					end
				end
			elseif method == "FindPartOnRayWithIgnoreList" or method == "FindPartOnRay" or method == "FindPartOnRayWithWhitelist" then
				local args = { ... }
				local ray = args[1]
				if typeof(ray) == "Ray" and ray.Direction.Magnitude >= cfg.MinRayLength then
					local point = solve(ray.Origin)
					if point and (point - ray.Origin).Magnitude > 0.001 then
						args[1] = Ray.new(ray.Origin, (point - ray.Origin).Unit * ray.Direction.Magnitude)
						return oldNamecall(self, table.unpack(args, 1, count))
					end
				end
			end
		end
		return oldNamecall(self, ...)
	end))

	oldIndex = hookmetamethod(game, "__index", newcclosure(function(self, key)
		if SilentAim.part and self == mouse and not checkcaller() then
			if key == "Hit" then
				local camera = workspace.CurrentCamera
				local point = camera and solve(camera.CFrame.Position)
				if point then
					return CFrame.new(point)
				end
			elseif key == "Target" then
				return SilentAim.part
			end
		end
		return oldIndex(self, key)
	end))

	hooked = true
	return true
end

function SilentAim.start(config)
	if connection then
		return
	end
	cfg = config
	if not installHooks() then
		return
	end
	connection = RunService.Heartbeat:Connect(refresh)
end

function SilentAim.stop()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	SilentAim.target = nil
	SilentAim.part = nil
	-- Hooks stay installed but inert (part == nil); unhooking __namecall while the game may be inside it is not safe.
end

return SilentAim
