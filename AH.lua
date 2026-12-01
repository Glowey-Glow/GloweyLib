-- AH.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). The Auction House as
-- the plugins share it: who is using it now, and what Daylight UI's own Auction House says.
--
--   ns.AH.Claim(owner, on)   owner (a string: "DaylightRecipes", "GloweyGear", or a finer key of
--                            one plugin's) is using the Auction House now (on) or done (off). While
--                            anybody holds a claim, AHDB's documented flag AuctionDB.ahBusy is set,
--                            and it is cleared only when the last claim goes, and only when it was
--                            us who set it.
--   ns.AH.Busy([except])     -> whether the Auction House is in use by someone: a claim other than
--                            except's, or AuctionDB.ahBusy set by an addon that isn't one of ours
--   ns.AH.Claims()           -> the claim list { owners = { [owner] = true }, set } (read only)
--   ns.AH.Module()           -> Daylight UI's Auction House module's own table (its ns), nil when it
--                            isn't loaded and switched on; the module record is kept once found
--   ns.AH.Dui()              -> the same, only while its window is the one in use: not when
--                            DaylightMogul owns the house, not with the game's own window kept
--   ns.AH.Store()            -> Daylight UI's price store and its house key (store, key), nil when
--                            any part is not as read
--   ns.AH.HouseKey([fallback]) -> which Auction House this is: Daylight UI's ruleset key when its
--                            module answers, else the same key read from the game ("US-PvP";
--                            "US-<Realm>" on a client with trading realms), else fallback (the key
--                            the caller saved for this character), else nil
--   ns.AH.Rules()            -> the rules key as the game gives it now, nil while it can't say
--   ns.AH.Buying()           -> something is being bought right now (Daylight UI's Buy.Pending, the
--                            game's buy dialog, the buyout question): ask nothing of the house
--   ns.AH.Mogul()            -> DaylightMogul's prices are there (its API.Price); second answer:
--                            Mogul owns the Auction House (DaylightUI.ahMogul)
--   ns.AH.Scanners([again])  -> the names (for the window) of the other addons running for this
--                            character whose full scan asks for the game's whole-house list
--   ns.AH.SCANNERS           { { folder, name, check() or nil }, ... }
--
-- The claim list is _G.GloweyAHBusy, the table Recipes (PriceSources.lua:340-365) and Gear
-- (Sweep.lua:289-313) already share, unchanged in shape ({ owners, set }), so their releases and
-- this interoperate: each sees the others' claims, and the flag is cleared only when nobody is
-- left. (Each keeping its own "we set it" note let one clear the flag mid-scan of the other.)
-- AHDB (folder AuctionDB) reads AuctionDB.ahBusy and holds its own requests while it is set (AHDB
-- 2.8.3 Scan.lua:291-296, Live.lua:267); the client keeps only the newest pending request.
--
-- Daylight UI's Auction House publishes its prices: DaylightUI.AuctionPrices (DaylightUI\API.md
-- "Auction House prices": API 1.15 Item, Offer, ScannedAt, Vendor, Soulbound, CUT, Ago; 1.18 Shown,
-- Last, Request), and DaylightUI.On("AuctionPricesChanged", fn) when a number moved. The table is
-- absent while its module is off and while DaylightMogul owns the house. Price reads go there first
-- (Recipes Prices.lua Published, Pane.lua; Store() below only for a Daylight UI before 1.18 and
-- for what the API doesn't give: its daily lows and how many items it knows). The rest of this
-- file has no public call: which window is in use, the ruleset key, the raw store and a pending
-- buy go through its module's own tables, checked and wrapped at every step, nil when one is
-- missing (each caller then does what it did without Daylight UI):
--   DaylightUI:GetModule("AuctionHouse") (DaylightUI\Core.lua:721), registered with ns = ns
--     (DaylightUI_AuctionHouse\Module.lua:5-8), .enabled once it runs (Core.lua:773);
--   DaylightUI.ahMogul: DaylightMogul owns the house (Module.lua:18);
--   its window swap is the module's "enabled" setting (Options.lua:48, Windows\Swap.lua:49);
--   ns.Ruleset.Key() (Ruleset.lua:54); ns.Store.Min / SeenAt (Store.lua:80-131); ns.Buy.Pending()
--     (Buy.lua:101).
-- Based on Recipes Prices.lua:26-29 (Mogul), :139-159 (Store), :458-488 (Buying), Recipes
-- Store.lua:20-100, :374-395 (the rules key: the right one; the game's facts read as Daylight UI's
-- ns.Ruleset.Key() reads them, so the two agree), Gear Market.lua:120-160 (Module, Dui, house key
-- from Daylight UI), :1258-1349 (Mogul owning, SCANNERS, Others), Check.lua:333-347 (Buying).
-- Gear without Daylight UI keyed houses by realm number and faction (Market.lua:165-176): its saved
-- houses need a move to this key (README, phase B).
--
-- Shared (MINOR 2): one global, _G.GloweyAH; the copy with the highest MINOR provides the code
-- (lib.impl), called at the time of each call. Nothing is read at load.
-- MINOR 2: the note above on Daylight UI's published prices (DaylightUI.AuctionPrices); the code is
-- MINOR 1's.
-- luacheck: read globals C_AddOns UnitGUID IsLoggedIn GetRealmName C_GameRules Enum StaticPopup_Visible

local ADDON, ns = ...
local MINOR = 2

local lib = _G.GloweyAH
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyAH = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	local I = {}

	local function Secret(v)
		local f = rawget(_G, "issecretvalue")
		return f ~= nil and f(v) and true or false
	end

	-- ---------------------------------------------------------------------------------------------
	-- Who uses the Auction House
	-- ---------------------------------------------------------------------------------------------
	function I.Claims()
		local c = rawget(_G, "GloweyAHBusy")
		if type(c) ~= "table" or type(c.owners) ~= "table" then
			c = { owners = {}, set = false }
			rawset(_G, "GloweyAHBusy", c)
		end
		return c
	end

	local function AHDB()
		local A = rawget(_G, "AuctionDB")
		if type(A) ~= "table" or type(A.LastPrice) ~= "function" then return nil end
		return A
	end

	function I.Claim(owner, on)
		if owner == nil then return end
		local c = I.Claims()
		c.owners[owner] = on and true or nil
		local A = AHDB()
		if not A then return end
		if next(c.owners) ~= nil then
			if not A.ahBusy then
				A.ahBusy = true
				c.set = true
			end
		elseif c.set then
			c.set = false
			if A.ahBusy == true then A.ahBusy = nil end
		end
	end

	function I.Busy(except)
		local c = I.Claims()
		for owner in pairs(c.owners) do
			if owner ~= except then return true end
		end
		local A = AHDB()
		return (A and A.ahBusy and not c.set) and true or false
	end

	-- ---------------------------------------------------------------------------------------------
	-- Daylight UI's Auction House
	-- ---------------------------------------------------------------------------------------------
	local function D() local d = rawget(_G, "DaylightUI") return type(d) == "table" and d or nil end

	-- The module's record ({ enabled, ns }), kept once found; nil before (it may load later).
	local function Record()
		local d = D()
		if not d then return nil end
		if S.module and S.moduleOf == d then return S.module end
		if type(d.GetModule) ~= "function" then return nil end
		local ok, mod = pcall(d.GetModule, d, "AuctionHouse")
		if not ok or type(mod) ~= "table" then return nil end
		S.module, S.moduleOf = mod, d
		return mod
	end

	function I.Module()
		local mod = Record()
		if not mod or mod.enabled ~= true or type(mod.ns) ~= "table" then return nil end
		return mod.ns
	end

	function I.Dui()
		local d = D()
		if not d or d.ahMogul == true then return nil end
		local m = I.Module()
		if not m then return nil end
		local A = d.API
		if type(A) ~= "table" or type(A.GetSetting) ~= "function" then return nil end
		local ok, on = pcall(A.GetSetting, "AuctionHouse", "enabled")
		if not ok or on ~= true then return nil end
		return m
	end

	function I.Store()
		local d = D()
		if not d or d.ahMogul == true then return nil end
		local m = I.Module()
		if not m or type(m.Store) ~= "table" or type(m.Ruleset) ~= "table" then return nil end
		if type(m.Store.Min) ~= "function" or type(m.Store.SeenAt) ~= "function" or type(m.Ruleset.Key) ~= "function" then
			return nil
		end
		local ok, key = pcall(m.Ruleset.Key)
		if not ok or type(key) ~= "string" or key == "" then return nil end
		return m.Store, key
	end

	-- Daylight UI's ruleset key, nil when its module doesn't answer.
	local function DuiKey()
		local m = I.Module()
		local R = m and m.Ruleset
		if type(R) ~= "table" or type(R.Key) ~= "function" then return nil end
		local ok, key = pcall(R.Key)
		if ok and type(key) == "string" and key ~= "" then return key end
		return nil
	end
	I.DuiKey = DuiKey

	-- ---------------------------------------------------------------------------------------------
	-- Which Auction House: the rules key (Recipes Store.lua:20-100). Forever has no realms to trade
	-- on: each set of rules (PvE, PvP, RP, RPvP, Hardcore) is one server in a region, its numbered
	-- realms sharing one Auction House that both factions use; and since 2026-11-20 the game gives
	-- no realm name here. "<Region>-<Rules>": the region from GetCurrentRegion(), the rules from
	-- C_GameRules.IsGameRuleActive (HardcoreRuleset, PvPRuleset, RPRuleset), asked only where the
	-- game runs without trading realms (RegionalUniqueNamesEnabled()). A client with trading realms:
	-- "<Region>-<Realm Name>".
	-- ---------------------------------------------------------------------------------------------
	local REGIONS = { [1] = "US", [2] = "KR", [3] = "EU", [4] = "TW", [5] = "CN" }
	I.REGIONS = REGIONS

	function I.Region()
		local get = rawget(_G, "GetCurrentRegion")
		if type(get) ~= "function" then return nil end
		local ok, n = pcall(get)
		if not ok or Secret(n) then return nil end
		return REGIONS[n]
	end

	local function NoRealms()
		local enabled = rawget(_G, "RegionalUniqueNamesEnabled")
		if type(enabled) ~= "function" then return false end
		local ok, on = pcall(enabled)
		return ok and on == true
	end

	local function GameRules()
		if not NoRealms() then return nil end
		local rules = type(Enum) == "table" and Enum.GameRule
		local G = C_GameRules
		if not (type(G) == "table" and type(G.IsGameRuleActive) == "function" and type(rules) == "table") then return nil end
		if rules.PvPRuleset == nil or rules.RPRuleset == nil then return nil end
		local function on(rule)
			if rule == nil then return false end
			local ok, active = pcall(G.IsGameRuleActive, rule)
			return ok and active == true
		end
		if on(rules.HardcoreRuleset) then return "Hardcore" end
		local pvp, rp = on(rules.PvPRuleset), on(rules.RPRuleset)
		if pvp and rp then return "RPvP" end
		if pvp then return "PvP" end
		if rp then return "RP" end
		return "PvE"
	end

	function I.Rules()
		local region = I.Region()
		if not region then return nil end
		local kind = GameRules()
		if kind then return region .. "-" .. kind end
		if NoRealms() then return nil end
		local ok, realm = pcall(GetRealmName)
		if ok and not Secret(realm) and type(realm) == "string" and realm ~= "" then return region .. "-" .. realm end
		return nil
	end

	function I.HouseKey(fallback)
		local key = DuiKey() or I.Rules()
		if key then return key end
		if type(fallback) == "string" and fallback ~= "" then return fallback end
		return nil
	end

	-- ---------------------------------------------------------------------------------------------
	-- Buying, Mogul, the other scanners
	-- ---------------------------------------------------------------------------------------------
	function I.Buying()
		local d = D()
		local m = (d and d.ahMogul ~= true) and I.Module() or nil
		if m and type(m.Buy) == "table" and type(m.Buy.Pending) == "function" then
			local ok, kind = pcall(m.Buy.Pending)
			if ok and kind ~= nil then return true end
		end
		local f = rawget(_G, "AuctionHouseFrame")
		local dialog = type(f) == "table" and f.BuyDialog
		if type(dialog) == "table" and type(dialog.IsShown) == "function" then
			local ok, shown = pcall(dialog.IsShown, dialog)
			if ok and shown == true then return true end
		end
		if type(StaticPopup_Visible) == "function" then
			local ok, shown = pcall(StaticPopup_Visible, "BUYOUT_AUCTION")
			if ok and shown then return true end
		end
		return false
	end

	function I.Mogul()
		local M = rawget(_G, "DaylightMogul")
		local prices = type(M) == "table" and type(M.API) == "table" and type(M.API.Price) == "function"
		local d = D()
		return prices and true or false, (d and d.ahMogul == true) and true or false
	end

	-- Auctionator fills the whole-house list only with its "replicate scan" option on (off by
	-- default; Source/Config/Main.lua:12, :89); a version it can't be asked of counts.
	local function AuctionatorReplicates()
		local A = rawget(_G, "Auctionator")
		local C = type(A) == "table" and A.Config or nil
		if type(C) ~= "table" or type(C.Get) ~= "function" or type(C.Options) ~= "table" or C.Options.REPLICATE_SCAN == nil then
			return true
		end
		local ok, on = pcall(C.Get, C.Options.REPLICATE_SCAN)
		if not ok then return true end
		return on == true
	end

	-- (Gear Market.lua:1263-1280 says where each one asks for the list. Not here: TradeSkillMaster,
	-- whose prices come from its desktop app, and Oribos Exchange, which ships its data.)
	I.SCANNERS = {
		{ "DaylightMogul", "Daylight Mogul" },
		{ "Auctionator", "Auctionator", AuctionatorReplicates },
		{ "AuctionLite", "AuctionLite" },
		{ "AuctionMaster", "AuctionMaster" },
		{ "AuctionDB", "Auction House DataBase" },
		{ "Auc-Advanced", "Auctioneer" },
		{ "ForeverForge_Auction", "ForeverForge Auction" },
	}

	-- Running = loaded, or a load-on-demand one ticked for this character (asked by GUID, as the
	-- game's own addon list asks).
	local function Running(A, name)
		if type(A.IsAddOnLoaded) == "function" then
			local ok, loaded = pcall(A.IsAddOnLoaded, name)
			if ok and loaded then return true end
		end
		if type(A.IsAddOnLoadOnDemand) ~= "function" or type(A.GetAddOnEnableState) ~= "function" then return false end
		local okD, lod = pcall(A.IsAddOnLoadOnDemand, name)
		if not (okD and lod) then return false end
		local okG, guid = pcall(UnitGUID, "player")
		if not okG or Secret(guid) then guid = nil end
		local okS, state = pcall(A.GetAddOnEnableState, name, guid)
		return okS and type(state) == "number" and state > 0
	end

	-- Read once logged in (an addon switched on or off counts from the next reload; again reads
	-- anew), on each ask before; an option that decides whether it fills the list is read each time.
	function I.Scanners(again)
		local list = S.scanners
		if not list or again then
			list = {}
			local A = C_AddOns
			if type(A) == "table" and type(A.DoesAddOnExist) == "function" then
				for _, sc in ipairs(lib.impl.SCANNERS) do
					local okE, exists = pcall(A.DoesAddOnExist, sc[1])
					if okE and exists and Running(A, sc[1]) then list[#list + 1] = sc end
				end
			end
			local okL, inGame = pcall(IsLoggedIn)
			S.scanners = (okL and inGame) and list or nil
		end
		local names = {}
		for _, sc in ipairs(list) do
			if not sc[3] or sc[3]() then names[#names + 1] = sc[2] end
		end
		return names
	end

	return I
end)()
end

-- ns.AH for every plugin: each name read from the newest impl at the time of the call.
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
ns.AH = lib.api
