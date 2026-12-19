"""Hub.lua on a fake Daylight UI: this repo's copy (MINOR 2+) beside the released MINOR 1 copies
(read with git show from Addon Skins' and Recipes' last releases that carried their own), in
several load orders. Each plugin loads its Hub.lua and joins right away, as the plugins do at file
load; Daylight UI reads every module's section and pages at login, which is when this checks them.

Checks: the plugins fold under one "Glowey's" entry in member order, whatever the order they load
in; a lone plugin (the others on but stopped at load) keeps its own section; a plugin joining
after login folds nothing; a .toc-marked newcomer folds after the five.

    python -I tests/hubcheck.py
"""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as C  # noqa: E402

NEW = ("GloweyLib", None, "Hub.lua")
# The last releases that carried their own Hub.lua (MINOR 1).
OLD_SKINS = ("DaylightAddonSkins", "v1.20.2", "Hub.lua")
OLD_RECIPES = ("DaylightRecipes", "v3.4.0", "Hub.lua")

FAKE = r"""
C_Timer = { After = function() end }
hooksecurefunc = function() end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
geterrorhandler = function() return function(e) ERRS[#ERRS + 1] = tostring(e) end end
ERRS = {}
INSTALLED = { DaylightAddonSkins = true, DaylightEssentials = true, DaylightFishing = true, DaylightRecipes = true, GloweyGear = true, GloweyNew = true }
C_AddOns = {
  IsAddOnLoaded = function() return false end,
  GetAddOnInfo = function(n) if type(n) == "number" then return ({ "GloweyNew" })[n] end return n, n, "", INSTALLED[n] == true end,
  GetNumAddOns = function() return 1 end,
  GetAddOnMetadata = function(n, f) if n == "GloweyNew" and f == "X-Glowey-Hub" then return "1" end end,
}
REG, MODS = {}, {}
LOGGEDIN = false
DaylightUI = {
  RegisterPlugin = function(_, n, info) REG[#REG + 1] = n end,
  RegisterModule = function(_, n, m) MODS[n] = m if LOGGEDIN then m.enabled = true end end,
  OptionsPanel = {},
}
"""

JOIN = """function(ns, addon) ns.Hub.Join({ addon = addon, dui = DaylightUI, plugin = { title = addon .. " title", short = addon .. " short" },
    module = { options = { pages = { { id = "main", label = "Main" } } } }, words = { open = "Open", pages = "Pages" } }) end"""

REPORT = r"""
local out = { hub = 0, mods = {} }
for _, n in ipairs(REG) do if n == "GloweyHub" then out.hub = out.hub + 1 end end
for n, m in pairs(MODS) do out.mods[n] = { section = m.section or false, order = m.pageOrder or false, pages = #m.options.pages } end
out.errors = #ERRS
out.firstError = ERRS[1] or ""
return out
"""

_cache = {}


def src(where):
    if where not in _cache:
        name, tag, path = where
        if name == "GloweyLib":
            with open(os.path.join(C.LIB, path), encoding="utf-8-sig") as f:
                _cache[where] = f.read()
        else:
            got = C.read(name, path, tag)
            if got is None:
                raise SystemExit("can't read %s@%s:%s" % (name, tag, path))
            _cache[where] = got
    return _cache[where]


def run(order, joins=None, late=(), setup=""):
    """order: [(addon, where)]; joins: the addons that join (default all); late: they join after login."""
    import lupa.lua51 as l51
    L = l51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(FAKE)
    if setup:
        L.execute(setup)
    comp = L.eval("function(s, n) return assert(loadstring(s, n)) end")
    join = L.eval(JOIN)
    joins = set(a for a, _ in order) if joins is None else set(joins)
    pending = []
    for addon, where in order:
        ns = L.eval("{}")
        comp(src(where), "@" + addon + "/Hub.lua")(addon, ns)
        if addon in joins:
            if addon in late:
                pending.append((ns, addon))
            else:
                join(ns, addon)
    L.execute("LOGGEDIN = true for _, m in pairs(MODS) do m.enabled = true end")
    for ns, addon in pending:
        join(ns, addon)
    return L.execute(REPORT)


def mods(r):
    return {n: (m.section, m.order, m.pages) for n, m in r.mods.items()}


def folded(rank, pages=1):
    return ("plugin:GloweyHub", rank * 1000, pages + 1)


def own(pages=1):
    return (False, False, pages)


ALL = list(C.PLUGINS)


def mk(old=None):
    old = old or {}
    return [(a, old.get(a, NEW)) for a in ALL]


