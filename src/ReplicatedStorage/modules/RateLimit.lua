--[[
--Description: RateLimit.lua - unified per-player / per-key request rate limiting
--Version: 1.0
--]]

-- Shared helper for the framework's request-frequency checks. `store` is an
-- ordinary table owned by the caller (usually a per-player state table); `key`
-- is the bucket within that store. Callers use either a string name or a number
-- such as UserId; the key is stored as given.
local RateLimit = {}

-- Returns true and records the current time when the last attempt for `key` is
-- older than `intervalSeconds` (or absent); returns false while the window is
-- still open. `intervalSeconds <= 0` never allows consumption.
function RateLimit.TryConsume(
	store: { [string | number]: number },
	key: string | number,
	intervalSeconds: number
): boolean
	if intervalSeconds <= 0 then
		return false
	end

	local now = os.clock()
	local last = store[key]
	if type(last) == "number" and now - last < intervalSeconds then
		return false
	end

	store[key] = now
	return true
end

return RateLimit
