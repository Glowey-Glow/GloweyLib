-- The settings window (Host.lua, "Glowey's Addons") with every plugin's pages, as the owner saw it
-- without Daylight UI (2026-12-08): the list of pages inside the window, the window on the screen.
-- Run by fitcheck.py through the standalone harness's run_all.py --real --check.
-- luacheck: globals GloweyHost ScreenRect UIParent Fire
local I, S = GloweyHost.impl, GloweyHost.state
local n, bad = 0, {}
local function check(tag, ok, detail)
	n = n + 1
	if not ok then bad[#bad + 1] = tag .. (detail and (" [" .. tostring(detail) .. "]") or "") end
end
local function inside(a, b, e)
	e = e or 0.6
	local al, ab, ar, at = ScreenRect(a)
	local bl, bb, br, bt = ScreenRect(b)
	if not (al and bl) then return false, "no rect" end
	return al >= bl - e and ar <= br + e and ab >= bb - e and at <= bt + e,
		("%.0f,%.0f,%.0f,%.0f in %.0f,%.0f,%.0f,%.0f"):format(al, ab, ar, at, bl, bb, br, bt)
end
local function Look(when)
	S.win:Hide()
	I.OpenOptions()
	local w = S.win

	local ok, d = inside(w, UIParent)
	check(when .. ": the window on the screen", ok, d)
	-- The list's scroll area inside the window; every entry it shows inside that area or clipped by it.
	check(when .. ": the list is a scroll area of its own", w.railScroll ~= nil and w.rail:GetParent() == w.railScroll
		and w.railScroll:GetObjectType() == "ScrollFrame")
	if w.railScroll then
		ok, d = inside(w.railScroll, w)
		check(when .. ": the list's area inside the window", ok, d)
		local full, view = w.rail:GetHeight(), w.railScroll:GetHeight()
		local thumb = w.railThumb:IsShown()
		check(when .. ": its thumb shows exactly when it has more than it shows", thumb == (full > view + 1), full .. " in " .. view)
		if thumb then
			-- The wheel reaches the last entry, and the thumb's grab drags it (Grip).
			for _ = 1, 40 do w.railScroll:GetScript("OnMouseWheel")(w.railScroll, -1) end
			check(when .. ": the wheel scrolls to its end", math.abs(w.railScroll:GetVerticalScroll() - (full - view)) < 1)
			ok, d = inside(w.railThumb, w.railScroll, 7)
			check(when .. ": the thumb within the list's area", ok, d)
			check(when .. ": the thumb can be dragged", w.railThumb.__grip ~= nil and w.railThumb.__grip.__ctl ~= nil)
			w.railScroll:SetVerticalScroll(0)
		end
	end
	-- No entry drawn past the window's foot: what a scroll frame holds is drawn only inside it.
	local _, wb = ScreenRect(w)
	local clip = w.rail:GetParent()
	local cb = clip and clip:GetObjectType() == "ScrollFrame" and select(2, ScreenRect(clip)) or nil
	local below = 0
	for _, b in ipairs(w.railButtons) do
		if b:IsShown() then
			local _, bb, _, bt = ScreenRect(b)
			local drawnB = cb and math.max(bb, cb) or bb
			if drawnB < wb - 0.6 and (not cb or bt > cb) then below = below + 1 end
		end
	end
	check(when .. ": no entry drawn below the window's foot", below == 0, below)
	return w
end
-- A tall screen: the window as tall as the screen less its margin, at its own scale.
UIParent.__w, UIParent.__h = 1920, 1080
Fire("DISPLAY_SIZE_CHANGED")
local w = Look("1920x1080")
check("1920x1080: at scale 1", math.abs(w:GetScale() - 1) < 0.001, w:GetScale())
check("1920x1080: as tall as the screen less its margin (900 at most)", math.abs(w:GetHeight() - math.min(900, 1080 - 64)) < 1, w:GetHeight())
-- The owner's: a UI scaled up, 768 high.
UIParent.__w, UIParent.__h = 1365, 768
Fire("UI_SCALE_CHANGED")
w = Look("1365x768")
check("1365x768: at scale 1", math.abs(w:GetScale() - 1) < 0.001, w:GetScale())
check("1365x768: 704 tall", math.abs(w:GetHeight() - 704) < 1, w:GetHeight())
-- A small screen height: scaled down to fit.
UIParent.__w, UIParent.__h = 1024, 400
Fire("DISPLAY_SIZE_CHANGED")
w = Look("1024x400")
local k = w:GetScale()
check("1024x400: scaled down", k < 0.99, k)
check("1024x400: never below the smallest text size", k >= 10 / 12 - 0.001, k)
-- Smaller still: the text floor holds (the window clamped to the screen, scrolled inside).
UIParent.__w, UIParent.__h = 700, 300
Fire("DISPLAY_SIZE_CHANGED")
w = S.win
check("700x300: the text floor holds", math.abs(w:GetScale() - 10 / 12) < 0.001, w:GetScale())
-- Re-fitted only on the two events: nothing polls.
check("no OnUpdate on the window", w:GetScript("OnUpdate") == nil and (not w.fit or w.fit:GetScript("OnUpdate") == nil))
UIParent.__w, UIParent.__h = 1920, 1080
Fire("DISPLAY_SIZE_CHANGED")
-- A choice box's description runs the row's whole width (the Auto line of Glowey's Essentials'
-- Secondary Stats, cut to "class." alone on a line of its own before).
local name = "DaylightEssentials"
if S.addons[name] then
	I.OpenOptions(name, "stats")
	local found
	for _, f in ipairs(S.win.pools.dropdown or {}) do
		if f:IsShown() and f.label:GetText() == "Stats For" then found = f end
	end
	check("Stats For drawn", found ~= nil)
	if found then
		check("its description as wide as the row", math.abs(found.desc:GetWidth() - found:GetWidth()) < 1, found.desc:GetWidth() .. " of " .. found:GetWidth())
		local _, _, _, dt = ScreenRect(found.desc)
		local _, bb = ScreenRect(found.button)
		check("and below the choice box", dt <= bb + 0.6, dt .. " under " .. bb)
	end
end
return ("%d checks, %d failed%s"):format(n, #bad, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
