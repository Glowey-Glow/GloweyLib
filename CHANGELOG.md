# GloweyLib changelog

Each module carries its own MINOR (the version that counts in game); the tag is the release the
plugins pin in their .pkgmeta.

## v1.1.0

- Guide.lua MINOR 4 (What's New tour): a news entry may carry `tour` (a list of steps, or `{ steps, start, finished }`). After an update the What's New note (same trigger: newsSeen behind, existing player, no fight, no other guide up) offers Start Tour and Okay when a listed version has a step that can run, else Okay and Retake Tour; the options' What's New row offers it for the latest three. Steps take `target` (lit; nothing visible after four looks 0.2 s apart, or `open` failing: left out silently, the count follows), `open`/`close` (aliases of enter/leave) and `when` (any tour, asked as it starts). A What's New tour never starts over another guide; skipped, its toast names What's New. The options are put back as they were by an explicit show or hide on Daylight UI's OptionsPanel (never a "/dui" toggle), after `finished` runs; options a step opened are closed at the end. Standalone: the Glowey settings window shown or hidden directly. A news line may be a function (keywords in the accent of the moment). Helpers: `Guide.OpenOption(pageId, key)` (Daylight UI's JumpTo flashes the row), `Guide.OptionRow(key, label)`, `Guide.FindText(root, label)`, `Guide.CloseOptions()`. tests: modcheck Guide_news_tour_offered, Guide_news_tour_only_with_steps, Guide_news_tour_esc_and_fight, Guide_news_tour_no_stacking, Guide_news_tour_options_restored.
- Guide.lua MINOR 2: a tour step's `key` field (a string, or a function returning one) is drawn under the card's text as a "key point" band: the card's full inner width, the warning ink (WARN) at 0.15 with a 1 px edge at 0.6, 8 px padding, the words in the VALUE ink at the "head" size. The card's height counts it; no pulse, no glow; the controller's stops don't change. `ns.Guide.KeyOf(step)`. Guide.lua MINOR 3: the Help card's descriptions and the welcome's Revert heading cut to the facts; W(new, old) keeps a language file's old line until it carries the new key.
- Clash.lua MINOR 2 to 4 (Overlaps window): every row ends with one short step naming only the buttons that row has, its buttons, command, key, job and who does it now in the game's gold (I.Pop / I.Btn, never inside the words): "Now: /kos runs Kill On Sight, not Glowey's Essentials.", "Press Use Polestar or Use Glowey's Essentials." A key held by another addon's own binding is named as the game's Key Bindings list names it, its owner guessed from a CLICK binding's button name (I.Guess). "Seen at Folder/File.lua:123" is a tooltip on the row's name ("Where It Was Seen"). Ignore is "Hide It", its undo "Show Again"; a hidden row keeps its first line only, without gold. The picked side's Use button is always Daylight UI's gradient, blue to pink, filled left to right like Daylight UI's picked chips. English names ending in "s" get no "'s" (I.F). Windows, not frames. The list's thumb is 4 px. Seven languages, with German, Spanish, Russian and Chinese wording fixes.
- Hub.lua MINOR 4: a description with a gold keyword also goes into the row's search words without its color codes, so Daylight UI's options search finds a phrase across a colored word.
- Host.lua MINOR 15 and 16: the shared thumb's grab is 16 px (GRIP_PAD 6 each side of a 4 px thumb; the settings window's thumb is 4 px too). The standalone look says addons and windows: "Glowey's Addons" (title, minimap tooltip, the game's addon menu and Options page), "Move Windows", "Click: Open Settings", "Right-click: Move Windows", "Drag: Move This Button"; the General page's descriptions cut to the facts, "/glowey lock" and "Glowey's Addons" in gold. `T(key, old)` shows the old key's line until a plugin's language files carry the new key.
- Update.lua MINOR 2 and 3: one gold line for all the plugins' news heard within 8 s (one C_Timer.After, no ticker), each named with its new version and the one installed ("Newer version: Glowey's Recipes 4.2.0 (you have 4.1.1). Update in CurseForge or WowUp."); the highest version heard wins; each plugin is still told once a session. Its words are the module's own, in seven languages; the plugins' old "A newer version is out (%s)..." line is no longer read.
- tests: modcheck Clash_steps_and_site, Clash_window (hidden rows carry no gold), Host_grip_size, Host_words_fall_back, Guide_key_point, Guide_words_fall_back, Update_one_line, Update_switch_off_and_language (each fails on the code before it); Clash_commands_and_keys checks the owner guess, the binding name and the possessive; hubcheck checks the plain search words; mixcheck counts the news by plugin and expects one line from the shared copies.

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
