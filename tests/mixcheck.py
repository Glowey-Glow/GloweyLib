"""Mixed install: Glowey's plugins loaded together in one Lua state (the standalone harness's fake
game, no Daylight UI), each from its working copy (with Libs/GloweyLib, the junction to this repo)
or from a released tag (its own older copies of the shared files). Every shared service is then
worked and checked: one listener where the copies share one, every plugin's version heard and
answered once, every error tagged once with its plugin, GloweyLib's own errors with their module,
the newest MINOR installed, every guide hearing a fight.

    python -I tests/mixcheck.py                      every plugin's working copy, then each plugin's
                                                     latest release beside the others' working copies,
                                                     then all latest releases together
    python -I tests/mixcheck.py A B@v1.2.3 C@latest  just that mix (in that load order)

Exit 1 on any failed check. Released files are read with git show <tag>:<file>; Libs/GloweyLib/*
(the packager fetches it) from GloweyLib at the tag the release's .pkgmeta pins. Any other file a
tag doesn't hold is skipped and named.
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as C  # noqa: E402

GLOBALS = ["GloweyHost", "GloweyHub", "GloweyUpdate", "GloweyNews", "GloweyErrorTag", "GloweyGuide", "GloweyTipFallback",
           "GloweyLocale", "GloweyText", "GloweyItems", "GloweySettings", "GloweyAH", "GloweyHandover",
           "GloweyNotices", "GloweyClash", "GloweyDock"]

SETUP = r"""
SENT = {}
C_ChatInfo.SendAddonMessage = function(p, t, c) SENT[#SENT + 1] = p .. "/" .. c end
PREFIXES = {}
C_ChatInfo.RegisterAddonMessagePrefix = function(p) PREFIXES[#PREFIXES + 1] = p return true end
BUGCBS = 0
BUGFNS = {}
-- Only BugGrabber's event counts: plugins also take other EventRegistry callbacks (bags, chat, bank).
EventRegistry = { RegisterCallback = function(_, ev, fn)
	if ev == "BugGrabber.BugGrabbed" then BUGCBS = BUGCBS + 1 BUGFNS[#BUGFNS + 1] = fn end
end }
BUGDB = {}
BugGrabber = { GetDB = function() return BUGDB end }
TIPPOSTS = {}
TooltipDataProcessor.AddTooltipPostCall = function(kind, fn) TIPPOSTS[#TIPPOSTS + 1] = fn end
Enum = Enum or {} Enum.TooltipDataType = Enum.TooltipDataType or { Item = 0 }
PRINTS = {}
print = function(...) PRINTS[#PRINTS + 1] = tostring((...)) end
-- (Update.lua MINOR 2 says its line on the chat frame; MINOR 1 used print.)
DEFAULT_CHAT_FRAME.AddMessage = function(_, msg) if tostring(msg):find("99.0.0", 1, true) then PRINTS[#PRINTS + 1] = tostring(msg) end end
IsInGuild = function() return true end
NOTICES = 0
StaticPopup_Show = function(which) if which == "GLOWEY_MASTERCRAFT_NOTICE" then NOTICES = NOTICES + 1 end return nil end
META = {}
C_AddOns.GetAddOnMetadata = function(name, field)
	local m = META[name]
	if field == "Version" then return m and m.Version or "1.0.0" end
	return m and m[field] or nil
end
"""

WORK = r"""
local EVENTS do local i = 1 while true do local k, v = debug.getupvalue(Fire, i) if not k then break end if k == "EVENTS" then EVENTS = v end i = i + 1 end end
local function count(e) local n = 0 for _ in pairs(EVENTS[e] or {}) do n = n + 1 end return n end
LOGGED_IN = true
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers(30)
local R = {}
R.chatFrames = count("CHAT_MSG_ADDON")
R.notices = NOTICES
R.bugCallbacks = BUGCBS
R.tipPosts = #TIPPOSTS
R.prefixes = PREFIXES
R.loginSends = SENT
R.minors = {}
for _, g in ipairs(GLOBALS) do local l = _G[g] R.minors[g] = l and l.minor or false end
local hub = GloweyHub and GloweyHub.impl
R.members = hub and (hub.Members and hub.Members() or hub.MEMBERS) or {}
R.guides = GloweyGuide and GloweyGuide.state and GloweyGuide.state.guides and #GloweyGuide.state.guides or 0
-- A newer version heard twice on every prefix: each plugin named once, the shared copies in one
-- line once the wait (Update.lua MINOR 2) is over.
local before = #PRINTS
for _, p in ipairs(PREFIXES) do
	-- (Both wire formats: releases before GloweyLib 1.7.0 send "V\t<ver>", the rewritten Update.lua
	-- sends "gn1;<ver>"; each copy hears only its own.)
	for _, msg in ipairs({ "V\t99.0.0", "gn1;99.0.0" }) do
		Fire("CHAT_MSG_ADDON", p, msg, "GUILD", "Someone")
		Fire("CHAT_MSG_ADDON", p, msg, "GUILD", "Someone")
	end
end
RunTimers(10)
R.newerLines = {}
for i = before + 1, #PRINTS do R.newerLines[#R.newerLines + 1] = PRINTS[i] end
-- An older one heard: each answers.
SENT = {}
for _, p in ipairs(PREFIXES) do
	Fire("CHAT_MSG_ADDON", p, "V\t0.0.1", "PARTY", "Someone")
	Fire("CHAT_MSG_ADDON", p, "gn1;0.0.1", "PARTY", "Someone")
end
RunTimers(120)
R.answers = SENT
-- An error in each plugin's own file, and one in its GloweyLib copy: each caught twice.
local function bug(message)
	local e = { message = message, stack = "" }
	BUGDB[#BUGDB + 1] = e
	for _, fn in ipairs(BUGFNS) do fn(nil, tostring(e)) end
	for _, fn in ipairs(BUGFNS) do fn(nil, tostring(e)) end
	return e.stack
end
R.tags, R.libTags = {}, {}
for _, n in ipairs(NAMES) do
	R.tags[n] = bug("Interface/AddOns/" .. n .. "/Core.lua:1: boom")
	R.libTags[n] = bug("Interface/AddOns/" .. n .. "/Libs/GloweyLib/Host.lua:1: boom")
end
-- A fight: every guide hears it (an error would land in ERRORS).
Fire("PLAYER_REGEN_DISABLED")
Fire("PLAYER_REGEN_ENABLED")
R.busyType = type(DaylightGuides)
R.errors = ERRORS
return R
"""


def lua_list(t):
    return [t[i] for i in range(1, len(t) + 1)] if t is not None else []


def run(mix):
    """mix: [(name, tag or None)]. Returns (label, failures, report lines)."""
    L, comp = C.lua()
    L.execute(SETUP)
    g = L.globals()
    load = L.eval("function(f, a, ns) local ok, e = pcall(f, a, ns) if not ok then ERRORS[#ERRORS+1] = 'load: ' .. tostring(e) end end")
    names, skipped, uses = [], [], {}
    for name, tag in mix:
        files, meta = C.toc(name, tag)
        m = L.eval("{}")
        for k, v in meta.items():
            m[k] = v
        m["Version"] = tag[1:] if tag else "1.0.0"
        g.META[name] = m
        ns = L.eval("{}")
        names.append(name)
        uses[name] = {"new": set(), "old": set(), "minors": {}, "news": None}
        for f in files:
            src = C.read(name, f, tag)
            if src is None:
                skipped.append("%s%s:%s" % (name, "@" + tag if tag else "", f))
                continue
            base = f.split("/")[-1]
            if base in C.MODULES:
                kind = "new" if f.startswith("Libs/GloweyLib/") else ("old" if "/" not in f else None)
                if kind:
                    uses[name][kind].add(base)
                    mi = C.minor_of(src)
                    # The rewritten Update.lua (GloweyLib 1.7.0) keeps its own global, _G.GloweyNews.
                    if base == "Update.lua" and "_G.GloweyNews" in src:
                        uses[name]["news"] = mi
                    elif mi is not None:
                        uses[name]["minors"][base] = mi
            load(comp(src, "@" + name + "/" + f), name, ns)
    # (Mastercraft loaded: the suite's one notice, Notices.lua.)
    L.execute("LOADED_ADDONS = { Mastercraft = true }")
    for n in names:
        L.execute("LOADED_ADDONS['%s'] = true Fire('ADDON_LOADED', '%s')" % (n, n))
    g.GLOBALS = L.table_from(GLOBALS)
    g.NAMES = L.table_from(names)
    R = L.execute(WORK)

    fails = []

    def check(ok, what):
        if not ok:
            fails.append(what)

    errors = lua_list(R.errors)
    check(not errors, "Lua errors: %d (first: %s)" % (len(errors), errors[0][:400] if errors else ""))
    n = len(names)
    prefixes = lua_list(R.prefixes)
    check(len(prefixes) == n and len(set(prefixes)) == n, "prefixes: %s (one each for %d plugins)" % (prefixes, n))
    sends = lua_list(R.loginSends)
    check(len(sends) == n and len(set(sends)) == n, "login sends: %s" % sends)
    lines = lua_list(R.newerLines)
    named = sum(line.count("99.0.0") for line in lines)
    check(named == n, "newer versions named: %d, want %d (each plugin once)" % (named, n))
    # One line for the copies sharing Update.lua once its MINOR 2 batches them (MINOR 1: a line
    # each), and one for each older unshared copy (no MINOR).
    # The rewritten copies (GloweyNews) share one line of their own.
    news = [u["news"] for u in uses.values() if u["news"] is not None]
    up = [u["minors"].get("Update.lua") for u in uses.values()
          if "Update.lua" in (u["new"] | u["old"]) and u["news"] is None]
    shared = [m for m in up if m is not None]
    want_lines = ((1 if shared and max(shared) >= 2 else len(shared)) + sum(1 for m in up if m is None)
                  + (1 if news else 0))
    check(len(lines) == want_lines, "newer-version lines: %d, want %d" % (len(lines), want_lines))
    answers = lua_list(R.answers)
    check(len(answers) == n and len(set(answers)) == n, "answers: %s" % answers)
    for nm, tag in mix:
        want = "[%s %s]" % (nm, tag[1:] if tag else "1.0.0")
        got = R.tags[nm] or ""
        check(got.count(want) == 1, "%s's error tagged %r, want %s once" % (nm, got, want))
        lib = R.libTags[nm] or ""
        check(lib.count(want) == 1, "%s's GloweyLib error tagged %r, want %s once" % (nm, lib, want))
        if "ErrorTag.lua" in uses[nm]["new"]:
            check(lib.count("[GloweyLib Host]") == 1, "%s's GloweyLib error tagged %r, want [GloweyLib Host] once" % (nm, lib))
    new_tag = any("ErrorTag.lua" in u["new"] for u in uses.values())
    old_tag = sum(1 for u in uses.values() if "ErrorTag.lua" in u["old"])
    check(R.bugCallbacks == (1 if new_tag else 0) + old_tag,
          "BugGrabber callbacks: %d, want %d" % (R.bugCallbacks, (1 if new_tag else 0) + old_tag))
    # The newest MINOR of each shared module is the one installed.
    for base, glob in C.MODULES.items():
        ms = [u["minors"][base] for u in uses.values() if base in u["minors"]]
        if ms:
            check(R.minors[glob] == max(ms), "%s minor %s, want %d" % (glob, R.minors[glob], max(ms)))
    if news:
        check(R.minors["GloweyNews"] == max(news), "GloweyNews minor %s, want %d" % (R.minors["GloweyNews"], max(news)))
    want_notices = 1 if any("Notices.lua" in u["new"] for u in uses.values()) else 0
    check(R.notices == want_notices, "Mastercraft notices: %d, want %d" % (R.notices, want_notices))
    members = lua_list(R.members)
    if any("Hub.lua" in u["new"] or "Hub.lua" in u["old"] for u in uses.values()):
        for nm in names:
            check(nm in members, "%s not a hub member: %s" % (nm, members))
    # (Addon Skins' guide joins only on Daylight UI, which this fake game has none of: Core.lua sets
    # ns.ok only with its API, and SkinsGuide.lua stops without it.)
    new_guides = sum(1 for nm, u in uses.items() if "Guide.lua" in u["new"] and nm != "DaylightAddonSkins")
    check(R.guides == new_guides, "shared guides: %d, want %d" % (R.guides, new_guides))
    check(R.busyType == "table", "DaylightGuides is %s" % R.busyType)

    label = " + ".join("%s%s" % (nm, "@" + t if t else "") for nm, t in mix)
    report = ["chat frames=%d bug callbacks=%d tooltip post-calls=%d minors=%s" % (
        R.chatFrames, R.bugCallbacks, R.tipPosts,
        " ".join("%s=%s" % (k, R.minors[k]) for k in GLOBALS))]
    if skipped:
        report.append("skipped (not in the tag): " + ", ".join(skipped))
    return label, fails, report


def default_mixes():
    work = [(p, None) for p in C.PLUGINS]
    mixes = [work]
    for p in C.PLUGINS:
        t = C.latest_tag(p)
        if t:
            mixes.append([(q, t if q == p else None) for q in C.PLUGINS])
            # The old one last too: it loads after the new copies installed theirs.
            last = [(q, None) for q in C.PLUGINS if q != p] + [(p, t)]
            if last != mixes[-1]:
                mixes.append(last)
    released = [(p, C.latest_tag(p)) for p in C.PLUGINS if C.latest_tag(p)]
    mixes.append(released)
    return mixes


def main(argv):
    mixes = [[C.spec_arg(a) for a in argv]] if argv else default_mixes()
    bad = 0
    for mix in mixes:
        label, fails, report = run(mix)
        print(("FAIL " if fails else "ok   ") + label)
        for line in report:
            print("     " + line)
        for f in fails:
            print("     - " + f)
        bad += 1 if fails else 0
    print("%d mixes, %d failed" % (len(mixes), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
