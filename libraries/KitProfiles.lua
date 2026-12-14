-- Scoring hints only, never enforced. Rates are fractions of a full bar per second.
-- [source: Roblox BedWars fandom wiki, Milo page, read 2026-12-08] Milo bar is disguise time in seconds, max 120.
-- [source: rbxbedwars.com Sigrid page + fandom Sigrid/Elk pages, read 2026-12-08] Sigrid values disagree between pages and are patch-dependent.
local KitProfiles = {}

KitProfiles.Milo = {
	DrainRates = { 1 / 120, 4.5 / 120 },
	RegenRates = { 3 / 120 },
	TransformCooldown = 1,
}

KitProfiles.Sigrid = {
	DrainRates = { 1 / 30, 1 / 15 },
	RegenRates = {},
	ChargeCooldown = 15,
	RemountCooldown = 5,
}

return KitProfiles
