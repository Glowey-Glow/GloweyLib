# GloweyLib changelog

Each module carries its own MINOR (the version that counts in game); the tag is the release the
plugins pin in their .pkgmeta.

## Pilot (not released)

- Guide.lua MINOR 2: a tour step's new `key` field (a string, or a function returning one; nil or "" for none) is drawn under the card's text as a "key point" band: the card's full inner width, a fill of the warning ink (WARN) at 0.15 and a 1 px edge of it at 0.6, 8 px padding, the words in the bright VALUE ink at the "head" size (15, the body is 13). The card's height counts it; no pulse, no glow; the controller's stops don't change. `ns.Guide.KeyOf(step)`.
- Clash.lua MINOR 2 (Overlaps window): every row ends with one plain step (white, 12 px) naming only the buttons that row has: pick one, let the other do it, turn one off (in "<addon> Settings" when that button is there, else "<addon>'s own settings"), nothing to do, another key, how to reach the command's part, or turn off the window move. "Now" for two addons is just "Now: both do it." A key held by another addon's own binding is named as the game's Key Bindings list names it (BINDING_NAME_<action>; "one of its own buttons" when it has none), never the inside name, and its owner is guessed from a CLICK binding's button name (I.Guess: "PolestarQuestItemButton" finds Polestar). The "Seen at Folder/File.lua:123" line is gone: it is a tooltip ("Where It Was Seen", the file and line, "For a bug report to <addon>'s author.") on the row's name, a strip the mouse only hovers. English names ending in "s" no longer get "'s" ("Glowey's Essentials' own settings"; I.F). Hidden rows keep their first line only. Ignore is now "It's Fine, Hide It", its section "Hidden", its button "Show It Again"; the English rows, intro, description and login note say windows, not frames. All in seven languages. The list's thumb is 4 px.
- Host.lua MINOR 15: the shared thumb's grab is 16 px (GRIP_PAD 6 each side of a 4 px thumb, 6 px under the mouse; the settings window's thumb is 4 px too). The standalone look's words say addons and windows: "Glowey's Addons" (title, minimap tooltip, the game's addon menu, the game's Options page), "Move Windows", "Click: Open Settings", "Right-click: Move Windows", "Drag: Move This Button", and the General page, Language and chat lines. Until the plugins' language files carry the new keys, `T(key, old)` shows the old key's line (an English game shows the new English).
- Update.lua MINOR 2: one gold line for all the plugins' news heard within 8 s (one C_Timer.After, no ticker), each named without colors or the "(DaylightUI Plugin)" tag, with its new version and the one you have ("Glowey's Recipes 4.2.0 (you have 4.1.1)"); the highest version heard wins; each plugin is still told once a session. Its words are the module's own, in seven languages, in the first plugin's language; the plugins' old "A newer version is out (%s)..." line is no longer read.
- Concise pass (the 2026-12-02 rule: facts only, keywords pop): Clash.lua MINOR 3 (every line of the Overlaps window, its login note and chat line cut to the facts in seven languages, e.g. "Now: /kos runs Kill On Sight, not Glowey's Essentials.", "Press Use Polestar or Use Glowey's Essentials."; the buttons a step names, the command, the key, the job and who does it now in the game's gold |cffffd100 (I.Pop / I.Btn, never inside the words); Ignore reads "Hide It", its undo "Show Again"; "<addon>'s settings"; the window's title "Overlaps With Other Addons" kept: the plugins' own texts point at it). Update.lua MINOR 3 ("Newer version: ... Update in CurseForge or WowUp."). Host.lua MINOR 16 (the standalone General page's descriptions, the unlock chat line with "/glowey lock" in gold, the game's Options page line with "Glowey's Addons" in gold; T(new, old) again). Guide.lua MINOR 3 (the Help card's descriptions, the welcome's Revert heading with Revert in the accent; W(new, old): a language file with only the old key's line keeps it). tests: modcheck Guide_words_fall_back; the Clash and Update cases expect the new words and the gold.
- tests: modcheck Clash_steps_and_site, Host_grip_size, Host_words_fall_back, Guide_key_point, Update_one_line, Update_switch_off_and_language (each fails on the code before it), Clash_commands_and_keys checks the owner guess, the binding name and the possessive; mixcheck counts the news by plugin and expects one line from the shared copies.

