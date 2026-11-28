-- Settings.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). A plugin's
-- settings reader, kept until a setting of its own changes:
--
--   local Set = ns.Settings.New(ADDON, DEFAULTS)
--   Set.Get(path)           the setting (Daylight UI's API.GetSetting, or Host.lua's stand-in), else
--                           its default: DEFAULTS[path], or DEFAULTS walked by the dots of path
--                           ("combatTimer.hold"), so flat and nested defaults both work
--   Set.Reader(prefix)      fn(name) = Get(prefix .. "." .. name); each full path made once, so a
--                           reader called every frame builds no strings
--   Set.Set(path, value)    -> true once written (DaylightUI:Set, or Host's: the options page and
--                           SettingChanged follow); false without either, or when it said no
--   Set.Forget()            the kept values dropped (the next Get asks again)
--   Set.Defaults            the DEFAULTS table given (New again with a table replaces it)
--
-- What is kept: a value the API answered, once the plugin is logged in (its Login, or IsLoggedIn()
-- at New): before that the settings aren't all there (Fishing Core.lua:59-79). A default given in
-- place of a nil answer is not kept: Daylight UI answers nil for a module it hasn't switched on yet,
-- so the next read asks again and finds the real value as soon as it is there (Gear
-- Core.lua:161-176). Every SettingChanged for the plugin drops what was kept (Essentials
-- Core.lua:378-381, Fishing :77-79, Gear :567-571), as does every Login. The plugin's own
-- SettingChanged handlers registered before New's may read old values: call Set.Forget() first in
-- those, or call New before registering them (its handler then runs first).
-- Based on Essentials Core.lua:41-80 (cache, Reader, nested defaults), Fishing Core.lua:55-79 (not
-- kept before login), Gear Core.lua:157-184 (no default kept, SetSetting), Recipes Core.lua:88-101
-- (ns.Set; its ns.Get kept nothing, read by 56 call sites including the price code).
--
-- Shared (MINOR 1): one global, _G.GloweySettings, each plugin a record in lib.state.addons; the
-- copy with the highest MINOR provides the code (lib.impl). The object New returns is a set of
-- forwarders: each call goes to the newest impl with the plugin's record. The API is found at the
-- time of each call: the plugin's ns.API / ns.DUI (Host.lua sets them), else Daylight UI's.
-- luacheck: read globals IsLoggedIn geterrorhandler

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweySettings
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweySettings = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.addons = S.addons or {}          -- [addon] = { addon, defaults, cache, ready, listening, paths }
	S.ns = S.ns or {}                  -- [addon] = the plugin's ns (its API and DUI)
	local I = {}

	function I.Bind(addon, pns)
		if type(addon) == "string" and type(pns) == "table" then S.ns[addon] = pns end
	end

	local function DUI(rec)
		local pns = S.ns[rec.addon]
		local D = type(pns) == "table" and pns.DUI
		if type(D) ~= "table" then D = rawget(_G, "DaylightUI") end
		return type(D) == "table" and D or nil
	end

	local function API(rec)
		local pns = S.ns[rec.addon]
		local A = type(pns) == "table" and pns.API
		if type(A) ~= "table" then
			local D = DUI(rec)
			A = D and D.API
		end
		if type(A) ~= "table" or (A.major ~= nil and A.major ~= 1) then return nil end
		return A
	end

	local function Default(rec, path)
		local t = rec.defaults
		if type(t) ~= "table" or type(path) ~= "string" then return nil end
		local v = t[path]
		if v ~= nil then return v end
		if not path:find(".", 1, true) then return nil end
		for word in path:gmatch("[^%.]+") do
			if type(t) ~= "table" then return nil end
			t = t[word]
		end
		return t
	end
	I.Default = Default

	-- The plugin's Login and SettingChanged, heard once the API is there (at New, else at the
	-- first read after).
	local function Listen(rec)
		if rec.listening then return end
		local A = API(rec)
		if not A or type(A.For) ~= "function" then return end
		local ok, me = pcall(A.For, rec.addon)
		if not ok or type(me) ~= "table" or type(me.On) ~= "function" then return end
		rec.listening = true
		pcall(me.On, "Login", function() lib.impl.Login(rec) end)
		pcall(me.On, "SettingChanged", function(scope) lib.impl.Changed(rec, scope) end)
	end

	function I.Login(rec)
		rec.ready = true
		rec.cache = {}
	end

	function I.Changed(rec, scope)
		if scope == rec.addon then rec.cache = {} end
	end

	function I.Get(rec, path)
		local v = rec.cache[path]
		if v ~= nil then return v end
		if not rec.listening then Listen(rec) end
		local A = API(rec)
		local ok, value = false, nil
		if A and type(A.GetSetting) == "function" then ok, value = pcall(A.GetSetting, rec.addon, path) end
		if ok and value ~= nil then
			if rec.ready then rec.cache[path] = value end
			return value
		end
		return Default(rec, path)
	end

	function I.Reader(rec, prefix)
		local pre = tostring(prefix) .. "."
		local paths = {}
		return function(name)
			local path = paths[name]
			if not path then
				path = pre .. name
				paths[name] = path
			end
			return lib.impl.Get(rec, path)
		end
	end

	function I.Set(rec, path, value)
		local D = DUI(rec)
		if not D or type(D.Set) ~= "function" then return false end
		local ok, wrote = pcall(D.Set, D, rec.addon, path, value)
		rec.cache = {}
		return ok and wrote ~= false
	end

	function I.Forget(rec) rec.cache = {} end

	-- The plugin's reader: one record per addon (New again returns the same, with new defaults).
	function I.New(addon, defaults, pns)
		if type(addon) ~= "string" then return nil end
		if type(pns) == "table" then S.ns[addon] = pns end
		local rec = S.addons[addon]
		if not rec then
			rec = { addon = addon, cache = {}, ready = false }
			local ok, inGame = pcall(IsLoggedIn)
			rec.ready = ok and inGame == true
			S.addons[addon] = rec
			rec.object = {
				Get = function(path) return lib.impl.Get(rec, path) end,
				Reader = function(prefix) return lib.impl.Reader(rec, prefix) end,
				Set = function(path, value) return lib.impl.Set(rec, path, value) end,
				Forget = function() return lib.impl.Forget(rec) end,
			}
		end
		if type(defaults) == "table" then
			rec.defaults = defaults
			rec.object.Defaults = defaults
		end
		rec.cache = {}
		Listen(rec)
		return rec.object
	end

	return I
end)()
end

-- ns.Settings for every plugin: each name read from the newest impl at the time of the call.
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
ns.Settings = lib.api
lib.impl.Bind(ADDON, ns)
