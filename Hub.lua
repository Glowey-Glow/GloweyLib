-- Hub.lua: part of GloweyLib, embedded in each of Glowey's plugins (Libs\GloweyLib). Older releases
-- carry their own copy (MINOR 1): the copy with the highest MINOR provides the code
-- (_G.GloweyHub.impl), so raise MINOR with any change, and keep equal MINORs identical.
-- MINOR 2: the member list is open. I.MEMBERS keeps the plugins named before; any other addon joins
-- with ns.Hub.Register(addon) (each plugin embedding this file is registered as it loads), or,
-- counted before it loads, with "## X-Glowey-Hub: 1" in its .toc. The fold counts the plugins that
-- joined, not the ones on: a lone plugin keeps its own section, and both fold as the second joins.
-- MINOR 3: the search watch wraps OptionsPanel.Search through Daylight UI's plugin API (me.Wrap, as
-- "GloweyHub"), never hooksecurefunc; a Daylight UI without me.Wrap (API before 1.3) gets no watch.
-- A wrap, not an after-hook: Search draws its results before it returns, so the folded pages must
-- be listed before it runs, or a query pasted (or the first two letters typed) finds none of them.
-- Also MINOR 3: each plugin's overview ends with a button to the "Overlaps With Other Addons" window
-- (Clash.lua's HubItem) while a plugin carrying Clash.lua is loaded.
-- MINOR 4: a description with a keyword in gold is searched without its color codes too
-- (I.PlainSearch, run as each plugin joins).
-- MINOR 5: Daylight UI 3.0's Home search (Options.Search) and its hits (OptionsPanel.OpenResult) list
-- and open the folded pages too: each wrapped (me.Wrap) to count as a search for that one call.
-- MINOR 6: ns.Hub.Path(name, page): the way to a plugin's settings in Daylight UI's options, in the
-- player's language, for text that sends a player there (I.Path).
-- Also MINOR 6: no fold on a Daylight UI whose API is 1.30 or newer (3.0.1 and later). There every
-- page of a plugin goes in the plugin's own section whatever section it asks for (API.md:874-876
-- "Since 1.30 ... lands in your section instead"; Options/Registry.lua:250-252 addPage sets
-- page.section = Options.PluginSection(owner).id; Plugins.lua Adopt no longer sets mod.section), so
-- a fold only hid each plugin's pages behind its overview row and registered an empty "Glowey's"
-- plugin. Each plugin now joins as a lone one does: its own section, its own pages (I.Forced).
--
-- With Daylight UI loaded (API before 1.30: MINOR 6) and two or more of these plugins joined (loaded
-- with pages), their sections on the options window's rail fold into one: "Glowey's". Its page list has a row for each
-- plugin (an overview with a button for each of its pages). Picking a plugin opens its pages
-- under it and closes the one open before. While the player searches, every page is listed, so
-- search finds them all.
--
-- Each plugin still registers itself (DaylightUI:RegisterPlugin), so General > Plugins, its setup
-- guide and its saved settings stay its own; only its pages move. That uses what Daylight UI's
-- RegisterModule passes on to its options registry, beyond its API.md: a module's `section` and
-- `pageOrder` (Plugins.lua Adopt), and a page's `hidden` and `onShow` (Options/Registry.lua
-- RegisterModule, pageShown; Options/Panel.lua Show). Were a later Daylight UI to stop passing them
-- on, each plugin's pages show in its own section again, or all of them unfolded in the hub: never
-- an error. The search watch is a wrap on Daylight UI's OptionsPanel.Search (me.Wrap: API.md
-- "Daylight UI's internals"; OptionsPanel is a table of the core's own), after type checks.
--
-- Without Daylight UI (or with only one of them on) nothing here changes anything: Join registers
-- the plugin and its module the way it always did.

-- luacheck: read globals C_AddOns C_Timer geterrorhandler GetAddOnInfo IsAddOnLoaded strtrim
-- luacheck: read globals GetNumAddOns GetAddOnMetadata

local ADDON, ns = ...
local MINOR = 6