## v1.0.2

(Tag v1.0.1 was pushed by mistake on v1.0.0's commit; it is the same as v1.0.0. Use v1.0.2.)

- Clash.lua MINOR 1 (README, The shared services): other addons overlapping ours. Each plugin declares its jobs (`ns.Clash.Declare`: rivals, our frames, commands, keys); at login (a look at 4 s and 12 s, ADDON_LOADED later; no ticker) it finds the rivals loaded, the slash commands another addon also claims (and whose runs), our binding keys another addon holds with an override binding, and other addons moving, hiding, scaling, reparenting or fading our frames (a hook on our own frames' methods only, the direct caller from debugstack, a budget per second, none in a fight, protected frames skipped). One "Overlaps With Other Addons" window for the suite (Daylight UI's look with it, Glowey's or Blizzard Style without; Escape, the controller, a draggable thumb) with buttons named for each addon ("Use Daylight UI" / "Use Polestar", "<addon> Settings") and Ignore, the picked side's Use button wearing Daylight UI's accent gradient (API.PaintAccent over a white image; drawn from the accent color without it); nothing switched before a pick; picks, seen and ignored rows kept in each plugin's `<Addon>DB.clash`. A login note only when something new turns up. `/glowey overlaps` (with Daylight UI also `/dui overlaps`), `ns.ClashGroup()` for a plugin's first page, and a row on each plugin's overview in the hub. `ns.Clash.Provide` takes ready-made rows (Addon Skins' hand-overs, README). Words in seven languages in the module. Which addon's command the chat box runs is read as the game decides it: a command added since the chat box last read SlashCmdList wins at the next one typed (Blizzard_ChatFrameBase ChatFrameUtil.lua ImportListToHash), both waiting is "either". tests/modcheck.py: Clash_rivals_pick_and_note, Clash_reapply_at_login, Clash_touches, Clash_commands_and_keys, Clash_slash_winner_waiting, Clash_caller_client_lines (the debugstack line shapes this client writes), Clash_window, Mixed_Clash_*, and Clash in Load_costs_nothing; tests/common.py and mixcheck.py know the module.
- Hub.lua MINOR 3 (still unreleased): each plugin's overview in the hub ends with an Overlaps Window button while a plugin carrying Clash.lua is loaded.
- Hub.lua MINOR 3: the options search watch wraps Daylight UI's OptionsPanel.Search through its plugin API (me.Wrap, under the name "GloweyHub") instead of hooksecurefunc, as Daylight UI's API.md asks. A wrap runs before Search draws its results, so the folded pages are listed in the first results too: before, a pasted query (or the first two letters) showed none of them (run against Daylight UI 2.5.4's options window). A Daylight UI without me.Wrap (API before 1.3) gets no watch.
- AH.lua MINOR 2 (comment only, the code is MINOR 1's): its header no longer says Daylight UI's Auction House has no public API; it points at DaylightUI.AuctionPrices (API 1.15 Item, Offer, ScannedAt, ...; 1.18 Shown, Last, Request) and the AuctionPricesChanged event, which price reads use first, and names what still goes through the module's own tables.

## v1.0.0

- Host.lua (MINOR 14, still unreleased) and Guide.lua (MINOR 1, still unreleased): the game's controller code (Blizzard_GamepadSmartNavigation's SecureHelper: FrameShown / FrameHidden, RefreshButtonGroups, SetTargetButtonForFrame..., every SmartNavigation_* mark) refuses addon code in a fight and prints "Interface action failed because of an AddOn" itself. New `ns.Host.Fighting()`, `ns.Host.AfterFight(fn, key, part)` and `ns.Host.PadSafe(fn, key, ...)`: the combat restriction (else the lockdown) is a fight, and what is asked in one runs once after it (PLAYER_REGEN_ENABLED or ADDON_RESTRICTION_STATE_CHANGED, the latest ask per key, events heard only while something waits). Host.Grip's controller mark and every ns.Pad call that reaches Daylight UI's kit or the game (Settle, Rescan, KeepOff, Remember, Front, Stick, Skip, Edge) go through it; Leaving / Returning are skipped in a fight (Daylight UI re-lists every window once it ends). tests/modcheck.py: Host_after_fight, Host_grip_mark_waits_out_a_fight, Guide_pad_waits_out_a_fight (with and without Host).
- Host.lua (MINOR 14, still unreleased): OptionsShown and the tooltip re-placing ask issecretvalue of IsShown / GetAlpha before testing them; a secret one counts as not shown, no error.
- First version: the files the plugins each carried, now in one place.
- Host.lua MINOR 14, plus `ns.Host.PlaceTip(tip, owner, opts)`: a hover tooltip goes beside the
  window it belongs to (right, left, below, above: the first that fits, else the most room),
  never over it, at any UI scale; Tip and TipLines use it (their anchor names the side tried first).
- Hub.lua MINOR 2: the member list is open (`ns.Hub.Register(addon)`, or `## X-Glowey-Hub: 1` in
  a .toc); every plugin embedding it registers itself. The five plugins named before stay first.
- ErrorTag.lua MINOR 1: one BugGrabber callback tags errors for every plugin.
- Update.lua MINOR 1: one addon-message listener and one login send per plugin; each keeps its own
  prefix (`## X-Glowey-Prefix`, or the list in the file).
- TipFallback.lua MINOR 1: one tooltip post-call runs every plugin's lines.
- Guide.lua MINOR 1: each plugin keeps its own ns.Guide and ns.Pad; the code is installed once and
  one frame hands ADDON_LOADED, PLAYER_LOGIN and PLAYER_REGEN_DISABLED to every plugin's guide.
- Guide.Note also waits while Daylight UI's setup guide or tour is up; the note widens to fit its
  buttons (stacking them when they'd pass 620 px); the busy flag is set only once a note or tour is
  up.
- Hub: only plugins that joined count; a lone plugin keeps its own section.
- ErrorTag: errors in the library's own files also get "[GloweyLib <module>]".
- TipFallback: an error part way through a tooltip resets the running code's state.
- tests/: the same-MINOR, Hub and mixed-install checks (README, Checks).
- New shared services, each MINOR 1 (README, The shared services): Locale.lua (the text loader of
  the five Locales.lua), Text.lua (letters, widths, money, Guid, CharKey), Items.lua (item data,
  its event only while something waits), Settings.lua (the cached settings reader), AH.lua (one
  Auction House claim list, `_G.GloweyAHBusy` as before; Daylight UI's Auction House and the house
  key), Handover.lua (take and give back other addons' settings exactly; the ask-once question).
- tests/modcheck.py: each new module's behavior, beside a newer copy of itself, and its load cost.
- Notices.lua MINOR 1 (README, The shared services): Mastercraft is no longer supported (it was
  deemed predatory); with it loaded, one popup and one chat line once per login for the whole suite,
  in all seven languages. Handover's examples no longer name Mastercraft.
- Items: ITEM_DATA_LOAD_RESULT ends a wait too (a failed load calls fn(id, false) once), both
  events heard only while something waits; `Want(itemID, owner, fn, noRequest)` and `Wait(itemID,
  owner, fn)` for callers that ask the game at their own pace (Gear's parked rows).
- Handover: `restore = "always"` on a spec gives the kept value back whatever the setting is now
  (Addon Skins' hand-overs).
