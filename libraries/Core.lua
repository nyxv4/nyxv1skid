local Players = game:GetService("Players")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")

local Core = {}

local pingOneWay = 0.05
local pingSeen = false
local histories = setmetatable({}, { __mode = "k" })

local HISTORY_SECONDS = 0.3
local MAX_SPEED = 150
local TELEPORT_JUMP = 40

local FACES = {
	Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0),
	Vector3.new(0, 1, 0), Vector3.new(0, -1, 0),
	Vector3.new(0, 0, 1), Vector3.new(0, 0, -1),
}

function Core.finite(v)
	return typeof(v) == "Vector3"
		and v.X == v.X and v.Y == v.Y and v.Z == v.Z
		and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

function Core.updatePing()
	local ok, rtt = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	if ok and type(rtt) == "number" and rtt == rtt and rtt >= 0 then
		local sample = math.clamp(rtt, 0, 1000) / 2000
		pingOneWay = pingSeen and (pingOneWay * 0.8 + sample * 0.2) or sample
		pingSeen = true
	end
	return pingOneWay
end

function Core.oneWay()
	return pingOneWay
end

function Core.sample(part)
	local position = part.Position
	if not Core.finite(position) then
		return
	end
	local history = histories[part]
	if not history then
		history = {}
		histories[part] = history
	end
	local now = os.clock()
	local last = history[#history]
	if last then
		if now - last.t < 0.004 then
			return
		end
		if (position - last.p).Magnitude > TELEPORT_JUMP then
			table.clear(history)
		end
	end
	history[#history + 1] = { t = now, p = position }
	while #history > 0 and now - history[1].t > HISTORY_SECONDS do
		table.remove(history, 1)
	end
end

-- Returns velocity (studs/s) and stability in [0,1]. Low stability means the target is changing direction.
function Core.motion(part)
	local fallback = part.AssemblyLinearVelocity
	if not Core.finite(fallback) or fallback.Magnitude > MAX_SPEED then
		fallback = Vector3.zero
	end
	local history = histories[part]
	if not history or #history < 4 then
		return fallback, 0.5, Vector3.zero
	end
	local n = #history
	local first, middle, last = history[1], history[math.floor(n / 2)], history[n]
	local dtA = middle.t - first.t
	local dtB = last.t - middle.t
	if dtA < 0.01 or dtB < 0.01 then
		return fallback, 0.5, Vector3.zero
	end
	local vA = (middle.p - first.p) / dtA
	local vB = (last.p - middle.p) / dtB
	-- Acceleration between segments: captures gravity while a target is
	-- jumping/falling instead of treating vertical motion as constant-speed.
	local accel = (vB - vA) / ((dtA + dtB) * 0.5)
	if not Core.finite(accel) then
		accel = Vector3.zero
	elseif accel.Magnitude > 300 then
		accel = accel.Unit * 300
	end
	-- Current velocity at the newest sample: vB is the average over the
	-- last segment (velocity at its midpoint), so advance it by accel to
	-- the endpoint. (last-first)/dtAll lags by up to ~0.15s instead.
	local velocity = vB + accel * (dtB * 0.5)
	if not Core.finite(velocity) or velocity.Magnitude > MAX_SPEED then
		return Vector3.zero, 0, Vector3.zero
	end
	local stability = 0.5
	local magA, magB = vA.Magnitude, vB.Magnitude
	if magA > 1 and magB > 1 then
		stability = math.max(0, vA:Dot(vB) / (magA * magB))
	elseif magA <= 1 and magB <= 1 then
		stability = 1
	end
	return velocity, stability, accel
end

-- speed <= 0: hitscan, only latency lead. gravity 0: straight projectile.
function Core.intercept(origin, targetPos, targetVel, speed, gravity, latency, targetAccel)
	local accel = targetAccel or Vector3.zero
	if type(speed) ~= "number" or speed <= 0 or speed ~= speed then
		local accelTerm = accel * (0.5 * latency * latency)
		if accelTerm.Magnitude > 8 then accelTerm = accelTerm.Unit * 8 end
		return targetPos + targetVel * latency + accelTerm, 0
	end
	local t = (targetPos - origin).Magnitude / speed
	local aim = targetPos
	for _ = 1, 6 do
		local horizon = t + latency
		local accelTerm = accel * (0.5 * horizon * horizon)
		if accelTerm.Magnitude > 8 then accelTerm = accelTerm.Unit * 8 end
		aim = targetPos + targetVel * horizon + accelTerm + Vector3.new(0, 0.5 * gravity * t * t, 0)
		t = (aim - origin).Magnitude / speed
	end
	return aim, t
end

function Core.aimPoint(origin, part, cfg)
	Core.sample(part)
	local velocity, stability, accel = Core.motion(part)
	local lead = pingOneWay * 2 * cfg.PingLeadScale * (0.5 + 0.5 * stability)
	local point
	if cfg.hasProjectile and type(cfg.ProjectileSpeed) == "number" and cfg.ProjectileSpeed > 0 then
		point = Core.intercept(origin, part.Position, velocity, cfg.ProjectileSpeed, cfg.Gravity, lead, accel)
	else
		local accelTerm = accel * (0.5 * lead * lead)
		if accelTerm.Magnitude > 8 then accelTerm = accelTerm.Unit * 8 end
		point = part.Position + velocity * lead + accelTerm
	end
	if not Core.finite(point) or (point - origin).Magnitude > cfg.MaxDistance then
		return nil
	end
	return point
end

local function blocks(blocker)
	if not blocker.CanCollide or blocker.Transparency >= 0.95 then
		return false
	end
	local model = blocker:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then
		return false
	end
	return true
end

function Core.visiblePoint(camera, point, character)
	local ignore = { character }
	local own = Players.LocalPlayer.Character
	if own then
		ignore[#ignore + 1] = own
	end
	for _, blocker in ipairs(camera:GetPartsObscuringTarget({ point }, ignore)) do
		if blocks(blocker) then
			return false
		end
	end
	return true
end

-- Visible if the center or any face point of the (expanded) hitbox is clear.
function Core.visibleAny(camera, part, character, size)
	if Core.visiblePoint(camera, part.Position, character) then
		return true
	end
	local extent = size and Vector3.new(size, size, size) or part.Size
	local half = extent * 0.5 * 0.9
	for _, face in ipairs(FACES) do
		if Core.visiblePoint(camera, part.CFrame:PointToWorldSpace(face * half), character) then
			return true
		end
	end
	return false
end

local function passesWall(camera, part, character, cfg)
	if not cfg.WallCheck then
		return true
	end
	if cfg.HitboxThroughWalls then
		return Core.visibleAny(camera, part, character, cfg.HitboxSize)
	end
	return Core.visiblePoint(camera, part.Position, character)
end

local function validTarget(player, cfg)
	if player == Players.LocalPlayer then
		return nil
	end
	if cfg.TeamCheck and player.Team ~= nil and player.Team == Players.LocalPlayer.Team then
		return nil
	end
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local part = character:FindFirstChild(cfg.AimPart) or character:FindFirstChild("HumanoidRootPart")
	if not part then
		return nil
	end
	return character, part
end

-- Sticky: keep the current player while inside FOV * StickyMult. Returns player, part, screenDistance.
function Core.pickTarget(cfg, current)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local mouse = UserInputService:GetMouseLocation()

	local function screenDistance(part)
		local point, onScreen = camera:WorldToViewportPoint(part.Position)
		if not onScreen or point.Z <= 0 then
			return nil
		end
		return (Vector2.new(point.X, point.Y) - mouse).Magnitude
	end

	if current then
		local character, part = validTarget(current, cfg)
		if character then
			local d = screenDistance(part)
			if d and d <= cfg.FOV * cfg.StickyMult and passesWall(camera, part, character, cfg) then
				return current, part, d
			end
		end
	end

	local best, bestPart, bestDist = nil, nil, cfg.FOV
	for _, player in ipairs(Players:GetPlayers()) do
		local character, part = validTarget(player, cfg)
		if character then
			local d = screenDistance(part)
			if d and d < bestDist and passesWall(camera, part, character, cfg) then
				best, bestPart, bestDist = player, part, d
			end
		end
	end
	return best, bestPart, bestDist
end

return Core
