-- Locale.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). The loader of a
-- plugin's own text in the player's language: ns.L, ns.LOCALE, ns.Plural, ns.GameText and
-- ns.GameTagged, made by one call from the plugin's Locales\Locales.lua:
--
--   local ADDON, ns = ...
--   ns.Locale.New(ADDON, ns, { ["Armor"] = "STAT_ARMOR", ... }, opts)
--
-- The English text is the key and the fallback: L["Size"] is "Size" on an English client, and on
-- any other whose file has no line for it; nothing is ever written to L on a miss. One file per
-- language sits next to Locales.lua and returns at once on any other language:
--   local _, ns = ...
--   if ns.LOCALE ~= "deDE" then return end
--   local L = ns.L
--   L["Size"] = "Größe"
-- Sentences are whole format strings, never glued from pieces; what is saved or typed stays English.
--
-- ns.LOCALE: Daylight UI's own pick while it runs (its Home > Language, on from its own
-- ADDON_LOADED, which comes before any addon loading after it: DaylightUI/Locales/Locales.lua:16-20,
-- Core.lua:984-992; its saved pick should it not be on yet), else the Language picked on the General
-- page of Glowey's Plugins window (Host.lua; kept in every Glowey addon's <Addon>Settings, the newest
-- counting, readable this early because the .toc loads the saved variables first:
-- LoadSavedVariablesFirst), else the game's. One of the seven there are files for; enGB reads enUS,
-- esMX esES. It is read as New runs (the plugin's Locales.lua loading), so this file works loaded
-- before Host.lua: Host's shared state is read only if another plugin's copy made it already.
--
-- GAME: keys whose English is word for word one of the game's global strings, in the same sense
-- ({ [key] = "GLOBAL_NAME" }): on a non-English client whose language our text is in, the game's
-- own translation stands in for ours (ours stays the fallback when the client lacks the global).
--
-- opts (all optional):
--   daylight = true    a line the plugin's language file lacks is looked up in Daylight UI's own
--                      translations (DaylightUI.L, read with rawget: only the lines it has), before
--                      the English key. (Addon Skins: the same phrase reads the same as in Daylight
--                      UI's options.)
--   gameText = "always"  ns.GameText(global, ours) takes the game's string on every client (Gear: slot
--                      and stat names); by default only on a non-English client.
--   plural = "format"  (default) ns.Plural(n, one, many, few) returns the form for n formatted with n
--                      (Essentials, Fishing, Gear);
--            "pick"    returns the form itself, not formatted (Addon Skins);
--            "key"     the forms are English keys: returns L[form]; Russian's few defaults to the
--                      line "<many>|few" when the file has one, else to many (Recipes).
-- Plural forms: Russian one / few (2-4, 22-24, ...; not 12-14) / many; French one for 0 and 1;
-- Korean and Chinese (zhCN; zhTW too in "pick" and "key" modes, as Addon Skins and Recipes had it)
-- a single form (many); every other language one for exactly 1. (In "format" mode a zhTW game, which
-- no plugin has a file for, reads English text by the English rule: Essentials, Fishing and Gear.)
-- In "format" mode Russian's few is a key ending in "#few" that only ruRU.lua carries (the caller
-- passes it: ns.Plural(n, L["%d name"], L["%d names"], L["%d names#few"])); without one, many.
--
-- Based on the five plugins' own Locales\Locales.lua (one engine copied five times): Essentials
-- (:22-169: GameTagged, the CLIENT_ENGLISH / ENGLISH split), Fishing (:21-116), Gear (:21-112:
-- GameText on every client), Recipes (:9-125: the "key" plurals, "|few"), Addon Skins (:13-104:
-- the fallback to DaylightUI.L).
--
-- Shared (MINOR 1): the code is installed once, by the copy with the highest MINOR
-- (_G.GloweyLocale.impl). Like Guide.lua, what New makes is the plugin's own (ns.L's metatable,
-- ns.Plural's rule, chosen once for the session), built by the impl current as the plugin's
-- Locales.lua runs; ns.Locale.New itself always goes to the newest impl loaded by then.
-- luacheck: read globals GetLocale C_Spell GetSpellInfo LOCALIZED_CLASS_NAMES_MALE

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweyLocale
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyLocale = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local I = {}

	I.FOLD = { enGB = "enUS", esMX = "esES" }
	I.HAVE = { enUS = true, deDE = true, esES = true, frFR = true, ruRU = true, koKR = true, zhCN = true }

	function I.Client()
		local ok, c = pcall(GetLocale)
		return (ok and type(c) == "string" and c ~= "") and c or "enUS"
	end

	-- The language picked for the plugins' text (not yet folded or checked), or nil.
	function I.Picked(addon)
		local D = rawget(_G, "DaylightUI")
		if type(D) == "table" and type(D.API) == "table" and D.API.major == 1 then
			local pick = D.LOCALE
			local db = rawget(_G, "DaylightUIDB")
			local saved = type(db) == "table" and db.language
			if type(saved) == "string" and saved ~= "auto" and pick == D.CLIENT_LOCALE then pick = saved end
			return pick
		end
		local best, at
		local own = type(addon) == "string" and rawget(_G, addon .. "Settings")
		if type(own) == "table" and type(own.general) == "table" then best, at = own.general.language, own.generalAt or 0 end
		local host = rawget(_G, "GloweyHost")
		local S = type(host) == "table" and host.state
		if type(S) == "table" and type(S.general) == "table" and (S.generalAt or -1) >= (at or -1) then best = S.general.language end
		return best
	end

	-- The language our text is in: the pick, else the client's (folded).
	function I.Locale(addon)
		local client = I.Client()
		local pick = I.Picked(addon)
		pick = type(pick) == "string" and (I.FOLD[pick] or pick) or nil
		if pick and I.HAVE[pick] then return pick end
		return I.FOLD[client] or client
	end

	-- The rule for a language: n (a whole number, not negative) -> "one" | "few" | "many".
	function I.Form(locale, mode)
		if locale == "ruRU" then
			return function(n)
				local ten, hundred = n % 10, n % 100
				if ten == 1 and hundred ~= 11 then return "one" end
				if ten >= 2 and ten <= 4 and (hundred < 12 or hundred > 14) then return "few" end
				return "many"
			end
		elseif locale == "frFR" then
			return function(n) return n <= 1 and "one" or "many" end
		elseif locale == "koKR" or locale == "zhCN" or (locale == "zhTW" and (mode == "pick" or mode == "key")) then
			return function() return "many" end
		end
		return function(n) return n == 1 and "one" or "many" end
	end

	function I.New(addon, pns, GAME, opts)
		if type(pns) ~= "table" then return nil end
		if type(GAME) ~= "table" then GAME = {} end
		opts = type(opts) == "table" and opts or {}
		local client = I.Client()
		local locale = I.Locale(addon)
		pns.LOCALE = locale
		-- CLIENT_ENGLISH: the game runs in English. ENGLISH: the game's words don't stand in for
		-- ours (an English game, or our text picked in another language than the game's).
		local CLIENT_ENGLISH = client:sub(1, 2) == "en"
		local ENGLISH = CLIENT_ENGLISH or locale ~= (I.FOLD[client] or client)

		local function Game(key)
			local global = not ENGLISH and GAME[key]
			local v = global and rawget(_G, global)
			if type(v) == "string" and v ~= "" then return v end
			return nil
		end

		local Daylight
		if opts.daylight then
			Daylight = function(key)
				local D = rawget(_G, "DaylightUI")
				local DL = type(D) == "table" and rawget(D, "L")
				if type(DL) ~= "table" then return nil end
				local v = rawget(DL, key)
				if type(v) == "string" then return v end
				return nil
			end
		end

		-- A language file's line for a key in GAME is kept only where the game has no text for it.
		local L = setmetatable({}, {
			__index = function(_, key)
				return Game(key) or (Daylight and Daylight(key)) or key
			end,
			__newindex = function(t, key, value) rawset(t, key, Game(key) or value) end,
		})
		pns.L = L

		local always = opts.gameText == "always"
		function pns.GameText(global, ours)
			if always or not CLIENT_ENGLISH then
				local v = type(global) == "string" and rawget(_G, global)
				if type(v) == "string" and v ~= "" then return v end
			end
			return ours
		end

		-- "Name (Class)" in the game's words on a non-English client: a spell's name (by its ID, or
		-- a word already translated) and a class's (by its token). Else ours (an English key of L).
		function pns.GameTagged(key, spellID, class)
			if CLIENT_ENGLISH then return L[key] end
			local name
			if type(spellID) == "string" then
				name = spellID
			elseif spellID and C_Spell and C_Spell.GetSpellName then
				local ok, n = pcall(C_Spell.GetSpellName, spellID)
				if ok then name = n end
			elseif spellID and GetSpellInfo then
				local ok, n = pcall(GetSpellInfo, spellID)
				if ok then name = n end
			end
			local names = LOCALIZED_CLASS_NAMES_MALE
			local who = class and type(names) == "table" and names[class]
			if type(name) ~= "string" or name == "" or type(who) ~= "string" or who == "" then return L[key] end
			return L["%s (%s)"]:format(name, who)
		end

		local mode = opts.plural
		local FORM = I.Form(locale, mode)
		if mode == "pick" then
			function pns.Plural(n, one, many, few)
				n = math.floor(math.abs(tonumber(n) or 0))
				local form = FORM(n)
				if form == "one" then return one or many end
				if form == "few" then return few or many end
				return many or one
			end
		elseif mode == "key" then
			function pns.Plural(n, one, many, few)
				n = math.floor(math.abs(tonumber(n) or 0))
				local form = FORM(n)
				if form == "one" then return L[one] end
				if form == "few" then
					local text = rawget(L, few or (tostring(many) .. "|few"))
					if text then return text end
				end
				return L[many]
			end
		else
			function pns.Plural(n, one, many, few)
				n = tonumber(n) or 0
				local form = FORM(math.floor(math.abs(n)))
				local text = form == "one" and one or (form == "few" and few) or many
				return text:format(n)
			end
		end
		return L
	end

	return I
end)()
end

-- ns.Locale for every plugin: each name read from the newest impl at the time of the call.
if not lib.api then
	lib.api = setmetatable({}, { __index = function(t, k)
		local v = lib.impl and lib.impl[k]
		if type(v) ~= "function" then return v end
		local fw = function(...) return lib.impl[k](...) end
		rawset(t, k, fw)
		return fw
	end })
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder binds nothing.)
if ADDON == "GloweyLib" then return end
ns.Locale = lib.api
