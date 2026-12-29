# GloweyLib

The shared code of Glowey's plugins, in one repository. All five embed it: Glowey's Essentials,
Fishing, Gear and Recipes, and Addon Skins (each only the modules it uses). Players never install it:
the BigWigs packager copies it into each plugin's zip at `Libs/GloweyLib`. All Rights Reserved (see
`LICENSE`).

| Module | MINOR | What it is | Shared global |
|---|---|---|---|
| `ErrorTag.lua` | 1 | Tags a plugin's BugGrabber errors with its name and version | `_G.GloweyErrorTag` |
| `Host.lua` | 21 | Daylight UI's stand-in (settings window, fitted to the screen; looks, widgets); `ns.Host` (`PadPopup`: a frame in a Daylight UI window takes the D-pad with keys of its own, Daylight UI 2.8.1+) | `_G.GloweyHost` |
| `Hub.lua` | 6 | Folds the plugins into one "Glowey's" entry in Daylight UI's options (API before 1.30; from 1.30 each keeps its own section); `ns.Hub.Path(name, page)`: the way to a plugin's settings there, nil without Daylight UI | `_G.GloweyHub` |
| `Update.lua` | 6 | "A newer version is out" over addon messages (`gn1;<version>`, rewritten in 1.7.0), one line for all the plugins' news (a wait of 5 s, its words in the module); `ns.UpdateGroup()` | `_G.GloweyNews` |
| `Guide.lua` | 11 | Welcome (with Daylight UI, a page of its setup window; a fight doesn't answer it), What's New (with a What's New tour: `spec.news[i].tour`, header of Guide.lua), tours (a step's `key` point: a band in the warning color under its text; `when`, `target`/`open`/`close`), `Guide.Note` (`main.reload`: a Reload button the mouse and a controller's A both reach), `ns.Guide` and `ns.Pad` (per plugin) | `_G.GloweyGuide` |
| `TipFallback.lua` | 1 | Item tooltip lines when Daylight UI's tooltips are off; `ns.TipFallback(fn)` | `_G.GloweyTipFallback` |
| `Locale.lua` | 1 | The text loader: `ns.Locale.New(ADDON, ns, GAME, opts)` makes `ns.L`, `ns.LOCALE`, `ns.Plural`, `ns.GameText`, `ns.GameTagged` | `_G.GloweyLocale` |
| `Text.lua` | 1 | Letters (CharCount, CutBytes, Fold, UpperFirst), Width, Money, and who: Guid, CharKey; `ns.Text` | `_G.GloweyText` |
| `Items.lua` | 1 | Waiting for item data (the event only while anything waits), Name, Info; `ns.Items` | `_G.GloweyItems` |
| `Settings.lua` | 1 | The cached settings reader: `ns.Settings.New(ADDON, DEFAULTS)` | `_G.GloweySettings` |
| `AH.lua` | 2 | Who uses the Auction House (`Claim` / `Busy`), Daylight UI's Auction House, the house key; `ns.AH` | `_G.GloweyAH` (claims: `_G.GloweyAHBusy`) |
| `Handover.lua` | 3 | Taking another addon's (or Daylight UI's, or a CVar's) setting and giving it back exactly; the ask-once question; a button that reloads (secure /reload key); `ns.Handover` | `_G.GloweyHandover` |
| `Notices.lua` | 2 | One notice for the whole suite at login: with Mastercraft loaded, "Mastercraft will not be supported." (popup and chat line, once) | `_G.GloweyNotices` |
| `Clash.lua` | 4 | Other addons that do our jobs, claim our commands or keys, or move our frames: found at login, one "Overlaps With Other Addons" window with a choice each, a login note when something is new; `ns.Clash`, `ns.ClashGroup()` | `_G.GloweyClash` |
| `Dock.lua` | 4 | What docks around a host window (the Auction House): panes flush on a side sharing its border, tabs at the nearest corner, extras, and a neighbor window beside the group that goes home (its `want()` and `live()`, `Dock.NeighborSnapped`); obstacles; `ns.Dock` | `_G.GloweyDock` |

## How a plugin embeds it

1. `.pkgmeta`:

   ```yaml
   externals:
     Libs/GloweyLib:
       url: https://github.com/Glowey-Glow/GloweyLib.git
       tag: v1.0.0
   ```

2. `.gitignore`: `Libs/GloweyLib` (the packager fills it; for local work it is a junction).
3. The `.toc` lists `Libs\GloweyLib\<file>.lua` where the plugin's own copies used to be:
   `ErrorTag.lua` first of all, then `Locale.lua` and `Text.lua` before the plugin's
   `Locales\Locales.lua` (Locale works before Host.lua), then after the locales `Host.lua`,
   `Hub.lua`, `Update.lua`, `Guide.lua`, `TipFallback.lua`, `Items.lua`, `Settings.lua`, `AH.lua`
   and `Handover.lua` where the plugin needs them (Settings and Handover find `ns.API`, `ns.DUI`
   and `ns.Guide` at the time of each call). Only the modules it uses, and `Notices.lua` in every
   plugin (anywhere after `ErrorTag.lua`).
4. `## X-Glowey-Prefix: <prefix>` in the `.toc` names its addon-message prefix (16 characters at
   most). Keep the one the plugin always had. (Releases on Update.lua MINOR 5 or lower don't hear MINOR 6
   and later: the message format changed in 1.7.0.)
5. Local work: make the plugin's `Libs\GloweyLib` a junction to this folder:

   ```powershell
   New-Item -ItemType Junction -Path E:\daylight\<Plugin>\Libs\GloweyLib -Target E:\daylight\GloweyLib
   ```

   The plugin repos are junctioned into the game's AddOns folder, so the game loads the library in
   place. Edit the library here, never inside a plugin.

`GloweyLib.toc` is a dev `.toc` only: loaded as an addon, the modules install their code and
register nothing for the GloweyLib folder itself (Host.lua is left out of it). The plugins don't
need it.

## The shared services

Each binds one table in the plugin's `ns` (`ns.Text`, `ns.Items`, ...): the same table for every
plugin, whose every function is looked up in the newest `lib.impl` at the time of the call. Nothing
runs at load beyond that: no frame, event, timer or OnUpdate until a plugin asks (checked by
`tests/modcheck.py`). Every call into another addon (Daylight UI's inside parts, AHDB,
Auctionator) is checked and wrapped in a pcall; a secret value is never compared or stored.

**Locale** (`Locale.lua`). `ns.Locale.New(ADDON, ns, GAME, opts)` from the plugin's
`Locales\Locales.lua`, which keeps only its `GAME` table (keys whose English is one of the game's
global strings) and what is its own (Addon Skins' `ns.Module` / `ns.In`). `ns.LOCALE` is Daylight
UI's pick, else Glowey's Plugins' Language pick (the plugin's `<Addon>Settings` or Host's newer
shared state, read as New runs: it works before Host.lua), else the game's. `opts`:
`daylight = true` (a missing line comes from `DaylightUI.L`: Addon Skins), `gameText = "always"`
(Gear), `plural = "format"` (default: Essentials, Fishing, Gear), `"pick"` (Addon Skins) or `"key"`
(Recipes: forms are English keys, Russian's few is `"<many>|few"`). Like Guide.lua, what New builds
(`ns.L`'s metatable, the plural rule) is the plugin's own, made by the impl current as it runs.
Replaces each plugin's `Locales\Locales.lua` engine: Essentials :22-169, Fishing :21-116, Gear
:21-112, Recipes :9-125, Addon Skins :13-104 (about 500 lines; the GAME tables stay).

**Text** (`Text.lua`). `CharCount`, `FirstChar`, `CutBytes(s, max)`, `Fold(s)` (A to Z, Latin-1,
Latin Extended-A, Cyrillic; a non-string comes back as it was), `UpperFirst`, `Width(fs)` (nil
while secret), `Money(copper, signed)` (Daylight UI's MoneyString, else the game's GetMoneyString,
else "1g 2s 3c"; a loss is "-..." when signed, else 0), `Guid()`, `CharKey(records, owners)` (the
GUID-kept character key, now that the realm name is empty). Replaces Essentials Core.lua:171-285
and Halo.lua:190-262, Fishing Core.lua:2565-2640, Recipes Core.lua:221-248 (its Fold returns ""
for a non-string: keep `Fold(x or "")`) and Calc.lua:675-686, Gear Window.lua:855-866 /
Quest.lua:81-84 / Game.lua:442, Addon Skins Status.lua:250-254 (about 250 lines).

**Items** (`Items.lua`). `Want(itemID, owner, fn[, noRequest])` -> true when the data is there
(fn not called), else false: the game is asked to load it (not with `noRequest`: the caller asks
at its own pace) and `fn(itemID, success)` runs once when it comes (`GET_ITEM_INFO_RECEIVED` or
`ITEM_DATA_LOAD_RESULT`, whichever is first; success false for a failed load, the wait dropped
either way). `Wait(itemID, owner, fn)`: the item's next event whatever the cache says, nothing
asked. One frame for all; both events registered only while something waits (Fishing's pattern,
Core.lua:2462-2474), one table lookup for an item nobody waits for. `Drop(owner[, itemID])`,
`Waiting(itemID[, owner])`, `Name(itemID, fallback)`, `Info(itemID)` (guarded), `Cached`,
`Request`. Replaces the always-on listeners in Recipes Core.lua:426 / Shop.lua:2829-2838, Gear
Core.lua:418-427, Window.lua's parked rows and Market.lua's rows without a link (their own
measured asks kept), and Fishing Core.lua:2462-2474, :1738-1745.

**Settings** (`Settings.lua`). `local Set = ns.Settings.New(ADDON, DEFAULTS)`: `Set.Get(path)`,
`Set.Reader(prefix)`, `Set.Set(path, value)` (true once written), `Set.Forget()`. A value the API
answered is kept once logged in, until a SettingChanged for the plugin (or its Login); a default
standing in for a nil answer is never kept; flat and nested defaults both work. Replaces
Essentials Core.lua:41-80, Fishing Core.lua:55-79, Gear Core.lua:157-184 and :567-571, Recipes
Core.lua:88-101 (which kept nothing: 56 call sites now read a kept value). About 90 lines.

**AH** (`AH.lua`). `Claim(owner, on)` and `Busy([except])` on the claim list `_G.GloweyAHBusy`,
the same table and shape Recipes' and Gear's releases use, so old and new interoperate; AHDB's
`AuctionDB.ahBusy` is set while anybody claims and cleared only when the last claim goes and we set
it. `Module()` (Daylight UI's AuctionHouse module, kept once found), `Dui()` (only while its window
is the one in use), `Store()` (its price store and key), `HouseKey([fallback])` (Daylight UI's
ruleset key, else the same "<Region>-<Rules>" key from the game: Recipes Store.lua's), `Rules()`,
`Buying()`, `Mogul()` (prices; Mogul owns the house), `Scanners([again])`, `SCANNERS`. Replaces
Recipes PriceSources.lua:334-371 and Prices.lua:26-29, :139-159, :298-304, :458-488, Store.lua's
key reading (:40-100, :374-386), Gear Sweep.lua:283-313, Market.lua:120-160, :1258-1349,
Check.lua:333-347 (about 330 lines).

**Handover** (`Handover.lua`). `Take(owner, key, get, set, off)` keeps the value it had (nil:
unset) in `<owner>DB.handover.took[key]` once the write went through, and sets it off again if it
was put back on; a value already off is not taken. `Give(owner, key)` writes it back exactly and
drops the record only when that write went through (a value the player changed since is left as
theirs, unless the spec says `restore = "always"`: Addon Skins). `GiveAll`, `Pending` (for Revert buttons), `Taken`, `Define` (get/set for a session that
never took it), `Adopt` (an old record moved in), `Use(owner, store)` (Gear: per character).
Specs: `Field(addon, "OtherAddonDB.settings", field[, off])`, `CVar(name[, off])`,
`Dui(scope, path[, off])`. `AskOnce{ owner, id, title, body, main, other, onClose, when, ... }`:
the question on the plugin's own guide note (`ns.Guide.Note`), asked once answered, retried a few
times when it can't show (a bounded wait, never a poll). Replaces Essentials BuffManners.lua
:95-227 (duiGave) and :240-266 (AskSelfBy), Fishing Core.lua:2503-2563, Recipes Tips.lua:346-390,
Gear Overlap.lua:118-266 (its State/Took/Apply), Addon Skins Core.lua:2658-2790 (ns.Handover's
engine; its Choices.lua window stays) (about 350 lines).
`Reload(button, before)` (MINOR 2): addon code can't reload on this client, so a shared secure
"/reload" macro key lies over the button while the mouse is on it (out of a fight), before() running
first in that click; `ReloadPad(button)` hands a controller's secure A the same key. The button's own
click must not call ReloadUI: say "type /reload" there.

**Clash** (`Clash.lua`). Each plugin declares the jobs it does, in a file of its own loaded last
(`Clashes.lua`): `ns.Clash.Declare(ADDON, { id, label, page, rivals = { { addon, name, options,
handover } }, status(addon) -> "ours" | "theirs" | "both" | "none", use(side, addon), frames, slash,
bindings, check() })`. At login (frames hooked a frame later and at the first
PLAYER_ENTERING_WORLD; a look at 4 s; the last at 12 s, which also reads the commands with one
pass over `_G`) and on a later ADDON_LOADED of a listed rival it finds: a rival loaded; another
`SLASH_<KEY><n>` with the text of one of ours, and which one the chat box runs
(`hash_SlashCmdList`, or the one still in `SlashCmdList`: added since the chat box last read it, it
wins at the next command typed); a key of one of our bindings held by another action through an override
binding (`GetBindingAction(key, true)`); another addon moving, hiding, scaling, reparenting or fading
a declared frame (a `hooksecurefunc` on that frame's own methods, the direct caller read from
`debugstack`: ours, Daylight UI's (any `Daylight*` / `Glowey*` folder), the game's and file-less code
are let be; at most `BUDGET` stacks a second per frame, none in a fight, a secret stack dropped,
protected frames never hooked). `ns.Clash.Provide(ADDON, fn)` adds ready-made rows (below, Addon
Skins). The window (`ns.Clash.Open()` / `Toggle()`; `/glowey overlaps` without Daylight UI, `/dui
overlaps` and a plain `/glowey overlaps` with it; the button `ns.ClashGroup()` puts on a plugin's
first page; a button on each plugin's row in the hub) lists each row with Use Ours / Use Theirs
(the plugin's `use`, plus the rival's Handover spec: Take / Give under `clash:<id>:<addon>`), Open
Our Settings (`ns.Host.OpenOptions(page)`), Open Their Options (the rival's `options`) and Hide
It / Show Again (MINOR 3; the "Hidden" section). A line's keywords (the buttons a step names, the
command, the key, the job, who does it now) are in the game's gold (`I.Pop`, `I.Btn`, MINOR 3). Each row ends with one step naming
only the buttons it has (`I.Next`); where a frame was touched is a tooltip on the row's name; a key
held by another addon's own binding is named as the Key Bindings list names it, its owner guessed
from the button's name (`I.Guess`). Picks wait out a fight (Host.AfterFight). Nothing is switched before a pick; a
"ours" pick with a Handover spec is taken again at each login. Records: `<Addon>DB.clash` =
`{ seen, ignored, picks }`, seen and ignored written to every plugin's (one account-wide list),
picks to the owner's. The login note (the first plugin with `ns.Guide.Note`; else one chat line)
shows once per login, only for a row not seen at an earlier login. Its words are in the module
(`I.TEXT`, seven languages, the plugins' `ns.LOCALE`).

Addon Skins joined this way (2026-11-30: its Clashes.lua, the `.toc` line and Options.lua's group line):
1. `.toc`: `Libs\GloweyLib\Clash.lua` after `Libs\GloweyLib\Notices.lua` (Hub.lua needs nothing:
   its overview row appears once any plugin carries Clash.lua).
2. A file loaded after `Core.lua` and `Choices.lua` (say `Clashes.lua`) that hands its hand-overs in
   as rows, without changing them or its own Choices window:

   ```lua
   local ADDON, ns = ...
   if type(ns.Clash) ~= "table" then return end
   ns.Clash.Provide(ADDON, function()
       local rows = {}
       for _, c in ipairs(ns.Conflicts(true)) do
           rows[#rows + 1] = {
               id = c.addon .. ":" .. c.item.key, addon = c.addon,
               label = c.item.label or c.item.key, ours = "Daylight UI",
               status = c.daylight and "ours" or "theirs",
               use = function(side) ns.Choose(c.addon, c.item.key, side == "ours") end,
               page = <the addon's page id on Addon Skins' options>,
           }
       end
       return rows
   end)
   ```

   `ns.Conflicts(true)` (Core.lua) lists every live or handed-over conflict with `daylight` = the
   current pick; `ns.Choose(addon, key, daylight)` is what its Choices window and its per-addon
   switches call. Its own first-load Choices window stays as it is; DUI's clash box is never read.
3. `ns.Clash.Declare(ADDON, { id = "skins", label = ..., slash = { <its SlashCmdList keys> },
   frames = { <its own windows: the status window, Choices> } })` for its commands and windows.
4. Its first options page: `if ns.ClashGroup then table.insert(pages[1].groups, ns.ClashGroup()) end`
   beside its UpdateGroup line, if it has one.
5. Run this repo's `tests/run.py`, the harness (`run.py <repo> standalone --buttons` and `dui`),
   luacheck and compile51.

**Notices** (`Notices.lua`). In every plugin's .toc, binding nothing in `ns`: the notice the whole
suite shows once. With Mastercraft loaded, 8 seconds after the first loading screen of a login
(not a /reload), out of a fight (tried again every 20 seconds, 6 times at most), the game's popup
(`GLOWEY_MASTERCRAFT_NOTICE`, with an OK button; Daylight UI dresses it) and one chat line say
"Mastercraft will not be supported."
The first plugin to load makes the one frame (`PLAYER_ENTERING_WORLD`, let go once heard); every
other shares `lib.state`, so it shows once however many plugins are installed. Its text is in the
module (`I.TEXT` by `GetLocale()`, esMX reading esES, English otherwise): the library has no locale
files.

## The MINOR rule

Each module is loaded by every plugin that carries it, and older plugin releases carry their own
older copies. In each module the copy with the highest `MINOR` installs the code (`lib.impl`); every
copy then only binds its own plugin (`ns.Host`, `ns.Hub`, `ns.Guide`, ...), and every call goes
through `lib.impl` at the time of the call, so the newest copy serves every plugin.

- **A changed module must raise its MINOR.** Otherwise whichever copy loads first wins, and players
  get the old or the new code depending on which plugins they have.
- **Equal MINOR must mean identical content.** Two different files with one MINOR break the rule
  the same way.
- A new MINOR works on the state (`lib.state`) older copies made: add keys, never rename or drop
  them.
- Each module: `local ADDON, ns = ...`, the MINOR check, the code in `lib.impl`, then the per-plugin
  binding. No work at load beyond registering; no forever OnUpdate, tickers or polling.
- **Guide.lua is the one exception to "every call goes through `lib.impl`".** Its `ns.Guide` and
  `ns.Pad` are per-plugin closures (the plugin's spec, tours, card and note), built by
  `lib.impl.New(ADDON, ns)` as the plugin's copy loads: by whichever impl is current at that moment.
  A newer copy loading later installs its code for the plugins after it, but the plugins already
  loaded keep the closures the older impl built. Only the shared event frame (`I.Event`, through
  `lib.impl` at each event) is newest-wins. So a Guide change reaches a plugin only once that plugin
  ships the newer copy (or a newer copy loads before it); the MINOR rule still holds, and a fix that
  must reach every plugin at once has to live in the shared frame's path.

## Checks

    python -I ~/tools/compile51.py E:\daylight\GloweyLib
    ~/tools/luacheck/luacheck.exe -q .
    python -I E:\daylight\standalone-harness\run_all.py E:\daylight\<Plugin> [...]
    python -I tests/run.py

`tests/` (left out of the package) holds the checks across plugins and versions. They need the
plugin repos beside this one (`E:\daylight\<Plugin>`, each with its `Libs\GloweyLib` junction) and
the standalone harness (`E:\daylight\standalone-harness`); `GLOWEY_ROOT` and `GLOWEY_HARNESS` point
elsewhere. Released copies are read straight from the plugin repos with `git show <tag>:<file>`.

- `tests/minors.py`: the MINOR rule. Every copy of a shared module with a MINOR, in every release
  tag of every plugin, the plugins' working copies and this repo, grouped by module and MINOR: one
  group, one content (line endings aside). Run it before raising or reusing a MINOR.
- `tests/hubcheck.py`: Hub.lua on a fake Daylight UI, beside the released MINOR 1 copies, in
  several load orders: one "Glowey's" entry in member order, a lone plugin unfolded, a late joiner
  folding nothing, a `.toc`-marked newcomer last.
- `tests/modcheck.py`: the shared services (Locale, Text, Items, Settings, AH, Handover), each
  on its own on the harness's fake game (Settings also on Host.lua's stand-in, AskOnce on
  Guide.lua's real note, AH beside the claim code Recipes' and Gear's releases carry), then each
  module beside a newer copy of itself in both load orders (the newest installed, every binding
  reaching it, state kept), and loading them all costing no frame, event or timer
  (`python -I tests/modcheck.py Items AH` runs only those cases); Notices: one notice with several
  plugins and with mixed copies, none without Mastercraft or on a /reload, a bounded wait in a fight.
- `tests/mixcheck.py`: all five plugins in one Lua state on the harness's fake game, each from its
  working copy or a release (`python -I tests/mixcheck.py DaylightFishing@v1.10.1 GloweyGear ...`;
  `@latest` works too). With no arguments: all working copies, each plugin's latest release among
  the others (loaded first and last), then all latest releases. Checks one listener where copies
  share one, each version heard and answered once, each error tagged once (and GloweyLib's own with
  its module), the newest MINOR installed, every guide hearing a fight, and with Mastercraft loaded
  one notice (none from releases without Notices.lua).
- `tests/run.py` runs every check in its CHECKS list.
