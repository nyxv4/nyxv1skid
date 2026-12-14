local RunService = game:GetService("RunService")

local InfKit = {}

local active = {}

local function walkTo(root, keys, count)
	local node = root
	for i = 1, count do
		if type(node) ~= "table" then
			return nil
		end
		node = node[keys[i]]
	end
	return node
end

-- Returns read() -> value, max and write(value), or nil plus a reason.
local function build(spec, needsMax)
	if type(spec) ~= "table" then
		return nil, nil, "spec missing"
	end
	if spec.Kind == "attribute" then
		if type(spec.Instance) ~= "function" or type(spec.Name) ~= "string" then
			return nil, nil, "attribute spec needs Instance() and Name"
		end
		if needsMax and type(spec.MaxAttribute) ~= "string" and type(spec.Max) ~= "number" then
			return nil, nil, "attribute bar spec needs MaxAttribute or Max"
		end
		return function()
			local instance = spec.Instance()
			if not instance then
				return nil
			end
			local max = spec.Max
			if spec.MaxAttribute then
				max = instance:GetAttribute(spec.MaxAttribute)
			end
			return instance:GetAttribute(spec.Name), max
		end, function(value)
			local instance = spec.Instance()
			if instance then
				instance:SetAttribute(spec.Name, value)
			end
		end, nil
	end
	if spec.Kind == "table" then
		if type(spec.Root) ~= "function" or type(spec.Keys) ~= "table" or #spec.Keys < 1 then
			return nil, nil, "table spec needs Root() and Keys"
		end
		if needsMax and type(spec.MaxKeys) ~= "table" and type(spec.Max) ~= "number" then
			return nil, nil, "table bar spec needs MaxKeys or Max"
		end
		return function()
			local root = spec.Root()
			local parent = walkTo(root, spec.Keys, #spec.Keys - 1)
			if type(parent) ~= "table" then
				return nil
			end
			local max = spec.Max
			if spec.MaxKeys then
				local maxParent = walkTo(root, spec.MaxKeys, #spec.MaxKeys - 1)
				max = type(maxParent) == "table" and maxParent[spec.MaxKeys[#spec.MaxKeys]] or nil
			end
			return parent[spec.Keys[#spec.Keys]], max
		end, function(value)
			local root = spec.Root()
			local parent = walkTo(root, spec.Keys, #spec.Keys - 1)
			if type(parent) == "table" then
				parent[spec.Keys[#spec.Keys]] = value
			end
		end, nil
	end
	return nil, nil, "spec.Kind must be 'table' or 'attribute'"
end

-- spec = { Bar = barSpec, Timers = { timerSpec, ... }, DrainKeep = 0..1 }
-- Bar: refunds each drop. DrainKeep 1 means the bar never drops, 0.5 means it drains at half speed.
-- Timers: any value above Threshold is written back to Zero (cooldown timers that count down from a positive value).
function InfKit.start(name, spec)
	if active[name] then
		return
	end
	if type(spec) ~= "table" or (spec.Bar == nil and (type(spec.Timers) ~= "table" or #spec.Timers == 0)) then
		warn("[" .. name .. "] spec needs Bar and/or Timers, feature disabled")
		return
	end
	local barRead, barWrite
	if spec.Bar ~= nil then
		local read, write, reason = build(spec.Bar, true)
		if reason then
			warn("[" .. name .. "] Bar: " .. reason .. ", feature disabled")
			return
		end
		barRead, barWrite = read, write
	end
	local timers = {}
	for index, timerSpec in ipairs(spec.Timers or {}) do
		local read, write, reason = build(timerSpec, false)
		if reason then
			warn("[" .. name .. "] Timers[" .. index .. "]: " .. reason .. ", feature disabled")
			return
		end
		timers[#timers + 1] = {
			read = read, write = write,
			threshold = timerSpec.Threshold or 0.001,
			zero = timerSpec.Zero or 0,
		}
	end

	local keep = math.clamp(spec.DrainKeep or 1, 0, 1)
	local state = { refunds = 0, timerWrites = 0, readFailures = 0, last = nil, connection = nil }

	state.connection = RunService.Heartbeat:Connect(function()
		if barRead then
			local ok, current, max = pcall(barRead)
			if not ok or type(current) ~= "number" or type(max) ~= "number" or current ~= current or max <= 0 then
				state.readFailures = state.readFailures + 1
				state.last = nil
			elseif state.last and current < state.last then
				local refunded = math.min(max, current + (state.last - current) * keep)
				if pcall(barWrite, refunded) then
					state.refunds = state.refunds + 1
					state.last = refunded
				else
					state.last = current
				end
			else
				state.last = current
			end
		end
		for _, timer in ipairs(timers) do
			local ok, value = pcall(timer.read)
			if ok and type(value) == "number" and value == value and value > timer.threshold then
				if pcall(timer.write, timer.zero) then
					state.timerWrites = state.timerWrites + 1
				end
			end
		end
	end)
	active[name] = state
end

function InfKit.stop(name)
	local state = active[name]
	if state then
		state.connection:Disconnect()
		active[name] = nil
	end
end

function InfKit.stopAll()
	for name in pairs(active) do
		InfKit.stop(name)
	end
end

function InfKit.status(name)
	local state = active[name]
	if not state then
		return nil
	end
	return { refunds = state.refunds, timerWrites = state.timerWrites, readFailures = state.readFailures, last = state.last }
end

return InfKit
