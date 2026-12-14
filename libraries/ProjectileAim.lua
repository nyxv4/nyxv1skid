local RunService = game:GetService("RunService")
local Core = (...)

local ProjectileAim = {}

local connection
local currentTarget

function ProjectileAim.start(cfg)
	if connection then
		return
	end
	if not cfg.hasProjectile or type(cfg.ProjectileSpeed) ~= "number" or cfg.ProjectileSpeed <= 0 then
		warn("[ProjectileAim] projectile speed unset, feature disabled")
		return
	end
	connection = RunService.RenderStepped:Connect(function(dt)
		Core.updatePing()
		local target, part = Core.pickTarget(cfg, currentTarget)
		currentTarget = target
		local camera = workspace.CurrentCamera
		if not target or not part or not camera then
			return
		end
		local point = Core.aimPoint(camera.CFrame.Position, part, cfg)
		if point and cfg.OnAimPoint then
			cfg.OnAimPoint(point, dt)
		end
	end)
end

function ProjectileAim.stop()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	currentTarget = nil
end

return ProjectileAim
