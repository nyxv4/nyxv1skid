local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Core, ReachShift = ...

local Killaura = {}

local connection
local swings = {}
local margin = 0
local diag = {}

local function resetDiag()
	diag = {
		frames = 0, noCharacter = 0, handNotReady = 0, badLimit = 0, badSpeed = 0,
		scanned = 0, outOfShift = 0, noTarget = 0, attacks = 0, attackErrors = 0, lastError = "none",
	}
end

local function pick(cfg, myPosition, limit)
	local best, bestSeen, bestClaimed, bestScore = nil, nil, nil, math.huge
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= Players.LocalPlayer and not (cfg.TeamCheck and player.Team ~= nil and player.Team == Players.LocalPlayer.Team) then
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if humanoid and humanoid.Health > 0 and root then
				diag.scanned = diag.scanned + 1
				Core.sample(root)
				local velocity = Core.motion(root)
				local serverGuess = root.Position + velocity * Core.oneWay()
				local claimed = ReachShift.plan(myPosition, serverGuess, limit, cfg.Epsilon, cfg.MaxShift)
				if claimed then
					local score = cfg.Priority == "Health" and humanoid.Health or (serverGuess - myPosition).Magnitude
					if score < bestScore then
						best, bestSeen, bestClaimed, bestScore = player, root.Position, claimed, score
					end
				else
					diag.outOfShift = diag.outOfShift + 1
				end
			end
		end
	end
	return best, bestSeen, bestClaimed
end

function Killaura.swingsIn(seconds)
	local now = os.clock()
	local count = 0
	for i = #swings, 1, -1 do
		if now - swings[i] <= seconds then
			count = count + 1
		else
			break
		end
	end
	return count
end

function Killaura.diagnose()
	local copy = {}
	for key, value in pairs(diag) do
		copy[key] = value
	end
	return copy
end

function Killaura.start(cfg)
	if connection then
		return
	end
	local missing = {}
	if not cfg.hasAttack then missing[#missing + 1] = "hasAttack" end
	if type(cfg.Attack) ~= "function" then missing[#missing + 1] = "Attack" end
	if type(cfg.ReachLimit) ~= "function" then missing[#missing + 1] = "ReachLimit" end
	if type(cfg.GetAttackSpeed) ~= "function" and type(cfg.Cooldown) ~= "number" then missing[#missing + 1] = "GetAttackSpeed/Cooldown" end
	if #missing > 0 then
		warn("[Killaura] unset, feature disabled: " .. table.concat(missing, ", "))
		return
	end
	resetDiag()
	margin = cfg.Margin
	local nextAt = 0
	local lastTune = os.clock()
	local lastReport = os.clock()
	local warnedError = false
	local lastConfirmed = type(cfg.ConfirmedHits) == "function" and cfg.ConfirmedHits() or 0

	connection = RunService.Heartbeat:Connect(function()
		Core.updatePing()
		diag.frames = diag.frames + 1
		local now = os.clock()

		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			diag.noCharacter = diag.noCharacter + 1
			nextAt = 0
		elseif cfg.HandReady and not cfg.HandReady() then
			diag.handNotReady = diag.handNotReady + 1
			nextAt = 0
		else
			local limit = cfg.ReachLimit()
			local speed = type(cfg.GetAttackSpeed) == "function" and cfg.GetAttackSpeed() or cfg.Cooldown
			if type(limit) ~= "number" or limit ~= limit or limit <= 0 then
				diag.badLimit = diag.badLimit + 1
			elseif type(speed) ~= "number" or speed ~= speed or speed <= 0 then
				diag.badSpeed = diag.badSpeed + 1
			else
				local interval = math.max(speed - margin, cfg.MinInterval)
				if nextAt == 0 or now - nextAt > 0.5 then
					nextAt = now
				end
				local fired = 0
				while now >= nextAt and fired < cfg.MaxBurst do
					local target, seen, claimed = pick(cfg, root.Position, limit)
					if not target then
						diag.noTarget = diag.noTarget + 1
						nextAt = now
						break
					end
					local ok, err = pcall(cfg.Attack, target, seen, claimed)
					if ok then
						diag.attacks = diag.attacks + 1
					else
						diag.attackErrors = diag.attackErrors + 1
						diag.lastError = tostring(err)
						if not warnedError then
							warnedError = true
							warn("[Killaura] Attack errored: " .. diag.lastError)
						end
					end
					swings[#swings + 1] = os.clock()
					if #swings > 400 then
						table.remove(swings, 1)
					end
					fired = fired + 1
					nextAt = nextAt + interval
				end
			end
		end

		if cfg.Debug and now - lastReport >= 2 then
			print(string.format(
				"[Killaura] frames=%d noCharacter=%d handNotReady=%d badLimit=%d badSpeed=%d scanned=%d outOfShift=%d noTarget=%d attacks=%d attackErrors=%d lastError=%s margin=%.4f",
				diag.frames, diag.noCharacter, diag.handNotReady, diag.badLimit, diag.badSpeed, diag.scanned,
				diag.outOfShift, diag.noTarget, diag.attacks, diag.attackErrors, diag.lastError, margin
			))
			lastReport = now
		end

		if type(cfg.ConfirmedHits) == "function" and now - lastTune >= 10 then
			local sent = Killaura.swingsIn(10)
			local confirmed = cfg.ConfirmedHits()
			if sent >= 10 then
				local ratio = (confirmed - lastConfirmed) / sent
				if ratio < 0.95 then
					margin = math.min(margin + 0.002, cfg.MaxMargin)
				elseif ratio > 0.99 then
					margin = math.max(margin - 0.001, 0)
				end
			end
			lastConfirmed = confirmed
			lastTune = now
		end
	end)
end

function Killaura.stop()
	if connection then
		connection:Disconnect()
		connection = nil
	end
end

return Killaura
