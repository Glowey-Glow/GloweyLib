-- Handover.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). Taking over a
-- setting that belongs to someone else (another addon, Daylight UI, a CVar) and giving it back
-- exactly, plus the "which one does it?" question asked once.
--
-- The owner's rule for every overlap (memory: conflicts default to Daylight UI's side, revertible):
-- ours wins by default, the other side's switch is turned off and what it was is kept, and it comes
-- back exactly so when ours stands down (the player's choice, our feature off, Revert). So:
--
--   ns.Handover.Take(owner, key, get, set, off)  -> true while taken
--        owner: the plugin ("DaylightFishing"); key: a name for the setting, one per owner
--        ("other.afterFight"); get() reads it; set(value) writes it (false back, or an
--        error, means it wasn't written); off: the value that means "off" (default false).
--        get may instead be a spec { get, set, off, ready, restore } (Handover.Field / CVar / Dui
--        make one).
--        The first take keeps the value it had (nil: unset, its default) in the owner's saved table,
--        and only once the write went through. A value already off is not taken (the player's own,
--        or the addon's part switched off: nothing of it is ours to give back). A setting taken
--        before is set off again if it was put back on meanwhile.
--   ns.Handover.Give(owner, key)  -> true once nothing of it is held: the kept value written back
--        exactly (nil: back to unset), and the record dropped only when that write went through
--        (else it stays, and the next Give, at the next login say, tries again: Daylight UI says no
--        while its module is off). One the player changed since (neither off nor the kept value) is
--        left as they set it, and the record dropped. With restore = "always" on the spec the kept
--        value is written back whatever the setting is now (it isn't read): for a number or a text
--        whose every value is the other side's (Addon Skins' hand-overs, OneForAll's chat fade).
--   ns.Handover.GiveAll(owner)    -> how many are still held after giving everything back
--   ns.Handover.Pending(owner)    -> how many are held, and their keys (sorted): for a Revert button
--   ns.Handover.Taken(owner, key) -> whether held, and the kept value
--   ns.Handover.Define(owner, key, spec)  get/set/off/ready for key without taking it (so Give and
--        GiveAll work in a session that never took it: at login, before anything else runs)
--   ns.Handover.Adopt(owner, key, was)  a record the plugin kept its own way before (Fishing's
--        old db.*Was fields, Essentials' duiGave, ...) moved in, when there is none yet
--   ns.Handover.Use(owner, store)  where the owner's records live: a table, or a function returning
--        one (Gear: one per character GUID, as a value taken under one character's profile of the
--        other addon must go back there). Default: <owner>DB.handover (made when missing, the
--        saved variable itself never: without it nothing is taken). Records: store.took[key] =
--        { v = the value before (nil: unset), at = time() }; store.asked[id] = true (AskOnce).
--
--   ns.Handover.Field(addon, root, field[, off])  a spec for a field of another addon's saved table:
--        root is a dotted global path ("OtherAddonDB.settings") or a function returning the table;
--        ready while addon is loaded and the table is there (for an addon that reads its settings
--        live, so the change holds at once).
--   ns.Handover.CVar(name[, off])  a spec for a CVar (C_CVar; nil back = its default)
--   ns.Handover.Dui(scope, path[, off])  a spec for one of Daylight UI's settings (its API.GetSetting
--        and DaylightUI:Set, which says false while that module is off); ready while the real
--        Daylight UI runs with that module on (never Host.lua's stand-in)
--
--   ns.Handover.AskOnce{ owner, id, title, body, main = { label, fn }, other = { label, fn },
--        onClose, when, guide, asked, setAsked, tries, gap }
--        The question on the plugin's guide note (ns.Guide.Note: its look, the controller, never over
--        a welcome or tour, Daylight UI's guide or another plugin's), once: asked once the player
--        answers (either button or the X), kept in store.asked[id] (or by asked() / setAsked(), for
--        a plugin's own old flag). when(): ask only while true. title and body may be functions
--        (read as it shows). In a fight, or while the note can't show, it tries again `gap` seconds
--        later (default 20), `tries` times (default 6) this session: a bounded wait, never a poll.
--        -> true when shown now; false and why ("asked", "not now", "no guide", "waiting", "later",
--        "gave up") otherwise.
--
-- Based on Essentials BuffManners.lua:86-227 (duiGave: kept with the value, nil = default; given
-- back only once Daylight UI took the write; a re-entry guard for its own writes; AskSelfBy's
-- bounded retries, :240-266), Fishing's and Recipes' old hand-overs (a field of another addon's
-- saved settings kept in db.*Was, asked once), Gear Overlap.lua:118-266 (a value already off is
-- the player's, no rival; kept per character GUID; given back only while still off), Addon Skins
-- Core.lua:2658-2790 (ns.Handover: an `off` other than false, `ready`, nothing switched before the
-- player answered).
--
-- Shared (MINOR 1): one global, _G.GloweyHandover; the copy with the highest MINOR provides the code
-- (lib.impl), called at the time of each call. The get/set functions live for the session in
-- lib.state.defs; the records in each owner's saved variables.
-- luacheck: read globals C_AddOns C_CVar GetCVar SetCVar InCombatLockdown C_Timer time geterrorhandler

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweyHandover
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyHandover = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.defs = S.defs or {}              -- [owner][key] = { get, set, off, ready }
	S.stores = S.stores or {}          -- [owner] = table or function
	S.busy = S.busy or {}              -- [owner] = true while one of its writes runs
	S.ns = S.ns or {}                  -- [owner] = the plugin's ns (its Guide)
	S.asking = S.asking or {}          -- [owner .. "\n" .. id] = tries so far, while a retry waits
	local I = {}

	local function Secret(v)
		local f = rawget(_G, "issecretvalue")
		return f ~= nil and f(v) and true or false
	end

	local function Report(err)
		if geterrorhandler then geterrorhandler()(err) end
	end

	function I.Bind(owner, pns)
		if type(owner) == "string" and type(pns) == "table" then S.ns[owner] = pns end
	end

	function I.Use(owner, store)
		if owner == nil then return end
		S.stores[owner] = store
	end

	-- The owner's records: { took = {}, asked = {} }, or nil when there is nowhere to keep them.
	local function Store(owner)
		local s = S.stores[owner]
		local root
		if type(s) == "function" then
			local ok, r = pcall(s)
			root = ok and r or nil
		elseif type(s) == "table" then
			root = s
		elseif type(owner) == "string" then
			local db = rawget(_G, owner .. "DB")
			if type(db) ~= "table" then return nil end
			if type(db.handover) ~= "table" then db.handover = {} end
			root = db.handover
		end
		if type(root) ~= "table" then return nil end
		if type(root.took) ~= "table" then root.took = {} end
		if type(root.asked) ~= "table" then root.asked = {} end
		return root
	end
	I.Store = Store

	local function Defs(owner)
		local d = S.defs[owner]
		if not d then
			d = {}
			S.defs[owner] = d
		end
		return d
	end

	function I.Define(owner, key, spec)
		if owner == nil or key == nil or type(spec) ~= "table" then return false end
		if type(spec.get) ~= "function" or type(spec.set) ~= "function" then return false end
		Defs(owner)[key] = spec
		return true
	end

	local function Off(def)
		if def.off == nil then return false end
		return def.off
	end

	local function Ready(def)
		if type(def.ready) ~= "function" then return true end
		local ok, yes = pcall(def.ready)
		return ok and yes and true or false
	end

	-- get(): ok, value (not ok when it errors or the value is secret).
	local function Read(def)
		local ok, v = pcall(def.get)
		if not ok then
			Report(v)
			return false
		end
		if Secret(v) then return false end
		return true, v
	end

	-- set(value): true once written. The owner's own handlers hear its writes (a setting changing),
	-- and a Take or Give they start then is let be (S.busy).
	local function Write(owner, def, v)
		S.busy[owner] = true
		local ok, r = pcall(def.set, v)
		S.busy[owner] = nil
		if not ok then
			Report(r)
			return false
		end
		return r ~= false
	end

	function I.Take(owner, key, get, set, off)
		if owner == nil or key == nil or S.busy[owner] then return false end
		if type(get) == "table" then
			I.Define(owner, key, get)
		elseif type(get) == "function" then
			I.Define(owner, key, { get = get, set = set, off = off })
		end
		local def = Defs(owner)[key]
		if not def or not Ready(def) then return false end
		local store = Store(owner)
		if not store then return false end
		local ok, cur = Read(def)
		if not ok then return false end
		local offv = Off(def)
		local rec = store.took[key]
		if type(rec) == "table" then
			if cur ~= offv then Write(owner, def, offv) end
			return true
		end
		if cur == offv then return false end
		-- (Kept first, so what it was is never lost; dropped again if the write didn't go through.)
		store.took[key] = { v = cur, at = time and time() or nil }
		if Write(owner, def, offv) then return true end
		store.took[key] = nil
		return false
	end

	function I.Give(owner, key)
		if owner == nil or key == nil or S.busy[owner] then return false end
		local store = Store(owner)
		local rec = store and store.took[key]
		if rec == nil then return true end
		if type(rec) ~= "table" then
			store.took[key] = nil
			return true
		end
		local def = Defs(owner)[key]
		if not def or not Ready(def) then return false end
		if def.restore ~= "always" then
			local ok, cur = Read(def)
			local offv = Off(def)
			if ok and cur ~= nil and cur ~= offv and cur ~= rec.v then
				-- (The player set it themselves since: theirs stands.)
				store.took[key] = nil
				return true
			end
		end
		if Write(owner, def, rec.v) then
			store.took[key] = nil
			return true
		end
		return false
	end

	local function Keys(store)
		local keys = {}
		for k in pairs(store.took) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		return keys
	end

	function I.GiveAll(owner)
		local store = Store(owner)
		if not store then return 0 end
		local left = 0
		for _, k in ipairs(Keys(store)) do
			if not lib.impl.Give(owner, k) then left = left + 1 end
		end
		return left
	end

	function I.Pending(owner)
		local store = Store(owner)
		if not store then return 0, {} end
		local keys = Keys(store)
		return #keys, keys
	end

	function I.Taken(owner, key)
		local store = Store(owner)
		local rec = store and store.took[key]
		if type(rec) ~= "table" then return false end
		return true, rec.v
	end

	function I.Adopt(owner, key, was)
		local store = Store(owner)
		if not store or key == nil or store.took[key] ~= nil then return false end
		store.took[key] = { v = was, at = time and time() or nil }
		return true
	end

	-- ---------------------------------------------------------------------------------------------
	-- Specs
	-- ---------------------------------------------------------------------------------------------
	local function Loaded(addon)
		local A = C_AddOns
		if type(A) ~= "table" or type(A.IsAddOnLoaded) ~= "function" then return false end
		local ok, on = pcall(A.IsAddOnLoaded, addon)
		return ok and on and true or false
	end
	I.Loaded = Loaded

	local function Path(path)
		local t = _G
		for word in tostring(path):gmatch("[^%.]+") do
			if type(t) ~= "table" then return nil end
			t = rawget(t, word)
		end
		return type(t) == "table" and t or nil
	end

	function I.Field(addon, root, field, off)
		local function Root()
			if type(root) == "function" then
				local ok, t = pcall(root)
				return (ok and type(t) == "table") and t or nil
			end
			return Path(root)
		end
		return {
			off = off,
			ready = function() return (addon == nil or Loaded(addon)) and Root() ~= nil end,
			get = function()
				local t = Root()
				if not t then error("Handover.Field: " .. tostring(root) .. " is not there", 0) end
				return t[field]
			end,
			set = function(v)
				local t = Root()
				if not t then return false end
				t[field] = v
				return true
			end,
		}
	end

	function I.CVar(name, off)
		return {
			off = off,
			get = function()
				if type(C_CVar) == "table" and type(C_CVar.GetCVar) == "function" then return C_CVar.GetCVar(name) end
				return GetCVar(name)
			end,
			set = function(v)
				if v == nil and type(C_CVar) == "table" and type(C_CVar.GetCVarDefault) == "function" then
					v = C_CVar.GetCVarDefault(name)
				end
				if v == nil then return false end
				if type(C_CVar) == "table" and type(C_CVar.SetCVar) == "function" then return C_CVar.SetCVar(name, v) ~= false end
				return SetCVar(name, v) ~= false
			end,
		}
	end

	local function RealDui()
		local D = rawget(_G, "DaylightUI")
		if type(D) ~= "table" or type(D.API) ~= "table" or D.API.major ~= 1 then return nil end
		return D
	end

	function I.Dui(scope, path, off)
		return {
			off = off,
			ready = function()
				local D = RealDui()
				if not D then return false end
				local on = D.API.IsModuleEnabled
				if type(on) ~= "function" then return true end
				local ok, yes = pcall(on, scope)
				return ok and yes and true or false
			end,
			get = function()
				local D = RealDui()
				if not D or type(D.API.GetSetting) ~= "function" then error("Handover.Dui: no Daylight UI", 0) end
				return D.API.GetSetting(scope, path)
			end,
			set = function(v)
				local D = RealDui()
				if not D or type(D.Set) ~= "function" then return false end
				return D:Set(scope, path, v) ~= false
			end,
		}
	end

	-- ---------------------------------------------------------------------------------------------
	-- The question, asked once
	-- ---------------------------------------------------------------------------------------------
	local function Text(v)
		if type(v) == "function" then
			local ok, s = pcall(v)
			return ok and s or ""
		end
		return v
	end

	local function Asked(spec)
		if type(spec.asked) == "function" then
			local ok, yes = pcall(spec.asked)
			return ok and yes and true or false
		end
		local store = Store(spec.owner)
		return store ~= nil and store.asked[spec.id] == true
	end

	local function Mark(spec)
		if type(spec.setAsked) == "function" then
			local ok, err = pcall(spec.setAsked)
			if not ok then Report(err) end
			return
		end
		local store = Store(spec.owner)
		if store then store.asked[spec.id] = true end
	end

	local function Answer(spec, fn)
		return function()
			Mark(spec)
			if type(fn) == "function" then
				local ok, err = pcall(fn)
				if not ok then Report(err) end
			end
		end
	end

	function I.AskOnce(spec, tries)
		if type(spec) ~= "table" or spec.owner == nil or spec.id == nil or type(spec.main) ~= "table" then
			return false, "bad"
		end
		local slot = tostring(spec.owner) .. "\n" .. tostring(spec.id)
		-- (A retry already waits: it asks itself.)
		if tries == nil and S.asking[slot] then return false, "waiting" end
		S.asking[slot] = nil
		if Asked(spec) then return false, "asked" end
		if type(spec.when) == "function" then
			local ok, yes = pcall(spec.when)
			if not (ok and yes) then return false, "not now" end
		end
		local pns = S.ns[spec.owner]
		local guide = spec.guide or (type(pns) == "table" and pns.Guide)
		if type(guide) ~= "table" or type(guide.Note) ~= "function" then return false, "no guide" end
		local shown = false
		if not InCombatLockdown() then
			local other = spec.other
			local ok, up = pcall(guide.Note, Text(spec.title), Text(spec.body),
				{ spec.main[1], Answer(spec, spec.main[2]) },
				type(other) == "table" and { other[1], Answer(spec, other[2]) } or nil,
				Answer(spec, spec.onClose))
			if not ok then Report(up) end
			shown = ok and up and true or false
		end
		if shown then return true end
		tries = (tries or 0) + 1
		if tries >= (tonumber(spec.tries) or 6) or not (C_Timer and C_Timer.After) then return false, "gave up" end
		S.asking[slot] = tries
		C_Timer.After(tonumber(spec.gap) or 20, function()
			if S.asking[slot] == tries then lib.impl.AskOnce(spec, tries) end
		end)
		return false, "later"
	end

	return I
end)()
end

-- ns.Handover for every plugin: each name read from the newest impl at the time of the call.
if not lib.api then
	lib.api = setmetatable({}, { __index = function(t, k)
		local v = lib.impl and lib.impl[k]
		if type(v) ~= "function" then return v end
		local fw = function(...) return lib.impl[k](...) end
		rawset(t, k, fw)
		return fw
	end })
end

if ADDON == "GloweyLib" then return end
ns.Handover = lib.api
lib.impl.Bind(ADDON, ns)
