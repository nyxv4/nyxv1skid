local needles = {'consume', 'swordhit', 'attack', 'hit', 'eat', 'drink', 'potion'}
local logLimit = 400
local logged = 0

local players = game:GetService('Players')
local replicated = game:GetService('ReplicatedStorage')
local lplr = players.LocalPlayer

local function matches(name)
	name = string.lower(name)
	for _, needle in needles do
		if string.find(name, needle, 1, true) then
			return true
		end
	end
	return false
end

local function fmt(value, depth)
	depth = depth or 0
	local kind = typeof(value)
	if kind == 'table' then
		if depth >= 2 then
			return '{table}'
		end
		local parts = {}
		local count = 0
		for k, v in value do
			count = count + 1
			if count > 12 then
				parts[#parts + 1] = 'more'
				break
			end
			parts[#parts + 1] = tostring(k) .. '=' .. fmt(v, depth + 1)
		end
		return '{' .. table.concat(parts, ', ') .. '}'
	elseif kind == 'Instance' then
		return value.ClassName .. ':' .. value.Name
	end
	return kind .. ':' .. tostring(value)
end

print('probe: remotes whose names match the filter')
for _, inst in replicated:GetDescendants() do
	if (inst:IsA('RemoteEvent') or inst:IsA('RemoteFunction')) and matches(inst.Name) then
		print('probe: remote', inst:GetFullName(), inst.ClassName)
	end
end

if hookmetamethod and getnamecallmethod and checkcaller then
	local old
	local hook = function(self, ...)
		local method = getnamecallmethod()
		if (method == 'FireServer' or method == 'InvokeServer') and typeof(self) == 'Instance' and logged < logLimit and matches(self.Name) then
			logged = logged + 1
			local args = table.pack(...)
			local out = {}
			for i = 1, args.n do
				out[i] = fmt(args[i])
			end
			print(string.format('probe: %s %s caller=%s args=(%s)', method, self.Name, checkcaller() and 'script' or 'game', table.concat(out, ', ')))
		end
		return old(self, ...)
	end
	if newcclosure then
		hook = newcclosure(hook)
	end
	old = hookmetamethod(game, '__namecall', hook)
	print('probe: namecall hook installed, logging up to ' .. logLimit .. ' calls')
else
	warn('probe: executor lacks hookmetamethod, getnamecallmethod or checkcaller, remote logging disabled')
end

local watched = setmetatable({}, {__mode = 'k'})

local function watchInstance(inst, label)
	if watched[inst] then
		return
	end
	watched[inst] = true
	inst.AttributeChanged:Connect(function(name)
		print(string.format('probe: attribute %s.%s = %s', label, name, fmt(inst:GetAttribute(name))))
	end)
	for name, value in inst:GetAttributes() do
		print(string.format('probe: attribute %s.%s (initial) = %s', label, name, fmt(value)))
	end
end

local function watchCharacter(character)
	watchInstance(character, 'Character')
	local humanoid = character:WaitForChild('Humanoid', 10)
	if not humanoid then
		return
	end
	watchInstance(humanoid, 'Humanoid')
	local animator = humanoid:FindFirstChildOfClass('Animator')
	if animator then
		animator.AnimationPlayed:Connect(function(track)
			print('probe: animation', track.Animation and track.Animation.AnimationId or 'unknown', track.Name)
		end)
	end
	character.ChildAdded:Connect(function(child)
		print('probe: character child added', child.ClassName, child.Name)
	end)
end

watchInstance(lplr, 'Player')
if lplr.Character then
	task.spawn(watchCharacter, lplr.Character)
end
lplr.CharacterAdded:Connect(watchCharacter)

print('probe: ready. consume a potion, then drink Fury, with Killaura on, and compare the logs')
