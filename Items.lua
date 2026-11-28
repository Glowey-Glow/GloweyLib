-- Items.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). Waiting for an
-- item's data, and reading it guarded:
--
--   ns.Items.Want(itemID, owner, fn[, noRequest])  -> true when the item's data is there already
--        (fn is not called), else false: the game is asked to load it (not with noRequest: for a
--        caller that asks at its own measured pace), and fn(itemID, success) runs once when
--        GET_ITEM_INFO_RECEIVED or ITEM_DATA_LOAD_RESULT says it came (success false: the game has
--        no such item, or the load failed; the wait is dropped either way). One wait per owner and
--        item: asking again replaces fn. owner is any key (a string, a frame). An item the game
--        says doesn't exist (C_Item.DoesItemExistByID false) is not waited for.
--   ns.Items.Wait(itemID, owner, fn)  -> true once waiting: fn(itemID, success) on the item's next
--        event, whatever the cache says now, and nothing asked of the game (the caller asks). For
--        an item the game holds but can't answer for yet (Gear's parked rows), or one whose load
--        the caller has asked for already.
--   ns.Items.Drop(owner[, itemID])    the owner's waits let go (all of them, or that item's)
--   ns.Items.Waiting(itemID[, owner]) -> whether anyone (or that owner) waits for it
--   ns.Items.Name(itemID, fallback)   -> the item's name in the game's language, or fallback while
--        the game doesn't have it yet (asked to load it then; nothing waits)
--   ns.Items.Info(itemID)             -> C_Item.GetItemInfo's answers (all of them), guarded: nothing
--        when it errors or hasn't the data
--
-- One frame for every plugin, and GET_ITEM_INFO_RECEIVED and ITEM_DATA_LOAD_RESULT registered on
-- it only while anything waits: at an Auction House that event comes by the tens of thousands (every item anybody's code
-- makes the game load; Gear Core.lua:418-425), so nobody hears it while nobody needs it, and an
-- item nobody waits for costs one table lookup. From Fishing's pattern (Core.lua:2462-2474,
-- events.Names: the event only while the trainer box waits for a name), replacing the always-on
-- listeners of Recipes (Core.lua:426 ns.Waiting, Shop.lua:2829-2838) and Gear (Core.lua:427,
-- Window.lua's parked rows, Market.lua's rows without a link).
--
-- Shared (MINOR 1): one global, _G.GloweyItems; the copy with the highest MINOR provides the code
-- (lib.impl), called at the time of each call and each event. The waits are lib.state.waits.
-- luacheck: read globals C_Item GetItemInfo CreateFrame geterrorhandler

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweyItems
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyItems = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.waits = S.waits or {}            -- [itemID] = { [owner] = fn }
	S.count = S.count or 0             -- how many item IDs have a wait
	local I = {}

	local function Secret(v)
		local f = rawget(_G, "issecretvalue")
		return f ~= nil and f(v) and true or false
	end

	local function ID(itemID)
		if Secret(itemID) then return nil end
		itemID = tonumber(itemID)
		if not itemID or itemID <= 0 or itemID ~= math.floor(itemID) then return nil end
		return itemID
	end

	local function Item() return type(C_Item) == "table" and C_Item or nil end

	-- Whether the game has the item's data now.
	function I.Cached(itemID)
		itemID = ID(itemID)
		if not itemID then return false end
		local C = Item()
		if C and type(C.IsItemDataCachedByID) == "function" then
			local ok, yes = pcall(C.IsItemDataCachedByID, itemID)
			if ok and not Secret(yes) then return yes == true end
		end
		local get = (C and C.GetItemInfo) or GetItemInfo
		if type(get) ~= "function" then return false end
		local ok, name = pcall(get, itemID)
		return ok and not Secret(name) and type(name) == "string" and name ~= ""
	end

	function I.Request(itemID)
		itemID = ID(itemID)
		local C = Item()
		if itemID and C and type(C.RequestLoadItemDataByID) == "function" then pcall(C.RequestLoadItemDataByID, itemID) end
	end

	-- DOC ItemDocumentation.lua: GET_ITEM_INFO_RECEIVED (itemID, success) and ITEM_DATA_LOAD_RESULT
	-- (itemID, success), the answer to RequestLoadItemDataByID.
	local EVENTS = { "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }
	I.EVENTS = EVENTS

	local function Listen(on)
		local f = S.frame
		if on and not f then
			f = CreateFrame("Frame")
			f:SetScript("OnEvent", function(_, event, a, b) lib.impl.OnEvent(event, a, b) end)
			S.frame = f
		end
		if not f then return end
		if on and not S.listening then
			S.listening = true
			for _, e in ipairs(EVENTS) do pcall(f.RegisterEvent, f, e) end
		elseif not on and S.listening then
			S.listening = false
			for _, e in ipairs(EVENTS) do pcall(f.UnregisterEvent, f, e) end
		end
	end
	I.Listen = Listen

	local function Recount()
		local n = 0
		for _ in pairs(S.waits) do n = n + 1 end
		S.count = n
		Listen(n > 0)
	end

	function I.Wait(itemID, owner, fn)
		itemID = ID(itemID)
		if not itemID or owner == nil or type(fn) ~= "function" then return false end
		local w = S.waits[itemID]
		if not w then
			w = {}
			S.waits[itemID] = w
			S.count = S.count + 1
		end
		w[owner] = fn
		Listen(true)
		return true
	end

	function I.Want(itemID, owner, fn, noRequest)
		itemID = ID(itemID)
		if not itemID or owner == nil then return false end
		if I.Cached(itemID) then return true end
		-- (An item the game says doesn't exist would never answer: nothing waits for it.)
		local C = Item()
		if C and type(C.DoesItemExistByID) == "function" then
			local ok, yes = pcall(C.DoesItemExistByID, itemID)
			if ok and yes == false then return false end
		end
		if type(fn) == "function" then I.Wait(itemID, owner, fn) end
		if not noRequest then I.Request(itemID) end
		return false
	end

	function I.Drop(owner, itemID)
		if owner == nil then return end
		if itemID ~= nil then
			itemID = ID(itemID)
			local w = itemID and S.waits[itemID]
			if w then
				w[owner] = nil
				if next(w) == nil then S.waits[itemID] = nil end
			end
		else
			for id, w in pairs(S.waits) do
				w[owner] = nil
				if next(w) == nil then S.waits[id] = nil end
			end
		end
		Recount()
	end

	function I.Waiting(itemID, owner)
		itemID = ID(itemID)
		local w = itemID and S.waits[itemID]
		if not w then return false end
		if owner ~= nil then return w[owner] ~= nil end
		return next(w) ~= nil
	end

	-- Either event ends the item's wait: the first to come (a load sends both) calls every fn once,
	-- with success false when it says the data isn't coming; the other finds nobody.
	function I.OnEvent(event, itemID, success)
		if event ~= "GET_ITEM_INFO_RECEIVED" and event ~= "ITEM_DATA_LOAD_RESULT" then return end
		-- (One lookup for an item nobody waits for: the rest of an Auction House's flood.)
		if Secret(itemID) then return end
		local w = S.waits[itemID]
		if not w then return end
		S.waits[itemID] = nil
		S.count = math.max(0, S.count - 1)
		-- (Let go first: an fn that waits again, for this item or another, is heard.)
		if S.count == 0 then Listen(false) end
		local ok = success ~= false and not Secret(success)
		for _, fn in pairs(w) do
			local done, err = pcall(fn, itemID, ok)
			if not done and geterrorhandler then geterrorhandler()(err) end
		end
	end

	function I.Info(itemID)
		if Secret(itemID) or itemID == nil then return end
		local C = Item()
		local get = (C and C.GetItemInfo) or GetItemInfo
		if type(get) ~= "function" then return end
		local r = { pcall(get, itemID) }
		if not r[1] or r[2] == nil or Secret(r[2]) then return end
		return unpack(r, 2, table.maxn(r))
	end

	function I.Name(itemID, fallback)
		local id = ID(itemID)
		if not id then return fallback end
		local C = Item()
		local name
		if C and type(C.GetItemNameByID) == "function" then
			local ok, n = pcall(C.GetItemNameByID, id)
			if ok and not Secret(n) then name = n end
		end
		if type(name) ~= "string" or name == "" then name = I.Info(id) end
		if type(name) == "string" and name ~= "" then return name end
		I.Request(id)
		return fallback
	end

	return I
end)()
end

-- ns.Items for every plugin: each name read from the newest impl at the time of the call.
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
ns.Items = lib.api