def main():
    bad = 0

    def case(label, order, want, hubs, **kw):
        nonlocal bad
        r = run(order, **kw)
        got = mods(r)
        fails = []
        if r.errors:
            fails.append("errors: %d (%s)" % (r.errors, r.firstError[:300]))
        if r.hub != hubs:
            fails.append("Glowey's registered %d times, want %d" % (r.hub, hubs))
        for addon, w in want.items():
            if got.get(addon) != w:
                fails.append("%s: %s, want %s" % (addon, got.get(addon), w))
        print(("FAIL " if fails else "ok   ") + label)
        for f in fails:
            print("     - " + f)
        bad += 1 if fails else 0

    every = {a: folded(i + 1) for i, a in enumerate(ALL)}
    for label, order in [
        ("all new, in order", mk()),
        ("all new, reversed", mk()[::-1]),
        ("old Skins (Hub 1) first", mk({"DaylightAddonSkins": OLD_SKINS})),
        ("old Skins (Hub 1) last", mk()[1:] + mk({"DaylightAddonSkins": OLD_SKINS})[:1]),
        ("old Skins + old Recipes, in order", mk({"DaylightAddonSkins": OLD_SKINS, "DaylightRecipes": OLD_RECIPES})),
        ("old Skins + old Recipes, reversed", mk({"DaylightAddonSkins": OLD_SKINS, "DaylightRecipes": OLD_RECIPES})[::-1]),
        ("old Recipes (Hub 1) last", [a for a in mk() if a[0] != "DaylightRecipes"] + [("DaylightRecipes", OLD_RECIPES)]),
        ("all old (Hub 1 only, before GloweyLib)", [(a, OLD_SKINS) for a in ALL]),
    ]:
        case(label, order, every, 1)

    # The others on but stopped at load: a lone plugin keeps its own section.
    for addon in ALL:
        case("lone %s (the rest on, none joined)" % addon, mk(), {addon: own()}, 0, joins=[addon])
    # Two of five joined: both fold.
    case("two joined (Essentials, Gear)", mk(), {"DaylightEssentials": folded(2), "GloweyGear": folded(5)}, 1,
         joins=["DaylightEssentials", "GloweyGear"])
    # The first joined at load, the second after login: Daylight UI already has the first; nothing folds.
    case("second joins after login", mk(), {"DaylightEssentials": own(), "GloweyGear": own()}, 0,
         joins=["DaylightEssentials", "GloweyGear"], late=["GloweyGear"])
    # Hub MINOR 6: Daylight UI API 1.30+ (3.0.1, 3.0.2) puts every plugin page in the plugin's own
    # section whatever it asks for (API.md:874-876; Options/Registry.lua:250-252): nothing folds,
    # no empty "Glowey's" plugin, every plugin keeps its own pages unhidden.
    for minor in (30, 32):
        case("Daylight UI API 1.%d: no fold" % minor, mk(), {a: own() for a in ALL}, 0,
             setup="DaylightUI.API = { major = 1, minor = %d }" % minor)
    case("Daylight UI API 1.29: still folds", mk(), every, 1, setup="DaylightUI.API = { major = 1, minor = 29 }")
    # A .toc-marked newcomer: after the five.
    want = dict(every)
    want["GloweyNew"] = folded(6)
    case("with a .toc-marked 6th plugin", mk() + [("GloweyNew", NEW)], want, 1)
    # A description with a gold keyword: searched without the color codes too (MINOR 4).
    import lupa.lua51 as l51
    L = l51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(FAKE)
    ns = L.eval("{}")
    L.eval("function(s, n) return assert(loadstring(s, n)) end")(src(NEW), "@DaylightEssentials/Hub.lua")("DaylightEssentials", ns)
    got = L.eval("""function(ns)
      local gold = { type = "toggle", key = "a", label = "A", desc = "Then press |cffffd100Lock Windows|r.\\n|cffffd100On|r: shown." }
      local both = { type = "toggle", key = "b", label = "B", desc = "Click |cffffd100Lock|r.", search = "paging" }
      local plain = { type = "toggle", key = "c", label = "C", desc = "No color here." }
      ns.Hub.Join({ addon = "DaylightEssentials", dui = DaylightUI, plugin = { title = "E" },
        module = { options = { pages = { { id = "main", label = "Main", groups = { { items = { gold, both, plain } } } } } } },
        words = { open = "Open", pages = "Pages" } })
      return tostring(gold.search) .. "|" .. tostring(both.search) .. "|" .. tostring(plain.search)
    end""")(ns)
    want = "Then press Lock Windows.\nOn: shown.|paging Click Lock.|nil"
    if got == want:
        print("ok   a gold keyword's description searched as plain text")
    else:
        print("FAIL a gold keyword's description searched as plain text")
        print("     - got %r, want %r" % (got, want))
        bad += 1
    bad += paths()
    print("%s" % ("all hub checks passed" if not bad else "%d hub checks failed" % bad))
    return 1 if bad else 0