local lib = _G.GloweyHub
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyHub = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	local I = {}

	-- The plugins that fold in, in their order on the hub's list: these first (MINOR 1's list),
	-- then the ones registered (I.Register) or marked in their .toc, in the order they came.
	I.MEMBERS = { "DaylightAddonSkins", "DaylightEssentials", "DaylightFishing", "DaylightRecipes", "GloweyGear" }
	I.SECTION_PLUGIN = "GloweyHub"
	I.SECTION = "plugin:GloweyHub"
	I.INDENT = "   "
	I.TOC_FIELD = "X-Glowey-Hub"
	S.members = S.members or {}        -- the added members, in order (MINOR 2)
	S.joined = S.joined or {}          -- the specs of the plugins that joined Daylight UI with pages, in order
	S.titles = S.titles or {}          -- (MINOR 6) [addon] = { title, short }: each joined plugin's names (I.Path)

	local function Known(addon)
		for _, name in ipairs(I.MEMBERS) do
			if name == addon then return true end
		end
		for _, name in ipairs(S.members) do
			if name == addon then return true end
		end
		return false
	end

	-- Adds an addon to the members (once; the named ones are members already).
	function I.Register(addon)
		if type(addon) ~= "string" or addon == "" or Known(addon) then return end
		S.members[#S.members + 1] = addon
	end

	-- The addons whose .toc carries "## X-Glowey-Hub", installed but maybe not loaded yet (for their
	-- place on the list). Read once, when the first plugin folds.
	local function Scan()
		if S.scanned then return end
		S.scanned = true
		local api = C_AddOns
		local count = api and api.GetNumAddOns or GetNumAddOns
		local info = api and api.GetAddOnInfo or GetAddOnInfo
		local meta = api and api.GetAddOnMetadata or GetAddOnMetadata
		if type(count) ~= "function" or type(info) ~= "function" or type(meta) ~= "function" then return end
		local ok, n = pcall(count)
		if not ok or type(n) ~= "number" then return end
		for i = 1, n do
			local okI, name = pcall(info, i)
			if okI and type(name) == "string" then
				local okM, mark = pcall(meta, name, I.TOC_FIELD)
				if okM and mark ~= nil and mark ~= "" and mark ~= "0" then I.Register(name) end
			end
		end
	end

	function I.Members()
		local list = {}
		for _, name in ipairs(I.MEMBERS) do list[#list + 1] = name end
		for _, name in ipairs(S.members) do
			list[#list + 1] = name
		end
		return list
	end

	local function Rank(addon)
		local list = I.Members()
		for i, name in ipairs(list) do
			if name == addon then return i end
		end
		return #list + 1
	end

	-- The real Daylight UI (not the plugins' stand-in, Host.lua).
	local function Dui(dui)
		local D = _G.DaylightUI
		return type(D) == "table" and dui == D and type(D.RegisterPlugin) == "function" and D or nil
	end

	-- (MINOR 6) Daylight UI puts every page of a plugin in that plugin's own section (API 1.30 and
	-- later, see the header): nothing can fold.
	function I.Forced(D)
		local api = type(D) == "table" and rawget(D, "API")
		if type(api) ~= "table" or api.major ~= 1 then return false end
		return (tonumber(api.minor) or 0) >= 30
	end

	-- Whether the plugins fold into the hub: Daylight UI is here and two or more of them have joined
	-- (a plugin that is on but stopped at load, never joining, isn't counted: a lone plugin keeps
	-- its own section). An older copy (MINOR 1) that joined first decided it once by the plugins on
	-- (S.active); its answer stands.
	function I.Active(dui)
		if not Dui(dui) or I.Forced(dui) then return false end
		if S.active ~= nil then return S.active == true end
		return not S.stuck and #S.joined >= 2
	end

	-- While the options window's search has results up, every page is listed. The box empties
	-- before a picked result's page opens (Panel.Show), so the pages stay listed one frame more,
	-- and that page is opened rather than refused; the list then folds again.
	local function Searching() return S.searching == true or S.linger == true end
	local function Refresh()
		local P = _G.DaylightUI and rawget(_G.DaylightUI, "OptionsPanel")
		if type(P) == "table" and type(P.IsShown) == "function" and type(P.Refresh) == "function" then
			pcall(function() if P.IsShown() then P.Refresh() end end)
		end
	end
	-- MINOR 5: Daylight UI 3.0's Home page searches with Options.Search directly (DaylightUI
	-- Options/Home.lua:773) and opens a hit with OptionsPanel.OpenResult (Home.lua:702 ->
	-- Panel.lua:1295 Panel.Show -> Options.GetPage), never through OptionsPanel.Search: both walk only
	-- shown pages (Options/Registry.lua:185-221). Each is wrapped (me.Wrap) to count as a search for
	-- that one call. A search box cleared inside the call (Panel.Search "") is left cleared.
	local function During(call, ...)
		local was = S.searching
		S.searching = true
		local r = { n = 0 }
		local function keep(ok, ...)
			r.n = select("#", ...)
			for i = 1, r.n do r[i] = select(i, ...) end
			return ok
		end
		local ok = keep(pcall(call, ...))
		if S.searching == true then S.searching = was end
		if not ok then error(r[1], 0) end
		return unpack(r, 1, r.n)
	end
	local function WatchHome()
		if S.watchingHome then return end
		local D = _G.DaylightUI
		local O = type(D) == "table" and rawget(D, "Options")
		local P = type(D) == "table" and rawget(D, "OptionsPanel")
		local API = type(D) == "table" and rawget(D, "API")
		if type(O) ~= "table" or type(O.Search) ~= "function" or type(P) ~= "table"
			or type(P.OpenResult) ~= "function" or type(API) ~= "table" or type(API.For) ~= "function" then
			return
		end
		local okMe, me = pcall(API.For, I.SECTION_PLUGIN)
		local wrap = okMe and type(me) == "table" and me.Wrap
		if type(wrap) ~= "function" then return end
		local okS, hS = pcall(wrap, O, "Search", function(search, ...) return During(search, ...) end)
		local okO, hO = pcall(wrap, P, "OpenResult", function(open, ...) return During(open, ...) end)
		if (okS and hS) or (okO and hO) then S.watchingHome = true end
	end

	local function WatchSearch()
		WatchHome()
		if S.watching then return end
		local D = _G.DaylightUI
		local P = type(D) == "table" and rawget(D, "OptionsPanel")
		local API = type(D) == "table" and rawget(D, "API")
		if type(P) ~= "table" or type(P.Search) ~= "function" or type(API) ~= "table" or type(API.For) ~= "function" then
			return
		end
		local okMe, me = pcall(API.For, I.SECTION_PLUGIN)
		local wrap = okMe and type(me) == "table" and me.Wrap
		if type(wrap) ~= "function" then return end
		local ok, h = pcall(wrap, P, "Search", function(search, text, ...)
			local need = type(P.MIN_QUERY) == "number" and P.MIN_QUERY or 2
			local q = type(text) == "string" and strtrim(text) or ""
			if #q >= need then
				S.searching = true
			elseif S.searching then
				S.searching = false
				S.linger = true
				C_Timer.After(0, function()
					S.linger = false
					Refresh()
				end)
			end
			return search(text, ...)
		end)
		if ok and h then S.watching = true end
	end

	-- (MINOR 6) The way to a plugin's settings in Daylight UI's options, for text that sends a player
	-- there: "Plugins > Glowey's > <name>[ > <page>]" while the plugins fold (I.Active), else
	-- "Plugins > <name>[ > <page>]"; nil without Daylight UI (each plugin words its own window then).
	-- name: the plugin's addon folder name (ADDON) once it has joined (I.Join): its rail label is
	-- used, the RegisterPlugin title on its own section (Daylight UI 3.0 draws the title there, not
	-- `short`: 3.0.2 Nav.lua:186, :881), its overview row's label (short, else title) under "Glowey's".
	-- Any other string is used as it is. page: as the plugin shows it (in the player's language).
	-- Asked when the text is drawn: the fold is decided as the second plugin joins, at load.
	-- The words are the rail's own, checked in Daylight UI 3.0.2: plugin sections sit under the
	-- heading "Plugins" (Options/Nav.lua:187, drawn as T(name) at :466, T = Options.Text =
	-- DaylightUI.L, Registry.lua:52), each labeled with its RegisterPlugin title (Plugins.lua:287-289,
	-- Registry.lua:180; drawn T(e.label) at Nav.lua:881): the hub's is "Glowey's" (Section, below).
	-- Each word is Daylight UI's own line (DaylightUI.L, read with rawget: only the lines it has, in
	-- the language it shows), else ours below (Daylight UI's 3.0.2 lines, Locales/*.lua "Plugins"),
	-- else the English.
	I.PATH_SEP = " > "
	I.PLUGINS_WORD = {
		enUS = "Plugins", deDE = "Plugins", esES = "Complementos", frFR = "Extensions",
		koKR = "플러그인", ruRU = "Плагины", zhCN = "扩展",
	}
	local LOCALE_FILE = { enGB = "enUS", esMX = "esES" }
	local function DuiWord(D, english, ours)
		local DL = rawget(D, "L")
		local v = type(DL) == "table" and rawget(DL, english)
		if type(v) == "string" and v ~= "" then return v end
		return ours or english
	end
	function I.Path(name, page)
		local D = _G.DaylightUI
		if not Dui(D) or type(name) ~= "string" or name == "" then return nil end
		local loc = rawget(D, "LOCALE")
		loc = type(loc) == "string" and (LOCALE_FILE[loc] or loc) or "enUS"
		local parts = { DuiWord(D, "Plugins", I.PLUGINS_WORD[loc]) }
		local folded = I.Active(D)
		if folded then parts[#parts + 1] = DuiWord(D, "Glowey's") end
		local rec = S.titles[name]
		local label = rec and (folded and (rec.short or rec.title) or rec.title)
		parts[#parts + 1] = type(label) == "string" and label ~= "" and DuiWord(D, label) or name
		if type(page) == "string" and page ~= "" then parts[#parts + 1] = page end
		return table.concat(parts, I.PATH_SEP)
	end

	-- The plugin whose pages are open on the hub's list.
	function I.Open(addon)
		S.open = addon
	end
	function I.IsOpen(addon) return S.open == addon end

	-- Shows one of a plugin's pages ("<Addon>.<id>"), opening its place on the list first.
	function I.Show(addon, pageId)
		I.Open(addon)
		local P = _G.DaylightUI and rawget(_G.DaylightUI, "OptionsPanel")
		if type(P) == "table" and type(P.Show) == "function" then
			return pcall(P.Show, addon .. "." .. tostring(pageId))
		end
		return false
	end

	-- The hub's own entry on the rail, made by the first plugin to join.
	local function Section(D, spec)
		if S.section then return true end
		local ok, err = pcall(D.RegisterPlugin, D, I.SECTION_PLUGIN, {
			title = "Glowey's",
			author = "Glowey",
			needs = { 1, 1 },
			icon = spec.hubIcon,
			color = { 0.92, 0.62, 1 },
			short = "Glowey's",
			blurb = spec.hubBlurb,
			desc = spec.hubDesc,
		})
		if not ok then
			geterrorhandler()(err)
			return false
		end
		S.section = true
		return true
	end

	-- A plugin's overview: its name and blurb, and a button for each of its pages.
	local function Overview(addon, plugin, pages, words)
		local items = {}
		for _, p in ipairs(pages) do
			local id, label = p.id, p.label
			items[#items + 1] = { type = "button", label = label, text = words.open,
				hidden = p.hidden,
				func = function() I.Show(addon, id) end }
		end
		if #items == 0 then items[1] = { type = "text", label = plugin.blurb or "" } end
		-- (Clash.lua's "Overlaps With Other Addons" window, when a plugin carries it: one row.)
		local clash = rawget(_G, "GloweyClash")
		local hubItem = type(clash) == "table" and type(clash.impl) == "table" and clash.impl.HubItem
		if type(hubItem) == "function" then
			local ok, item = pcall(hubItem, addon)
			if ok and type(item) == "table" then items[#items + 1] = item end
		end
		return {
			id = "hub",
			label = plugin.short or plugin.title,
			desc = plugin.blurb,
			groups = { { label = plugin.title or addon, desc = words.pages, items = items } },
			onShow = function() I.Open(addon) end,
		}
	end

	-- A joined plugin's pages, moved under the hub. Its module table is the one Daylight UI keeps:
	-- Daylight UI reads the pages and section when it enables the module, at PLAYER_LOGIN, so the
	-- first plugin to join is still folded when the second one joins.
	local function Fold(spec)
		local addon, mod = spec.addon, spec.module
		local opts = mod.options
		if not Section(Dui(spec.dui), spec) then return false end
		Scan()
		WatchSearch()
		local pages = {}
		for _, p in ipairs(opts.pages) do
			local own, show = p.hidden, p.onShow
			local q = {}
			for k, v in pairs(p) do q[k] = v end
			q.label = I.INDENT .. tostring(p.label or p.id)
			q.hidden = function(get)
				if own and own(get) == true then return true end
				return not (S.open == addon or Searching())
			end
			q.onShow = function(...)
				I.Open(addon)
				if show then return show(...) end
			end
			pages[#pages + 1] = q
		end
		table.insert(pages, 1, Overview(addon, spec.plugin, opts.pages, spec.words or {}))
		mod.options = { pages = pages }
		mod.section = I.SECTION
		mod.pageOrder = Rank(addon) * 1000
		return true
	end

	-- A description with a keyword in gold ("Then press |cffffd100Lock Windows|r.") is searched with
	-- its color codes in it (Options/Registry.lua Matches: a find in the lowered text), so a phrase
	-- across a colored word ("press lock") never matched. The same words without the codes go in
	-- the row's search words (item.search, which Matches reads too), after any it has.
	local function Bare(s)
		return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
	end
	function I.PlainSearch(pages)
		if type(pages) ~= "table" then return end
		for _, page in ipairs(pages) do
			local groups = type(page) == "table" and page.groups
			for _, group in ipairs(type(groups) == "table" and groups or {}) do
				local items = type(group) == "table" and group.items
				for _, item in ipairs(type(items) == "table" and items or {}) do
					local desc = type(item) == "table" and item.desc
					local was = type(item) == "table" and item.search
					if type(desc) == "string" and desc:find("|c", 1, true) and (was == nil or type(was) == "string") then
						local plain = Bare(desc)
						if not (was and was:find(plain, 1, true)) then
							item.search = (was and was ~= "" and was .. " " or "") .. plain
						end
					end
				end
			end
		end
	end

	-- Registers a plugin and its module with Daylight UI (or the plugins' stand-in), folding its
	-- pages into the hub when that's on. spec: { addon, dui, plugin (RegisterPlugin's table),
	-- module (RegisterModule's table), words = { open, pages }, hubIcon, hubBlurb, hubDesc }.
	-- The first plugin to join keeps its own section until a second one joins; then both fold.
	function I.Join(spec)
		local D, addon = spec.dui, spec.addon
		D:RegisterPlugin(addon, spec.plugin)
		local plugin = type(spec.plugin) == "table" and spec.plugin or {}
		S.titles[addon] = { title = plugin.title, short = plugin.short }
		local mod = spec.module
		local opts = mod.options
		if type(opts) == "table" then I.PlainSearch(opts.pages) end
		local real = Dui(D) and not I.Forced(D)
		if real and type(opts) == "table" and type(opts.pages) == "table" and #opts.pages > 0 then
			if S.active ~= nil then
				-- (An older copy joined first and decided.)
				if S.active == true then Fold(spec) end
			elseif not S.stuck then
				local joined = S.joined
				joined[#joined + 1] = spec
				if #joined == 2 then
					-- (The first one, already registered: folded while Daylight UI hasn't read it yet;
					-- after that, as when a plugin joins after login, nothing folds.)
					local first = joined[1]
					if first.module.enabled or not Fold(first) then S.stuck = true end
				end
				if #joined >= 2 and not S.stuck then Fold(spec) end
			end
		end
		D:RegisterModule(addon, mod)
	end

	return I
end)()
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder registers nothing.)
if ADDON == "GloweyLib" then return end

-- Each plugin's handle: calls go to the newest copy's code at the time of the call. A plugin
-- embedding this file is a member (MINOR 2 and later have Register).
ns.Hub = setmetatable({}, { __index = function(_, k) return lib.impl[k] end })
if type(lib.impl.Register) == "function" then lib.impl.Register(ADDON) end
