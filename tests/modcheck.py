"""The shared services, each worked on its own in a Lua 5.1 state on the standalone harness's fake
game (wow.lua): Locale, Text, Items, Settings, AH and Handover. Each case runs in a fresh state:
its module loaded from this repo as a plugin ("TestAddon") loads it, then its behavior checked.
Then, for every module, two copies in one state (this one and a newer one made from it, MINOR + 1
with a marker in its impl) in both load orders: the newest MINOR is installed whichever loads
first, every plugin's binding reaches it, and the state the first copy made is kept. Last, loading
all of them costs nothing: no frame, event, timer or OnUpdate at load, and the dev .toc's
"GloweyLib" binds nothing.

    python -I tests/modcheck.py            every case
    python -I tests/modcheck.py Items AH   only the cases whose name starts with one of these
"""
import os
import re
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as C  # noqa: E402

# module file -> (global, binding name in ns)
NEW = {
    "Locale.lua": ("GloweyLocale", "Locale"),
    "Text.lua": ("GloweyText", "Text"),
    "Items.lua": ("GloweyItems", "Items"),
    "Settings.lua": ("GloweySettings", "Settings"),
    "AH.lua": ("GloweyAH", "AH"),
    "Handover.lua": ("GloweyHandover", "Handover"),
    "Clash.lua": ("GloweyClash", "Clash"),
    "Dock.lua": ("GloweyDock", "Dock"),
}

PRELUDE = r"""
FAILS = {}
function ok(cond, msg) if not cond then FAILS[#FAILS + 1] = tostring(msg) end end
local function show(v) return (tostring(v):gsub("[\128-\255]", function(c) return ("\\x%02X"):format(c:byte()) end)) end
function eq(a, b, msg) if a ~= b then FAILS[#FAILS + 1] = tostring(msg) .. ": got " .. show(a) .. ", want " .. show(b) end end
EVENTS_T = nil
do local i = 1 while true do local k, v = debug.getupvalue(Fire, i) if not k then break end if k == "EVENTS" then EVENTS_T = v end i = i + 1 end end
function Registered(event) local n = 0 for _ in pairs(EVENTS_T[event] or {}) do n = n + 1 end return n end
"""


def lib_src(name):
    with open(os.path.join(C.LIB, name), encoding="utf-8-sig") as f:
        return f.read()


def newer(src, marker="new"):
    """The same module one MINOR up, its impl carrying I.Marker() -> marker."""
    m = re.search(r"^local MINOR = (\d+)", src, re.M)
    src = src[:m.start()] + "local MINOR = %d" % (int(m.group(1)) + 1) + src[m.end():]
    tail = "\n\treturn I\nend)()"
    assert src.count(tail) == 1, "impl tail not found once"
    return src.replace(tail, "\n\tI.Marker = function() return %r end%s" % (marker, tail))


class State:
    def __init__(self):
        self.L, self.comp = C.lua()
        self.L.execute(PRELUDE)
        self.g = self.L.globals()
        self.nss = {}

    def ns(self, addon):
        if addon not in self.nss:
            self.nss[addon] = self.L.eval("{}")
            self.g["NS_" + addon] = self.nss[addon]
        return self.nss[addon]

    def load(self, name, addon="TestAddon", src=None):
        fn = self.comp(src if src is not None else lib_src(name), "@" + addon + "/Libs/GloweyLib/" + name)
        fn(addon, self.ns(addon))

    def run(self, code):
        self.L.execute(code)

    def fails(self):
        F = self.g.FAILS
        out = [F[i] for i in range(1, len(F) + 1)] + list(getattr(self, "fails_extra", []))
        E = self.g.ERRORS
        out += ["Lua error: " + E[i][:300] for i in range(1, len(E) + 1)]
        return out


CASES = []


def case(fn):
    CASES.append(fn)
    return fn


# ---------------------------------------------------------------------------------------------
# Locale
# ---------------------------------------------------------------------------------------------
@case
def Locale_english():
    s = State()
    s.load("Locale.lua")
    s.run(r"""
local ns = NS_TestAddon
local L = ns.Locale.New("TestAddon", ns, { Armor = "STAT_ARMOR" })
eq(L, ns.L, "New returns ns.L")
eq(ns.LOCALE, "enUS", "LOCALE on an English game")
eq(L["Size"], "Size", "a miss gives the key")
eq(rawget(L, "Size"), nil, "nothing written on a miss")
STAT_ARMOR = "Rüstung"
eq(L["Armor"], "Armor", "an English game keeps ours")
eq(ns.Plural(1, "%d cat", "%d cats"), "1 cat", "one")
eq(ns.Plural(0, "%d cat", "%d cats"), "0 cats", "zero")
eq(ns.Plural(2, "%d cat", "%d cats"), "2 cats", "many")
eq(ns.GameText("STAT_ARMOR", "ours"), "ours", "GameText on an English game")
INVTYPE_HEAD = "Head"
""")
    return s


@case
def Locale_russian():
    s = State()
    s.load("Locale.lua")
    s.run(r"""
GetLocale = function() return "ruRU" end
STAT_ARMOR = "Броня"
LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Маг" }
local ns = NS_TestAddon
local L = ns.Locale.New("TestAddon", ns, { Armor = "STAT_ARMOR", Missing = "NO_SUCH_GLOBAL" })
eq(ns.LOCALE, "ruRU", "LOCALE")
eq(L["Armor"], "Броня", "the game's word stands in")
L["Armor"] = "theirs"
eq(L["Armor"], "Броня", "a file's line for a GAME key loses to the game's")
L["Missing"] = "Нет"
eq(L["Missing"], "Нет", "no global: the file's line")
eq(ns.GameText("STAT_ARMOR", "ours"), "Броня", "GameText on a Russian game")
L["%s (%s)"] = "%s (%s)"
eq(ns.GameTagged("Arcane (Mage)", 1459, "MAGE"), "Spell1459 (Маг)", "GameTagged")
local function P(n) return ns.Plural(n, "%d one", "%d many", "%d few") end
eq(P(1), "1 one", "ru 1") eq(P(21), "21 one", "ru 21") eq(P(11), "11 many", "ru 11")
eq(P(2), "2 few", "ru 2") eq(P(24), "24 few", "ru 24") eq(P(12), "12 many", "ru 12")
eq(P(5), "5 many", "ru 5") eq(P(-3), "-3 few", "ru -3")
eq(ns.Plural(3, "%d one", "%d many"), "3 many", "ru few missing: many")
""")
    return s


@case
def Locale_rules():
    s = State()
    s.load("Locale.lua")
    s.run(r"""
local function make(client, opts, setup)
	GetLocale = function() return client end
	if setup then setup() end
	local ns = {}
	NS_TestAddon.Locale.New("TestAddon", ns, {}, opts)
	return ns
end
local fr = make("frFR")
eq(fr.Plural(0, "%d one", "%d many"), "0 one", "fr 0") eq(fr.Plural(2, "%d one", "%d many"), "2 many", "fr 2")
local ko = make("koKR")
eq(ko.Plural(1, "%d one", "%d many"), "1 many", "ko single form")
local tw = make("zhTW")
eq(tw.Plural(1, "%d one", "%d many"), "1 one", "zhTW format: the English rule (no zhTW file)")
local twp = make("zhTW", { plural = "pick" })
eq(twp.Plural(1, "one", "many"), "many", "zhTW pick: single form")
local twk = make("zhTW", { plural = "key" })
eq(twk.Plural(1, "%d a", "%d b"), "%d b", "zhTW key: single form")
local gb = make("enGB")
eq(gb.LOCALE, "enUS", "enGB folds to enUS")
local mx = make("esMX")
eq(mx.LOCALE, "esES", "esMX folds to esES")
-- Picked on Glowey's Plugins' General page: own settings, then the shared Host state if newer.
local own = make("enUS", nil, function() TestAddonSettings = { general = { language = "deDE" }, generalAt = 5 } end)
eq(own.LOCALE, "deDE", "own <Addon>Settings pick")
local host = make("enUS", nil, function() GloweyHost = { state = { general = { language = "frFR" }, generalAt = 10 } } end)
eq(host.LOCALE, "frFR", "Host's newer pick wins")
GloweyHost = { state = { general = { language = "ruRU" }, generalAt = 1 } }
local older = make("enUS")
eq(older.LOCALE, "deDE", "Host's older pick loses to the plugin's own")
GloweyHost, TestAddonSettings = nil, nil
local bad = make("enUS", nil, function() TestAddonSettings = { general = { language = "xxXX" } } end)
eq(bad.LOCALE, "enUS", "a language without files: the game's")
TestAddonSettings = nil
-- Daylight UI's pick wins over Host's.
local dui = make("enUS", nil, function()
	DaylightUI = { API = { major = 1 }, LOCALE = "esMX", CLIENT_LOCALE = "enUS" }
	GloweyHost = { state = { general = { language = "frFR" }, generalAt = 99 } }
end)
eq(dui.LOCALE, "esES", "Daylight UI's pick (folded)")
local saved = make("enUS", nil, function()
	DaylightUI = { API = { major = 1 }, LOCALE = "enUS", CLIENT_LOCALE = "enUS" }
	DaylightUIDB = { language = "koKR" }
end)
eq(saved.LOCALE, "koKR", "Daylight UI's saved pick, not on yet")
DaylightUI, DaylightUIDB, GloweyHost = nil, nil, nil
-- Picked in another language than the game's: the game's words don't stand in.
STAT_ARMOR = "Броня"
GetLocale = function() return "ruRU" end
TestAddonSettings = { general = { language = "deDE" } }
local ns = {}
NS_TestAddon.Locale.New("TestAddon", ns, { Armor = "STAT_ARMOR" })
eq(ns.LOCALE, "deDE", "picked German on a Russian game")
eq(ns.L["Armor"], "Armor", "the game's Russian doesn't stand in for German")
TestAddonSettings = nil
-- opts.daylight: Daylight UI's own lines before the English key.
GetLocale = function() return "deDE" end
DaylightUI = { API = { major = 1 }, LOCALE = "deDE", CLIENT_LOCALE = "deDE",
	L = setmetatable({ Font = "Schrift" }, { __index = function(_, k) return k end }) }
local sk = make("deDE", { daylight = true })
eq(sk.L["Font"], "Schrift", "Daylight UI's line")
eq(sk.L["Nope"], "Nope", "no line anywhere: the key")
rawset(sk.L, "Font", "Mine")
eq(sk.L["Font"], "Mine", "the plugin's own line first")
DaylightUI = nil
-- opts.gameText = "always"
INVTYPE_HEAD = "Head"
local gear = make("enUS", { gameText = "always" })
eq(gear.GameText("INVTYPE_HEAD", "ours"), "Head", "GameText always")
eq(gear.GameText("NO_SUCH", "ours"), "ours", "GameText without the global")
-- opts.plural = "pick" / "key"
local pick = make("ruRU", { plural = "pick" })
eq(pick.Plural(3, "one", "many", "few"), "few", "pick few")
eq(pick.Plural(3, "one", "many"), "many", "pick few missing")
eq(pick.Plural(1, "one", "many"), "one", "pick one")
local key = make("ruRU", { plural = "key" })
key.L["%d recipe"] = "R1"
key.L["%d recipes"] = "R5"
key.L["%d recipes|few"] = "R2"
eq(key.Plural(1, "%d recipe", "%d recipes"), "R1", "key one")
eq(key.Plural(2, "%d recipe", "%d recipes"), "R2", "key few from <many>|few")
eq(key.Plural(5, "%d recipe", "%d recipes"), "R5", "key many")
local key2 = make("ruRU", { plural = "key" })
eq(key2.Plural(2, "%d a", "%d b"), "%d b", "key few missing: many")
local keyen = make("enUS", { plural = "key" })
eq(keyen.Plural(1, "%d a", "%d b"), "%d a", "key English one")
""")
    return s


# ---------------------------------------------------------------------------------------------
# Text
# ---------------------------------------------------------------------------------------------
@case
def Text_letters():
    s = State()
    s.load("Text.lua")
    s.run(r"""
local T = NS_TestAddon.Text
eq(T.CharCount("Élise"), 5, "CharCount")
eq(T.CharCount("Привет"), 6, "CharCount Cyrillic")
eq(T.CharCount(nil), 0, "CharCount nil")
eq(T.FirstChar("Élise"), "É", "FirstChar")
eq(T.CutBytes("Élise", 1), "", "CutBytes never half a letter")
eq(T.CutBytes("Élise", 3), "Él", "CutBytes")
eq(T.CutBytes("abc", 10), "abc", "CutBytes short")
eq(T.Fold("ÉLISE"), "élise", "Fold Latin-1")
eq(T.Fold("ПРИВЕТ Ёж"), "привет ёж", "Fold Cyrillic")
eq(T.Fold("ŁÓDŹ"), "łódź", "Fold Latin Extended-A")
eq(T.Fold("ABC"), "abc", "Fold A to Z")
eq(T.Fold(nil), nil, "Fold non-string")
eq(T.UpperFirst("élise"), "Élise", "UpperFirst")
eq(T.UpperFirst("ёж"), "Ёж", "UpperFirst Cyrillic")
eq(T.UpperFirst("abc"), "Abc", "UpperFirst ASCII")
local fs = CreateFrame("Frame"):CreateFontString()
fs:SetText("abc")
eq(T.Width(fs), 21, "Width")
issecretvalue = function(v) return type(v) == "number" end
eq(T.Width(fs), nil, "a secret width")
eq(T.Money(500), "", "a secret amount")
issecretvalue = nil
eq(T.Width(nil), nil, "Width nil")
""")
    return s


@case
def Text_money_who():
    s = State()
    s.load("Text.lua")
    s.run(r"""
local T = NS_TestAddon.Text
eq(T.Money(10203), "1g 2s 3c", "Money fallback")
eq(T.Money(-500, true), "-5s 0c", "Money signed loss")
eq(T.Money(-500), "0c", "Money unsigned loss: 0")
eq(T.Money(nil), "0c", "Money nil")
GetMoneyString = function(c, sep) return "GMS" .. c end
eq(T.Money(7), "GMS7", "the game's GetMoneyString")
DaylightUI = { MoneyString = function(c) return "DUI" .. c end }
eq(T.Money(7), "DUI7", "Daylight UI's MoneyString first")
eq(T.Money(-7, true), "-DUI7", "signed through Daylight UI")
DaylightUI = { MoneyString = function() error("boom") end }
eq(T.Money(7), "GMS7", "a failing MoneyString falls back")
DaylightUI, GetMoneyString = nil, nil
eq(T.Guid(), "Player-1-00000001", "Guid")
-- CharKey: a new character with no realm name takes a copy of its only old record.
local records = { ["Tester-Old Realm"] = { x = 1, t = { y = 2 } } }
local owners = {}
local key = T.CharKey(records, owners)
eq(key, "Tester-", "CharKey's key without a realm")
eq(owners["Player-1-00000001"], "Tester-", "the GUID owns it")
eq(records["Tester-"].x, 1, "the old record copied")
ok(records["Tester-"].t ~= records["Tester-Old Realm"].t, "a deep copy")
ok(records["Tester-Old Realm"] ~= nil, "the old record kept")
eq(T.CharKey(records, owners), "Tester-", "the same key again")
-- Another character holds "Tester-": this one is kept by its GUID.
local r2, o2 = { ["Tester-"] = { z = 1 } }, { ["Player-2-0002"] = "Tester-" }
local k2 = T.CharKey(r2, o2)
eq(k2, "Player-1-00000001", "a shared name: kept by GUID")
eq(r2[k2].z, 1, "takes a copy of the record it shared")
-- A "Name-<realm>" record another GUID holds is not taken; two to choose from: none.
local r3, o3 = { ["Tester-A"] = { a = 1 } }, { ["Player-9-0009"] = "Tester-A" }
local k3 = T.CharKey(r3, o3)
eq(r3[k3].a, nil, "another character's record not copied")
local r4 = { ["Tester-A"] = { a = 1 }, ["Tester-B"] = { b = 1 } }
local k4 = T.CharKey(r4, {})
eq(next(r4[k4]), nil, "two to choose from: none copied")
-- Daylight UI's own key for this character first.
DaylightUI = { DB = { ShortKey = function() return "Tester-B" end } }
local r5 = { ["Tester-A"] = { a = 1 }, ["Tester-B"] = { b = 1 } }
local k5 = T.CharKey(r5, {})
eq(r5[k5].b, 1, "DB.ShortKey's record")
DaylightUI = nil
GetRealmName = function() return "Realm" end
local r6 = {}
eq(T.CharKey(r6, {}), "Tester-Realm", "a realm name: Name-Realm")
GetRealmName = function() return "" end
UnitGUID = function() return nil end
eq(T.CharKey({}, {}), nil, "no GUID yet: nil")
eq(T.Guid(), nil, "Guid nil")
""")
    return s


# ---------------------------------------------------------------------------------------------
# Items
# ---------------------------------------------------------------------------------------------
@case
def Items_waits():
    s = State()
    s.load("Items.lua")
    s.run(r"""
CACHED, ASKED, GOT = {}, {}, {}
C_Item.IsItemDataCachedByID = function(id) return CACHED[id] == true end
C_Item.RequestLoadItemDataByID = function(id) ASKED[#ASKED + 1] = id end
C_Item.GetItemNameByID = function(id) return CACHED[id] and ("Item" .. id) or nil end
C_Item.DoesItemExistByID = function(id) return id ~= 404 end
local I = NS_TestAddon.Items
eq(Registered("GET_ITEM_INFO_RECEIVED"), 0, "nobody hears the event at load")
CACHED[1] = true
eq(I.Want(1, "a", function() GOT[#GOT + 1] = "cached" end), true, "cached: true at once")
eq(#GOT, 0, "fn not called for a cached item")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 0, "nothing waits yet")
eq(I.Want(5, "a", function(id, ok) GOT[#GOT + 1] = "a" .. id .. tostring(ok) end), false, "a wait")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 1, "heard while waiting")
I.Want(5, "b", function(id, ok) GOT[#GOT + 1] = "b" .. id .. tostring(ok) end)
I.Want(5, "b", function(id, ok) GOT[#GOT + 1] = "B" .. id .. tostring(ok) end)
I.Want(6, "a", function(id, ok) GOT[#GOT + 1] = "a" .. id .. tostring(ok) end)
eq(ASKED[1], 5, "the load asked for")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 1, "one frame")
ok(I.Waiting(5) and I.Waiting(5, "b") and not I.Waiting(5, "c"), "Waiting")
Fire("GET_ITEM_INFO_RECEIVED", 7, true)
eq(#GOT, 0, "another item: nobody called")
Fire("GET_ITEM_INFO_RECEIVED", 5, true)
table.sort(GOT)
eq(table.concat(GOT, ","), "B5true,a5true", "both owners once, the newer fn for b")
eq(I.Waiting(5), false, "5 let go")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 1, "6 still waits")
Fire("GET_ITEM_INFO_RECEIVED", 5, true)
eq(#GOT, 2, "a second event for 5: nobody")
I.Drop("a")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 0, "Drop: nothing waits, nothing heard")
eq(GloweyItems.state.count, 0, "count")
-- A wait from inside a wait's fn is heard.
GOT = {}
I.Want(8, "x", function() I.Want(9, "x", function(id) GOT[#GOT + 1] = id end) end)
Fire("GET_ITEM_INFO_RECEIVED", 8, true)
eq(Registered("GET_ITEM_INFO_RECEIVED"), 1, "waiting again inside fn")
Fire("GET_ITEM_INFO_RECEIVED", 9, false)
eq(GOT[1], 9, "the inner wait ran")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 0, "and let go")
-- An fn that errors doesn't stop the others.
local n = 0
I.Want(10, "e", function() error("boom") end)
I.Want(10, "f", function() n = n + 1 end)
Fire("GET_ITEM_INFO_RECEIVED", 10, true)
eq(n, 1, "the other fn ran")
eq(#ERRORS, 1, "the error reported once")
table.remove(ERRORS)
-- A failed load: success false.
local said
I.Want(11, "g", function(_, ok) said = ok end)
Fire("GET_ITEM_INFO_RECEIVED", 11, false)
eq(said, false, "success false handed on")
-- An item that doesn't exist: no wait.
eq(I.Want(404, "h", function() end), false, "no such item")
eq(I.Waiting(404), false, "not waited for")
eq(Registered("GET_ITEM_INFO_RECEIVED"), 0, "nothing heard")
-- Bad IDs.
eq(I.Want(nil, "a", function() end), false, "nil id")
eq(I.Want("12x", "a", function() end), false, "bad id")
eq(I.Want(12, nil, function() end), false, "no owner")
-- Drop one item of an owner.
I.Want(20, "k", function() end) I.Want(21, "k", function() end)
I.Drop("k", 20)
ok(not I.Waiting(20) and I.Waiting(21), "Drop(owner, item)")
I.Drop("k")
-- Name and Info.
CACHED[30] = true
eq(I.Name(30, "?"), "Item30", "Name")
local before = #ASKED
eq(I.Name(31, "?"), "?", "Name fallback")
eq(ASKED[#ASKED], 31, "Name asks the game to load it")
eq(I.Waiting(31), false, "Name waits for nothing")
C_Item.GetItemInfo = function(id) if id == 40 then return "Forty", "link", 3 end error("boom") end
local a, b, c = I.Info(40)
ok(a == "Forty" and b == "link" and c == 3, "Info's answers")
eq(select("#", I.Info(41)), 0, "Info guarded")
""")
    return s


@case
def Items_load_result_and_no_request():
    s = State()
    s.load("Items.lua")
    s.run(r"""
CACHED, ASKED, GOT = {}, {}, {}
C_Item.IsItemDataCachedByID = function(id) return CACHED[id] == true end
C_Item.RequestLoadItemDataByID = function(id) ASKED[#ASKED + 1] = id end
C_Item.DoesItemExistByID = function(id) return id ~= 404 end
local I = NS_TestAddon.Items
local function heard() return Registered("GET_ITEM_INFO_RECEIVED"), Registered("ITEM_DATA_LOAD_RESULT") end
local a, b = heard()
ok(a == 0 and b == 0, "neither event heard at load")
-- ITEM_DATA_LOAD_RESULT, heard only while something waits.
I.Want(5, "a", function(id, ok) GOT[#GOT + 1] = "a" .. id .. tostring(ok) end)
a, b = heard()
ok(a == 1 and b == 1, "both heard while waiting")
-- A failed load: fn(id, false) once, the wait dropped.
Fire("ITEM_DATA_LOAD_RESULT", 5, false)
eq(table.concat(GOT, ","), "a5false", "a failed load: false")
eq(I.Waiting(5), false, "and the wait dropped")
Fire("GET_ITEM_INFO_RECEIVED", 5, true)
Fire("ITEM_DATA_LOAD_RESULT", 5, false)
eq(#GOT, 1, "called once only")
a, b = heard()
ok(a == 0 and b == 0, "nothing waits: neither heard")
-- A load that went through: true, and the GET_ITEM_INFO_RECEIVED after it finds nobody.
GOT = {}
I.Want(6, "a", function(id, ok) GOT[#GOT + 1] = "a" .. id .. tostring(ok) end)
I.Want(6, "b", function(id, ok) GOT[#GOT + 1] = "b" .. id .. tostring(ok) end)
Fire("ITEM_DATA_LOAD_RESULT", 6, true)
Fire("GET_ITEM_INFO_RECEIVED", 6, true)
table.sort(GOT)
eq(table.concat(GOT, ","), "a6true,b6true", "each owner once")
-- A secret item ID: nobody.
issecretvalue = function(v) return v == "s" end
I.Want(7, "a", function() GOT[#GOT + 1] = "secret" end)
Fire("ITEM_DATA_LOAD_RESULT", "s", false)
eq(I.Waiting(7), true, "a secret ID touches no wait")
issecretvalue = nil
I.Drop("a")
-- noRequest: waits without asking the game.
ASKED = {}
eq(I.Want(8, "r", function(id, ok) GOT[#GOT + 1] = "r" .. id end, true), false, "noRequest: a wait")
eq(#ASKED, 0, "nothing asked of the game")
eq(I.Waiting(8, "r"), true, "waiting")
Fire("GET_ITEM_INFO_RECEIVED", 8, true)
eq(GOT[#GOT], "r8", "heard")
CACHED[9] = true
eq(I.Want(9, "r", function() end, true), true, "noRequest, cached: true at once")
eq(I.Waiting(9), false, "no wait")
eq(I.Want(404, "r", function() end, true), false, "noRequest, no such item")
eq(I.Waiting(404), false, "not waited for")
eq(#ASKED, 0, "still nothing asked")
I.Want(10, "r", function() end)
eq(ASKED[1], 10, "without noRequest the game is asked")
I.Drop("r")
-- Wait: whatever the cache says, nothing asked.
ASKED = {}
CACHED[11] = true
eq(I.Wait(11, "w", function(id, ok) GOT[#GOT + 1] = "w" .. id .. tostring(ok) end), true, "Wait on a cached item")
eq(I.Waiting(11, "w"), true, "waits")
eq(#ASKED, 0, "nothing asked")
a, b = heard()
ok(a == 1 and b == 1, "heard while it waits")
I.Wait(11, "w", function(id, ok) GOT[#GOT + 1] = "W" .. id .. tostring(ok) end)
Fire("ITEM_DATA_LOAD_RESULT", 11, false)
eq(GOT[#GOT], "W11false", "the newer fn, once, false")
eq(I.Waiting(11), false, "dropped")
eq(I.Wait(404, "w", function() end), true, "Wait doesn't ask whether it exists")
eq(I.Wait(nil, "w", function() end), false, "bad id")
eq(I.Wait(12, nil, function() end), false, "no owner")
eq(I.Wait(12, "w", nil), false, "no fn")
I.Drop("w")
a, b = heard()
ok(a == 0 and b == 0, "all let go")
eq(GloweyItems.state.count, 0, "count")
""")
    return s


# ---------------------------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------------------------
SETTINGS_FAKE = r"""
STORE, READS, HANDLERS = {}, 0, {}
local function fire(ev, ...) for _, fn in ipairs(HANDLERS[ev] or {}) do fn(...) end end
FireApi = fire
local API = { major = 1 }
function API.GetSetting(scope, path) READS = READS + 1 if scope ~= "TestAddon" then return nil end return STORE[path] end
function API.For(name) return { On = function(ev, fn) HANDLERS[ev] = HANDLERS[ev] or {} table.insert(HANDLERS[ev], fn) end } end
local DUI = { API = API }
function DUI:Set(scope, path, v)
	if SAY_NO then return false end
	STORE[path] = v
	fire("SettingChanged", scope, path, v)
	return true
end
NS_TestAddon.API, NS_TestAddon.DUI = API, DUI
"""