def paths():
    """Hub MINOR 6: ns.Hub.Path(name, page), the way to a plugin's settings (audit PROOF-A-1 /
    PROOF-B-6 / COUNTER-PROOF-1): folded, unfolded, without Daylight UI, in Daylight UI's language."""
    import lupa.lua51 as l51
    bad = 0

    def one(label, setup, joins, late, calls):
        nonlocal bad
        L = l51.LuaRuntime(unpack_returned_tuples=True)
        L.execute(FAKE)
        L.execute(setup)
        comp = L.eval("function(s, n) return assert(loadstring(s, n)) end")
        join = L.eval(JOIN)
        nss = {}
        for addon in ALL:
            nss[addon] = L.eval("{}")
            comp(src(NEW), "@" + addon + "/Hub.lua")(addon, nss[addon])
        for addon in joins:
            if addon not in late:
                join(nss[addon], addon)
        L.execute("LOGGEDIN = true for _, m in pairs(MODS) do m.enabled = true end")
        for addon in late:
            join(nss[addon], addon)
        call = L.eval("function(ns, n, p) local ok, v = pcall(ns.Hub.Path, n, p) if not ok then return 'error: ' .. tostring(v) end return v end")
        fails = []
        for args, want in calls:
            got = call(nss["DaylightFishing"], *args)
            if got != want:
                fails.append("Path%r: %r, want %r" % (args, got, want))
        print(("FAIL " if fails else "ok   ") + "Path: " + label)
        for f in fails:
            print("     - " + f)
        bad += 1 if fails else 0

    two = ["DaylightFishing", "GloweyGear"]
    one("folded (two joined)", "", two, (), [
        (("Fishing",), "Plugins > Glowey's > Fishing"),
        (("Fishing", "Main"), "Plugins > Glowey's > Fishing > Main"),
        (("Fishing", ""), "Plugins > Glowey's > Fishing"),
        ((None,), None),
    ])
    one("a lone plugin: its own section", "", ["DaylightFishing"], (), [
        (("Fishing",), "Plugins > Fishing"),
        (("Fishing", "Main"), "Plugins > Fishing > Main"),
    ])
    one("the second joined after login: nothing folds", "", two, ("GloweyGear",), [
        (("Fishing",), "Plugins > Fishing"),
    ])
    one("Daylight UI 3.0.2 (API 1.32): never folded", "DaylightUI.API = { major = 1, minor = 32 }", two, (), [
        (("Fishing",), "Plugins > Fishing"),
        (("Fishing", "Main"), "Plugins > Fishing > Main"),
        # (By folder name: the plugin's RegisterPlugin title, the label on its own section.)
        (("DaylightFishing", "Main"), "Plugins > DaylightFishing title > Main"),
    ])
    one("by folder name, folded: the overview row's label (short)", "", two, (), [
        (("DaylightFishing", "Main"), "Plugins > Glowey's > DaylightFishing short > Main"),
        (("GloweyGear",), "Plugins > Glowey's > GloweyGear short"),
    ])
    one("by folder name, Daylight UI's own line for the title", 'DaylightUI.L = { ["DaylightFishing title"] = "Angeln" }',
        ["DaylightFishing"], (), [
        (("DaylightFishing",), "Plugins > Angeln"),
    ])
    one("without Daylight UI", "DaylightUI = nil", [], (), [
        (("Fishing",), None),
        (("Fishing", "Main"), None),
    ])
    one("Daylight UI in Spanish, no line of its own: ours", 'DaylightUI.LOCALE = "esMX" DaylightUI.L = {}', two, (), [
        (("Pesca",), "Complementos > Glowey's > Pesca"),
    ])
    one("Daylight UI's own line wins", 'DaylightUI.LOCALE = "zhTW" DaylightUI.L = { ["Plugins"] = "擴充" }', ["DaylightFishing"], (), [
        (("Fishing", "Page"), "擴充 > Fishing > Page"),
    ])
    one("Daylight UI's L with a metatable: only its own lines", 'DaylightUI.LOCALE = "frFR" DaylightUI.L = setmetatable({}, { __index = function(_, k) return k end })', two, (), [
        (("Pêche",), "Extensions > Glowey's > Pêche"),
    ])
    return bad


if __name__ == "__main__":
    sys.exit(main())
