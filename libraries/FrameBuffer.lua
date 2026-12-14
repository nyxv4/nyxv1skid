local FrameBuffer = {}

local CAPACITY = 24
local MAX_EXTRAPOLATE = 0.35
local MAX_SPEED = 150
local TELEPORT_JUMP = 40
local VELOCITY_WINDOW = 0.08

local buffers = setmetatable({}, { __mode = "k" })

local function finite(v)
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z
		and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

local function slot(buffer, age)
	return ((buffer.head - 1 - age) % CAPACITY) + 1
end

function FrameBuffer.record(part)
	local position = part.Position
	if not finite(position) then
		return
	end
	local buffer = buffers[part]
	if not buffer then
		buffer = { head = 0, count = 0, times = {}, positions = {} }
		buffers[part] = buffer
	end
	if buffer.count > 0 then
		local newest = slot(buffer, 0)
		if (position - buffer.positions[newest]).Magnitude > TELEPORT_JUMP then
			buffer.count = 0
		end
	end
	buffer.head = (buffer.head % CAPACITY) + 1
	buffer.times[buffer.head] = os.clock()
	buffer.positions[buffer.head] = position
	buffer.count = math.min(buffer.count + 1, CAPACITY)
end

-- Returns the part's position at time `at` (os.clock domain) and its measured velocity.
function FrameBuffer.state(part, at)
	local buffer = buffers[part]
	if not buffer or buffer.count == 0 then
		return part.Position, Vector3.zero
	end
	local newest = slot(buffer, 0)
	local newestTime = buffer.times[newest]
	local newestPosition = buffer.positions[newest]

	local velocity = Vector3.zero
	for age = 1, buffer.count - 1 do
		local index = slot(buffer, age)
		local dt = newestTime - buffer.times[index]
		if dt >= VELOCITY_WINDOW or age == buffer.count - 1 then
			if dt > 0.01 then
				velocity = (newestPosition - buffer.positions[index]) / dt
			end
			break
		end
	end
	if velocity.Magnitude ~= velocity.Magnitude or velocity.Magnitude > MAX_SPEED then
		velocity = Vector3.zero
	end

	if at >= newestTime then
		return newestPosition + velocity * math.min(at - newestTime, MAX_EXTRAPOLATE), velocity
	end
	for age = 0, buffer.count - 2 do
		local newer = slot(buffer, age)
		local older = slot(buffer, age + 1)
		if at >= buffer.times[older] then
			local span = buffer.times[newer] - buffer.times[older]
			local alpha = span > 1e-6 and (at - buffer.times[older]) / span or 1
			return buffer.positions[older]:Lerp(buffer.positions[newer], alpha), velocity
		end
	end
	local oldest = slot(buffer, buffer.count - 1)
	return buffer.positions[oldest], velocity
end

return FrameBuffer
