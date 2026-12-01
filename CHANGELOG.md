# GloweyLib changelog

Each module carries its own MINOR (the version that counts in game); the tag is the release the
plugins pin in their .pkgmeta.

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
