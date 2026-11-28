-- TipFallback.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib).
-- Tooltip lines without Daylight UI's tooltips.
--
-- Our item tooltip lines are handed to Daylight UI (me.AddTooltipLines), which draws them in its
-- own look. It runs them only while its Tooltip module draws the tooltips: with that module
-- switched off, or another addon styling the tooltips in its place, nothing a plugin adds is
-- run (DaylightUI\API.md, Tooltips: "Nothing runs while another addon styles the tooltips
-- instead"; API.TooltipStyle() is nil then, API.lua:823-828). The lines were simply gone.
--
-- This is the way in for those cases: the same function, given the same pieces to call
-- (lines.Row, lines.Text...), written as plain lines into the game's own tooltip, where the
-- game's look or whichever addon styles it shows them. It stands down the moment Daylight UI
-- draws the tooltips again (asked for each tooltip, so no /reload), and so a line never shows twice.
--
--   ns.TipFallback(fn)     fn(lines, data) as for me.AddTooltipLines("item", fn);
--                          data = { link, itemID, style = "simple" }
--                          (not there while the plugin is off: ns.off, or not ns.ok)
--
-- How it gets there: the game's own call after an item tooltip is filled
-- (TooltipDataProcessor.AddTooltipPostCall, Blizzard_SharedXMLGame\Tooltip\TooltipDataHandler.lua:199),
-- the one Daylight UI's own Simple look uses (DaylightUI_Tooltip\Tooltip.lua). The item's link is
-- read as the game's own helper reads it (TooltipUtil.lua:9-23: the data's guid, else its
-- hyperlink). In a fight the game may keep a tooltip's values secret: a secret value is never
-- read or compared, the item is then simply not known and nothing is added.
--
-- Shared (MINOR 1): one post-call on the game's item tooltips for every plugin that embeds this
-- file, running every function registered (_G.GloweyTipFallback.state.fns, each with its plugin's
-- ns, so "Daylight UI draws the tooltips" and the accent color are asked of that plugin's ns.API).
-- The copy with the highest MINOR provides the code (lib.impl), called for each tooltip. Older
-- plugin releases carry their own unshared copy with its own post-call; both check a line is not
-- there yet before writing it, so a line still never shows twice.
-- luacheck: read globals geterrorhandler

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweyTipFallback
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyTipFallback = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.fns = S.fns or {}                -- { { fn = fn, ns = ns }, ... } in the order they came
	S.regions = S.regions or {}        -- [tooltip name] = { TextLeft = {}, TextRight = {} }
	local I = {}

	local secret = _G.issecretvalue
	local function plain(v)
		if secret and secret(v) then return nil end
		return v
	end

	-- Whether Daylight UI draws the tooltips now (then it runs a plugin's lines itself). A Daylight
	-- UI too old to say (before API 1.12) is left to it.
	local function DuiDraws(pns)
		local API = type(pns) == "table" and pns.API
		if type(API) ~= "table" or type(API.TooltipStyle) ~= "function" then return true end
		local ok, style = pcall(API.TooltipStyle)
		return not ok or style ~= nil
	end

	local LABEL, VALUE = { 1, 0.82, 0 }, { 1, 1, 1 }   -- the game's own gold for a label, white for its value
	local function rgb(c, fallback)
		if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number" then
			return c[1], c[2], c[3]
		end
		return fallback[1], fallback[2], fallback[3]
	end

	local adding, added, current   -- the tooltip the pieces write to, and whose function runs

	local function accent()
		local API = type(current) == "table" and current.API
		if type(API) == "table" and type(API.Accent) == "function" then
			local ok, r, g, b = pcall(API.Accent)
			if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
		end
		return LABEL[1], LABEL[2], LABEL[3]
	end
	local function str(v)
		v = plain(v)
		if v == nil then return nil end
		return tostring(v)
	end

	-- A tooltip's line font strings, looked up by name once each (the game keeps them; a tooltip
	-- is filled again several times a second while it shows, so no names are built per hover).
	local regions = S.regions
	local function Region(name, side, i)
		local byName = regions[name]
		if not byName then
			byName = { TextLeft = {}, TextRight = {} }
			regions[name] = byName
		end
		local list = byName[side]
		local r = list[i]
		if r == nil then
			r = _G[name .. side .. i] or false
			if r then list[i] = r end
		end
		return r or nil
	end

	-- Whether the tooltip already has the line (an item tooltip fills several times a second).
	local function HasLine(tip, left, right)
		local name = type(tip.GetName) == "function" and tip:GetName() or nil
		local n = type(tip.NumLines) == "function" and plain(tip:NumLines()) or nil
		if type(name) ~= "string" or type(n) ~= "number" then return false end
		for i = 1, n do
			local l = Region(name, "TextLeft", i)
			local text = l and l.GetText and plain(l:GetText())
			if text == left then
				if right == nil then return true end
				local r = Region(name, "TextRight", i)
				local other = r and r.GetText and plain(r:GetText())
				if (other or "") == right then return true end
			end
		end
		return false
	end

	local function row(left, right, color)
		local tip = adding
		if not tip or type(left) ~= "string" then return end
		right = str(right) or ""
		if HasLine(tip, left, right) then return end
		local r, g, b = rgb(color, VALUE)
		tip:AddDoubleLine(left, right, LABEL[1], LABEL[2], LABEL[3], r, g, b)
		added = true
	end
	local function line(text, r, g, b)
		local tip = adding
		if not tip or type(text) ~= "string" or HasLine(tip, text) then return end
		tip:AddLine(text, r, g, b, true)
		added = true
	end

	-- The pieces, as Daylight UI's Simple look writes them (API.md's table of tooltip pieces).
	local LINES = {
		Line = row,
		Row = row,
		Text = function(text, color) line(text, rgb(color, VALUE)) end,
		Hint = function(text) line(text, accent()) end,
		Gap = function()
			if not adding then return end
			adding:AddLine(" ")
			added = true
		end,
		Bar = function(label, value, max, color)
			value, max = plain(value), plain(max)
			if type(label) ~= "string" or type(value) ~= "number" or type(max) ~= "number" then return end
			row(label, tostring(value) .. " / " .. tostring(max), color)
		end,
		Tag = function(text, color) line(text, rgb(color, { 0.75, 0.75, 0.75 })) end,
		Section = function(title) line(title, accent()) end,
		Tiles = function(list)
			if type(list) ~= "table" then return end
			local words = {}
			for _, t in ipairs(list) do
				local value, caption = type(t) == "table" and str(t[1]), type(t) == "table" and str(t[2])
				if value then words[#words + 1] = caption and (value .. " " .. caption) or value end
			end
			if #words > 0 then line(table.concat(words, " · "), VALUE[1], VALUE[2], VALUE[3]) end
		end,
	}

	-- The item a tooltip shows: its link and ID, each nil when it can't be read.
	local function ItemOf(tip, data)
		local link, id
		if type(data) == "table" then
			id = plain(data.id)
			local guid = plain(data.guid)
			local byGuid = _G.C_Item and _G.C_Item.GetItemLinkByGUID
			if type(guid) == "string" and type(byGuid) == "function" then
				local ok, got = pcall(byGuid, guid)
				if ok then link = plain(got) end
			end
			if type(link) ~= "string" then link = plain(data.hyperlink) end
		end
		if type(link) ~= "string" and type(tip.GetItem) == "function" then
			local ok, _, got = pcall(tip.GetItem, tip)
			if ok then link = plain(got) end
		end
		return type(link) == "string" and link ~= "" and link or nil, type(id) == "number" and id or nil
	end

	function I.OnItem(tip, data)
		local fns = S.fns
		if #fns == 0 then return end
		-- (Only the plugins whose Daylight UI doesn't draw the tooltips now.)
		local any = false
		for i = 1, #fns do
			if not DuiDraws(fns[i].ns) then
				any = true
				break
			end
		end
		if not any then return end
		if type(tip) ~= "table" or type(tip.AddDoubleLine) ~= "function" or type(tip.AddLine) ~= "function" then return end
		if type(tip.IsForbidden) == "function" and tip:IsForbidden() then return end
		local link, id = ItemOf(tip, data)
		local info = { link = link, itemID = id, style = "simple" }
		adding, added = tip, false
		for _, entry in ipairs(fns) do
			if not DuiDraws(entry.ns) then
				current = entry.ns
				local ok, err = pcall(entry.fn, LINES, info)
				if not ok then
					adding = nil
					geterrorhandler()(err)
					adding = tip
				end
			end
		end
		adding, current = nil, nil
		-- (A tooltip already up is fitted to its new lines; one still being filled is shown by the
		-- game right after, lines and all.)
		if added and type(tip.IsShown) == "function" and tip:IsShown() then tip:Show() end
	end

	-- After an error part way through a tooltip: nothing is being written any more.
	function I.Reset() adding, added, current = nil, false, nil end

	-- The one post-call, made when the first function is added; it calls the newest code.
	local function Hook()
		if S.hooked then return true end
		local TDP = _G.TooltipDataProcessor
		local kinds = _G.Enum and _G.Enum.TooltipDataType
		if type(TDP) ~= "table" or type(TDP.AddTooltipPostCall) ~= "function" or type(kinds) ~= "table" or kinds.Item == nil then
			return false
		end
		S.hooked = true
		TDP.AddTooltipPostCall(kinds.Item, function(tip, data)
			local impl = lib.impl
			local ok, err = pcall(impl.OnItem, tip, data)
			if not ok then
				-- (The state of the code that ran, which may be a newer copy's, not this one's.)
				if type(impl.Reset) == "function" then pcall(impl.Reset) end
				geterrorhandler()(err)
			end
		end)
		return true
	end

	-- True when the lines will be written (the game has the call); false leaves things as they were.
	function I.Add(fn, pns)
		if type(fn) ~= "function" or not Hook() then return false end
		S.fns[#S.fns + 1] = { fn = fn, ns = pns }
		return true
	end

	return I
end)()
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder registers nothing.)
if ADDON == "GloweyLib" then return end

-- This plugin's side (only while it is on, as before).
if ns.off or not ns.ok then return end
ns.TipFallback = function(fn) return lib.impl.Add(fn, ns) end
