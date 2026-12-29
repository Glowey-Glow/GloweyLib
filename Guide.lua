-- Guide.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). Glowey's Recipes
-- keeps its own fork of the older file (with Offer, Busy and Hold), which is not this one.
-- The guide: a first-launch welcome, a "what's new" note after an update, and short tours that
-- light one part of the screen, dim the rest and explain it on a small card (Back, Next, Skip
-- tour; Escape skips; a fight ends it at once). The look and the rules follow DaylightUI's own tour
-- (light, dim, card, a toast saying where to find it again), but this is our own code, built only
-- from DaylightUI.API, so nothing of DaylightUI's inside can change under it.
-- Each plugin that embeds it describes itself once with ns.Guide.Setup(spec) and adds its tours
-- with ns.Guide.AddTour(id, def).
--
-- spec: name (shown in titles), db() (the plugin's saved variables), existing() (true for a
--   player who had the plugin before the guide came: they get "what's new", not the welcome),
--   intro (the welcome's first sentence), takes() (a list of sentences: what the plugin takes
--   over or can take over), tour (the tour Start Tour runs), accept() (Start Tour also means yes
--   to what the welcome lists), decline = { label, fn } (an optional second answer), main = { label,
--   fn } (a plugin without a tour: the welcome's main button instead of Start Tour), heading (the
--   line above the welcome's list, instead of "What it takes over"; showTakes = false: no list, the
--   welcome is the intro alone), news (newest
--   first: { { version, lines = { ... } }, ... }), reset (a token: when it differs from the one
--   saved, the welcome and every tour show again once, for everyone, players from before included;
--   change it in a release to show them all again), revert = { label (the row), text (the button:
--   a string, or a function asked each time it's drawn), fn, desc, available() } or nil (the
--   options' Revert button, hidden while available() says there's nothing to go back to).
-- Every tour closes DaylightUI's options while it runs (Retake Tour is clicked there, and the window
-- would sit over what the tour shows) and opens them again on the same page when it ends, through
-- DaylightUI's own "/dui" command (which opens and closes them).
-- Every Daylight plugin with this file shares one flag (_G.DaylightGuides: its name -> busy), so
-- two plugins' welcomes or tours never show at once.
-- A tour: { steps = { { title, text (string or function), key (MINOR 2: the one thing to do or
--   remember, a string or a function returning one; nil or "" for none: drawn under the text as a
--   "key point" band in the warning color), part() (regions to light; none shown:
--   the card sits in the middle), enter(), leave(), through (the mouse reaches what's under it;
--   true, or a function asked as the step shows),
--   done() (it moves on once true) } ... }, start() (opens what the tour shows) }.
-- Seen tours, the welcome and the last notes read are kept in db().guide (per account).
-- On a controller (the game's controller interface on), the card, the welcome and "what's new" take
-- the D-pad (ns.Pad, below): it starts on Next (or the main button), A presses, B skips the tour
-- (Done on its last card) or closes the note.
--
-- Shared (MINOR 1): ns.Guide and ns.Pad are each plugin's own (its spec, its tours, its card, its
-- note), made by I.New(ADDON, ns) as its copy loads; the code is installed once, by the copy with
-- the highest MINOR (_G.GloweyGuide.impl). Every plugin's guide hears ADDON_LOADED, PLAYER_LOGIN
-- and PLAYER_REGEN_DISABLED through one frame (I.Join; _G.GloweyGuide.state.guides), which hands
-- each its own: ADDON_LOADED only to the plugin it names (then never again), a fight to each.
-- Older plugin releases carry their own unshared copy (no MINOR): it keeps its own frame and shares
-- only _G.DaylightGuides with this one, as before.
-- Unlike the other modules, a plugin's ns.Guide and ns.Pad are closures built once, by the impl
-- current as its copy loads, and keep that impl's code: a newer copy loading later serves only the
-- shared frame and the plugins after it (README.md, The MINOR rule).
-- MINOR 2: a step's `key` point (the band under the card's text).
-- MINOR 3: the options card's and the welcome's words cut to the facts (the 2026-12-02 concise
-- rule); a reworded line shows the old key's line while a language file has only that (W).
-- MINOR 4: the What's New tour, a step's when(), and steps whose target can't be shown left out.
-- MINOR 6: the tour's full-screen layer takes no click between steps (from Next/Back or the start
-- until the next card is drawn: up to 0.3 s plus four looks 0.2 s apart) nor once hidden, the mouse
-- set last as a card is drawn, and a look that errors ends the tour (no dim or busy flag left up);
-- Guide.Note's main = { label, fn, reload = true, typed = fn }: the main button reloads (see Note).
-- MINOR 7: no polling. A first-time tour (Offer), the welcome / What's New at login (Greet) and what
-- waits for Daylight UI's setup guide (AfterSetup) asked again every 2 s / 5 s / 1 s before; now
-- each is asked once, then again only when what held it can have gone (I.Wait): a fight's end
-- (PLAYER_REGEN_ENABLED), a guide of this MINOR or newer freeing its busy flag (its note hidden,
-- its tour over), Daylight UI's setup guide or tour window hiding (HookScript OnHide on
-- DaylightUIInstaller / DaylightUITour / DaylightUITourAsk, the names DaylightBusy reads), and,
-- only while an older copy's guide (which tells nobody) holds the flag, the next mouse click
-- (GLOBAL_MOUSE_UP). Each keeps its old time limit (60 s, 10 min, 10 min): asked after it, it
-- gives up as before. spec.showTakes = false: the welcome is the intro alone, without the
-- "What it takes over" list. I.Wait returns the wait; I.Cancel(wait) drops it (a guide of its own
-- whose waits are done), and once none is left nothing listens.
-- MINOR 8: no watcher every 0.2 s while a tour shows (the layer's OnUpdate). A step's done() and its
-- light are looked at in bursts (Watch): ten one-shot looks 0.2 s apart as its card is drawn, and
-- again after each thing that can change them while the tour is up: a mouse button pressed or let
-- go (GLOBAL_MOUSE_DOWN / UP), a key pressed with the card up (its OnKeyDown), the player starting a
-- cast or channel (UNIT_SPELLCAST_START / CHANNEL_START / SUCCEEDED). While a mouse button is held (a
-- window dragged) the layer's OnUpdate looks every 0.2 s, taken off as the button comes up. The
-- events are heard only while the layer shows.
-- MINOR 9: a fight no longer answers the welcome in Daylight UI's setup window. That addon's windows are
-- up while they are shown, whatever their alpha (a fight's end brings the setup window back from 0),
-- and the page left without a button is the note's X only once Daylight UI says the player has been
-- through it (me.InstallerSeen, its API 1.24; an older one: once its window is gone, no fight on).
-- Unanswered, the welcome comes again: as Daylight UI's What's New, come in the page's place, goes; and
-- after a logout with the page or the note open at the next login (told by spec.reset's token).
-- MINOR 10: a tour the player asks for is never lost. Start Tour or Retake Tour while another guide is
-- up starts it as that one closes, and any tour asked for in a fight starts after it; a chat line says
-- which. One that waited doesn't start over our own note either. Daylight UI's question box (DaylightUIAsk) holds the guides up as its other windows do.
--
-- MINOR 11: the options a tour closed open again on the page they were on after every tour (a What's New
-- tour only, before: an ordinary tour with options steps left them on its last one), and in Glowey's
-- settings window too, which opened on the plugin's first page.
--
-- What's New tour (MINOR 4). A news entry may carry a tour of what it adds:
--   spec.news = { { version = "1.5.0", lines = { ... },
--     tour = { step, step, ... }                        (a list of steps, or:)
--     tour = { steps = { ... }, start = fn, finished = fn(how) } },   (with a start and an end)
--   ... }
-- A step: { title, text (string or function), key (string or function; the gold band),
--   target = function() return frame end   what to light: a frame or a list of frames. Asked as
--                                         the step shows and in bursts after (MINOR 8). nil, or
--                                         nothing visible, ~1 s after open(): the step is left
--                                         out silently (an addon not loaded, a window missing).
--                                         No target at all: a card in the middle, never left out.
--   open = function() end                 opens what the step shows (an options page, a window,
--                                         a tab, a preview). An error in it leaves the step out.
--   close = function(nextStep) end        closes what open() opened (nextStep nil at the end).
--   when = function() return bool end     false: left out of this run (asked once, as it starts).
--   through (as any tour) }
-- After an update (newsSeen ~= the newest version, an existing player, no fight, nothing of Daylight
-- UI's or another plugin's guide up: the same rules as the note before) the note lists every unread
-- version; when one of them has a tour with a step that can run (when() not false), its buttons are
-- Start Tour (main) and Okay, else Okay and Retake Tour as before. Start Tour walks the tours of the
-- listed versions, newest first. The options' What's New row shows the latest three versions and
-- offers their tour the same way. newsSeen is set as the note shows, once. The tour itself is an
-- ordinary tour (light, dim, card, key band, Back / Next / Skip, Escape skips, a fight ends it, the
-- controller as every tour); skipped, its toast names What's New. Daylight UI's options it closed
-- open again on the page they were on; options a step opened and left open are closed at the end.
-- Helpers for steps: Guide.OpenOption(pageId, key) opens the plugin's options page and scrolls to a
-- setting (key: its saved key; Daylight UI flashes the row), Guide.OptionRow(key, label) the row on
-- screen (by key in Daylight UI's page, else the visible text label in the options window: for the
-- target), Guide.FindText(root, label) any visible text under a frame (its row), Guide.CloseOptions().
-- luacheck: read globals CreateFrame UIParent C_Timer InCombatLockdown GetScreenWidth GetScreenHeight
-- luacheck: read globals geterrorhandler GetTime IsMouseButtonDown DEFAULT_CHAT_FRAME

local MINOR = 11

local lib = _G.GloweyGuide
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyGuide = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local SS = lib.state
	SS.guides = SS.guides or {}        -- every plugin's guide: { addon, Loaded(), Login(), Fight(), loaded }
	local I = {}

	-- The one frame: each event to every guide that wants it (one failing doesn't stop the rest).
	local function Call(fn)
		local ok, err = pcall(fn)
		if not ok and geterrorhandler then geterrorhandler()(err) end
	end
	-- One line in the chat window (none there: nothing).
	local function SayInChat(line)
		local chat = DEFAULT_CHAT_FRAME
		if type(chat) == "table" and type(chat.AddMessage) == "function" then
			pcall(chat.AddMessage, chat, line)
		end
	end
	function I.Event(event, name)
		if event == "ADDON_LOADED" then
			local waiting = false
			for _, g in ipairs(SS.guides) do
				if not g.loaded then
					if g.addon == name then
						g.loaded = true
						Call(g.Loaded)
					else
						waiting = true
					end
				end
			end
			if not waiting and SS.frame then SS.frame:UnregisterEvent("ADDON_LOADED") end
		elseif event == "PLAYER_LOGIN" then
			for _, g in ipairs(SS.guides) do Call(g.Login) end
		elseif event == "PLAYER_REGEN_DISABLED" then
			for _, g in ipairs(SS.guides) do Call(g.Fight) end
		end
	end

	-- ---------------------------------------------------------------------------------------------
	-- (MINOR 7) Waiting without polling. I.Wait(try, seconds): try() is asked again at each moment
	-- what held it can have gone, until it says true (done, or nothing left to do) or `seconds` have
	-- passed (then dropped at the next moment, as the old retry loops gave up). The moments:
	--   PLAYER_REGEN_ENABLED                 a fight is over (UnitDocumentation PLAYER_REGEN_ENABLED)
	--   I.Freed()                            a guide of this MINOR or newer freed its busy flag
	--   OnHide of Daylight UI's setup guide and tour windows (DaylightUIInstaller: InstallerUI.lua's
	--     OnHide; DaylightUITour / DaylightUITourAsk: Tour.lua:42-43), hooked once each, out of a fight
	--   GLOBAL_MOUSE_UP                      only while a guide that tells nobody (an older copy's,
	--                                        Recipes' own fork) holds _G.DaylightGuides
	-- Every moment is a frame later (C_Timer.After(0): a note's button that starts a tour has set
	-- it up by then), one at a time. Nothing listens while nothing waits.
	-- I.Wait returns the wait (a table); I.Cancel(wait) drops it before its time (asked no more, also
	-- inside a wake already running), and with no wait left the events are let go.
	-- ---------------------------------------------------------------------------------------------
	SS.waits = SS.waits or {}
	SS.hooked = SS.hooked or {}
	-- (A guide of its own that calls _G.GloweyGuide.impl.Freed() as its flag clears, such as Glowey's
	-- Recipes' fork, sets GloweyGuide.state.heard[addon] = true: no click watch for it.)
	SS.heard = SS.heard or {}
	local DUI_WINDOWS = { "DaylightUIInstaller", "DaylightUITour", "DaylightUITourAsk", "DaylightUIAsk" }

	local function Waiter()
		local f = SS.waiter
		if not f then
			f = CreateFrame("Frame")
			f:SetScript("OnEvent", function() lib.impl.Freed() end)
			SS.waiter = f
		end
		return f
	end

	-- Whether a guide that tells nobody when it's done holds the shared busy flag.
	function I.Unheard()
		local busy = _G.DaylightGuides
		if type(busy) ~= "table" then return false end
		for name, on in pairs(busy) do
			if on then
				local heard = SS.heard[name] == true
				for _, g in ipairs(SS.guides) do
					if g.addon == name and g.wakes then heard = true break end
				end
				if not heard then return true end
			end
		end
		return false
	end

	function I.Arm()
		local f = SS.waiter
		if #SS.waits == 0 then
			if f then
				f:UnregisterEvent("PLAYER_REGEN_ENABLED")
				f:UnregisterEvent("GLOBAL_MOUSE_UP")
			end
			return
		end
		f = Waiter()
		f:RegisterEvent("PLAYER_REGEN_ENABLED")
		if I.Unheard() then f:RegisterEvent("GLOBAL_MOUSE_UP") else f:UnregisterEvent("GLOBAL_MOUSE_UP") end
		if InCombatLockdown() then return end
		for _, name in ipairs(DUI_WINDOWS) do
			local w = _G[name]
			if not SS.hooked[name] and type(w) == "table" and type(w.HookScript) == "function" then
				if pcall(w.HookScript, w, "OnHide", function() lib.impl.Freed() end) then SS.hooked[name] = true end
			end
		end
	end

	function I.Wake()
		SS.wakeQueued = nil
		local list, now = SS.waits, GetTime()
		SS.waits = {}
		-- (A try that frees a flag and still waits wakes nothing more: no wake every frame.)
		SS.waking = true
		for _, w in ipairs(list) do
			if now <= w.till and not w.cancelled then
				local ok, done = pcall(w.try)
				if not ok then
					if geterrorhandler then geterrorhandler()(done) end
				elseif not done and not w.cancelled then
					SS.waits[#SS.waits + 1] = w
				end
			end
		end
		SS.waking = nil
		lib.impl.Arm()
	end

	-- Something that held a wait can have gone: the waits are asked a frame later (once).
	function I.Freed()
		if #SS.waits == 0 or SS.wakeQueued or SS.waking then return end
		SS.wakeQueued = true
		C_Timer.After(0, function() lib.impl.Wake() end)
	end

	function I.Wait(try, seconds)
		local w = { try = try, till = GetTime() + (seconds or 0) }
		SS.waits[#SS.waits + 1] = w
		lib.impl.Arm()
		return w
	end

	-- A wait no longer wanted: asked no more; nothing left waiting, nothing listens.
	function I.Cancel(w)
		if type(w) ~= "table" then return end
		w.cancelled = true
		for i = #SS.waits, 1, -1 do
			if SS.waits[i] == w then table.remove(SS.waits, i) end
		end
		-- (Inside a wake, Wake arms once at its end.)
		if not SS.waking then lib.impl.Arm() end
	end

	-- A plugin's guide hears the events from now on (once, however often Setup is called).
	function I.Join(g)
		for _, known in ipairs(SS.guides) do
			if known == g then return end
		end
		SS.guides[#SS.guides + 1] = g
		local f = SS.frame
		if not f then
			f = CreateFrame("Frame")
			f:RegisterEvent("PLAYER_LOGIN")
			f:RegisterEvent("PLAYER_REGEN_DISABLED")
			f:SetScript("OnEvent", function(_, event, name) lib.impl.Event(event, name) end)
			SS.frame = f
		end
		if not g.loaded then f:RegisterEvent("ADDON_LOADED") end
	end

	-- One plugin's guide and controller helper: ns.Pad, and ns.Guide (nil without an API).
	function I.New(ADDON, ns)

	-- ---------------------------------------------------------------------------------------------
	-- ns.Pad: our windows on a controller, through DaylightUI's own controller kit (DaylightUI.Pad).
	-- That kit isn't part of DaylightUI's API, so every call here is checked and wrapped: with a
	-- DaylightUI without it, or one where it changed, these do nothing and our windows work as before,
	-- with the mouse. The game gives its controller cursor (D-pad, A, B, the right stick) only to the
	-- windows it's told about, and only out of a fight: DaylightUI tells it, and a window opened in a
	-- fight is told once the fight is over.
	--   Pad.On()                   the game's controller interface is on
	--   Pad.Follow(frame, close)   the controller cursor works in frame while it's shown (also when
	--                              it's hidden along with its parent); close() is what B does. The
	--                              kit's fields work on frame: padFirst(), padTabs(), padKeys...
	--   Pad.Popup(frame, close)    a small list over a window: takes the cursor, then gives it back
	--   Pad.Settle(aim)            a window changed: the game finds its buttons again, the cursor goes
	--                              to aim (a button) or off one that's gone
	--   Pad.Front(frame)           the cursor back on frame when another window took it
	--   Pad.KeepOff(frame)         a game window held out of sight under ours stays off the game's
	--                              list (the game puts it back on with each page it opens);
	--                              Pad.Remember(frame) puts it back once it's handed back
	--   Pad.Skip(frame)            the cursor never stops on it (a look-alike under a secure button)
	--   Pad.Edge(button, dir, fn)  the D-pad's "UP" or "DOWN" on button asks fn() first: true when it
	--                              scrolled the list under the cursor (which then stays where it is)
	--   Pad.Scroller(spec)         a stand-in scroll frame for a list drawn from an offset, for the
	--                              right stick: spec = { range(), at(), set(pixels) }; s.Sync() after
	--                              the list moves or changes
	--   Pad.Stick(frame, scroll)   the right stick scrolls `scroll` while frame has the cursor
	--   Pad.Into(region, scroll)   the same, for the followed window holding region (a row's OnEnter:
	--                              the stick scrolls the list the cursor is in)
	--   Pad.Rescan(frame)          a followed window changed a lot: the game finds its buttons again
	--   Pad.Leaving(frame), Pad.Returning(frame)  the cursor off a window that's going (before its
	--                              Hide), and back on one caught as it went
	-- A frame is followed once only: the kit's Follow hooks it on every call (DaylightUI/Pad.lua:1093-
	-- 1104). frame.__gloweyFollowed marks one followed here or by Host.Window (Host.lua). A popup
	-- frame (Host.PadPopup's __gloweyPopup, Daylight UI's padPopup) is never followed.
	-- Nothing runs while no window of ours is open.
	-- ---------------------------------------------------------------------------------------------

	local Pad = {}
	ns.Pad = Pad
	local padFollowed = setmetatable({}, { __mode = "k" })
	local padPopups = setmetatable({}, { __mode = "k" })
	local padSkipped = setmetatable({}, { __mode = "k" })

	local function Kit()
		local D = _G.DaylightUI
		local P = type(D) == "table" and D.Pad or nil
		return type(P) == "table" and P or nil
	end

	local function KitCall(name, ...)
		local P = Kit()
		local fn = P and P[name]
		if type(fn) ~= "function" then return nil end
		local ok, got = pcall(fn, ...)
		if ok then return got end
		return nil
	end

	function Pad.On() return KitCall("On") == true end

	-- Fights: the game's controller code (Blizzard_GamepadSmartNavigation/SecureHelper.lua) refuses
	-- addon code while the combat restriction is on and says "Interface action failed because of an
	-- AddOn" itself (no error, no ADDON_ACTION_BLOCKED): its FrameShown / FrameHidden, RefreshButtonGroups,
	-- SetTargetButtonForFrame... and every SmartNavigation_* mark on a frame. So every call below that
	-- reaches it waits out a fight: through Host.lua's AfterFight (keyed, the latest ask for a key
	-- replacing the one waiting; once, at PLAYER_REGEN_ENABLED or the restriction's own end), or here
	-- without it. Daylight UI tells the game again about every window still shown once the fight ends.
	local padLater, padOrder, padWaiter = {}, {}, nil
	local function Fighting()
		local H = ns.Host
		local fn = type(H) == "table" and H.Fighting or nil
		if type(fn) == "function" then
			local ok, on = pcall(fn)
			if ok then return on == true end
		end
		local R, E = rawget(_G, "C_RestrictedActions"), rawget(_G, "Enum")
		local T = type(E) == "table" and E.AddOnRestrictionType or nil
		if type(R) == "table" and type(R.IsAddOnRestrictionActive) == "function" and type(T) == "table" then
			local ok, on = pcall(function() return R.IsAddOnRestrictionActive(T.Combat) == true end)
			if ok and on then return true end
		end
		return InCombatLockdown() == true
	end
	local function PadOver()
		if Fighting() then return end
		if padWaiter then
			padWaiter:UnregisterEvent("PLAYER_REGEN_ENABLED")
			pcall(padWaiter.UnregisterEvent, padWaiter, "ADDON_RESTRICTION_STATE_CHANGED")
		end
		local order, waiting = padOrder, padLater
		padOrder, padLater = {}, {}
		for _, at in ipairs(order) do
			local list = waiting[at[1]]
			local fn = list and list[at[2]]
			if fn then
				list[at[2]] = nil
				pcall(fn)
			end
		end
	end
	local function After(fn, key, part)
		local H = ns.Host
		local after = type(H) == "table" and H.AfterFight or nil
		if type(after) == "function" and pcall(after, fn, key, part) then return end
		if not Fighting() then
			pcall(fn)
			return
		end
		if part == nil then part = true end
		local list = padLater[key]
		if not list then
			list = {}
			padLater[key] = list
		end
		if list[part] == nil then padOrder[#padOrder + 1] = { key, part } end
		list[part] = fn
		if not padWaiter then
			padWaiter = CreateFrame("Frame")
			padWaiter:SetScript("OnEvent", PadOver)
		end
		padWaiter:RegisterEvent("PLAYER_REGEN_ENABLED")
		pcall(padWaiter.RegisterEvent, padWaiter, "ADDON_RESTRICTION_STATE_CHANGED")
	end

	-- Followed here or by Host.Window.
	local function Followed(frame)
		return type(frame) == "table" and (padFollowed[frame] or frame.__gloweyFollowed) and true or false
	end

	function Pad.Follow(frame, close)
		if type(frame) ~= "table" or Followed(frame) then return end
		-- (A Host.PadPopup / Daylight UI popup frame isn't followed as a window too: one or the other.)
		if rawget(frame, "__gloweyPopup") or rawget(frame, "padPopup") then return end
		local P = Kit()
		if not (P and type(P.Follow) == "function") then return end
		padFollowed[frame] = true
		frame.__gloweyFollowed = true
		KitCall("Follow", frame, close)
		-- (Hidden along with its parent, a frame still says it's shown: the game is told all the same.)
		frame:HookScript("OnHide", function(self)
			if self:IsShown() then KitCall("Leaving", self) end
		end)
	end

	function Pad.Popup(frame, close)
		if type(frame) ~= "table" or padPopups[frame] then return end
		local P = Kit()
		if not (P and type(P.Popup) == "function") then return end
		padPopups[frame] = true
		KitCall("Popup", frame, close)
	end

	function Pad.Settle(aim)
		-- (The latest aim waits out a fight; Daylight UI then settles the window it focuses again.)
		After(function() KitCall("Settle", aim) end, "settle")
	end

	function Pad.Front(frame)
		if not (Followed(frame) and frame:IsVisible() and Pad.On()) then return end
		if Fighting() then return After(function() Pad.Front(frame) end, "front", frame) end
		local G = _G.GamepadMode
		local m = type(G) == "table" and G.FrameControlsManager or nil
		if type(m) ~= "table" or type(m.GetActiveFrame) ~= "function" then return end
		local ok, active = pcall(m.GetActiveFrame, m)
		-- (Only with another window listed: one taken off a list it leaves empty is refused.)
		if not ok or active == nil or active == frame then return end
		KitCall("Leaving", frame)
		KitCall("Returning", frame)
	end

	function Pad.KeepOff(frame)
		if type(frame) == "table" and Pad.On() then After(function() KitCall("KeepOff", frame) end, "keepoff", frame) end
	end

	function Pad.Remember(frame)
		if type(frame) == "table" and Pad.On() then After(function() KitCall("Remember", frame) end, "remember", frame) end
	end

	function Pad.Skip(frame)
		if type(frame) ~= "table" or padSkipped[frame] then return end
		padSkipped[frame] = true
		After(function()
			local mark = _G.SmartNavigation_MarkFrameIgnored
			if type(mark) == "function" then mark(frame) end
		end, "skip", frame)
	end

	function Pad.Edge(button, dir, fn)
		if type(button) ~= "table" or type(fn) ~= "function" or not Kit() then return end
		After(function()
			local add, dirs = _G.SmartNavigation_AddJumpNavigationOverride, _G.SMART_NAV_INPUT_DIRECTION
			if type(add) ~= "function" or type(dirs) ~= "table" or not dirs[dir] then return end
			add(button, dirs[dir], function()
				local ok, moved = pcall(fn)
				if ok and moved then return true end
				return nil
			end)
		end, "edge:" .. tostring(dir), button)
	end

	function Pad.Scroller(spec)
		if not Kit() then return nil end
		local s = CreateFrame("ScrollFrame", nil, UIParent)
		s:SetSize(1, 100)
		s:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", -16, -16)
		s:EnableMouse(false)
		local child = CreateFrame("Frame", nil, s)
		child:SetSize(1, 100)
		s:SetScrollChild(child)
		local quiet = false
		function s.Sync()
			local okR, range = pcall(spec.range)
			local okA, at = pcall(spec.at)
			range = okR and type(range) == "number" and math.max(0, range) or 0
			at = okA and type(at) == "number" and at or 0
			quiet = true
			child:SetHeight(100 + range)
			s:SetVerticalScroll(math.max(0, math.min(range, at)))
			quiet = false
		end
		s:SetScript("OnVerticalScroll", function(_, v)
			if not quiet then pcall(spec.set, v) end
		end)
		return s
	end

	function Pad.Stick(frame, scroll)
		if type(frame) ~= "table" or not Followed(frame) or frame.padScroll == scroll then return end
		frame.padScroll = scroll
		if Pad.On() then After(function() KitCall("Scrolls", frame) end, "stick", frame) end
	end

	function Pad.Into(region, scroll)
		if not scroll or not Pad.On() then return end
		local f = region
		while f and not Followed(f) do f = f.GetParent and f:GetParent() or nil end
		if f then Pad.Stick(f, scroll) end
	end

	-- (Out of a fight only, as the kit's own are: DaylightUI/Pad.lua:1080-1091, :1121-1125. A rescan
	-- waits for its end; leaving and returning don't: Daylight UI took every window off the game's
	-- list as it began and tells it about each one still shown once it's over.)
	function Pad.Rescan(frame)
		if Followed(frame) then After(function() KitCall("Rescan", frame) end, "rescan", frame) end
	end

	function Pad.Leaving(frame)
		if Followed(frame) and not Fighting() then KitCall("Leaving", frame) end
	end

	function Pad.Returning(frame)
		if Followed(frame) and not Fighting() then KitCall("Returning", frame) end
	end

	local API = ns.API or (_G.DaylightUI and _G.DaylightUI.API)
	if not API then return end
	local L = ns.L or setmetatable({}, { __index = function(_, k) return k end })
	-- A reworded line (MINOR 3): the new key's line, else the old key's (a language file not yet
	-- updated keeps its own language), else the new English.
	local function W(key, old)
		local v = rawget(L, key)
		if type(v) == "string" then return v end
		v = rawget(L, old)
		if type(v) == "string" then return v end
		return key
	end

	local Guide = {}
	ns.Guide = Guide

	local CARD_W, EDGE, GAP, BTN_H = 320, 14, 8, 24
	local PAD, MARGIN, DIM = 6, 8, 0.55
	local KEY_PAD, KEY_FILL, KEY_EDGE = 8, 0.15, 0.6   -- the key point band: padding, fill and edge alpha
	local WATCH, WATCH_LOOKS = 0.2, 10   -- (MINOR 8) a burst's looks: this far apart, this many
	-- (MINOR 8: the events that start a burst, heard only while the layer shows.)
	local WATCH_EVENTS = { "GLOBAL_MOUSE_DOWN", "GLOBAL_MOUSE_UP" }
	local WATCH_UNIT_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_SUCCEEDED" }

	local spec
	local tours = {}
	local S                 -- the running tour: { id, def, i, quiet }

	local function G()
		local db = spec and spec.db()
		-- (Not there yet on a first launch: made, as "<addon>DB", the plugin's saved variables, which
		-- every plugin with this file keeps as a table and adds to.)
		if type(db) ~= "table" and spec then
			db = {}
			_G[ADDON .. "DB"] = db
		end
		if type(db) ~= "table" then return {} end
		db.guide = type(db.guide) == "table" and db.guide or {}
		db.guide.tours = type(db.guide.tours) == "table" and db.guide.tours or {}
		return db.guide
	end

	-- (Through Host.Ink, so it's painted again when the look changes.)
	local function Ink(fs, role, alpha)
		if ns.Host and ns.Host.Ink then return ns.Host.Ink(fs, role, alpha) end
		local c = API.Colors()[role]
		if type(c) == "table" then fs:SetTextColor(c[1], c[2], c[3], alpha or 1) end
	end

	-- A texture in a role's color (through Host.Tint, so it follows a look change too).
	local function Tint(tex, role, alpha)
		if ns.Host and ns.Host.Tint then return ns.Host.Tint(tex, role, alpha) end
		local ok, colors = pcall(API.Colors)
		local c = ok and type(colors) == "table" and colors[role]
		if type(c) ~= "table" then c = { 1, 0.76, 0.28 } end
		tex:SetColorTexture(c[1], c[2], c[3], alpha or 1)
	end

	-- A step's key point: its `key` (a string, or a function returning one); nil or "" for none.
	local function KeyOf(step)
		local k = step and step.key
		if type(k) == "function" then
			local ok, got = pcall(k)
			k = ok and got or nil
		end
		if type(k) ~= "string" or k == "" then return nil end
		return k
	end
	Guide.KeyOf = KeyOf

	local function Hex(r, g, b)
		return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
	end

	-- A name in the accent, for a step's sentence.
	function Guide.Pop(text)
		local r, g, b = API.Accent()
		return Hex(r, g, b) .. tostring(text) .. "|r"
	end

	local function Fit(b, min)
		local fs = b.text or (b.GetFontString and b:GetFontString())
		local w = fs and (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0
		if type(w) ~= "number" or w <= 0 then w = 60 end
		b:SetWidth(math.max(min or 72, math.ceil(w) + 28))
	end

	local function Button(parent, text, main)
		local b = API.Button(parent, text, BTN_H)
		Fit(b)
		if main and API.MainButton then pcall(API.MainButton, b, true) end
		return b
	end

	-- Ours busy (a note or a tour up), for the other Daylight plugins' guides.
	local Busy = type(_G.DaylightGuides) == "table" and _G.DaylightGuides or {}
	_G.DaylightGuides = Busy
	-- (MINOR 7: freed, it tells the waits of every plugin's guide: I.Freed.)
	local function SetBusy(on)
		Busy[ADDON] = on or nil
		if not on then lib.impl.Freed() end
	end

	-- (MINOR 9) A window of Daylight UI's is up: shown, whatever its alpha. After a fight its setup window
	-- fades back in from 0 (InstallerUI.lua, PLAYER_REGEN_ENABLED; Motion.lua, Appear), and the fades that
	-- close these windows all end in Hide (Motion.lua, Vanish and AlphaTo).
	local function Up(name)
		local f = _G[name]
		return type(f) == "table" and f.IsShown and f:IsShown() and true or false
	end

	-- DaylightUI's own setup guide or tour, or another Daylight plugin's welcome or tour, is up: ours
	-- waits.
	local function DaylightBusy()
		for _, name in ipairs({ "DaylightUIInstaller", "DaylightUITour", "DaylightUITourAsk", "DaylightUIAsk" }) do
			if Up(name) then return true end
		end
		for name, on in pairs(Busy) do
			if on and name ~= ADDON then return true end
		end
		return false
	end

	-- ---------------------------------------------------------------------------------------------
	-- The tour's layer: the dim around the lit part, its edge, and the card
	-- ---------------------------------------------------------------------------------------------

	local layer, card, toast
	local note

	-- The tour's outline breathes only with the player's motion on (API.MotionOn, DaylightUI/API.lua:859).
	local function Pulse(on)
		if not layer then return end
		if on and not (API.MotionOn and API.MotionOn() == false) then layer.pulse:Play() else layer.pulse:Stop() end
	end

	local function Box(regions)
		local ui = UIParent:GetEffectiveScale()
		local l, b, r, t
		for _, f in ipairs(regions) do
			if type(f) == "table" and f.IsVisible and f:IsVisible() and f.GetLeft and f:GetLeft() then
				local s = f:GetEffectiveScale() / ui
				local fl, fb, fw, fh = f:GetLeft() * s, f:GetBottom() * s, f:GetWidth() * s, f:GetHeight() * s
				l = l and math.min(l, fl) or fl
				b = b and math.min(b, fb) or fb
				r = r and math.max(r, fl + fw) or fl + fw
				t = t and math.max(t, fb + fh) or fb + fh
			end
		end
		if not l then return nil end
		return { l = l - PAD, b = b - PAD, r = r + PAD, t = t + PAD }
	end

	-- (MINOR 8) A burst of looks at the step: its done() and where its light goes (Guide.Paint(true)):
	-- WATCH_LOOKS one-shot looks WATCH s apart, each a timer of its own (none schedules another). A
	-- newer burst replaces the one running (its token); one asked for within WATCH s of the last is
	-- left to it (a held key repeats). Over when the tour ends or moves to another tour.
	local function Look(run, token)
		if S ~= run or run.watch ~= token then return end
		-- (Only once the step's card is drawn: its done() and light belong to that card.)
		if S.shown == S.i then Guide.Paint(true) end
	end
	local function Watch()
		if not S then return end
		local now = GetTime()
		if S.watchAt and now - S.watchAt < WATCH then return end
		S.watchAt = now
		local run, token = S, {}
		S.watch = token
		for k = 1, WATCH_LOOKS do
			C_Timer.After(WATCH * k, function() Look(run, token) end)
		end
	end
	-- (MINOR 8) While a mouse button is held (a window dragged), a look every WATCH s, from the
	-- layer's OnUpdate: set at GLOBAL_MOUSE_DOWN, taken off at GLOBAL_MOUSE_UP, as the button is
	-- found up (let go outside the game) and as the layer hides; a burst follows.
	local function Drag(self, dt)
		self.since = (self.since or 0) + dt
		if self.since < WATCH then return end
		self.since = 0
		if type(IsMouseButtonDown) == "function" and IsMouseButtonDown() then
			if S and S.shown == S.i then Guide.Paint(true) end
		else
			self:SetScript("OnUpdate", nil)
			Watch()
		end
	end

	local function BuildLayer()
		if layer then return end
		layer = CreateFrame("Frame", nil, UIParent)
		layer:SetAllPoints(UIParent)
		layer:SetFrameStrata("FULLSCREEN_DIALOG")
		-- (Seen whatever fades the UI: Fishing Mode's fade, another addon's.)
		layer:SetIgnoreParentAlpha(true)
		layer:Hide()
		layer.dim = {}
		for i = 1, 4 do
			local t = layer:CreateTexture(nil, "BACKGROUND")
			t:SetColorTexture(0, 0, 0, DIM)
			layer.dim[i] = t
		end
		-- (The outline in a frame of its own: its pulse fades the outline only.)
		layer.edges = CreateFrame("Frame", nil, layer)
		layer.edges:SetAllPoints(layer)
		layer.edge = {}
		for i = 1, 4 do
			local t = layer.edges:CreateTexture(nil, "ARTWORK")
			layer.edge[i] = t
		end
		local pulse = layer.edges:CreateAnimationGroup()
		pulse:SetLooping("BOUNCE")
		local a = pulse:CreateAnimation("Alpha")
		a:SetFromAlpha(1)
		a:SetToAlpha(0.45)
		a:SetDuration(0.9)
		layer.pulse = pulse

		card = CreateFrame("Frame", nil, layer)
		card:SetFrameLevel(layer:GetFrameLevel() + 20)
		card:SetWidth(CARD_W)
		card:EnableMouse(true)
		API.Skin(card, { window = true })
		card.title = API.Text(card, "head", "LEFT")
		card.title:SetPoint("TOPLEFT", EDGE, -EDGE)
		card.title:SetPoint("RIGHT", card, "RIGHT", -EDGE - 40, 0)
		card.count = API.Text(card, "small", "RIGHT")
		card.count:SetPoint("TOPRIGHT", -EDGE, -EDGE - 2)
		card.text = API.Text(card, "body", "LEFT")
		card.text:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -GAP)
		card.text:SetWidth(CARD_W - 2 * EDGE)
		card.text:SetWordWrap(true)
		-- The step's key point (MINOR 2): a band under the text, the card's full inner width, in the
		-- warning color (a faint fill and a 1 px edge), its words in the bright VALUE ink, a size up
		-- from the body. Nothing moves on it: no pulse, no glow, not a stop for the controller.
		local band = CreateFrame("Frame", nil, card)
		band:SetPoint("TOPLEFT", card.text, "BOTTOMLEFT", 0, -GAP)
		band:SetWidth(CARD_W - 2 * EDGE)
		band:SetHeight(KEY_PAD * 2 + 16)
		band.fill = band:CreateTexture(nil, "BACKGROUND")
		band.fill:SetAllPoints(band)
		band.edge = {}
		for i = 1, 4 do band.edge[i] = band:CreateTexture(nil, "BORDER") end
		band.edge[1]:SetPoint("TOPLEFT") band.edge[1]:SetPoint("TOPRIGHT") band.edge[1]:SetHeight(1)
		band.edge[2]:SetPoint("BOTTOMLEFT") band.edge[2]:SetPoint("BOTTOMRIGHT") band.edge[2]:SetHeight(1)
		band.edge[3]:SetPoint("TOPLEFT") band.edge[3]:SetPoint("BOTTOMLEFT") band.edge[3]:SetWidth(1)
		band.edge[4]:SetPoint("TOPRIGHT") band.edge[4]:SetPoint("BOTTOMRIGHT") band.edge[4]:SetWidth(1)
		band.text = API.Text(band, "head", "LEFT")
		band.text:SetPoint("TOPLEFT", band, "TOPLEFT", KEY_PAD, -KEY_PAD)
		band.text:SetWidth(CARD_W - 2 * EDGE - 2 * KEY_PAD)
		band.text:SetWordWrap(true)
		band:Hide()
		card.key = band
		card.next = Button(card, L["Next"], true)
		card.next:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
		card.next:SetScript("OnClick", function() Guide.Next() end)
		card.back = Button(card, L["Back"])
		card.back:SetPoint("RIGHT", card.next, "LEFT", -GAP, 0)
		card.back:SetScript("OnClick", function() Guide.Back() end)
		card.skip = Button(card, L["Skip Tour"])
		card.skip:SetPoint("BOTTOMLEFT", EDGE, EDGE)
		card.skip:SetScript("OnClick", function() Guide.Skip() end)

		-- Escape skips; every other key goes on to the game. Escape is kept only for its own press:
		-- the card lets keys through again on the next frame and each time it shows, since in a fight
		-- that can't be changed, and a card left keeping keys would hold every key of the fight.
		card:EnableKeyboard(true)
		local function PassKeys()
			if not InCombatLockdown() then card:SetPropagateKeyboardInput(true) end
		end
		card:SetScript("OnKeyDown", function(self, key)
			if InCombatLockdown() then return end
			if key == "ESCAPE" then
				self:SetPropagateKeyboardInput(false)
				C_Timer.After(0, PassKeys)
				Guide.Skip()
			else
				self:SetPropagateKeyboardInput(true)
				Watch()
			end
		end)
		card:HookScript("OnShow", PassKeys)
		PassKeys()

		-- A controller: the cursor on the card (Next first), B skips (Done on the last card). Its button
		-- bar goes under the card, above the dim.
		layer.padFirst = function() return card.next end
		layer.padKeys = { { key = "B", follow = true,
			label = function() return (S and S.i < #S.def.steps) and L["Skip Tour"] or L["Done"] end,
			when = function() return S ~= nil end, run = function() Guide.Close() end } }
		layer.padHintsPlace = function(bar)
			bar:SetPoint("TOP", card, "BOTTOM", 0, -6)
			bar:SetFrameStrata("FULLSCREEN_DIALOG")
			bar:SetFrameLevel(card:GetFrameLevel() + 5)
		end
		layer:HookScript("OnHide", function(self)
			-- (MINOR 6: a hidden layer keeps no click-block for the next time it shows.)
			if not self:IsShown() then self:EnableMouse(false) end
			local P = Kit()
			local bar = P and P.hints
			if type(bar) == "table" and bar.SetFrameStrata then pcall(bar.SetFrameStrata, bar, "DIALOG") end
		end)
		Pad.Follow(layer, function() Guide.Close() end)

		-- (MINOR 8: what can change a step's done() or its light starts a burst of looks, Watch; no
		-- OnUpdate.)
		layer:SetScript("OnEvent", function(self, event)
			if event == "GLOBAL_MOUSE_DOWN" then
				self.since = 0
				self:SetScript("OnUpdate", Drag)
			elseif event == "GLOBAL_MOUSE_UP" then
				self:SetScript("OnUpdate", nil)
			end
			Watch()
		end)
		layer:HookScript("OnShow", function(self)
			for _, e in ipairs(WATCH_EVENTS) do pcall(self.RegisterEvent, self, e) end
			for _, e in ipairs(WATCH_UNIT_EVENTS) do pcall(self.RegisterUnitEvent, self, e, "player") end
		end)
		layer:HookScript("OnHide", function(self)
			self:SetScript("OnUpdate", nil)
			for _, e in ipairs(WATCH_EVENTS) do pcall(self.UnregisterEvent, self, e) end
			for _, e in ipairs(WATCH_UNIT_EVENTS) do pcall(self.UnregisterEvent, self, e) end
		end)

		toast = CreateFrame("Frame", nil, UIParent)
		toast:SetFrameStrata("FULLSCREEN_DIALOG")
		toast:SetIgnoreParentAlpha(true)
		toast:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 120)
		toast:SetHeight(36)
		toast:Hide()
		API.Skin(toast, { window = true })
		toast.text = API.Text(toast, "body", "CENTER")
		toast.text:SetPoint("CENTER")
	end

	local function Toast(text)
		BuildLayer()
		toast.text:SetText(text)
		Ink(toast.text, "TEXT")
		toast:SetWidth(math.ceil(toast.text:GetStringWidth() or 200) + 2 * EDGE)
		API.Skin(toast, { window = true })
		toast:SetAlpha(1)
		toast:Show()
		local token = {}
		toast.token = token
		C_Timer.After(3.5, function()
			if toast.token == token then API.Fade(toast, 0, "SLOW") end
		end)
	end

	local function Dim(box)
		local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
		local d, e = layer.dim, layer.edge
		for i = 1, 4 do d[i]:ClearAllPoints() e[i]:ClearAllPoints() end
		if not box then
			d[1]:SetAllPoints(layer)
			for i = 2, 4 do d[i]:Hide() end
			for i = 1, 4 do e[i]:Hide() end
			return
		end
		local l, b, r, t = math.max(0, box.l), math.max(0, box.b), math.min(sw, box.r), math.min(sh, box.t)
		-- Above, below, left, right of the lit part.
		d[1]:SetPoint("TOPLEFT", layer, "TOPLEFT", 0, 0)
		d[1]:SetPoint("BOTTOMRIGHT", layer, "TOPRIGHT", 0, -(sh - t))
		d[2]:SetPoint("TOPLEFT", layer, "BOTTOMLEFT", 0, b)
		d[2]:SetPoint("BOTTOMRIGHT", layer, "BOTTOMRIGHT", 0, 0)
		d[3]:SetPoint("TOPLEFT", layer, "TOPLEFT", 0, -(sh - t))
		d[3]:SetPoint("BOTTOMRIGHT", layer, "BOTTOMLEFT", l, b)
		d[4]:SetPoint("TOPLEFT", layer, "TOPLEFT", r, -(sh - t))
		d[4]:SetPoint("BOTTOMRIGHT", layer, "BOTTOMRIGHT", 0, b)
		for i = 1, 4 do d[i]:Show() end
		local cr, cg, cb = API.Accent()
		for i = 1, 4 do e[i]:SetColorTexture(cr, cg, cb, 1) e[i]:Show() end
		e[1]:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", l, t - 2) e[1]:SetSize(r - l, 2)
		e[2]:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", l, b) e[2]:SetSize(r - l, 2)
		e[3]:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", l, b) e[3]:SetSize(2, t - b)
		e[4]:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", r - 2, b) e[4]:SetSize(2, t - b)
	end

	-- A look change while a tour runs: its outline in the new accent (the texts follow by Host.Ink).
	if ns.Host and ns.Host.OnStyle then
		ns.Host.OnStyle(function() if S and layer and layer:IsShown() and S.box then Dim(S.box) end end)
	end

	-- The card beside the lit part: below it, else above, right, left; else the middle.
	local function PlaceCard(box)
		local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
		local w, h = card:GetWidth(), card:GetHeight()
		card:ClearAllPoints()
		if not box then
			card:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
			return
		end
		local cx = math.max(MARGIN, math.min(sw - w - MARGIN, (box.l + box.r) / 2 - w / 2))
		local cy = math.max(MARGIN, math.min(sh - h - MARGIN, (box.b + box.t) / 2 - h / 2))
		local x, y
		if box.b - 14 - h >= MARGIN then x, y = cx, box.b - 14 - h
		elseif box.t + 14 + h <= sh - MARGIN then x, y = cx, box.t + 14
		elseif box.r + 14 + w <= sw - MARGIN then x, y = box.r + 14, cy
		elseif box.l - 14 - w >= MARGIN then x, y = box.l - 14 - w, cy
		else
			card:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
			return
		end
		card:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
	end

	local function Step() return S and S.def.steps[S.i] end

	-- Daylight UI's options window (its OptionsPanel, outside its API: checked and wrapped), or nil
	-- standalone or when it changed.
	local function Panel()
		if ns.standalone then return nil end
		local P = _G.DaylightUI and _G.DaylightUI.OptionsPanel
		if type(P) == "table" and type(P.IsShown) == "function" and type(P.Show) == "function"
			and type(P.Toggle) == "function" then return P end
		return nil
	end

	-- The options window is open: Daylight UI's own word (one fading out counts as closed: its
	-- Panel.IsShown, Motion.Shown in DaylightUI/Motion.lua), else the Glowey settings window.
	local function OptionsOpen()
		local P = Panel()
		if P then
			local ok, yes = pcall(P.IsShown)
			return ok and yes == true
		end
		if ns.standalone then
			local f = _G.GloweyOptions
			return type(f) == "table" and f.IsShown and f:IsShown() and true or false
		end
		return ns.Host and ns.Host.OptionsShown() or false
	end

	-- Closes the options, never opens them. Daylight UI's Toggle is its Vanish while its IsShown
	-- says open (Options/Panel.lua, Panel.Toggle): asked only then, so one fading out is left to go.
	-- (A toggle "/dui" on one fading out opened it again: the bug of a step closing them at the end.)
	local function HideOptions()
		if not OptionsOpen() then return end
		local P = Panel()
		if P then
			pcall(P.Toggle)
		elseif ns.standalone then
			_G.GloweyOptions:Hide()
		elseif ns.Host then
			ns.Host.ToggleOptions()
		end
	end

	-- Opens the options (on page id: nil for the one they were on), never closes them. Daylight
	-- UI's Show also stops a fade out (its Motion.Window hooks Show).
	local function ShowOptions(page)
		local P = Panel()
		if P then
			pcall(P.Show, page)
		elseif ns.Host then
			-- (Glowey's settings window: on the page, "<addon>.<page>", also when a step left it open on another; without
			-- one it opens on the plugin's first page.)
			local H = ns.standalone and _G.GloweyHost and _G.GloweyHost.impl
			local addon, id = string.match(page or "", "^([^.]+)%.(.+)$")
			if addon and type(H) == "table" and type(H.OpenOptions) == "function" then
				if pcall(H.OpenOptions, addon, id) then return end
			end
			if not OptionsOpen() then ns.Host.ToggleOptions() end
		end
	end

	local function Regions(step)
		if not step.part then return {} end
		local ok, got = pcall(step.part)
		if not ok or got == nil then return {} end
		if type(got) == "table" and got.GetObjectType then return { got } end
		return type(got) == "table" and got or {}
	end

	-- Draws the step (quiet: only when the lit part moved, or its done() came true).
	function Guide.Paint(quiet)
		local step = Step()
		if not step then return end
		if quiet and step.done then
			local ok, yes = pcall(step.done)
			if ok and yes then return Guide.Next() end
		end
		local box = Box(Regions(step))
		if quiet then
			local was = S.box
			if (was == nil) == (box == nil) and (not box or (math.abs(was.l - box.l) < 1 and math.abs(was.t - box.t) < 1
				and math.abs(was.r - box.r) < 1 and math.abs(was.b - box.b) < 1)) then return end
		end
		S.box = box
		Dim(box)
		PlaceCard(box)
	end

	local function Show()
		local step = Step()
		card:Show()
		card.title:SetText(step.title or "")
		Ink(card.title, "VALUE")
		local text = step.text
		if type(text) == "function" then
			local ok, got = pcall(text)
			text = ok and got or ""
		end
		card.text:SetText(text or "")
		Ink(card.text, "TEXT")
		card.count:SetText(("%d / %d"):format(S.i, #S.def.steps))
		Ink(card.count, "LABEL")
		card.back:SetShown(S.i > 1)
		-- (The last card has nothing left to skip: Back and Done only.)
		card.skip:SetShown(S.i < #S.def.steps)
		card.next.text:SetText(S.i == #S.def.steps and L["Done"] or L["Next"])
		Fit(card.next)
		local th = card.text:GetStringHeight() or 14
		local tt = math.max(20, card.title:GetStringHeight() or 20)
		-- (The key point under the text: its height counts in the card's.)
		local band, kh = card.key, 0
		local key = KeyOf(step)
		if key then
			band.text:SetText(key)
			Ink(band.text, "VALUE")
			Tint(band.fill, "WARN", KEY_FILL)
			for i = 1, 4 do Tint(band.edge[i], "WARN", KEY_EDGE) end
			kh = math.ceil(band.text:GetStringHeight() or 16) + 2 * KEY_PAD
			band:SetHeight(kh)
			band:Show()
			kh = kh + GAP
		else
			band:Hide()
		end
		card:SetHeight(math.ceil(EDGE + tt + GAP + th + kh + GAP * 2 + BTN_H + EDGE))
		API.Skin(card, { window = true })
		local through = step.through
		if type(through) == "function" then
			local ok, yes = pcall(through)
			through = ok and yes
		end
		S.box = false
		S.shown = S.i
		Guide.Paint()
		Watch()
		-- A controller: the cursor back on the card (a window the step opened may have taken it), on
		-- Next unless it's on a button of the card that's still there.
		if Pad.On() then
			Pad.Front(layer)
			local at = KitCall("Stop")
			local keep = type(at) == "table" and at.IsVisible and at:IsVisible() and at.GetParent and at:GetParent() == card
			Pad.Settle(not keep and card.next or nil)
		end
		-- (MINOR 6: last, once the card is drawn: a step that fails before here never blocks.)
		layer:EnableMouse(not through)
	end

	local Finish
	-- A card that fails to draw ends the tour, so the dim and the busy flag never stay behind.
	local function ShowSafe()
		local ok, err = pcall(Show)
		if not ok then
			Finish(nil)
			if geterrorhandler then geterrorhandler()(err) end
		end
	end

	local function Leave(nextStep)
		local step = Step()
		if step and step.leave then pcall(step.leave, nextStep) end
	end

	-- (MINOR 4) A step with a target that shows nothing (or whose open() failed) is left out.
	local function Missing(step)
		if step.opened == false then return true end
		return step.needsTarget and Box(Regions(step)) == nil
	end

	local Arrive
	-- The step's card after delay s: four one-shot looks, 0.2 s apart (what open() opened may take a
	-- moment); the first that finds its target shows it, the last leaves the step out.
	local LOOKS = 4
	-- (MINOR 6: a look that errors ends the tour, so the dim and the busy flag never stay behind.)
	local function ArriveSafe(step, dir, last, token)
		local ok, err = pcall(Arrive, step, dir, last, token)
		if not ok then
			pcall(Finish, nil)
			if geterrorhandler then geterrorhandler()(err) end
		end
	end
	-- (MINOR 6: no click-block while no card is drawn: the last step's through=false stays off until
	-- the next card sets its own.)
	local function Await(step, dir, delay)
		local token = {}
		S.arrival = token
		layer:EnableMouse(false)
		for k = 1, LOOKS do
			C_Timer.After(delay + 0.2 * (k - 1), function() ArriveSafe(step, dir, k == LOOKS, token) end)
		end
	end

	-- Step i up: its open(), then its card once what that opened is there. dir: 1 on, -1 back.
	local function Enter(i, dir)
		S.i = i
		S.shown = nil
		local step = Step()
		step.opened = nil
		if step.enter then
			local ok = pcall(step.enter)
			if not ok and step.needsTarget then step.opened = false end
		end
		-- (Let what enter() opened finish opening before the light looks for it.)
		Await(step, dir, step.enter and 0.3 or 0)
	end

	-- The step's card; one whose target isn't there by the last look (or whose open() failed) is
	-- left out of the run, silently: on to the next one (or back to the one before).
	function Arrive(step, dir, last, token)
		if not (S and Step() == step and S.arrival == token) then return end
		if not Missing(step) then
			S.arrival = nil
			return ShowSafe()
		end
		if not last and step.opened ~= false then return end
		S.arrival = nil
		local steps = S.def.steps
		local nextStep = steps[S.i + (dir < 0 and -1 or 1)]
		Leave(nextStep)
		table.remove(steps, S.i)
		if #steps == 0 then return Finish("done") end
		if dir < 0 then
			if S.i > 1 then return Enter(S.i - 1, -1) end
			return Enter(1, 1)
		end
		if S.i > #steps then return Finish("done") end
		Enter(S.i, 1)
	end

	local function Go(i)
		local dir = i >= S.i and 1 or -1
		Leave(S.def.steps[i])
		Enter(i, dir)
	end

	-- Daylight UI's options page now (its OptionsPanel, outside its API: checked and wrapped).
	local function OptionsPage()
		if ns.standalone then
			-- (Glowey's settings window's: Host.lua's S.page.)
			local st = _G.GloweyHost and _G.GloweyHost.state
			local page = type(st) == "table" and st.page
			return type(page) == "string" and page or nil
		end
		local P = _G.DaylightUI and _G.DaylightUI.OptionsPanel
		if type(P) ~= "table" or type(P.Current) ~= "function" then return nil end
		local ok, id = pcall(P.Current)
		return ok and type(id) == "string" and id or nil
	end

	function Finish(how)
		if not S then return end
		Leave(nil)
		local id, def = S.id, S.def
		S = nil
		Pulse(false)
		layer:Hide()
		SetBusy(false)
		if how then G().tours[id] = true end
		-- (Always, a fight too: what start() raised or opened goes back.)
		if def.finished then pcall(def.finished, how) end
		-- The options as they were before the tour, whatever the steps did with them: shown or hidden
		-- outright, never toggled (a step's close() may have just started their fade out).
		if def.reopenOptions then
			-- (Open again, on the page they were on: a tour's steps may have gone to others.)
			local page = def.optionsPage
			C_Timer.After(0.2, function() ShowOptions(page) end)
		elseif def.restoreOptions then
			-- (Opened by a step and left open: closed. Asked again a moment later, for a step that
			-- closed them with its own toggle mid fade.)
			HideOptions()
			C_Timer.After(0.3, function() if not S then HideOptions() end end)
		end
	end

	function Guide.Next()
		if not S then return end
		if S.i < #S.def.steps then return Go(S.i + 1) end
		Finish("done")
	end

	function Guide.Back()
		if S and S.i > 1 then Go(S.i - 1) end
	end

	function Guide.Skip()
		if not S then return end
		local again = S.def.news and L["What's New"] or L["Retake Tour"]
		Finish("skip")
		Toast(string.format(L["Tour skipped. %s in %s's options shows it again."], Guide.Pop(again), spec and spec.name or ""))
	end

	-- B on a controller: skips the tour, or ends it on its last card.
	function Guide.Close()
		if not S then return end
		if S.i < #S.def.steps then return Guide.Skip() end
		Finish("done")
	end

	function Guide.Running() return S ~= nil end

	local AfterSetup   -- (fn() once nothing of a guide is up any more: below, with Daylight UI's setup guide)

	-- Runs a tour from its first step. quiet: a first-time tour (not run in a fight, behind
	-- DaylightUI's own guide, or twice). One the player asked for in a fight comes after it, as the
	-- line says (MINOR 10).
	function Guide.Run(id, quiet)
		local def = tours[id]
		if not def or S or #def.steps == 0 then return false end
		if InCombatLockdown() then
			if not quiet then
				SayInChat((spec and spec.name or "") .. ": " .. L["The tour waits until the fight is over."])
				AfterSetup(function() Guide.Run(id, false) end)
			end
			return false
		end
		if quiet and (G().tours[id] or DaylightBusy() or (note and note:IsShown())) then return false end
		-- (A What's New tour never over another plugin's guide or Daylight UI's own.)
		if def.news and DaylightBusy() then return false end
		BuildLayer()
		-- (This run's own list and state, the tour as it was added untouched: steps whose when()
		-- says no left out (MINOR 4), each step a copy with the What's New names read as the
		-- engine's: target = part, open = enter, close = leave.)
		local run = setmetatable({}, { __index = def })
		-- (Out of the way while the tour runs: the options. Given back at its end.)
		if OptionsOpen() then
			run.reopenOptions = true
			run.optionsPage = OptionsPage()
			HideOptions()
		end
		if def.start then pcall(def.start) end
		local steps = {}
		for _, step in ipairs(def.steps) do
			local ok, yes = true, true
			if step.when then ok, yes = pcall(step.when) end
			if ok and yes then
				local s = {}
				for k, v in pairs(step) do s[k] = v end
				s.part = step.part or step.target
				s.enter = step.enter or step.open
				s.leave = step.leave or step.close
				s.needsTarget = step.target ~= nil
				steps[#steps + 1] = s
			end
		end
		if #steps == 0 then
			if def.finished then pcall(def.finished, nil) end
			if run.reopenOptions then ShowOptions(run.optionsPage) end
			return false
		end
		run.steps = steps
		def = run
		S = { id = id, def = def, i = 1 }
		card:Hide()
		layer:SetAlpha(1)
		layer:Show()
		Pulse(true)
		-- (Busy for the other guides once the tour is up: from here on Finish clears it.)
		SetBusy(true)
		local step = Step()
		if step.enter then
			local ok = pcall(step.enter)
			if not ok and step.needsTarget then step.opened = false end
		end
		Await(step, 1, (def.start or step.enter or def.reopenOptions) and 0.4 or 0)
		return true
	end

	-- A first-time tour: runs once per account, the first time its screen shows.
	function Guide.Offer(id)
		if not tours[id] or G().tours[id] then return end
		-- (Something else up for now, a note, another tour, a fight: asked again as it goes, for
		-- 60 s at most. MINOR 7: no retry every 2 s.)
		local function try()
			if not tours[id] or G().tours[id] or S then return true end
			return Guide.Run(id, true)
		end
		C_Timer.After(0.5, function()
			if not try() then lib.impl.Wait(try, 60) end
		end)
	end

	function Guide.AddTour(id, def) tours[id] = def end

	-- Marks tours as seen (a bigger tour that already showed what they would).
	function Guide.MarkSeen(...)
		local seen = G().tours
		for i = 1, select("#", ...) do seen[select(i, ...)] = true end
	end

	-- ---------------------------------------------------------------------------------------------
	-- The welcome (first launch) and "what's new" (after an update)
	-- ---------------------------------------------------------------------------------------------

	-- The note is NOTE_W wide, wider when its two buttons need it (a long label in French, Spanish or
	-- Russian), up to NOTE_MAX; past that the second button goes above the main one.
	local NOTE_W, NOTE_MAX, NOTE_EDGE = 460, 620, 18

	-- GloweyLib's Handover (its shared api, as Host.lua reads it: in Addon Skins ns.Handover is the
	-- packs' own table), or nil.
	local function Handover()
		local hl = rawget(_G, "GloweyHandover")
		local api = type(hl) == "table" and hl.api or nil
		return type(api) == "table" and api or nil
	end

	local function BuildNote()
		if note then return end
		note = CreateFrame("Frame", nil, UIParent)
		note:SetFrameStrata("DIALOG")
		note:SetIgnoreParentAlpha(true)
		note:SetToplevel(true)
		note:SetClampedToScreen(true)
		note:SetWidth(NOTE_W)
		note:SetPoint("CENTER", 0, 80)
		note:EnableMouse(true)
		note:SetMovable(true)
		note:RegisterForDrag("LeftButton")
		note:SetScript("OnDragStart", note.StartMoving)
		note:SetScript("OnDragStop", note.StopMovingOrSizing)
		note:Hide()
		API.Skin(note, { window = true })
		note.title = API.Text(note, "title", "LEFT")
		note.title:SetPoint("TOPLEFT", 18, -18)
		note.title:SetPoint("RIGHT", note, "RIGHT", -44, 0)
		note.close = API.Close(note, function()
			note:Hide()
			if note.onClose then note.onClose() end
		end)
		note:SetScript("OnHide", function() SetBusy(S ~= nil) end)
		note.close:SetPoint("TOPRIGHT", -10, -10)
		note.body = API.Text(note, "body", "LEFT")
		note.body:SetPoint("TOPLEFT", note.title, "BOTTOMLEFT", 0, -10)
		note.body:SetWidth(NOTE_W - NOTE_EDGE * 2)
		note.body:SetWordWrap(true)
		note.main = Button(note, "", true)
		note.main:SetPoint("BOTTOMRIGHT", -18, 18)
		note.other = Button(note, "")
		-- A controller: the cursor starts on the main button; B is the X, and so is Escape. With
		-- Host.Window it also fades in with the window sounds, as Daylight UI's own boxes do (Host.lua).
		note.padFirst = function() return note.main end
		-- (MINOR 6) A on a reloading main button: Daylight UI's secure key clicks Handover's "/reload"
		-- key (entry.secure { type = "click", clickbutton }, DaylightUI/Pad.lua:55-61), as its own Ask
		-- box does (Options/Widgets.lua:5845-5858). Hidden (plain Select) on any other note, in a fight
		-- (ReloadPad answers nil) and without Handover.
		note.padKeys = {
			{ key = "A", label = function() return note.main.text:GetText() end,
				when = function(at) return at == note.main and note.reloadMain == true end,
				secure = function(at)
					local Hv = Handover()
					if at ~= note.main or not note.reloadMain or not (Hv and type(Hv.ReloadPad) == "function") then return nil end
					return Hv.ReloadPad(note.main)
				end },
		}
		local function X()
			note:Hide()
			if note.onClose then note.onClose() end
		end
		if ns.Host and ns.Host.Window then ns.Host.Window(note, { rise = 6, close = X }) end
		-- (Daylight UI's global scale, as its own boxes have: Host.Scaled. The tour's card isn't: it's
		-- placed in the screen's own units beside what it lights.)
		if ns.Host and ns.Host.Scaled then ns.Host.Scaled(note, { own = 1 }) end
		-- (Not followed by Host.Window, an older Daylight UI's kit: followed here. Never twice.)
		Pad.Follow(note, X)
	end

	local function FillNote(title, body, main, other, onClose)
		note.onClose = onClose
		note.main.text:SetText(main[1])
		Fit(note.main, 110)
		-- main.reload (MINOR 6): the main button reloads. Addon code can't reload on this client
		-- (Handover.lua, "Reload from a click"), so the mouse's click lands on Handover's secure
		-- "/reload" key laid over the button, main's fn running first in that click (false: no
		-- reload); a controller's A clicks the same key (note.padKeys). The button's own click (the
		-- key not there: a keyboard, a fight) runs main's fn, then main.typed() (the plugin's own
		-- "type /reload" line) unless fn said false.
		local Hv = Handover()
		local reload = main.reload == true and Hv ~= nil and type(Hv.Reload) == "function"
		note.reloadMain = reload
		-- (The key took the click from the button, so its OnClick, which hides the note, never runs:
		-- when fn says false, no reload, the note closes here, as on the button's own click.)
		local before = reload and function()
			local done = main[2]()
			if done == false then note:Hide() end
			return done
		end or nil
		if Hv and type(Hv.Reload) == "function" then pcall(Hv.Reload, note.main, before) end
		note.main:SetScript("OnClick", function()
			note:Hide()
			local done = main[2]()
			if main.reload == true and done ~= false and type(main.typed) == "function" then pcall(main.typed) end
		end)
		note.other:SetShown(other ~= nil)
		local w, stacked = math.max(NOTE_W, note.main:GetWidth() + NOTE_EDGE * 2), false
		note.other:ClearAllPoints()
		if other then
			note.other.text:SetText(other[1])
			Fit(note.other, 110)
			note.other:SetScript("OnClick", function() note:Hide() other[2]() end)
			local both = note.main:GetWidth() + GAP + note.other:GetWidth() + NOTE_EDGE * 2
			if both <= NOTE_MAX then
				w = math.max(w, both)
				note.other:SetPoint("RIGHT", note.main, "LEFT", -GAP, 0)
			else
				stacked = true
				w = math.max(w, note.other:GetWidth() + NOTE_EDGE * 2)
				note.other:SetPoint("BOTTOMRIGHT", note.main, "TOPRIGHT", 0, GAP)
			end
		end
		w = math.ceil(math.min(w, NOTE_MAX))
		note:SetWidth(w)
		note.body:SetWidth(w - NOTE_EDGE * 2)
		note.title:SetText(title)
		Ink(note.title, "VALUE")
		note.body:SetText(body)
		Ink(note.body, "TEXT")
		local buttons = BTN_H + (stacked and (GAP + BTN_H) or 0)
		local h = NOTE_EDGE + (note.title:GetStringHeight() or 22) + 10 + (note.body:GetStringHeight() or 40) + NOTE_EDGE + buttons + NOTE_EDGE
		note:SetHeight(math.ceil(h))
		API.Skin(note, { window = true })
	end

	-- title, body text, main = { label, fn }, other = { label, fn } or nil, onClose (its X). True once
	-- it's up; false (and an error to the error handler) when it couldn't be built or filled, the busy
	-- flag left as it was.
	local function ShowNote(title, body, main, other, onClose)
		local ok, err = pcall(BuildNote)
		if ok then ok, err = pcall(FillNote, title, body, main, other, onClose) end
		if not ok then
			-- (A half-built card is dropped, and built again next time.)
			if note and not note:IsShown() then note = nil end
			if geterrorhandler then geterrorhandler()(err) end
			return false
		end
		SetBusy(true)
		-- (Already up with other words: a controller's cursor goes to the main button again.)
		if note:IsShown() then Pad.Settle(note.main) end
		note:Show()
		return true
	end

	-- The same card for a plugin's own one-time question (Buff Manners' "who reminds you"): title,
	-- body, main = { label, fn }, other = { label, fn } or nil, onClose (its X). False, showing
	-- nothing, while the card or a tour is up already (the welcome, What's New), or Daylight UI's
	-- setup guide or tour, or another plugin's guide: ask again later.
	-- MINOR 6: main.reload = true makes the main button reload the interface (Handover's secure key;
	-- a controller's A too), main.typed() runs when its own click ran instead (say "type /reload").
	function Guide.Note(title, body, main, other, onClose)
		if S or (note and note:IsShown()) or DaylightBusy() then return false end
		return ShowNote(title, body, main, other, onClose)
	end

	local BULLET = "|cff%02x%02x%02x•|r  "

	local function Bullets(lines)
		local r, g, b = API.Accent()
		local dot = BULLET:format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
		local out = {}
		for _, line in ipairs(lines) do out[#out + 1] = dot .. line end
		return table.concat(out, "\n")
	end

	-- (MINOR 10) A tour the player asked for. Never over another guide: it comes as that one closes, and the
	-- player is told. In a fight Guide.Run says so itself.
	local function AskedTour(id)
		if InCombatLockdown() or not DaylightBusy() then return Guide.Run(id, false) end
		SayInChat(spec.name .. ": " .. L["The tour starts when this guide closes."])
		AfterSetup(function() Guide.Run(id, false) end)
	end

	local function StartTour()
		if spec.tour then AskedTour(spec.tour) end
	end

	-- (MINOR 4) The What's New tour of these news entries: their tours' steps, newest first, under one
	-- id; nil when none of them has a step that can run now (when() not false).
	local NEWS_TOUR = "whatsnew"
	local function NewsTour(entries)
		local steps, starts, ends = {}, {}, {}
		for _, n in ipairs(entries) do
			local t = type(n.tour) == "table" and n.tour or nil
			local list = t and (type(t.steps) == "table" and t.steps or t) or nil
			if list then
				for _, step in ipairs(list) do
					if type(step) == "table" then steps[#steps + 1] = step end
				end
				if type(t.start) == "function" then starts[#starts + 1] = t.start end
				if type(t.finished) == "function" then ends[#ends + 1] = t.finished end
			end
		end
		local can = false
		for _, step in ipairs(steps) do
			local ok, yes = true, true
			if step.when then ok, yes = pcall(step.when) end
			if ok and yes then can = true break end
		end
		if not can then return nil end
		tours[NEWS_TOUR] = { news = true, restoreOptions = true, steps = steps,
			start = #starts > 0 and function() for _, fn in ipairs(starts) do pcall(fn) end end or nil,
			finished = #ends > 0 and function(how) for _, fn in ipairs(ends) do pcall(fn, how) end end or nil }
		return NEWS_TOUR
	end
	Guide.NEWS_TOUR = NEWS_TOUR

	-- Helpers for a step (MINOR 4): the options window, a setting's row in it, any text in a window.
	local function OptionsWindow()
		local f = ns.standalone and _G.GloweyOptions or _G.DaylightUIOptions
		return type(f) == "table" and f or nil
	end

	local function Plain(text)
		return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
	end

	-- The frame holding a visible text that reads label (color codes aside) under root, or nil.
	function Guide.FindText(root, label)
		if type(root) ~= "table" or type(label) ~= "string" or not (root.IsVisible and root:IsVisible()) then return nil end
		local want, seen, budget = Plain(label), {}, 3000
		local function walk(f)
			budget = budget - 1
			if budget < 0 or seen[f] then return nil end
			seen[f] = true
			for _, r in ipairs({ f:GetRegions() }) do
				if r.GetText and r.IsVisible and r:IsVisible() then
					local ok, t = pcall(r.GetText, r)
					if ok and type(t) == "string" and Plain(t) == want then return f end
				end
			end
			for _, c in ipairs({ f:GetChildren() }) do
				if c.IsVisible and c:IsVisible() then
					local got = walk(c)
					if got then return got end
				end
			end
			return nil
		end
		return walk(root)
	end

	-- Opens the plugin's options on pageId, scrolled to the setting key (Daylight UI flashes its
	-- row); without Daylight UI, the settings window on that page.
	function Guide.OpenOption(pageId, key)
		Guide.OpenOptions(pageId)
		-- (Daylight UI's JumpTo, Options/Panel.lua: scrolls to the row and flashes it.)
		local P = _G.DaylightUI and _G.DaylightUI.OptionsPanel
		if not ns.standalone and key and type(P) == "table" and type(P.JumpTo) == "function" then
			pcall(P.JumpTo, { key })
		end
	end

	-- The row of setting key on the options page showing now (its label as a fallback), or nil.
	function Guide.OptionRow(key, label)
		local P = _G.DaylightUI and _G.DaylightUI.OptionsPanel
		if not ns.standalone and key and type(P) == "table" and type(P.PageFrame) == "function" then
			local ok, pf = pcall(P.PageFrame)
			if ok and type(pf) == "table" and type(pf.Find) == "function" then
				local okF, _, row = pcall(pf.Find, key)
				if okF and type(row) == "table" and row.IsVisible and row:IsVisible() then return row end
			end
		end
		if label then return Guide.FindText(OptionsWindow(), label) end
		return nil
	end

	-- Closes the options (never opens them: one already fading out is left to go).
	function Guide.CloseOptions()
		HideOptions()
	end

	-- Opens DaylightUI's options on one of this plugin's pages ("<addon>.<page id>", as DaylightUI
	-- names a plugin's pages), else as "/dui" opens them. (DaylightUI has no call for a page: its
	-- options window is asked directly, and any change there falls back to "/dui".)
	function Guide.OpenOptions(pageId)
		if ns.Host then ns.Host.OpenOptions(pageId) end
	end

	local function CanRevert()
		local r = spec.revert
		if type(r) ~= "table" then return false end
		if not r.available then return true end
		local ok, yes = pcall(r.available)
		return ok and yes
	end

	-- The welcome's words, and its answers (for the note, and for its page in Daylight UI's setup guide).
	local function WelcomeBody()
		-- (MINOR 7: spec.showTakes = false, the intro alone.)
		if spec.showTakes == false then return spec.intro or "" end
		local takes = spec.takes and spec.takes() or {}
		local head = spec.heading or (CanRevert() and W("What it takes over (%s in its options undoes it):",
			"What it takes over (you can go back any time with Revert in its options):"):format(Guide.Pop(L["Revert"]))
			or L["What It Takes Over:"])
		return (spec.intro or "") .. "\n\n" .. head .. "\n" .. Bullets(takes)
	end

	-- (Answered only by a button or the X: until then it shows again at the next login.)
	local function Answered()
		local g = G()
		g.welcomed = true
		g.newsSeen = spec.news and spec.news[1] and spec.news[1].version
	end

	local function Decline()
		Answered()
		if spec.decline then pcall(spec.decline.fn) end
	end

	-- What the main button opens once the welcome is answered: the tour, or the plugin's own main.
	local function Proceed()
		if spec.main then pcall(spec.main.fn) else StartTour() end
	end

	function Guide.Welcome()
		local main = { spec.main and spec.main.label or L["Start Tour"], function()
			Answered()
			if spec.accept then pcall(spec.accept) end
			Proceed()
		end }
		ShowNote(string.format(L["Welcome to %s"], spec.name), WelcomeBody(), main,
			spec.decline and { spec.decline.label, Decline } or nil,
			Decline)
	end

	-- ---------------------------------------------------------------------------------------------
	-- With Daylight UI (its API 1.10: me.AddInstaller, me.ShowInstaller, DaylightUI/API.md:822-858) the
	-- welcome is also a page of Daylight UI's setup guide, shown with the other plugins' guides once
	-- Daylight UI is set up (DaylightUI/InstallerPlugins.lua:1-13, :236-238), once per account (as the
	-- welcome is). Seen there, the note never shows: one welcome. Its answers are the note's; what they
	-- open (the tour, the options) waits for the setup guide to close, and leaving it unanswered counts
	-- as the note's X once it closes.
	-- (MINOR 9) Once the player closes it: with Finish, the X or Escape. Daylight UI notes that
	-- (InstallerPlugins.lua, PI.Next and PI.OnClosed), and nothing when a fight takes the window away
	-- (InstallerUI.lua, QuietHide) or its own What's New opens in the page's place after one.
	-- ---------------------------------------------------------------------------------------------

	local setupAdded = false
	-- (The page: version; up, from its showing until what became of it is known; tells, whether Daylight
	-- UI will say if the player has been through it; answered.)
	local setupPage = {}
	-- (This reset token's welcome came due at an earlier login and has no answer. It is still due: by now
	-- the plugin has saved things of its own, which alone would read as a player from before the guide.)
	local owed = false
	local Greet

	-- fn() once Daylight UI's setup guide, anything else of a guide and our own note are gone and no fight is on.
	AfterSetup = function(fn)
		-- (Asked again as what held it goes, for ten minutes at most. MINOR 7: no retry every 1 s.)
		local function try()
			if InCombatLockdown() or DaylightBusy() or (note and note:IsShown()) then return false end
			pcall(fn)
			return true
		end
		C_Timer.After(0.5, function()
			if not try() then lib.impl.Wait(try, 600) end
		end)
	end

	local function Me()
		local me = ns.me
		if type(me) ~= "table" and type(API.For) == "function" then
			local ok, got = pcall(API.For, ADDON)
			me = ok and got or nil
		end
		return type(me) == "table" and me or nil
	end

	-- Whether Daylight UI has noted that the player has been through the page. Nil when it can't say.
	local function Been()
		local me = Me()
		if not (me and type(me.InstallerSeen) == "function") then return nil end
		local ok, version = pcall(me.InstallerSeen)
		if not ok or type(version) ~= "number" then return nil end
		return version >= setupPage.version
	end

	-- The page left without a button: the note's X. (Answered first: what Decline sets refreshes the page.)
	local function Dismiss()
		if setupPage.answered then return end
		setupPage.answered = true
		Decline()
	end

	-- What became of the page, once it has shown: true when that is known. Been through is the note's X,
	-- whatever else is up by then. Gone without that is no answer, but for a Daylight UI that can't say.
	local function PageOver()
		if setupPage.answered or not setupPage.up then return true end
		local been = setupPage.tells and Been()
		if not been and (InCombatLockdown() or Up("DaylightUIInstaller")) then return false end
		setupPage.up = false
		if been or not setupPage.tells then Dismiss() end
		return true
	end

	-- Asked as the window hides and as a fight ends. Then the login's turn goes on (Greet): the welcome
	-- once more for a player who gave no answer, nothing for one who did.
	local function AfterPage()
		if not PageOver() then return false end
		if not Greet() then lib.impl.Wait(Greet, 600) end
		return true
	end

	-- The page shows. No time limit: it may stay open for long, and the wait is over as the window goes.
	local function PageShown()
		if setupPage.answered or setupPage.up then return end
		setupPage.up = true
		-- (Noted already, from before our own saved file began: that says nothing about this time.)
		setupPage.tells = Been() == false
		lib.impl.Wait(AfterPage, math.huge)
	end

	-- Adds the page, for a player who hasn't seen the welcome. False without Daylight UI's call.
	local function AddToSetup()
		if ns.standalone or setupAdded or not spec then return false end
		local me = Me()
		if not (me and type(me.AddInstaller) == "function") then return false end
		local buttons = { { text = spec.main and spec.main.label or L["Start Tour"], main = true, onClick = function()
			if setupPage.answered then return nil end
			setupPage.answered = true
			Answered()
			if spec.accept then pcall(spec.accept) end
			AfterSetup(Proceed)
			return spec.main and L["Opens when this guide closes."] or L["The tour starts when this guide closes."]
		end } }
		if spec.decline then
			buttons[2] = { text = spec.decline.label, onClick = function()
				if setupPage.answered then return nil end
				Dismiss()
				return L["Done"]
			end }
		end
		-- (A new reset token, a new version: the page shows once more, as the welcome does.)
		setupPage.version = tonumber((tostring(spec.reset or ""):gsub("%D", ""))) or 1
		local ok, added = pcall(me.AddInstaller, {
			version = setupPage.version, account = true, title = spec.name,
			pages = { { title = string.format(L["Welcome to %s"], spec.name), text = WelcomeBody(), buttons = buttons,
				build = function(holder)
					-- (Refreshed on every setting changed too, also with the window gone: that is no showing.)
					holder.Refresh = function() if Up("DaylightUIInstaller") then PageShown() end end
					PageShown()
					return 1
				end } },
			-- (Finish: the next plugin's guide can follow in the same window, which then doesn't hide. Nothing
			-- given back: no reload asked for.)
			onFinish = function() Dismiss() end,
		})
		setupAdded = ok and added == true
		return setupAdded
	end

	-- The welcome in Daylight UI's setup window, for a player who didn't see it there at login (its
	-- guide wasn't run): false when that window can't show it, and the note shows instead.
	local function ShowInSetup()
		if not setupAdded then return false end
		local me = Me()
		if not (me and type(me.ShowInstaller) == "function") then return false end
		local ok, shown = pcall(me.ShowInstaller)
		return ok and shown == true
	end

	-- Whether version a is newer than b ("1.10.0" over "1.9.2"); nil when either has no numbers.
	local function VersionNewer(a, b)
		if type(a) ~= "string" or type(b) ~= "string" then return nil end
		local pa, pb = {}, {}
		for d in a:gmatch("%d+") do pa[#pa + 1] = tonumber(d) end
		for d in b:gmatch("%d+") do pb[#pb + 1] = tonumber(d) end
		if #pa == 0 or #pb == 0 then return nil end
		for i = 1, math.max(#pa, #pb) do
			local x, y = pa[i] or 0, pb[i] or 0
			if x ~= y then return x > y end
		end
		return false
	end

	-- The notes newer than the last ones read (all = the newest NEWS_MAX releases', for the Help
	-- card). MINOR 5: the last read version may be gone from the list (a build renamed before its
	-- release): then only versions newer than it are listed, by number, never every release back to
	-- the first.
	local NEWS_MAX = 3
	function Guide.News(all)
		local seen = G().newsSeen
		local parts, shown = {}, {}
		for _, n in ipairs(spec.news or {}) do
			if not all and (n.version == seen or VersionNewer(n.version, seen) == false) then break end
			shown[#shown + 1] = n
			parts[#parts + 1] = Guide.Pop(n.version) .. "\n" .. Bullets(n.lines)
			if all and #parts >= NEWS_MAX then break end
		end
		if #parts == 0 then
			-- (Nothing newer than what was read: mark the newest read, so it isn't asked again.)
			if spec.news and spec.news[1] then G().newsSeen = spec.news[1].version end
			return
		end
		local latest = spec.news[1].version
		G().newsSeen = latest
		-- (MINOR 4: a tour of what the listed versions add: Start Tour first, then Okay.)
		local tour = NewsTour(shown)
		if tour then
			return ShowNote(string.format(L["What's New in %s"], spec.name), table.concat(parts, "\n\n"),
				{ L["Start Tour"], function() return AskedTour(tour) end },
				{ L["Okay"], function() end })
		end
		ShowNote(string.format(L["What's New in %s"], spec.name), table.concat(parts, "\n\n"),
			{ L["Okay"], function() end },
			spec.tour and { L["Retake Tour"], StartTour } or nil)
	end

	-- True once done (shown, or nothing to show); false while something else is up.
	Greet = function()
		-- (The page first: what the player did with it counts, whichever wait is asked before the other.)
		-- (Nor over our own running tour: its end asks again. One still waiting isn't looked at: it waits for
		-- the note (AfterSetup), so whichever is up first goes first and neither waits for a wait.)
		if not PageOver() or S or InCombatLockdown() or DaylightBusy() then return false end
		local g = G()
		local latest = spec.news and spec.news[1] and spec.news[1].version
		if not g.welcomed then
			-- (Someone who had the plugin before the guide came: what changed, not the welcome. Asked
			-- when the saved variables loaded, before anything of this session wrote to them.)
			if spec.wasExisting and not owed then
				g.welcomed = true
				if latest and g.newsSeen ~= latest then Guide.News(false) end
				return true
			end
			-- (With Daylight UI, in its setup window when it can show it there: one welcome, its way.)
			if ShowInSetup() then return true end
			Guide.Welcome()
		elseif latest and g.newsSeen ~= latest then
			Guide.News(false)
		end
		return true
	end

	-- Whether the welcome hasn't been answered yet (the plugin's own first-launch questions wait for it).
	function Guide.Welcoming()
		local db = spec and spec.db()
		return not (type(db) == "table" and type(db.guide) == "table" and db.guide.welcomed)
	end

	-- (The events come through the one frame every plugin's guide shares: I.Join.)
	local inst = {
		addon = ADDON,
		wakes = true,   -- (MINOR 7: its busy flag freed tells the waits)
		Loaded = function()
			spec.wasExisting = spec.existing and spec.existing() or false
			local g = G()
			owed = spec.reset ~= nil and g.reset == spec.reset and not g.welcomed
			-- (A new reset token: the welcome and every tour once more, for everyone. Before any
			-- tour can be offered this session.)
			if spec.reset and g.reset ~= spec.reset then
				g.reset = spec.reset
				g.welcomed = nil
				g.tours = {}
				spec.wasExisting = false
			end
		end,
		Login = function()
			-- (Before Daylight UI shows the plugins' setup guides, 1 s after login: InstallerPlugins.lua:
			-- 236-238. At login, so the welcome lists what its modules turned on.)
			if not G().welcomed and (owed or not spec.wasExisting) then pcall(AddToSetup) end
			-- (Held, asked again as what held it goes, for ten minutes at most: still held then, it
			-- waits for the next login. MINOR 7: no retry every 5 s.)
			C_Timer.After(4, function()
				if not Greet() then lib.impl.Wait(Greet, 600) end
			end)
		end,
		Fight = function()
			if S then Finish(nil) end   -- (a fight: put everything back at once, the tour runs again another time)
		end,
	}

	function Guide.Setup(s)
		spec = s
		I.Join(inst)
	end

	-- The options card: Retake Tour, What's new, and Revert (when there's something to go back to).
	function Guide.HelpGroup()
		local items = {
			{ type = "button", label = L["Retake Tour"], text = L["Start"],
			  desc = W("From the first step.", "Shows the tour again from its first step."),
			  func = function() StartTour() end },
			{ type = "button", label = L["What's New"], text = L["Show"],
			  desc = W("Changes in recent versions.", "The changes in the latest versions."),
			  func = function() Guide.News(true) end },
		}
		-- (Hidden while there's nothing to go back to: an addon that isn't loaded.)
		local r = spec and spec.revert
		if type(r) == "table" and type(r.label) == "string" and type(r.fn) == "function" then
			items[#items + 1] = { type = "button", label = r.label, text = r.text or L["Revert"], confirm = true,
				desc = r.desc or W("Restores what this plugin took over.", "Gives back what this plugin took over, as it was before."), func = r.fn,
				hidden = r.available and function() return not r.available() end or nil }
		end
		return { label = L["Help"], items = items }
	end
	end

	return I
end)()
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder registers nothing.)
if ... == "GloweyLib" then return end

-- This plugin's ns.Pad and ns.Guide (the file's arguments: the addon's name and its ns).
lib.impl.New(...)
