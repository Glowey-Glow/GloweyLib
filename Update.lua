-- Update.lua: part of GloweyLib, embedded in each of Glowey's plugins (Libs\GloweyLib).
-- A newer version out? Each copy of a plugin tells the others in your guild and your group which
-- version it is (an addon message, never seen in chat), at login and when you join a group.
-- Hearing a newer one, it says so once a session in chat (MINOR 2: one gold line for all the
-- plugins with news heard within WAIT seconds, each named with its new version and yours, in the
-- library's own words: I.TEXT); hearing an older one, it answers with its
-- own a moment later, so the news gets round. MINOR 3: the line's words cut to the facts ("Newer
-- version: ..."). "Newer Version Alert" (on the plugin's first options page: ns.UpdateGroup(); MINOR
-- 5: its label and description are the library's own words, I.TEXT NEWER / NEWER_DESC, no longer
-- the plugins' locale lines "Tell Me When a Newer Version Is Out" and "Your copy tells...") turns it
-- off: then nothing is sent or heard. The switch is the plugin's own saved variables,
-- <Addon>DB.updateCheck (false = off), the key unchanged.
-- A copy run from its source folder (its version still "@project-version@") stays quiet.
-- MINOR 4: "Wait for Two Players" (the same group, default off: <Addon>DB.updateTwo == true = on)
-- names a newer version only once two different players have sent one at least that new: the
-- highest version two senders reach (each sender's highest kept, keyed by the name the message
-- came from without any "-Realm": the realm is "" on Forever). One player's test build or typo
-- alone is never told. Off: as before, one message is enough. Its words are the library's own
-- (I.TEXT TWO, TWO_DESC), like the chat line.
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
local MINOR = 5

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
	S.addons = S.addons or {}          -- [addon] = { addon, ns, prefix, mine, db, sentAt, waiting, told, newer, from }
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

	-- Whether "Wait for Two Players" is on (MINOR 4; absent = off).
	function I.Two(addon)
		local db = _G[addon .. "DB"]
		return type(db) == "table" and db.updateTwo == true
	end

	local function DB(addon)
		local name = addon .. "DB"
		local db = _G[name]
		if type(db) ~= "table" then
			db = {}
			_G[name] = db
		end
		return db
	end

	-- The switches, for the plugin's first options page (its own saved variables: no default needed).
	function I.Group(addon, pns)
		local L = Words(pns)
		return { label = L["Updates"], items = {
			{ type = "toggle", label = I.T("NEWER"), desc = I.T("NEWER_DESC"),
			  get = function() return I.On(addon) end,
			  -- (MINOR 5: on again clears the key; "v and nil or false" was always false, so the switch
			  -- once off could never be turned on.)
			  set = function(v)
				  if v then DB(addon).updateCheck = nil else DB(addon).updateCheck = false end
			  end },
			{ type = "toggle", label = I.T("TWO"), desc = I.T("TWO_DESC"),
			  get = function() return I.Two(addon) end,
			  set = function(v) DB(addon).updateTwo = v and true or nil end,
			  disabled = function() return not I.On(addon) end },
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

	-- -----------------------------------------------------------------------------------------
	-- One line for every plugin's news (MINOR 2): the first newer version heard starts one wait of
	-- WAIT seconds (a single C_Timer.After, never a ticker); what else is heard meanwhile joins it;
	-- then one gold line names each plugin, its new version and the one you have, in load order.
	-- The words are the library's own (no locale files), in the first plugin's language.
	-- -----------------------------------------------------------------------------------------
	I.WAIT = 8
	I.GOLD = "|cfff2b852"
	I.WHITE = "|cffffffff"
	I.TEXT = {
		enUS = { ONE = "Newer version: %s. Update in CurseForge or WowUp.",
			MANY = "Newer versions: %s. Update in CurseForge or WowUp.",
			EACH = "%s %s (you have %s)", SEP = ", ",
			TWO = "Wait for Two Players", TWO_DESC = "Tells of a newer version only once two different players have it.",
			NEWER = "Newer Version Alert", NEWER_DESC = "Shares the version with guild and group and names a newer one, once a session. Off: nothing is sent or heard." },
		deDE = { ONE = "Neuere Version: %s. Aktualisieren über CurseForge oder WowUp.",
			MANY = "Neuere Versionen: %s. Aktualisieren über CurseForge oder WowUp.",
			EACH = "%s %s (du hast %s)", SEP = ", ",
			TWO = "Auf zwei Spieler warten", TWO_DESC = "Meldet eine neuere Version erst, wenn zwei verschiedene Spieler sie haben.",
			NEWER = "Hinweis auf neuere Version", NEWER_DESC = "Teilt Gilde und Gruppe die Version mit und meldet eine neuere, einmal pro Sitzung. Aus: nichts wird gesendet oder empfangen." },
		esES = { ONE = "Versión más nueva: %s. Actualiza con CurseForge o WowUp.",
			MANY = "Versiones más nuevas: %s. Actualiza con CurseForge o WowUp.",
			EACH = "%s %s (tienes %s)", SEP = ", ",
			TWO = "Esperar a dos jugadores", TWO_DESC = "Avisa de una versión nueva solo cuando dos jugadores distintos la tienen.",
			NEWER = "Aviso de versión nueva", NEWER_DESC = "Comparte la versión con la hermandad y el grupo y avisa de una más nueva, una vez por sesión. Desactivado: no se envía ni se recibe nada." },
		frFR = { ONE = "Nouvelle version : %s. Mettez à jour via CurseForge ou WowUp.",
			MANY = "Nouvelles versions : %s. Mettez à jour via CurseForge ou WowUp.",
			EACH = "%s %s (vous avez %s)", SEP = ", ",
			TWO = "Attendre deux joueurs", TWO_DESC = "Signale une nouvelle version seulement quand deux joueurs différents l'ont.",
			NEWER = "Alerte de nouvelle version", NEWER_DESC = "Partage la version avec la guilde et le groupe et signale une version plus récente, une fois par session. Désactivé : rien n'est envoyé ni reçu." },
		koKR = { ONE = "새 버전: %s. CurseForge 또는 WowUp으로 업데이트하세요.",
			MANY = "새 버전들: %s. CurseForge 또는 WowUp으로 업데이트하세요.",
			EACH = "%s %s (현재 %s)", SEP = ", ",
			TWO = "플레이어 두 명 확인", TWO_DESC = "서로 다른 플레이어 두 명이 새 버전을 가졌을 때만 알립니다.",
			NEWER = "새 버전 알림", NEWER_DESC = "길드와 파티에 버전을 공유하고, 더 새로운 버전을 세션당 한 번 알립니다. 끄면 아무것도 보내거나 받지 않습니다." },
		ruRU = { ONE = "Новая версия: %s. Обновите через CurseForge или WowUp.",
			MANY = "Новые версии: %s. Обновите через CurseForge или WowUp.",
			EACH = "%s %s (у вас %s)", SEP = ", ",
			TWO = "Ждать двух игроков", TWO_DESC = "Сообщает о новой версии, только когда она есть у двух разных игроков.",
			NEWER = "Оповещение о новой версии", NEWER_DESC = "Сообщает версию гильдии и группе и называет более новую, раз за сеанс. Выкл.: ничего не отправляется и не принимается." },
		zhCN = { ONE = "新版本：%s。请通过CurseForge或WowUp更新。",
			MANY = "多个新版本：%s。请通过CurseForge或WowUp更新。",
			EACH = "%s %s（你的是 %s）", SEP = "，",
			TWO = "等待两名玩家", TWO_DESC = "仅当两名不同的玩家都有新版本时才提示。",
			NEWER = "新版本提醒", NEWER_DESC = "向公会和队伍共享版本，每次会话提示一次更新的版本。关闭：不发送也不接收任何内容。" },
	}

	-- The language: the first plugin's pick (ns.LOCALE: Daylight UI's, else the standalone
	-- Language pick, else the game's), esMX reading esES, English for any other.
	function I.Lang()
		local loc
		for _, rec in ipairs(S.order) do
			local p = rec.ns
			if type(p) == "table" and type(p.LOCALE) == "string" then
				loc = p.LOCALE
				break
			end
		end
		if not loc and type(_G.GetLocale) == "function" then
			local ok, c = pcall(_G.GetLocale)
			loc = ok and c or nil
		end
		if loc == "esMX" then loc = "esES" elseif loc == "enGB" then loc = "enUS" end
		return I.TEXT[loc] and loc or "enUS"
	end

	function I.T(key)
		local t = I.TEXT[I.Lang()]
		local v = t and t[key]
		if type(v) ~= "string" then v = I.TEXT.enUS[key] end
		return v or key
	end

	-- A plugin's name as its .toc shows it, without colors or the "(DaylightUI Plugin)" tag.
	function I.Name(addon)
		local t = Meta(addon, "Title") or addon
		t = tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s*%(DaylightUI Plugin%)", "")
		return t
	end

	-- The wait: started once by the first news, until it's told.
	function I.Batch()
		if S.batch then return end
		S.batch = true
		C_Timer.After(I.WAIT, function() lib.impl.Flush() end)
	end

	-- The one line: every plugin with news not told yet (and its switch on), in load order.
	function I.Flush()
		S.batch = nil
		local parts = {}
		local function W(x) return I.WHITE .. tostring(x) .. I.GOLD end
		for _, rec in ipairs(S.order) do
			if rec.newer and not rec.told and I.On(rec.addon) then
				rec.told = true
				parts[#parts + 1] = I.T("EACH"):format(W(I.Name(rec.addon)), W(rec.newer), W(rec.mine))
			end
		end
		if #parts == 0 then return nil end
		local line = I.GOLD .. I.T(#parts == 1 and "ONE" or "MANY"):format(table.concat(parts, I.T("SEP"))) .. "|r"
		local chat = rawget(_G, "DEFAULT_CHAT_FRAME")
		if type(chat) == "table" and type(chat.AddMessage) == "function" then pcall(chat.AddMessage, chat, line) end
		return line
	end

	-- Who sent it, for "Wait for Two Players": the name without any "-Realm" (the realm is "" on
	-- Forever, so never part of the key); nil when unknown or secret.
	function I.Who(sender)
		local secret = _G.issecretvalue
		if secret and secret(sender) then return nil end
		if type(sender) ~= "string" then return nil end
		local name = sender:match("^([^%-]+)")
		if name and name ~= "" then return name end
	end

	-- The highest version two different senders reach: the second highest of each sender's
	-- highest (a sender at 1.3.0 counts for 1.2.0 too). nil while fewer than two have sent one.
	function I.Confirmed(from)
		local first, second
		for _, v in pairs(from) do
			if not first or Newer(v, first) then
				first, second = v, first
			elseif not second or Newer(v, second) then
				second = v
			end
		end
		return second
	end

	function I.Heard(prefix, text, channel, sender)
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
			-- (Each sender's highest, kept whatever the switch, so turning it on counts them.)
			local who = I.Who(sender)
			if who then
				rec.from = rec.from or {}
				if not rec.from[who] or Newer(v, rec.from[who]) then rec.from[who] = v end
			end
			if I.Two(rec.addon) then
				v = rec.from and I.Confirmed(rec.from)
				if not v then return end
			end
			if not rec.told then
				-- (Kept, the highest heard; told with the rest of the batch once the wait is over.)
				if not rec.newer or Newer(v, rec.newer) then rec.newer = v end
				I.Batch()
			end
		elseif Newer(rec.mine, v) and ANSWER[channel] then
			-- (Theirs is older: ours back, a moment later, so not everyone answers at once.)
			C_Timer.After(1 + math.random() * 4, function() Say(rec, channel) end)
		end
	end

	local function Each(fn)
		for _, rec in ipairs(S.order) do pcall(fn, rec) end
	end

	function I.OnEvent(event, a, b, c, d)
		if event == "CHAT_MSG_ADDON" then
			pcall(I.Heard, a, b, c, d)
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

	-- The one frame, made by the first plugin to register; its events go to the newest code. (MINOR
	-- 4 passes the sender on too: a frame an older copy made, whose script dropped it, gets ours.)
	local function Script(_, event, a, b, c, d) lib.impl.OnEvent(event, a, b, c, d) end
	local function Listen()
		if S.frame then
			if (S.frameMinor or 0) < 4 then
				S.frame:SetScript("OnEvent", Script)
				S.frameMinor = 4
			end
			return
		end
		local f = CreateFrame("Frame")
		f:RegisterEvent("PLAYER_LOGIN")
		f:RegisterEvent("GROUP_ROSTER_UPDATE")
		f:RegisterEvent("PLAYER_REGEN_ENABLED")
		f:RegisterEvent("CHAT_MSG_ADDON")
		f:SetScript("OnEvent", Script)
		S.frame = f
		S.frameMinor = 4
	end
	-- (Installed after an older copy made the frame: its script is ours from now, every plugin's.)
	if S.frame then Listen() end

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
