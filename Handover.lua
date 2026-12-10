-- Handover.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). Taking over a
-- setting that belongs to someone else (another addon, Daylight UI, a CVar) and giving it back
-- exactly, plus the "which one does it?" question asked once.
--
-- The owner's rule for every overlap (memory: conflicts default to Daylight UI's side, revertible):
-- ours wins by default, the other side's switch is turned off and what it was is kept, and it comes
-- back exactly so when ours stands down (the player's choice, our feature off, Revert). So:
--
--   ns.Handover.Take(owner, key, get, set, off)  -> true while taken
--        owner: the plugin ("DaylightFishing"); key: a name for the setting, one per owner
--        ("other.afterFight"); get() reads it; set(value) writes it (false back, or an
--        error, means it wasn't written); off: the value that means "off" (default false).
--        get may instead be a spec { get, set, off, ready, restore } (Handover.Field / CVar / Dui
--        make one).
--        The first take keeps the value it had (nil: unset, its default) in the owner's saved table,
--        and only once the write went through. A value already off is not taken (the player's own,
--        or the addon's part switched off: nothing of it is ours to give back). A setting taken
--        before is set off again if it was put back on meanwhile.
--   ns.Handover.Give(owner, key)  -> true once nothing of it is held: the kept value written back
--        exactly (nil: back to unset), and the record dropped only when that write went through
--        (else it stays, and the next Give, at the next login say, tries again: Daylight UI says no
--        while its module is off). One the player changed since (neither off nor the kept value) is
--        left as they set it, and the record dropped. With restore = "always" on the spec the kept
--        value is written back whatever the setting is now (it isn't read): for a number or a text
--        whose every value is the other side's (Addon Skins' hand-overs, OneForAll's chat fade).
--   ns.Handover.GiveAll(owner)    -> how many are still held after giving everything back
--   ns.Handover.Pending(owner)    -> how many are held, and their keys (sorted): for a Revert button
--   ns.Handover.Taken(owner, key) -> whether held, and the kept value
--   ns.Handover.Define(owner, key, spec)  get/set/off/ready for key without taking it (so Give and
--        GiveAll work in a session that never took it: at login, before anything else runs)
--   ns.Handover.Adopt(owner, key, was)  a record the plugin kept its own way before (Fishing's
--        old db.*Was fields, Essentials' duiGave, ...) moved in, when there is none yet
--   ns.Handover.Use(owner, store)  where the owner's records live: a table, or a function returning
--        one (Gear: one per character GUID, as a value taken under one character's profile of the
--        other addon must go back there). Default: <owner>DB.handover (made when missing, the
--        saved variable itself never: without it nothing is taken). Records: store.took[key] =
--        { v = the value before (nil: unset), at = time() }; store.asked[id] = true (AskOnce).
--
--   ns.Handover.Field(addon, root, field[, off])  a spec for a field of another addon's saved table:
--        root is a dotted global path ("OtherAddonDB.settings") or a function returning the table;
--        ready while addon is loaded and the table is there (for an addon that reads its settings
--        live, so the change holds at once).
--   ns.Handover.CVar(name[, off])  a spec for a CVar (C_CVar; nil back = its default)
--   ns.Handover.Dui(scope, path[, off])  a spec for one of Daylight UI's settings (its API.GetSetting
--        and DaylightUI:Set, which says false while that module is off); ready while the real
--        Daylight UI runs with that module on (never Host.lua's stand-in)
--
--   ns.Handover.AskOnce{ owner, id, title, body, main = { label, fn[, reload, typed] }, other = { label, fn },
--        onClose, when, guide, asked, setAsked, tries, gap }
--        The question on the plugin's guide note (ns.Guide.Note: its look, the controller, never over
--        a welcome or tour, Daylight UI's guide or another plugin's), once: asked once the player
--        answers (either button or the X), kept in store.asked[id] (or by asked() / setAsked(), for
--        a plugin's own old flag). when(): ask only while true. title and body may be functions
--        (read as it shows). In a fight, or while the note can't show, it tries again `gap` seconds
--        later (default 20), `tries` times (default 6) this session: a bounded wait, never a poll.
--        -> true when shown now; false and why ("asked", "not now", "no guide", "waiting", "later",
--        "gave up") otherwise. main.reload = true: the main button reloads the interface (the
--        guide lays the secure key below over it, main's fn running first, in the click); with it,
--        main.typed() (MINOR 3) runs when the button's own click ran instead (a keyboard, the key not
--        placed): the plugin's own "type /reload" line, as Guide.Note's main.typed.
--
--   ns.Handover.Reload(b, before)  (MINOR 2) a plain button that reloads the interface: while the
--        mouse is on `b`, one shared secure key (SecureActionButtonTemplate, "/reload" macro) lies
--        over it, so the click is the player's own /reload. before(): run in that click, right
--        before the reload (false back: no reload). Out of a fight only; b's own OnClick (keyboard,
--        a controller without Daylight UI, the key not placed) must not call ReloadUI: say "type
--        /reload" there instead. Reload(b, nil) disarms. -> true when armed.
--   ns.Handover.ReloadPad(b)  the key placed over b now, for a controller's secure A:
--        { type = "click", clickbutton = key }, or nil (in a fight, b not armed or not shown)
--   ns.Handover.ReloadOver(b)  whether the key lies over b now (tests)
--        Why: on this client addon code can never reload. C_UI.Reload (Blizzard_SharedXML/
--        InterfaceUtil.lua:1-3) is refused from addon code even inside a real mouse click
--        ([ADDON_ACTION_BLOCKED] ... 'Reload()', owner's BugGrabber 2026-12-08, from a plain
--        button's OnClick). The game's own callers are all secure code: AddonList_OnOkay
--        (Blizzard_AddOnList/AddonList.lua:613-619), the StaticPopups' OnAccept
--        (Blizzard_StaticPopup_Game/GameDialogDefs.lua:637, :724), the /reload slash command
--        (Blizzard_ChatFrameBase/Shared/SlashCommands.lua:1441-1443), key bindings
--        (Blizzard_FrameXML/Bindings_*.xml). A secure "macro" button runs its macrotext through
--        C_Macro.RunMacroText (Blizzard_FrameXML/SecureTemplates.lua:450-461), so "/reload" there
--        reaches ReloadUI from the game's own code. Daylight UI does the same (DaylightUI
--        InstallerUI.lua:696-737, Options/Widgets.lua:5617-5619, 5740-5770).
--
-- Based on Essentials BuffManners.lua:86-227 (duiGave: kept with the value, nil = default; given
-- back only once Daylight UI took the write; a re-entry guard for its own writes; AskSelfBy's
-- bounded retries, :240-266), Fishing's and Recipes' old hand-overs (a field of another addon's
-- saved settings kept in db.*Was, asked once), Gear Overlap.lua:118-266 (a value already off is
-- the player's, no rival; kept per character GUID; given back only while still off), Addon Skins
-- Core.lua:2658-2790 (ns.Handover: an `off` other than false, `ready`, nothing switched before the
-- player answered).
--
-- Shared (MINOR 3: main.typed handed to the guide; MINOR 2: Reload, ReloadPad, ReloadOver, main.reload): one global, _G.GloweyHandover; the copy with the highest MINOR provides the code
-- (lib.impl), called at the time of each call. The get/set functions live for the session in
-- lib.state.defs; the records in each owner's saved variables.
-- luacheck: read globals C_AddOns C_CVar GetCVar SetCVar InCombatLockdown C_Timer time geterrorhandler CreateFrame UIParent

local ADDON, ns = ...
local MINOR = 3

local lib = _G.GloweyHandover
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyHandover = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.defs = S.defs or {}              -- [owner][key] = { get, set, off, ready }
	S.stores = S.stores or {}          -- [owner] = table or function
	S.busy = S.busy or {}              -- [owner] = true while one of its writes runs
	S.ns = S.ns or {}                  -- [owner] = the plugin's ns (its Guide)
	S.asking = S.asking or {}          -- [owner .. "\n" .. id] = tries so far, while a retry waits
	local I = {}

	local function Secret(v)
		local f = rawget(_G, "issecretvalue")
		return f ~= nil and f(v) and true or false
	end

	local function Report(err)
		if geterrorhandler then geterrorhandler()(err) end
	end

	function I.Bind(owner, pns)
		if type(owner) == "string" and type(pns) == "table" then S.ns[owner] = pns end
	end

	function I.Use(owner, store)
		if owner == nil then return end
		S.stores[owner] = store
	end

	-- The owner's records: { took = {}, asked = {} }, or nil when there is nowhere to keep them.
	local function Store(owner)
		local s = S.stores[owner]
		local root
		if type(s) == "function" then
			local ok, r = pcall(s)
			root = ok and r or nil
		elseif type(s) == "table" then
			root = s
		elseif type(owner) == "string" then
			local db = rawget(_G, owner .. "DB")
			if type(db) ~= "table" then return nil end
			if type(db.handover) ~= "table" then db.handover = {} end
			root = db.handover
		end
		if type(root) ~= "table" then return nil end
		if type(root.took) ~= "table" then root.took = {} end
		if type(root.asked) ~= "table" then root.asked = {} end
		return root
	end
	I.Store = Store

	local function Defs(owner)
		local d = S.defs[owner]
		if not d then
			d = {}
			S.defs[owner] = d
		end
		return d
	end

	function I.Define(owner, key, spec)
		if owner == nil or key == nil or type(spec) ~= "table" then return false end
		if type(spec.get) ~= "function" or type(spec.set) ~= "function" then return false end
		Defs(owner)[key] = spec
		return true
	end

	local function Off(def)
		if def.off == nil then return false end
		return def.off
	end

	local function Ready(def)
		if type(def.ready) ~= "function" then return true end
		local ok, yes = pcall(def.ready)
		return ok and yes and true or false
	end

	-- get(): ok, value (not ok when it errors or the value is secret).
	local function Read(def)
		local ok, v = pcall(def.get)
		if not ok then
			Report(v)
			return false
		end
		if Secret(v) then return false end
		return true, v
	end

	-- set(value): true once written. The owner's own handlers hear its writes (a setting changing),
	-- and a Take or Give they start then is let be (S.busy).
	local function Write(owner, def, v)
		S.busy[owner] = true
		local ok, r = pcall(def.set, v)
		S.busy[owner] = nil
		if not ok then
			Report(r)
			return false
		end
		return r ~= false
	end

	function I.Take(owner, key, get, set, off)
		if owner == nil or key == nil or S.busy[owner] then return false end
		if type(get) == "table" then
			I.Define(owner, key, get)
		elseif type(get) == "function" then
			I.Define(owner, key, { get = get, set = set, off = off })
		end
		local def = Defs(owner)[key]
		if not def or not Ready(def) then return false end
		local store = Store(owner)
		if not store then return false end
		local ok, cur = Read(def)
		if not ok then return false end
		local offv = Off(def)
		local rec = store.took[key]
		if type(rec) == "table" then
			if cur ~= offv then Write(owner, def, offv) end
			return true
		end
		if cur == offv then return false end
		-- (Kept first, so what it was is never lost; dropped again if the write didn't go through.)
		store.took[key] = { v = cur, at = time and time() or nil }
		if Write(owner, def, offv) then return true end
		store.took[key] = nil
		return false
	end

	function I.Give(owner, key)
		if owner == nil or key == nil or S.busy[owner] then return false end
		local store = Store(owner)
		local rec = store and store.took[key]
		if rec == nil then return true end
		if type(rec) ~= "table" then
			store.took[key] = nil
			return true
		end
		local def = Defs(owner)[key]
		if not def or not Ready(def) then return false end
		if def.restore ~= "always" then
			local ok, cur = Read(def)
			local offv = Off(def)
			if ok and cur ~= nil and cur ~= offv and cur ~= rec.v then
				-- (The player set it themselves since: theirs stands.)
				store.took[key] = nil
				return true
			end
		end
		if Write(owner, def, rec.v) then
			store.took[key] = nil
			return true
		end
		return false
	end

	local function Keys(store)
		local keys = {}
		for k in pairs(store.took) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		return keys
	end

	function I.GiveAll(owner)
		local store = Store(owner)
		if not store then return 0 end
		local left = 0
		for _, k in ipairs(Keys(store)) do
			if not lib.impl.Give(owner, k) then left = left + 1 end
		end
		return left
	end

	function I.Pending(owner)
		local store = Store(owner)
		if not store then return 0, {} end
		local keys = Keys(store)
		return #keys, keys
	end

	function I.Taken(owner, key)
		local store = Store(owner)
		local rec = store and store.took[key]
		if type(rec) ~= "table" then return false end
		return true, rec.v
	end

	function I.Adopt(owner, key, was)
		local store = Store(owner)
		if not store or key == nil or store.took[key] ~= nil then return false end
		store.took[key] = { v = was, at = time and time() or nil }
		return true
	end

	-- ---------------------------------------------------------------------------------------------
	-- Specs
	-- ---------------------------------------------------------------------------------------------
	local function Loaded(addon)
		local A = C_AddOns
		if type(A) ~= "table" or type(A.IsAddOnLoaded) ~= "function" then return false end
		local ok, on = pcall(A.IsAddOnLoaded, addon)
		return ok and on and true or false
	end
	I.Loaded = Loaded

	local function Path(path)
		local t = _G
		for word in tostring(path):gmatch("[^%.]+") do
			if type(t) ~= "table" then return nil end
			t = rawget(t, word)
		end
		return type(t) == "table" and t or nil
	end

	function I.Field(addon, root, field, off)
		local function Root()
			if type(root) == "function" then
				local ok, t = pcall(root)
				return (ok and type(t) == "table") and t or nil
			end
			return Path(root)
		end
		return {
			off = off,
			ready = function() return (addon == nil or Loaded(addon)) and Root() ~= nil end,
			get = function()
				local t = Root()
				if not t then error("Handover.Field: " .. tostring(root) .. " is not there", 0) end
				return t[field]
			end,
			set = function(v)
				local t = Root()
				if not t then return false end
				t[field] = v
				return true
			end,
		}
	end

	function I.CVar(name, off)
		return {
			off = off,
			get = function()
				if type(C_CVar) == "table" and type(C_CVar.GetCVar) == "function" then return C_CVar.GetCVar(name) end
				return GetCVar(name)
			end,
			set = function(v)
				if v == nil and type(C_CVar) == "table" and type(C_CVar.GetCVarDefault) == "function" then
					v = C_CVar.GetCVarDefault(name)
				end
				if v == nil then return false end
				if type(C_CVar) == "table" and type(C_CVar.SetCVar) == "function" then return C_CVar.SetCVar(name, v) ~= false end
				return SetCVar(name, v) ~= false
			end,
		}
	end

	local function RealDui()
		local D = rawget(_G, "DaylightUI")
		if type(D) ~= "table" or type(D.API) ~= "table" or D.API.major ~= 1 then return nil end
		return D
	end

	function I.Dui(scope, path, off)
		return {
			off = off,
			ready = function()
				local D = RealDui()
				if not D then return false end
				local on = D.API.IsModuleEnabled
				if type(on) ~= "function" then return true end
				local ok, yes = pcall(on, scope)
				return ok and yes and true or false
			end,
			get = function()
				local D = RealDui()
				if not D or type(D.API.GetSetting) ~= "function" then error("Handover.Dui: no Daylight UI", 0) end
				return D.API.GetSetting(scope, path)
			end,
			set = function(v)
				local D = RealDui()
				if not D or type(D.Set) ~= "function" then return false end
				return D:Set(scope, path, v) ~= false
			end,
		}
	end

	-- ---------------------------------------------------------------------------------------------
	-- The question, asked once
	-- ---------------------------------------------------------------------------------------------
	local function Text(v)
		if type(v) == "function" then
			local ok, s = pcall(v)
			return ok and s or ""
		end
		return v
	end

	local function Asked(spec)
		if type(spec.asked) == "function" then
			local ok, yes = pcall(spec.asked)
			return ok and yes and true or false
		end
		local store = Store(spec.owner)
		return store ~= nil and store.asked[spec.id] == true
	end

	local function Mark(spec)
		if type(spec.setAsked) == "function" then
			local ok, err = pcall(spec.setAsked)
			if not ok then Report(err) end
			return
		end
		local store = Store(spec.owner)
		if store then store.asked[spec.id] = true end
	end

	-- (fn's own answer comes back: a reload's before() may say no with false.)
	local function Answer(spec, fn)
		return function(...)
			Mark(spec)
			if type(fn) == "function" then
				local ok, got = pcall(fn, ...)
				if not ok then Report(got) return nil end
				return got
			end
		end
	end

	function I.AskOnce(spec, tries)
		if type(spec) ~= "table" or spec.owner == nil or spec.id == nil or type(spec.main) ~= "table" then
			return false, "bad"
		end
		local slot = tostring(spec.owner) .. "\n" .. tostring(spec.id)
		-- (A retry already waits: it asks itself.)
		if tries == nil and S.asking[slot] then return false, "waiting" end
		S.asking[slot] = nil
		if Asked(spec) then return false, "asked" end
		if type(spec.when) == "function" then
			local ok, yes = pcall(spec.when)
			if not (ok and yes) then return false, "not now" end
		end
		local pns = S.ns[spec.owner]
		local guide = spec.guide or (type(pns) == "table" and pns.Guide)
		if type(guide) ~= "table" or type(guide.Note) ~= "function" then return false, "no guide" end
		local shown = false
		if not InCombatLockdown() then
			local other = spec.other
			local ok, up = pcall(guide.Note, Text(spec.title), Text(spec.body),
				{ spec.main[1], Answer(spec, spec.main[2]), reload = spec.main.reload == true or nil,
					typed = spec.main.reload == true and type(spec.main.typed) == "function" and spec.main.typed or nil },
				type(other) == "table" and { other[1], Answer(spec, other[2]) } or nil,
				Answer(spec, spec.onClose))
			if not ok then Report(up) end
			shown = ok and up and true or false
		end
		if shown then return true end
		tries = (tries or 0) + 1
		if tries >= (tonumber(spec.tries) or 6) or not (C_Timer and C_Timer.After) then return false, "gave up" end
		S.asking[slot] = tries
		C_Timer.After(tonumber(spec.gap) or 20, function()
			if S.asking[slot] == tries then lib.impl.AskOnce(spec, tries) end
		end)
		return false, "later"
	end

	-- ---------------------------------------------------------------------------------------------
	-- Reload from a click (MINOR 2): one secure "/reload" key over the button under the mouse
	-- ---------------------------------------------------------------------------------------------
	-- The rules Recipes' SecureOver.lua keeps: the key is UIParent's child, anchored to the screen
	-- alone at the button's place (nothing of ours is its parent or anchor, so our windows stay free
	-- in a fight), placed, shown and hidden out of a fight only, put away as the mouse leaves it, as
	-- the button hides, and at PLAYER_REGEN_DISABLED (the last moment that is allowed). It takes the
	-- left button on its release whatever the "cast on key down" setting (SecureActionButton_OnClick
	-- reads useOnKeyDown first: SecureTemplates.lua:792-811). Made at its first use, never at load.
	-- Its scripts call lib.impl at the time, so a newer copy's code runs them.
	S.reload = S.reload or {}
	local RS = S.reload
	RS.armed = RS.armed or setmetatable({}, { __mode = "k" })   -- [button] = before (or true)
	RS.hooked = RS.hooked or setmetatable({}, { __mode = "k" })

	local function Fight() return InCombatLockdown() and true or false end

	-- The covered button's own look follows the mouse being on the key (which took the mouse from it).
	local function Covered(b, on)
		if not (b and b.GetScript) then return end
		local fn = b:GetScript(on and "OnEnter" or "OnLeave")
		if not fn then return end
		RS.forwarding = true
		pcall(fn, b)
		RS.forwarding = nil
	end

	function I.ReloadAway()
		local k = RS.key
		if not k or Fight() then return end
		local b = RS.button
		RS.button, RS.pad = nil, nil
		k:ClearAllPoints()
		if k:IsShown() then k:Hide() end
		if b then Covered(b, false) end
	end

	-- A fight starts: away now, before the lockdown (PLAYER_REGEN_DISABLED fires just before it).
	function I.ReloadFight()
		local k = RS.key
		if not k then return end
		local b = RS.button
		RS.button, RS.pad = nil, nil
		k:ClearAllPoints()
		k:Hide()
		if b then Covered(b, false) end
	end

	function I.ReloadHover(_, on)
		if on then Covered(RS.button, true) else lib.impl.ReloadAway() end
	end

	function I.ReloadPress(_, script)
		local b = RS.button
		local fn = b and b.GetScript and b:GetScript(script)
		if fn then pcall(fn, b) end
	end

	-- Before the game's own click handler: the covered button must still be armed and shown (and,
	-- for a mouse click, under the mouse; a controller's A placed the key itself: ReloadPad). Then
	-- before() runs, and the macro stays "/reload" unless before() said false. Otherwise no macro.
	function I.ReloadPre(self, button)
		if Fight() then return end
		local b = RS.button
		local before = b and RS.armed[b]
		local go = button == "LeftButton" and before ~= nil and b.IsVisible and b:IsVisible()
			and (RS.pad == b or (b.IsMouseOver and b:IsMouseOver())) and true or false
		if go and type(before) == "function" then
			local ok, got = pcall(before)
			if not ok then Report(got) elseif got == false then go = false end
		end
		self:SetAttribute("macrotext", go and "/reload" or nil)
		if not go then lib.impl.ReloadAway() end
	end

	local function Key()
		if RS.key then return RS.key end
		if Fight() or type(CreateFrame) ~= "function" then return nil end
		local ok, k = pcall(CreateFrame, "Button", "GloweyReloadKey", UIParent, "SecureActionButtonTemplate")
		if not ok or type(k) ~= "table" then return nil end
		k:SetAttribute("type", "macro")
		k:SetAttribute("macrotext", "/reload")
		k:SetAttribute("useOnKeyDown", false)
		k:RegisterForClicks("LeftButtonUp")
		k:Hide()
		k:SetScript("OnEnter", function(self) lib.impl.ReloadHover(self, true) end)
		k:SetScript("OnLeave", function(self) lib.impl.ReloadHover(self, false) end)
		k:SetScript("OnMouseDown", function(self) lib.impl.ReloadPress(self, "OnMouseDown") end)
		k:SetScript("OnMouseUp", function(self) lib.impl.ReloadPress(self, "OnMouseUp") end)
		k:SetScript("PreClick", function(self, button) lib.impl.ReloadPre(self, button) end)
		k:RegisterEvent("PLAYER_REGEN_DISABLED")
		k:SetScript("OnEvent", function() lib.impl.ReloadFight() end)
		RS.key = k
		return k
	end

	-- The key over b, at b's place on the screen. Out of a fight only; true when placed.
	function I.ReloadPlace(b)
		if Fight() or not (b and RS.armed[b] ~= nil) then return false end
		if not (b.IsVisible and b:IsVisible()) or (b.IsEnabled and b:IsEnabled() == false) then return false end
		local l, bt, w, h = b:GetLeft(), b:GetBottom(), b:GetWidth(), b:GetHeight()
		if not (l and bt and w and h) or w < 4 or h < 4 then return false end
		-- (Only over what a scroll frame shows of it; not at all when most of it is scrolled out of
		-- sight: SecureOver.lua's Shown in Recipes.)
		local r, t = l + w, bt + h
		local own = b:GetEffectiveScale() or 1
		local p = b.GetParent and b:GetParent()
		while p do
			if p.GetObjectType and p:GetObjectType() == "ScrollFrame" then
				local pl, pb, pw, ph = p:GetLeft(), p:GetBottom(), p:GetWidth(), p:GetHeight()
				if pl and pb and pw and ph then
					local f = (p:GetEffectiveScale() or 1) / own
					l, bt = math.max(l, pl * f), math.max(bt, pb * f)
					r, t = math.min(r, (pl + pw) * f), math.min(t, (pb + ph) * f)
				end
			end
			p = p.GetParent and p:GetParent() or nil
		end
		if (r - l) < w * 0.5 or (t - bt) < h * 0.5 then return false end
		local k = Key()
		if not k then return false end
		if RS.button and RS.button ~= b then Covered(RS.button, false) end
		local scale = own / (UIParent:GetEffectiveScale() or 1)
		k:ClearAllPoints()
		k:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * scale, bt * scale)
		k:SetSize((r - l) * scale, (t - bt) * scale)
		k:SetFrameStrata(b:GetFrameStrata())
		k:SetFrameLevel((b:GetFrameLevel() or 1) + 5)
		k:SetAttribute("macrotext", "/reload")
		RS.button = b
		k:Show()
		return true
	end

	function I.Reload(b, before)
		if type(b) ~= "table" or type(b.HookScript) ~= "function" then return false end
		if before == nil or before == false then
			RS.armed[b] = nil
			if RS.button == b then lib.impl.ReloadAway() end
			return false
		end
		RS.armed[b] = type(before) == "function" and before or true
		if not RS.hooked[b] then
			RS.hooked[b] = true
			b:HookScript("OnEnter", function(self)
				if RS.forwarding or RS.armed[self] == nil then return end
				lib.impl.ReloadPlace(self)
			end)
			b:HookScript("OnHide", function(self)
				if RS.button == self then lib.impl.ReloadAway() end
			end)
		end
		return true
	end

	function I.ReloadPad(b)
		if not lib.impl.ReloadPlace(b) then return nil end
		RS.pad = b
		return { type = "click", clickbutton = RS.key }
	end

	function I.ReloadOver(b)
		local k = RS.key
		return k ~= nil and b ~= nil and RS.button == b and k:IsShown() and true or false
	end

	return I
end)()
end

-- ns.Handover for every plugin: each name read from the newest impl at the time of the call.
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
ns.Handover = lib.api
lib.impl.Bind(ADDON, ns)
