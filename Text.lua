-- Text.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). Small text helpers
-- the plugins each wrote for themselves, and who the player is:
--
--   ns.Text.CharCount(s)          letters in s (UTF-8: a letter is one to four bytes), not bytes
--   ns.Text.FirstChar(s)          the first letter (all its bytes), or ""
--   ns.Text.CutBytes(s, max)      s cut to at most max bytes, at the end of a whole letter
--   ns.Text.Fold(s)               s in small letters beyond A to Z too (Latin-1, Latin Extended-A,
--                                 Cyrillic), to compare names whatever their capitals; a non-string
--                                 comes back as it was
--   ns.Text.UpperFirst(s)         s with its first letter a capital (the same letters)
--   ns.Text.Width(fs)             a font string's natural width (not cut to its box), or nil while
--                                 it can't be read (a text holding a secret value has a secret width)
--   ns.Text.Money(copper, signed) money text: Daylight UI's own coins (DaylightUI.MoneyString), else
--                                 the game's GetMoneyString(copper, true), else "1g 2s 3c". Below
--                                 zero: "-" and the amount when signed, else 0. A secret amount: "".
--   ns.Text.Guid()                the player's GUID, nil while the game doesn't say (or it's secret)
--   ns.Text.CharKey(records, owners)  this character's key in a table kept by "Name-Realm" (below)
--
-- Based on: Essentials Core.lua:171-285 (TextWidth, CharCount, CutBytes, Fold, UpperFirst; its
-- FirstChar), Recipes Core.lua:221-248 (its Fold, the same letters by a table), Recipes Calc.lua:675
-- and Gear Window.lua:855-866 (Money; Recipes showed a loss as 0), Addon Skins Status.lua:250 and
-- Recipes Shop.lua:1040 (Width), Gear Game.lua:434-442 (Guid), Essentials Halo.lua:190-262 and
-- Fishing Core.lua:2565-2640 (CharKey, the same code in both).
--
-- Shared (MINOR 1): one global, _G.GloweyText; the copy with the highest MINOR provides the code
-- (lib.impl), and ns.Text's every call goes to it at the time of the call.
-- luacheck: read globals UnitGUID UnitName GetRealmName UNKNOWNOBJECT GetMoneyString C_CurrencyInfo
-- luacheck: read globals GetCoinTextureString

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweyText
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyText = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local I = {}

	local function Secret(v)
		local f = rawget(_G, "issecretvalue")
		return f ~= nil and f(v) and true or false
	end
	I.Secret = Secret

	-- ---------------------------------------------------------------------------------------------
	-- Letters (UTF-8): names and spells in other languages take two to four bytes a letter, so text
	-- is cut and counted by whole letters (half a letter shows as a box, or breaks a macro).
	-- ---------------------------------------------------------------------------------------------
	local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

	function I.FirstChar(s)
		return type(s) == "string" and s:match("^" .. CHAR) or ""
	end

	function I.CharCount(s)
		if type(s) ~= "string" then return 0 end
		local _, n = s:gsub(CHAR, "")
		return n
	end

	function I.CutBytes(s, maxBytes)
		if type(s) ~= "string" or type(maxBytes) ~= "number" or #s <= maxBytes then return s end
		local out = 0
		for ch in s:gmatch(CHAR) do
			if out + #ch > maxBytes then break end
			out = out + #ch
		end
		return s:sub(1, out)
	end

	-- Capital and small letters beyond A to Z: Latin-1 (À to Þ), Latin Extended-A (Ā to ž) and
	-- Cyrillic (Ѐ to Я), all two bytes in UTF-8. string.lower and string.upper only know A to Z.
	local function LowerCode(c)
		if c >= 0xC0 and c <= 0xDE and c ~= 0xD7 then return c + 0x20 end
		if c >= 0x100 and c <= 0x17F then
			if c == 0x130 or c == 0x131 or c == 0x138 or c == 0x149 or c == 0x17F then return c end
			if c == 0x178 then return 0xFF end
			-- (Ĺ to ň and Ź to ž put the capital on the odd number; the rest on the even one.)
			if (c >= 0x139 and c <= 0x148) or (c >= 0x179 and c <= 0x17E) then
				return c % 2 == 1 and c + 1 or c
			end
			return c % 2 == 0 and c + 1 or c
		end
		if c >= 0x410 and c <= 0x42F then return c + 0x20 end
		if c >= 0x400 and c <= 0x40F then return c + 0x50 end
		return c
	end

	local function UpperCode(c)
		if c >= 0xE0 and c <= 0xFE and c ~= 0xF7 then return c - 0x20 end
		if c == 0xFF then return 0x178 end
		if c >= 0x100 and c <= 0x17F then
			if c == 0x130 or c == 0x131 or c == 0x138 or c == 0x149 or c == 0x17F then return c end
			if (c >= 0x139 and c <= 0x148) or (c >= 0x179 and c <= 0x17E) then
				return c % 2 == 0 and c - 1 or c
			end
			return c % 2 == 1 and c - 1 or c
		end
		if c >= 0x430 and c <= 0x44F then return c - 0x20 end
		if c >= 0x450 and c <= 0x45F then return c - 0x50 end
		return c
	end

	local function Recase(ch, fn)
		local a, b = ch:byte(1, 2)
		local c = fn((a - 0xC0) * 64 + (b - 0x80))
		return string.char(0xC0 + math.floor(c / 64), 0x80 + c % 64)
	end
	local function LowerChar(ch) return Recase(ch, LowerCode) end

	function I.Fold(s)
		if type(s) ~= "string" then return s end
		-- (A to Z by their bytes: string.lower over the whole text would follow the C locale, which
		-- can change the lead bytes of other letters.)
		s = s:gsub("[A-Z]", string.lower)
		-- (Only text with a two-byte letter is gone over again.)
		if s:find("[\194-\223]") then s = (s:gsub("[\194-\223][\128-\191]", LowerChar)) end
		return s
	end

	function I.UpperFirst(s)
		if type(s) ~= "string" then return s end
		local first = I.FirstChar(s)
		local rest = s:sub(#first + 1)
		if #first == 1 then
			first = string.upper(first)
		elseif #first == 2 and first:byte(1) <= 223 then
			first = Recase(first, UpperCode)
		end
		return first .. rest
	end

	-- ---------------------------------------------------------------------------------------------
	-- Widths and money
	-- ---------------------------------------------------------------------------------------------
	function I.Width(fs)
		if type(fs) ~= "table" then return nil end
		for _, name in ipairs({ "GetUnboundedStringWidth", "GetStringWidth" }) do
			local fn = fs[name]
			if type(fn) == "function" then
				local ok, w = pcall(fn, fs)
				if ok and not Secret(w) and type(w) == "number" then return w end
			end
		end
		return nil
	end

	local function Coins(copper)
		local D = rawget(_G, "DaylightUI")
		if type(D) == "table" and type(D.MoneyString) == "function" then
			local ok, text = pcall(D.MoneyString, copper)
			if ok and type(text) == "string" and text ~= "" then return text end
		end
		if type(GetMoneyString) == "function" then
			local ok, text = pcall(GetMoneyString, copper, true)
			if ok and type(text) == "string" and text ~= "" then return text end
		end
		local coin = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
		if type(coin) == "function" then
			local ok, text = pcall(coin, copper)
			if ok and type(text) == "string" and text ~= "" then return text end
		end
		local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
		if g > 0 then return ("%dg %ds %dc"):format(g, s, c) end
		if s > 0 then return ("%ds %dc"):format(s, c) end
		return ("%dc"):format(c)
	end

	function I.Money(copper, signed)
		if Secret(copper) then return "" end
		copper = tonumber(copper) or 0
		copper = copper >= 0 and math.floor(copper + 0.5) or -math.floor(-copper + 0.5)
		if copper < 0 then
			if signed then return "-" .. Coins(-copper) end
			copper = 0
		end
		return Coins(copper)
	end

	-- ---------------------------------------------------------------------------------------------
	-- Who: this character
	-- ---------------------------------------------------------------------------------------------
	local function Plain(fn, ...)
		if type(fn) ~= "function" then return nil end
		local ok, v = pcall(fn, ...)
		if not ok or Secret(v) or type(v) ~= "string" or v == "" then return nil end
		return v
	end

	function I.Guid() return Plain(UnitGUID, "player") end

	-- This character's record in a table kept by "Name-Realm". On 2026-11-20 the game stopped giving
	-- realm names on this client (GetRealmName() is ""; Daylight UI 2.1.2 DB.lua:226-238), so every
	-- character's key turned into "Name-" and what it had saved looked gone. So:
	--   1. The key this character was given before (owners: GUID -> key) is its key: the GUID stays
	--      the same whatever the game says the realm is.
	--   2. Else the key the game gives now, "Name-Realm" or "Name-"; a key another character holds
	--      (two characters share a first name) is left to it, and this one is kept by its GUID.
	--   3. A record that is new or empty, with no realm name to go by, takes a copy of what the
	--      character had before: the "Name-Realm" record Daylight UI finds for it (DB.ShortKey), else
	--      the only "Name-<realm>" record no other character holds, else the record it shared until
	--      now. Two to choose from: none is taken.
	-- Nothing is deleted and no record is written over. nil while the game doesn't know the
	-- character yet (the caller then waits, or uses nothing).
	-- (One change from the plugins' copies: a "Name-<realm>" record another character's GUID holds
	-- is not a candidate in step 3; theirs looked owners[key] up, which never matched.)
	local function EmptyRecord(t)
		for _, v in pairs(t) do
			if type(v) ~= "table" or not EmptyRecord(v) then return false end
		end
		return true
	end

	local function CopyRecord(v)
		if type(v) ~= "table" then return v end
		local out = {}
		for k, x in pairs(v) do out[k] = CopyRecord(x) end
		return out
	end

	function I.CharKey(records, owners)
		if type(records) ~= "table" or type(owners) ~= "table" then return nil end
		local guid, name = I.Guid(), Plain(UnitName, "player")
		if not guid or not name or name == (UNKNOWNOBJECT or "Unknown") then return nil end
		local kept = owners[guid]
		if type(kept) == "string" and type(records[kept]) == "table" then return kept end
		local realm = Plain(GetRealmName) or ""
		local bare = name .. "-"
		local key = bare .. realm
		local taken = {}
		for g, k in pairs(owners) do
			if g ~= guid then taken[k] = true end
		end
		local shared
		if taken[key] then key, shared = guid, key end
		if type(records[key]) ~= "table" then records[key] = {} end
		owners[guid] = key
		if realm ~= "" or not EmptyRecord(records[key]) then return key end
		-- (What it had before.)
		local old
		local D = rawget(_G, "DaylightUI")
		local short = type(D) == "table" and type(D.DB) == "table" and D.DB.ShortKey
		if type(short) == "function" then
			local ok, k = pcall(short)
			if ok and type(k) == "string" and #k > #bare and k:sub(1, #bare) == bare and type(records[k]) == "table" then old = k end
		end
		if not old then
			local n = 0
			for k, v in pairs(records) do
				if type(k) == "string" and type(v) == "table" and #k > #bare and k:sub(1, #bare) == bare
					and not taken[k] and k ~= key then
					n = n + 1
					old = k
				end
			end
			if n ~= 1 then old = nil end
		end
		old = old or shared
		if old and old ~= key and type(records[old]) == "table" then
			for k, v in pairs(records[old]) do records[key][k] = CopyRecord(v) end
		end
		return key
	end

	return I
end)()
end

-- ns.Text for every plugin: each name read from the newest impl at the time of the call.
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
ns.Text = lib.api
