-- ErrorTag.lua: part of GloweyLib, embedded in each of Glowey's plugins (Libs\GloweyLib). Adds
-- "[<Addon> <Version>]" to the end of a plugin's errors in BugGrabber, so a BugSack report says
-- which version threw them. Listed first in each plugin's .toc, so errors thrown while the other
-- files load are tagged too. Does nothing without BugGrabber, and leaves other addons' errors
-- alone. (From a snippet shared free to copy, no credit needed.)
-- Read from BugGrabber (!BugGrabber\BugGrabber.lua, v12.1.1): every error it catches ends with
-- EventRegistry:TriggerEvent("BugGrabber.BugGrabbed", tostring(errorObject)) (:421-422). It finds
-- repeats by comparing the message (fetchFromDatabase), so the tag goes on err.stack, never on
-- err.message. Its GetErrorByID reads `db`, nil until its saved variables load (:455-463), so the
-- error is looked for in GetDB() instead (`db or loadErrors`, :465). A stack it reads again (a new
-- session, or after two minutes) is tagged again: the event comes after that too.
--
-- Shared (MINOR 1): one BugGrabber callback for every plugin that embeds this file, each plugin
-- registered by name as its copy loads (_G.GloweyErrorTag.state.addons). The copy with the highest
-- MINOR provides the code (lib.impl), called at the time of each error. Older plugin releases
-- carry their own unshared copy: it keeps its own callback and tags only its own addon, so an
-- error is never tagged twice for one addon. An error thrown in the library's own code (a path
-- through Libs/GloweyLib/) also gets "[GloweyLib <module>]".
-- luacheck: read globals EventRegistry C_AddOns BugGrabber

local ADDON = ...
local MINOR = 1

local lib = _G.GloweyErrorTag
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyErrorTag = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.addons = S.addons or {}          -- { { name, tag, needles }, ... } in load order
	S.byName = S.byName or {}
	local I = {}

	-- Paths can be long ("Interface/AddOns/<Addon>/x.lua") or short ("[<Addon>/x.lua]").
	local function Mentions(rec, text)
		local name = rec.name
		if text:sub(1, #name + 1) == name .. "/" then return true end
		local needles = rec.needles
		for i = 1, #needles do
			if text:find(needles[i], 1, true) then return true end
		end
		return false
	end

	local function FindError(id)
		local db = BugGrabber and BugGrabber.GetDB and BugGrabber:GetDB()
		if type(db) ~= "table" then return end
		for i = #db, 1, -1 do
			if tostring(db[i]) == id then return db[i] end
		end
	end

	-- One error BugGrabber caught: each registered plugin it mentions gets its tag once.
	function I.Bug(id)
		if #S.addons == 0 then return end
		local err = FindError(id)
		if not err or type(err.message) ~= "string" then return end
		local stack = type(err.stack) == "string" and err.stack or ""
		local out = stack
		for _, rec in ipairs(S.addons) do
			if not out:find(rec.tag, 1, true) and (Mentions(rec, err.message) or Mentions(rec, stack)) then
				out = (out ~= "" and out .. "\n" or "") .. rec.tag
			end
		end
		-- (An error thrown inside the library a plugin embeds also names the module: "[GloweyLib Host]",
		-- after the plugin's own tag. Which plugin's copy ran is the plugin tag's job.)
		for _, text in ipairs({ err.message, stack }) do
			for module in text:gmatch("[/\\]Libs[/\\]GloweyLib[/\\]([%w_]+)%.lua") do
				local tag = "[GloweyLib " .. module .. "]"
				if not out:find(tag, 1, true) then out = (out ~= "" and out .. "\n" or "") .. tag end
			end
		end
		if out ~= stack then err.stack = out end
	end

	-- A plugin's errors are tagged from now on (its copy of this file calls it as it loads).
	function I.Register(name)
		if type(name) ~= "string" or S.byName[name] then return end
		if not (EventRegistry and C_AddOns and C_AddOns.GetAddOnMetadata) then return end
		local version = C_AddOns.GetAddOnMetadata(name, "Version") or "?"
		-- (A copy run from the repo carries the packager's placeholder: it is a dev copy.)
		if version:find("@", 1, true) then version = "dev" end
		local rec = {
			name = name,
			tag = "[" .. name .. " " .. version .. "]",
			needles = { "/" .. name .. "/", "[" .. name .. "/", "'" .. name .. "'" },
		}
		S.byName[name] = rec
		S.addons[#S.addons + 1] = rec
		if not S.hooked then
			S.hooked = true
			S.owner = S.owner or {}
			EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", function(_, bugId)
				local impl = lib.impl
				if impl and impl.Bug then impl.Bug(bugId) end
			end, S.owner)
		end
	end

	return I
end)()
end

lib.impl.Register(ADDON)