@case
def Settings_reader():
    s = State()
    s.ns("TestAddon")
    s.run(SETTINGS_FAKE)
    s.load("Settings.lua")
    s.run(r"""
local S = NS_TestAddon.Settings.New("TestAddon", { a = 1, nested = { b = 2 }, ["flat.c"] = 3, off = false })
eq(#(HANDLERS.Login or {}), 1, "Login heard")
eq(#(HANDLERS.SettingChanged or {}), 1, "SettingChanged heard")
STORE.a = 5
eq(S.Get("a"), 5, "the API's value")
STORE.a = 6
eq(S.Get("a"), 6, "not kept before login")
FireApi("Login")
STORE.a = 7
eq(S.Get("a"), 7, "after login")
STORE.a = 8
local r = READS
eq(S.Get("a"), 7, "kept")
eq(READS, r, "kept: the API not asked")
FireApi("SettingChanged", "Other", "a")
eq(S.Get("a"), 7, "another addon's change: still kept")
FireApi("SettingChanged", "TestAddon", "x")
eq(S.Get("a"), 8, "our change: read again")
eq(S.Get("nested.b"), 2, "a nested default")
eq(S.Get("flat.c"), 3, "a flat default with a dot")
eq(S.Get("off"), false, "a false default")
eq(S.Get("none"), nil, "no default")
STORE["nested.b"] = 9
eq(S.Get("nested.b"), 9, "a default is never kept")
local R = S.Reader("nested")
eq(R("b"), 9, "Reader")
STORE.off = false
eq(S.Get("off"), false, "a false value")
r = READS
eq(S.Get("off"), false, "a false value kept")
eq(READS, r, "false kept")
eq(S.Set("a", 10), true, "Set")
eq(S.Get("a"), 10, "Set then Get")
SAY_NO = true
eq(S.Set("a", 11), false, "Set refused")
SAY_NO = nil
STORE.a = 12
S.Forget()
eq(S.Get("a"), 12, "Forget")
eq(NS_TestAddon.Settings.New("TestAddon"), S, "New again: the same reader")
eq(S.Defaults.a, 1, "Defaults")
-- Without an API: defaults; Set false.
local ns2 = {}
NS_TestAddon.Settings.Bind("Bare", ns2)
local B = NS_TestAddon.Settings.New("Bare", { q = 4 })
eq(B.Get("q"), 4, "no API: the default")
eq(B.Set("q", 5), false, "no API: Set false")
-- An API that errors.
local ns3 = { API = { major = 1, GetSetting = function() error("boom") end } }
local E = NS_TestAddon.Settings.New("Err", { q = 6 }, ns3)
eq(E.Get("q"), 6, "an erroring API: the default")
-- Logged in already at New: kept at once.
LOGGED_IN = true
local ns4 = { API = { major = 1, GetSetting = function() READS = READS + 1 return 1 end } }
local K = NS_TestAddon.Settings.New("Late", {}, ns4)
K.Get("x") r = READS K.Get("x")
eq(READS, r, "logged in at New: kept")
""")
    return s


@case
def Settings_on_host():
    # The real stand-in: Host.lua's API.For(addon).On and DUI:Set, without Daylight UI.
    s = State()
    s.load("Host.lua")
    s.load("Settings.lua")
    s.run(r"""
local ns = NS_TestAddon
local S = ns.Settings.New("TestAddon", { a = 1, b = true })
pcall(function()
	ns.DUI:RegisterPlugin("TestAddon", { title = "Test", short = "Test" })
	ns.DUI:RegisterModule("TestAddon", { plugin = "TestAddon", label = "Test", defaults = { a = 1, b = true }, options = { pages = {} } })
end)
LOADED_ADDONS = { TestAddon = true }
Fire("ADDON_LOADED", "TestAddon")
LOGGED_IN = true
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers(5)
eq(S.Get("a"), 1, "the default through Host")
eq(S.Set("a", 7), true, "Set through Host's DUI:Set")
eq(S.Get("a"), 7, "read back")
ns.DUI:Set("TestAddon", "a", 9)
eq(S.Get("a"), 9, "a write elsewhere: SettingChanged dropped the kept value")
eq(S.Get("b"), true, "b")
""")
    return s


# Settings of a session without Daylight UI put into a Daylight UI profile at login (Host.lua, TakeIn).
# On a start profile nobody saved (DB.Unsaved), any write makes it a saved one and ends Daylight UI's
# setup guide: the plugin's own marks alone (its module's `marks`) aren't put in there.
def _take_in(values, marks, unsaved, sets, what):
    """values: the saved copy; marks: the module's; sets: the paths written, sorted."""
    s = State()
    s.run(r"""
PROFILE, SETS, HEARD = { lookTaken = false, mapSwitches = {}, size = 1, color = "red" }, {}, {}
local MOD = { enabled = true, marks = %s, defaults = { lookTaken = false, mapSwitches = {}, size = 1, color = "red" } }
local function At(path)
	local t = PROFILE
	for part in path:gmatch("[^%%.]+") do
		if type(t) ~= "table" then return nil end
		t = t[part]
	end
	return t
end
DaylightUI = { API = { major = 1, On = function(event, fn) HEARD[event] = HEARD[event] or {} table.insert(HEARD[event], fn) end },
	DB = { Unsaved = function() return %s end } }
function DaylightUI:GetModule(name) return name == "TestAddon" and MOD or nil end
function DaylightUI:Get(name, path) if name == "TestAddon" then return At(path) end end
function DaylightUI:Set(name, path, value)
	SETS[#SETS + 1] = path
	local head, last = path:match("^(.*)%%.([^%%.]+)$")
	local t = head and At(head) or PROFILE
	t[last or path] = value
	for _, fn in ipairs(HEARD.SettingChanged or {}) do fn(name, path, value) end
	return true
end
TestAddonSettings = { from = "standalone", movers = {}, values = %s }
""" % (marks, "true" if unsaved else "false", values))
    s.load("Host.lua")
    s.run(r"""
eq(NS_TestAddon.standalone, false, "(with Daylight UI)")
Fire("ADDON_LOADED", "TestAddon")
ok(HEARD.Login and #HEARD.Login > 0, "(Host.lua hears its login)")
for _, fn in ipairs(HEARD.Login or {}) do fn() end
table.sort(SETS)
eq(table.concat(SETS, " "), "%s", "%s")
eq(TestAddonSettings.from, "dui", "the copy is Daylight UI's from now on")
""" % (sets, what))
    return s


MARKS = "{ lookTaken = true, mapSwitches = true }"
ONLY_MARKS = "{ lookTaken = true, mapSwitches = { roads = true } }"


@case
def Host_take_in_marks_alone_not_put():
    return _take_in(ONLY_MARKS, MARKS, True, "", "marks alone on a start profile: nothing written")


@case
def Host_take_in_marks_with_a_changed_setting():
    return _take_in("{ lookTaken = true, mapSwitches = { roads = true }, size = 3 }", MARKS, True,
                    "lookTaken mapSwitches.roads size", "a setting changed too: all of it")


@case
def Host_take_in_module_without_marks():
    return _take_in(ONLY_MARKS, "nil", True, "lookTaken mapSwitches.roads", "no marks named: all of it, as before")


@case
def Host_take_in_marks_on_a_saved_profile():
    return _take_in(ONLY_MARKS, MARKS, False, "lookTaken mapSwitches.roads", "a saved profile: all of it, as before")


# ---- marks kept for later (begin): remove down to "(end)" if that repair isn't made ----
def _next_login(s):
    """Another session with the same saved files: the profile and the copy stay, Host.lua and what listened are new."""
    s.run("HEARD, GloweyHost = {}, nil\nfor event in pairs(EVENTS_T) do EVENTS_T[event] = nil end")
    s.nss.pop("TestAddon")
    s.load("Host.lua")
    s.run(r"""
Fire("ADDON_LOADED", "TestAddon")
ok(HEARD.Login and #HEARD.Login > 0, "(Host.lua hears the next login)")
for _, fn in ipairs(HEARD.Login or {}) do fn() end
RunTimers(5)
""")


def _marks_later(change, roads):
    """Marks alone on a start profile: nothing written at this login or the next; `change` then makes it a saved
    profile, as Daylight UI's Set does (Core.lua: DB.Keep, then SettingChanged). By the login after it at the latest
    the marks are there (at once is right too)."""
    s = _take_in(ONLY_MARKS, MARKS, True, "", "at login: nothing written")
    _next_login(s)
    s.run(r"""
eq(#SETS, 0, "another login, still a start profile: nothing written")
DaylightUI.DB.Unsaved = function() return false end
""" + change + "\nRunTimers(5)")
    _next_login(s)
    s.run(r"""
eq(PROFILE.lookTaken, true, "the profile saved: the mark is there")
eq(PROFILE.mapSwitches.roads, %s, "and the one in a group")
for _, path in ipairs(SETS) do
	local top = path:match("^[^%%.]+")
	ok(top == "lookTaken" or top == "mapSwitches", "no other setting written: " .. path)
end
eq(PROFILE.size, 1, "size as it was")
eq(PROFILE.color, "red", "color as it was")
""" % roads)
    return s


@case
def Host_marks_later_once_the_profile_is_saved():
    return _marks_later('for _, fn in ipairs(HEARD.SettingChanged or {}) do fn("general", "scale", 1) end', "true")


@case
def Host_marks_later_keep_one_set_since():
    # The change that saves the profile is a mark itself: that one stays as set, the other comes.
    return _marks_later('DaylightUI:Set("TestAddon", "mapSwitches.roads", false)', "false")
# ---- marks kept for later (end) ----


@case
def Host_secret_tests():
    # A secret IsShown / GetAlpha (this client's secret values): no comparison, no error; a secret
    # one counts as not shown. A table stands in for a secret, so comparing it errors.
    s = State()
    s.load("Host.lua")
    s.run(r"""
local ns = NS_TestAddon
local SECRET = {}
issecretvalue = function(v) return v == SECRET end
local S, I = GloweyHost.state, GloweyHost.impl
local was = S.win
S.win = { IsShown = function() return true end, GetAlpha = function() return SECRET end }
local okA, shown = pcall(ns.Host.OptionsShown)
ok(okA, "OptionsShown with a secret alpha: no error")
eq(shown, false, "a secret alpha: not shown")
S.win.IsShown = function() return SECRET end
S.win.GetAlpha = function() return 1 end
okA, shown = pcall(ns.Host.OptionsShown)
ok(okA, "OptionsShown with a secret shown state: no error")
eq(shown, false, "a secret shown state: not shown")
S.win.IsShown = function() return true end
eq(ns.Host.OptionsShown(), true, "plain and opaque: shown")
S.win = was
local placed = 0
local realPlace = I.PlaceTipNow
I.PlaceTipNow = function() placed = placed + 1 end
local owner = {}
local tip = { gloweyPlaced = { owner = owner }, GetOwner = function() return owner end,
	GetAnchorType = function() return "ANCHOR_NONE" end, IsShown = function() return SECRET end }
ok(pcall(I.ReplaceTip, tip), "ReplaceTip with a secret shown state: no error")
eq(placed, 0, "a secret shown state: not placed again")
tip.IsShown = function() return true end
I.ReplaceTip(tip)
eq(placed, 1, "shown: placed again")
I.PlaceTipNow = realPlace
issecretvalue = nil
""")
    return s


# The game's controller calls refuse addon code in a fight and say "Interface action failed because
# of an AddOn" (Blizzard_GamepadSmartNavigation/SecureHelper.lua): they wait for its end.
FIGHT_SETUP = r"""
FIGHT, RESTRICT = false, false
InCombatLockdown = function() return FIGHT end
C_RestrictedActions = { IsAddOnRestrictionActive = function(kind)
	return RESTRICT and kind == Enum.AddOnRestrictionType.Combat end }
MARKED = {}
SmartNavigation_MarkFrameIgnored = function(f) MARKED[#MARKED + 1] = f end
"""


@case
def Host_after_fight():
    s = State()
    s.run(FIGHT_SETUP)
    s.load("Host.lua")
    s.run(r"""
local ns = NS_TestAddon
local base = Registered("PLAYER_REGEN_ENABLED")
local ran = 0
eq(ns.Host.Fighting(), false, "no fight")
eq(ns.Host.AfterFight(function() ran = ran + 1 end, "a"), true, "out of a fight: now")
eq(ran, 1, "run at once")
eq(Registered("PLAYER_REGEN_ENABLED"), base, "and nothing listens")
FIGHT = true
eq(ns.Host.Fighting(), true, "the lockdown is a fight")
eq(ns.Host.AfterFight(function() ran = ran + 10 end, "a"), false, "in a fight: waits")
ns.Host.AfterFight(function() ran = ran + 100 end, "a")
ns.Host.PadSafe(function(x, y) ran = ran + x + y end, "b", 1000, 2000)
eq(ran, 1, "nothing runs in the fight")
eq(Registered("PLAYER_REGEN_ENABLED"), base + 1, "the fight's end is heard while something waits")
-- the lockdown ends before the restriction: still waiting
FIGHT, RESTRICT = false, true
eq(ns.Host.Fighting(), true, "the combat restriction is a fight too")
Fire("PLAYER_REGEN_ENABLED")
eq(ran, 1, "the restriction still on: still waiting")
RESTRICT = false
Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
eq(ran, 3101, "once after the fight: the latest ask for a key, and PadSafe's arguments")
eq(Registered("PLAYER_REGEN_ENABLED"), base, "nothing listens afterwards")
Fire("PLAYER_REGEN_ENABLED")
eq(ran, 3101, "and nothing runs twice")
""")
    return s


@case
def Host_grip_mark_waits_out_a_fight():
    # The thin thumb's grip is marked "not a stop" for the controller's cursor through the game's
    # own setter: refused in a fight (the /gear message, 2026-11-28), so it waits for the end.
    s = State()
    s.run(FIGHT_SETUP)
    s.load("Host.lua")
    s.run(r"""
local ns = NS_TestAddon
local ctl = { range = function() return 100 end, at = function() return 0 end, set = function() end }
local along = CreateFrame("ScrollFrame", nil, UIParent)
local thumb = along:CreateTexture()
FIGHT = true
ns.Host.Grip(thumb, along, ctl, -3)
ok(thumb.__grip ~= nil, "the grip is made in a fight")
eq(#MARKED, 0, "but not marked in it")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(#MARKED, 1, "marked once the fight is over")
eq(MARKED[1], thumb.__grip, "the grip itself")
local along2 = CreateFrame("ScrollFrame", nil, UIParent)
local thumb2 = along2:CreateTexture()
ns.Host.Grip(thumb2, along2, ctl, -3)
eq(#MARKED, 2, "out of a fight: marked at once")
ns.Host.Grip(thumb2, along2, ctl, -3)
eq(#MARKED, 2, "once per grip")
""")
    return s


PAD_KIT = r"""
CALLS = {}
local function log(name) return function(...) CALLS[#CALLS + 1] = { name, ... } end end
DaylightUI = { Pad = { On = function() return true end, Follow = log("Follow"), Settle = log("Settle"),
	Rescan = log("Rescan"), KeepOff = log("KeepOff"), Remember = log("Remember"), Scrolls = log("Scrolls"),
	Leaving = log("Leaving"), Returning = log("Returning"), Popup = log("Popup") } }
SmartNavigation_AddJumpNavigationOverride = function(b, dir) CALLS[#CALLS + 1] = { "Edge", b, dir } end
SMART_NAV_INPUT_DIRECTION = { UP = "up", DOWN = "down" }
function Count(name) local n = 0 for _, c in ipairs(CALLS) do if c[1] == name then n = n + 1 end end return n end
function Last(name) local got for _, c in ipairs(CALLS) do if c[1] == name then got = c end end return got end
"""

PAD_FIGHT = r"""
local ns = NS_TestAddon
local Pad = ns.Pad
ok(type(Pad) == "table", "ns.Pad")
local win = CreateFrame("Frame", nil, UIParent)
local row = CreateFrame("Button", nil, win)
Pad.Follow(win, function() end)
Pad.Settle(row)
eq(Count("Settle"), 1, "out of a fight: the kit settles at once")
FIGHT = true
local before = #CALLS
Pad.Settle("first")
Pad.Settle(row)
Pad.Rescan(win)
Pad.KeepOff(win)
Pad.Remember(win)
Pad.Skip(row)
Pad.Edge(row, "DOWN", function() return true end)
Pad.Leaving(win)
Pad.Returning(win)
eq(#CALLS, before, "in a fight: not one call reaches the kit or the game")
eq(#MARKED, 0, "and no mark is set")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(Count("Settle"), 2, "after the fight: one settle")
eq(Last("Settle")[2], row, "on the latest aim")
eq(Count("Rescan"), 1, "the rescan")
eq(Count("KeepOff"), 1, "keep off")
eq(Count("Remember"), 1, "remember")
eq(#MARKED, 1, "the skip mark")
eq(Count("Edge"), 1, "the edge")
eq(Count("Leaving") + Count("Returning"), 0, "leaving and returning not replayed (Daylight UI tells the game again)")
Fire("PLAYER_REGEN_ENABLED")
eq(Count("Settle"), 2, "nothing twice")
"""


POPUP_DUI = r"""
POPUPS = {}
DUI_VERSION = "2.8.1"
C_AddOns.GetAddOnMetadata = function(name, field) if name == "DaylightUI" and field == "Version" then return DUI_VERSION end end
DaylightUI = { API = { major = 1, minor = 27, On = function() end },
	-- (Daylight UI 2.8.1's Pad.Popup in short: it marks the frame and hooks its show and hide.)
	Pad = { Popup = function(frame, close) POPUPS[#POPUPS + 1] = { frame, close } frame.padPopup = true end } }
"""


@case
def Host_pad_popup():
    # D8 route 1 (W4): our frame inside a Daylight UI window takes the D-pad through Daylight UI's
    # Pad.Popup with keys of its own, only from the version that call was read in, once per frame,
    # after a fight for a protected frame; false (the caller's fallback) otherwise.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
