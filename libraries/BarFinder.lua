local RunService = game:GetService("RunService")

local BarFinder = {}

local MAX_DEPTH = 3
local MAX_NODES = 3000
local SAMPLE_INTERVAL = 0.1
local MAX_SAMPLES = 6000
local MIN_SAMPLES = 20
local RATE_TOLERANCE = 2

local connection
local series = {}
local keyPaths = {}
local sampleCount = 0

local function finiteNumber(n)
	return n == n and n > -1e9 and n < 1e9
end

local function pathString(keys)
	local parts = {}
	for i, key in ipairs(keys) do
		parts[i] = tostring(key)
	end
	return table.concat(parts, ".")
end

local function walk(root, rootName, visit)
	local visited = { [root] = true }
	local nodes = 0
	local function step(value, keys, depth)
		for key, child in pairs(value) do
			nodes = nodes + 1
			if nodes >= MAX_NODES then
				return
			end
			local childKeys = table.clone(keys)
			childKeys[#childKeys + 1] = key
			local kind = type(child)
			if kind == "number" then
				if finiteNumber(child) then
					visit(childKeys, child)
				end
			elseif kind == "table" and depth < MAX_DEPTH and not visited[child] then
				visited[child] = true
				step(child, childKeys, depth + 1)
			end
		end
	end
	pcall(step, root, { rootName }, 1)
end

local function sample(roots)
	sampleCount = sampleCount + 1
	local now = os.clock()
	for rootName, root in pairs(roots) do
		local resolved = root
		if type(root) == "function" then
			local ok, value = pcall(root)
			resolved = ok and value or nil
		end
		if type(resolved) == "table" then
			walk(resolved, tostring(rootName), function(keys, number)
				local path = pathString(keys)
				local entry = series[path]
				if not entry then
					entry = { values = {}, times = {} }
					series[path] = entry
					keyPaths[path] = keys
				end
				entry.values[#entry.values + 1] = number
				entry.times[#entry.times + 1] = now
			end)
		end
	end
end

local function percentile(list, fraction)
	if #list == 0 then
		return nil
	end
	table.sort(list)
	return list[math.clamp(math.ceil(#list * fraction), 1, #list)]
end

local function nearAny(rate, targets)
	if not rate or not targets then
		return false
	end
	for _, target in ipairs(targets) do
		if target > 0 and rate >= target / RATE_TOLERANCE and rate <= target * RATE_TOLERANCE then
			return true
		end
	end
	return false
end

local function anyPercentileNear(list, targets)
	for _, fraction in ipairs({ 0.25, 0.5, 0.75 }) do
		if nearAny(percentile(list, fraction), targets) then
			return true
		end
	end
	return false
end

-- Wraps an Instance getter so its attributes can be scanned like a table.
function BarFinder.attributes(getInstance)
	return function()
		local instance = getInstance()
		if not instance or not instance.Parent then
			return nil
		end
		return instance:GetAttributes()
	end
end

-- roots: { Name = table | function() return table end }.
function BarFinder.start(roots)
	if connection then
		return
	end
	series = {}
	keyPaths = {}
	sampleCount = 0
	local accumulator = 0
	connection = RunService.Heartbeat:Connect(function(dt)
		accumulator = accumulator + dt
		if accumulator < SAMPLE_INTERVAL then
			return
		end
		accumulator = 0
		sample(roots)
		if sampleCount >= MAX_SAMPLES then
			BarFinder.stop()
			print("[BarFinder] sample cap reached, stopped")
		end
	end)
end

function BarFinder.stop()
	if connection then
		connection:Disconnect()
		connection = nil
	end
end

function BarFinder.keysFor(path)
	local keys = keyPaths[path]
	return keys and table.clone(keys) or nil
end

-- Bars fall on use and refill gradually when idle. profile (optional) adds a bonus when the observed
-- drain and refill rates match the kit's known rates.
function BarFinder.report(limit, profile)
	local ranked = {}
	for path, entry in pairs(series) do
		local values, times = entry.values, entry.times
		if #values >= MIN_SAMPLES then
			local minValue, maxValue = math.huge, -math.huge
			for _, v in ipairs(values) do
				minValue = math.min(minValue, v)
				maxValue = math.max(maxValue, v)
			end
			local range = maxValue - minValue
			if range >= 0.01 and maxValue > 0.0001 then
				local downs, ups, downMove, upMove, resets = 0, 0, 0, 0, 0
				local drainRates, regenRates = {}, {}
				for i = 2, #values do
					local d = values[i] - values[i - 1]
					local dt = times[i] - times[i - 1]
					if d < -range * 0.005 then
						downs = downs + 1
						downMove = downMove - d
						if dt > 0.01 and -d <= range * 0.1 then
							drainRates[#drainRates + 1] = (-d / dt) / maxValue
						end
					elseif d > range * 0.005 then
						ups = ups + 1
						upMove = upMove + d
						if d > range * 0.5 then
							resets = resets + 1
						end
						if dt > 0.01 and d <= range * 0.1 then
							regenRates[#regenRates + 1] = (d / dt) / maxValue
						end
					end
				end
				if downs >= 1 and ups >= 2 then
					local balance = math.min(downMove, upMove) / math.max(downMove, upMove)
					local score = balance * (1 - math.min(resets / ups, 1))
					local drainMatch, regenMatch = false, false
					if profile then
						drainMatch = anyPercentileNear(drainRates, profile.DrainRates)
						regenMatch = anyPercentileNear(regenRates, profile.RegenRates)
						score = score * (1 + (drainMatch and 0.5 or 0) + (regenMatch and 0.5 or 0))
					end
					ranked[#ranked + 1] = {
						path = path, score = score, min = minValue, max = maxValue,
						first = values[1], last = values[#values], downs = downs, ups = ups, resets = resets,
						drainMatch = drainMatch, regenMatch = regenMatch,
					}
				end
			end
		end
	end
	table.sort(ranked, function(a, b)
		return a.score > b.score
	end)
	local lines = {}
	for i = 1, math.min(limit or 10, #ranked) do
		local r = ranked[i]
		lines[i] = string.format(
			"%2d. %s  score=%.2f min=%.3f max=%.3f first=%.3f last=%.3f downs=%d ups=%d resets=%d drainMatch=%s regenMatch=%s",
			i, r.path, r.score, r.min, r.max, r.first, r.last, r.downs, r.ups, r.resets, tostring(r.drainMatch), tostring(r.regenMatch)
		)
	end
	return lines, ranked
end

-- Cooldown timers sit at 0, jump up on use, then count down at a steady rate. Unit-agnostic.
-- Timers stored as absolute end timestamps do not tick and will not appear here.
function BarFinder.reportTimers(limit)
	local ranked = {}
	for path, entry in pairs(series) do
		local values, times = entry.values, entry.times
		if #values >= MIN_SAMPLES then
			local minValue, maxValue = math.huge, -math.huge
			for _, v in ipairs(values) do
				minValue = math.min(minValue, v)
				maxValue = math.max(maxValue, v)
			end
			if minValue <= 0.001 and maxValue >= 0.5 then
				local jumps = 0
				local rates = {}
				for i = 2, #values do
					local d = values[i] - values[i - 1]
					local dt = times[i] - times[i - 1]
					if dt > 0.01 then
						if d > maxValue * 0.5 then
							jumps = jumps + 1
						elseif d < 0 and values[i] > 0 then
							rates[#rates + 1] = -d / dt
						end
					end
				end
				if jumps >= 1 and #rates >= 5 then
					local median = percentile(table.clone(rates), 0.5)
					local steady = 0
					for _, rate in ipairs(rates) do
						if rate >= median * 0.6 and rate <= median * 1.4 then
							steady = steady + 1
						end
					end
					ranked[#ranked + 1] = {
						path = path, score = steady / #rates, max = maxValue, jumps = jumps, rate = median,
					}
				end
			end
		end
	end
	table.sort(ranked, function(a, b)
		return a.score > b.score
	end)
	local lines = {}
	for i = 1, math.min(limit or 10, #ranked) do
		local r = ranked[i]
		lines[i] = string.format("%2d. %s  score=%.2f max=%.3f jumps=%d countdownRate=%.3f/s", i, r.path, r.score, r.max, r.jumps, r.rate)
	end
	return lines, ranked
end

return BarFinder
