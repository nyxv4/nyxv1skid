local RunService = game:GetService("RunService")
local FrameBuffer = (...)

local AimShake = {}

local BIND_NAME = "NYXAimShake"
local MIN_HZ = 1.5
local MAX_HZ = 30
local ROLL_RATIO = 1.5      -- uncalibrated: roll degrees per degree of shake distance
local TRACK_SHARPNESS = 25  -- uncalibrated: how hard the camera chases the shaken goal
local seed = math.random() * 1000
local bound = false
local TAU = math.pi * 2
local SHAKE_MAX_DEG = 3

function AimShake.speedToHz(speed)
	local s = math.clamp(speed, 1, 100)
	return MIN_HZ + (s - 1) / 99 * (MAX_HZ - MIN_HZ)
end

-- Roblox FieldOfView is vertical, so degrees = pixels * FOV / viewport height.
function AimShake.pixelsToDegrees(pixels, camera)
	local height = camera.ViewportSize.Y
	if height <= 0 then
		return 0
	end
	return pixels * camera.FieldOfView / height
end

function AimShake.trackedPoint(part, lead)
	FrameBuffer.record(part)
	local position = FrameBuffer.state(part, os.clock() + lead)
	return position
end

-- Additive camera-shake offset built from layered smooth oscillations.
-- strength is 0..100; freqMul scales the base frequencies.
function AimShake.offset(elapsed, strength, freqMul)
	strength = math.clamp(tonumber(strength) or 0, 0, 100)
	if strength <= 0 then
		return nil
	end
	local f = math.clamp(tonumber(freqMul) or 1, 0.1, 4)
	local t = (tonumber(elapsed) or 0) * f + seed
	local intensity = strength / 100
	local pitch = math.sin(t * TAU * 7.0) * 0.65 + math.sin(t * TAU * 11.0) * 0.20
	local yaw = math.sin(t * TAU * 5.5) * 0.75 + math.sin(t * TAU * 9.0) * 0.25
	local roll = math.sin(t * TAU * 4.0) * 0.30
	local scale = intensity * math.rad(SHAKE_MAX_DEG)
	return CFrame.Angles(pitch * scale, yaw * scale, roll * scale)
end

local function wave(t, a, b)
	local value = math.noise(t, a, 0.5) * 1.6 + math.noise(t * 2.3, b, 1.5) * 0.8
	return math.clamp(value, -1, 1)
end

-- The goal is the true look-at direction. The shake is applied on top of the goal, never accumulated on the live camera.
function AimShake.compute(camera, point, dt, speed, distanceDegrees)
	local origin = camera.CFrame.Position
	if (point - origin).Magnitude < 0.001 then
		return nil
	end
	local goal = CFrame.lookAt(origin, point)
	local t = os.clock() * AimShake.speedToHz(speed) + seed
	local yaw = wave(t, 0.13, 0.71) * distanceDegrees
	local pitch = wave(t, 0.37, 0.29) * distanceDegrees
	local roll = wave(t, 0.91, 0.53) * distanceDegrees * ROLL_RATIO
	local offAxis = math.sqrt(yaw * yaw + pitch * pitch)
	if offAxis > distanceDegrees and offAxis > 0 then
		local k = distanceDegrees / offAxis
		yaw = yaw * k
		pitch = pitch * k
	end
	local shaken = goal * CFrame.Angles(math.rad(pitch), math.rad(yaw), math.rad(roll))
	local alpha = 1 - math.exp(-TRACK_SHARPNESS * dt)
	return camera.CFrame:Lerp(shaken, alpha)
end

-- getPart() -> BasePart or nil. getSpeed() -> 1..100. getDistanceDegrees() -> degrees. getLead() -> seconds.
function AimShake.bind(getPart, getSpeed, getDistanceDegrees, getLead)
	if bound then
		return
	end
	bound = true
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt)
		local camera = workspace.CurrentCamera
		local part = getPart()
		if not camera or not part or not part.Parent then
			return
		end
		local point = AimShake.trackedPoint(part, getLead())
		local result = AimShake.compute(camera, point, dt, getSpeed(), getDistanceDegrees())
		if result then
			camera.CFrame = result
		end
	end)
end

function AimShake.unbind()
	if bound then
		RunService:UnbindFromRenderStep(BIND_NAME)
		bound = false
	end
end

return AimShake