eq(NS_TestAddon.standalone, false, "on Daylight UI")
ok(type(H.PadPopup) == "function", "Host.PadPopup")
if type(H.PadPopup) ~= "function" then return end
local pane = CreateFrame("Frame", nil, UIParent)
local keys = { { key = "A", secure = function() return { type = "item", item = "item:2555" } end } }
local wanted = function() return true end
local closed = 0
eq(H.PadPopup(pane, function() closed = closed + 1 end, { keys = keys, wanted = wanted }), true, "wired")
eq(#POPUPS, 1, "through Daylight UI's Pad.Popup")
eq(POPUPS[1] and POPUPS[1][1], pane, "on the pane")
eq(pane.padKeys, keys, "its keys on the frame before the call")
eq(pane.padWanted, wanted, "its padWanted")
if POPUPS[1] and POPUPS[1][2] then POPUPS[1][2]() end
eq(closed, 1, "B runs close()")
eq(H.PadPopup(pane, nil, { keys = keys }), true, "a second call: already wired")
eq(#POPUPS, 1, "once per frame")
-- No keys: nothing to bind, the caller's fallback.
eq(H.PadPopup(CreateFrame("Frame", nil, UIParent)), false, "no padKeys: false")
-- A frame followed as a window can't be a popup too.
local win = CreateFrame("Frame", nil, UIParent)
win.__gloweyFollowed = true
eq(H.PadPopup(win, nil, { keys = keys }), false, "a followed window: false")
eq(#POPUPS, 1, "and no popup")
-- A protected frame in a fight: after it.
local prot = CreateFrame("Frame", nil, UIParent)
rawset(prot, "IsProtected", function() return true, false end)
FIGHT = true
eq(H.PadPopup(prot, nil, { keys = keys }), true, "in a fight: will be wired")
eq(#POPUPS, 1, "not in the fight")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(#POPUPS, 2, "after the fight")
eq(POPUPS[2] and POPUPS[2][1], prot, "the protected frame")
""")
    return s


@case
def Host_pad_popup_version_gate():
    # An older Daylight UI (before 2.8.1, where Pad.Popup's keys were read) or none: false.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + 'DUI_VERSION = "2.8.0"\n')
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local pane = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup and H.PadPopup(pane, nil, { keys = { { key = "A" } } }), false, "Daylight UI 2.8.0: false")
eq(#POPUPS, 0, "no popup")
""")
    s2 = State()
    s2.load("Host.lua")
    s2.run(r"""
local H = NS_TestAddon.Host
eq(NS_TestAddon.standalone, true, "standalone")
local pane = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup and H.PadPopup(pane, nil, { keys = { { key = "A" } } }), false, "standalone: false")
""")
    f2 = s2.fails()
    s.fails_extra = f2
    return s


@case
def Host_pad_popup_unknown_version():
    # "Only from Daylight UI 2.8.1": a Daylight UI whose version can't be read (none in its .toc, or
    # a copy from source) is not taken for 2.8.1 by PadPopup: false, the caller's fallback.
    out = []
    first = None
    for label, setv in (("no version", "DUI_VERSION = nil\n"), ("a copy from source", 'DUI_VERSION = "@project-version@"\n')):
        s = State()
        s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP + setv)
        s.load("Host.lua")
        s.run(r"""
local H = NS_TestAddon.Host
local pane = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), false, "%s: false")
eq(#POPUPS, 0, "%s: no popup")
eq(#PAD_SHOWN, 0, "%s: no hand-over")
""" % (label, label, label))
        if first is None:
            first = s
        else:
            out += s.fails()
    first.fails_extra = out
    return first


GAMEPAD_SETUP = r"""
PAD_ON = true
PAD_SHOWN, PAD_HIDDEN = {}, {}
InputUtil = { IsGamepadUIEnabled = function() return PAD_ON end }
GamepadMode = { FrameControlsManager = {
	HandlePopupShown = function(self, f) PAD_SHOWN[#PAD_SHOWN + 1] = f end,
	HandlePopupHide = function(self, f) PAD_HIDDEN[#PAD_HIDDEN + 1] = f end } }
"""


@case
def Host_pad_popup_already_shown():
    # Pad.Popup hands the D-pad over from its OnShow hook only: a frame already up when wired
    # (opened before the call, or a protected one wired after a fight) gets it at once through the
    # game's own FrameControlsManager:HandlePopupShown, and gives it back once as it hides.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local keys = { { key = "A" } }
local pane = CreateFrame("Frame", nil, UIParent)
eq(pane:IsVisible(), true, "the pane is up before the call")
eq(H.PadPopup(pane, nil, { keys = keys }), true, "wired")
eq(#PAD_SHOWN, 1, "already up: the D-pad handed over now")
eq(PAD_SHOWN[1], pane, "to the pane")
pane:Hide()
eq(#PAD_HIDDEN, 1, "hidden: given back")
pane:Show()
pane:Hide()
eq(#PAD_SHOWN, 1, "later openings: Pad.Popup's own, not handed twice")
eq(#PAD_HIDDEN, 1, "nor given back twice")
-- A hidden frame: nothing now (its OnShow is Pad.Popup's).
local shut = CreateFrame("Frame", nil, UIParent)
shut:Hide()
eq(H.PadPopup(shut, nil, { keys = keys }), true, "a hidden frame: wired")
eq(#PAD_SHOWN, 1, "a hidden frame: no hand-over")
-- Controller mode off: nothing.
PAD_ON = false
local off = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup(off, nil, { keys = keys }), true, "pad mode off: wired")
eq(#PAD_SHOWN, 1, "pad mode off: no hand-over")
PAD_ON = true
-- A protected frame up through a fight: wired and handed the D-pad after it.
local prot = CreateFrame("Frame", nil, UIParent)
rawset(prot, "IsProtected", function() return true, false end)
FIGHT = true
eq(H.PadPopup(prot, nil, { keys = keys }), true, "in a fight: will be wired")
eq(#PAD_SHOWN, 1, "nothing in the fight")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(#PAD_SHOWN, 1, "the fight's end: not before Daylight UI's takeBack in the same event")
RunTimers(0)
eq(#PAD_SHOWN, 2, "after the fight, one frame on: the D-pad handed over")
eq(PAD_SHOWN[2], prot, "to the protected frame")
-- A plain frame wired in a fight while up: handed over after it.
local plain = CreateFrame("Frame", nil, UIParent)
FIGHT = true
eq(H.PadPopup(plain, nil, { keys = keys }), true, "plain frame in a fight: wired")
eq(#PAD_SHOWN, 2, "no hand-over in the fight")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0)
eq(#PAD_SHOWN, 3, "after the fight: handed over")
eq(PAD_SHOWN[3], plain, "to the plain frame")
""")
    return s


# The game's FrameControlsManager as its list (FrameControlsManager.lua:405 FrameShown refuses a
# frame already listed, :484-492 FrameHidden removes it, :585 HandlePopupHide = FrameHidden), and
# Daylight UI 2.8.1's Pad.Popup bookkeeping for its own popups (Pad.lua:1460-1471 OnShow/OnHide on
# `told`, :1525-1556 handBack at PLAYER_REGEN_DISABLED delisting every told frame, `fight` until
# PLAYER_REGEN_ENABLED, :1558).
PAD_LIST_SETUP = r"""
PAD_ON = true
LISTED, PAD_SHOWN, PAD_HIDDEN = {}, {}, {}
Enum.AddOnRestrictionType = { Combat = 0 }
Enum.AddOnRestrictionState = { Inactive = 0, Active = 1 }
local function idx(f) for i, x in ipairs(LISTED) do if x == f then return i end end return 0 end
function IsListed(f) return idx(f) > 0 end
InputUtil = { IsGamepadUIEnabled = function() return PAD_ON end }
local m = { shownFrames = LISTED }
-- (SecureHelper.lua:26-28: the game refuses these from addon code while the combat restriction is
-- on; the lockdown alone does not.)
function m:HandlePopupShown(f) if RESTRICT then return end PAD_SHOWN[#PAD_SHOWN + 1] = f if idx(f) == 0 then LISTED[#LISTED + 1] = f end end
function m:FrameHidden(f) if RESTRICT then return end local i = idx(f) if i > 0 then table.remove(LISTED, i) end end
function m:HandlePopupHide(f) if RESTRICT then return end PAD_HIDDEN[#PAD_HIDDEN + 1] = f self:FrameHidden(f) end
GamepadMode = { FrameControlsManager = m }
local told, duiFight = {}, false
DaylightUI.Pad.Popup = function(frame, close)
	POPUPS[#POPUPS + 1] = { frame, close }
	frame.padPopup = true
	frame:HookScript("OnShow", function(self)
		if duiFight or FIGHT then return end
		told[self] = true
		m:HandlePopupShown(self)
	end)
	frame:HookScript("OnHide", function(self)
		if not told[self] or FIGHT then return end
		told[self] = nil
		m:HandlePopupHide(self)
	end)
end
local dui = CreateFrame("Frame")
dui:RegisterEvent("PLAYER_REGEN_DISABLED")
dui:RegisterEvent("PLAYER_REGEN_ENABLED")
dui:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		duiFight = true
		for f in pairs(told) do told[f] = nil m:FrameHidden(f) end
	else
		duiFight = false
		TAKEBACK = (TAKEBACK or 0) + 1
	end
end)
"""


@case
def Host_pad_popup_fight_hand_back():
    # A frame PopupUp handed the D-pad (up when wired) is not in Daylight UI's own list, so its
    # handBack skips it: PopupUp gives it back itself as a fight starts, and one that hides in a
    # fight is given back after it, so nothing hidden stays listed for the D-pad.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + PAD_LIST_SETUP)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local keys = { { key = "A" } }
local baseD = Registered("PLAYER_REGEN_DISABLED")
-- A: the pane up when wired, a fight starts with it open.
local pane = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup(pane, nil, { keys = keys }), true, "A: wired while up")
eq(IsListed(pane), true, "A: the pane has the D-pad")
eq(Registered("PLAYER_REGEN_DISABLED"), baseD + 1, "A: a fight's start heard while the pane holds it")
-- (A control popup through Pad.Popup's own path.)
local pop = CreateFrame("Frame", nil, UIParent)
pop:Hide()
H.PadPopup(pop, nil, { keys = keys })
pop:Show()
eq(IsListed(pop), true, "control popup has the D-pad")
Fire("PLAYER_REGEN_DISABLED")
FIGHT = true
eq(IsListed(pop), false, "fight starts: Daylight UI gives its popup's D-pad back")
eq(IsListed(pane), false, "fight starts: the pane gives it back too")
eq(#LISTED, 0, "fight starts: the D-pad is the character's")
eq(Registered("PLAYER_REGEN_DISABLED"), baseD, "A: nothing left to hear")
pane:Hide()
pop:Hide()
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0)
eq(#LISTED, 0, "A: after the fight, both closed: nothing listed")
pane:Show()
eq(IsListed(pane), true, "A: its next opening is Pad.Popup's, and it gets the D-pad")
pane:Hide()
eq(#LISTED, 0, "A: and gives it back as it closes")
-- B: the restriction's own event starts the fight.
local b = CreateFrame("Frame", nil, UIParent)
H.PadPopup(b, nil, { keys = keys })
eq(IsListed(b), true, "B: handed over")
Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
eq(IsListed(b), true, "B: the restriction going off is not a fight's start")
Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
eq(IsListed(b), false, "B: the restriction coming on gives it back")
b:Hide()
-- C: the fight's start came too late to give it back (the restriction already on), and it hides in the fight.
local c = CreateFrame("Frame", nil, UIParent)
H.PadPopup(c, nil, { keys = keys })
FIGHT, RESTRICT = true, true
Fire("PLAYER_REGEN_DISABLED")
eq(IsListed(c), true, "C: under the restriction nothing can be given back")
c:Hide()
eq(IsListed(c), true, "C: hidden in the fight: still listed")
FIGHT, RESTRICT = false, false
Fire("PLAYER_REGEN_ENABLED")
eq(IsListed(c), false, "C: after the fight the hidden pane is given back")
eq(#LISTED, 0, "C: nothing hidden left listed")
-- D: as C, but shown again before the fight ends: it stays listed and gives it back as it hides.
local d = CreateFrame("Frame", nil, UIParent)
H.PadPopup(d, nil, { keys = keys })
FIGHT, RESTRICT = true, true
Fire("PLAYER_REGEN_DISABLED")
d:Hide()
d:Show()
FIGHT, RESTRICT = false, false
Fire("PLAYER_REGEN_ENABLED")
eq(IsListed(d), true, "D: up again after the fight: still the pane's")
d:Hide()
eq(IsListed(d), false, "D: given back as it hides")
-- E: wired in a fight while up: handed over after Daylight UI's takeBack, not before it.
local e = CreateFrame("Frame", nil, UIParent)
FIGHT = true
Fire("PLAYER_REGEN_DISABLED")
eq(H.PadPopup(e, nil, { keys = keys }), true, "E: wired in a fight")
FIGHT = false
TAKEBACK = 0
Fire("PLAYER_REGEN_ENABLED")
eq(IsListed(e), false, "E: not in the fight's end event itself")
eq(TAKEBACK, 1, "E: Daylight UI's takeBack ran")
RunTimers(0)
eq(IsListed(e), true, "E: one frame on: the D-pad handed over")
-- F: the controller UI turned off and on: the game's list starts over, nothing of ours left.
for i = #LISTED, 1, -1 do LISTED[i] = nil end
Fire("INPUT_DEVICE_INTERFACE_TRANSITION")
local hidden = #PAD_HIDDEN
e:Hide()
eq(#PAD_HIDDEN, hidden, "F: after the controller UI changed: nothing of ours to give back")
eq(Registered("PLAYER_REGEN_DISABLED"), baseD, "F: nothing left to hear")
-- G: the lockdown already on, and PLAYER_REGEN_DISABLED's hand-back missed (it never came), when
-- the restriction's own event comes (it reads "not active" there): given back, as Daylight UI's
-- handBack (gated on the restriction alone, Pad.lua:1532) and as the game allows (SecureHelper.lua:26-28).
local g = CreateFrame("Frame", nil, UIParent)
H.PadPopup(g, nil, { keys = keys })
eq(IsListed(g), true, "G: handed over")
FIGHT = true
Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
eq(IsListed(g), false, "G: lockdown on, the restriction's event: given back")
eq(#LISTED, 0, "G: the D-pad is the character's for the fight")
g:Hide()
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0)
eq(IsListed(g), false, "G: closed in the fight: nothing left listed after it")
""")
    return s


@case
def Host_pad_popup_raises_returns_false():
    # A Daylight UI whose Pad.Popup raises (a later shape of that inside call): the error is
    # reported, the frame is left unwired, and PadPopup says false so the caller's fallback runs.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
DaylightUI.Pad.Popup = function() error("popup broke") end
local errs = 0
geterrorhandler = function() return function() errs = errs + 1 end end
local pane = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), false, "Pad.Popup raised: false (fallback)")
eq(errs, 1, "reported once")
eq(rawget(pane, "__gloweyPopup"), nil, "left unwired")
eq(#PAD_SHOWN, 0, "no hand-over")
-- Fixed later: a call wires it.
DaylightUI.Pad.Popup = function(frame) frame.padPopup = true end
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), true, "a working Pad.Popup: wired")
""")
    return s


@case
def Host_pad_popup_late_raise_tells_failed():
    # F2: a protected frame asked in a fight gets true at once and is wired after it. If
    # Pad.Popup raises then, the caller already took true: opts.failed(frame) tells it, so its
    # mouse-only fallback runs; the frame is left as it was (no keys of ours, unwired).
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local errs = 0
geterrorhandler = function() return function() errs = errs + 1 end end
-- (Pad.Popup as read when the call is made; BREAK makes it raise.)
BREAK = false
DaylightUI.Pad.Popup = function(frame) if BREAK then error("popup broke") end frame.padPopup = true end
local prot = CreateFrame("Frame", nil, UIParent)
rawset(prot, "IsProtected", function() return true, false end)
local told = {}
FIGHT = true
eq(H.PadPopup(prot, nil, { keys = { { key = "A" } }, failed = function(f) told[#told + 1] = f end }), true, "in a fight: will be wired")
eq(#told, 0, "nothing told yet")
BREAK = true
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(#told, 1, "after the fight, Pad.Popup raised: failed() told the caller")
eq(told[1], prot, "with the frame")
eq(errs, 1, "the raise reported once")
eq(rawget(prot, "__gloweyPopup"), nil, "left unwired")
eq(rawget(prot, "padKeys"), nil, "its keys taken off again")
-- A call that fails at once says false itself: failed() is for the late answer only.
local now = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup(now, nil, { keys = { { key = "A" } }, failed = function(f) told[#told + 1] = f end }), false, "raised now: false")
eq(#told, 1, "and failed() not run for it")
eq(errs, 2, "that raise reported too")
-- Wired fine after a fight: failed() never runs.
BREAK = false
local p2 = CreateFrame("Frame", nil, UIParent)
rawset(p2, "IsProtected", function() return true, false end)
FIGHT = true
H.PadPopup(p2, nil, { keys = { { key = "A" } }, failed = function(f) told[#told + 1] = f end })
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(#told, 1, "a working wiring tells nothing")
eq(rawget(p2, "padPopup"), true, "and is wired")
""")
    return s


# Daylight UI 2.8.1's Pad.Popup in full shape (Pad.lua:1450-1473): its fields first, then its two
# hooks; RAISE_AT = "fields" raises after the fields, "hook" after the OnShow hook. The game's list
# (shownFrames) is kept, as FrameControlsManager.lua:563-589 does.
POPUP_FULL = r"""
TOLD = {}
local M = GamepadMode.FrameControlsManager
M.shownFrames = {}
M.HandlePopupShown = function(self, f) PAD_SHOWN[#PAD_SHOWN + 1] = f table.insert(self.shownFrames, f) end
M.HandlePopupHide = function(self, f)
	PAD_HIDDEN[#PAD_HIDDEN + 1] = f
	for i, g in ipairs(self.shownFrames) do if g == f then table.remove(self.shownFrames, i) break end end
end
POPUP_CALLS = 0
RAISE_AT = nil
DaylightUI.Pad.Popup = function(frame, close)
	POPUP_CALLS = POPUP_CALLS + 1
	frame.padPopup = true
	if close then frame.SmartNavigationCloseHandler = function() close() return true end end
	if frame.padKeys then
		frame.FocusGamepad = function() end
		frame.UnfocusGamepad = function() end
	end
	if RAISE_AT == "fields" then error("popup broke after its fields") end
	frame:HookScript("OnShow", function(self)
		if FIGHT then return end
		TOLD[self] = true
		M:HandlePopupShown(self)
	end)
	if RAISE_AT == "hook" then error("popup broke after its OnShow hook") end
	frame:HookScript("OnHide", function(self)
		if not TOLD[self] or FIGHT then return end
		TOLD[self] = nil
		M:HandlePopupHide(self)
	end)
end
function Listed(f) for _, g in ipairs(GamepadMode.FrameControlsManager.shownFrames) do if g == f then return true end end return false end
"""


@case
def Host_pad_popup_raise_puts_fields_back():
    # G-R2-1: Pad.Popup raising after its fields but before any hook: the frame is as before the
    # call (padPopup, SmartNavigationCloseHandler, FocusGamepad, UnfocusGamepad all put back), so
    # it may be wired again.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP + POPUP_FULL)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
geterrorhandler = function() return function() end end
local pane = CreateFrame("Frame", nil, UIParent)
pane:Hide()
local myClose = function() return true end
pane.SmartNavigationCloseHandler = myClose
RAISE_AT = "fields"
eq(H.PadPopup(pane, function() end, { keys = { { key = "A" } } }), false, "raised: false")
eq(rawget(pane, "padPopup"), nil, "padPopup put back")
eq(rawget(pane, "SmartNavigationCloseHandler"), myClose, "its own close handler put back")
eq(rawget(pane, "FocusGamepad"), nil, "FocusGamepad put back")
eq(rawget(pane, "UnfocusGamepad"), nil, "UnfocusGamepad put back")
eq(rawget(pane, "padKeys"), nil, "keys put back")
eq(rawget(pane, "HookScript"), nil, "no HookScript left on the frame")
RAISE_AT = nil
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), true, "wired again once Pad.Popup works")
eq(POPUP_CALLS, 2, "Pad.Popup called again")
""")
    return s


@case
def Host_pad_popup_raise_after_hook_gives_back():
    # G-R2-1: Pad.Popup raising after its OnShow hook got in (that hook can't be taken off): its
    # fields stay as it set them, the frame is refused from then on (no second set of hooks), and a
    # listing its OnShow hook makes is given back as the frame hides (after a fight, in one).
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP + POPUP_FULL)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local errs = 0
geterrorhandler = function() return function() errs = errs + 1 end end
local pane = CreateFrame("Frame", nil, UIParent)
pane:Hide()
RAISE_AT = "hook"
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), false, "raised: false")
eq(errs, 1, "reported")
eq(rawget(pane, "padKeys"), nil, "our keys taken off")
eq(rawget(pane, "__gloweyPopup"), nil, "not ours")
eq(rawget(pane, "padPopup"), true, "Daylight UI's mark stays with its hook")
eq(rawget(pane, "HookScript"), nil, "no HookScript left on the frame")
RAISE_AT = nil
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), false, "refused from then on")
eq(POPUP_CALLS, 1, "no second set of hooks")
pane:Show()
eq(Listed(pane), true, "its OnShow hook lists it")
pane:Hide()
eq(Listed(pane), false, "hidden: given back")
eq(#PAD_HIDDEN, 1, "once")
pane:Show()
FIGHT = true
pane:Hide()
eq(Listed(pane), true, "hidden in a fight: waits")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
eq(Listed(pane), false, "after the fight: given back")
eq(#PAD_HIDDEN, 2, "once more")
-- A working wiring has Daylight UI's own OnHide: ours is not added, nothing given back twice.
local ok2 = CreateFrame("Frame", nil, UIParent)
ok2:Hide()
eq(H.PadPopup(ok2, nil, { keys = { { key = "A" } } }), true, "a working Pad.Popup: wired")
eq(rawget(ok2, "__gloweyPopupStray"), nil, "no stray hook")
ok2:Show()
ok2:Hide()
eq(#PAD_HIDDEN, 3, "given back once, by Daylight UI's hook")
""")
    return s


@case
def Host_pad_popup_raise_in_hookscript_still_reports():
    # FC3-1: Pad.Popup raised because HookScript itself broke (its first hook got in, its second
    # raised). Our stray OnHide hook raises the same way: PadPopup still answers false, the
    # original error is reported first, and on the late path opts.failed(frame) still runs.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + GAMEPAD_SETUP + POPUP_FULL)
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local seen = {}
geterrorhandler = function() return function(e) seen[#seen + 1] = tostring(e) end end
local function Breaking(f)
	local n, base = 0, f.HookScript
	rawset(f, "HookScript", function(self, ...)
		n = n + 1
		if n >= 2 then error("hookscript broke") end
		return base(self, ...)
	end)
end
local pane = CreateFrame("Frame", nil, UIParent)
pane:Hide()
Breaking(pane)
local okC, res = pcall(H.PadPopup, pane, nil, { keys = { { key = "A" } } })
eq(okC, true, "PadPopup did not raise")
eq(res, false, "answered false")
eq(#seen, 2, "both errors reported")
ok(seen[1]:find("hookscript broke", 1, true) ~= nil, "the original error reported first")
eq(rawget(pane, "__gloweyPopupStray"), nil, "no stray mark without its hook")
eq(rawget(pane, "__gloweyPopup"), nil, "not ours")
-- Late path: wired after a fight, the same break: failed(frame) still runs.
local prot = CreateFrame("Frame", nil, UIParent)
prot:Hide()
rawset(prot, "IsProtected", function() return true, false end)
Breaking(prot)
local told = {}
FIGHT = true
eq(H.PadPopup(prot, nil, { keys = { { key = "A" } }, failed = function(f) told[#told + 1] = f end }), true, "in a fight: will be wired")
FIGHT = false
local okF = pcall(Fire, "PLAYER_REGEN_ENABLED")
eq(okF, true, "the after-fight wiring did not raise")
eq(#told, 1, "failed() told the caller")
eq(told[1], prot, "with the frame")
eq(#seen, 4, "both errors of the late raise reported")
""")
    return s


@case
def Host_fold_tab_standalone():
    # MINOR 19, Host.FoldTab without Daylight UI (owner, 2026-12-15: "the anchor nub looks bad"): the
    # standalone shell (1 unit), three bars each a whole number of screen pixels (a 1.15 UI scale on a
    # 1440 high screen: one pixel is 768 / 1440 / 1.15 units), stacked evenly in the middle of the part
    # that shows, the tab tucked under the edge's 1 px border and as much wider; gray, the accent lit.
    s = State()
    s.run("REAL_GEOMETRY = true\nGetPhysicalScreenSize = function() return 2560, 1440 end\n")
    s.load("Host.lua")
    s.run(r"""
local H = NS_TestAddon.Host
eq(NS_TestAddon.standalone, true, "standalone")
UIParent:SetScale(1.15)
local edge = CreateFrame("Frame", nil, UIParent)
edge:SetSize(300, 400)
edge:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
H.Skin(edge, { window = true })
local t = H.FoldTab and H.FoldTab(edge)
ok(t ~= nil, "a fold tab")
if not t then return end
eq(t.icon, nil, "no Daylight UI chevron without Daylight UI")
ok(type(t.bars) == "table" and #t.bars == 3, "three bars")
local u = 768 / 1440 / 1.15
local seam = H.FoldSeam(edge)
-- (The standalone shell's edge is PixelUtil.SetHeight(edge, 1): one unit, to the nearest whole pixels.)
ok(math.abs(seam - math.floor(1 / u + 0.5) * u) < 1e-6, "the edge's border (1 unit in whole pixels), in its units: " .. tostring(seam))
local tuck = H.FoldFit(t, edge, "right", true)
eq(tuck, seam, "tucked by that border")
ok(math.abs(t:GetWidth() - (14 + seam)) < 1e-6 and t:GetHeight() == 34, "14 + the border wide, 34 tall")
local function whole(v) local n = v / u return math.abs(n - math.floor(n + 0.5)) < 1e-6 end
local tops = {}
for i, bar in ipairs(t.bars) do
	ok(whole(bar:GetWidth()) and whole(bar:GetHeight()), "bar " .. i .. ": whole pixels")
	local p = bar.__points and bar.__points[1]
	ok(p and p[1] == "TOPLEFT" and p[2] == t and whole(p[4]) and whole(-p[5]), "bar " .. i .. ": at whole pixels from the tab's corner")
	tops[i] = p and -p[5]
end
local h = t.bars[1]:GetHeight()
ok(tops[2] and math.abs((tops[2] - tops[1]) - (tops[3] - tops[2])) < 1e-6, "evenly spaced")
local mid = (tops[1] + tops[3] + h) / 2
ok(math.abs(mid - 17) <= u, "in the middle of the tab's height")
local left = t.bars[1].__points[1][4]
ok(math.abs(left + t.bars[1]:GetWidth() / 2 - (seam + 7)) <= u, "in the middle of the part that shows")
-- Lit: the accent; unlit: gray again.
H.FoldLit(t, true)
H.FoldLit(t, false)
ok(t.__fold and not t.__fold.lit, "unlit")
""")
    return s


@case
def Host_popup_then_window_one_or_other():
    # ADV-1: a frame PadPopup wired, then passed to Host.Window or Guide's Pad.Follow, is not also
    # followed as a window (Daylight UI's Pad.Follow / Motion.Window): one or the other.
    s = State()
    s.run(FIGHT_SETUP + POPUP_DUI + r"""
FOLLOWS, MOTIONS = {}, {}
DaylightUI.Pad.Follow = function(f) FOLLOWS[#FOLLOWS + 1] = f end
DaylightUI.Pad.On = function() return true end
DaylightUI.Motion = { Window = function(f) MOTIONS[#MOTIONS + 1] = f end, Vanish = function() end, Shown = function() end }
""")
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(r"""
local H = NS_TestAddon.Host
local pane = CreateFrame("Frame", nil, UIParent)
eq(H.PadPopup(pane, nil, { keys = { { key = "A" } } }), true, "wired as a popup")
ok(H.Window(pane, { close = function() end }) ~= nil, "Host.Window ran")
eq(#FOLLOWS, 0, "Host.Window: not followed by Pad.Follow")
eq(#MOTIONS, 0, "Host.Window: not followed by Motion.Window")
NS_TestAddon.Pad.Follow(pane, function() end)
eq(#FOLLOWS, 0, "Guide's Pad.Follow: not followed")
-- A Daylight UI popup of its own (padPopup) too.
local dd = CreateFrame("Frame", nil, UIParent)
dd.padPopup = true
NS_TestAddon.Pad.Follow(dd, function() end)
eq(#FOLLOWS, 0, "Daylight UI's own popup: not followed")
-- A plain window still is.
local win = CreateFrame("Frame", nil, UIParent)
H.Window(win, { close = function() end })
eq(#FOLLOWS + #MOTIONS, 1, "a plain window: followed")
""")
    return s


LOOK_CHECK = r"""
local lib = GloweyHost
local P = {
	Ink = function(role) if role == "TEXT" then return 0.1, 0.2, 0.3, 1 end end,
	Accent = function() return 0.4, 0.5, 0.6 end,
	Font = function() return "Interface\\AddOns\\X\\Face.ttf", "OUTLINE" end,
	Skin = function(layer, kind) layer.__painted = kind end,
}
eq(lib.RegisterLook("x", "X", P, { prefer = true }), true, "registered")
Fire("ADDON_LOADED", "TestAddon")
Fire("ADDON_LOADED", "OtherAddon")
Fire("PLAYER_LOGIN")
RunTimers(1)
eq(lib.impl.Look(), "x", "picked at the login")
eq(lib.LookActive("x"), true, "LookActive")
eq(NS_TestAddon.Host.Look(), "x", "Host.Look")
local w = CreateFrame("Frame", nil, UIParent)
w:Show()
lib.API.Skin(w, { window = true })
local layer = w.__gloweySkin.layers and w.__gloweySkin.layers.x
eq(layer and layer.__painted, "window", "the window painted by the look")
eq(w.__gloweySkin.bg:IsShown(), false, "Glowey's ground hidden")
local r = lib.API.Accent()
eq(r, 0.4, "the look's accent")
eq((lib.API.Text(w, "body"):GetFont()), "Interface\\AddOns\\X\\Face.ttf", "the look's font")
"""


@case
def Host_look_newest_copy_first():
    # MINOR 20: the copy loaded first is the newest; an older plugin's copy (v1.5.0, MINOR 19) loads
    # after it and changes nothing: a look registered through GloweyHost still draws.
    s = State()
    s.load("Host.lua")
    old = C.git("GloweyLib", "show", "v1.5.0:Host.lua")
    if old is None:
        s.fails_extra = ["no v1.5.0:Host.lua"]
        return s
    s.load("Host.lua", addon="OtherAddon", src=old)
    s.run(LOOK_CHECK)
    return s


@case
def Host_look_older_copy_first():
    # MINOR 20: an older plugin's copy (v1.5.0, MINOR 19) loads first, this one after it: the shared
    # table gets RegisterLook and the newest code serves it.
    s = State()
    old = C.git("GloweyLib", "show", "v1.5.0:Host.lua")
    if old is None:
        s.fails_extra = ["no v1.5.0:Host.lua"]
        return s
    s.load("Host.lua", addon="OtherAddon", src=old)
    s.load("Host.lua")
    s.run(LOOK_CHECK)
    return s


@case
def Host_look_kept_by_a_newer_copy():
    # MINOR 20: a look registered, then a newer copy (MINOR 21) loads: the registration is in the
    # shared state, so the newer code still draws it.
    s = State()
    s.load("Host.lua")
    s.run(r"""
GloweyHost.RegisterLook("x", "X", { Skin = function(layer, kind) layer.__painted = kind end,
	Accent = function() return 0.4, 0.5, 0.6 end })
""")
    s.load("Host.lua", addon="OtherAddon", src=newer(lib_src("Host.lua")))
    s.run(r"""
eq(GloweyHost.impl.Marker and GloweyHost.impl.Marker(), "new", "the newer copy serves")
Fire("ADDON_LOADED", "TestAddon")
Fire("PLAYER_LOGIN")
GloweyHost.impl.SetGeneral("look", "x")
RunTimers(1)
eq(GloweyHost.impl.Look(), "x", "the look kept")
local w = CreateFrame("Frame", nil, UIParent)
w:Show()
GloweyHost.API.Skin(w, { kind = "panel" })
local layer = w.__gloweySkin.layers and w.__gloweySkin.layers.x
eq(layer and layer.__painted, "panel", "painted by the newer code through the kept provider")
eq((GloweyHost.API.Accent()), 0.4, "the look's accent")
""")
    return s


@case
def Host_look_none_registered_unchanged():
    # MINOR 20: with no look registered, the windows are as before: Glowey's look, the standard font
    # without flags, Glowey's ground shown, no look in the dropdown's choices.
    s = State()
    s.load("Host.lua")
    s.run(r"""
Fire("ADDON_LOADED", "TestAddon")
Fire("PLAYER_LOGIN")
RunTimers(1)
local I = GloweyHost.impl
eq(I.Look(), "glowey", "Glowey's look")
local w = CreateFrame("Frame", nil, UIParent)
w:Show()
GloweyHost.API.Skin(w, { window = true })
eq(w.__gloweySkin.bg:IsShown(), true, "Glowey's ground")
eq(w.__gloweySkin.layers, nil, "no layer")
local f, _, flags = GloweyHost.API.Text(w, "body"):GetFont()
eq(f, STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", "the standard font")
eq(flags, "", "no flags")
local v, o = {}, {}
I.LookChoices(v, o)
eq(#o, 0, "no registered choice")
eq(GloweyHost.LookActive("glowey"), true, "LookActive answers for the built-in look too")
""")
    return s


@case
def Guide_pad_waits_out_a_fight():
    s = State()
    s.run(FIGHT_SETUP + PAD_KIT)
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(PAD_FIGHT)
    return s


@case
def Guide_pad_waits_out_a_fight_without_host():
    # (Its own queue when the plugin has no Host.AfterFight.)
    s = State()
    s.run(FIGHT_SETUP + PAD_KIT)
    s.load("Guide.lua")
    s.run(PAD_FIGHT)
    return s


# ---------------------------------------------------------------------------------------------
# AH
# ---------------------------------------------------------------------------------------------
# The claim code Recipes (PriceSources.lua:342-365) and Gear (Sweep.lua:293-313) carry today,
# word for word, to check that their releases and the shared one keep one list.
LEGACY_CLAIM = r"""
local function Claims()
	local c = rawget(_G, "GloweyAHBusy")
	if type(c) ~= "table" or type(c.owners) ~= "table" then
		c = { owners = {}, set = false }
		rawset(_G, "GloweyAHBusy", c)
	end
	return c
end
function LegacyClaim(owner, on)
	local A = rawget(_G, "AuctionDB")
	local c = Claims()
	c.owners[owner] = on and true or nil
	if type(A) ~= "table" or type(A.LastPrice) ~= "function" then return end
	if next(c.owners) ~= nil then
		if not A.ahBusy then
			A.ahBusy = true
			c.set = true
		end
	elseif c.set then
		c.set = false
		if A.ahBusy == true then A.ahBusy = nil end
	end
end
"""


@case
def AH_claims():
    s = State()
    s.run(LEGACY_CLAIM)
    s.load("AH.lua")
    s.run(r"""
local AH = NS_TestAddon.AH
AuctionDB = { LastPrice = function() end }
eq(AH.Busy(), false, "nobody")
AH.Claim("GloweyGear", true)
eq(AuctionDB.ahBusy, true, "the flag set")
eq(GloweyAHBusy.set, true, "set by us")
LegacyClaim("DaylightRecipes", true)
AH.Claim("GloweyGear", false)
eq(AuctionDB.ahBusy, true, "Recipes' release still holds it")
eq(AH.Busy(), true, "Busy")
eq(AH.Busy("DaylightRecipes"), false, "Busy, except the only one holding it")
LegacyClaim("DaylightRecipes", false)
eq(AuctionDB.ahBusy, nil, "the last one gone: cleared")
-- The other way round: a release's claim, ours last out.
LegacyClaim("GloweyGear", true)
AH.Claim("DaylightRecipes:scan", true)
LegacyClaim("GloweyGear", false)
eq(AuctionDB.ahBusy, true, "ours still holds it")
AH.Claim("DaylightRecipes:scan", false)
eq(AuctionDB.ahBusy, nil, "cleared by the shared code")
-- Another addon's flag: never cleared by us.
AuctionDB.ahBusy = true
eq(AH.Busy(), true, "another addon's flag is busy")
AH.Claim("GloweyGear", true)
AH.Claim("GloweyGear", false)
eq(AuctionDB.ahBusy, true, "theirs kept")
AuctionDB.ahBusy = nil
-- Without AHDB: the list only.
AuctionDB = nil
AH.Claim("X", true)
eq(AH.Busy(), true, "a claim without AHDB")
eq(AH.Claims().owners.X, true, "Claims")
AH.Claim("X", false)
eq(AH.Busy(), false, "none")
AH.Claim(nil, true)
eq(next(AH.Claims().owners), nil, "a nil owner is no claim")
""")
    return s


@case
def AH_daylight():
    s = State()
    s.load("AH.lua")
    s.run(r"""
local AH = NS_TestAddon.AH
eq(AH.Module(), nil, "no Daylight UI")
eq(AH.HouseKey(), nil, "no key known")
eq(AH.HouseKey("saved-key"), "saved-key", "the caller's saved key")
-- The game's facts: region and rules.
GetCurrentRegion = function() return 1 end
RegionalUniqueNamesEnabled = function() return true end
Enum.GameRule = { HardcoreRuleset = 1, PvPRuleset = 2, RPRuleset = 3 }
RULES = { [2] = true }
C_GameRules = { IsGameRuleActive = function(r) return RULES[r] == true end }
eq(AH.Rules(), "US-PvP", "PvP")
RULES = { [2] = true, [3] = true } eq(AH.Rules(), "US-RPvP", "RPvP")
RULES = { [1] = true } eq(AH.Rules(), "US-Hardcore", "Hardcore")
RULES = {} eq(AH.Rules(), "US-PvE", "PvE")
eq(AH.HouseKey("saved"), "US-PvE", "the game's key before the saved one")
RegionalUniqueNamesEnabled = function() return false end
GetRealmName = function() return "Some Realm" end
eq(AH.Rules(), "US-Some Realm", "trading realms: the realm")
GetRealmName = function() return "" end
eq(AH.Rules(), nil, "no realm name")
RegionalUniqueNamesEnabled = function() return true end
-- Daylight UI's module.
CALLS = 0
SETTING = true
PENDING = nil
MOD = { enabled = true, ns = {
	Ruleset = { Key = function() return "US-RP" end },
	Store = { Min = function() return 100 end, SeenAt = function() return 5 end },
	Buy = { Pending = function() return PENDING end },
} }
DaylightUI = { GetModule = function(self, name) CALLS = CALLS + 1 if name == "AuctionHouse" then return MOD end end,
	API = { GetSetting = function(scope, path) if scope == "AuctionHouse" and path == "enabled" then return SETTING end end } }
eq(AH.Module(), MOD.ns, "Module")
AH.Module() AH.Module()
eq(CALLS, 1, "the module kept once found")
eq(AH.Dui(), MOD.ns, "Dui while its window is in use")
SETTING = false
eq(AH.Dui(), nil, "the game's own window kept")
SETTING = true
local store, key = AH.Store()
eq(store, MOD.ns.Store, "Store") eq(key, "US-RP", "Store's key")
eq(AH.HouseKey(), "US-RP", "Daylight UI's key first")
eq(AH.Buying(), false, "nothing bought")
PENDING = "commodity"
eq(AH.Buying(), true, "Daylight UI buying")
PENDING = nil
StaticPopup_Visible = function(w) return w == "BUYOUT_AUCTION" end
eq(AH.Buying(), true, "the buyout question")
StaticPopup_Visible = function() return nil end
AuctionHouseFrame = { BuyDialog = { IsShown = function() return true end } }
eq(AH.Buying(), true, "the game's buy dialog")
AuctionHouseFrame = nil
MOD.enabled = false
eq(AH.Module(), nil, "module off")
eq(AH.Store(), nil, "no store with the module off")
MOD.enabled = true
DaylightUI.ahMogul = true
eq(AH.Dui(), nil, "Mogul owns the house: no Daylight UI house")
eq(AH.Store(), nil, "no store under Mogul")
local prices, owns = AH.Mogul()
eq(prices, false, "no Mogul prices") eq(owns, true, "Mogul owns the house")
DaylightMogul = { API = { Price = function() end } }
eq((AH.Mogul()), true, "Mogul prices")
-- Erroring internals: nil, no error.
DaylightUI = { GetModule = function() error("boom") end }
eq(AH.Module(), nil, "GetModule errors")
DaylightUI = { GetModule = function() return { enabled = true, ns = { Ruleset = { Key = function() error("x") end } } } end }
eq(AH.Store(), nil, "Key errors")
eq(AH.HouseKey(), "US-PvE", "Key errors: the game's")
""")
    return s


@case
def AH_scanners():
    s = State()
    s.load("AH.lua")
    s.run(r"""
local AH = NS_TestAddon.AH
EXIST = { Auctionator = true, AuctionDB = true, ["Auc-Advanced"] = true }
LOADED_ADDONS = { Auctionator = true, AuctionDB = true }
C_AddOns.DoesAddOnExist = function(n) return EXIST[n] == true end
C_AddOns.IsAddOnLoadOnDemand = function(n) return n == "Auc-Advanced" end
C_AddOns.GetAddOnEnableState = function(n, who) return (n == "Auc-Advanced" and who == "Player-1-00000001") and 2 or 0 end
REPL = false
Auctionator = { Config = { Options = { REPLICATE_SCAN = "rs" }, Get = function(_, k) return REPL end } }
Auctionator.Config.Get = function(k) return REPL end
local names = AH.Scanners()
eq(table.concat(names, ","), "Auction House DataBase,Auctioneer", "Auctionator without its replicate scan isn't one")
REPL = true
eq(table.concat(AH.Scanners(), ","), "Auctionator,Auction House DataBase,Auctioneer", "with it")
eq(#AH.SCANNERS, 7, "SCANNERS")
LOGGED_IN = true
AH.Scanners()
EXIST.AuctionDB = false
eq(#AH.Scanners(), 3, "kept once logged in")
eq(#AH.Scanners(true), 2, "again reads anew")
""")
    return s


# ---------------------------------------------------------------------------------------------
# Handover
# ---------------------------------------------------------------------------------------------
@case
def Handover_take_give():
    s = State()
    s.load("Handover.lua")
    s.run(r"""
local H = NS_TestAddon.Handover
TestAddonDB = {}
OTHER = { flag = true, unset = nil, off = false, n = 5 }
local function get(k) return function() return OTHER[k] end end
local function set(k) return function(v) OTHER[k] = v return true end end
eq(H.Take("TestAddon", "flag", get("flag"), set("flag")), true, "Take")
eq(OTHER.flag, false, "switched off")
local held, was = H.Taken("TestAddon", "flag")
ok(held and was == true, "kept with its value")
eq(TestAddonDB.handover.took.flag.v, true, "in the owner's saved table")
eq((H.Pending("TestAddon")), 1, "Pending")
OTHER.flag = true
eq(H.Take("TestAddon", "flag"), true, "Take again (defined)")
eq(OTHER.flag, false, "put back on meanwhile: off again")
eq(TestAddonDB.handover.took.flag.v, true, "the first value kept")
eq(H.Give("TestAddon", "flag"), true, "Give")
eq(OTHER.flag, true, "given back exactly")
eq((H.Pending("TestAddon")), 0, "nothing held")
eq(H.Give("TestAddon", "flag"), true, "Give with nothing held")
-- Unset: back to unset.
eq(H.Take("TestAddon", "unset", get("unset"), set("unset")), true, "Take an unset one")
eq(OTHER.unset, false, "unset switched off")
H.Give("TestAddon", "unset")
eq(OTHER.unset, nil, "back to unset, not false")
-- Already off: not ours.
eq(H.Take("TestAddon", "off", get("off"), set("off")), false, "already off: not taken")
eq(TestAddonDB.handover.took.off, nil, "no record")
-- Another off value.
eq(H.Take("TestAddon", "n", get("n"), set("n"), 0), true, "off = 0")
eq(OTHER.n, 0, "set to 0")
H.Give("TestAddon", "n") eq(OTHER.n, 5, "5 back")
-- A write that fails.
local okWrite = true
OTHER.w = true
local function setw(v) if not okWrite then return false end OTHER.w = v return true end
okWrite = false
eq(H.Take("TestAddon", "w", get("w"), setw), false, "a refused write: not taken")
eq(TestAddonDB.handover.took.w, nil, "and not kept")
okWrite = true
H.Take("TestAddon", "w")
okWrite = false
eq(H.Give("TestAddon", "w"), false, "a refused give")
eq((H.Pending("TestAddon")), 1, "kept for later")
eq(H.GiveAll("TestAddon"), 1, "GiveAll: one left")
okWrite = true
eq(H.GiveAll("TestAddon"), 0, "GiveAll: none left")
eq(OTHER.w, true, "given back")
-- A set that errors: reported, kept.
OTHER.e = true
local boom = false
H.Take("TestAddon", "e", get("e"), function(v) if boom then error("boom") end OTHER.e = v return true end)
boom = true
eq(H.Give("TestAddon", "e"), false, "an erroring set")
eq(#ERRORS, 1, "reported") table.remove(ERRORS)
boom = false
H.Give("TestAddon", "e")
-- The player changed it since: theirs stands.
OTHER.c = "a"
H.Take("TestAddon", "c", get("c"), set("c"), "off")
OTHER.c = "b"
eq(H.Give("TestAddon", "c"), true, "Give after the player's change")
eq(OTHER.c, "b", "the player's value stands")
eq((H.Pending("TestAddon")), 0, "record dropped")
-- Re-entry: a write that starts a Take or Give of the same owner.
OTHER.r = true
local inner
H.Take("TestAddon", "r", get("r"), function(v) OTHER.r = v inner = { H.Take("TestAddon", "r"), H.Give("TestAddon", "r") } return true end)
eq(OTHER.r, false, "taken")
ok(inner and inner[1] == false and inner[2] == false, "the inner calls let be")
H.Give("TestAddon", "r")
eq(OTHER.r, true, "given")
-- A new session: the get/set gone until Define.
OTHER.s = true
H.Take("TestAddon", "s", get("s"), set("s"))
GloweyHandover.state.defs = {}
eq(H.Give("TestAddon", "s"), false, "no get/set this session: kept")
eq(H.Define("TestAddon", "s", { get = get("s"), set = set("s") }), true, "Define")
eq(H.Give("TestAddon", "s"), true, "then given")
eq(OTHER.s, true, "back")
-- Adopt an old record.
eq(H.Adopt("TestAddon", "old", true), true, "Adopt")
eq(H.Adopt("TestAddon", "old", false), false, "Adopt over a record: no")
local h2, w2 = H.Taken("TestAddon", "old") ok(h2 and w2 == true, "adopted")
local n, keys = H.Pending("TestAddon")
eq(keys[1], "old", "Pending's keys")
-- No saved table: nothing taken.
OTHER.z = true
eq(H.Take("NoDBAddon", "z", get("z"), set("z")), false, "no <owner>DB: not taken")
eq(OTHER.z, true, "untouched")
-- Use: one store per character.
PER = {}
H.Use("Gear", function() local g = UnitGUID("player") PER[g] = PER[g] or {} return PER[g] end)
H.Take("Gear", "z", get("z"), set("z"))
eq(PER["Player-1-00000001"].took.z.v, true, "kept per GUID")
H.GiveAll("Gear")
eq(OTHER.z, true, "given back")
-- ready() false: nothing done.
OTHER.q = true
eq(H.Take("TestAddon", "q", { get = get("q"), set = set("q"), ready = function() return false end }), false, "not ready")
eq(OTHER.q, true, "untouched")
-- A secret value: not taken.
issecretvalue = function(v) return v == "secret" end
OTHER.sec = "secret"
eq(H.Take("TestAddon", "sec", get("sec"), set("sec")), false, "secret: not taken")
issecretvalue = nil
""")
    return s


@case
def Handover_restore_always():
    s = State()
    s.load("Handover.lua")
    s.run(r"""
local H = NS_TestAddon.Handover
TestAddonDB = {}
OTHER = { fade = 30, word = "left", plain = 30 }
local READS = 0
local function spec(k, restore) return { get = function() READS = READS + 1 return OTHER[k] end,
	set = function(v) OTHER[k] = v return true end, off = 0, restore = restore } end
eq(H.Take("TestAddon", "fade", spec("fade", "always")), true, "taken")
eq(OTHER.fade, 0, "off")
OTHER.fade = 45   -- (neither off nor the kept value)
READS = 0
eq(H.Give("TestAddon", "fade"), true, "Give")
eq(OTHER.fade, 30, "restore = always: the kept value written back over 45")
eq(READS, 0, "the setting isn't read")
eq((H.Pending("TestAddon")), 0, "record dropped")
-- Without it the player's value stands.
H.Take("TestAddon", "plain", spec("plain"))
OTHER.plain = 45
H.Give("TestAddon", "plain")
eq(OTHER.plain, 45, "default: theirs stands")
-- A text, put back on as itself or still off: back either way.
H.Take("TestAddon", "word", { get = function() return OTHER.word end, set = function(v) OTHER.word = v return true end,
	off = "none", restore = "always" })
eq(OTHER.word, "none", "text off")
eq(H.Give("TestAddon", "word"), true, "Give from off")
eq(OTHER.word, "left", "back")
-- A refused write is still kept for later.
OTHER.r = 5
local say = true
H.Take("TestAddon", "r", { get = function() return OTHER.r end, set = function(v) if not say then return false end OTHER.r = v return true end,
	off = 0, restore = "always" })
OTHER.r = 9
say = false
eq(H.Give("TestAddon", "r"), false, "refused: kept")
say = true
eq(H.Give("TestAddon", "r"), true, "then")
eq(OTHER.r, 5, "back over 9")
-- An adopted record, given back through a spec defined later.
H.Adopt("TestAddon", "Pack/x", 7)
OTHER.x = 3
H.Define("TestAddon", "Pack/x", { get = function() return OTHER.x end, set = function(v) OTHER.x = v end, off = 0, restore = "always" })
eq(H.Give("TestAddon", "Pack/x"), true, "adopted, given (a set returning nothing counts as written)")
eq(OTHER.x, 7, "back")
""")
    return s


@case
def Handover_specs():
    s = State()
    s.load("Handover.lua")
    s.run(r"""
local H = NS_TestAddon.Handover
TestAddonDB = {}
-- Field: another addon's saved settings.
OtherAddonDB = { settings = { teaches = true } }
eq(H.Take("TestAddon", "mc", H.Field("OtherAddon", "OtherAddonDB.settings", "afterFight")), false, "not loaded: not taken")
LOADED_ADDONS = { OtherAddon = true }
eq(H.Take("TestAddon", "mc", H.Field("OtherAddon", "OtherAddonDB.settings", "afterFight")), true, "Field")
eq(OtherAddonDB.settings.afterFight, false, "written")
H.Take("TestAddon", "hide", H.Field("OtherAddon", function() return OtherAddonDB.settings end, "hideUI", "never"))
eq(OtherAddonDB.settings.hideUI, "never", "Field with a root function and an off")
eq(H.GiveAll("TestAddon"), 0, "GiveAll")
eq(OtherAddonDB.settings.afterFight, nil, "unset again")
eq(OtherAddonDB.settings.hideUI, nil, "unset again")
OtherAddonDB = nil
eq(H.Take("TestAddon", "mc"), false, "its table gone: not taken")
-- CVar.
CVARS = { autoLootDefault = "0", softTargetInteract = "3" }
C_CVar = { GetCVar = function(n) return CVARS[n] end, SetCVar = function(n, v) if LOCKED then return false end CVARS[n] = tostring(v) return true end,
	GetCVarDefault = function(n) return "1" end }
eq(H.Take("TestAddon", "cv", H.CVar("softTargetInteract", "0")), true, "CVar")
eq(CVARS.softTargetInteract, "0", "set")
LOCKED = true
eq(H.Give("TestAddon", "cv"), false, "SetCVar refused: kept")
LOCKED = nil
eq(H.Give("TestAddon", "cv"), true, "then given")
eq(CVARS.softTargetInteract, "3", "back")
-- Dui: the real Daylight UI only.
DSTORE = { ["raid.on.fortitude"] = true }
MODON = true
DaylightUI = { API = { major = 1, GetSetting = function(scope, path) return DSTORE[path] end,
	IsModuleEnabled = function(m) return MODON end } }
function DaylightUI:Set(scope, path, v) if not MODON then return false end DSTORE[path] = v return true end
eq(H.Take("TestAddon", "dui", H.Dui("Buffs", "raid.on.fortitude")), true, "Dui")
eq(DSTORE["raid.on.fortitude"], false, "set")
MODON = false
eq(H.Give("TestAddon", "dui"), false, "module off: kept")
MODON = true
eq(H.Give("TestAddon", "dui"), true, "given")
eq(DSTORE["raid.on.fortitude"], true, "back")
DaylightUI = nil
eq(H.Take("TestAddon", "dui"), false, "no Daylight UI: nothing")
""")
    return s


@case
def Handover_ask_once():
    s = State()
    s.load("Handover.lua")
    s.run(r"""
local H = NS_TestAddon.Handover
TestAddonDB = {}
NOTES, NOTE_OK, LAST = 0, false, nil
NS_TestAddon.Guide = { Note = function(title, body, main, other, onClose)
	NOTES = NOTES + 1
	if not NOTE_OK then return false end
	LAST = { title = title, body = body, main = main, other = other, onClose = onClose }
	return true
end }
local picked
local spec = { owner = "TestAddon", id = "other", title = function() return "T" end, body = "B",
	main = { "Ours", function() picked = "ours" end }, other = { "Theirs", function() picked = "theirs" end } }
local shown, why = H.AskOnce(spec)
ok(not shown and why == "later", "can't show: later (" .. tostring(why) .. ")")
eq(NOTES, 1, "asked the note once")
shown, why = H.AskOnce(spec)
eq(why, "waiting", "a retry already waits")
eq(NOTES, 1, "not asked again meanwhile")
NOTE_OK = true
RunTimers(19)
eq(NOTES, 1, "not before the gap")
RunTimers(2)
eq(NOTES, 2, "the retry")
ok(LAST and LAST.title == "T" and LAST.body == "B", "title from a function, body")
eq(LAST.main[1], "Ours", "main label")
eq(TestAddonDB.handover.asked.other, nil, "not asked until answered")
LAST.other[2]()
eq(picked, "theirs", "the answer's fn")
eq(TestAddonDB.handover.asked.other, true, "asked once answered")
shown, why = H.AskOnce(spec)
eq(why, "asked", "never again")
-- The X answers too.
local spec2 = { owner = "TestAddon", id = "x", title = "t", body = "b", main = { "M", function() end } }
eq(H.AskOnce(spec2), true, "shown")
LAST.onClose()
eq(select(2, H.AskOnce(spec2)), "asked", "closed counts as answered")
-- when(), combat, bounded tries.
local spec3 = { owner = "TestAddon", id = "w", title = "t", body = "b", main = { "M", function() end }, when = function() return false end }
eq(select(2, H.AskOnce(spec3)), "not now", "when false")
NOTE_OK = false
NOTES = 0
local spec4 = { owner = "TestAddon", id = "g", title = "t", body = "b", main = { "M", function() end }, tries = 3, gap = 5 }
H.AskOnce(spec4)
RunTimers(100)
eq(NOTES, 3, "three tries, then no more")
eq(select(2, H.AskOnce(spec4, 2)), "gave up", "gave up")
InCombatLockdown = function() return true end
NOTE_OK, NOTES = true, 0
local spec5 = { owner = "TestAddon", id = "c", title = "t", body = "b", main = { "M", function() end }, gap = 1 }
eq(select(2, H.AskOnce(spec5)), "later", "in a fight: later")
eq(NOTES, 0, "no note in a fight")
InCombatLockdown = function() return false end
RunTimers(2)
eq(NOTES, 1, "shown after the fight")
-- Own flags.
local flag = false
local spec6 = { owner = "TestAddon", id = "o", title = "t", body = "b", main = { "M", function() end },
	asked = function() return flag end, setAsked = function() flag = true end }
H.AskOnce(spec6) LAST.main[2]()
eq(flag, true, "setAsked")
eq(TestAddonDB.handover.asked.o, nil, "not in the store")
eq(select(2, H.AskOnce(spec6)), "asked", "asked()")
-- No guide.
eq(select(2, H.AskOnce({ owner = "Nobody", id = "n", main = { "M", function() end } })), "no guide", "no guide")
""")
    return s


@case
def Handover_ask_on_guide():
    # The real note: Host.lua's stand-in, Guide.lua's ns.Guide.Note.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.load("Handover.lua")
    s.run(r"""
local ns = NS_TestAddon
TestAddonDB = {}
LOADED_ADDONS = { TestAddon = true }
Fire("ADDON_LOADED", "TestAddon")
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(1)
ok(type(ns.Guide) == "table" and type(ns.Guide.Note) == "function", "ns.Guide.Note")
local picked
local shown, why = ns.Handover.AskOnce({ owner = "TestAddon", id = "q", title = "Which one?", body = "Ours or theirs.",
	main = { "Ours", function() picked = "ours" end }, other = { "Theirs", function() picked = "theirs" end } })
eq(shown, true, "shown on the guide's note (" .. tostring(why) .. ")")
-- The note's main button: find it by its label.
local function find(f, label, seen)
	seen = seen or {}
	if type(f) ~= "table" or seen[f] then return nil end
	seen[f] = true
	if f.__kind == "Button" and f.text and f.text.__text == label then return f end
	for _, k in ipairs(f.__kids or {}) do local b = find(k, label, seen) if b then return b end end
	return nil
end
local main = find(UIParent, "Ours")
ok(main ~= nil, "the main button")
if main then main:Click() end
eq(picked, "ours", "answered")
eq(TestAddonDB.handover.asked.q, true, "asked")
eq(select(2, ns.Handover.AskOnce({ owner = "TestAddon", id = "q", title = "t", body = "b", main = { "M", function() end } })), "asked", "once")
""")
    return s


@case
def Handover_reload():
    # The 2026-12-08 bug: a plain button's OnClick calling ReloadUI is refused on this client
    # ([ADDON_ACTION_BLOCKED] 'Reload()'); the harness (wow.lua) models that. Handover.Reload lays
    # the secure "/reload" key over the button: the click is the game's own /reload, before() first.
    s = State()
    s.load("Handover.lua")
    s.run(r"""
local H = NS_TestAddon.Handover
local fight = false
InCombatLockdown = function() return fight end
-- The old way, as the harness's game sees it: blocked, no reload.
ReloadUI()
eq(RELOADS, 0, "addon code: no reload")
eq(#BLOCKED, 1, "addon code: the game's blocked-action error")
BLOCKED = {}
ERRORS = {}
local made = 0
local cf = CreateFrame
CreateFrame = function(...) made = made + 1 return cf(...) end
local b = CreateFrame("Button", nil, UIParent)
b:SetSize(120, 24)
b:SetPoint("CENTER")
local mouse = b
rawset(b, "IsMouseOver", function(self) return mouse == self end)
local entered, left = 0, 0
b:SetScript("OnEnter", function() entered = entered + 1 end)
b:SetScript("OnLeave", function() left = left + 1 end)
local ran = {}
eq(H.Reload(b, function() ran[#ran + 1] = "before" end), true, "armed")
eq(made, 1, "no key made until it's needed")
eq(H.ReloadOver(b), false, "not over it before the mouse comes")
-- The mouse on the button: the key over it, at its place, above it.
b:GetScript("OnEnter")(b)
eq(H.ReloadOver(b), true, "the key over the button")
local k = GloweyReloadKey
ok(k ~= nil and k.__template == "SecureActionButtonTemplate", "a secure action button")
eq(k:GetAttribute("type"), "macro", "a macro")
eq(k:GetAttribute("macrotext"), "/reload", "/reload")
eq(k:GetAttribute("useOnKeyDown"), false, "on the release")
eq(k:GetParent(), UIParent, "UIParent's child")
local _, rel = k:GetPoint(1)
eq(rel, UIParent, "anchored to the screen, not to the button")
ok(k:GetFrameLevel() > b:GetFrameLevel(), "above the button")
-- The click: before() runs, then the game's own /reload.
k:Click("LeftButton")
eq(ran[1], "before", "before() ran in the click")
eq(RELOADS, 1, "reloaded through the secure macro")
eq(#BLOCKED, 0, "no blocked-action error")
-- before() saying false: no reload.
H.Reload(b, function() return false end)
b:GetScript("OnEnter")(b)
k:Click("LeftButton")
eq(RELOADS, 1, "before() false: no reload")
eq(k:GetAttribute("macrotext"), nil, "and no macro left on the key")
-- The mouse elsewhere (a key left behind): no reload.
H.Reload(b, true)
b:GetScript("OnEnter")(b)
mouse = nil
k:Click("LeftButton")
eq(RELOADS, 1, "the mouse off the button: no reload")
eq(H.ReloadOver(b), false, "and the key put away")
-- Right button: nothing.
mouse = b
b:GetScript("OnEnter")(b)
k:Click("RightButton")
eq(RELOADS, 1, "right button: no reload")
-- The mouse leaving the key: away, the button's own OnLeave runs.
b:GetScript("OnEnter")(b)
local was = left
k:GetScript("OnLeave")(k)
eq(H.ReloadOver(b), false, "left: away")
ok(left > was, "the button's look left too")
-- The button hiding: away.
b:GetScript("OnEnter")(b)
b:Hide()
eq(H.ReloadOver(b), false, "button hidden: away")
b:Show()
-- A fight starts: away before the lockdown; none placed in one.
b:GetScript("OnEnter")(b)
Fire("PLAYER_REGEN_DISABLED")
eq(H.ReloadOver(b), false, "a fight: away")
fight = true
b:GetScript("OnEnter")(b)
eq(H.ReloadOver(b), false, "never placed in a fight")
eq(H.ReloadPad(b), nil, "nor for a controller")
fight = false
-- A controller's A (Daylight UI's secure key: { type = "click", clickbutton }): the key reloads.
mouse = nil
local a = H.ReloadPad(b)
ok(type(a) == "table" and a.type == "click" and a.clickbutton == k, "a click on the key")
local twin = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
for kk, v in pairs(a) do twin:SetAttribute(kk, v) end
twin:Click("LeftButton")
eq(RELOADS, 2, "the controller's A reloads")
-- Disarmed: nothing.
H.Reload(b, nil)
mouse = b
b:GetScript("OnEnter")(b)
eq(H.ReloadOver(b), false, "disarmed: no key")
eq(#BLOCKED, 0, "never the blocked-action error")
""")
    return s


@case
def Handover_reload_ask_flag():
    # AskOnce hands main.reload to the guide, and main's own answer comes back (false: no reload).
    s = State()
    s.load("Handover.lua")
    s.run(r"""
local H = NS_TestAddon.Handover
TestAddonDB = {}
local LAST
NS_TestAddon.Guide = { Note = function(title, body, main, other, onClose) LAST = { main = main } return true end }
H.AskOnce({ owner = "TestAddon", id = "r", title = "t", body = "b", main = { "Go", function(x) if x == 1 then return false end return true end, reload = true } })
eq(LAST.main.reload, true, "reload handed to the guide")
eq(LAST.main[2](1), false, "main's answer comes back")
eq(LAST.main.typed, nil, "no typed unless given")
local said = 0
H.AskOnce({ owner = "TestAddon", id = "t", title = "t", body = "b", main = { "Go", function() end, reload = true, typed = function() said = said + 1 end } })
eq(type(LAST.main.typed), "function", "typed handed to the guide with reload")
if type(LAST.main.typed) == "function" then LAST.main.typed() end
eq(said, 1, "the plugin's own line")
H.AskOnce({ owner = "TestAddon", id = "u", title = "t", body = "b", main = { "Go", function() end, typed = function() end } })
eq(LAST.main.typed, nil, "typed without reload: not handed")
H.AskOnce({ owner = "TestAddon", id = "s", title = "t", body = "b", main = { "Go", function() end } })
eq(LAST.main.reload, nil, "no reload unless asked")
""")
    return s


# ---------------------------------------------------------------------------------------------
# Clash: other addons overlapping ours, the window and the login note
# ---------------------------------------------------------------------------------------------
CLASH_SETUP = r"""
local ns = NS_TestAddon
TestAddonDB = TestAddonDB or {}
LOADED_ADDONS = { TestAddon = true, RivalAddon = true }
C_AddOns.GetAddOnMetadata = function(name, field)
	if field == "Title" then return name == "RivalAddon" and "|cff00ff00Rival|r Addon" or ("Glowey's " .. name .. " (DaylightUI Plugin)") end
	return nil
end
RIVAL = { on = true }
OURS = { on = true }
USED = {}
OPENED = 0
local spec = { off = false, get = function() return RIVAL.on end, set = function(v) RIVAL.on = v return true end }
ns.Clash.Declare("TestAddon", {
	id = "job", label = "The Job", page = "jobPage",
	rivals = { { addon = "RivalAddon", name = "Rival", options = function() OPENED = OPENED + 1 end, handover = spec },
	           { addon = "NotLoaded", name = "Nobody" } },
	status = function()
		if OURS.on and RIVAL.on then return "both" end
		return OURS.on and "ours" or "theirs"
	end,
	use = function(side, addon) USED[#USED + 1] = side .. ":" .. addon OURS.on = side == "ours" end,
	frames = { "TestAddonFrame" },
	slash = { "TESTADDON" },
	bindings = { "CLICK TestAddonButton:LeftButton" },
})
function Rows(kind)
	local out = {}
	for _, e in ipairs(ns.Clash.Items()) do if kind == nil or e.kind == kind then out[#out + 1] = e end end
	return out
end
function FindButton(f, label, seen)
	seen = seen or {}
	if type(f) ~= "table" or seen[f] then return nil end
	seen[f] = true
	-- The words a player sees: a button with its own label (Daylight UI's, Host's) shows only that
	-- label, never the Button's own text (b:SetText alone left the Overlaps window's buttons blank).
	local shown = f.text and f.text.__text or (not f.text and f.__text) or nil
	if f.__kind == "Button" and f:IsVisible() and shown == label then return f end
	for _, k in ipairs(f.__kids or {}) do local b = FindButton(k, label, seen) if b then return b end end
	return nil
end
function Login()
	Fire("ADDON_LOADED", "TestAddon")
	LOGGED_IN = true
	Fire("PLAYER_LOGIN")
	Fire("PLAYER_ENTERING_WORLD", true, false)
end
"""


def clash_state(before=""):
    s = State()
    s.run(before)
    s.load("Host.lua")
    s.load("Guide.lua")
    s.load("Handover.lua")
    s.load("Clash.lua")
    s.run(CLASH_SETUP)
    return s


@case
def Clash_rivals_pick_and_note():
    s = clash_state()
    s.run(r"""
local ns = NS_TestAddon
Login()
RunTimers(30)
local rows = Rows("rival")
eq(#rows, 1, "one loaded rival (the other isn't loaded)")
local e = rows[1]
eq(e and e.title, "Rival Addon", "its .toc title, colors stripped")
eq(e and e.status, "both", "both do it before any pick")
eq(e and e.canUse, true, "a choice")
eq(RIVAL.on, true, "nothing switched before the player picks")
ok(FindButton(UIParent, GloweyClash.impl.T("SHOW")) ~= nil, "the login note's Show Overlaps")
eq(TestAddonDB.clash.seen[e.id], true, "seen once noted")
GloweyClash.impl.Use(e, "ours")
eq(USED[1], "ours:RivalAddon", "the plugin's own use()")
eq(RIVAL.on, false, "Use Ours: their switch off")
eq(TestAddonDB.handover.took["clash:job:RivalAddon"] ~= nil, true, "what it was is kept")
eq(TestAddonDB.clash.picks[e.id], "ours", "the pick kept")
eq(Rows("rival")[1].status, "ours", "now ours")
GloweyClash.impl.Use(Rows("rival")[1], "theirs")
eq(RIVAL.on, true, "Use Theirs: their switch back")
eq(TestAddonDB.handover.took["clash:job:RivalAddon"], nil, "the record dropped")
eq(Rows("rival")[1].status, "theirs", "now theirs")
GloweyClash.impl.Ignore(Rows("rival")[1], true)
eq(Rows("rival")[1].ignored, true, "ignored")
GloweyClash.impl.Ignore(Rows("rival")[1], false)
eq(Rows("rival")[1].ignored, false, "watched again")
-- A later login: nothing new, no note.
local up = FindButton(UIParent, GloweyClash.impl.T("SHOW"))
if up then up:Click() end
RunTimers(1)
if GloweyClashWindow then GloweyClashWindow:Hide() end
GloweyClash.state.noticed = nil
GloweyClash.impl.Notice()
ok(FindButton(UIParent, GloweyClash.impl.T("SHOW")) == nil, "no note when nothing is new")
""")
    return s


@case
def Clash_toggle_repaints():
    # The player's real path: click a Use button in the open window, let a frame pass, and the
    # picked side's button (and only it) wears the gradient; click the other, and it moves.
    # Both a declared rival row and a provided row (Addon Skins' kind).
    s = clash_state()
    s.run(r"""
local ns = NS_TestAddon
PROV = { daylight = true }
ns.Clash.Provide("TestAddon", function()
	return { { id = "p1", addon = "RivalAddon", label = "Repair", ours = "Daylight UI",
		status = PROV.daylight and "ours" or "theirs",
		use = function(side) PROV.daylight = side == "ours" end } }
end)
Login()
RunTimers(30)
local note = FindButton(UIParent, GloweyClash.impl.T("NOT_NOW"))
if note then note:Click() end
SlashCmdList.GLOWEYHOST("overlaps")
RunTimers(1)
local f = GloweyClashWindow
local T = GloweyClash.impl.T
local function Btn(label, nth)
	-- every visible button with these words, in row order (top first)
	local found = {}
	local function walk(x, seen)
		if type(x) ~= "table" or seen[x] then return end
		seen[x] = true
		local shown = x.text and x.text.__text or (not x.text and x.__text) or nil
		if x.__kind == "Button" and x:IsVisible() and shown == label then found[#found + 1] = x end
		for _, k in ipairs(x.__kids or {}) do walk(k, seen) end
	end
	walk(f, {})
	table.sort(found, function(a, b) return (a.__y or 0) < (b.__y or 0) end)
	return found[nth or 1], #found
end
local function Lit(b) return b ~= nil and b.__picked == true and b.__pick ~= nil and b.__pick:IsShown() and b.__pick:GetTexture() ~= nil end
local RIV = GloweyClash.impl.Title("RivalAddon")
local OUR = GloweyClash.impl.Title("TestAddon")
-- the provided row: Daylight UI picked now
local pDay, pRiv
for _, e in ipairs(GloweyClash.impl.Items()) do if e.kind == "provided" then pDay = e end end
eq(pDay and pDay.status, "ours", "provided row starts on Daylight UI")
local dayBtn = Btn(T("USE"):format("Daylight UI"))
ok(Lit(dayBtn), "Use Daylight UI lit at first")
local rivBtns = {}
for i = 1, 2 do rivBtns[i] = Btn(T("USE"):format(RIV), i) end
-- click Use <rival> on the provided row: find which of the two Use <rival> buttons sits on that row
local pr = dayBtn and dayBtn.__y
local provRiv
for i = 1, 2 do if rivBtns[i] and pr and rivBtns[i].__y == pr then provRiv = rivBtns[i] end end
ok(provRiv ~= nil, "the provided row's Use " .. RIV)
ok(provRiv and not Lit(provRiv), "not lit before the click")
if provRiv then provRiv:Click() end
RunTimers(1)
eq(PROV.daylight, false, "the click picked the rival")
local dayAfter = Btn(T("USE"):format("Daylight UI"))
local provRivAfter
for i = 1, 2 do local b = Btn(T("USE"):format(RIV), i) if b and dayAfter and b.__y == dayAfter.__y then provRivAfter = b end end
ok(provRivAfter and Lit(provRivAfter), "after the click: Use " .. RIV .. " lit")
ok(dayAfter and not Lit(dayAfter), "after the click: Use Daylight UI not lit")
if dayAfter then dayAfter:Click() end
RunTimers(1)
eq(PROV.daylight, true, "clicked back")
local dayBack = Btn(T("USE"):format("Daylight UI"))
ok(Lit(dayBack), "back: Use Daylight UI lit again")
-- the declared rival row: Use <ours> then Use <rival>
local ourBtn = Btn(T("USE"):format(OUR))
if ourBtn then ourBtn:Click() end
RunTimers(1)
ourBtn = Btn(T("USE"):format(OUR))
ok(Lit(ourBtn), "rival row: Use " .. OUR .. " lit after its click")
local rb
for i = 1, 2 do local b = Btn(T("USE"):format(RIV), i) if b and ourBtn and b.__y == ourBtn.__y then rb = b end end
ok(rb and not Lit(rb), "rival row: Use " .. RIV .. " not lit")
if rb then rb:Click() end
RunTimers(1)
ourBtn = Btn(T("USE"):format(OUR))
for i = 1, 2 do local b = Btn(T("USE"):format(RIV), i) if b and ourBtn and b.__y == ourBtn.__y then rb = b end end
ok(rb and Lit(rb), "rival row: Use " .. RIV .. " lit after its click")
ok(ourBtn and not Lit(ourBtn), "rival row: Use " .. OUR .. " no longer lit")
""")
    return s


@case
def Clash_reapply_at_login():
    # A pick of "ours" keeps their switch off at the next login (the addon put it back on).
    s = clash_state(r"""
TestAddonDB = { clash = { picks = { ["rival:TestAddon:job:RivalAddon"] = "ours" } } }
""")
    s.run(r"""
Login()
RunTimers(30)
eq(RIVAL.on, false, "taken again at login")
""")
    return s


@case
def Clash_touches():
    s = clash_state(r"""
STACK = nil
STACKS = 0
debugstack = function() STACKS = STACKS + 1 return STACK end
TestAddonFrame = CreateFrame("Frame", "TestAddonFrame", UIParent)
Prot = CreateFrame("Frame", "TestAddonProtected", UIParent)
Prot.IsProtected = function() return true, true end
""")
    s.run(r"""
GloweyClash.state.features[1].frames = { "TestAddonFrame", "TestAddonProtected" }
Login()
RunTimers(1)
local OURS_LINE = "[Interface/AddOns/TestAddon/Libs/GloweyLib/Clash.lua]:10: in function <...>\n[C]: in function 'SetPoint'\n"
STACK = OURS_LINE .. "[Interface/AddOns/TestAddon/Core.lua]:5: in function 'Place'\n[Interface/AddOns/Other/x.lua]:9: in function\n"
TestAddonFrame:SetPoint("CENTER")
STACK = OURS_LINE .. "[Interface/AddOns/DaylightUI/Movers.lua]:130: in function 'Apply'\n"
TestAddonFrame:SetPoint("CENTER")
STACK = OURS_LINE .. "[Interface/AddOns/Blizzard_UIParent/UIParent.lua]:22: in function\n"
TestAddonFrame:Hide()
STACK = OURS_LINE .. '[string "/run TestAddonFrame:Hide()"]:1: in main chunk\n'
TestAddonFrame:Hide()
eq(#Rows("touch"), 0, "ours, Daylight UI's, the game's and a macro's are let be")
NOW = NOW + 2
STACK = OURS_LINE .. "(tail call): ?\n[Interface/AddOns/Mover/Mover.lua]:44: in function 'Grab'\n"
TestAddonFrame:SetPoint("TOP")
TestAddonFrame:ClearAllPoints()
local t = Rows("touch")
eq(#t, 1, "one row for SetPoint and ClearAllPoints")
eq(t[1] and t[1].addon, "Mover", "the caller's folder")
eq(t[1] and t[1].site, "Mover/Mover.lua:44", "where")
NOW = NOW + 2
local before = STACKS
for _ = 1, 30 do TestAddonFrame:SetAlpha(0.5) end
eq(STACKS - before, GloweyClash.impl.BUDGET, "a frame's stack read BUDGET times a second")
eq(#Rows("touch"), 2, "and its fade noted once")
NOW = NOW + 2
InCombatLockdown = function() return true end
before = STACKS
TestAddonFrame:SetScale(2)
eq(STACKS, before, "no stack read in a fight")
InCombatLockdown = function() return false end
eq(GloweyClash.state.hooked[Prot], false, "a protected frame is never hooked")
ok(rawget(Prot, "SetPoint") == nil, "its methods are its own")
issecretvalue = function(v) return v == STACK end
NOW = NOW + 2
STACK = OURS_LINE .. "[Interface/AddOns/Sneaky/s.lua]:1: in function\n"
TestAddonFrame:SetParent(UIParent)
issecretvalue = nil
eq(#Rows("touch"), 2, "a secret stack names nobody")
local what = GloweyClash.impl.Words(t[1])
ok(type(what) == "string" and what:find("The Job", 1, true), "the row's words name the frame")
""")
    return s


@case
def Clash_commands_and_keys():
    s = clash_state(r"""
SLASH_TESTADDON1 = "/test"
SLASH_TESTADDON2 = "/tst"
SlashCmdList.TESTADDON = function() end
SLASH_OTHERTHING1 = "/TEST"
SlashCmdList.OTHERTHING = function() end
SLASH_GLOWEYHOST_TST1 = "/tst"
-- The chat box has read the list once (Blizzard_ChatFrameBase ChatFrameUtil.lua ImportListToHash):
-- each entry moved into the list's proxy, the list emptied, the hash written (OtherThing's last).
SLASH_PROXY = {}
for k, v in pairs(SlashCmdList) do SLASH_PROXY[k] = v end
for k in pairs(SLASH_PROXY) do SlashCmdList[k] = nil end
setmetatable(SlashCmdList, { __index = SLASH_PROXY })
hash_SlashCmdList = { ["/TEST"] = SLASH_PROXY.OTHERTHING, ["/TST"] = SLASH_PROXY.TESTADDON }
LOADED_ADDONS = { OtherThing = true, Polestar = true }
C_AddOns.GetNumAddOns = function() return 3 end
C_AddOns.GetAddOnInfo = function(i) return ({ "TestAddon", "OtherThing", "Polestar" })[i] end
GetBindingKey = function(action) if action == "CLICK TestAddonButton:LeftButton" then return "F", "G", "H" end end
GetBindingAction = function(key, override)
	if key == "F" and override then return "SOMEONE_ELSES" end
	if key == "H" and override then return "CLICK PolestarQuestItemButton:LeftButton" end
	if key == "G" then return "CLICK DaylightEssentialsHaloButton2:LeftButton" end
	return "CLICK TestAddonButton:LeftButton"
end
_G["BINDING_NAME_CLICK PolestarQuestItemButton:LeftButton"] = "Use quest item"
""")
    s.run(r"""
LOADED_ADDONS.OtherThing = true
LOADED_ADDONS.Polestar = true
Login()
RunTimers(30)
local sl = Rows("slash")
eq(#sl, 1, "one command shared with another addon (our own keys and Host's aren't others)")
eq(sl[1] and sl[1].cmd, "/test", "the command")
eq(sl[1] and sl[1].addon, "OtherThing", "the addon guessed from its key")
eq(GloweyClash.impl.SlashWinner("/test", "TESTADDON", "OTHERTHING"), "theirs", "the chat box runs theirs")
local what, now, step = GloweyClash.impl.Words(sl[1])
eq(now, GloweyClash.impl.F("SLASH_THEIRS", "/test", GloweyClash.impl.Pop(sl[1].title), sl[1].ours or GloweyClash.impl.Title("TestAddon")),
	"and says so, naming both addons")
ok(not tostring(now):find("other addon", 1, true), "no 'the other addon': its name instead")
ok(tostring(what):find("The Job", 1, true) ~= nil, "the command row names the part it belongs to")
ok(type(step) == "string" and step:find(GloweyClash.impl.T("IGNORE"), 1, true) ~= nil, "and a step naming the row's own button")
local k = Rows("key")
table.sort(k, function(a, b) return a.key < b.key end)
eq(#k, 2, "two keys held by other addons' overrides (our own Halo's isn't)")
eq(k[1] and k[1].key, "F", "the key")
eq(k[1] and k[1].title, GloweyClash.impl.T("ANOTHER"), "nobody to name for a binding that isn't a button")
local kw, _, ks = GloweyClash.impl.Words(k[1])
ok(not tostring(kw):find("SOMEONE_ELSES", 1, true), "the game's inside name for a binding is never shown")
eq(ks, GloweyClash.impl.F("NEXT_KEY", GloweyClash.impl.Btn(GloweyClash.impl.T("IGNORE"))), "the key step")
ok(tostring(ks):find("|cffffd100", 1, true) ~= nil, "the button it names in gold")
eq(k[2] and k[2].addon, "Polestar", "a CLICK binding's owner guessed from the button's name")
eq(k[2] and k[2].title, GloweyClash.impl.Title("Polestar"), "and named in the title")
local pw = GloweyClash.impl.Words(k[2])
ok(tostring(pw):find("Use quest item", 1, true) ~= nil, "its binding's name from the Key Bindings list")
ok(not tostring(pw):find("CLICK ", 1, true), "never the action's inside name")
-- English names ending in "s" take a bare "'".
local F = GloweyClash.impl.F
eq(F("OWN", "Glowey's Essentials"), "Glowey's Essentials' settings", "no Essentials's")
eq(F("OWN", "Polestar"), "Polestar's settings", "a name not ending in s keeps 's")
eq(F("SLASH_THEIRS", "/kos", "Kill On Sight", "Glowey's Essentials"),
	"Now: /kos runs Kill On Sight, not Glowey's Essentials.", "the command line")
""")
    return s


@case
def Clash_slash_winner_waiting():
    # A command added after the chat box last read SlashCmdList is still in the list itself; the next
    # command typed writes it into hash_SlashCmdList over the one there (ImportListToHash), so it
    # wins. Both waiting: the game's pairs() order picks (nil). Emulated here: Import() below.
    s = clash_state(r"""
SLASH_PROXY = {}
setmetatable(SlashCmdList, { __index = SLASH_PROXY })
hash_SlashCmdList = {}
function Import()
	for k, v in pairs(SlashCmdList) do
		local i = 1
		while _G["SLASH_" .. k .. i] do hash_SlashCmdList[_G["SLASH_" .. k .. i]:upper()] = v i = i + 1 end
		SLASH_PROXY[k] = v
	end
	for k in pairs(SLASH_PROXY) do SlashCmdList[k] = nil end
end
function Reg(key, cmd) _G["SLASH_" .. key .. "1"] = cmd SlashCmdList[key] = function() RAN = key end end
function Runs(cmd) RAN = nil Import() local f = hash_SlashCmdList[cmd:upper()] if f then f() end return RAN end
""")
    s.run(r"""
local W = GloweyClash.impl.SlashWinner
Reg("TESTADDON", "/a") Reg("OTHERA", "/a")
eq(W("/a", "TESTADDON", "OTHERA"), nil, "both waiting: nobody can tell")
Reg("TESTADDON", "/b") Runs("/b") Reg("OTHERB", "/b")
eq(W("/b", "TESTADDON", "OTHERB"), "theirs", "theirs added after ours was read: theirs")
eq(Runs("/b"), "OTHERB", "and theirs is what runs")
Reg("OTHERC", "/c") Runs("/c") Reg("TESTADDON", "/c")
eq(W("/c", "TESTADDON", "OTHERC"), "ours", "ours added after theirs was read: ours")
eq(Runs("/c"), "TESTADDON", "and ours is what runs")
Reg("OTHERD", "/d") Reg("TESTADDON", "/d") local won = Runs("/d")
eq(W("/d", "TESTADDON", "OTHERD"), won == "TESTADDON" and "ours" or "theirs", "both read: the hash says")
""")
    return s


@case
def Clash_caller_client_lines():
    # debugstack lines as this client writes them (the shapes in BugGrabber's saved errors on
    # Forever 1.60.1: "[Interface/AddOns/<Folder>/<file>.lua]:<n>: in function ...", "[C]: in
    # function 'X'", "[C]: ?", a binding's code "[TOGGLEWORLDMAP]:1: in function <[string ...]:1>"),
    # and the older shapes ("Interface\AddOns\...:<n>:", "[string ...]").
    s = clash_state(r"""
STACK = nil
debugstack = function() return STACK end
""")
    s.run(r"""
local C = GloweyClash.impl.Caller
local NL, BS, Q = string.char(10), string.char(92), string.char(34)
local function lines(...) return table.concat({ ... }, NL) .. NL end
local TOP = lines("[Interface/AddOns/TestAddon/Libs/GloweyLib/Clash.lua]:603: in function 'Touched'",
	"[Interface/AddOns/TestAddon/Libs/GloweyLib/Clash.lua]:640: in function <Interface/AddOns/TestAddon/Libs/GloweyLib/Clash.lua:640>")
local function caller(...) STACK = TOP .. lines(...) return C() end
local f, site = caller("[C]: in function 'SetPoint'", "[Interface/AddOns/MoveAnything/MoveAnything.lua]:1234: in function 'Grab'", "[C]: ?")
eq(f, "MoveAnything", "the client's bracket shape: folder")
eq(site, "MoveAnything/MoveAnything.lua:1234", "and where")
f = caller("[C]: ?", "[Interface/AddOns/!BugGrabber/BugGrabber.lua]:554: in function '?'")
eq(f, "!BugGrabber", "a folder with a mark in its name")
f = caller("[C]: in function 'SetPoint'", "[Interface/AddOns/Blizzard_MapCanvas/Blizzard_MapCanvas.lua]:331: in function 'AcquirePin'")
eq(f, nil, "the game's own")
f = caller("[C]: in function 'Hide'", "[TOGGLEWORLDMAP]:1: in function <[string " .. Q .. "TOGGLEWORLDMAP" .. Q .. "]:1>")
eq(f, nil, "a key binding's code: nobody")
f = caller("[C]: in function 'Hide'", "[string " .. Q .. "/run TestAddonFrame:Hide()" .. Q .. "]:1: in main chunk")
eq(f, nil, "a macro: nobody")
f = caller("[C]: in function 'Hide'", "[Interface/AddOns/DaylightUI/Movers.lua]:130: in function 'Apply'")
eq(f, nil, "Daylight UI's: ours")
f, site = caller("[C]: in function 'SetPoint'", "Interface" .. BS .. "AddOns" .. BS .. "OldMover" .. BS .. "Core.lua:12: in function 'Move'")
eq(f, "OldMover", "the old shape: folder")
eq(site, "OldMover/Core.lua:12", "the old shape: where")
""")
    return s


@case
def Clash_window():
    s = clash_state(r"""
TestAddonFrame = CreateFrame("Frame", "TestAddonFrame", UIParent)
""")
    s.run(r"""
local ns = NS_TestAddon
Login()
RunTimers(30)
local note = FindButton(UIParent, GloweyClash.impl.T("NOT_NOW"))
if note then note:Click() end
ok(GloweyHost.state.commands.overlaps ~= nil, "the overlaps command (Host's /glowey overlaps)")
SlashCmdList.GLOWEYHOST("overlaps")
RunTimers(1)
local f = GloweyClashWindow
ok(f ~= nil and f:IsShown(), "the window is up")
local R = Rows("rival")[1] or {}
local OURS = R.ours or GloweyClash.impl.Title("TestAddon")
local THEIRS = R.title or R.addon or "?"
local T = GloweyClash.impl.T
local use = f and FindButton(f, T("USE"):format(OURS))
ok(use ~= nil, "Use <ours>, by name")
ok(f and FindButton(f, T("USE"):format(THEIRS)) ~= nil, "Use <theirs>, by name")
ok(f and FindButton(f, T("SETTINGS"):format(THEIRS)) ~= nil, "<theirs> Settings")
ok(f and FindButton(f, T("SETTINGS"):format(GloweyClash.impl.Title("TestAddon"))) ~= nil, "<ours> Settings")
if use then use:Click() end
RunTimers(1)
eq(RIVAL.on, false, "its click picked ours")
GloweyClash.impl.Paint()
local picked = FindButton(f, T("USE"):format(OURS))
local other = FindButton(f, T("USE"):format(THEIRS))
ok(picked and picked.__picked == true and picked.__pick and picked.__pick:IsShown(), "the picked side's button wears the accent gradient")
ok(picked and picked.__pick and picked.__pick:GetTexture() ~= nil, "with an image under the tint (PaintAccent only tints: no image, nothing drawn)")
do
	-- (Always the Daylight gradient, blue to pink, left to right at 0.9, whatever the player's accent
	-- or gradient setting: it was the player's accent, which with gradients off was a flat gray.)
	local got, accentAsked
	local tex = picked and picked.__pick
	local A = f.p and f.p.API
	local was = A and A.PaintAccent
	if A then A.PaintAccent = function() accentAsked = true return true end end
	if tex then rawset(tex, "SetGradient", function(self, o, lo, hi) got = { o, lo, hi } end) end
	local cc = rawget(_G, "CreateColor")
	if not cc then _G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end end
	GloweyClash.impl.Paint()
	if not cc then _G.CreateColor = nil end
	if A then A.PaintAccent = was end
	local function near(c, r, g, b, a) return c and math.abs(c.r - r) < 0.002 and math.abs(c.g - g) < 0.002 and math.abs(c.b - b) < 0.002 and math.abs(c.a - a) < 0.002 end
	ok(got and got[1] == "HORIZONTAL", "the picked fill runs left to right: " .. tostring(got and got[1]))
	ok(got and near(got[2], 0.118, 0.565, 1, 0.9) and near(got[3], 0.902, 0.353, 0.447, 0.9), "from Daylight blue to pink, at 0.9")
	ok(not accentAsked, "whatever the player's accent: it isn't asked")
end
ok(other and not other.__picked and not (other.__pick and other.__pick:IsShown()), "the other side's doesn't")
ok(picked and picked:IsEnabled(), "and stays clickable, not grayed")
local theirs = f and FindButton(f, T("SETTINGS"):format(THEIRS))
if theirs then theirs:Click() end
eq(OPENED, 1, "their options opened")
local ign = f and FindButton(f, GloweyClash.impl.T("IGNORE"))
if ign then ign:Click() end
RunTimers(1)
ok(f and FindButton(f, GloweyClash.impl.T("WATCH")) ~= nil, "ignored: Watch Again")
do
	local gold = false
	for _, fs in pairs(f and f.lines or {}) do
		if fs:IsShown() and tostring(fs:GetText() or ""):find("|cffffd100", 1, true) then gold = true end
	end
	ok(not gold, "a hidden row's lines carry no gold")
end
ok(f and f.thumb ~= nil and f.ctl ~= nil, "a thumb and its control (Host.Grip)")
for i = 1, 30 do
	GloweyClash.state.touches["t" .. i] = { id = "touch:x" .. i, kind = "touch", owner = "TestAddon",
		feature = GloweyClash.state.features[1], addon = "A" .. i, verb = "moved", n = 1 }
end
GloweyClash.impl.Paint()
ok(f and (f.range or 0) > 0, "a range to scroll")
if f then
	f.ctl.set(40)
	eq(f.scroll:GetVerticalScroll(), 40, "the thumb's control scrolls")
end
for _, name in ipairs(UISpecialFrames) do local x = _G[name] if x and x:IsShown() then x:Hide() end end
RunTimers(1)
ok(f and not f:IsShown(), "Escape closed it")
local g = ns.ClashGroup()
eq(g.label, GloweyClash.impl.T("TITLE"), "the options group")
eq(g.items[2].type, "button", "its button")
local text = g.items[1].label()
ok(type(text) == "string" and text ~= "", "its summary")
g.items[2].func()
RunTimers(1)
ok(f and f:IsShown(), "its button opens the window")
eq(GloweyClash.impl.HubItem("TestAddon").type, "button", "the hub's row")
for loc, t in pairs(GloweyClash.impl.TEXT) do
	for key, en in pairs(GloweyClash.impl.TEXT.enUS) do
		local v = t[key]
		ok(type(v) == "string" and v ~= "", loc .. " has " .. key)
		if type(v) == "string" then
			local a, b = {}, {}
			for x in en:gmatch("%%[sd]") do a[#a + 1] = x end
			for x in v:gmatch("%%[sd]") do b[#b + 1] = x end
			eq(table.concat(b, ","), table.concat(a, ","), loc .. " " .. key .. " placeholders")
		end
	end
end
""")
    return s


@case
def Clash_steps_and_site():
    # Every row ends with one step naming only the buttons it has; where a frame was touched is a
    # tooltip on the row's name, never a line; a hidden row keeps its first line only.
    s = clash_state(r"""
TestAddonFrame = CreateFrame("Frame", "TestAddonFrame", UIParent)
TIPLINES = {}
GameTooltip.AddLine = function(_, text) TIPLINES[#TIPLINES + 1] = tostring(text) end
""")
    s.run(r"""
Login()
RunTimers(30)
local note = FindButton(UIParent, GloweyClash.impl.T("NOT_NOW"))
if note then note:Click() end
local I = GloweyClash.impl
local T, F = I.T, I.F
local e = Rows("rival")[1]
local ours, them = e.ours or I.Title("TestAddon"), e.title
local _, now, step = I.Words(e)
eq(now, T("NOW_BOTH"), "both: a short Now line")
eq(step, F("NEXT_PICK", I.Btn(T("USE"):format(ours)), I.Btn(T("USE"):format(them))), "both: pick one with the row's Use buttons")
I.Use(e, "ours")
_, now, step = I.Words(Rows("rival")[1])
eq(step, F("NEXT_SWITCH", them, I.Btn(T("USE"):format(them))), "ours picked: how to let the other do it")
local d = GloweyClash.state.features[1]
local row = { kind = "rival", owner = "TestAddon", feature = d, rival = d.rivals[1], addon = "RivalAddon", title = them,
	status = "both", canUse = false }
_, _, step = I.Words(row)
eq(step, F("NEXT_OFF", I.Btn(T("SETTINGS"):format(them)), I.Btn(T("SETTINGS"):format(ours)), I.Btn(T("IGNORE"))),
	"no Use pair: turn one off, naming both Settings buttons")
row.rival = { addon = "RivalAddon" }
_, _, step = I.Words(row)
eq(step, F("NEXT_OFF", F("OWN", them), I.Btn(T("SETTINGS"):format(ours)), I.Btn(T("IGNORE"))),
	"no settings opener: its own settings, no button named")
row.status = "theirs"
_, _, step = I.Words(row)
eq(step, F("NEXT_NONE", I.Btn(T("IGNORE"))), "the other does it alone: nothing to do")
GloweyClash.state.touches.x = { id = "touch:x", kind = "touch", owner = "TestAddon", feature = d, addon = "Mover",
	verb = "moved", site = "Mover/Mover.lua:44", n = 1 }
I.Items()
local tw, _, ts, site = I.Words(GloweyClash.state.touches.x)
ok(tostring(tw):find("window", 1, true) ~= nil, "a touch row says window, not frame")
eq(site, "Mover/Mover.lua:44", "the site kept for the tooltip")
eq(ts, F("NEXT_TOUCH", F("OWN", I.Title("Mover")), I.Btn(T("IGNORE"))), "a touch row's step")
I.Open()
local f = GloweyClashWindow
local siteLine, stepLine = false, false
for _, fs in pairs(f.lines) do
	if fs:IsShown() and tostring(fs:GetText()):find("Mover.lua", 1, true) then siteLine = true end
	if fs:IsShown() and fs:GetText() == ts then stepLine = true end
end
eq(siteLine, false, "no 'Seen at' line on the row")
eq(stepLine, true, "the step drawn under the row")
local strip
for _, st in ipairs(f.sites or {}) do if st:IsShown() and st.site == "Mover/Mover.lua:44" then strip = st end end
ok(strip ~= nil, "a hover strip over the row's name")
if strip then
	strip:GetScript("OnEnter")(strip)
	local all = table.concat(TIPLINES, "|")
	ok(all:find(T("SITE_HEAD"), 1, true) ~= nil, "the tooltip's heading")
	ok(all:find("Mover/Mover.lua:44", 1, true) ~= nil, "the file and line in the tooltip")
end
for _, r in ipairs(Rows()) do I.Ignore(r, true) end
I.Paint()
local shownNow = false
for _, fs in pairs(f.lines) do
	if fs:IsShown() and (fs:GetText() == T("NOW_BOTH") or fs:GetText() == ts) then shownNow = true end
end
eq(shownNow, false, "hidden rows: no Now line, no step")
ok(FindButton(f, T("WATCH")) ~= nil, "hidden rows: Show It Again")
eq(f.thumb:GetWidth(), 4, "the list's thumb is 4 px")
""")
    return s


@case
def Host_grip_size():
    # The shared thumb: 4 px, a 16 px grab (GRIP_PAD 6 each side), 6 px under the mouse.
    s = State()
    s.load("Host.lua")
    s.run(r"""
local ns = NS_TestAddon
local along = CreateFrame("ScrollFrame", nil, UIParent)
local thumb = along:CreateTexture()
thumb:SetWidth(4)
local ctl = { range = function() return 100 end, at = function() return 0 end, set = function() end }
local g = ns.Host.Grip(thumb, along, ctl, 6)
eq(g and g:GetWidth(), 16, "a 16 px grab round a 4 px thumb")
g:GetScript("OnEnter")(g)
eq(thumb:GetWidth(), 6, "6 px under the mouse")
g:GetScript("OnLeave")(g)
eq(thumb:GetWidth(), 4, "4 px again")
""")
    return s


@case
def Host_words_fall_back():
    # Reworded standalone lines: the new key's line, else the old key's (a language file not yet
    # updated), else the new English.
    s = State()
    s.ns("TestAddon")
    s.run(r"""
NS_TestAddon.L = setmetatable({}, { __index = function(_, k) return k end })
rawset(NS_TestAddon.L, "Glowey's Plugins", "Плагины Glowey")
""")
    s.load("Host.lua")
    s.run(r"""
local T = GloweyHost.impl.T
eq(T("Glowey's Addons", "Glowey's Plugins"), "Плагины Glowey", "only the old line: the old line")
rawset(NS_TestAddon.L, "Glowey's Addons", "Аддоны Glowey")
eq(T("Glowey's Addons", "Glowey's Plugins"), "Аддоны Glowey", "the new line once there")
eq(T("Move Windows", "Move Frames"), "Move Windows", "neither: the new English")
""")
    return s


@case
def Guide_words_fall_back():
    # Guide MINOR 3's reworded options lines: the new English, the old key's line while a language
    # file has only that.
    s = State()
    s.load("Host.lua")
    s.run(r"""
NS_TestAddon.L = setmetatable({}, { __index = function(_, k) return k end })
rawset(NS_TestAddon.L, "The changes in the latest versions.", "Die Änderungen der letzten Versionen.")
""")
    s.load("Guide.lua")
    s.run(r"""
local ns = NS_TestAddon
TestAddonDB = {}
LOADED_ADDONS = { TestAddon = true }
Fire("ADDON_LOADED", "TestAddon")
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(1)
ns.Guide.Setup({ name = "Test", db = function() return TestAddonDB end, tour = "t",
	revert = { label = "Revert It", fn = function() end } })
local g = ns.Guide.HelpGroup()
local by = {}
for _, it in ipairs(g.items) do by[it.label] = it.desc end
eq(by["Retake Tour"], "From the first step.", "Retake Tour: the new English")
eq(by["What's New"], "Die Änderungen der letzten Versionen.", "What's New: only the old line, the old line")
eq(by["Revert It"], "Restores what this plugin took over.", "Revert: the new English")
""")
    return s


@case
def Guide_key_point():
    # A tour step's key point: a band under the text, its words in VALUE, its fill and edge in WARN;
    # the card grows by it; nil, "" or a function returning "" draws none.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(r"""
local ns = NS_TestAddon
TestAddonDB = {}
LOADED_ADDONS = { TestAddon = true }
Fire("ADDON_LOADED", "TestAddon")
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(1)
ns.Guide.Setup({ name = "Test", db = function() return TestAddonDB end })
ns.Guide.AddTour("t", { steps = {
	{ title = "One", text = "Body one.", key = "Click Start to begin." },
	{ title = "Two", text = "Body one.", key = function() return "" end },
	{ title = "Three", text = "Body one." },
} })
eq(ns.Guide.KeyOf({ key = "x" }), "x", "a string")
eq(ns.Guide.KeyOf({ key = function() return "y" end }), "y", "a function")
eq(ns.Guide.KeyOf({ key = "" }), nil, "an empty one: none")
eq(ns.Guide.KeyOf({ key = function() error("boom") end }), nil, "a failing one: none")
ok(ns.Guide.Run("t"), "the tour runs")
local function find(f, seen)
	seen = seen or {}
	if type(f) ~= "table" or seen[f] then return nil end
	seen[f] = true
	if rawget(f, "key") and rawget(f, "next") then return f end
	for _, k in ipairs(f.__kids or {}) do local c = find(k, seen) if c then return c end end
	return nil
end
local card = find(UIParent)
ok(card ~= nil, "the card")
if not card then return end
local band = card.key
local PAINT = {}
local function watch(t) rawset(t, "SetColorTexture", function(self, r, g, b, a) PAINT[self] = { r, g, b, a } end) end
watch(band.fill)
for i = 1, 4 do watch(band.edge[i]) end
RunTimers(1)
ok(band:IsShown(), "step 1: the band shows")
eq(band.text:GetText(), "Click Start to begin.", "its words")
local c = band.text.__color or {}
eq(c[1] == 1 and c[2] == 1 and c[3] == 1, true, "in the bright VALUE ink")
local warn = GloweyHost.impl.INK.WARN
local fill, edge = PAINT[band.fill] or {}, PAINT[band.edge[1]] or {}
eq(fill[1] == warn[1] and fill[2] == warn[2] and fill[3] == warn[3], true, "a fill in WARN")
eq(fill[4], 0.15, "at 0.15")
eq(edge[4], 0.6, "a 1 px edge in WARN at 0.6")
eq(band:GetWidth(), 320 - 28, "the card's full inner width")
eq(band:GetHeight(), 14 + 16, "its words and 8 px padding round them")
local withKey = card:GetHeight()
ns.Guide.Next()
RunTimers(1)
eq(band:IsShown(), false, "step 2: a function returning '' draws none")
eq(withKey - card:GetHeight(), 30 + 8, "the card's height counts the band and its gap")
ns.Guide.Next()
RunTimers(1)
eq(band:IsShown(), false, "step 3: no key, no band")
ns.Guide.Close()
""")
    return s


# The fake game's frames keep no mouse state (any Enable* is a no-op): kept here, as the client does.
MOUSE = r"""
do
	local mt = getmetatable(UIParent)
	local old = mt.__index
	mt.__index = function(self, k)
		if k == "EnableMouse" then return function(s, on) rawset(s, "__mouse", on and true or false) end end
		if k == "IsMouseEnabled" then return function(s) return rawget(s, "__mouse") == true end end
		return old(self, k)
	end
end
"""

TOUR_SETUP = MOUSE + r"""
local ns = NS_TestAddon
TestAddonDB = {}
LOADED_ADDONS = { TestAddon = true }
Fire("ADDON_LOADED", "TestAddon")
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(1)
ns.Guide.Setup({ name = "Test", db = function() return TestAddonDB end })
function Layer()
	local function find(f, seen)
		if type(f) ~= "table" or seen[f] then return nil end
		seen[f] = true
		if rawget(f, "dim") and rawget(f, "edges") then return f end
		for _, k in ipairs(f.__kids or {}) do local c = find(k, seen) if c then return c end end
		return nil
	end
	return find(UIParent, {})
end
"""


@case
def Guide_options_back_on_their_page():
    # MINOR 11: the options a tour closed open again on the page the player had, whatever page its
    # steps opened: in Glowey's settings window (without Daylight UI), an ordinary tour.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(r"""
local ns = NS_TestAddon
ns.DUI:RegisterPlugin("TestAddon", { title = "Test", short = "Test" })
local function Page(id) return { id = id, label = id, groups = { { label = id, items = { { type = "text", label = id } } } } } end
ns.DUI:RegisterModule("TestAddon", { plugin = "TestAddon", label = "Test", defaults = { a = 1 },
	options = { pages = { Page("one"), Page("two"), Page("three") } } })
""" + TOUR_SETUP + r"""
local function page() return GloweyHost.state.page end
eq(ns.standalone, true, "without Daylight UI")
ns.Guide.AddTour("t", { steps = {
	{ title = "Three", text = "A step in the options.", enter = function() ns.Host.OpenOptions("three") end },
} })
ns.Host.OpenOptions("two")
RunTimers(1)
eq(page(), "TestAddon.two", "the player's page")
ok(ns.Guide.Run("t"), "the tour runs")
RunTimers(1)
eq(page(), "TestAddon.three", "its step's page")
ns.Guide.Next()
RunTimers(1)
ok(GloweyOptions:IsShown(), "the options are open again")
eq(page(), "TestAddon.two", "on the player's page")
""")
    return s


@case
def Guide_tour_mouse_gap():
    # W8: between two steps (Next pressed, the next card not drawn yet: up to 0.3 s + 4 looks 0.2 s
    # apart) the full-screen layer takes no click; the next card's own through= sets it again; a
    # hidden layer keeps none.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(TOUR_SETUP + r"""
local ns = NS_TestAddon
ns.Guide.AddTour("t", { steps = {
	{ title = "One", text = "Blocks behind the card." },
	{ title = "Two", text = "Opens something.", enter = function() end },
	{ title = "Three", text = "Lets clicks through.", through = true },
} })
ok(ns.Guide.Run("t"), "the tour runs")
local layer = Layer()
ok(layer ~= nil, "the layer")
if not layer then return end
eq(layer:IsMouseEnabled(), false, "the start, no card yet: no click-block")
RunTimers(1)
eq(layer:IsMouseEnabled(), true, "step 1's card: blocks behind it")
ns.Guide.Next()
eq(layer:IsMouseEnabled(), false, "Next pressed, step 2 not drawn yet: no click-block")
RunTimers(0.2)
eq(layer:IsMouseEnabled(), false, "still waiting on what step 2 opened: no click-block")
RunTimers(1)
eq(layer:IsMouseEnabled(), true, "step 2's card: blocks")
ns.Guide.Back()
eq(layer:IsMouseEnabled(), false, "Back: no click-block until step 1's card")
RunTimers(1)
ns.Guide.Next()
RunTimers(1)
ns.Guide.Next()
RunTimers(1)
eq(layer:IsMouseEnabled(), false, "step 3 lets clicks through")
ns.Guide.Back()
RunTimers(1)
eq(layer:IsMouseEnabled(), true, "step 2 again: blocks")
ns.Guide.Skip()
eq(layer:IsShown(), false, "skipped: the layer hidden")
eq(layer:IsMouseEnabled(), false, "and keeps no click-block")
""")
    return s


@case
def Guide_tour_watch_bursts():
    # Audit OPT-A-4 / COUNTER-OPT-1 (Guide MINOR 8): no OnUpdate watcher every 0.2 s while a tour
    # shows. A step's done() is looked at in bursts of one-shot timers (as its card is drawn, after a
    # mouse button, a key on the card or the player's cast) that end on their own; an OnUpdate only
    # while a mouse button is held (a drag); the events heard only while the tour's layer shows.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(TOUR_SETUP + r"""
local ns = NS_TestAddon
local DONE = false
ns.Guide.AddTour("t", { steps = {
	{ title = "One", text = "Drag the thing.", through = true, done = function() return DONE end },
	{ title = "Two", text = "Last." },
} })
local before = Registered("GLOBAL_MOUSE_UP")
ok(ns.Guide.Run("t"), "the tour runs")
local layer = Layer()
ok(layer ~= nil, "the layer")
if not layer then return end
eq(layer:GetScript("OnUpdate"), nil, "no OnUpdate on the tour's layer")
RunTimers(1)
local CALLS = 0
local after = C_Timer.After
C_Timer.After = function(d, fn) CALLS = CALLS + 1 return after(d, fn) end
RunTimers(5)
eq(CALLS, 0, "the card's burst ended: nothing scheduled with nothing happening")
RunTimers(30)
eq(CALLS, 0, "still nothing")
-- A key held down (repeats): one burst, not one per repeat.
local card
for _, k in ipairs(rawget(layer, "__kids") or {}) do if rawget(k, "count") then card = k end end
local key = card and card:GetScript("OnKeyDown")
ok(key ~= nil, "the card hears keys")
if key then for _ = 1, 5 do key(card, "W") end end
eq(CALLS, 10, "a held key: one burst of ten looks")
RunTimers(5)
-- A drag: an OnUpdate only while the button is held.
IsMouseButtonDown = function() return true end
Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
local drag = layer:GetScript("OnUpdate")
ok(drag ~= nil, "button held: the layer looks while it's down")
if drag then
	drag(layer, 0.25)
	ok(layer:GetScript("OnUpdate") ~= nil, "still held: still looking")
	IsMouseButtonDown = function() return false end
	drag(layer, 0.25)
	eq(layer:GetScript("OnUpdate"), nil, "let go (outside the game, no mouse-up): the OnUpdate is taken off")
end
IsMouseButtonDown = function() return true end
Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
Fire("GLOBAL_MOUSE_UP", "LeftButton")
eq(layer:GetScript("OnUpdate"), nil, "mouse up: the OnUpdate is taken off")
IsMouseButtonDown = nil
RunTimers(5)
local c1 = CALLS
RunTimers(30)
eq(CALLS, c1, "after the mouse: the burst ends")
Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
ns.Guide.Close()
eq(ns.Guide.Running(), false, "the tour ended")
eq(layer:GetScript("OnUpdate"), nil, "hidden: no OnUpdate left")
eq(Registered("GLOBAL_MOUSE_UP"), before, "the layer hears no mouse once hidden")
eq(Registered("UNIT_SPELLCAST_CHANNEL_START"), 0, "nor casts")
""")
    return s


@case
def Guide_tour_done_after_event():
    # Guide MINOR 8: a done() that comes true is seen after a mouse button, a key on the card or a
    # cast (Fishing's cast step: UNIT_SPELLCAST_CHANNEL_START), not before it.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(TOUR_SETUP + r"""
local ns = NS_TestAddon
local DONE = 0
ns.Guide.AddTour("t", { steps = {
	{ title = "One", text = "Click.", through = true, done = function() return DONE >= 1 end },
	{ title = "Two", text = "Cast.", through = true, done = function() return DONE >= 2 end },
	{ title = "Three", text = "Key.", through = true, done = function() return DONE >= 3 end },
	{ title = "Four", text = "Last." },
} })
ok(ns.Guide.Run("t"), "the tour runs")
RunTimers(5)
local function Count()
	local c = Layer() and rawget(Layer(), "__kids")
	for _, k in ipairs(c or {}) do
		if rawget(k, "count") then return k.count:GetText() end
	end
end
eq(Count(), "1 / 4", "step 1")
DONE = 1
RunTimers(10)
eq(Count(), "1 / 4", "done() true but nothing happened since the burst: not looked at yet")
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(3)
eq(Count(), "2 / 4", "a click: done() seen, on to step 2")
DONE = 2
RunTimers(10)
Fire("UNIT_SPELLCAST_CHANNEL_START", "player")
RunTimers(3)
eq(Count(), "3 / 4", "a channel started: on to step 3")
DONE = 3
RunTimers(10)
local card
for _, k in ipairs(rawget(Layer(), "__kids") or {}) do if rawget(k, "count") then card = k end end
local key = card and card:GetScript("OnKeyDown")
ok(key ~= nil, "the card hears keys")
if key then key(card, "F") end
RunTimers(3)
eq(Count(), "4 / 4", "a key on the card: on to step 4")
ns.Guide.Close()
""")
    return s


@case
def Guide_tour_look_error_ends():
    # W8: a look at a step's target that errors ends the tour: the layer (full screen, dimmed) and
    # the busy flag never stay up.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(TOUR_SETUP + r"""
local ns = NS_TestAddon
local bad = setmetatable({}, { __index = function(_, k) if k == "IsVisible" then return function() error("broken frame") end end end })
ns.Guide.AddTour("t", { steps = {
	{ title = "One", text = "Fine." },
	{ title = "Two", text = "Its target breaks.", target = function() return { bad } end },
} })
ok(ns.Guide.Run("t"), "the tour runs")
RunTimers(1)
local layer = Layer()
ns.Guide.Next()
RunTimers(2)
eq(ns.Guide.Running(), false, "the tour ended")
eq(layer and layer:IsShown(), false, "the layer hidden")
eq(layer and layer:IsMouseEnabled(), false, "no click-block left")
local busy = 0 for _, v in pairs(DaylightGuides or {}) do if v then busy = busy + 1 end end
eq(busy, 0, "the busy flag cleared")
local hit = 0 for i = 1, #ERRORS do if tostring(ERRORS[i]):find("broken frame", 1, true) then hit = hit + 1 end end
ok(hit >= 1, "the error reported")
ERRORS = {}
""")
    return s


@case
def Guide_note_reload():
    # O3: Guide.Note's main.reload: the mouse's click and a controller's A both reach Handover's
    # secure "/reload" key (the game refuses addon code's ReloadUI: BLOCKED); the button's own
    # click runs main's fn and main.typed(); a note without it is as before.
    s = State()
    s.load("Handover.lua")
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(TOUR_SETUP + r"""
local ns = NS_TestAddon
local fight = false
InCombatLockdown = function() return fight end
function Note()
	local function find(f, seen)
		if type(f) ~= "table" or seen[f] then return nil end
		seen[f] = true
		if rawget(f, "main") and rawget(f, "other") and rawget(f, "body") then return f end
		for _, k in ipairs(f.__kids or {}) do local c = find(k, seen) if c then return c end end
		return nil
	end
	return find(UIParent, {})
end
local function entryA(note)
	for _, e in ipairs(note.padKeys or {}) do if e.key == "A" then return e end end
	return nil
end
local ran, typed, other = 0, 0, 0
local up = ns.Guide.Note("Reload Interface", "Some changes finish after a reload.",
	{ "Reload", function() ran = ran + 1 end, reload = true, typed = function() typed = typed + 1 end },
	{ "Not Now", function() other = other + 1 end })
eq(up, true, "the note shows")
local note = Note()
ok(note ~= nil and note:IsShown(), "the note on screen")
if not note then return end
eq(note.main.text:GetText(), "Reload", "its main button")
-- A controller: A on the main button clicks the secure key.
local a = entryA(note)
ok(a ~= nil, "an A entry")
eq(a and a.when(note.main), true, "A acts on the main button")
eq(a and a.when(note.other), false, "not on Not Now")
local attrs = a and a.secure(note.main)
ok(type(attrs) == "table" and attrs.type == "click" and attrs.clickbutton == GloweyReloadKey, "A: a click on the reload key")
if type(attrs) == "table" then
	local twin = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	for k, v in pairs(attrs) do twin:SetAttribute(k, v) end
	twin:Click("LeftButton")
end
eq(RELOADS, 1, "the controller's A reloads")
eq(ran, 1, "main's fn ran first, in that click")
eq(#BLOCKED, 0, "never the blocked-action error")
-- The mouse: the key lies over the button.
rawset(note.main, "IsMouseOver", function() return true end)
local enter = note.main:GetScript("OnEnter")
if enter then enter(note.main) end
eq(NS_TestAddon.Handover.ReloadOver(note.main), true, "the mouse on Reload: the key over it")
-- The button's own click (a keyboard; the key not there): fn, then typed.
note.main:GetScript("OnClick")(note.main)
eq(ran, 2, "own click: main's fn")
eq(typed, 1, "own click: the plugin's own /reload line")
eq(note:IsShown(), false, "the note closed")
-- In a fight: A is plain Select.
ns.Guide.Note("Reload Interface", "Body.", { "Reload", function() end, reload = true }, { "Not Now", function() end })
fight = true
eq(a.secure(note.main), nil, "a fight: no secure key")
fight = false
note:Hide()
-- A note without reload: as before.
local plain = 0
ns.Guide.Note("Question", "Body.", { "Okay", function() plain = plain + 1 end }, nil)
eq(note.reloadMain, false, "no reload")
eq(a.when(note.main), false, "A is plain Select")
if enter then enter(note.main) end
eq(NS_TestAddon.Handover.ReloadOver(note.main), false, "no key over it")
note.main:GetScript("OnClick")(note.main)
eq(plain, 1, "its fn ran")
eq(RELOADS, 1, "no reload")
eq(typed, 1, "no /reload line")
""")
    return s


@case
def Guide_note_reload_fn_false_closes():
    # T1-O3: main's fn says false (no reload, Recipes' Retire TurnOff without a profile): the key
    # took the click from the button, so the button's own OnClick (which hides the note) never
    # runs. The note must close as on the button's own click, and a second click can't run fn again.
    s = State()
    s.load("Handover.lua")
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(TOUR_SETUP + r"""
local ns = NS_TestAddon
function Note()
	local function find(f, seen)
		if type(f) ~= "table" or seen[f] then return nil end
		seen[f] = true
		if rawget(f, "main") and rawget(f, "other") and rawget(f, "body") then return f end
		for _, k in ipairs(f.__kids or {}) do local c = find(k, seen) if c then return c end end
		return nil
	end
	return find(UIParent, {})
end
local ran, typed = 0, 0
local say = true
-- The mouse.
eq(ns.Guide.Note("Reload Interface", "Body.", { "Reload", function() ran = ran + 1 if not say then return false end end,
	reload = true, typed = function() typed = typed + 1 end }, { "Not Now", function() end }), true, "the note shows")
say = false
local note = Note()
if not note then ok(false, "no note") return end
rawset(note.main, "IsMouseOver", function() return true end)
local enter = note.main:GetScript("OnEnter")
if enter then enter(note.main) end
eq(ns.Handover.ReloadOver(note.main), true, "the key over Reload")
GloweyReloadKey:Click("LeftButton")
eq(ran, 1, "mouse: fn ran")
eq(RELOADS, 0, "mouse: fn said false, no reload")
eq(note:IsShown(), false, "mouse: the note closed")
eq(ns.Handover.ReloadOver(note.main), false, "mouse: the key put away")
eq(typed, 0, "mouse: no /reload line")
-- A controller's A on the same note.
ns.Guide.Note("Reload Interface", "Body.", { "Reload", function() ran = ran + 1 return false end, reload = true },
	{ "Not Now", function() end })
eq(note:IsShown(), true, "shown again")
local a
for _, e in ipairs(note.padKeys or {}) do if e.key == "A" then a = e end end
local attrs = a and a.secure(note.main)
ok(type(attrs) == "table", "A: secure attributes")
if type(attrs) == "table" then
	local twin = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	for k, v in pairs(attrs) do twin:SetAttribute(k, v) end
	twin:Click("LeftButton")
end
eq(ran, 2, "A: fn ran")
eq(RELOADS, 0, "A: no reload")
eq(note:IsShown(), false, "A: the note closed")
-- fn says yes: reloads (the note's state then doesn't matter: the interface goes).
ns.Guide.Note("Reload Interface", "Body.", { "Reload", function() ran = ran + 1 end, reload = true }, nil)
if enter then enter(note.main) end
GloweyReloadKey:Click("LeftButton")
eq(RELOADS, 1, "fn not false: reloads")
eq(#BLOCKED, 0, "never the blocked-action error")
""")
    return s


NEWS_SETUP = r"""
local ns = NS_TestAddon
LOG = {}
local function log(s) LOG[#LOG + 1] = s end
function FindFrame(test, f, seen)
	f = f or UIParent
	seen = seen or {}
	if type(f) ~= "table" or seen[f] then return nil end
	seen[f] = true
	if test(f) then return f end
	for _, k in ipairs(f.__kids or {}) do local c = FindFrame(test, k, seen) if c then return c end end
	return nil
end
function Note() return FindFrame(function(f) return rawget(f, "main") and rawget(f, "other") and rawget(f, "body") end) end
function Card() return FindFrame(function(f) return rawget(f, "key") and rawget(f, "next") and rawget(f, "count") end) end
function Click(b) b:GetScript("OnClick")(b) end
function Texts()
	local out = {}
	FindFrame(function(f)
		for _, r in ipairs(f.__regions or {}) do
			if r.GetText and r:IsVisible() and type(r:GetText()) == "string" then out[#out + 1] = r:GetText() end
		end
		return false
	end)
	return table.concat(out, "\n")
end
LIT = CreateFrame("Frame", "LitFrame", UIParent)
LIT:SetSize(100, 40)
LIT:SetPoint("CENTER")
LIT:Show()
WHEN_OK = true
NEWS = {
	{ version = "2.0.0", lines = { "Thing one." }, tour = {
		{ title = "Lit", text = "On the frame.", key = "Look here.",
		  target = function() return LIT end,
		  open = function() log("open1") end, close = function(n) log("close1:" .. tostring(n and n.title)) end },
		{ title = "Never", text = "When says no.", when = function() return false end, target = function() return LIT end },
		{ title = "Gone", text = "No target.", target = function() return nil end,
		  open = function() log("open3") end, close = function() log("close3") end },
		{ title = "Broken", text = "Open fails.", target = function() return LIT end,
		  open = function() error("boom") end, close = function() log("close4") end },
		{ title = "Last", text = "A card.", when = function() return WHEN_OK end },
	} },
	{ version = "1.0.0", lines = { "Old thing." } },
}
TestAddonDB = { guide = { welcomed = true, newsSeen = "1.0.0", tours = {} } }
LOADED_ADDONS = { TestAddon = true }
ns.Guide.Setup({ name = "Test", db = function() return TestAddonDB end, tour = "main", news = NEWS })
ns.Guide.AddTour("main", { steps = { { title = "M", text = "Main." } } })
Fire("ADDON_LOADED", "TestAddon")
"""


def news_state():
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP)
    return s


@case
def Guide_news_tour_offered():
    # After an update the note offers Start Tour (main) and Okay; newsSeen is set once, as it shows;
    # the tour walks the new steps: when() false left out, a missing target or a failing open() left
    # out silently, the count follows; done, the busy flag is cleared.
    s = news_state()
    s.run(r"""
local ns = NS_TestAddon
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
local note = Note()
ok(note and note:IsShown(), "the What's New note shows after the update")
if not note then return end
eq(note.main.text:GetText(), "Start Tour", "its main button: Start Tour")
eq(note.other.text:GetText(), "Okay", "its other: Okay")
ok(note.other:IsShown(), "both shown")
eq(TestAddonDB.guide.newsSeen, "2.0.0", "newsSeen set to the newest as it shows")
ok(Texts():find("Thing one.", 1, true), "the new line is listed")
eq(DaylightGuides.TestAddon, true, "busy while the note is up")
Click(note.main)
eq(note:IsShown(), false, "the note goes")
ok(ns.Guide.Running(), "the tour runs")
RunTimers(1)
local card = Card()
ok(card and card:IsShown(), "its card")
if not card then return end
eq(card.title:GetText(), "Lit", "step 1: the lit frame")
eq(card.count:GetText(), "1 / 4", "the when() = false step is not counted")
ok(card.key:IsShown(), "the key band")
eq(LOG[1], "open1", "open() ran once")
ns.Guide.Next()
RunTimers(3)
eq(card.title:GetText(), "Last", "the missing target and the failing open() steps left out")
eq(card.count:GetText(), "2 / 2", "the count follows")
eq(card.next.text:GetText(), "Done", "the last card: Done")
local log = table.concat(LOG, ",")
ok(log:find("close1:Gone", 1, true), "close() told the next step (" .. log .. ")")
ok(log:find("open3", 1, true) and log:find("close3", 1, true), "a left-out step's close() runs after its open()")
ok(log:find("close4", 1, true), "and the failing open()'s close() too")
ns.Guide.Back()
RunTimers(3)
eq(card.title:GetText(), "Lit", "Back: to the first step")
ns.Guide.Next()
RunTimers(3)
ns.Guide.Next()
RunTimers(1)
eq(ns.Guide.Running(), false, "Done ends it")
eq(TestAddonDB.guide.tours.whatsnew, true, "taken")
eq(DaylightGuides.TestAddon, nil, "the busy flag cleared")
-- Another login: no note again (newsSeen set once).
TestAddonDB.guide.newsSeen = "2.0.0"
Fire("PLAYER_LOGIN")
RunTimers(6)
eq(Note():IsShown(), false, "no second note for the same version")
""")
    return s


@case
def Guide_news_renamed_version():
    # The last read version is gone from the list (a pre-release build called 6.0.0, released as
    # 5.1.0; owner's What's New listed every release back to 2.2.0, 2026-12-08): nothing older than
    # it is listed; a version newer than it still is; the Help card's list shows the newest 3.
    s = news_state()
    s.run(r"""
local ns = NS_TestAddon
for i = #NEWS, 1, -1 do NEWS[i] = nil end
for _, v in ipairs({ "5.1.0", "5.0.0", "3.2.0", "3.1.0", "3.0.2", "3.0.0", "2.5.0" }) do
	NEWS[#NEWS + 1] = { version = v, lines = { "Line of " .. v .. "." } }
end
TestAddonDB.guide.newsSeen = "6.0.0"
ns.Guide.News(false)
ok(not (Note() and Note():IsShown()), "seen 6.0.0, newest 5.1.0: no note at all")
eq(TestAddonDB.guide.newsSeen, "5.1.0", "newsSeen moves to the newest, so it isn't asked again")
TestAddonDB.guide.newsSeen = "3.1.5"
ns.Guide.News(false)
local t = Texts()
ok(Note() and Note():IsShown(), "seen 3.1.5 (not in the list): a note")
ok(t:find("Line of 5.1.0.", 1, true) and t:find("Line of 3.2.0.", 1, true), "the versions newer than it")
ok(not t:find("Line of 3.1.0.", 1, true) and not t:find("Line of 2.5.0.", 1, true), "nothing older than it")
Click(Note().other)
ns.Guide.News(true)
t = Texts()
ok(t:find("Line of 3.2.0.", 1, true) and not t:find("Line of 3.1.0.", 1, true), "What's New on the Help card: the newest 3 only")
""")
    return s


@case
def Guide_news_tour_only_with_steps():
    # Okay and Retake Tour as before when no listed version has a tour (or none of its steps can run).
    s = news_state()
    s.run(r"""
local ns = NS_TestAddon
WHEN_OK = false
NEWS[1].tour = { { title = "Never", text = "x", when = function() return false end } }
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
local note = Note()
ok(note and note:IsShown(), "the note shows")
if not note then return end
eq(note.main.text:GetText(), "Okay", "no step can run: Okay is the main button")
eq(note.other.text:GetText(), "Retake Tour", "and Retake Tour, as before")
Click(note.main)
eq(ns.Guide.Running(), false, "no tour")
NEWS[1].tour = nil
ns.Guide.News(true)
eq(Note().main.text:GetText(), "Okay", "an entry without a tour: Okay")
Click(Note().main)
-- The options' What's New row offers the tour of the latest versions too.
NEWS[1].tour = { { title = "Card", text = "A card." } }
local row
for _, it in ipairs(ns.Guide.HelpGroup().items) do if it.label == "What's New" then row = it end end
row.func()
eq(Note().main.text:GetText(), "Start Tour", "the What's New row offers Start Tour")
Click(Note().main)
RunTimers(1)
eq(ns.Guide.Running(), true, "and runs it")
eq(Card().title:GetText(), "Card", "a step without a target: a card, never left out")
ns.Guide.Close()
-- FindText: the frame holding a visible text, color codes aside; nil for a hidden one.
local row = CreateFrame("Frame", nil, LIT)
row:Show()
local fs = row:CreateFontString(nil, "OVERLAY")
fs:SetText("|cffffcc00My Label|r")
eq(ns.Guide.FindText(UIParent, "My Label"), row, "FindText finds the row")
row:Hide()
eq(ns.Guide.FindText(UIParent, "My Label"), nil, "not a hidden one")
eq(ns.Guide.OptionRow("someKey", "My Label"), nil, "OptionRow: nil with no options window")
""")
    return s


@case
def Guide_news_tour_esc_and_fight():
    # Escape skips (the toast names What's New); a fight ends it at once, close() runs.
    s = news_state()
    s.run(r"""
local ns = NS_TestAddon
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
Click(Note().main)
RunTimers(1)
local card = Card()
ok(ns.Guide.Running(), "running")
card:GetScript("OnKeyDown")(card, "ESCAPE")
eq(ns.Guide.Running(), false, "Escape skips it")
ok(Texts():find("What's New", 1, true) and Texts():find("Tour skipped", 1, true), "the toast names What's New")
ok(table.concat(LOG, ","):find("close1", 1, true), "close() ran")
LOG = {}
ns.Guide.News(true)
Click(Note().main)
RunTimers(1)
ok(ns.Guide.Running(), "running again")
Fire("PLAYER_REGEN_DISABLED")
eq(ns.Guide.Running(), false, "a fight ends it")
ok(table.concat(LOG, ","):find("close1", 1, true), "close() ran in the fight")
eq(DaylightGuides.TestAddon, nil, "not busy after")
""")
    return s


@case
def Guide_news_tour_no_stacking():
    # Another plugin's guide up: the note waits; its Start Tour refused while one is up.
    s = news_state()
    s.run(r"""
local ns = NS_TestAddon
DaylightGuides.Other = true
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(12)
ok(not (Note() and Note():IsShown()), "the note waits while another plugin's guide is up")
eq(TestAddonDB.guide.newsSeen, "1.0.0", "newsSeen not set while waiting")
DaylightGuides.Other = nil
-- (MINOR 7: an older copy's guide tells nobody; the player's click that closed it is the moment.)
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(0.1)
ok(Note() and Note():IsShown(), "then shows")
DaylightGuides.Other = true
Click(Note().main)
eq(ns.Guide.Running(), false, "Start Tour refused while another guide is up")
-- (MINOR 10: said, and kept: the tour starts as that guide closes.)
RunTimers(5)
eq(ns.Guide.Running(), false, "still held while it is up")
DaylightGuides.Other = nil
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(0.1)
ok(ns.Guide.Running(), "the other guide closed: the tour starts")
""")
    return s


# What the guide says on the chat frame (this state's own, from wow.lua), and a fight switched by FIGHT.
# A print is kept apart in PRINTED: it never counts as said.
SAID_SETUP = FIGHT_SETUP + r"""
SAID, PRINTED = {}, {}
DEFAULT_CHAT_FRAME.AddMessage = function(self, text)
	SAID[#SAID + 1] = self == DEFAULT_CHAT_FRAME and tostring(text) or "(AddMessage without its frame)"
end
print = function(...) PRINTED[#PRINTED + 1] = tostring((...)) end
"""


def _start_tour_held(setup, hold, line, free, button="main"):
    """The What's New note's button pressed while something holds the tour: said why, started once, as that goes."""
    s = State()
    s.run(SAID_SETUP)
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + setup + r"""
local ns = NS_TestAddon
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
local note = Note()
ok(note and note:IsShown(), "(the note is up)")
if not note then return end
""" + hold + r"""
Click(note.%s)
eq(ns.Guide.Running(), false, "pressed: held")
eq(table.concat(SAID, " | "), "Test: %s", "the chat says why, once")
RunTimers(5)
eq(ns.Guide.Running(), false, "still held")
""" % (button, line) + free + r"""
RunTimers(0.1)
ok(ns.Guide.Running(), "it starts by itself")
if not ns.Guide.Running() then return end
ns.Guide.Skip()
Fire("PLAYER_REGEN_ENABLED")
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(5)
eq(ns.Guide.Running(), false, "once only")
""")
    return s


@case
def Guide_start_tour_waits_for_another_guide():
    return _start_tour_held("", "DaylightGuides.Other = true", "The tour starts when this guide closes.",
                            'DaylightGuides.Other = nil\nFire("GLOBAL_MOUSE_UP", "LeftButton")')


@case
def Guide_start_tour_waits_out_a_fight():
    return _start_tour_held("", "FIGHT = true", "The tour waits until the fight is over.",
                            'FIGHT = false\nFire("PLAYER_REGEN_ENABLED")')


@case
def Guide_retake_tour_waits_out_a_fight():
    # The note without a tour of its own: its Retake Tour said "waits" in a fight, and never ran.
    return _start_tour_held("NEWS[1].tour = nil\n", "FIGHT = true", "The tour waits until the fight is over.",
                            'FIGHT = false\nFire("PLAYER_REGEN_ENABLED")', "other")


# The options' Help card: its Retake Tour pressed.
RETAKE = r"""
function Retake()
	for _, it in ipairs(NS_TestAddon.Guide.HelpGroup().items) do
		if it.label == "Retake Tour" then it.func() return end
	end
	ok(false, "(the Help card has Retake Tour)")
end
function NoteUp() local n = Note() return n ~= nil and n:IsShown() end
"""


def _login_in_a_fight(wait, rest):
    """A login in a fight with What's New due, and Retake Tour pressed `wait` s after it, still in the fight."""
    s = State()
    s.run(SAID_SETUP)
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + RETAKE + r"""
local ns = NS_TestAddon
FIGHT = true
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(%d)
Retake()
RunTimers(6)
eq(NoteUp(), false, "in the fight: no note")
eq(ns.Guide.Running(), false, "in the fight: no tour")
eq(table.concat(SAID, " | "), "Test: The tour waits until the fight is over.", "the chat says why, once")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0.1)
""" % wait + rest)
    return s


@case
def Guide_retake_tour_after_the_login_note():
    # What's New waits first, the tour second: both are asked at the fight's end, and the tour ran over the note.
    return _login_in_a_fight(5, r"""
eq(NoteUp(), true, "the fight's end: What's New")
eq(ns.Guide.Running(), false, "no tour over it")
RunTimers(30)
eq(NoteUp(), true, "the note stays")
eq(ns.Guide.Running(), false, "still no tour over it")
if not NoteUp() or ns.Guide.Running() then return end
Click(Note().other)
RunTimers(1)
eq(NoteUp(), false, "the note closed")
eq(ns.Guide.Running(), true, "then the tour, by itself")
if not ns.Guide.Running() then return end
eq(Card().title:GetText(), "M", "the plugin's own")
""")


@case
def Guide_retake_tour_and_login_note_never_together():
    # Pressed before the login's note is due (4 s): the tour waits first. Whichever comes first, the other waits for it.
    return _login_in_a_fight(1, r"""
RunTimers(5)
ok(NoteUp() or ns.Guide.Running(), "the fight's end: one of them")
ok(not (NoteUp() and ns.Guide.Running()), "never both at once")
if NoteUp() == ns.Guide.Running() then return end
local note = NoteUp()
if note then Click(Note().other) else ns.Guide.Skip() end
RunTimers(5)
eq(NoteUp(), not note, "that one closed: the note, if it was the tour")
eq(ns.Guide.Running(), note, "or the tour, if it was the note")
""")


def _retake_held(hold, free):
    """Retake Tour on the Help card behind something else: one chat line, no tour yet, then the tour, once."""
    s = State()
    s.run(SAID_SETUP + r"""
INSTALLER = CreateFrame("Frame", "DaylightUIInstaller", UIParent)
INSTALLER:Hide()
""")
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + RETAKE + r"""
local ns = NS_TestAddon
TestAddonDB.guide.newsSeen = "2.0.0"
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
eq(NoteUp(), false, "(no note of its own)")
SAID = {}
""" + hold + r"""
Retake()
eq(ns.Guide.Running(), false, "pressed: held")
RunTimers(5)
eq(ns.Guide.Running(), false, "still held")
eq(table.concat(SAID, " | "), "Test: The tour starts when this guide closes.", "one chat line")
if ns.Guide.Running() then return end
""" + free + r"""
RunTimers(1)
eq(ns.Guide.Running(), true, "that over: the tour, by itself")
eq(#SAID, 1, "nothing more in the chat")
if not ns.Guide.Running() then return end
eq(Card().title:GetText(), "M", "the plugin's own")
ns.Guide.Skip()
Fire("PLAYER_REGEN_ENABLED")
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(5)
eq(ns.Guide.Running(), false, "once only")
""")
    return s


@case
def Guide_retake_tour_waits_for_another_guide():
    return _retake_held("DaylightGuides.Other = true",
                        'DaylightGuides.Other = nil\nFire("GLOBAL_MOUSE_UP", "LeftButton")')


@case
def Guide_retake_tour_waits_for_daylight_setup():
    return _retake_held("INSTALLER:Show()", "INSTALLER:Hide()")


@case
def Guide_retake_tour_without_a_chat_frame():
    # No chat frame, one without AddMessage, one whose AddMessage raises: no error, no print, and the tour still comes.
    s = State()
    s.run(SAID_SETUP)
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + RETAKE + r"""
local ns = NS_TestAddon
TestAddonDB.guide.newsSeen = "2.0.0"
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
local function Try(what, frame)
	DEFAULT_CHAT_FRAME = frame
	for _, held in ipairs({ "a fight", "another guide" }) do
		local tag = what .. ", " .. held .. ": "
		if held == "a fight" then FIGHT = true else DaylightGuides.Other = true end
		local fine, err = pcall(Retake)
		ok(fine, tag .. "raised " .. tostring(err))
		RunTimers(5)
		eq(ns.Guide.Running(), false, tag .. "held")
		FIGHT = false
		DaylightGuides.Other = nil
		Fire("PLAYER_REGEN_ENABLED")
		Fire("GLOBAL_MOUSE_UP", "LeftButton")
		RunTimers(1)
		eq(ns.Guide.Running(), true, tag .. "then the tour")
		if ns.Guide.Running() then ns.Guide.Skip() end
		RunTimers(5)
	end
end
Try("no chat frame", nil)
Try("no AddMessage", {})
Try("a raising AddMessage", { AddMessage = function() error("boom") end })
eq(#PRINTED, 0, "nothing printed instead")
""")
    return s


@case
def Guide_greet_waits_on_daylight_question():
    # Daylight UI's own question box (DaylightUIAsk) at login: no note over it; hidden, the note comes.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(r"""
ASK = CreateFrame("Frame", "DaylightUIAsk", UIParent)
ASK:Show()
""" + NEWS_SETUP + r"""
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(30)
ok(not (Note() and Note():IsShown()), "30 s with the question up: no note")
eq(TestAddonDB.guide.newsSeen, "1.0.0", "newsSeen not set")
ASK:Hide()
local hide = ASK:GetScript("OnHide")
if hide then hide(ASK) end
RunTimers(0.1)
ok(Note() and Note():IsShown(), "the question gone: the note")
""")
    return s


# Guide MINOR 7: no polling. Each wait is asked once, then again only at a moment what held it can
# have gone; nothing re-asks on a timer; nothing listens once nothing waits.
COUNT_TIMERS = r"""
TIMERS = 0
local after = C_Timer.After
C_Timer.After = function(...) TIMERS = TIMERS + 1 return after(...) end
"""


@case
def Guide_offer_waits_without_polling():
    # A first-time tour offered while the What's New note is up: no timer while held (the old code
    # asked every 2 s), and it starts a frame after the note goes (not at the next 2 s retry).
    s = State()
    s.run(FIGHT_SETUP)
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + r"""
local ns = NS_TestAddon
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
ok(Note() and Note():IsShown(), "the What's New note is up")
local base = Registered("PLAYER_REGEN_ENABLED")
""" + COUNT_TIMERS + r"""
ns.Guide.Offer("main")
RunTimers(30)
eq(ns.Guide.Running(), false, "held while the note is up")
ok(TIMERS <= 1, "asked once, then no timer while held (timers: " .. TIMERS .. ")")
eq(Registered("GLOBAL_MOUSE_UP"), 0, "no click watch: only this plugin's own guide holds it")
Click(Note().other)
RunTimers(0.1)
ok(ns.Guide.Running(), "the tour starts a frame after the note goes")
ns.Guide.Skip()
RunTimers(5)
eq(Registered("PLAYER_REGEN_ENABLED"), base, "nothing listens once nothing waits")
-- A fight: the tour waits for its end, then starts at once.
TestAddonDB.guide.tours.main = nil
FIGHT = true
ns.Guide.Offer("main")
RunTimers(10)
eq(ns.Guide.Running(), false, "not in a fight")
FIGHT = false
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0.1)
ok(ns.Guide.Running(), "the fight's end: it starts")
ns.Guide.Skip()
RunTimers(5)
""")
    return s


@case
def Guide_offer_time_limit_and_older_guides():
    # Held by an older copy's guide (it tells nobody): the next mouse click is the moment, heard only
    # while such a guide holds the flag. After 60 s the offer gives up, as the old 30 x 2 s did.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + r"""
local ns = NS_TestAddon
TestAddonDB.guide.newsSeen = "2.0.0"
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
DaylightGuides.Old = true
ns.Guide.Offer("main")
RunTimers(1)
eq(Registered("GLOBAL_MOUSE_UP"), 1, "an older copy's guide holds the flag: a click is heard")
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(0.1)
eq(ns.Guide.Running(), false, "a click with the older guide still up: still held")
DaylightGuides.Old = nil
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(0.1)
ok(ns.Guide.Running(), "the click that closed it: the tour starts")
ns.Guide.Skip()
RunTimers(5)
eq(Registered("GLOBAL_MOUSE_UP"), 0, "no click watch once nothing waits")
TestAddonDB.guide.tours.main = nil
DaylightGuides.Old = true
ns.Guide.Offer("main")
RunTimers(61)
DaylightGuides.Old = nil
Fire("GLOBAL_MOUSE_UP", "LeftButton")
RunTimers(0.1)
eq(ns.Guide.Running(), false, "after 60 s it gave up")
eq(Registered("GLOBAL_MOUSE_UP"), 0, "and listens no more")
-- A fork that tells (GloweyGuide.state.heard): no click watch; its Freed() is the moment.
TestAddonDB.guide.tours.main = nil
GloweyGuide.state.heard.Fork = true
DaylightGuides.Fork = true
ns.Guide.Offer("main")
RunTimers(1)
eq(Registered("GLOBAL_MOUSE_UP"), 0, "a fork that tells: no click watch")
DaylightGuides.Fork = nil
GloweyGuide.impl.Freed()
RunTimers(0.1)
ok(ns.Guide.Running(), "the fork's Freed(): the tour starts")
ns.Guide.Skip()
RunTimers(5)
""")
    return s


@case
def Guide_greet_waits_on_daylight_setup():
    # The What's New note at login waits behind Daylight UI's setup guide: no timer while it is up
    # (the old code asked every 5 s), shown a frame after the window hides (its OnHide, hooked).
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(r"""
INSTALLER = CreateFrame("Frame", "DaylightUIInstaller", UIParent)
INSTALLER:SetAlpha(1)
INSTALLER:Show()
""" + NEWS_SETUP + COUNT_TIMERS + r"""
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
local before = TIMERS
RunTimers(60)
ok(not (Note() and Note():IsShown()), "held behind Daylight UI's setup guide")
eq(TIMERS - before, 0, "no timer while held")
INSTALLER:Hide()
local hide = INSTALLER:GetScript("OnHide")
if hide then hide(INSTALLER) end
RunTimers(0.1)
ok(Note() and Note():IsShown(), "shown a frame after the setup guide hides")
eq(TestAddonDB.guide.newsSeen, "2.0.0", "newsSeen set as it shows")
""")
    return s


@case
def Guide_greet_waits_on_another_plugin():
    # Another plugin's guide (this MINOR) has its note up: ours waits, hears no clicks, and shows a
    # frame after that note goes.
    s = State()
    s.load("Host.lua", "OtherAddon")
    s.load("Guide.lua", "OtherAddon")
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + r"""
local other = NS_OtherAddon
OtherAddonDB = { guide = { welcomed = true, tours = {} } }
other.Guide.Setup({ name = "Other", db = function() return OtherAddonDB end })
Fire("ADDON_LOADED", "OtherAddon")
ok(other.Guide.Note("Question", "Body.", { "Yes", function() end }), "the other plugin's note is up")
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(30)
local function Shown(title)
	local f = FindFrame(function(f) return rawget(f, "main") and rawget(f, "title") and f:IsShown() and f.title:GetText() == title end)
	return f
end
ok(not Shown("What's New in Test"), "ours waits")
eq(Registered("GLOBAL_MOUSE_UP"), 0, "a guide of this MINOR tells: no click watch")
local q = Shown("Question")
ok(q, "the other note")
if not q then return end
Click(q.main)
RunTimers(0.1)
ok(Shown("What's New in Test"), "ours shows a frame after the other goes")
""")
    return s


@case
def Guide_welcome_without_list():
    # spec.showTakes = false: the welcome is the intro alone; left out, the list as before.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(NEWS_SETUP + r"""
local ns = NS_TestAddon
local function Body(show)
	ns.Guide.Setup({ name = "Test", db = function() return TestAddonDB end, intro = "One line.",
		takes = function() return { "A thing it takes." } end, showTakes = show })
	ns.Guide.Welcome()
	local n = Note()
	local b = n and n.body:GetText() or ""
	if n then n:Hide() end
	return b
end
eq(Body(false), "One line.", "showTakes = false: the intro alone")
local b = Body(nil)
ok(b:find("A thing it takes.", 1, true) and b:find("What It Takes Over", 1, true), "left out: the list as before (" .. b .. ")")
""")
    return s


@case
def Guide_wait_cancel():
    # impl.Wait returns the wait; impl.Cancel drops it: asked no more, and with none left nothing
    # listens (PLAYER_REGEN_ENABLED, GLOBAL_MOUSE_UP let go), also from inside a wake.
    s = State()
    s.load("Host.lua")
    s.load("Guide.lua")
    s.run(r"""
local impl = GloweyGuide.impl
local base = Registered("PLAYER_REGEN_ENABLED")
local asked = 0
DaylightGuides = { Old = true }
local w = impl.Wait(function() asked = asked + 1 return false end, 600)
eq(type(w), "table", "Wait returns the wait")
eq(type(impl.Cancel), "function", "impl.Cancel exists")
if type(w) ~= "table" or type(impl.Cancel) ~= "function" then return end
eq(Registered("PLAYER_REGEN_ENABLED"), base + 1, "a wait: the fight's end is heard")
eq(Registered("GLOBAL_MOUSE_UP"), 1, "an older guide holds the flag: a click is heard")
impl.Cancel(w)
eq(Registered("PLAYER_REGEN_ENABLED"), base, "cancelled, none left: the fight's end let go")
eq(Registered("GLOBAL_MOUSE_UP"), 0, "and the click let go")
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0.1)
eq(asked, 0, "a cancelled wait is asked no more")
impl.Cancel(w)
impl.Cancel(nil)
-- Two waits: one cancelled, the other still heard and asked.
local a, b = 0, 0
local wa = impl.Wait(function() a = a + 1 return false end, 600)
local wb = impl.Wait(function() b = b + 1 return false end, 600)
impl.Cancel(wa)
eq(Registered("PLAYER_REGEN_ENABLED"), base + 1, "one wait left: still heard")
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0.1)
eq(a, 0, "the cancelled one not asked")
eq(b, 1, "the other asked")
-- Cancelled from inside a wake (by an earlier try): not asked, not kept.
local c = 0
local wc
impl.Wait(function() impl.Cancel(wb) impl.Cancel(wc) return true end, 600)
wc = impl.Wait(function() c = c + 1 return false end, 600)
Fire("PLAYER_REGEN_ENABLED")
RunTimers(0.1)
eq(c, 0, "cancelled inside the wake: not asked")
eq(b, 2, "the other, asked before the cancel in that wake, kept no more")
eq(#GloweyGuide.state.waits, 0, "nothing kept")
eq(Registered("PLAYER_REGEN_ENABLED"), base, "nothing listens")
eq(Registered("GLOBAL_MOUSE_UP"), 0, "no click watch")
DaylightGuides = {}
""")
    return s


# A stand-in for Daylight UI's options window as its real code behaves (Options/Panel.lua: Show,
# Toggle, IsShown; Motion.lua: Vanish fades it out, the window stays shown at full alpha until the
# fade ends, and IsShown says closed from the fade's start; Show stops the fade). The fade here never
# ends, as the moment right after a step's close() in the game. "/dui" is Panel.Toggle.
DUI_PANEL = r"""
local ns = NS_TestAddon
ns.standalone = false
rawset(ns.Host, "standalone", false)
local frame = CreateFrame("Frame", "DaylightUIOptions", UIParent)
frame:Hide()
local P, current = {}, "home"
DaylightUI = { OptionsPanel = P }
function P.IsShown() return frame:IsShown() and not frame.vanishing end
function P.Show(id) current = id or current frame.vanishing = nil frame:SetAlpha(1) frame:Show() end
function P.Toggle() if P.IsShown() then frame.vanishing = true else P.Show() end end
function P.Current() return current end
SlashCmdList.DAYLIGHTUI = function() P.Toggle() end
PANEL = P
-- A step on the options (opened by the step, closed by its close() the way the steps do it: Daylight
-- UI's toggle while they show), then a plain card.
function OptTour(n)
	local steps = { { title = "Opt", text = "On the options.", target = function() return LIT end,
		open = function() ns.Guide.OpenOption("p", "k") end,
		close = function() if P.IsShown() then P.Toggle() end end } }
	for i = 2, n do steps[i] = { title = "Card" .. i, text = "A card." } end
	NEWS[1].tour = steps
end
"""


@case
def Guide_news_tour_options_restored():
    # The options end as they were before the tour, whatever its steps did: a step that closed them
    # on the last step or on a skip leaves them closed (an engine toggle on the fading window opened
    # them again); options open before the tour come back on their page.
    s = news_state()
    s.run(DUI_PANEL)
    s.run(r"""
local ns = NS_TestAddon
local P = PANEL
LOGGED_IN = true
Fire("PLAYER_LOGIN")
RunTimers(5)
Click(Note().main)
ns.Guide.Close()
RunTimers(1)
function Start()
	ns.Guide.News(true)
	Click(Note().main)
	return ns.Guide.Running()
end
-- 1. The options step last: Done.
OptTour(1)
ok(Start(), "one-step tour runs")
RunTimers(1)
ok(P.IsShown(), "its step opened the options")
eq(P.Current(), "TestAddon.p", "on the plugin's page")
ns.Guide.Next()
RunTimers(1)
eq(ns.Guide.Running(), false, "done")
eq(P.IsShown(), false, "last step closed the options: they stay closed")
-- 2. Skipped on the options step.
OptTour(3)
ok(Start(), "three-step tour runs")
RunTimers(1)
ok(P.IsShown(), "the options open on step 1")
ns.Guide.Skip()
RunTimers(1)
eq(P.IsShown(), false, "skipped on the options step: closed, as before the tour")
-- 3. A step that left them open (its close() does nothing): closed at the end.
OptTour(1)
NEWS[1].tour[1].close = nil
ok(Start(), "runs again")
RunTimers(1)
ns.Guide.Next()
RunTimers(1)
eq(P.IsShown(), false, "left open by a step: closed at the end")
-- 4. Open before the tour, on another page: hidden while it runs, back on that page after (Done and
-- Skip both).
for _, how in ipairs({ "Next", "Skip" }) do
	OptTour(how == "Next" and 1 or 2)
	P.Show("Other.page")
	ok(Start(), how .. ": runs over open options")
	RunTimers(1)
	ok(P.IsShown(), how .. ": the step's page shows")
	ns.Guide[how]()
	RunTimers(1)
	ok(P.IsShown(), how .. ": the options open again after the tour")
	eq(P.Current(), "Other.page", how .. ": on the page they were on")
	P.Toggle()
	P.Show() P.Toggle()
	ok(not P.IsShown(), how .. ": test reset")
end
-- 5. Guide.CloseOptions on a window already fading out: left to go, never opened again.
P.Show("x")
P.Toggle()
ns.Guide.CloseOptions()
eq(P.IsShown(), false, "CloseOptions on a fading window: still closed")
""")
    return s



# ---------------------------------------------------------------------------------------------
# Notices: the one Mastercraft notice for the whole suite
# ---------------------------------------------------------------------------------------------
NOTICE_SETUP = r"""
POPUPS = 0
LINES = 0
StaticPopup_Show = function(which) if which == "GLOWEY_MASTERCRAFT_NOTICE" then POPUPS = POPUPS + 1 end return nil end
DEFAULT_CHAT_FRAME.AddMessage = function(_, msg) if tostring(msg):find("Mastercraft", 1, true) then LINES = LINES + 1 end end
"""


def notices(plugins, mastercraft=True, srcs=None, after=""):
    s = State()
    s.run(NOTICE_SETUP)
    for i, p in enumerate(plugins):
        s.load("Notices.lua", p, srcs[i] if srcs else None)
    s.run("LOADED_ADDONS = { %s }" % ("Mastercraft = true" if mastercraft else ""))
    s.run(after or r"""
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers(60)
""")
    return s


@case
def Notices_one_for_several():
    s = notices(["PluginA", "PluginB", "PluginC", "PluginD"])
    s.run(r"""
eq(POPUPS, 1, "one popup for every plugin")
eq(LINES, 1, "one chat line")
eq(Registered("PLAYER_ENTERING_WORLD"), 0, "the event let go")
eq(StaticPopupDialogs.GLOWEY_MASTERCRAFT_NOTICE.text, "Mastercraft will not be supported.", "the text (owner, 2026-12-17)")
eq(StaticPopupDialogs.GLOWEY_MASTERCRAFT_NOTICE.button1, OKAY, "an OK button")
Fire("PLAYER_ENTERING_WORLD", false, false)
RunTimers(60)
eq(POPUPS, 1, "once per login")
""")
    return s


@case
def Notices_none_without_mastercraft():
    s = notices(["PluginA", "PluginB"], mastercraft=False)
    s.run(r"""
eq(POPUPS, 0, "no popup")
eq(LINES, 0, "no chat line")
eq(Registered("PLAYER_ENTERING_WORLD"), 0, "the event let go")
""")
    return s


@case
def Notices_not_on_reload():
    s = notices(["PluginA", "PluginB"], after=r"""
Fire("PLAYER_ENTERING_WORLD", false, true)
RunTimers(60)
""")
    s.run('eq(POPUPS, 0, "a /reload: not again")')
    return s


@case
def Notices_waits_out_a_fight():
    s = notices(["PluginA"], after=r"""
FIGHT = true
InCombatLockdown = function() return FIGHT end
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers(30)
eq(POPUPS, 0, "not in a fight")
FIGHT = false
RunTimers(30)
eq(POPUPS, 1, "after it")
""")
    return s


@case
def Notices_gives_up_in_a_long_fight():
    s = notices(["PluginA"], after=r"""
InCombatLockdown = function() return true end
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers(600)
eq(POPUPS, 0, "never in a fight")
TIMERS = 0
local after = C_Timer.After
C_Timer.After = function(...) TIMERS = TIMERS + 1 return after(...) end
RunTimers(600)
eq(TIMERS, 0, "a bounded wait: no timer left running")
""")
    return s


@case
def Notices_translated():
    s = notices(["PluginA"], after=r"""
GetLocale = function() return "esMX" end
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers(60)
eq(StaticPopupDialogs.GLOWEY_MASTERCRAFT_NOTICE.text, "Mastercraft no tendrá soporte.", "esMX reads esES")
local T = GloweyNotices.impl.TEXT
for _, loc in ipairs({ "enUS", "deDE", "esES", "frFR", "koKR", "ruRU", "zhCN" }) do
	ok(type(T[loc]) == "string" and T[loc]:find("Mastercraft", 1, true), "text for " .. loc)
	-- (Only that one sentence: no judgment of the addon, no call to remove it.)
	eq(select(2, T[loc]:gsub("%.", "")) + select(2, T[loc]:gsub("。", "")), 1, "one sentence for " .. loc)
end
GetLocale = function() return "ptBR" end
eq(GloweyNotices.impl.Text(), T.enUS, "English for any other")
""")
    return s


def _notices_mixed(newer_first):
    src = lib_src("Notices.lua")
    src2 = newer(src)
    srcs = [src2, src, src] if newer_first else [src, src2, src]
    s = notices(["PluginA", "PluginB", "PluginC"], srcs=srcs)
    s.run(r"""
eq(GloweyNotices.minor, %d, "the newest MINOR installed")
eq(GloweyNotices.impl.Marker and GloweyNotices.impl.Marker(), "new", "the newest code")
eq(POPUPS, 1, "one popup from mixed copies")
eq(LINES, 1, "one chat line from mixed copies")
""" % (C.minor_of(src) + 1))
    return s


@case
def Notices_mixed_older_first():
    return _notices_mixed(False)


@case
def Notices_mixed_newer_first():
    return _notices_mixed(True)


@case
def Notices_dev_toc_registers_nothing():
    s = State()
    s.load("Notices.lua", "GloweyLib")
    s.run('eq(Registered("PLAYER_ENTERING_WORLD"), 0, "the dev .toc: no frame")')
    return s


# ---------------------------------------------------------------------------------------------
# Two copies: the newest wins, either load order
# ---------------------------------------------------------------------------------------------
STATE_SETUP = {
    "Dock.lua": ("", "local res = NS_PluginB.Dock.SolveSides({ host = { l = 0, r = 960, t = 700, b = 80 }, screen = { w = 1920, h = 1080 }, panes = { { id = 'a', w = 340 } } }) "
                 "eq(res.a.mode, 'docked', 'solved through the second plugin')"),
    # A piece of state made through the first copy, checked through the second plugin after.
    "Items.lua": ("C_Item.IsItemDataCachedByID = function() return false end "
                  "HEARD = 0 NS_PluginA.Items.Want(5, 'a', function() HEARD = HEARD + 1 end)",
                  "Fire('GET_ITEM_INFO_RECEIVED', 5, true) eq(HEARD, 1, 'a wait made under the first copy is heard') "
                  "eq(Registered('GET_ITEM_INFO_RECEIVED'), 0, 'and let go')"),
    "AH.lua": ("NS_PluginA.AH.Claim('PluginA', true)",
               "eq(NS_PluginB.AH.Busy('PluginB'), true, 'a claim made under the first copy') "
               "NS_PluginB.AH.Claim('PluginA', false) eq(NS_PluginA.AH.Busy(), false, 'released')"),
    "Settings.lua": ("SA = NS_PluginA.Settings.New('PluginA', { x = 3 })",
                     "eq(SA.Get('x'), 3, 'a reader made under the first copy') "
                     "eq(NS_PluginB.Settings.New('PluginA'), SA, 'the same record')"),
    "Handover.lua": ("PluginADB = {} O = { v = true } NS_PluginA.Handover.Take('PluginA', 'v', "
                     "function() return O.v end, function(x) O.v = x return true end)",
                     "eq(O.v, false, 'taken') eq(NS_PluginB.Handover.Give('PluginA', 'v'), true, "
                     "'given under the second copy') eq(O.v, true, 'back')"),
    "Text.lua": ("", "eq(NS_PluginA.Text.Fold('ÀB'), 'àb', 'Fold')"),
    "Clash.lua": ("PluginADB = {} NS_PluginA.Clash.Declare('PluginA', { id = 'x', label = 'X' })",
                  "eq(GloweyClash.state.features[1].id, 'x', 'a job declared under the first copy') "
                  "eq(type(NS_PluginB.Clash.Items()), 'table', 'listed through the second')"),
    "Locale.lua": ("NS_PluginA.Locale.New('PluginA', NS_PluginA, {})",
                   "eq(NS_PluginA.L.Hello, 'Hello', 'L made under the first copy') "
                   "NS_PluginB.Locale.New('PluginB', NS_PluginB, {}) eq(NS_PluginB.Plural(1, '%d a', '%d b'), '1 a', 'Plural')"),
}


def mixed(name, newer_first):
    glob, bind = NEW[name]
    s = State()
    src = lib_src(name)
    src2 = newer(src)
    first, second = (src2, src) if newer_first else (src, src2)
    s.load(name, "PluginA", first)
    setup, check = STATE_SETUP[name]
    if setup:
        s.run(setup)
    s.load(name, "PluginB", second)
    want = C.minor_of(src) + 1
    s.run(r"""
local lib = %s
eq(lib.minor, %d, "the newest MINOR installed")
eq(NS_PluginA.%s.Marker and NS_PluginA.%s.Marker(), "new", "the first plugin reaches the newest code")
eq(NS_PluginB.%s.Marker and NS_PluginB.%s.Marker(), "new", "the second plugin reaches the newest code")
eq(NS_PluginA.%s, NS_PluginB.%s, "one shared binding")
""" % (glob, want, bind, bind, bind, bind, bind, bind))
    s.run(check)
    return s


for _name in NEW:
    for _order in (False, True):
        def _mk(n=_name, o=_order):
            def f():
                return mixed(n, o)
            f.__name__ = "Mixed_%s_%s" % (n[:-4], "newer_first" if o else "older_first")
            return f
        case(_mk())


# ---------------------------------------------------------------------------------------------
# Dock: the layout around a host window (pure parts)
# ---------------------------------------------------------------------------------------------
DOCK_PRE = r"""
local D = NS_PluginA.Dock
HOST = { l = 16, r = 976, t = 652, b = 32 }
SCREEN = { w = 1920, h = 768 }
function Solve(t)
	t.host = t.host or HOST
	t.screen = t.screen or SCREEN
	return D.Solve(t)
end
"""


@case
def Dock_sides():
    s = State()
    s.load("Dock.lua", "PluginA")
    s.run(DOCK_PRE + r"""
local r = Solve({ seam = 6, panes = { { id = "gear", w = 340 } } })
eq(r.gear.mode, "docked", "room on the right: docked")
eq(r.gear.side, "right", "on the right")
eq(r.gear.rect.l, 976 - 6, "flush: tucked into the host's border (one shared line)")
eq(r.gear.rect.t, 652, "tops level"); eq(r.gear.rect.b, 32, "bottoms level")
r = Solve({ host = { l = 1500, r = 1900, t = 652, b = 32 }, panes = { { id = "gear", w = 340 } } })
eq(r.gear.side, "left", "no room on the right: the left")
eq(r.gear.rect.r, 1500, "its right edge on the host's left")
r = Solve({ host = { l = 200, r = 1700, t = 652, b = 32 }, panes = { { id = "gear", w = 340 } } })
eq(r.gear.mode, "tab", "no room on either side: folded to its tab"); eq(r.gear.forced, true, "folded by the dock, not the player")
eq(r.gear.side, "right", "the tab on the right top corner")
r = Solve({ host = { l = 0, r = 1920, t = 652, b = 32 }, panes = { { id = "gear", w = 340 } } })
eq(r.gear.mode, "loose", "not even a tab fits: loose")
r = Solve({ panes = { { id = "gear", w = 340, folded = true } } })
eq(r.gear.mode, "tab", "the player's fold"); eq(r.gear.forced, false, "not forced")
r = Solve({ panes = { { id = "a", w = 300 }, { id = "b", w = 300 } } })
eq(r.a.rect.l, 976, "first pane next to the host"); eq(r.b.rect.l, 1276, "second after it, flush")
r = Solve({ panes = { { id = "gear", w = 340 } }, obstacles = { { l = 984, r = 1500, t = 600, b = 100 } } })
eq(r.gear.mode, "tab", "a Daylight UI window on the right, no room on the left: it folds, never covering the window")
eq(r.gear.side, "right", "its tab at the host's right top corner")
r = Solve({ host = { l = 600, r = 1200, t = 652, b = 32 }, panes = { { id = "gear", w = 340 } }, obstacles = { { l = 1208, r = 1700, t = 600, b = 100 } } })
eq(r.gear.side, "left", "a window on the right: the left")
""")
    return s


@case
def Dock_neighbor():
    s = State()
    s.load("Dock.lua", "PluginA")
    s.run(DOCK_PRE + r"""
-- The screenshot's case in UIParent units: room for the host + the profession window, not + Gear too.
local host = { l = 8, r = 652, t = 625, b = 55 }
local screen = { w = 1082, h = 640 }
local r, spot = Solve({ host = host, screen = screen, panes = { { id = "gear", w = 228 } }, neighbor = { w = 402, h = 536 } })
eq(r.gear.mode, "tab", "Gear folds before the profession window is pushed"); eq(r.gear.forced, true, "folded by the dock")
ok(spot ~= nil, "the profession window has a spot")
eq(spot and spot.x, 652 - 1 + 14 + 8, "beside the group (host + tab) and Room.GAP away")
eq(spot and spot.top, 625, "tops level")
r, spot = Solve({ panes = { { id = "gear", w = 340 } }, neighbor = { w = 500, h = 400 } })
eq(r.gear.mode, "docked", "room for both: Gear stays docked")
eq(spot and spot.x, 976 + 340 + 8, "beside Gear")
r, spot = Solve({ host = { l = 1300, r = 1900, t = 652, b = 32 }, neighbor = { w = 500, h = 400 } })
eq(spot and spot.side, "left", "no room on the right: the left")
eq(spot and spot.x, 1300 - 8 - 500, "its right edge GAP from the host's left")
r, spot = Solve({ host = { l = 400, r = 1500, t = 652, b = 32 }, neighbor = { w = 500, h = 400 } })
eq(spot, nil, "fits nowhere: stays where it is")
local x, top = D.SolveNeighbor({ l = 16, r = 976, t = 900, b = 32 }, 900, 300, 200, SCREEN)
eq(top, 768, "kept on the screen at the top")
""")
    return s


DOCK_FRAMES = r"""
REAL_GEOMETRY = true
local D = NS_PluginA.Dock
AH = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
AH:SetSize(960, 620)
AH:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -100)
AH:Show()
-- Gear's pane: docked on the right unless it must fold for the profession window.
GEAR = CreateFrame("Frame", nil, UIParent)
GEAR:SetSize(340, 620)
GEAR_RES = nil
D.Pane("ah", { id = "gear", frame = GEAR, width = 340, order = 1, want = function() return true end,
	placed = function(res) GEAR_RES = res GEAR:SetShown(res.mode == "docked") end })
-- Recipes' window: 700 wide, at home on the left of the screen.
WIN = CreateFrame("Frame", nil, UIParent)
WIN:SetSize(700, 500)
function Home() WIN:ClearAllPoints() WIN:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 114, -200) end
Home()
WIN:Show()
WANT, LIVE = true, false
MOVES, RESTORES = 0, 0
D.Neighbor("ah", { frame = WIN,
	move = function(x, top) MOVES = MOVES + 1 WIN:ClearAllPoints() WIN:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top) end,
	restore = function() RESTORES = RESTORES + 1 Home() end,
	want = function() return WANT end,
	live = function() return LIVE end })
RUNS = 0
local run = GloweyDock.impl.Run
GloweyDock.impl.Run = function(...) RUNS = RUNS + 1 return run(...) end
"""


@case
def Dock_neighbor_want():
    # Recipes' Floating (W2): a neighbor whose want() is false never moves, no pane folds for it,
    # and one snapped beside the host goes back home; NeighborSnapped (W3) says when it is snapped.
    s = State()
    s.load("Dock.lua", "PluginA")
    s.run(DOCK_FRAMES + r"""
local D = NS_PluginA.Dock
D.Run("ah", true)
RunTimers(1)
eq(MOVES, 1, "wanted: moved beside the group")
eq(GEAR_RES and GEAR_RES.mode, "tab", "wanted: Gear folds to make room")
eq(D.NeighborSnapped and D.NeighborSnapped("ah", WIN), true, "snapped beside the host")
WANT = false
D.Run("ah", true)
RunTimers(1)
eq(RESTORES, 1, "Floating: put back home once")
eq(WIN:GetLeft(), 114, "at its own spot")
eq(GEAR_RES and GEAR_RES.mode, "docked", "Floating: Gear no longer folds for it")
eq(D.NeighborSnapped and D.NeighborSnapped("ah", WIN), false, "no longer snapped")
local moves = MOVES
D.Run("ah", true)
WIN:SetSize(720, 500)
local hook = WIN:GetScript("OnSizeChanged") if hook then hook(WIN) end
RunTimers(1)
eq(MOVES, moves, "Floating: never moved again")
eq(RESTORES, 1, "nor put back twice")
WANT = true
D.Run("ah", true)
RunTimers(1)
eq(MOVES, moves + 1, "Snap again: beside the host")
eq(D.NeighborSnapped and D.NeighborSnapped("ah", WIN), true, "snapped again")
D.NeighborDragged("ah", WIN)
eq(D.NeighborSnapped and D.NeighborSnapped("ah", WIN), false, "dragged: not snapped")
""")
    return s


@case
def Dock_neighbor_want_nil_and_reentrant_restore():
    # want() answering nil (no answer yet: a fresh character) keeps the default Snap; only false
    # leaves the neighbor out. A restore() that runs Dock.Run at once puts it back home once (it is
    # marked unsnapped before restore() is called), in the solve, on its hide, and as the host closes.
    s = State()
    s.load("Dock.lua", "PluginA")
    s.run(DOCK_FRAMES + r"""
local D = NS_PluginA.Dock
WANT = nil
D.Run("ah", true)
RunTimers(1)
eq(MOVES, 1, "want() nil: snapped beside the AH, the default Snap")
eq(D.NeighborSnapped("ah", WIN), true, "want() nil: snapped")
WANT = true
D.Run("ah", true)
RunTimers(1)
-- restore() re-runs the dock at once (capped, so a loop ends the test instead of the stack).
local depth = 0
local function reentrant()
	RESTORES = RESTORES + 1
	Home()
	depth = depth + 1
	if depth < 50 then D.Run("ah", true) end
	depth = depth - 1
end
local spec
for _, n in ipairs(GloweyDock.state.hosts.ah.neighbors) do if n.frame == WIN then spec = n end end
ok(spec ~= nil, "the neighbor spec")
if not spec then return end
spec.restore = reentrant
WANT = false
D.Run("ah", true)
RunTimers(1)
eq(RESTORES, 1, "Floating: put back home once, though restore() runs the dock")
eq(D.NeighborSnapped("ah", WIN), false, "Floating: not snapped")
-- The same on its hide and as the host closes.
WANT = true
D.Run("ah", true)
RunTimers(1)
eq(D.NeighborSnapped("ah", WIN), true, "Snap again")
RESTORES = 0
WIN:Hide()
RunTimers(1)
eq(RESTORES, 1, "hidden while snapped: put back home once")
WIN:Show()
D.Run("ah", true)
RunTimers(1)
eq(D.NeighborSnapped("ah", WIN), true, "snapped once more")
RESTORES = 0
AH:Hide()
D.Run("ah", true)
RunTimers(1)
eq(RESTORES, 1, "the AH closes: put back home once")
""")
    return s


@case
def Dock_neighbor_live():
    # A grip drag (W1/W5): the neighbor's size changes make no look while live() is true; one
    # after it, as before.
    s = State()
    s.load("Dock.lua", "PluginA")
    s.run(DOCK_FRAMES + r"""
local D = NS_PluginA.Dock
D.Run("ah", true)
RunTimers(1)
local hook = WIN:GetScript("OnSizeChanged")
ok(hook ~= nil, "the size hook")
RUNS = 0
LIVE = true
for i = 1, 10 do WIN:SetSize(700, 500 + i) if hook then hook(WIN) end end
RunTimers(1)
eq(RUNS, 0, "ten drag steps: no solve")
LIVE = false
if hook then hook(WIN) end
RunTimers(1)
ok(RUNS >= 1, "the size change after the drag: solved")
""")
    return s


@case
def Dock_neighbor_ask_error_once():
    # A want() or live() that errors counts as wanted / not live, and is reported once per
    # neighbor, not at every look (every Run, every size change of a drag).
    s = State()
    s.load("Dock.lua", "PluginA")
    s.run(DOCK_FRAMES + r"""
local D = NS_PluginA.Dock
local errs = {}
geterrorhandler = function() return function(e) errs[#errs + 1] = tostring(e) end end
WANT_BROKEN, LIVE_BROKEN = true, true
local n
for _, h in pairs(GloweyDock.state.hosts) do for _, x in ipairs(h.neighbors) do n = x end end
n.want = function() if WANT_BROKEN then error("want broke") end return true end
n.live = function() if LIVE_BROKEN then error("live broke") end return false end
for i = 1, 5 do D.Run("ah", true) end
RunTimers(1)
local hook = WIN:GetScript("OnSizeChanged")
for i = 1, 10 do WIN:SetSize(700, 500 + i) if hook then hook(WIN) end end
RunTimers(1)
local w, l = 0, 0
for _, e in ipairs(errs) do
	if e:find("want broke", 1, true) then w = w + 1 end
	if e:find("live broke", 1, true) then l = l + 1 end
end
eq(w, 1, "a broken want(): reported once")
eq(l, 1, "a broken live(): reported once")
eq(D.NeighborSnapped("ah", WIN), true, "a broken want() counts as wanted")
""")
    return s


# ---------------------------------------------------------------------------------------------
# Load: nothing but registering
# ---------------------------------------------------------------------------------------------
@case
def Load_costs_nothing():
    s = State()
    s.run(r"""
FRAMES = 0
local cf = CreateFrame
CreateFrame = function(...) FRAMES = FRAMES + 1 return cf(...) end
TIMERS = 0
local after = C_Timer.After
C_Timer.After = function(...) TIMERS = TIMERS + 1 return after(...) end
""")
    for name in NEW:
        s.load(name, "PluginA")
        s.load(name, "GloweyLib")
    s.run(r"""
eq(FRAMES, 0, "frames made at load")
eq(TIMERS, 0, "timers started at load")
local n = 0 for _, set in pairs(EVENTS_T) do for _ in pairs(set) do n = n + 1 end end
eq(n, 0, "events registered at load")
eq(next(NS_GloweyLib), nil, "the dev .toc's GloweyLib binds nothing")
for _, k in ipairs({ "Locale", "Text", "Items", "Settings", "AH", "Handover", "Clash", "Dock" }) do ok(NS_PluginA[k] ~= nil, "ns." .. k .. " bound") end
""")
    return s


def main(argv):
    picked = [c for c in CASES if not argv or any(c.__name__.startswith(a) for a in argv)]
    bad = 0
    for c in picked:
        try:
            fails = c().fails()
        except Exception as e:  # a Lua error outside pcall, or a broken case
            fails = ["raised: %s" % str(e)[:600]]
        print(("FAIL " if fails else "ok   ") + c.__name__)
        for f in fails:
            print("     - " + f)
        bad += 1 if fails else 0
    print("%d cases, %d failed" % (len(picked), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
