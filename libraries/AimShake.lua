local RunService = game:GetService("RunService")

local AimShake = {}
AimShake.__index = AimShake

local MAX_DEG = 3
local ENVELOPE_RATE = 5 -- fade in/out rate (1/s)

local function clamp100(v)
	return math.clamp(tonumber(v) or 0, 0, 100)
end

function AimShake.new()
	return setmetatable({
		envelope = 0,
		hVal = 0,
		vVal = 0,
		hSeed = math.random() * 1000,
		vSeed = math.random() * 1000 + 500,
		boundName = nil,
		lastOffset = nil,
		lastCamera = nil,
		dead = false,
	}, AimShake)
end

-- cfg: {Enabled=bool, Strength=0..100, Horizontal=0..100, Vertical=0..100,
--       HSmooth=0.5..20, VSmooth=0.5..20}
-- Returns a CFrame offset for this frame (never accumulated), or nil.
function AimShake:update(dt, cfg)
	dt = math.clamp(tonumber(dt) or 0, 0, 0.1)
	local strength = cfg and clamp100(cfg.Strength) or 0
	local enabled = (not self.dead) and cfg and cfg.Enabled and strength > 0
		and (clamp100(cfg.Horizontal) > 0 or clamp100(cfg.Vertical) > 0)
	local target = enabled and 1 or 0
	self.envelope += (target - self.envelope) * (1 - math.exp(-ENVELOPE_RATE * dt))
	if target == 0 and self.envelope < 0.002 then
		self.envelope = 0
	end
	if self.envelope <= 0 then
		return nil
	end

	local t = os.clock()
	-- Layered value noise per axis: smooth, continuous, non-repetitive.
	local hNoise = math.clamp(
		math.noise(t * 0.9, self.hSeed, 0.5) * 1.6 + math.noise(t * 2.1, self.hSeed, 7.3) * 0.8, -1, 1)
	local vNoise = math.clamp(
		math.noise(t * 1.3, self.vSeed, 3.1) * 1.6 + math.noise(t * 2.9, self.vSeed, 9.7) * 0.8, -1, 1)

	local hSmooth = math.clamp(tonumber(cfg.HSmooth) or 8, 0.5, 20)
	local vSmooth = math.clamp(tonumber(cfg.VSmooth) or 8, 0.5, 20)
	self.hVal += (hNoise - self.hVal) * (1 - math.exp(-hSmooth * dt))
	self.vVal += (vNoise - self.vVal) * (1 - math.exp(-vSmooth * dt))

	local scale = math.rad(MAX_DEG) * (strength / 100) * self.envelope
	local yaw = self.hVal * scale * (clamp100(cfg.Horizontal) / 100)
	local pitch = self.vVal * scale * (clamp100(cfg.Vertical) / 100)
	if yaw == 0 and pitch == 0 then
		return nil
	end
	return CFrame.Angles(pitch, yaw, 0)
end

-- Single integration point: binds one RenderStep callback that first
-- removes last frame's offset (only on the same camera instance), then
-- composes this frame's offset. Self-unbinds once fully faded out while
-- disabled, so a disabled shake costs no per-frame work.
function AimShake:bind(name, getCfg)
	if self.boundName then
		return
	end
	self.dead = false
	self.boundName = name
	-- Camera+2: composes after NYX's aim bind (Camera+1) in modules that have one.
	RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 2, function(dt)
		local camera = workspace.CurrentCamera
		if camera and camera == self.lastCamera and self.lastOffset then
			camera.CFrame = camera.CFrame * self.lastOffset:Inverse()
		end
		self.lastOffset = nil
		self.lastCamera = camera

		local cfg = getCfg()
		local offset = self:update(dt, cfg)
		if offset and camera then
			camera.CFrame = camera.CFrame * offset
			self.lastOffset = offset
		end

		if self.envelope <= 0 and not (cfg and cfg.Enabled) then
			self:unbind()
			self.hVal, self.vVal = 0, 0
		end
	end)
end

function AimShake:unbind()
	if self.boundName then
		RunService:UnbindFromRenderStep(self.boundName)
		self.boundName = nil
	end
	self.lastOffset = nil
	self.lastCamera = nil
end

return AimShake
