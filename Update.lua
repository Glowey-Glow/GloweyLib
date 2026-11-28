-- Update.lua: part of GloweyLib, embedded in each of Glowey's plugins (Libs\GloweyLib).
-- A newer version out? Each copy of a plugin tells the others in your guild and your group which
-- version it is (an addon message, never seen in chat), at login and when you join a group.
-- Hearing a newer one, it says so once a session in chat; hearing an older one, it answers with its
-- own a moment later, so the news gets round. "Tell Me When a Newer Version Is Out" (on the
-- plugin's first options page: ns.UpdateGroup()) turns it off: then nothing is sent or heard. The
-- switch is the plugin's own saved variables, <Addon>DB.updateCheck (false = off).
-- A copy run from its source folder (its version still "@project-version@") stays quiet.
--
-- Each plugin keeps its own addon message prefix (16 characters at most), the one its older
-- releases used, so every release still hears every other: "## X-Glowey-Prefix: <prefix>" in its
-- .toc, else ns.UpdatePrefix set before this file loads, else the list below (I.PREFIXES), else the
-- addon's name cut to 16 characters.
--
-- Shared (MINOR 1): one frame and one CHAT_MSG_ADDON listener for every plugin that embeds this
-- file (a message is looked up by its prefix), one timer after login that sends each plugin's
-- version, one group and end-of-fight watch. Each plugin is a record in
-- _G.GloweyUpdate.state.addons; the copy with the highest MINOR provides the code (lib.impl),
-- called at the time of each event. Older plugin releases carry their own unshared copy, with their
-- own frame and their own prefix: they and this go on side by side, as before.
-- luacheck: read globals C_AddOns C_ChatInfo LE_PARTY_CATEGORY_INSTANCE LE_PARTY_CATEGORY_HOME
-- luacheck: read globals IsInRaid IsInGroup IsInGuild InCombatLockdown GetTime C_Timer CreateFrame

local ADDON, ns = ...
local MINOR = 1

local lib = _G.GloweyUpdate
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyUpdate = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.addons = S.addons or {}          -- [addon] = { addon, ns, prefix, mine, db, sentAt, waiting, told }
	S.order = S.order or {}            -- the records in load order
	S.byPrefix = S.byPrefix or {}      -- [prefix] = record
	local I = {}

	-- The prefixes the plugins' own copies of this file used before (each kept for good).
	I.PREFIXES = {
		DaylightAddonSkins = "DaylightSkins",
		DaylightEssentials = "DaylightEssent",
		DaylightFishing = "DaylightFish",
		DaylightRecipes = "DaylightRecipe",
		GloweyGear = "GloweyGear",
	}
	I.TOC_FIELD = "X-Glowey-Prefix"

	local function Meta(addon, field)
		local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
		if type(get) ~= "function" then return nil end
		local ok, v = pcall(get, addon, field)
		if ok and type(v) == "string" and v ~= "" then return v end
	end

	local function Words(pns)
		local L = type(pns) == "table" and pns.L
		if type(L) == "table" then return L end
		return setmetatable({}, { __index = function(_, k) return k end })
	end

	-- "1.6.11" (a release's "v1.6.11" too) as { 1, 6, 11 }; nil for anything else.
	local function Parts(v)
		if type(v) ~= "string" then return nil end
		local a, b, c = v:match("^v?(%d+)%.(%d+)%.(%d+)$")
		if a then return { tonumber(a), tonumber(b), tonumber(c) } end
	end
	I.Parts = Parts

	local function Newer(a, b)
		local x, y = Parts(a), Parts(b)
		if not x or not y then return false end
		for i = 1, 3 do
			if x[i] ~= y[i] then return x[i] > y[i] end
		end
		return false
	end
	I.Newer = Newer

	-- Whether the plugin's switch is on (its own saved variables: absent = on).
	function I.On(addon)
		local db = _G[addon .. "DB"]
		return not (type(db) == "table" and db.updateCheck == false)
	end

	-- The switch, for the plugin's first options page (its own saved variables: no default needed).
	function I.Group(addon, pns)
		local L = Words(pns)
		return { label = L["Updates"], items = {
			{ type = "toggle", label = L["Tell Me When a Newer Version Is Out"],
			  desc = L["Your copy tells others in your guild and group which version it is, and you hear about a newer one (once a session). Off: nothing is sent or heard."],
			  get = function() return I.On(addon) end,
			  set = function(v)
				local name = addon .. "DB"
				local db = _G[name]
				if type(db) ~= "table" then
					db = {}
					_G[name] = db
				end
				db.updateCheck = v and nil or false
			  end },
		} }
	end

	-- The plugin's prefix: its .toc's, the one it set, the one it always had, or its name.
	function I.Prefix(addon, pns)
		local p = Meta(addon, I.TOC_FIELD)
		if not p and type(pns) == "table" and type(pns.UpdatePrefix) == "string" then p = pns.UpdatePrefix end
		p = p or I.PREFIXES[addon] or addon
		return p:sub(1, 16)
	end

	local function Say(rec, channel)
		if not channel or not I.On(rec.addon) then return end
		-- (Out of a fight only: addon messages can be held back there.)
		if InCombatLockdown() then
			rec.waiting[channel] = true
			return
		end
		local now = GetTime()
		if rec.sentAt[channel] and now - rec.sentAt[channel] < 60 then return end
		rec.sentAt[channel] = now
		local Chat = _G.C_ChatInfo
		pcall(Chat.SendAddonMessage, rec.prefix, "V\t" .. rec.mine, channel)
	end
	I.Say = Say

	-- The group's channel: a raid, a party, or the dungeon finder's group (its own chat).
	local function GroupChannel()
		local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
		if IsInRaid() then
			return (inst and IsInRaid(inst) and not IsInRaid(home)) and "INSTANCE_CHAT" or "RAID"
		end
		if IsInGroup() then
			return (inst and IsInGroup(inst) and not IsInGroup(home)) and "INSTANCE_CHAT" or "PARTY"
		end
	end
	I.GroupChannel = GroupChannel

	local ANSWER = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true }

	function I.Heard(prefix, text, channel)
		-- (Every addon's messages come here: the prefix first, so the rest are let go at once. A
		-- secret one can't be compared, so that's asked of it before.)
		local secret = _G.issecretvalue
		if secret and secret(prefix) then return end
		local rec = S.byPrefix[prefix]
		if not rec then return end
		if secret and (secret(text) or secret(channel)) then return end
		if type(text) ~= "string" or not I.On(rec.addon) then return end
		local v = text:match("^V\t(%d+%.%d+%.%d+)$")
		if not v then return end
		if Newer(v, rec.mine) then
			if not rec.told then
				rec.told = true
				local L = Words(rec.ns)
				local title = Meta(rec.addon, "Title") or rec.addon
				print(title .. ": " .. string.format(L["A newer version is out (%s): update through CurseForge or WowUp."], v))
			end
		elseif Newer(rec.mine, v) and ANSWER[channel] then
			-- (Theirs is older: ours back, a moment later, so not everyone answers at once.)
			C_Timer.After(1 + math.random() * 4, function() Say(rec, channel) end)
		end
	end

	local function Each(fn)
		for _, rec in ipairs(S.order) do pcall(fn, rec) end
	end

	function I.OnEvent(event, a, b, c)
		if event == "CHAT_MSG_ADDON" then
			pcall(I.Heard, a, b, c)
		elseif event == "PLAYER_LOGIN" then
			C_Timer.After(15, function()
				local guild = IsInGuild()
				local group = GroupChannel()
				Each(function(rec)
					if guild then Say(rec, "GUILD") end
					Say(rec, group)
				end)
			end)
		elseif event == "GROUP_ROSTER_UPDATE" then
			local now = GroupChannel() ~= nil
			if now and not S.grouped then
				C_Timer.After(3, function()
					local group = GroupChannel()
					Each(function(rec) Say(rec, group) end)
				end)
			end
			S.grouped = now
		elseif event == "PLAYER_REGEN_ENABLED" then
			Each(function(rec)
				for channel in pairs(rec.waiting) do
					rec.waiting[channel] = nil
					Say(rec, channel)
				end
			end)
		end
	end

	-- The one frame, made by the first plugin to register; its events go to the newest code.
	local function Listen()
		if S.frame then return end
		local f = CreateFrame("Frame")
		f:RegisterEvent("PLAYER_LOGIN")
		f:RegisterEvent("GROUP_ROSTER_UPDATE")
		f:RegisterEvent("PLAYER_REGEN_ENABLED")
		f:RegisterEvent("CHAT_MSG_ADDON")
		f:SetScript("OnEvent", function(_, event, a, b, c) lib.impl.OnEvent(event, a, b, c) end)
		S.frame = f
	end

	-- A plugin takes part (its copy of this file calls it as it loads). False for a dev copy, a
	-- client without addon messages, or a prefix another plugin already has.
	function I.Register(addon, pns)
		if type(addon) ~= "string" then return false end
		if S.addons[addon] then return true end
		local mine = Meta(addon, "Version")
		if not Parts(mine) then return false end
		mine = mine:gsub("^v", "")
		local Chat = _G.C_ChatInfo
		if not (Chat and Chat.SendAddonMessage and Chat.RegisterAddonMessagePrefix) then return false end
		local prefix = I.Prefix(addon, pns)
		if S.byPrefix[prefix] then return false end
		pcall(Chat.RegisterAddonMessagePrefix, prefix)
		local rec = { addon = addon, ns = pns, prefix = prefix, mine = mine, sentAt = {}, waiting = {}, told = false }
		S.addons[addon] = rec
		S.byPrefix[prefix] = rec
		S.order[#S.order + 1] = rec
		Listen()
		return true
	end

	return I
end)()
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder registers nothing.)
if ADDON == "GloweyLib" then return end

-- This plugin's side: its switch for the options, and its place in the shared listener.
ns.UpdateGroup = function() return lib.impl.Group(ADDON, ns) end
lib.impl.Register(ADDON, ns)
