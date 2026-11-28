-- Notices.lua: part of GloweyLib, embedded in each of Glowey's plugins (Libs\GloweyLib).
-- One notice for the whole suite, whichever of Glowey's plugins are installed: with Mastercraft
-- loaded, a few seconds after logging in (out of a fight), the game's popup (Daylight UI dresses
-- it) and one chat line say that Mastercraft was deemed predatory and should be removed, and that
-- Glowey's addons no longer support it. Once per login: not again on a /reload, and only the first
-- plugin to load shows it (the others share lib.state).
--
-- The library has no locale files: the text's translations are below (I.TEXT, by GetLocale();
-- esMX reads esES), English for any other language.
--
-- Shared (MINOR 1): one global, _G.GloweyNotices; one frame, made by the first plugin to load,
-- hearing PLAYER_ENTERING_WORLD once and letting it go. The copy with the highest MINOR provides
-- the code (lib.impl), called at the time of the event. Nothing else at load: no OnUpdate, ticker
-- or polling (in a fight it tries again a few times, a bounded wait).
-- luacheck: read globals C_AddOns C_Timer CreateFrame InCombatLockdown GetLocale
-- luacheck: read globals StaticPopup_Show OKAY DEFAULT_CHAT_FRAME
-- luacheck: globals StaticPopupDialogs

local ADDON = ...
local MINOR = 1

local lib = _G.GloweyNotices
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyNotices = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.addons = S.addons or {}          -- [addon] = true: the plugins carrying this file
	-- S.frame (the one frame), S.started (the login's wait begun), S.shown (the notice shown)
	local I = {}

	I.DELAY = 8        -- seconds after the loading screen
	I.GAP = 20         -- in a fight: tried again this much later
	I.TRIES = 6        -- at most this many times
	I.POPUP = "GLOWEY_MASTERCRAFT_NOTICE"

	I.TEXT = {
		enUS = "Mastercraft was deemed predatory and should be removed. Glowey's addons no longer support it.",
		deDE = "Mastercraft wurde als ausbeuterisch eingestuft und sollte entfernt werden. Glowey's Addons unterstützen es nicht mehr.",
		esES = "Mastercraft ha sido considerado abusivo y debería eliminarse. Los addons de Glowey ya no lo admiten.",
		frFR = "Mastercraft a été jugé abusif et devrait être supprimé. Les addons de Glowey ne le prennent plus en charge.",
		koKR = "Mastercraft는 약탈적인 애드온으로 판정되었으니 삭제해야 합니다. Glowey의 애드온은 더 이상 이를 지원하지 않습니다.",
		ruRU = "Mastercraft признан хищническим аддоном, его следует удалить. Аддоны Glowey больше его не поддерживают.",
		zhCN = "Mastercraft 已被认定为掠夺性插件，应当移除。Glowey 的插件不再支持它。",
	}

	function I.Text()
		local loc = type(GetLocale) == "function" and GetLocale() or "enUS"
		if loc == "esMX" then loc = "esES" end
		return I.TEXT[loc] or I.TEXT.enUS
	end

	function I.Loaded(addon)
		local A = C_AddOns
		if type(A) ~= "table" or type(A.IsAddOnLoaded) ~= "function" then return false end
		local ok, on = pcall(A.IsAddOnLoaded, addon)
		return ok and on and true or false
	end

	function I.Show()
		if S.shown then return end
		S.shown = true
		local text = I.Text()
		if type(StaticPopupDialogs) == "table" and type(StaticPopup_Show) == "function" then
			StaticPopupDialogs[I.POPUP] = {
				text = text,
				button1 = OKAY or "OK",
				timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
			}
			pcall(StaticPopup_Show, I.POPUP)
		end
		local line = "|cffa335eeGlowey's|r: " .. text
		local chat = DEFAULT_CHAT_FRAME
		if type(chat) == "table" and type(chat.AddMessage) == "function" then
			pcall(chat.AddMessage, chat, line)
		else
			print(line)
		end
	end

	function I.Check(tries)
		if S.shown or not I.Loaded("Mastercraft") then return end
		if type(InCombatLockdown) == "function" and InCombatLockdown() then
			tries = (tries or 1) + 1
			if tries <= I.TRIES then
				C_Timer.After(I.GAP, function() lib.impl.Check(tries) end)
			end
			return
		end
		I.Show()
	end

	function I.Start()
		if S.started then return end
		S.started = true
		C_Timer.After(I.DELAY, function() lib.impl.Check(1) end)
	end

	function I.OnEvent(event, isInitialLogin, isReloadingUi)
		if event ~= "PLAYER_ENTERING_WORLD" then return end
		if S.frame then S.frame:UnregisterEvent("PLAYER_ENTERING_WORLD") end
		-- (A /reload: told at this login already.)
		if isReloadingUi == true or isInitialLogin == false then return end
		I.Start()
	end

	-- A plugin takes part (its copy of this file calls it as it loads).
	function I.Register(addon)
		if type(addon) ~= "string" then return end
		S.addons[addon] = true
		if S.frame or S.started then return end
		if type(CreateFrame) ~= "function" or type(C_Timer) ~= "table" then return end
		local f = CreateFrame("Frame")
		f:RegisterEvent("PLAYER_ENTERING_WORLD")
		f:SetScript("OnEvent", function(_, event, a, b) lib.impl.OnEvent(event, a, b) end)
		S.frame = f
	end

	return I
end)()
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder registers nothing.)
if ADDON == "GloweyLib" then return end

lib.impl.Register(ADDON)
