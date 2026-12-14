local ReachShift = {}

-- Returns the claimed self position, or nil when the required shift exceeds maxShift.
-- The claim is the smallest lie: the real position when it is already within the
-- limit, otherwise the closest point to the real position that sits `limit - epsilon`
-- studs from the target along the target -> self line.
function ReachShift.plan(myPosition, targetPosition, limit, epsilon, maxShift)
	local delta = myPosition - targetPosition
	local dist = delta.Magnitude
	local allowed = limit - (epsilon or 0)
	if dist <= allowed then
		return myPosition
	end
	if dist <= 0.0001 or allowed <= 0 then
		return nil
	end
	local shift = dist - allowed
	if shift > (maxShift or 0) then
		return nil
	end
	return targetPosition + delta.Unit * allowed
end

return ReachShift
