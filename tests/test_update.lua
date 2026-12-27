-- Update.lua (version news between players) on a small fake game of its own: each case builds a
-- fresh world (clock, one-shot timers, frames and events, addon metadata, chat), loads Update.lua
-- as one or more plugins, and checks what goes out on the wire and what the player reads in chat.
-- Run by updatecheck.py: python -I tests/updatecheck.py (exit 1 if a check fails).
-- Called as a chunk with (path of Update.lua).
local PATH = ...
local n, bad = 0, {}
local function check(tag, ok, detail)
	n = n + 1
	if not ok then bad[#bad + 1] = tag .. (detail ~= nil and (" [" .. tostring(detail) .. "]") or "") end
end

local f = assert(io.open(PATH, "rb"))
local SRC = f:read("*a")
f:close()
SRC = SRC:gsub("^\239\187\191", "")

local TAG = "|cffa335eeGlowey's|r: "

-- One fresh world. W.env is the global table Update.lua sees.
local function World()
	local W = {
		now = 100, timers = {}, frames = {}, sent = {}, chat = {}, prefixes = {}, meta = {},
		combat = false, guild = false, party = false, raid = false, instance = false, locale = "enUS",
		onUpdates = 0,
	}
	local env = setmetatable({}, { __index = _G })
	env._G = env
	W.env = env
	env.LE_PARTY_CATEGORY_HOME, env.LE_PARTY_CATEGORY_INSTANCE = 1, 2
	env.GetTime = function() return W.now end
	env.GetLocale = function() return W.locale end
	env.InCombatLockdown = function() return W.combat end
	env.IsInGuild = function() return W.guild end
	env.IsInRaid = function() return W.raid end
	env.IsInGroup = function(cat)
		if cat == 2 then return W.instance end
		if cat == 1 then return W.party or W.raid end
		return W.party or W.raid or W.instance
	end
	env.UnitName = function(u) if u == "player" then return "Me", nil end end
	env.Ambiguate = function(name, ctx)
		assert(ctx == "none")
		return (name:gsub("%-.*$", ""))
	end
	env.C_Timer = { After = function(s, fn)
		assert(type(s) == "number" and type(fn) == "function")
		W.timers[#W.timers + 1] = { at = W.now + s, fn = fn, wait = s }
	end }
	env.C_AddOns = { GetAddOnMetadata = function(addon, field)
		local m = W.meta[addon]
		if not m then error("unknown addon") end
		return m[field]
	end }
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function(p) W.prefixes[p] = (W.prefixes[p] or 0) + 1 return 0 end,
		SendAddonMessage = function(prefix, msg, chan, target)
			W.sent[#W.sent + 1] = { prefix = prefix, msg = msg, chan = chan, target = target, at = W.now }
			return 0
		end,
	}
	env.CreateFrame = function(kind)
		local fr = { kind = kind, events = {}, scripts = {} }
		function fr:RegisterEvent(e) self.events[e] = true end
		function fr:UnregisterEvent(e) self.events[e] = nil end
		function fr:SetScript(k, fn)
			self.scripts[k] = fn
			if k == "OnUpdate" and fn then W.onUpdates = W.onUpdates + 1 end
		end
		fr.HookScript = function(_, k) if k == "OnUpdate" then W.onUpdates = W.onUpdates + 1 end end
		W.frames[#W.frames + 1] = fr
		return fr
	end
	env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) W.chat[#W.chat + 1] = text end }
	env.print = function(...) W.chat[#W.chat + 1] = "print: " .. table.concat({ ... }, " ") end

	function W.Fire(event, ...)
		for _, fr in ipairs(W.frames) do
			if fr.events[event] and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, event, ...) end
		end
	end
	-- Moves the clock on by s seconds, running every timer due on the way, in order.
	function W.Run(s)
		local stop = W.now + s
		while true do
			local best, bi
			for i, t in ipairs(W.timers) do
				if t.at <= stop and (not best or t.at < best.at) then best, bi = t, i end
			end
			if not best then break end
			table.remove(W.timers, bi)
			W.now = best.at
			best.fn()
		end
		W.now = stop
	end
	function W.Plugin(addon, version, title, prefix)
		W.meta[addon] = { Version = version, Title = title or addon, ["X-Glowey-Prefix"] = prefix }
	end
	-- Loads Update.lua as addon (with ns), from src (default: the file under test).
	function W.Load(addon, ns, src)
		ns = ns or {}
		local chunk = assert(loadstring(src or SRC, "@Update.lua"))
		setfenv(chunk, env)
		chunk(addon, ns)
		return ns
	end
	function W.Lib() return env.GloweyNews end
	function W.Sends(chan)
		local out = {}
		for _, m in ipairs(W.sent) do if not chan or m.chan == chan then out[#out + 1] = m end end
		return out
	end
	function W.Hear(prefix, text, chan, sender)
		W.Fire("CHAT_MSG_ADDON", prefix, text, chan, sender, "", 0, 0, "", 0)
	end
	function W.Login()
		W.Fire("PLAYER_LOGIN")
		W.Run(10.5)
	end
	return W
end

local function Case(name, fn)
	local ok, err = pcall(fn)
	check(name .. ": runs without error", ok, err)
end

-- 1. Register and the prefix choice.
Case("prefix", function()
	local W = World()
	W.Plugin("DaylightAddonSkins", "v2.0.0", "Addon Skins", "DaylightSkins")    -- .toc field
	W.Plugin("PluginNs", "1.0.0", "Ns Plugin")                                 -- ns.UpdatePrefix
	W.Plugin("DaylightFishing", "1.14.1", "Fishing")                           -- the table
	W.Plugin("AVeryLongPluginNameIndeed", "1.0", "Long")                       -- cut to 16
	W.Plugin("Copycat", "3.0", "Copycat", "DaylightSkins")                     -- taken: out
	W.Load("DaylightAddonSkins")
	W.Load("PluginNs", { UpdatePrefix = "NsPrefix" })
	W.Load("DaylightFishing", { UpdatePrefix = "FishNs" })
	W.Load("AVeryLongPluginNameIndeed")
	W.Load("Copycat")
	local S = W.Lib().state
	check("prefix: .toc X-Glowey-Prefix", S.plugins.DaylightAddonSkins.prefix == "DaylightSkins")
	check("prefix: ns.UpdatePrefix", S.plugins.PluginNs.prefix == "NsPrefix")
	check("prefix: ns.UpdatePrefix before the table", S.plugins.DaylightFishing.prefix == "FishNs")
	check("prefix: name cut to 16", S.plugins.AVeryLongPluginNameIndeed.prefix == "AVeryLongPluginN")
	check("prefix: a shared prefix keeps the first plugin", S.byPrefix.DaylightSkins == "DaylightAddonSkins" and S.plugins.Copycat == nil)
	check("prefix: registered with the game once each", W.prefixes.DaylightSkins == 1 and W.prefixes.NsPrefix == 1
		and W.prefixes["AVeryLongPluginN"] == 1)
	check("prefix: leading v dropped from the version", S.plugins.DaylightAddonSkins.version == "2.0.0")
	check("one frame for every plugin", #W.frames == 1, #W.frames)

	local W2 = World()
	W2.Plugin("DaylightFishing", "1.0", "Fishing")
	W2.Plugin("DaylightEssentials", "1.0", "Essentials")
	W2.Plugin("DaylightRecipes", "1.0", "Recipes")
	W2.Plugin("GloweyGear", "1.0", "Gear")
	for _, a in ipairs({ "DaylightFishing", "DaylightEssentials", "DaylightRecipes", "GloweyGear" }) do W2.Load(a) end
	local P = W2.Lib().state.plugins
	check("prefix: the table", P.DaylightFishing.prefix == "DaylightFish" and P.DaylightEssentials.prefix == "DaylightEssent"
		and P.DaylightRecipes.prefix == "DaylightRecipe" and P.GloweyGear.prefix == "GloweyGear")
end)

-- 2. An unpackaged version takes no part; the library's own .toc registers nothing.
Case("dev version", function()
	local W = World()
	W.guild = true
	W.Plugin("Dev", "@project-version@", "Dev")
	local ns = W.Load("Dev")
	W.Login()
	check("dev version: not registered", W.Lib().state.plugins.Dev == nil)
	check("dev version: nothing sent", #W.sent == 0, #W.sent)
	check("dev version: no prefix registered", next(W.prefixes) == nil)
	check("dev version: the settings group still there", type(ns.UpdateGroup) == "function" and #ns.UpdateGroup().items == 2)
	W.Hear("Dev", "gn1;9.9.9", "GUILD", "Bob")
	W.Run(20)
	check("dev version: silent in chat", #W.chat == 0)

	local W2 = World()
	W2.Plugin("GloweyLib", "1.6.0", "GloweyLib")
	local lns = W2.Load("GloweyLib")
	check("dev .toc: code installed", type(W2.Lib().impl) == "table" and W2.Lib().minor == 7)
	check("dev .toc: registers nothing", next(W2.Lib().state.plugins) == nil and #W2.frames == 0 and lns.UpdateGroup == nil)
end)

-- 3. The two switches and their saved keys.
Case("switches", function()
	local W = World()
	W.Plugin("Alpha", "1.2.3", "Alpha")
	local ns = W.Load("Alpha", { L = {} })
	local g = ns.UpdateGroup()
	local a, b = g.items[1], g.items[2]
	check("switches: group label (library's)", g.label == "Updates", g.label)
	check("switches: Newer Version Alert", a.type == "toggle" and a.label == "Newer Version Alert"
		and a.desc == "Say in chat once when another player has a newer version of this addon.")
	check("switches: Wait for Two Players", b.type == "toggle" and b.label == "Wait for Two Players"
		and b.desc == "Name a newer version only after two different players have it.")
	check("switches: no DB yet, alert on, two off", W.env.AlphaDB == nil and a.get() == true and b.get() == false)
	check("switches: two enabled while alert on", b.disabled() == false)
	a.set(false)
	check("switches: alert off writes false (DB made)", type(W.env.AlphaDB) == "table" and W.env.AlphaDB.updateCheck == false and a.get() == false)
	check("switches: two disabled while alert off", b.disabled() == true)
	a.set(true)
	check("switches: alert on removes the key", rawget(W.env.AlphaDB, "updateCheck") == nil and a.get() == true)
	b.set(true)
	check("switches: two on writes true", W.env.AlphaDB.updateTwo == true and b.get() == true)
	b.set(false)
	check("switches: two off removes the key", rawget(W.env.AlphaDB, "updateTwo") == nil and b.get() == false)
	-- An existing table is kept, other keys untouched.
	W.env.AlphaDB = { other = 5 }
	a.set(false)
	check("switches: existing DB kept", W.env.AlphaDB.other == 5 and W.env.AlphaDB.updateCheck == false)

	local W2 = World()
	W2.locale = "deDE"
	W2.Plugin("Beta", "1.0", "Beta")
	local ns2 = W2.Load("Beta", { L = setmetatable({ Updates = "Aktualisierungen (Plugin)" }, { __index = function(_, k) return k end }) })
	local g2 = ns2.UpdateGroup()
	check("switches: the plugin's own L.Updates", g2.label == "Aktualisierungen (Plugin)", g2.label)
	check("switches: library words in German", g2.items[1].label == "Hinweis auf neuere Version", g2.items[1].label)
	local ns3 = W2.Load("Gamma", { L = setmetatable({}, { __index = function(_, k) return k end }), LOCALE = "frFR" })
	check("switches: L without a line falls to the library's", ns3.UpdateGroup().label == "Mises à jour", ns3.UpdateGroup().label)
	-- Every language has every line.
	local T = W2.Lib().impl.TEXT
	for _, loc in ipairs({ "deDE", "frFR", "esES", "koKR", "ruRU", "zhCN" }) do
		for key in pairs(T.enUS) do
			check("text: " .. loc .. " " .. key, type(T[loc]) == "table" and type(T[loc][key]) == "string" and T[loc][key] ~= "")
		end
	end
end)

-- 4. The login announcement, and joining a group.
Case("login", function()
	local W = World()
	W.guild = true
	W.Plugin("Alpha", "1.2.3", "Alpha", "AlphaPfx")
	W.Load("Alpha")
	W.Fire("PLAYER_LOGIN")
	W.Run(9.9)
	check("login: nothing before 10 s", #W.sent == 0)
	W.Run(0.2)
	local s = W.Sends()
	check("login: one message on GUILD", #s == 1 and s[1].chan == "GUILD" and s[1].prefix == "AlphaPfx" and s[1].msg == "gn1;1.2.3", #s)
	check("login: one timer only", #W.timers == 0)
	-- Joining a party.
	W.Run(400)
	W.party = true
	W.Fire("GROUP_ROSTER_UPDATE")
	check("group: joining announces on PARTY", #W.Sends("PARTY") == 1 and #W.Sends("GUILD") == 2)
	W.Run(400)
	W.Fire("GROUP_ROSTER_UPDATE")
	check("group: a roster change while grouped sends nothing", #W.Sends("PARTY") == 1 and #W.Sends("GUILD") == 2)
	W.party = false
	W.Fire("GROUP_ROSTER_UPDATE")
	W.party = true
	W.Fire("GROUP_ROSTER_UPDATE")
	check("group: leaving and joining again announces", #W.Sends("PARTY") == 2)
	check("no OnUpdate ever", W.onUpdates == 0)
	W.Run(10000)
	check("no timer left at rest (nothing reschedules itself)", #W.timers == 0)
end)

-- 5. Never in a fight.
Case("combat", function()
	local W = World()
	W.guild = true
	W.Plugin("Alpha", "1.2.3", "Alpha")
	W.Load("Alpha")
	W.Fire("PLAYER_LOGIN")
	W.combat = true
	W.Run(11)
	check("combat: nothing sent in a fight", #W.sent == 0)
	W.Hear("Alpha", "gn1;1.0.0", "GUILD", "Bob")
	W.Run(10)
	check("combat: reply held too", #W.sent == 0)
	W.combat = false
	W.Fire("PLAYER_REGEN_ENABLED")
	check("combat: sent once after the fight", #W.Sends("GUILD") == 1, #W.sent)
	W.Fire("PLAYER_REGEN_ENABLED")
	check("combat: not again on the next fight's end", #W.Sends("GUILD") == 1)
end)

-- 6. Channel choice.
Case("channels", function()
	local function SentOn(setup)
		local W = World()
		setup(W)
		W.Plugin("Alpha", "1.0", "Alpha")
		W.Load("Alpha")
		W.Login()
		local c = {}
		for _, m in ipairs(W.sent) do c[#c + 1] = m.chan end
		table.sort(c)
		return table.concat(c, ",")
	end
	check("channels: alone, no guild: nothing", SentOn(function() end) == "")
	check("channels: guild + party", SentOn(function(W) W.guild, W.party = true, true end) == "GUILD,PARTY")
	check("channels: raid", SentOn(function(W) W.raid = true end) == "RAID")
	check("channels: instance group wins over raid", SentOn(function(W) W.raid, W.instance = true, true end) == "INSTANCE_CHAT")
end)

-- 7. At most once per plugin and channel every 300 seconds.
Case("limit", function()
	local W = World()
	W.guild = true
	W.Plugin("Alpha", "1.0", "Alpha")
	W.Plugin("Beta", "1.0", "Beta")
	W.Load("Alpha")
	W.Load("Beta")
	W.Login()
	check("limit: one per plugin", #W.Sends("GUILD") == 2)
	W.party = true
	W.Fire("GROUP_ROSTER_UPDATE")
	check("limit: guild again within 300 s: no", #W.Sends("GUILD") == 2 and #W.Sends("PARTY") == 2)
	W.Hear("Alpha", "gn1;0.9", "GUILD", "Bob")
	W.Run(10)
	check("limit: a reply inside 300 s is dropped", #W.Sends("GUILD") == 2)
	W.Run(300)
	W.Hear("Alpha", "gn1;0.9", "GUILD", "Carl")
	W.Run(10)
	check("limit: after 300 s it goes", #W.Sends("GUILD") == 3)
end)

-- 8. An older version heard: one reply per sender, 3-8 s later, on its channel.
Case("older", function()
	local W = World()
	W.Plugin("Alpha", "1.2.3", "Alpha")
	W.Load("Alpha")
	W.Fire("PLAYER_LOGIN")
	W.Run(11)
	W.party = true
	W.Hear("Alpha", "gn1;1.2.2", "PARTY", "Bob-")
	check("older: one timer", #W.timers == 1 and W.timers[1].wait >= 3 and W.timers[1].wait <= 8, W.timers[1] and W.timers[1].wait)
	W.Run(2.9)
	check("older: not before 3 s", #W.sent == 0)
	W.Run(6)
	local s = W.Sends()
	check("older: one reply on PARTY", #s == 1 and s[1].chan == "PARTY" and s[1].msg == "gn1;1.2.3" and s[1].target == nil)
	W.Run(400)
	W.Hear("Alpha", "gn1;1.0", "PARTY", "Bob")
	check("older: same sender, no second reply", #W.timers == 0)
	W.Hear("Alpha", "gn1;1.0", "WHISPER", "Dan")
	check("older: WHISPER not used", #W.timers == 0)
	W.Hear("Alpha", "gn1;1.2.3", "PARTY", "Eve")
	W.Hear("Alpha", "gn1;1.2.3.0", "PARTY", "Eve")
	check("older: same version (missing parts = 0): nothing", #W.timers == 0)
	check("older: nothing in chat", #W.chat == 0)
	-- The spread is by name, not random.
	local I = W.Lib().impl
	check("older: spread by name", I.Spread("Bob") == I.Spread("Bob") and I.Spread("Bob") >= 3 and I.Spread("Bob") <= 8)
end)

-- 8b. A reply the 300 seconds refused doesn't count as given: that player's next announcement is
-- answered, once. No timer of its own meanwhile.
Case("refused", function()
	local W = World()
	W.guild = true
	W.Plugin("Alpha", "1.2.3", "Alpha")
	W.Load("Alpha")
	W.Login()
	check("refused: the login announcement", #W.Sends("GUILD") == 1)
	W.Hear("Alpha", "gn1;1.0", "GUILD", "Bob")
	W.Hear("Alpha", "gn1;1.0", "GUILD", "Bob")
	check("refused: one timer for one player", #W.timers == 1, #W.timers)
	W.Run(10)
	check("refused: inside 300 s nothing goes out", #W.Sends("GUILD") == 1 and #W.timers == 0)
	W.Run(300)
	check("refused: no retry by itself", #W.Sends("GUILD") == 1 and #W.timers == 0)
	W.Hear("Alpha", "gn1;1.0", "GUILD", "Bob")
	W.Run(10)
	check("refused: Bob hears of the newer version at his next announcement", #W.Sends("GUILD") == 2, #W.Sends("GUILD"))
	W.Run(400)
	W.Hear("Alpha", "gn1;1.0", "GUILD", "Bob")
	W.Run(10)
	check("refused: answered once, not again", #W.Sends("GUILD") == 2 and #W.timers == 0, #W.Sends("GUILD"))

	-- Held by a fight and sent as it ends: answered. Refused as it ends: not.
	local function Held(gap)
		local F = World()
		F.guild = true
		F.Plugin("Alpha", "1.2.3", "Alpha")
		F.Load("Alpha")
		F.Login()
		F.Run(gap)
		F.combat = true
		F.Hear("Alpha", "gn1;1.0", "GUILD", "Bob")
		F.Run(10)
		check("held " .. gap .. ": nothing in the fight", #F.Sends("GUILD") == 1)
		F.combat = false
		F.Fire("PLAYER_REGEN_ENABLED")
		local after = #F.Sends("GUILD")
		F.Run(400)
		F.Hear("Alpha", "gn1;1.0", "GUILD", "Bob")
		F.Run(10)
		return after, #F.Sends("GUILD")
	end
	local after, later = Held(400)
	check("held: sent as the fight ends, then Bob isn't answered again", after == 2 and later == 2, after .. "/" .. later)
	after, later = Held(0)
	check("held: refused as the fight ends, Bob's next announcement is answered", after == 1 and later == 2, after .. "/" .. later)
end)

-- 9. A newer version heard: one chat line.
Case("newer", function()
	local W = World()
	W.Plugin("Alpha", "1.2.3", "Alpha")
	W.Plugin("Beta", "2.0", "Beta Addon")
	W.Load("Alpha")
	W.Load("Beta")
	W.Hear("Alpha", "gn1;1.10.0", "GUILD", "Bob")
	W.Hear("Beta", "gn1;v2.0.1", "GUILD", "Carl")
	W.Run(4.9)
	check("newer: nothing before 5 s", #W.chat == 0)
	W.Run(0.2)
	check("newer: ONE line for both", #W.chat == 1, #W.chat)
	check("newer: the line", W.chat[1] == TAG .. "Newer version: Alpha 1.10.0 (installed 1.2.3), Beta Addon 2.0.1 (installed 2.0)", W.chat[1])
	check("newer: no reply to a newer version", #W.sent == 0)
	W.Hear("Alpha", "gn1;1.11.0", "GUILD", "Dan")
	W.Run(30)
	check("newer: a plugin already named is never named again", #W.chat == 1)

	local W2 = World()
	W2.Plugin("Alpha", "1.2.3", "Alpha")
	W2.Load("Alpha")
	W2.Hear("Alpha", "gn1;1.3", "GUILD", "Bob")
	W2.Hear("Alpha", "gn1;1.4", "GUILD", "Carl")
	W2.Run(6)
	check("newer: the highest heard", #W2.chat == 1 and W2.chat[1] == TAG .. "Newer version: Alpha 1.4 (installed 1.2.3)", W2.chat[1])
	check("newer: one timer for the line", #W2.timers == 0)

	-- Alert off: nothing sent, nothing heard.
	local W3 = World()
	W3.guild = true
	W3.Plugin("Alpha", "1.2.3", "Alpha")
	W3.env.AlphaDB = { updateCheck = false }
	W3.Load("Alpha")
	W3.Login()
	W3.Hear("Alpha", "gn1;9.0", "GUILD", "Bob")
	W3.Hear("Alpha", "gn1;0.1", "GUILD", "Carl")
	W3.Run(30)
	check("alert off: nothing sent", #W3.sent == 0)
	check("alert off: nothing said", #W3.chat == 0)
end)

-- 10. Wait for Two Players.
Case("two players", function()
	local W = World()
	W.Plugin("Alpha", "1.2.3", "Alpha")
	W.env.AlphaDB = { updateTwo = true }
	W.Load("Alpha")
	W.Hear("Alpha", "gn1;1.5.0", "GUILD", "Bob")
	W.Hear("Alpha", "gn1;1.6.0", "GUILD", "Bob-Realm")
	W.Run(30)
	check("two: one player is not enough (even twice)", #W.chat == 0)
	W.Hear("Alpha", "gn1;1.4.0", "GUILD", "Carl")
	W.Run(6)
	check("two: the highest two players reached", #W.chat == 1 and W.chat[1] == TAG .. "Newer version: Alpha 1.4.0 (installed 1.2.3)", W.chat[1])
end)

-- 11. Own messages and other payloads ignored.
Case("ignored", function()
	local W = World()
	W.guild = true
	W.Plugin("Alpha", "1.2.3", "Alpha")
	W.Load("Alpha")
	W.Hear("Alpha", "gn1;9.0", "GUILD", "Me")
	W.Hear("Alpha", "gn1;0.1", "GUILD", "Me-")
	W.Run(30)
	check("own: nothing", #W.sent == 0 and #W.chat == 0)
	for _, text in ipairs({ "9.0", "v9.0", "gn2;9.0", "GN1;9.0", "gn1;@project-version@", "gn1;", "gn1;9..0", "hello" }) do
		W.Hear("Alpha", text, "GUILD", "Bob" .. text)
		W.Hear("Alpha", (text:gsub("9", "0")), "GUILD", "Carl" .. text)
	end
	W.Hear("Other", "gn1;9.0", "GUILD", "Bob")
	W.Run(30)
	check("old format: nothing", #W.sent == 0 and #W.chat == 0 and #W.timers == 0)
	-- Secret values (a fight's chat on this client) are left alone.
	W.env.issecretvalue = function(v) return v == "SECRET" end
	W.Hear("Alpha", "gn1;9.0", "GUILD", "SECRET")
	W.Run(30)
	check("secret sender: nothing", #W.chat == 0)
	check("never the old global", W.env.GloweyUpdate == nil)
end)

-- 12. Two copies with different MINORs: the highest provides the code, both plugins take part.
Case("minors", function()
	local SRC2 = SRC:gsub("local MINOR = 7(\r?\n)", "local MINOR = 8%1", 1):gsub("I.TAG = \"gn1;\"", "I.TAG = \"gn1;\" I.MARK = 2", 1)
	check("minors: test copy made", SRC2 ~= SRC)
	for _, order in ipairs({ { 1, 2 }, { 2, 1 } }) do
		local W = World()
		W.guild = true
		W.Plugin("Alpha", "1.0", "Alpha")
		W.Plugin("Beta", "1.0", "Beta")
		W.Load("Alpha", nil, order[1] == 2 and SRC2 or SRC)
		W.Load("Beta", nil, order[2] == 2 and SRC2 or SRC)
		local lib = W.Lib()
		local tag = "minors " .. order[1] .. " then " .. order[2]
		check(tag .. ": highest wins", lib.minor == 8 and lib.impl.MARK == 2, tostring(lib.minor) .. "/" .. tostring(lib.impl.MARK))
		check(tag .. ": both registered", lib.state.plugins.Alpha ~= nil and lib.state.plugins.Beta ~= nil)
		check(tag .. ": one frame", #W.frames == 1, #W.frames)
		W.Login()
		check(tag .. ": both announced once", #W.Sends("GUILD") == 2, #W.sent)
		W.Hear("Alpha", "gn1;2.0", "GUILD", "Bob")
		W.Hear("Beta", "gn1;3.0", "GUILD", "Bob")
		W.Run(6)
		check(tag .. ": one line", #W.chat == 1 and W.chat[1] == TAG .. "Newer version: Alpha 2.0 (installed 1.0), Beta 3.0 (installed 1.0)", W.chat[1])
	end
end)

print(("update: %d checks, %d failed"):format(n, #bad))
for _, b in ipairs(bad) do print("FAIL " .. b) end
return #bad
