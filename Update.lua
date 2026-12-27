-- Update.lua: part of GloweyLib, embedded in each of Glowey's plugins (Libs\GloweyLib).
-- Version news between players: each plugin tells other players' copies which version it runs,
-- through hidden addon messages, so a player on an old version hears that a newer one exists.
-- Nothing shows in chat except one short line when a newer version is heard.
--
-- Interface for the plugin: ns.UpdateGroup() returns its Updates options group with two switches,
-- saved in <ADDON>DB: updateCheck (Newer Version Alert; absent = on, off = false) and updateTwo
-- (Wait for Two Players; true = on, absent = off).
--
-- Messages: on the plugin's own prefix (.toc X-Glowey-Prefix, else ns.UpdatePrefix, else the table
-- below, else the addon name cut to 16), the payload "gn1;<version>". Anything else on the prefix
-- (older releases' messages included) is ignored. Senders are keyed by Ambiguate(sender, "none")
-- (realm names are empty on this client).
--
-- Sending: once, 10 seconds after PLAYER_LOGIN; again when the player joins a group; replies to an
-- older version heard (once per sender, 3-8 seconds later; one the limit below refused doesn't count). Never in a fight: what comes due then
-- waits for PLAYER_REGEN_ENABLED. At most once per plugin and channel every 300 seconds.
-- Events and one-shot timers only: no OnUpdate, no ticker, no timer that schedules itself.
--
-- Shared (since MINOR 6; the numbers go on from the older Update.lua's 5 so a MINOR never goes down): one global, _G.GloweyNews (not the older _G.GloweyUpdate, which old releases
-- keep for themselves). The copy with the highest MINOR provides the code (lib.impl); every copy
-- registers its plugin. One frame and one CHAT_MSG_ADDON handler serve every plugin.
-- luacheck: read globals C_AddOns C_ChatInfo C_Timer CreateFrame InCombatLockdown GetTime GetLocale
-- luacheck: read globals IsInGuild IsInGroup IsInRaid LE_PARTY_CATEGORY_INSTANCE Ambiguate UnitName
-- luacheck: read globals DEFAULT_CHAT_FRAME issecretvalue

local ADDON, ns = ...
local MINOR = 7

local lib = _G.GloweyNews
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyNews = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.plugins = S.plugins or {}   -- [addon] = record (see I.Register)
	S.order = S.order or {}       -- addon names in the order they registered
	S.byPrefix = S.byPrefix or {} -- [prefix] = addon
	S.queue = S.queue or {}       -- [addon .. "\n" .. channel] = { addon, channel }: due after the fight
	-- S.frame, S.loggedIn, S.grouped, S.sayPending
	local I = {}

	I.TAG = "gn1;"
	I.LOGIN_DELAY = 10
	I.SAY_DELAY = 5
	I.GAP = 300
	I.REPLY_MIN, I.REPLY_SPAN = 3, 6   -- replies wait 3 to 8 seconds
	I.CHANNELS = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true }
	I.EVENTS = { "PLAYER_LOGIN", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "CHAT_MSG_ADDON" }
	I.PREFIXES = {
		DaylightAddonSkins = "DaylightSkins",
		DaylightEssentials = "DaylightEssent",
		DaylightFishing = "DaylightFish",
		DaylightRecipes = "DaylightRecipe",
		GloweyGear = "GloweyGear",
	}

	I.TEXT = {
		enUS = {
			UPDATES = "Updates",
			ALERT = "Newer Version Alert",
			ALERT_DESC = "Say in chat once when another player has a newer version of this addon.",
			TWO = "Wait for Two Players",
			TWO_DESC = "Name a newer version only after two different players have it.",
			LINE = "Newer version: ",
			ITEM = "%s %s (installed %s)",
		},
		deDE = {
			UPDATES = "Aktualisierungen",
			ALERT = "Hinweis auf neuere Version",
			ALERT_DESC = "Einmal im Chat melden, wenn ein anderer Spieler eine neuere Version dieses Addons hat.",
			TWO = "Auf zwei Spieler warten",
			TWO_DESC = "Eine neuere Version erst nennen, wenn zwei verschiedene Spieler sie haben.",
			LINE = "Neuere Version: ",
			ITEM = "%s %s (installiert %s)",
		},
		frFR = {
			UPDATES = "Mises à jour",
			ALERT = "Alerte de nouvelle version",
			ALERT_DESC = "Le signaler une fois dans le chat quand un autre joueur a une version plus récente de cet addon.",
			TWO = "Attendre deux joueurs",
			TWO_DESC = "Ne signaler une version plus récente que lorsque deux joueurs différents l'ont.",
			LINE = "Version plus récente : ",
			ITEM = "%s %s (installée %s)",
		},
		esES = {
			UPDATES = "Actualizaciones",
			ALERT = "Aviso de versión nueva",
			ALERT_DESC = "Avisar una vez en el chat cuando otro jugador tenga una versión más nueva de este addon.",
			TWO = "Esperar a dos jugadores",
			TWO_DESC = "Indicar una versión más nueva solo cuando dos jugadores distintos la tengan.",
			LINE = "Versión más nueva: ",
			ITEM = "%s %s (instalada %s)",
		},
		koKR = {
			UPDATES = "업데이트",
			ALERT = "최신 버전 알림",
			ALERT_DESC = "다른 플레이어가 이 애드온의 더 최신 버전을 사용 중이면 대화창에 한 번 표시합니다.",
			TWO = "플레이어 2명까지 대기",
			TWO_DESC = "플레이어 2명이 최신 버전을 사용하는 것이 확인된 후에만 표시합니다.",
			LINE = "최신 버전: ",
			ITEM = "%s %s (설치된 버전: %s)",
		},
		ruRU = {
			UPDATES = "Обновления",
			ALERT = "Оповещение о новой версии",
			ALERT_DESC = "Один раз сообщить в чате, когда у другого игрока более новая версия этого аддона.",
			TWO = "Ждать двух игроков",
			TWO_DESC = "Сообщать о новой версии, только когда она есть у двух разных игроков.",
			LINE = "Новая версия: ",
			ITEM = "%s %s (установлена %s)",
		},
		zhCN = {
			UPDATES = "更新",
			ALERT = "新版本提醒",
			ALERT_DESC = "当其他玩家拥有此插件的更新版本时，在聊天中提示一次。",
			TWO = "等待两名玩家",
			TWO_DESC = "仅在两名不同玩家拥有更新版本后才提示。",
			LINE = "新版本：",
			ITEM = "%s %s（已安装 %s）",
		},
	}
	I.FOLD = { enGB = "enUS", esMX = "esES" }

	-- The language for the library's words: the plugin's pick (ns.LOCALE, set by Locale.lua), else
	-- the client's; English when there are no words for it.
	function I.T(key, pns)
		local loc = type(pns) == "table" and type(pns.LOCALE) == "string" and pns.LOCALE or nil
		if not loc then
			local ok, c = pcall(GetLocale)
			loc = ok and type(c) == "string" and c or "enUS"
		end
		loc = I.FOLD[loc] or loc
		local words = I.TEXT[loc] or I.TEXT.enUS
		return words[key] or I.TEXT.enUS[key]
	end

	-- "v1.2.3" / "1.2" -> { 1, 2, 3 } / { 1, 2 }; nil for anything not dot-separated numbers.
	function I.Parse(v)
		if type(v) ~= "string" then return nil end
		v = v:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^[vV]", "")
		if not v:match("^%d+[%.%d]*$") or v:find("%.%.") or v:find("%.$") then return nil end
		local parts = {}
		for n in v:gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
		return parts, v
	end

	-- -1, 0 or 1: a older than, same as, newer than b (missing parts count as 0).
	function I.Compare(a, b)
		local n = math.max(#a, #b)
		for i = 1, n do
			local x, y = a[i] or 0, b[i] or 0
			if x ~= y then return x < y and -1 or 1 end
		end
		return 0
	end

	function I.Meta(addon, field)
		local A = C_AddOns
		if type(A) ~= "table" or type(A.GetAddOnMetadata) ~= "function" then return nil end
		local ok, v = pcall(A.GetAddOnMetadata, addon, field)
		if ok and type(v) == "string" and v ~= "" then return v end
		return nil
	end

	function I.DB(addon, make)
		local name = addon .. "DB"
		local db = rawget(_G, name)
		if type(db) ~= "table" and make then
			db = {}
			_G[name] = db
		end
		return type(db) == "table" and db or nil
	end

	function I.AlertOn(addon)
		local db = I.DB(addon)
		return not (db and db.updateCheck == false)
	end

	function I.TwoOn(addon)
		local db = I.DB(addon)
		return db and db.updateTwo == true or false
	end

	function I.Fighting()
		return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
	end

	function I.Secret(v)
		return type(issecretvalue) == "function" and issecretvalue(v) and true or false
	end

	function I.Grouped()
		if type(IsInGroup) ~= "function" then return false end
		return (IsInGroup() or (LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE))) and true or false
	end

	-- Where an announcement goes right now.
	function I.Channels()
		local list = {}
		if type(IsInGuild) == "function" and IsInGuild() then list[#list + 1] = "GUILD" end
		if type(IsInGroup) == "function" then
			if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
				list[#list + 1] = "INSTANCE_CHAT"
			elseif type(IsInRaid) == "function" and IsInRaid() then
				list[#list + 1] = "RAID"
			elseif IsInGroup() then
				list[#list + 1] = "PARTY"
			end
		end
		return list
	end

	-- One message from one plugin on one channel: held for after a fight, and at most once per
	-- I.GAP seconds per plugin and channel. Returns whether it went out, and the job when it's held.
	function I.Send(addon, channel)
		local p = S.plugins[addon]
		if not p or not I.AlertOn(addon) or not I.CHANNELS[channel] then return false end
		if I.Fighting() then
			local key = addon .. "\n" .. channel
			S.queue[key] = S.queue[key] or { addon, channel }
			return false, S.queue[key]
		end
		local now = GetTime()
		local last = p.sent[channel]
		if last and now - last < I.GAP then return false end
		local C = C_ChatInfo
		if type(C) ~= "table" or type(C.SendAddonMessage) ~= "function" then return false end
		p.sent[channel] = now
		pcall(C.SendAddonMessage, p.prefix, I.TAG .. p.version, channel)
		return true
	end

	function I.Announce()
		local channels = I.Channels()
		for _, addon in ipairs(S.order) do
			for _, channel in ipairs(channels) do I.Send(addon, channel) end
		end
	end

	-- The newer version that counts for a plugin, or nil: the highest heard; with Wait for Two
	-- Players on, the highest that at least two different senders have reached.
	function I.Counted(p)
		local list = {}
		for _, h in pairs(p.heard) do list[#list + 1] = h end
		table.sort(list, function(a, b) return I.Compare(a.parts, b.parts) > 0 end)
		if I.TwoOn(p.addon) then return list[2] end
		return list[1]
	end

	-- The one chat line, for every plugin with a counted newer version not named yet.
	function I.Say()
		S.sayPending = false
		local pieces, first = {}, nil
		for _, addon in ipairs(S.order) do
			local p = S.plugins[addon]
			if not p.named and I.AlertOn(addon) then
				local h = I.Counted(p)
				if h then
					p.named = true
					first = first or p.ns
					pieces[#pieces + 1] = I.T("ITEM", p.ns):format(p.title, h.version, p.version)
				end
			end
		end
		if #pieces == 0 then return end
		local line = "|cffa335eeGlowey's|r: " .. I.T("LINE", first) .. table.concat(pieces, ", ")
		local chat = DEFAULT_CHAT_FRAME
		if type(chat) == "table" and type(chat.AddMessage) == "function" then
			pcall(chat.AddMessage, chat, line)
		end
	end

	-- A reply's wait, spread by the sender's name: 3 to 8 seconds.
	function I.Spread(who)
		local sum = 0
		for i = 1, #who do sum = sum + who:byte(i) end
		return I.REPLY_MIN + sum % I.REPLY_SPAN
	end

	-- The reply to one player (MINOR 7): `replied` stays only once it went out. Refused (the gap), that
	-- player's next announcement may be answered; held by a fight, it's settled as the fight ends.
	function I.Reply(addon, channel, who)
		local p = S.plugins[addon]
		if not p then return end
		local sent, job = I.Send(addon, channel)
		if job then
			job.who = job.who or {}
			job.who[who] = true
		else
			p.replied[who] = sent or nil
		end
	end

	function I.Heard(prefix, text, channel, sender)
		if I.Secret(prefix) or I.Secret(text) or I.Secret(channel) or I.Secret(sender) then return end
		local addon = type(prefix) == "string" and S.byPrefix[prefix]
		local p = addon and S.plugins[addon]
		if not p or not I.AlertOn(addon) then return end
		if type(text) ~= "string" or text:sub(1, #I.TAG) ~= I.TAG then return end
		local parts, version = I.Parse(text:sub(#I.TAG + 1))
		if not parts or type(sender) ~= "string" or sender == "" then return end
		local who = sender
		if type(Ambiguate) == "function" then
			local ok, short = pcall(Ambiguate, sender, "none")
			if ok and type(short) == "string" then who = short end
		end
		local me = type(UnitName) == "function" and UnitName("player")
		if who == me then return end

		local cmp = I.Compare(parts, p.parts)
		if cmp < 0 then
			if p.replied[who] or not I.CHANNELS[channel] then return end
			p.replied[who] = "due"   -- (one timer per player: I.Reply settles it)
			C_Timer.After(I.Spread(who), function() lib.impl.Reply(addon, channel, who) end)
		elseif cmp > 0 then
			local had = p.heard[who]
			if not had or I.Compare(parts, had.parts) > 0 then
				p.heard[who] = { parts = parts, version = version }
			end
			if not p.named and I.Counted(p) and not S.sayPending then
				S.sayPending = true
				C_Timer.After(I.SAY_DELAY, function() lib.impl.Say() end)
			end
		end
	end

	function I.OnEvent(event, ...)
		if event == "CHAT_MSG_ADDON" then
			I.Heard(...)
		elseif event == "PLAYER_LOGIN" then
			S.loggedIn = true
			S.grouped = I.Grouped()
			C_Timer.After(I.LOGIN_DELAY, function() lib.impl.Announce() end)
		elseif event == "GROUP_ROSTER_UPDATE" then
			local now = I.Grouped()
			local joined = now and not S.grouped
			S.grouped = now
			if joined and S.loggedIn then I.Announce() end
		elseif event == "PLAYER_REGEN_ENABLED" then
			local due = S.queue
			S.queue = {}
			for _, job in pairs(due) do
				if job.who then
					for who in pairs(job.who) do S.plugins[job[1]].replied[who] = nil end
				end
				local sent = I.Send(job[1], job[2])
				if sent and job.who then
					for who in pairs(job.who) do S.plugins[job[1]].replied[who] = true end
				end
			end
		end
	end

	-- The plugin's Updates options group.
	function I.Group(addon, pns)
		local L = type(pns) == "table" and pns.L
		local label = type(L) == "table" and rawget(L, "Updates")
		if type(label) ~= "string" then label = I.T("UPDATES", pns) end
		local alert = {
			type = "toggle",
			label = I.T("ALERT", pns),
			desc = I.T("ALERT_DESC", pns),
			get = function() return lib.impl.AlertOn(addon) end,
			set = function(v)
				local db = lib.impl.DB(addon, true)
				if v then db.updateCheck = nil else db.updateCheck = false end
			end,
		}
		local two = {
			type = "toggle",
			label = I.T("TWO", pns),
			desc = I.T("TWO_DESC", pns),
			get = function() return lib.impl.TwoOn(addon) end,
			set = function(v)
				local db = lib.impl.DB(addon, true)
				db.updateTwo = v and true or nil
			end,
			disabled = function() return not lib.impl.AlertOn(addon) end,
		}
		return { label = label, items = { alert, two } }
	end

	-- A plugin takes part (its copy of this file calls it as it loads). Silent when its version is
	-- not plain numbers (an unpackaged copy) or its prefix is taken by another plugin.
	function I.Register(addon, pns)
		if type(addon) ~= "string" or S.plugins[addon] then return end
		local parts, version = I.Parse(I.Meta(addon, "Version"))
		if not parts then return end
		local prefix = I.Meta(addon, "X-Glowey-Prefix")
			or (type(pns) == "table" and type(pns.UpdatePrefix) == "string" and pns.UpdatePrefix ~= "" and pns.UpdatePrefix)
			or I.PREFIXES[addon] or addon
		prefix = prefix:sub(1, 16)
		if S.byPrefix[prefix] then return end
		S.byPrefix[prefix] = addon
		S.order[#S.order + 1] = addon
		S.plugins[addon] = {
			addon = addon, ns = pns, prefix = prefix, version = version, parts = parts,
			title = I.Meta(addon, "Title") or addon,
			sent = {}, heard = {}, replied = {},
		}
		local C = C_ChatInfo
		if type(C) == "table" and type(C.RegisterAddonMessagePrefix) == "function" then
			pcall(C.RegisterAddonMessagePrefix, prefix)
		end
		if not S.frame and type(CreateFrame) == "function" then
			S.frame = CreateFrame("Frame")
			S.frame:SetScript("OnEvent", function(_, event, ...) lib.impl.OnEvent(event, ...) end)
		end
		if S.frame then
			for _, e in ipairs(I.EVENTS) do S.frame:RegisterEvent(e) end
		end
	end

	return I
end)()
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, nothing registers.)
if ADDON == "GloweyLib" then return end

function ns.UpdateGroup()
	return lib.impl.Group(ADDON, ns)
end

lib.impl.Register(ADDON, ns)
