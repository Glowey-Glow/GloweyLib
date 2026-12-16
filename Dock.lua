-- Dock.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib): edit it there, never in
-- a plugin. Raise MINOR with any change.
--
-- One layout for every panel of ours that docks around a host window (today: the Auction House,
-- key "ah"), so they line up and never cover each other or the windows beside them:
--   * The host: Daylight UI's Auction House window (DaylightUIAuctionHouse, DaylightUI_AuctionHouse
--     Window.lua:33), else DaylightMogul's (DaylightMogulMain), else the game's AuctionHouseFrame
--     (Blizzard_AuctionHouseFrame.xml:4): the first one on screen.
--   * SIDE panes (Dock.Pane: Glowey's Gear's Upgrades for Sale): children of the host, the host's
--     full height (tops and bottoms level), flush against its side sharing one border line with it
--     (Seam), stacked outward in `order`; right first, else left. Daylight UI does the same for its
--     profession window's plugin panes (DaylightUI\Craft\Window.lua:845-885: children, edge to
--     edge, full height, in request order); this is our own code for the Auction House, which has
--     no such API.
--   * A pane that fits on no side, or would cover an OBSTACLE (we never move those), folds to its tab
--     at the host's top corner on that side; with no side at all it goes LOOSE (its owner shows it
--     where the player left it). Obstacles: every Daylight UI window on screen (FrameMade "window":
--     Windows\Frame.lua:233, its character window's header too, Character\Window.lua:121); Daylight
--     UI's fixed frames on screen (API.GetFrame: the quest tracker with the list hanging from it,
--     the minimap, the info panel, the damage and threat meters, the bags and the bank); a game
--     panel (GetUIPanel), with or without Daylight UI.
--   * EXTRAS (Dock.Extra: Glowey's Recipes' shop strip and its list) are placed by their owner,
--     against the host or Dock.Outer(key, side), and only counted in the group's box.
--   * A NEIGHBOR (Dock.Neighbor: Glowey's Recipes' profession window) is one of our own free windows:
--     while the host is up it stands beside the whole group (host + panes + extras), its top level
--     with the host's, Room.GAP (8, DaylightUI\Windows\Room.lua:16) away; right first, else left.
--     When it fits on neither side, panes fold (the highest `order` first: the owner's decision of
--     2026-12-08, Gear folds before the profession window is pushed). It goes back to its own spot
--     when the host closes, unless the player dragged it meanwhile (Dock.NeighborDragged).
--
-- WHY OUR OWN: Daylight UI's window room measures a window by its own frame only (Room.lua:28-38
-- home(): GetLeft/GetTop and goalW or GetWidth), so a pane docked outside the Auction House window
-- is invisible to it, and it slides only sideways (Room.lua:48, Feel.lua:200). We never write its
-- frames; we move only our own, and tell its room where ours went (the owner's Host.Moved).
--
-- NO POLLING. Docked panes are children of the host: they move, fade, scale and hide with it on
-- their own. The layout is worked out again only when something says it may have changed:
--   the host's OnShow / OnHide / OnDragStop / OnSizeChanged (HookScript; a protected host waits for
--     the fight's end), the neighbor's OnShow / OnHide / OnSizeChanged (ours),
--   me.Hook on Daylight UI's Win.Room.Lay (its plugin API, API 1.3: me.Hook accepts only Daylight
--     UI's own tables), one look once its slide is over (API.Speed.NORMAL),
--   Daylight UI's FrameMade (its windows, as they are made) and SettingChanged (the Auction House's
--     or the global scale), StyleChanged (the border),
--   AUCTION_HOUSE_SHOW / CLOSED, UI_SCALE_CHANGED, DISPLAY_SIZE_CHANGED, PLAYER_REGEN_ENABLED,
--   without Daylight UI only: GLOBAL_MOUSE_UP while the game's Auction House is open (a game panel
--     opened beside it),
--   and the owners' own calls (Dock.Run).
-- Nothing is placed again unless the answer changed.
--
-- A panel docked to ANOTHER window we don't place (Glowey's Recipes' Docked Pane on Daylight UI's
-- profession window, through me.AttachCraftPane, or on DaylightMogul's) is outside every window
-- room: Daylight UI's room measures its profession window without its panes (Room.lua:28-38
-- home(): the frame's width and a Win.Side panel's sideW only; Craft.PanesWidth, Craft/Window.lua:
-- 876, is read nowhere), so it lays the Auction House (or any window) flush beside the profession
-- window, under the pane. Such a panel asks Dock.Covered(rect, mine) whether it would cover a window
-- (every obstacle above, every host on screen and what is docked to it) and folds to its tab while it
-- would, as a side pane does; Dock.Watch(fn) runs fn after each look (MINOR 4).
--
-- Shared (MINOR 4: Dock.Covered, Dock.Watch; MINOR 3: a neighbor's want() and live(), Dock.NeighborSnapped; MINOR 2: Daylight UI's
-- fixed frames and, with it too, the game's panels as obstacles; MINOR 1: first):
-- one global, _G.GloweyDock; the copy with the highest MINOR provides the code
-- (lib.impl), called at the time of each call. State is in lib.state.

-- luacheck: read globals CreateFrame UIParent C_Timer

local ADDON, ns = ...
local MINOR = 4

local lib = _G.GloweyDock
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyDock = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.hosts = S.hosts or {}
	local I = {}
	local D = I

	D.GAP = 8            -- between the group and a neighbor: Daylight UI's Room.GAP (Room.lua:16)
	D.EDGE = 4           -- kept from the screen's edge (Room.EDGE, Room.lua:17)
	D.TAB_W = 14         -- a fold tab's width (Gear's)

	local function Num(v)
		if type(v) ~= "number" then return nil end
		local secret = rawget(_G, "issecretvalue")
		if secret and secret(v) then return nil end
		return v
	end

	local function Safe(fn, ...)
		if type(fn) ~= "function" then return nil end
		local ok, a, b, c, d = pcall(fn, ...)
		if not ok then
			local h = rawget(_G, "geterrorhandler")
			if h then h()(a) end
			return nil
		end
		return a, b, c, d
	end

	-- =========================================================================================
	-- Pure parts (no frames): tested offline
	-- =========================================================================================

	-- Rects are { l =, r =, t =, b = } in UIParent units (bottom-left origin).
	function D.Hits(a, b)
		return a.l < b.r - 0.5 and b.l < a.r - 0.5 and a.b < b.t - 0.5 and b.b < a.t - 0.5
	end

	function D.Union(a, b)
		if not a then return b end
		if not b then return a end
		return { l = math.min(a.l, b.l), r = math.max(a.r, b.r), t = math.max(a.t, b.t), b = math.min(a.b, b.b) }
	end

	-- The side panes laid out. input:
	--   host = rect, screen = { w, h }, seam (UIParent units: the shared border, tucked in),
	--   panes = { { id, w (UIParent units), order, sides = { "right", "left" }, folded (the
	--     player's), fold (folded by the dock) } } in order,
	--   obstacles = { rect, ... }
	-- Returns { [id] = { mode = "docked" | "tab" | "loose", side, rect, x (from the host's edge) } },
	-- and the group's outer edges { right =, left = } (UIParent units).
	function D.SolveSides(input)
		local host, sw = input.host, input.screen.w
		local seam = input.seam or 0
		local out = {}
		local edge = { right = host.r, left = host.l }
		local function free(rect)
			if rect.l < D.EDGE - 0.5 or rect.r > sw - D.EDGE + 0.5 then return false end
			for _, o in ipairs(input.obstacles or {}) do
				if D.Hits(rect, o) then return false end
			end
			return true
		end
		local function at(side, w, tuck)
			if side == "right" then
				local l = edge.right - tuck
				return { l = l, r = l + w, t = host.t, b = host.b }
			end
			local r = edge.left + tuck
			return { l = r - w, r = r, t = host.t, b = host.b }
		end
		for _, p in ipairs(input.panes or {}) do
			local sides = p.sides or { "right", "left" }
			local res
			if not (p.folded or p.fold) then
				for _, side in ipairs(sides) do
					local rect = at(side, p.w, seam)
					if free(rect) then
						res = { mode = "docked", side = side, rect = rect }
						break
					end
				end
			end
			if not res then
				-- (Folded, by the player or for want of room: its tab at the host's top corner on the
				-- first side with room for it. A tab is small: only the screen's edge counts.)
				for _, side in ipairs(sides) do
					local rect = at(side, D.TAB_W, 1)
					if rect.l >= -0.5 and rect.r <= sw + 0.5 then
						res = { mode = "tab", side = side, rect = rect, forced = not p.folded }
						break
					end
				end
			end
			res = res or { mode = "loose" }
			if res.rect then
				res.x = res.side == "right" and (res.rect.l - host.r) or (host.l - res.rect.r)
				if res.side == "right" then edge.right = res.rect.r else edge.left = res.rect.l end
			end
			out[p.id] = res
		end
		return out, edge
	end

	-- Where a neighbor `w` x `h` goes beside the group's box: right first, else left, its top level
	-- with the host's (kept on the screen). nil: it fits on neither side.
	function D.SolveNeighbor(box, hostTop, w, h, screen)
		local top = math.min(hostTop, screen.h)
		if top - h < 0 then top = math.min(screen.h, h) end
		if box.r + D.GAP + w <= screen.w - D.EDGE + 0.5 then return box.r + D.GAP, top, "right" end
		if box.l - D.GAP - w >= D.EDGE - 0.5 then return box.l - D.GAP - w, top, "left" end
		return nil
	end

	-- The whole: the panes, and the neighbor's room (folding panes, the highest order first, until
	-- it fits). extra: the rect of what else is docked (the extras), or nil. Returns the panes'
	-- answer and the neighbor's spot (x, top, side) or nil.
	function D.Solve(input)
		local panes = input.panes or {}
		local function box(edge)
			local b = { l = edge.left, r = edge.right, t = input.host.t, b = input.host.b }
			return D.Union(b, input.extra)
		end
		local res, edge = D.SolveSides(input)
		local n = input.neighbor
		if not n then return res, nil end
		local x, top, side = D.SolveNeighbor(box(edge), input.host.t, n.w, n.h, input.screen)
		local i = #panes
		while not x and i >= 1 do
			local p = panes[i]
			if res[p.id] and res[p.id].mode == "docked" then
				p.fold = true
				res, edge = D.SolveSides(input)
				x, top, side = D.SolveNeighbor(box(edge), input.host.t, n.w, n.h, input.screen)
			end
			i = i - 1
		end
		return res, x and { x = x, top = top, side = side } or nil
	end

	-- =========================================================================================
	-- Frames
	-- =========================================================================================

	local function Visible(f, anyAlpha)
		if type(f) ~= "table" or type(f.IsVisible) ~= "function" then return false end
		local ok, v = pcall(f.IsVisible, f)
		if not ok or not v then return false end
		if not anyAlpha and type(f.GetEffectiveAlpha) == "function" then
			local a = Num(f:GetEffectiveAlpha())
			if a and a < 0.05 then return false end
		end
		local l = Num(f:GetLeft())
		return l ~= nil and l > -200
	end

	-- A frame's rect in UIParent units, or nil.
	function D.RectOf(f)
		if type(f) ~= "table" or type(f.GetLeft) ~= "function" then return nil end
		local ok, l, r, t, b, k, h = pcall(function()
			return f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom(), f:GetEffectiveScale(), f:GetHeight()
		end)
		if not ok then return nil end
		l, r, t, b, k, h = Num(l), Num(r), Num(t), Num(b), Num(k), Num(h)
		-- (A frame that answers its top and height but not its bottom: the stand-ins of older tests.)
		if not b and t and h then b = t - h end
		local ui = Num(UIParent:GetEffectiveScale())
		if not (l and r and t and b and k and ui and ui > 0) then return nil end
		k = k / ui
		return { l = l * k, r = r * k, t = t * k, b = b * k }
	end

	local function Dui()
		local d = rawget(_G, "DaylightUI")
		return type(d) == "table" and type(d.API) == "table" and d or nil
	end

	-- Whether a frame wears Daylight UI's shell with a border (Style.GetShell, not part of its API:
	-- read guarded, never called to change anything, as Daylight UI's own threat meter asks it of its
	-- host, DaylightUI_InfoPanel/ThreatMeter.lua:458). nil: can't be asked.
	local function Shelled(frame)
		local d = Dui()
		local style = d and rawget(d, "Style")
		local get = type(style) == "table" and style.GetShell
		if type(get) ~= "function" then return nil end
		local ok, shell = pcall(get, frame)
		if not ok then return nil end
		if type(shell) ~= "table" then return false end
		return not (type(shell.opts) == "table" and shell.opts.noBorder == true)
	end

	-- How far a piece tucks into a host in Daylight UI's shell so the two share one border line,
	-- in the host's own units: the border's thickness (the host's own, Style.BorderPx, else the
	-- "general" borderPx setting, DaylightUI/DB.lua:52), in screen pixels (768 / the screen's
	-- height at scale 1: DaylightUI/Pixel.lua:11-28). 0 for a frame with no such shell. (Moved here
	-- from Glowey's Recipes' Shop.lua.)
	function D.Seam(host, kind)
		if type(host) ~= "table" then return 0 end
		local shelled = Shelled(host)
		if shelled == nil then shelled = kind == "daylight" end
		if not shelled then return 0 end
		local d = Dui()
		if not d then return 0 end
		local px
		local style = rawget(d, "Style")
		local own = type(style) == "table" and style.BorderPx
		if type(own) == "function" then
			local got, value = pcall(own, host)
			if got and type(value) == "number" then px = value end
		end
		if px == nil and type(d.API.GetSetting) == "function" then
			local ok, value = pcall(d.API.GetSetting, "general", "borderPx")
			if ok then px = value end
		end
		if type(px) ~= "number" or px <= 0 then return 0 end
		local height
		local size = rawget(_G, "GetPhysicalScreenSize")
		if type(size) == "function" then
			local _, h = size()
			height = h
		end
		if type(height) ~= "number" or height <= 0 then return 0 end
		local scale = Num(host:GetEffectiveScale())
		if not scale or scale <= 0 then return 0 end
		return px * 768 / height / scale
	end

	-- The host candidates, in order: the first on screen is the host.
	local CANDIDATES = {
		ah = {
			{ function() return rawget(_G, "DaylightMogulMain") end, "daylight", "mogul" },
			{ function() return rawget(_G, "DaylightUIAuctionHouse") end, "daylight", "dui", true },
			{ function() return rawget(_G, "AuctionHouseFrame") end, "game", "game" },
		},
	}

	local function H(key)
		local h = S.hosts[key]
		if not h then
			h = { key = key, panes = {}, extras = {}, neighbors = {}, listeners = {},
				hooked = setmetatable({}, { __mode = "k" }), sig = nil }
			S.hosts[key] = h
		end
		return h
	end

	-- The host on screen: frame, kind ("daylight" | "game"), which ("mogul" | "dui" | "game").
	function D.Resolve(key)
		for _, c in ipairs(CANDIDATES[key] or {}) do
			local ok, f = pcall(c[1])
			if ok and f and Visible(f, c[4]) then return f, c[2], c[3] end
		end
		return nil
	end

	-- Daylight UI's windows (FrameMade "window", replayed for the ones made before), its fixed frames
	-- (FIXED) and the game's managed panels: what a pane must not cover.
	S.duiWindows = S.duiWindows or setmetatable({}, { __mode = "k" })
	-- Daylight UI's frames by their fixed names (API.GetFrame, API 1.7; DaylightUI\API.lua:1102-1118),
	-- each with what hangs from it: the quest tracker's holder is a 226 x 160 handle and its list
	-- hangs from its top (DaylightUI_Quests\Tracker.lua:19, :342-349), so its shown children count.
	D.FIXED = { "questtracker", "minimap", "infopanel", "meter", "threat", "bags", "bank" }
	local function FixedRect(f)
		if not Visible(f, true) then return nil end
		local r = D.RectOf(f)
		if type(f.GetChildren) == "function" then
			local ok, kids = pcall(function() return { f:GetChildren() } end)
			for _, c in ipairs(ok and kids or {}) do
				if Visible(c, true) then
					local cr = D.RectOf(c)
					if cr and cr.t - cr.b > 2 and cr.r - cr.l > 2 then r = D.Union(r, cr) end
				end
			end
		end
		return r
	end
	D.FixedRect = FixedRect
	local function Obstacles(h, host)
		local out = {}
		local mine = {}
		for _, p in ipairs(h.panes) do
			if p.frame then mine[p.frame] = true end
			if p.tab then mine[p.tab] = true end
		end
		for _, e in ipairs(h.extras) do mine[e] = true end
		for _, n in ipairs(h.neighbors) do mine[n.frame] = true end
		local function add(f)
			if f and f ~= host and not mine[f] and Visible(f) then
				local r = D.RectOf(f)
				if r then out[#out + 1] = r end
			end
		end
		for f in pairs(S.duiWindows) do add(f) end
		local d = Dui()
		local get = d and d.API.GetFrame
		if type(get) == "function" then
			for _, name in ipairs(D.FIXED) do
				local ok, f = pcall(get, name)
				if ok and type(f) == "table" and f ~= host and not mine[f] then
					local r = FixedRect(f)
					if r then out[#out + 1] = r end
				end
			end
		end
		-- (With Daylight UI too: a game panel it leaves to the game. Its parked ones are not shown.)
		local panel = rawget(_G, "GetUIPanel")
		if type(panel) == "function" then
			for _, area in ipairs({ "left", "center", "right", "doublewide" }) do
				local ok, f = pcall(panel, area)
				if ok then add(f) end
			end
		end
		return out
	end

	-- MINOR 4: whether `rect` (UIParent units) would cover a window: Daylight UI's windows and fixed
	-- frames on screen, the game's panels, every host on screen with its panes, tabs, extras and
	-- neighbors. `mine`: frames left out ([frame] = true: the asker's own, the window it hangs on).
	-- -> true, and the rect it hits first.
	function D.Covered(rect, mine)
		if type(rect) ~= "table" then return false end
		mine = type(mine) == "table" and mine or {}
		local function hit(f, fixed)
			if type(f) ~= "table" or mine[f] then return nil end
			local r
			if fixed then r = FixedRect(f) elseif Visible(f) then r = D.RectOf(f) end
			if r and D.Hits(rect, r) then return r end
			return nil
		end
		for f in pairs(S.duiWindows) do
			local r = hit(f)
			if r then return true, r end
		end
		local d = Dui()
		local get = d and d.API.GetFrame
		if type(get) == "function" then
			for _, name in ipairs(D.FIXED) do
				local ok, f = pcall(get, name)
				local r = ok and hit(f, true)
				if r then return true, r end
			end
		end
		local panel = rawget(_G, "GetUIPanel")
		if type(panel) == "function" then
			for _, area in ipairs({ "left", "center", "right", "doublewide" }) do
				local ok, f = pcall(panel, area)
				local r = ok and hit(f)
				if r then return true, r end
			end
		end
		for _, h in pairs(S.hosts) do
			local list = { h.host }
			for _, p in ipairs(h.panes) do list[#list + 1] = p.frame list[#list + 1] = p.tab end
			for _, e in ipairs(h.extras) do list[#list + 1] = e end
			for _, n in ipairs(h.neighbors) do list[#list + 1] = n.frame end
			for _, f in ipairs(list) do
				local r = hit(f)
				if r then return true, r end
			end
		end
		return false
	end

	-- MINOR 4: fn() after every look (each Dock.Run, so the Auction House opening or closing, Daylight
	-- UI's window room laying out, a scale or border change), for a panel that asks Dock.Covered.
	S.watchers = S.watchers or {}
	function D.Watch(fn, me)
		if type(fn) ~= "function" then return end
		D.Setup(me)
		for _, w in ipairs(S.watchers) do if w == fn then return end end
		S.watchers[#S.watchers + 1] = fn
	end
	function D.Watched()
		for _, fn in ipairs(S.watchers) do Safe(fn) end
	end

	-- Our frame under `parent`; true when it moved. (Back on UIParent: MEDIUM, as made.)
	function D.Adopt(frame, parent)
		if type(frame) ~= "table" or type(frame.SetParent) ~= "function" or frame:GetParent() == parent then return false end
		frame:SetParent(parent)
		if parent == UIParent then frame:SetFrameStrata("MEDIUM") end
		return true
	end

	-- The frame on the outer edge of the docked column on a side (the host when nothing is docked
	-- there): what an extra placed beside the group hangs from.
	function D.Outer(key, side)
		local h = S.hosts[key]
		local host = h and h.host
		if not host then return nil end
		local best, far
		for _, p in ipairs(h.panes) do
			local r = p.res
			if r and r.mode == "docked" and r.side == side and p.frame and p.frame:IsShown() then
				local d = r.rect and (side == "right" and r.rect.r or -r.rect.l)
				if d and (not far or d > far) then best, far = p.frame, d end
			end
		end
		return best or host
	end

	-- The group's box: the host and everything docked to it that is shown (UIParent units).
	function D.Box(key)
		local h = S.hosts[key]
		local host = h and h.host
		if not host then return nil end
		local box = D.RectOf(host)
		if not box then return nil end
		for _, p in ipairs(h.panes) do
			for _, f in ipairs({ p.frame, p.tab }) do
				if f and f:IsShown() and f:GetParent() == host then box = D.Union(box, D.RectOf(f)) end
			end
		end
		for _, e in ipairs(h.extras) do
			if Visible(e, true) then box = D.Union(box, D.RectOf(e)) end
		end
		return box
	end

	function D.HostOf(key)
		local h = S.hosts[key]
		if not h or not h.host then return nil end
		return h.host, h.kind, h.which
	end

	-- -----------------------------------------------------------------------------------------
	-- Placing
	-- -----------------------------------------------------------------------------------------

	local function Place(h, p, res, host, k, hostH)
		p.res = res
		local f, tab = p.frame, p.tab
		local ol, or_, ot, ob = 0, 0, 0, 0
		if p.outset then ol, or_, ot, ob = Safe(p.outset, f) end
		ol, or_, ot, ob = ol or 0, or_ or 0, ot or 0, ob or 0
		if res.mode == "docked" or res.mode == "tab" then
			D.Adopt(f, host)
			if tab then D.Adopt(tab, host) end
			-- (In the host's own units: a child of it at scale 1.)
			local x = (res.x or 0) / k
			res.h = math.max(1, hostH - ot - ob)
			if res.mode == "docked" then
				f:ClearAllPoints()
				if res.side == "right" then
					f:SetPoint("TOPLEFT", host, "TOPRIGHT", x + ol, -ot)
				else
					f:SetPoint("TOPRIGHT", host, "TOPLEFT", -x - or_, -ot)
				end
				f:SetHeight(res.h)
			end
			if tab then
				-- (The fold tab at the top corner on the side it is built off: on the pane's outer
				-- edge while it is out, on the host's corner while folded.)
				tab:ClearAllPoints()
				if res.mode == "docked" then
					if res.side == "right" then
						tab:SetPoint("TOPLEFT", f, "TOPRIGHT", or_ - 1, -12)
					else
						tab:SetPoint("TOPRIGHT", f, "TOPLEFT", 1 - ol, -12)
					end
				elseif res.side == "right" then
					tab:SetPoint("TOPLEFT", host, "TOPRIGHT", x - 1, -12)
				else
					tab:SetPoint("TOPRIGHT", host, "TOPLEFT", 1 - x, -12)
				end
			end
		end
		res.host, res.kind = host, h.kind
		Safe(p.placed, res)
	end

	local function NoHost(h)
		for _, p in ipairs(h.panes) do
			p.res = { mode = "none" }
			Safe(p.placed, p.res)
		end
		for _, n in ipairs(h.neighbors) do
			local was = n.snapped and not n.dragged
			n.snapped, n.dragged, n.at = nil, nil, nil
			if was then Safe(n.restore) end
		end
		for _, fn in ipairs(h.listeners) do Safe(fn, nil) end
	end

	local Hook

	-- A neighbor moved beside the group, once the window room's slide is over (a move in its middle
	-- would be carried on by the slide: DaylightUI\Windows\Feel.lua:116-127, the new anchor becomes
	-- its rest and the slide's offset is added to it).
	local function PlaceNeighbor(_, n, spot)
		if not spot or n.dragged or not D.NeighborWanted(n) then return end
		local r = D.RectOf(n.frame)
		if r and math.abs(r.l - spot.x) < 0.5 and math.abs(r.t - spot.top) < 0.5 then
			n.snapped = true
			return
		end
		n.snapped = true
		Safe(n.move, spot.x, spot.top)
	end

	-- The layout worked out and applied, then the watchers told (MINOR 4: Dock.Watch).
	-- force: placed again even when nothing read changed.
	function D.Run(key, force)
		D.RunHost(key, force)
		D.Watched()
	end
	function D.RunHost(key, force)
		local h = S.hosts[key]
		if not h then return end
		local host, kind, which = D.Resolve(key)
		if host ~= h.host then
			h.host, h.kind, h.which = host, kind, which
			force = true
			if host then Hook(h, host) end
		end
		if not host then
			if h.had then
				h.had = false
				NoHost(h)
			elseif force then
				for _, p in ipairs(h.panes) do
					p.res = { mode = "none" }
					Safe(p.placed, p.res)
				end
			end
			h.sig = nil
			return
		end
		h.had = true
		local hrect = D.RectOf(host)
		local hostK = Num(host:GetEffectiveScale())
		local ui = Num(UIParent:GetEffectiveScale())
		local sw, sh = Num(UIParent:GetWidth()), Num(UIParent:GetHeight())
		local hostH = Num(host:GetHeight())
		if not (hrect and hostK and ui and ui > 0 and sw and sh and hostH) then return end
		local k = hostK / ui
		local seam = D.Seam(host, kind)
		local panes, wanted = {}, {}
		for _, p in ipairs(h.panes) do
			local want = Safe(p.want) and (not p.accept or Safe(p.accept, host, which))
			if want then
				local folded = Safe(p.folded) and true or false
				panes[#panes + 1] = { id = p.id, w = (tonumber(type(p.width) == "function" and Safe(p.width) or p.width) or 0) * k, order = p.order or 0,
					sides = p.sides, folded = folded }
				wanted[p.id] = p
			end
		end
		table.sort(panes, function(a, b) return a.order < b.order end)
		local neighbor
		for _, n in ipairs(h.neighbors) do
			-- (MINOR 3: a neighbor its owner doesn't want beside the host now (Recipes' Floating) is
			-- left out of the solve, so no pane folds for it, and goes back to its own spot if it was
			-- snapped and not dragged, as when the host closes.)
			if not D.NeighborWanted(n) then
				D.Unsnap(n)
			elseif not neighbor and not n.dragged and Visible(n.frame, true) then
				local r = D.RectOf(n.frame)
				if r then
					neighbor = { w = r.r - r.l, h = r.t - r.b, n = n }
				end
			end
		end
		local extra
		for _, e in ipairs(h.extras) do
			if Visible(e, true) then extra = D.Union(extra, D.RectOf(e)) end
		end
		local input = { host = hrect, screen = { w = sw, h = sh }, seam = seam * k, panes = panes,
			obstacles = Obstacles(h, host), neighbor = neighbor, extra = extra }
		local res = D.Solve(input)
		-- (Nothing read changed: nothing placed again.)
		local parts = { tostring(host), hrect.l, hrect.r, hrect.t, hrect.b, k, sw, sh, seam, hostH }
		for _, pp in ipairs(panes) do
			local r = res[pp.id]
			parts[#parts + 1] = pp.id .. ":" .. r.mode .. ":" .. tostring(r.side) .. ":" .. tostring(r.x) .. ":" .. pp.w
		end
		local sig = table.concat(parts, "|")
		if force or sig ~= h.sig then
			h.sig = sig
			for _, p in ipairs(h.panes) do
				if wanted[p.id] then
					Place(h, p, res[p.id], host, k, hostH)
				elseif not p.res or p.res.mode ~= "none" then
					p.res = { mode = "none", host = host, kind = kind }
					Safe(p.placed, p.res)
				end
			end
			for _, fn in ipairs(h.listeners) do Safe(fn, host) end
		end
		if neighbor then
			-- (The box again, read off the frames now placed: the extras placed by their owners.)
			local box = D.Box(key)
			if box then
				local x, top, side = D.SolveNeighbor(box, hrect.t, neighbor.w, neighbor.h, input.screen)
				local n = neighbor.n
				local s = x and { x = x, top = top, side = side } or nil
				if S.roomHooked and not h.settled then
					-- (Daylight UI's room may be sliding windows now: after its slide.)
					D.After(h, function() PlaceNeighbor(h, n, s and D.Recheck(key, n) or nil) end)
				else
					PlaceNeighbor(h, n, s)
				end
			end
		end
	end

	-- The neighbor's spot read again (after a slide, things may have moved).
	function D.Recheck(key, n)
		local h = S.hosts[key]
		if not h or not h.host or not Visible(n.frame, true) then return nil end
		local box, hrect, nr = D.Box(key), D.RectOf(h.host), D.RectOf(n.frame)
		local sw, sh = Num(UIParent:GetWidth()), Num(UIParent:GetHeight())
		if not (box and hrect and nr and sw and sh) then return nil end
		local x, top, side = D.SolveNeighbor(box, hrect.t, nr.r - nr.l, nr.t - nr.b, { w = sw, h = sh })
		return x and { x = x, top = top, side = side } or nil
	end

	-- One look once Daylight UI's slide is over (API.Speed.NORMAL, DaylightUI\API.lua:1587).
	function D.After(h, fn)
		h.afterN = (h.afterN or 0) + 1
		local n = h.afterN
		local d = Dui()
		local sp = d and type(d.API.Speed) == "table" and d.API.Speed or nil
		local dur = sp and tonumber(sp.NORMAL) or 0.2
		C_Timer.After(math.min(1, math.max(0, dur)) + 0.05, function()
			if n ~= h.afterN then return end
			h.settled = true
			Safe(fn)
			h.settled = false
		end)
	end

	-- A look now and one a frame later (a script runs before the window's own code is done).
	function D.Look(key)
		local h = S.hosts[key]
		-- (No such host registered: the watchers still look, MINOR 4.)
		if not h then Safe(D.Watched) return end
		Safe(D.Run, key)
		if h.soon then return end
		h.soon = true
		C_Timer.After(0, function()
			h.soon = false
			Safe(D.Run, key)
		end)
	end

	-- A protected frame can't take a script hook in a fight (2026-11-28): hooked once it is over.
	local function Locked(f)
		local lockdown = rawget(_G, "InCombatLockdown")
		local inCombat = type(lockdown) == "function" and lockdown()
		if not inCombat then return false end
		if type(f.IsProtected) ~= "function" then return true end
		local ok, p, explicit = pcall(f.IsProtected, f)
		if not ok then return true end
		local secret = rawget(_G, "issecretvalue")
		if secret and (secret(p) or secret(explicit)) then return true end
		return p == true or explicit == true
	end

	Hook = function(h, f)
		if type(f) ~= "table" or h.hooked[f] or type(f.HookScript) ~= "function" then return end
		if Locked(f) then return end
		h.hooked[f] = true
		local key = h.key
		for _, script in ipairs({ "OnShow", "OnHide", "OnDragStop", "OnSizeChanged" }) do
			pcall(f.HookScript, f, script, function() lib.impl.Look(key) end)
		end
	end

	-- Every known host hooked as it comes to be (the game's is load-on-demand).
	function D.HookAll(key)
		local h = S.hosts[key]
		if not h then return end
		for _, c in ipairs(CANDIDATES[key] or {}) do
			local ok, f = pcall(c[1])
			if ok and f then Hook(h, f) end
		end
		D.HookRoom()
	end

	-- Daylight UI's window room laid its windows out again: one look at every host once the slide
	-- is over. me.Hook (API 1.3) takes only Daylight UI's own tables; Win.Room is one (DaylightUI.Win,
	-- core; read as in Daylight UI 2.8). A Daylight UI without it gets the other looks only.
	function D.HookRoom()
		if S.roomHooked then return end
		local d = Dui()
		local me = S.me
		local W = d and rawget(d, "Win")
		local R = type(W) == "table" and rawget(W, "Room") or nil
		local hook = type(me) == "table" and me.Hook or nil
		if type(R) ~= "table" or type(R.Lay) ~= "function" or type(hook) ~= "function" then return end
		S.roomHooked = true
		pcall(hook, R, "Lay", function() lib.impl.RoomLaid() end)
	end

	-- Daylight UI's room laid its windows out: a look at every host once the slide is over, and the
	-- watchers then (MINOR 4: also with no host, a window beside Daylight UI's profession window).
	S.roomLook = S.roomLook or { key = "~room" }
	function D.RoomLaid()
		for key, h in pairs(S.hosts) do
			if h.host or h.had then D.After(h, function() lib.impl.Run(key) end) end
		end
		if #S.watchers > 0 then D.After(S.roomLook, function() lib.impl.Watched() end) end
	end

	-- Daylight UI's own hooks, through the plugin's `me` (the first plugin to give one).
	function D.Listen()
		if S.listening then return end
		local d = Dui()
		local me = S.me
		if not d or type(me) ~= "table" or type(me.On) ~= "function" then return end
		S.listening = true
		local function all() for key in pairs(S.hosts) do lib.impl.Look(key) end end
		pcall(me.On, "FrameMade", function(kind, frame)
			if kind == "window" and type(frame) == "table" then
				S.duiWindows[frame] = true
				if type(frame.HookScript) == "function" and not Locked(frame) then
					-- (Shown or hidden beside the host: a look. Its own room's Lay usually says so first.)
					pcall(frame.HookScript, frame, "OnHide", function() lib.impl.Look("ah") end)
				end
			end
		end)
		pcall(me.On, "SettingChanged", function(scope, path)
			if (scope == "AuctionHouse" and path == "scale") or (scope == "general" and (path == "scale" or path == "borderPx")) then
				C_Timer.After(0, all)
			end
		end)
		pcall(me.On, "StyleChanged", function() C_Timer.After(0, all) end)
	end

	-- The events, on one frame (made by the first plugin to load).
	function D.Events()
		if S.events then return end
		local ev = CreateFrame("Frame")
		S.events = ev
		for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "UI_SCALE_CHANGED",
			"DISPLAY_SIZE_CHANGED", "PLAYER_REGEN_ENABLED" }) do
			pcall(ev.RegisterEvent, ev, e)
		end
		ev:SetScript("OnEvent", function(self, event) lib.impl.OnEvent(self, event) end)
	end

	function D.OnEvent(ev, event)
		if event == "AUCTION_HOUSE_SHOW" then
			D.HookAll("ah")
			-- (The windows build and fade in after the event: a look now and two one-shots.)
			D.Look("ah")
			C_Timer.After(0.3, function() lib.impl.Look("ah") end)
			-- (Without Daylight UI, a game panel opened beside the Auction House says nothing: a mouse
			-- button let go, only while it is open.)
			if not Dui() then pcall(ev.RegisterEvent, ev, "GLOBAL_MOUSE_UP") end
		elseif event == "AUCTION_HOUSE_CLOSED" then
			pcall(ev.UnregisterEvent, ev, "GLOBAL_MOUSE_UP")
			C_Timer.After(0, function() lib.impl.Run("ah") end)
		elseif event == "PLAYER_REGEN_ENABLED" then
			for key in pairs(S.hosts) do D.HookAll(key) end
		elseif event == "GLOBAL_MOUSE_UP" then
			C_Timer.After(0, function() lib.impl.Run("ah") end)
		else
			C_Timer.After(0, function() for key in pairs(S.hosts) do lib.impl.Run(key) end end)
		end
	end

	-- -----------------------------------------------------------------------------------------
	-- Registering
	-- -----------------------------------------------------------------------------------------

	function D.Setup(me)
		if type(me) == "table" and not S.me then S.me = me end
		D.Events()
		D.Listen()
		D.HookRoom()
	end

	-- A side pane. spec: id, frame, tab, width (host units: a number or a function), order, sides,
	-- want() (true while it should be beside the host: the owner's dock setting), folded() (the
	-- player's fold), accept(host, which) (false: not this host), outset(frame) -> l, r, t, b (how
	-- far the frame's own art reaches past it), placed(res): res.mode "docked" | "tab" | "loose" |
	-- "none" (no host), res.side, res.forced (folded for room), res.h (its height, host units),
	-- res.host. me: the plugin's Daylight UI handle (me.Hook, me.On), or nil.
	function D.Pane(key, spec, me)
		D.Setup(me)
		local h = H(key)
		for i, p in ipairs(h.panes) do
			if p.id == spec.id then h.panes[i] = spec return spec end
		end
		h.panes[#h.panes + 1] = spec
		D.HookAll(key)
		return spec
	end

	-- A frame of ours placed by its owner against the host (or Dock.Outer): counted in the box.
	function D.Extra(key, frame, me)
		D.Setup(me)
		local h = H(key)
		for _, e in ipairs(h.extras) do if e == frame then return end end
		h.extras[#h.extras + 1] = frame
		D.HookAll(key)
	end

	-- After the layout is placed (or the host went: host nil), fn(host).
	function D.OnPlaced(key, fn, me)
		D.Setup(me)
		local h = H(key)
		h.listeners[#h.listeners + 1] = fn
	end

	-- One of our free windows that stands beside the group while the host is up. spec: frame,
	-- move(x, top) (UIParent units: its top-left corner; the owner anchors it and tells the room),
	-- restore() (back to its own spot),
	-- want() (MINOR 3, optional: false while it should not stand beside the host, the owner's
	--   "Floating"; only false: nil, an answer not made yet, counts as wanted. It is then left out
	--   of the solve, so no pane folds for it, and put back by restore() if it was snapped and not
	--   dragged (marked unsnapped first, so restore() may call Dock.Run). Asked at every look. The
	--   owner calls Dock.Run(key, true) when its answer changes),
	-- live() (MINOR 3, optional: true while the owner is resizing it by hand, a grip drag: its size
	--   changes are not looked at, one look per pixel being a full solve. The owner calls
	--   Dock.Look(key) once when the drag ends).
	-- An older Dock (MINOR 2) reads neither: the neighbor then snaps and is solved as before.
	function D.Neighbor(key, spec, me)
		D.Setup(me)
		local h = H(key)
		for _, n in ipairs(h.neighbors) do if n.frame == spec.frame then return n end end
		h.neighbors[#h.neighbors + 1] = spec
		local f = spec.frame
		if type(f) == "table" and type(f.HookScript) == "function" then
			-- (Each through the newest impl at the time it fires: NeighborScript.)
			for _, script in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
				f:HookScript(script, function(self) lib.impl.NeighborScript(key, spec, script, self) end)
			end
		end
		D.HookAll(key)
		return spec
	end

	-- A neighbor's own script (Neighbor's hooks).
	function D.NeighborScript(key, spec, script, self)
		local h = S.hosts[key]
		if not h then return end
		if script == "OnHide" then
			-- (Hidden with UIParent, Alt+Z: it still says it's shown, nothing changes.)
			if self:IsShown() then return end
			-- (Shut while beside the host: back at its own spot, where its next opening is.)
			D.Unsnap(spec)
		elseif script == "OnSizeChanged" then
			-- (Resized by hand: one look when the drag ends, the owner's Dock.Look.)
			if type(spec.live) == "function" and D.NeighborAsk(spec, "live") then return end
			-- (Not wanted beside the host: its size is nothing to the group.)
			if not D.NeighborWanted(spec) then return end
		end
		if h.host then lib.impl.Look(key) end
	end

	-- A neighbor leaves the host's side: back home by its owner's restore() if the dock put it there
	-- (snapped, not dragged since). Marked unsnapped first, so a restore() that runs Dock.Run at
	-- once finds nothing left to restore (it would restore again, and again).
	function D.Unsnap(n)
		local was = n.snapped and not n.dragged
		n.snapped = nil
		if was then Safe(n.restore) end
	end

	-- Whether the owner wants the neighbor beside the host now (no want(): always). Only a want()
	-- that answers false leaves it out: nil (no answer yet, a fresh character's setting) keeps the
	-- default, beside the host, and so does a want() that errors (the old behavior).
	function D.NeighborWanted(n)
		if type(n) ~= "table" or type(n.want) ~= "function" then return true end
		local yes, failed = D.NeighborAsk(n, "want")
		if failed then return true end
		return yes ~= false
	end

	-- An owner's question to a neighbor (want, live), asked at every look and every size change:
	-- one that errors is reported once per neighbor and question, not at each look (a drag's
	-- every pixel). -> its answer, or nil, true when it errored.
	function D.NeighborAsk(n, field)
		local ok, yes = pcall(n[field])
		if ok then return yes end
		local seen = rawget(n, "askFailed")
		if type(seen) ~= "table" then
			seen = {}
			n.askFailed = seen
		end
		if not seen[field] then
			seen[field] = true
			local eh = rawget(_G, "geterrorhandler")
			if eh then eh()(yes) end
		end
		return nil, true
	end

	-- True while that neighbor stands snapped beside the host (placed there by the dock and not
	-- dragged since): its spot now is not its home, so the owner must not save it as one.
	function D.NeighborSnapped(key, frame)
		local h = S.hosts[key]
		if not h then return false end
		for _, n in ipairs(h.neighbors) do
			if n.frame == frame then return (n.snapped and not n.dragged) and true or false end
		end
		return false
	end

	-- The player dragged the neighbor: it stays where they put it until the host closes.
	function D.NeighborDragged(key, frame)
		local h = S.hosts[key]
		if not h or not h.host then return end
		for _, n in ipairs(h.neighbors) do
			if n.frame == frame then
				n.dragged = true
				n.snapped = nil
			end
		end
	end

	return I
end)()
end

-- ns.Dock for every plugin: each name read from the newest impl at the time of the call.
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
ns.Dock = lib.api
