-- Clash.lua: part of GloweyLib, embedded in Glowey's plugins (Libs\GloweyLib). Other addons that do
-- the same job as one of ours, claim our slash commands or keys, or move our frames: found at login
-- (and when an addon loads later), listed in one "Overlaps With Other Addons" window for the whole
-- suite, each with a choice, and told once in a login note when something new turns up.
--
-- The owner's rule for every overlap (memory: conflicts default to our side, recorded, revertible):
-- our side is the one suggested, nothing is switched before the player picks, every pick is kept
-- and can be changed back in the window. A plugin's own first-load questions (Gear's Overlap.lua,
-- Recipes' Professionally Lost window, Buff Manners' question) stay as they are: the window only
-- calls the same choices they make. Daylight UI's own login clash box (DaylightUI/Clashes.lua) is
-- left alone: nothing here reads or writes its records.
--
--   ns.Clash.Declare(owner, spec)    a job we do. spec:
--        id        a name, one per owner ("quickLoot")
--        label     what it is, in the plugin's own words (L["Quick Loot"])
--        page      the plugin's options page for it ("Open Our Settings": ns.Host.OpenOptions)
--        rivals    { { addon = folder name, name = shown when the addon has no Title,
--                      options = fn (opens its settings, from its read source; none: no button),
--                      handover = a GloweyLib Handover spec (Field / CVar / Dui: its switch, turned
--                      off with "Use <ours>" and back with "Use <theirs>") }, ... }
--        status    fn(addon) -> "ours" | "theirs" | "both" | "none": who does it now (default "both", or
--                  "ours" while a handover holds their switch)
--        use       fn(side, addon): the player picked "ours" or "theirs" (the plugin's own setting)
--        frames    { global names or frames } or fn() -> that list: frames other addons must not
--                  move (cursor-following frames don't belong here; protected ones are skipped)
--        slash     { SlashCmdList keys ("GLOWEYFISH") }: our commands, checked against everyone's
--        bindings  { binding names ("CLICK DaylightEssentialsHaloButton:LeftButton") }
--        check     fn() -> { { key = id part, kind = "key", addon, keyText, ... } }: a plugin's own
--                  finds (Fishing: Forever Fishing's fishing key the same as ours)
--   ns.Clash.Provide(owner, fn)      fn() -> ready-made rows { id, addon, label, ours (our side's
--        name), status, use(side), options, page } (Addon Skins' hand-overs, later)
--   ns.Clash.Open() / Toggle()       the window
--   ns.Clash.HookAll()               look for the declared frames again (a window built later: call
--                                    it once after building it; the window's Check Again does too)
--   ns.Clash.Items()                 every row found now (the window's list)
--   ns.ClashGroup()                  an options group for the plugin's first page (as UpdateGroup)
--
-- What is found:
--   rivals    a listed addon loaded (C_AddOns.IsAddOnLoaded; again on each later ADDON_LOADED)
--   commands  another SLASH_<KEY><n> global with the same text as one of ours, and which of the
--             two the chat box runs: hash_SlashCmdList[command] against ours (Blizzard_ChatFrameBase/
--             Shared/ChatFrameUtil.lua:809-833, ChatFrameEditBox.lua:269; SlashCmdList's entries move
--             into a proxy once imported, so _G's SLASH_ strings are what is read)
--   keys      a key of one of our bindings (GetBindingKey) that another action holds through an
--             override binding (GetBindingAction(key, true): Polestar_Options/UI/Profiles.lua:246)
--   touches   another addon moving, hiding, scaling, reparenting or fading one of our frames: a
--             hooksecurefunc on that frame's own methods only (never Daylight UI's or the game's:
--             DaylightUI/API.md), which reads the caller from debugstack (the technique Polestar's
--             Core/Init.lua:309 and Daylight UI's Core.lua:318 use: first "AddOns/<Folder>/" path).
--             Only the direct caller counts: one of ours (any folder named Daylight* or Glowey*:
--             Daylight UI's movers and fade, Addon Skins' docks, our own code answering another
--             addon's move), the game's (Blizzard_*, FrameXML, SharedXML: UIParent's management,
--             Escape) and code with no file (a macro) are let be. A frame's stack is read at most
--             BUDGET times a second (a fade or a glide calls SetAlpha / SetPoint every frame), never
--             in a fight, and a stack that is secret is dropped.
-- When: PLAYER_LOGIN (the frames hooked a frame later), the first PLAYER_ENTERING_WORLD, a first
-- look FIRST seconds after login and a last one at SECOND seconds (the commands read then: one pass
-- over _G), and ADDON_LOADED for addons loading later (a table lookup). No ticker, no OnUpdate.
-- The note: after the last look, once per login, only when a row not seen at an earlier login is
-- there (seen and ignored rows are kept per account, in every plugin's <Addon>DB.clash; picks in
-- the owning plugin's). It goes on a plugin's guide note (ns.Guide.Note: never over a welcome,
-- tour, Daylight UI's guide or another note), tried again GAP seconds later TRIES times, else one
-- chat line.
--
-- The window: Daylight UI's look with it (its API widgets), Glowey's or Blizzard Style without
-- (Host.lua's stand-ins, Host.Chrome); Escape, sounds and the controller through Host.Window; the
-- list's thumb drags (Host.Grip), the wheel and the right stick scroll it, a button the controller
-- reaches is scrolled into view. Text wraps; buttons are as wide as their words. No glow.
-- The library has no locale files: the words are below (I.TEXT), in the language the plugins'
-- Locales.lua picked (ns.LOCALE), else the game's; esMX reads esES, English for any other.
--
-- MINOR 2: every row ends with one plain step naming only the buttons it has (I.Next); a key held
-- by another addon's own binding names that binding as the Key Bindings list does and its owner
-- guessed from the button's name (I.Guess); where a frame was touched is a tooltip on the row's
-- name, not a line; English names ending in "s" take a bare "'" (I.F); Ignore reads "It's Fine,
-- Hide It" (the section "Hidden", its button "Show It Again"); a 4 px thumb.
-- Shared (MINOR 1): one global, _G.GloweyClash; the copy with the highest MINOR provides the code
-- (lib.impl), called at the time of each call. One frame for every plugin, made at the first
-- Declare. Nothing else at load.
-- luacheck: globals SlashCmdList
-- luacheck: read globals C_AddOns C_Timer CreateFrame UIParent GetTime GetLocale InCombatLockdown
-- luacheck: read globals IsLoggedIn hooksecurefunc debugstack geterrorhandler GetBindingKey
-- luacheck: read globals GetBindingAction GetBindingText DEFAULT_CHAT_FRAME UISpecialFrames CreateColor GameTooltip

local ADDON, ns = ...
local MINOR = 2

local lib = _G.GloweyClash
if type(lib) ~= "table" then
	lib = { minor = 0 }
	_G.GloweyClash = lib
end
lib.state = lib.state or {}

if (lib.minor or 0) < MINOR then
lib.minor = MINOR
lib.impl = (function()
	local S = lib.state
	S.owners = S.owners or {}          -- [addon] = the plugin's ns
	S.order = S.order or {}            -- the owners, in the order they bound
	S.features = S.features or {}      -- the declared jobs (each spec, with .owner)
	S.providers = S.providers or {}    -- { owner, fn }
	S.rivalSet = S.rivalSet or {}      -- [folder] = true: a listed rival
	S.touches = S.touches or {}        -- [id] = a touch row's record
	S.slashHits = S.slashHits or {}    -- [id] = a command row's record
	S.keyHits = S.keyHits or {}        -- [id] = a key row's record
	S.hooked = S.hooked or setmetatable({}, { __mode = "k" })   -- [frame] = its spec (false: skipped)
	S.budget = S.budget or setmetatable({}, { __mode = "k" })   -- [frame] = { t, n }
	local I = {}
	local EMPTY = {}

	I.FIRST = 4        -- s after login: the first look
	I.SECOND = 12      -- the last look, then the note
	I.GAP = 20         -- the note couldn't show: tried again this much later
	I.TRIES = 6        -- at most this many times
	I.BUDGET = 6       -- stacks read a second for one frame
	I.METHODS = { SetPoint = "moved", ClearAllPoints = "moved", SetParent = "parent", SetScale = "scaled",
		Hide = "hid", SetAlpha = "alpha" }
	I.VERBS = { "moved", "hid", "scaled", "parent", "alpha" }

	-- -----------------------------------------------------------------------------------------
	-- Words
	-- -----------------------------------------------------------------------------------------
	I.TEXT = {
		enUS = {
			TITLE = "Overlaps With Other Addons",
			INTRO = "Your other addons that do the same job as one of Glowey's addons, use the same command or key, or move their windows. Pick which addon does each job: Glowey's addon is suggested, nothing changes until you pick, and every pick can be changed back here.",
			EMPTY = "No other addon overlaps with Glowey's addons right now.",
			IGNORED = "Hidden",
			ANOTHER = "Another Addon",
			RIVAL = "Also does %s, a job %s does.",
			SLASH = "Also uses %s, the command for %s in %s.",
			SLASH_THEIRS = "Now: typing %s runs %s's command, not the one in %s.",
			SLASH_OURS = "Now: typing %s runs the one in %s; %s's never runs.",
			SLASH_EITHER = "Now: the game picks which one typing %s runs.",
			KEY = "Uses %s for %s. %s is also your key for %s in %s.",
			KEY_SAME = "Uses %s too, the same key as %s in %s.",
			TOUCH_moved = "Moves the %s window of %s.",
			TOUCH_hid = "Hides the %s window of %s.",
			TOUCH_scaled = "Changes the size of the %s window of %s.",
			TOUCH_parent = "Puts the %s window of %s inside one of its own.",
			TOUCH_alpha = "Changes how see-through the %s window of %s is.",
			NOW_OURS = "Now: %s does it.",
			NOW_THEIRS = "Now: %s does it.",
			NOW_NONE = "Now: neither does it.",
			NOW_BOTH = "Now: both do it.",
			USE = "Use %s",
			SETTINGS = "%s Settings",
			IGNORE = "It's Fine, Hide It",
			WATCH = "Show It Again",
			AGAIN = "Check Again",
			CLOSE = "Close",
			KEY_NONAME = "Uses %s for one of its own buttons. %s is also your key for %s in %s.",
			SITE_HEAD = "Where It Was Seen",
			SITE_FOR = "For a bug report to %s's author.",
			BTN = "%s",
			OWN = "%s's own settings",
			NEXT_PICK = "To pick one, press %s or %s.",
			NEXT_SWITCH = "To let %s do it instead, press %s.",
			NEXT_OFF = "To stop one, turn it off in %s or in %s, or press %s.",
			NEXT_ON = "To have one do it, turn it on in %s.",
			NEXT_NONE = "Nothing to do. Press %s to hide this row.",
			NEXT_KEY = "To stop it, give one of them another key in the game's Key Bindings, or press %s.",
			NEXT_KEY_SAME = "To fix it, pick another key in %s, or press %s.",
			NEXT_SLASH = "To reach %s, use %s, or press %s.",
			NEXT_TOUCH = "To stop it, turn this off in %s, or press %s.",
			NOTE_TITLE = "Addons That Overlap",
			NOTE_BODY = "Some of your addons do the same job as Glowey's addons, or move their windows:\n%s\nNothing has been changed. Pick who does each job in the Overlaps window (%s).",
			MORE = "and %d more",
			SHOW = "Show Overlaps",
			NOT_NOW = "Not Now",
			CHAT = "New overlaps with your other addons: %d. Type %s to see them.",
			FOUND = "Found now: %d (%s).",
			NONE = "None found right now.",
			WINDOW = "Overlaps Window",
			OPEN = "Show",
			DESC = "Lists your other addons that do the same job as Glowey's addons, use the same command or key, or move their windows, with a choice for each.",
			HELP = "other addons that overlap with Glowey's",
		},
		deDE = {
			TITLE = "Überschneidungen mit anderen Addons",
			INTRO = "Deine anderen Addons, die dieselbe Aufgabe wie eines von Glowey's Addons erledigen, denselben Befehl oder dieselbe Taste nutzen oder ihre Fenster bewegen. Wähle, welches Addon welche Aufgabe übernimmt: Glowey's Addon wird vorgeschlagen, nichts ändert sich, bevor du wählst, und jede Wahl lässt sich hier zurücknehmen.",
			EMPTY = "Im Moment überschneidet sich kein anderes Addon mit Glowey's Addons.",
			IGNORED = "Ausgeblendet",
			ANOTHER = "Ein anderes Addon",
			RIVAL = "Erledigt auch %s, eine Aufgabe von %s.",
			SLASH = "Nutzt auch %s, den Befehl für %s in %s.",
			SLASH_THEIRS = "Jetzt: %s führt den Befehl von %s aus, nicht den in %s.",
			SLASH_OURS = "Jetzt: %s führt den in %s aus; der von %s läuft nie.",
			SLASH_EITHER = "Jetzt: Welcher Befehl bei %s läuft, entscheidet das Spiel.",
			KEY = "Nutzt %s für %s. %s ist auch deine Taste für %s in %s.",
			KEY_SAME = "Nutzt ebenfalls %s, dieselbe Taste wie %s in %s.",
			TOUCH_moved = "Verschiebt das Fenster %s von %s.",
			TOUCH_hid = "Blendet das Fenster %s von %s aus.",
			TOUCH_scaled = "Ändert die Größe des Fensters %s von %s.",
			TOUCH_parent = "Legt das Fenster %s von %s in ein eigenes Fenster.",
			TOUCH_alpha = "Ändert die Durchsichtigkeit des Fensters %s von %s.",
			NOW_OURS = "Jetzt: %s erledigt es.",
			NOW_THEIRS = "Jetzt: %s erledigt es.",
			NOW_NONE = "Jetzt: keines erledigt es.",
			NOW_BOTH = "Jetzt: beide erledigen es.",
			USE = "%s nutzen",
			SETTINGS = "Einstellungen von %s",
			IGNORE = "Passt, ausblenden",
			WATCH = "Wieder zeigen",
			AGAIN = "Erneut prüfen",
			CLOSE = "Schließen",
			KEY_NONAME = "Nutzt %s für eine eigene Schaltfläche. %s ist auch deine Taste für %s in %s.",
			SITE_HEAD = "Wo es gesehen wurde",
			SITE_FOR = "Für eine Fehlermeldung an den Autor von %s.",
			BTN = "„%s“",
			OWN = "den eigenen Einstellungen von %s",
			NEXT_PICK = "Zum Wählen drücke %s oder %s.",
			NEXT_SWITCH = "Soll %s es stattdessen tun, drücke %s.",
			NEXT_OFF = "Um eines abzuschalten, schalte es in %s oder in %s ab, oder drücke %s.",
			NEXT_ON = "Damit eines es tut, schalte es in %s ein.",
			NEXT_NONE = "Nichts zu tun. Drücke %s, um diese Zeile auszublenden.",
			NEXT_KEY = "Um das zu beheben, gib einem der beiden in den Tastenbelegungen des Spiels eine andere Taste, oder drücke %s.",
			NEXT_KEY_SAME = "Um das zu beheben, wähle eine andere Taste in %s, oder drücke %s.",
			NEXT_SLASH = "Um %s zu erreichen, nutze %s, oder drücke %s.",
			NEXT_TOUCH = "Um das abzustellen, schalte es in %s ab, oder drücke %s.",
			NOTE_TITLE = "Addons, die sich überschneiden",
			NOTE_BODY = "Einige deiner Addons erledigen dieselbe Aufgabe wie Glowey's Addons oder verschieben ihre Fenster:\n%s\nEs wurde nichts geändert. Wähle im Fenster Überschneidungen (%s), wer welche Aufgabe übernimmt.",
			MORE = "und %d weitere",
			SHOW = "Überschneidungen zeigen",
			NOT_NOW = "Nicht jetzt",
			CHAT = "Neue Überschneidungen mit deinen anderen Addons: %d. Gib %s ein, um sie zu sehen.",
			FOUND = "Jetzt gefunden: %d (%s).",
			NONE = "Im Moment keine gefunden.",
			WINDOW = "Fenster Überschneidungen",
			OPEN = "Zeigen",
			DESC = "Listet deine anderen Addons, die dieselbe Aufgabe wie Glowey's Addons erledigen, denselben Befehl oder dieselbe Taste nutzen oder ihre Fenster bewegen, mit einer Wahl für jedes.",
			HELP = "andere Addons, die sich mit Glowey's überschneiden",
		},
		esES = {
			TITLE = "Coincidencias con otros addons",
			INTRO = "Tus otros addons que hacen el mismo trabajo que uno de los addons de Glowey, usan el mismo comando o tecla, o mueven sus ventanas. Elige qué addon hace cada trabajo: se sugiere el addon de Glowey, nada cambia hasta que eliges y cada elección se puede deshacer aquí.",
			EMPTY = "Ahora mismo ningún otro addon coincide con los addons de Glowey.",
			IGNORED = "Ocultos",
			ANOTHER = "Otro addon",
			RIVAL = "También hace %s, un trabajo que hace %s.",
			SLASH = "También usa %s, el comando de %s en %s.",
			SLASH_THEIRS = "Ahora: al escribir %s se ejecuta el comando de %s, no el de %s.",
			SLASH_OURS = "Ahora: al escribir %s se ejecuta el de %s; el de %s nunca se ejecuta.",
			SLASH_EITHER = "Ahora: el juego decide cuál se ejecuta al escribir %s.",
			KEY = "Usa %s para %s. %s también es tu tecla para %s en %s.",
			KEY_SAME = "También usa %s, la misma tecla que %s en %s.",
			TOUCH_moved = "Mueve la ventana %s de %s.",
			TOUCH_hid = "Oculta la ventana %s de %s.",
			TOUCH_scaled = "Cambia el tamaño de la ventana %s de %s.",
			TOUCH_parent = "Mete la ventana %s de %s dentro de una suya.",
			TOUCH_alpha = "Cambia la transparencia de la ventana %s de %s.",
			NOW_OURS = "Ahora: lo hace %s.",
			NOW_THEIRS = "Ahora: lo hace %s.",
			NOW_NONE = "Ahora: no lo hace ninguno.",
			NOW_BOTH = "Ahora: lo hacen los dos.",
			USE = "Usar %s",
			SETTINGS = "Ajustes de %s",
			IGNORE = "Está bien, ocultar",
			WATCH = "Mostrar de nuevo",
			AGAIN = "Comprobar de nuevo",
			CLOSE = "Cerrar",
			KEY_NONAME = "Usa %s para uno de sus propios botones. %s también es tu tecla para %s en %s.",
			SITE_HEAD = "Dónde se vio",
			SITE_FOR = "Para un informe de error al autor de %s.",
			BTN = "«%s»",
			OWN = "los ajustes propios de %s",
			NEXT_PICK = "Para elegir uno, pulsa %s o %s.",
			NEXT_SWITCH = "Para que lo haga %s, pulsa %s.",
			NEXT_OFF = "Para quitar uno, apágalo en %s o en %s, o pulsa %s.",
			NEXT_ON = "Para que uno lo haga, actívalo en %s.",
			NEXT_NONE = "No hay nada que hacer. Pulsa %s para ocultar esta fila.",
			NEXT_KEY = "Para arreglarlo, da a uno de los dos otra tecla en los atajos de teclado del juego, o pulsa %s.",
			NEXT_KEY_SAME = "Para arreglarlo, elige otra tecla en %s, o pulsa %s.",
			NEXT_SLASH = "Para llegar a %s, usa %s, o pulsa %s.",
			NEXT_TOUCH = "Para evitarlo, desactívalo en %s, o pulsa %s.",
			NOTE_TITLE = "Addons que coinciden",
			NOTE_BODY = "Algunos de tus addons hacen el mismo trabajo que los addons de Glowey o mueven sus ventanas:\n%s\nNo se ha cambiado nada. Elige quién hace cada trabajo en la ventana de coincidencias (%s).",
			MORE = "y %d más",
			SHOW = "Ver coincidencias",
			NOT_NOW = "Ahora no",
			CHAT = "Nuevas coincidencias con tus otros addons: %d. Escribe %s para verlas.",
			FOUND = "Encontradas ahora: %d (%s).",
			NONE = "Ninguna encontrada ahora mismo.",
			WINDOW = "Ventana de coincidencias",
			OPEN = "Ver",
			DESC = "Muestra tus otros addons que hacen el mismo trabajo que los addons de Glowey, usan el mismo comando o tecla, o mueven sus ventanas, con una elección para cada uno.",
			HELP = "otros addons que coinciden con los de Glowey",
		},
		frFR = {
			TITLE = "Chevauchements avec d'autres addons",
			INTRO = "Vos autres addons qui font le même travail qu'un des addons de Glowey, utilisent la même commande ou touche, ou déplacent leurs fenêtres. Choisissez quel addon fait chaque travail : l'addon de Glowey est suggéré, rien ne change avant votre choix, et chaque choix peut être annulé ici.",
			EMPTY = "Aucun autre addon ne chevauche les addons de Glowey pour le moment.",
			IGNORED = "Masqués",
			ANOTHER = "Un autre addon",
			RIVAL = "Fait aussi %s, un travail que fait %s.",
			SLASH = "Utilise aussi %s, la commande de %s dans %s.",
			SLASH_THEIRS = "Maintenant : taper %s lance la commande de %s, pas celle de %s.",
			SLASH_OURS = "Maintenant : taper %s lance celle de %s ; celle de %s ne se lance jamais.",
			SLASH_EITHER = "Maintenant : le jeu choisit laquelle est lancée en tapant %s.",
			KEY = "Utilise %s pour %s. %s est aussi votre touche pour %s dans %s.",
			KEY_SAME = "Utilise aussi %s, la même touche que %s dans %s.",
			TOUCH_moved = "Déplace la fenêtre %s de %s.",
			TOUCH_hid = "Masque la fenêtre %s de %s.",
			TOUCH_scaled = "Change la taille de la fenêtre %s de %s.",
			TOUCH_parent = "Place la fenêtre %s de %s dans une des siennes.",
			TOUCH_alpha = "Change la transparence de la fenêtre %s de %s.",
			NOW_OURS = "Maintenant : %s s'en charge.",
			NOW_THEIRS = "Maintenant : %s s'en charge.",
			NOW_NONE = "Maintenant : aucun ne s'en charge.",
			NOW_BOTH = "Maintenant : les deux s'en chargent.",
			USE = "Utiliser %s",
			SETTINGS = "Réglages de %s",
			IGNORE = "C'est bon, masquer",
			WATCH = "Afficher à nouveau",
			AGAIN = "Vérifier à nouveau",
			CLOSE = "Fermer",
			KEY_NONAME = "Utilise %s pour un de ses propres boutons. %s est aussi votre touche pour %s dans %s.",
			SITE_HEAD = "Où cela a été vu",
			SITE_FOR = "Pour un rapport de bug à l'auteur de %s.",
			BTN = "« %s »",
			OWN = "les réglages propres de %s",
			NEXT_PICK = "Pour en choisir un, appuyez sur %s ou %s.",
			NEXT_SWITCH = "Pour que %s s'en charge à la place, appuyez sur %s.",
			NEXT_OFF = "Pour en arrêter un, coupez-le dans %s ou dans %s, ou appuyez sur %s.",
			NEXT_ON = "Pour que l'un s'en charge, activez-le dans %s.",
			NEXT_NONE = "Rien à faire. Appuyez sur %s pour masquer cette ligne.",
			NEXT_KEY = "Pour l'éviter, donnez à l'un des deux une autre touche dans les raccourcis du jeu, ou appuyez sur %s.",
			NEXT_KEY_SAME = "Pour corriger, choisissez une autre touche dans %s, ou appuyez sur %s.",
			NEXT_SLASH = "Pour atteindre %s, utilisez %s, ou appuyez sur %s.",
			NEXT_TOUCH = "Pour l'éviter, désactivez cela dans %s, ou appuyez sur %s.",
			NOTE_TITLE = "Addons qui se chevauchent",
			NOTE_BODY = "Certains de vos addons font le même travail que les addons de Glowey, ou déplacent leurs fenêtres :\n%s\nRien n'a été changé. Choisissez qui fait chaque travail dans la fenêtre des chevauchements (%s).",
			MORE = "et %d de plus",
			SHOW = "Voir les chevauchements",
			NOT_NOW = "Pas maintenant",
			CHAT = "Nouveaux chevauchements avec vos autres addons : %d. Tapez %s pour les voir.",
			FOUND = "Trouvés maintenant : %d (%s).",
			NONE = "Aucun trouvé pour le moment.",
			WINDOW = "Fenêtre des chevauchements",
			OPEN = "Voir",
			DESC = "Liste vos autres addons qui font le même travail que les addons de Glowey, utilisent la même commande ou touche, ou déplacent leurs fenêtres, avec un choix pour chacun.",
			HELP = "autres addons qui chevauchent ceux de Glowey",
		},
		koKR = {
			TITLE = "다른 애드온과의 중복",
			INTRO = "Glowey 애드온과 같은 일을 하거나, 같은 명령어나 키를 쓰거나, 그 창을 움직이는 다른 애드온입니다. 각 일을 어느 애드온이 할지 고르세요. Glowey 애드온이 추천되며, 고르기 전에는 아무것도 바뀌지 않고, 모든 선택은 여기서 되돌릴 수 있습니다.",
			EMPTY = "지금은 Glowey 애드온과 겹치는 다른 애드온이 없습니다.",
			IGNORED = "숨김",
			ANOTHER = "다른 애드온",
			RIVAL = "%s도 합니다. %s에서 하는 일입니다.",
			SLASH = "%s 명령어도 씁니다. %s(%s)의 명령어입니다.",
			SLASH_THEIRS = "현재: %s 입력 시 %s의 명령어가 실행되고, %s의 명령어는 실행되지 않습니다.",
			SLASH_OURS = "현재: %s 입력 시 %s의 명령어가 실행되고, %s의 명령어는 실행되지 않습니다.",
			SLASH_EITHER = "현재: %s 입력 시 어느 쪽이 실행될지는 게임이 정합니다.",
			KEY = "%s 키를 %s에 씁니다. %s 키는 %s(%s)에 쓰는 키이기도 합니다.",
			KEY_SAME = "%s 키도 사용합니다. %s(%s)와 같은 키입니다.",
			TOUCH_moved = "%s 창(%s)을 움직입니다.",
			TOUCH_hid = "%s 창(%s)을 숨깁니다.",
			TOUCH_scaled = "%s 창(%s)의 크기를 바꿉니다.",
			TOUCH_parent = "%s 창(%s)을 자기 창 안에 넣습니다.",
			TOUCH_alpha = "%s 창(%s)의 투명도를 바꿉니다.",
			NOW_OURS = "현재: %s 담당",
			NOW_THEIRS = "현재: %s 담당",
			NOW_NONE = "현재: 둘 다 하지 않습니다.",
			NOW_BOTH = "현재: 둘 다 합니다.",
			USE = "%s 사용",
			SETTINGS = "%s 설정",
			IGNORE = "괜찮음, 숨기기",
			WATCH = "다시 보이기",
			AGAIN = "다시 확인",
			CLOSE = "닫기",
			KEY_NONAME = "%s 키를 자기 버튼에 씁니다. %s 키는 %s(%s)에 쓰는 키이기도 합니다.",
			SITE_HEAD = "발견 위치",
			SITE_FOR = "%s 제작자에게 버그를 알릴 때 쓰세요.",
			BTN = "'%s'",
			OWN = "%s 자체 설정",
			NEXT_PICK = "하나를 고르려면 %s 또는 %s을(를) 누르세요.",
			NEXT_SWITCH = "%s에게 맡기려면 %s을(를) 누르세요.",
			NEXT_OFF = "하나를 끄려면 %s 또는 %s에서 끄거나, %s을(를) 누르세요.",
			NEXT_ON = "하나가 하게 하려면 %s에서 켜세요.",
			NEXT_NONE = "할 일이 없습니다. 이 줄을 숨기려면 %s을(를) 누르세요.",
			NEXT_KEY = "해결하려면 게임의 단축키 설정에서 둘 중 하나에 다른 키를 주거나, %s을(를) 누르세요.",
			NEXT_KEY_SAME = "해결하려면 %s에서 다른 키를 고르거나, %s을(를) 누르세요.",
			NEXT_SLASH = "%s에 가려면 %s을(를) 쓰거나, %s을(를) 누르세요.",
			NEXT_TOUCH = "막으려면 %s에서 이것을 끄거나, %s을(를) 누르세요.",
			NOTE_TITLE = "겹치는 애드온",
			NOTE_BODY = "일부 애드온이 Glowey 애드온과 같은 일을 하거나 그 창을 움직입니다:\n%s\n아무것도 바뀌지 않았습니다. 중복 창(%s)에서 각 일을 누가 할지 고르세요.",
			MORE = "외 %d개",
			SHOW = "중복 보기",
			NOT_NOW = "나중에",
			CHAT = "다른 애드온과의 새 중복: %d개. 보려면 %s 입력",
			FOUND = "현재 발견: %d개 (%s)",
			NONE = "지금은 발견된 것이 없습니다.",
			WINDOW = "중복 창",
			OPEN = "보기",
			DESC = "Glowey 애드온과 같은 일을 하거나, 같은 명령어나 키를 쓰거나, 그 창을 움직이는 다른 애드온을 각각 선택할 수 있게 보여줍니다.",
			HELP = "Glowey 애드온과 겹치는 다른 애드온",
		},
		ruRU = {
			TITLE = "Пересечения с другими аддонами",
			INTRO = "Ваши другие аддоны, которые делают то же, что и один из аддонов Glowey, используют ту же команду или клавишу или двигают их окна. Выберите, какой аддон делает каждую работу: предлагается аддон Glowey, ничего не меняется, пока вы не выберете, и любой выбор можно отменить здесь.",
			EMPTY = "Сейчас ни один другой аддон не пересекается с аддонами Glowey.",
			IGNORED = "Скрытые",
			ANOTHER = "Другой аддон",
			RIVAL = "Тоже делает %s — это работа %s.",
			SLASH = "Тоже использует %s — команду для «%s» в %s.",
			SLASH_THEIRS = "Сейчас: ввод %s выполняет команду %s, а не команду из %s.",
			SLASH_OURS = "Сейчас: ввод %s выполняет команду из %s; команда %s не выполняется никогда.",
			SLASH_EITHER = "Сейчас: какая команда выполнится при вводе %s, решает игра.",
			KEY = "Использует %s для «%s». %s — это и ваша клавиша для «%s» в %s.",
			KEY_SAME = "Тоже использует %s, ту же клавишу, что %s в %s.",
			TOUCH_moved = "Двигает окно %s аддона %s.",
			TOUCH_hid = "Скрывает окно %s аддона %s.",
			TOUCH_scaled = "Меняет размер окна %s аддона %s.",
			TOUCH_parent = "Помещает окно %s аддона %s в своё окно.",
			TOUCH_alpha = "Меняет прозрачность окна %s аддона %s.",
			NOW_OURS = "Сейчас: это делает %s.",
			NOW_THEIRS = "Сейчас: это делает %s.",
			NOW_NONE = "Сейчас: этого не делает ни один.",
			NOW_BOTH = "Сейчас: это делают оба.",
			USE = "Использовать %s",
			SETTINGS = "Настройки %s",
			IGNORE = "Всё в порядке, скрыть",
			WATCH = "Показать снова",
			AGAIN = "Проверить снова",
			CLOSE = "Закрыть",
			KEY_NONAME = "Использует %s для одной из своих кнопок. %s — это и ваша клавиша для «%s» в %s.",
			SITE_HEAD = "Где замечено",
			SITE_FOR = "Для сообщения об ошибке автору %s.",
			BTN = "«%s»",
			OWN = "собственных настройках %s",
			NEXT_PICK = "Чтобы выбрать, нажмите %s или %s.",
			NEXT_SWITCH = "Чтобы это делал %s, нажмите %s.",
			NEXT_OFF = "Чтобы выключить одно, выключите его в %s или в %s либо нажмите %s.",
			NEXT_ON = "Чтобы это делало одно из них, включите его в %s.",
			NEXT_NONE = "Делать ничего не нужно. Нажмите %s, чтобы скрыть эту строку.",
			NEXT_KEY = "Чтобы исправить, назначьте одному из них другую клавишу в настройках клавиш игры либо нажмите %s.",
			NEXT_KEY_SAME = "Чтобы исправить, выберите другую клавишу в %s либо нажмите %s.",
			NEXT_SLASH = "Чтобы попасть в «%s», используйте %s либо нажмите %s.",
			NEXT_TOUCH = "Чтобы это прекратить, выключите это в %s либо нажмите %s.",
			NOTE_TITLE = "Пересекающиеся аддоны",
			NOTE_BODY = "Некоторые ваши аддоны делают то же, что и аддоны Glowey, или двигают их окна:\n%s\nНичего не изменено. Выберите, кто делает каждую работу, в окне пересечений (%s).",
			MORE = "и ещё %d",
			SHOW = "Показать пересечения",
			NOT_NOW = "Не сейчас",
			CHAT = "Новые пересечения с вашими аддонами: %d. Введите %s, чтобы их увидеть.",
			FOUND = "Найдено сейчас: %d (%s).",
			NONE = "Сейчас ничего не найдено.",
			WINDOW = "Окно пересечений",
			OPEN = "Показать",
			DESC = "Показывает ваши другие аддоны, которые делают то же, что и аддоны Glowey, используют ту же команду или клавишу или двигают их окна, с выбором для каждого.",
			HELP = "другие аддоны, пересекающиеся с аддонами Glowey",
		},
		zhCN = {
			TITLE = "与其他插件的重叠",
			INTRO = "你的其他插件中，与 Glowey 插件做同样的事、使用相同命令或按键、或移动其窗口的插件。为每项工作选择由哪个插件来做：推荐 Glowey 的插件，选择之前不会改变任何东西，每个选择都可以在这里改回来。",
			EMPTY = "目前没有其他插件与 Glowey 的插件重叠。",
			IGNORED = "已隐藏",
			ANOTHER = "其他插件",
			RIVAL = "也在做 %s，这是 %s 做的事。",
			SLASH = "也使用 %s，这是 %s（%s）的命令。",
			SLASH_THEIRS = "现在：输入 %s 会运行 %s 的命令，而不是 %s 中的。",
			SLASH_OURS = "现在：输入 %s 会运行 %s 中的命令；%s 的永远不会运行。",
			SLASH_EITHER = "现在：输入 %s 时运行哪一个由游戏决定。",
			KEY = "把 %s 用于“%s”。%s 也是你用于“%s”（%s）的按键。",
			KEY_SAME = "也使用 %s，与 %s（%s）相同的按键。",
			TOUCH_moved = "移动 %s 窗口（%s）。",
			TOUCH_hid = "隐藏 %s 窗口（%s）。",
			TOUCH_scaled = "改变 %s 窗口（%s）的大小。",
			TOUCH_parent = "把 %s 窗口（%s）放进它自己的窗口。",
			TOUCH_alpha = "改变 %s 窗口（%s）的透明度。",
			NOW_OURS = "现在：由 %s 负责。",
			NOW_THEIRS = "现在：由 %s 负责。",
			NOW_NONE = "现在：两者都没有在做。",
			NOW_BOTH = "现在：两者都在做。",
			USE = "使用%s",
			SETTINGS = "%s设置",
			IGNORE = "没问题，隐藏",
			WATCH = "重新显示",
			AGAIN = "重新检查",
			CLOSE = "关闭",
			KEY_NONAME = "把 %s 用于它自己的一个按钮。%s 也是你用于“%s”（%s）的按键。",
			SITE_HEAD = "发现位置",
			SITE_FOR = "用于向 %s 的作者报告错误。",
			BTN = "“%s”",
			OWN = "%s自己的设置",
			NEXT_PICK = "要选一个，请按%s或%s。",
			NEXT_SWITCH = "要改由 %s 来做，请按%s。",
			NEXT_OFF = "要停掉一个，请在%s或%s中关闭它，或按%s。",
			NEXT_ON = "要让其中一个来做，请在%s中打开它。",
			NEXT_NONE = "无需操作。按%s可隐藏此行。",
			NEXT_KEY = "要解决，请在游戏的按键设置中给其中一个换个按键，或按%s。",
			NEXT_KEY_SAME = "要解决，请在%s中选另一个按键，或按%s。",
			NEXT_SLASH = "要使用 %s，请用%s，或按%s。",
			NEXT_TOUCH = "要阻止它，请在%s中关闭此项，或按%s。",
			NOTE_TITLE = "重叠的插件",
			NOTE_BODY = "你的一些插件与 Glowey 的插件做同样的事，或移动了它们的窗口：\n%s\n没有做任何改动。请在重叠窗口（%s）中选择每项工作由谁来做。",
			MORE = "还有 %d 个",
			SHOW = "查看重叠",
			NOT_NOW = "稍后",
			CHAT = "与你其他插件的新重叠：%d 个。输入 %s 查看。",
			FOUND = "目前发现：%d 个（%s）。",
			NONE = "目前没有发现。",
			WINDOW = "重叠窗口",
			OPEN = "查看",
			DESC = "列出与 Glowey 插件做同样的事、使用相同命令或按键、或移动其窗口的其他插件，并可为每个做出选择。",
			HELP = "与 Glowey 插件重叠的其他插件",
		},
	}

	local function Secret(v)
		local f = rawget(_G, "issecretvalue")
		return f ~= nil and f(v) and true or false
	end

	local function Report(err)
		if geterrorhandler then geterrorhandler()(err) end
	end

	local function Safe(fn, ...)
		if type(fn) ~= "function" then return false end
		local ok, a, b = pcall(fn, ...)
		if not ok then
			Report(a)
			return false
		end
		return true, a, b
	end

	function I.Lang()
		local loc
		for _, a in ipairs(S.order) do
			local p = S.owners[a]
			if type(p) == "table" and type(p.LOCALE) == "string" then
				loc = p.LOCALE
				break
			end
		end
		if not loc and type(GetLocale) == "function" then
			local ok, c = pcall(GetLocale)
			loc = ok and c or nil
		end
		if loc == "esMX" then loc = "esES" elseif loc == "enGB" then loc = "enUS" end
		return I.TEXT[loc] and loc or "enUS"
	end

	function I.T(key)
		local t = I.TEXT[I.Lang()]
		local v = t and t[key]
		if type(v) ~= "string" then v = I.TEXT.enUS[key] end
		return v or key
	end
	local T = I.T

	-- T(key):format(...), but in English a name ending in "s" takes a bare "'" where the line glues
	-- "'s" onto it ("Glowey's Essentials' own settings", never "Essentials's"). Only %s and %d.
	function I.F(key, ...)
		local fmt, args, n = T(key), { ... }, 0
		local english = I.Lang() == "enUS"
		local out, i = {}, 1
		while true do
			local a = fmt:find("%", i, true)
			if not a then
				out[#out + 1] = fmt:sub(i)
				break
			end
			out[#out + 1] = fmt:sub(i, a - 1)
			local c = fmt:sub(a + 1, a + 1)
			i = a + 2
			if c == "%" then
				out[#out + 1] = "%"
			else
				n = n + 1
				local v = args[n]
				v = (c == "d") and tostring(math.floor(tonumber(v) or 0)) or tostring(v)
				if english and fmt:sub(i, i + 1) == "'s" and v:sub(-1) == "s" then
					out[#out + 1] = v .. "'"
					i = i + 2
				else
					out[#out + 1] = v
				end
			end
		end
		return table.concat(out)
	end
	local F = I.F

	-- -----------------------------------------------------------------------------------------
	-- Who's who
	-- -----------------------------------------------------------------------------------------
	local function Meta(addon, field)
		local A = C_AddOns
		local get = type(A) == "table" and A.GetAddOnMetadata
		if type(get) ~= "function" then return nil end
		local ok, v = pcall(get, addon, field)
		return ok and type(v) == "string" and v ~= "" and v or nil
	end

	function I.Loaded(addon)
		local A = C_AddOns
		if type(A) ~= "table" or type(A.IsAddOnLoaded) ~= "function" then return false end
		local ok, on = pcall(A.IsAddOnLoaded, addon)
		return ok and on and true or false
	end

	-- An addon's name as its .toc shows it, without colors or the "(DaylightUI Plugin)" tag.
	function I.Title(addon, fallback)
		local t = Meta(addon, "Title") or fallback or addon
		t = tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s*%(DaylightUI Plugin%)", "")
		return t
	end

	-- One of ours: the suite, Daylight UI and its parts (a folder named Daylight* or Glowey*).
	function I.Ours(folder)
		if type(folder) ~= "string" then return false end
		return S.owners[folder] ~= nil or folder:find("^Daylight") ~= nil or folder:find("^Glowey") ~= nil
	end

	function I.Bind(owner, pns)
		if type(owner) ~= "string" or type(pns) ~= "table" then return end
		if not S.owners[owner] then S.order[#S.order + 1] = owner end
		S.owners[owner] = pns
	end

	-- The plugin's records: <Owner>DB.clash = { seen = {}, ignored = {}, picks = {} }. Made only once
	-- logged in (the saved variables are in by then).
	function I.Store(owner)
		if type(owner) ~= "string" then return nil end
		local name = owner .. "DB"
		local db = rawget(_G, name)
		if type(db) ~= "table" then
			if not S.loggedIn then return nil end
			db = {}
			_G[name] = db
		end
		local c = db.clash
		if type(c) ~= "table" then
			c = {}
			db.clash = c
		end
		for _, k in ipairs({ "seen", "ignored", "picks" }) do
			if type(c[k]) ~= "table" then c[k] = {} end
		end
		return c
	end

	-- Seen and ignored rows are the account's, whichever plugins are on: read from all, written to all.
	function I.Marked(field, id)
		for _, owner in ipairs(S.order) do
			local st = I.Store(owner)
			if st and st[field][id] then return true end
		end
		return false
	end
	function I.Mark(field, id, on)
		for _, owner in ipairs(S.order) do
			local st = I.Store(owner)
			if st then st[field][id] = on and true or nil end
		end
	end

	-- -----------------------------------------------------------------------------------------
	-- Declaring
	-- -----------------------------------------------------------------------------------------
	function I.Declare(owner, spec)
		if type(owner) ~= "string" or type(spec) ~= "table" or type(spec.id) ~= "string" then return false end
		spec.owner = owner
		local put = false
		for i, d in ipairs(S.features) do
			if d.owner == owner and d.id == spec.id then
				S.features[i] = spec
				put = true
				break
			end
		end
		if not put then S.features[#S.features + 1] = spec end
		for _, r in ipairs(type(spec.rivals) == "table" and spec.rivals or EMPTY) do
			if type(r) == "table" and type(r.addon) == "string" then S.rivalSet[r.addon] = true end
		end
		I.Start()
		return true
	end

	function I.Provide(owner, fn)
		if type(owner) ~= "string" or type(fn) ~= "function" then return false end
		for _, p in ipairs(S.providers) do
			if p.owner == owner then
				p.fn = fn
				return true
			end
		end
		S.providers[#S.providers + 1] = { owner = owner, fn = fn }
		I.Start()
		return true
	end

	-- -----------------------------------------------------------------------------------------
	-- Touches: our frames moved by someone else
	-- -----------------------------------------------------------------------------------------
	local function Fighting()
		return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
	end
	I.Fighting = Fighting

	-- The direct caller of a frame method: its addon folder and "Folder/file.lua:line", or nil when
	-- it was ours, the game's, code without a file, or the stack can't be read.
	function I.Caller()
		local ds = rawget(_G, "debugstack")
		if type(ds) ~= "function" then return nil end
		local ok, stack = pcall(ds, 2, 14, 0)
		if not ok or Secret(stack) or type(stack) ~= "string" then return nil end
		for line in stack:gmatch("[^\n]+") do
			local skip = line:find("GloweyLib[/\\]Clash%.lua") or line:find("^%s*%[C%]") or line:find("^%s*%(tail call%)")
				or line:find("^%s*%.%.%.")
			if not skip then
				if line:find("^%s*%[string") then return nil end
				local folder = line:match("AddOns[/\\]([^/\\\"%]:]+)[/\\]")
				if folder then
					if I.Ours(folder) or folder:find("^Blizzard_") then return nil end
					local file = line:match("AddOns[/\\]([^:\"%]\n]-%.lua)")
					local at = line:match("%.lua\"?%]?:(%d+)")
					return folder, file and (file:gsub("\\", "/") .. (at and (":" .. at) or "")) or nil
				end
				-- (FrameXML, SharedXML and anything else of the game's.)
				return nil
			end
		end
		return nil
	end

	function I.Touched(frame, method)
		if Fighting() then return end
		local d = S.hooked[frame]
		if not d then return end
		local now = type(GetTime) == "function" and GetTime() or 0
		local b = S.budget[frame]
		if not b or now - b.t >= 1 then
			b = { t = now, n = 0 }
			S.budget[frame] = b
		end
		if b.n >= I.BUDGET then return end
		b.n = b.n + 1
		local folder, site = I.Caller()
		if not folder then return end
		local verb = I.METHODS[method] or "moved"
		local id = "touch:" .. d.owner .. ":" .. d.id .. ":" .. folder .. ":" .. verb
		local t = S.touches[id]
		if t then
			t.n = t.n + 1
			return
		end
		S.touches[id] = { id = id, kind = "touch", owner = d.owner, feature = d, addon = folder, verb = verb, site = site, n = 1 }
		I.Changed()
	end

	function I.Watch(frame, d)
		if type(frame) ~= "table" or S.hooked[frame] ~= nil or type(frame.GetObjectType) ~= "function" then return end
		if type(hooksecurefunc) ~= "function" or Fighting() then return end
		-- (A protected frame, or one we can't tell: left alone.)
		local okP, prot = pcall(frame.IsProtected, frame)
		if not okP or Secret(prot) or prot then
			S.hooked[frame] = false
			return
		end
		S.hooked[frame] = d
		for method in pairs(I.METHODS) do
			if type(frame[method]) == "function" then
				hooksecurefunc(frame, method, function(self) lib.impl.Touched(self, method) end)
			end
		end
	end

	function I.HookAll()
		for _, d in ipairs(S.features) do
			local list = d.frames
			if type(list) == "function" then
				local ok, got = pcall(list)
				list = ok and got or nil
			end
			for _, f in ipairs(type(list) == "table" and list or EMPTY) do
				if type(f) == "string" then f = rawget(_G, f) end
				I.Watch(f, d)
			end
		end
	end

	-- -----------------------------------------------------------------------------------------
	-- Commands and keys
	-- -----------------------------------------------------------------------------------------
	-- The loaded addon a SlashCmdList key most likely belongs to (its letters in the folder's name,
	-- or the other way round), or nil.
	function I.Guess(key)
		local A = C_AddOns
		if type(key) ~= "string" or type(A) ~= "table" or type(A.GetNumAddOns) ~= "function" or type(A.GetAddOnInfo) ~= "function" then
			return nil
		end
		local ok, n = pcall(A.GetNumAddOns)
		if not ok or type(n) ~= "number" then return nil end
		local k = key:upper():gsub("[^%w]", "")
		local best, bestLen = nil, 0
		for i = 1, n do
			local okI, name = pcall(A.GetAddOnInfo, i)
			if okI and type(name) == "string" and not I.Ours(name) and I.Loaded(name) then
				local f = name:upper():gsub("[^%w]", "")
				if #f >= 4 and (k:find(f, 1, true) or f:find(k, 1, true)) and #f > bestLen then
					best, bestLen = name, #f
				end
			end
		end
		return best
	end

	-- Which one the chat box runs: "ours", "theirs", or nil while the game hasn't sorted them yet.
	-- A command added since the chat box last read the list still sits in SlashCmdList itself (the
	-- read moves each entry into its proxy and empties the list); the next command typed writes it
	-- into hash_SlashCmdList over whatever was there (Blizzard_ChatFrameBase/Shared/ChatFrameUtil.lua
	-- ImportListToHash, ChatFrameSetup.lua AddListProxyTable). Both waiting: the game's pairs()
	-- order picks, which can't be told here.
	function I.SlashWinner(cmd, ourKey, otherKey)
		local list = type(SlashCmdList) == "table" and SlashCmdList or nil
		if not list then return nil end
		local ourNew = ourKey ~= nil and rawget(list, ourKey) ~= nil
		local theirNew = otherKey ~= nil and rawget(list, otherKey) ~= nil
		if ourNew and theirNew then return nil end
		if theirNew then return "theirs" end
		if ourNew then return "ours" end
		local hash = rawget(_G, "hash_SlashCmdList")
		local fn = type(hash) == "table" and hash[cmd:upper()] or nil
		if fn == nil then return nil end
		return fn == list[ourKey] and "ours" or "theirs"
	end

	function I.ScanSlash()
		local mine, ourKeys = {}, {}
		for _, d in ipairs(S.features) do
			for _, k in ipairs(type(d.slash) == "table" and d.slash or EMPTY) do
				ourKeys[k] = true
				local i = 1
				local v = rawget(_G, "SLASH_" .. k .. i)
				while type(v) == "string" do
					local up = v:upper()
					if not mine[up] then mine[up] = { key = k, feature = d, cmd = v:lower() } end
					i = i + 1
					v = rawget(_G, "SLASH_" .. k .. i)
				end
			end
		end
		local hits = {}
		if next(mine) then
			for name, v in pairs(_G) do
				if type(name) == "string" and type(v) == "string" and name:sub(1, 6) == "SLASH_" then
					local m = mine[v:upper()]
					local key = m and name:match("^SLASH_(.-)%d+$")
					if key and not ourKeys[key] and not key:find("^GLOWEY") and not key:find("^DAYLIGHT") then
						local id = "slash:" .. m.cmd .. ":" .. key
						hits[id] = { id = id, kind = "slash", owner = m.feature.owner, feature = m.feature, cmd = m.cmd,
							otherKey = key, addon = I.Guess(key), ourKey = m.key }
					end
				end
			end
		end
		S.slashHits = hits
	end

	local function OurAction(act)
		if act:find("^CLICK Daylight") or act:find("^CLICK Glowey") then return true end
		for _, d in ipairs(S.features) do
			for _, b in ipairs(type(d.bindings) == "table" and d.bindings or EMPTY) do
				if b == act then return true end
			end
		end
		return false
	end

	function I.ScanKeys()
		local hits = {}
		if type(GetBindingKey) == "function" and type(GetBindingAction) == "function" then
			for _, d in ipairs(S.features) do
				for _, action in ipairs(type(d.bindings) == "table" and d.bindings or EMPTY) do
					local keys = { pcall(GetBindingKey, action) }
					for i = 2, #keys do
						local key = keys[i]
						if type(key) == "string" and key ~= "" then
							local ok, act = pcall(GetBindingAction, key, true)
							if ok and type(act) == "string" and act ~= "" and act ~= action and not OurAction(act) then
								local id = "key:" .. key .. ":" .. action
								-- (Whose it is, guessed from a button's name: "CLICK PolestarQuestItemButton:
								-- LeftButton" finds Polestar, as commands do from their keys.)
								local button = act:match("^CLICK ([^:]+)")
								hits[id] = { id = id, kind = "key", owner = d.owner, feature = d, key = key, action = action, other = act,
									addon = button and I.Guess(button) or nil }
							end
						end
					end
				end
			end
		end
		S.keyHits = hits
	end

	function I.KeyText(key)
		if type(GetBindingText) == "function" then
			local ok, t = pcall(GetBindingText, key)
			if ok and type(t) == "string" and t ~= "" then return t end
		end
		return tostring(key)
	end

	-- -----------------------------------------------------------------------------------------
	-- The rows
	-- -----------------------------------------------------------------------------------------
	local function Handover()
		local h = rawget(_G, "GloweyHandover")
		return type(h) == "table" and type(h.api) == "table" and h.api or nil
	end

	local function HandKey(d, r) return "clash:" .. d.id .. ":" .. r.addon end

	function I.Status(d, r)
		if type(d.status) == "function" then
			local ok, s = pcall(d.status, r.addon)
			if ok and (s == "ours" or s == "theirs" or s == "both" or s == "none") then return s end
		end
		local H = Handover()
		if r.handover and H and H.Taken(d.owner, HandKey(d, r)) then return "ours" end
		return "both"
	end

	-- What opens the other addon's own settings: only a rival's own options(), from that addon's
	-- read source. Its .toc's AddonCompartmentFunc is not taken for it: the game's addon menu calls
	-- it (Blizzard_Minimap/Mainline/AddonCompartment.lua:106-126), but what it does is the addon's
	-- choice (Polestar's left click hides Polestar: Polestar/Maps/MinimapButton.lua:148-153).
	function I.Opener(addon, r)
		if type(r) == "table" and type(r.options) == "function" and I.Loaded(addon) then return r.options end
		return nil
	end

	local function Add(out, row)
		row.ignored = I.Marked("ignored", row.id)
		out[#out + 1] = row
	end

	function I.Items()
		local out = {}
		for _, d in ipairs(S.features) do
			for _, r in ipairs(type(d.rivals) == "table" and d.rivals or EMPTY) do
				if type(r) == "table" and type(r.addon) == "string" and I.Loaded(r.addon) then
					Add(out, { id = "rival:" .. d.owner .. ":" .. d.id .. ":" .. r.addon, kind = "rival", owner = d.owner,
						feature = d, rival = r, addon = r.addon, status = I.Status(d, r),
						canUse = type(d.use) == "function" or r.handover ~= nil })
				end
			end
			if type(d.check) == "function" then
				local ok, extra = pcall(d.check)
				if not ok then Report(extra) end
				for i, e in ipairs(ok and type(extra) == "table" and extra or EMPTY) do
					if type(e) == "table" then
						e.id = "check:" .. d.owner .. ":" .. d.id .. ":" .. tostring(e.key or i)
						e.kind = e.kind or "key"
						e.owner, e.feature = d.owner, d
						Add(out, e)
					end
				end
			end
		end
		for _, h in pairs(S.slashHits) do Add(out, h) end
		for _, h in pairs(S.keyHits) do Add(out, h) end
		for _, t in pairs(S.touches) do Add(out, t) end
		for _, p in ipairs(S.providers) do
			local ok, rows = pcall(p.fn)
			if not ok then Report(rows) end
			for i, e in ipairs(ok and type(rows) == "table" and rows or EMPTY) do
				if type(e) == "table" then
					e.id = "p:" .. p.owner .. ":" .. tostring(e.id or i)
					e.kind, e.owner = "provided", p.owner
					e.canUse = type(e.use) == "function"
					Add(out, e)
				end
			end
		end
		for _, e in ipairs(out) do
			e.title = e.addon and I.Title(e.addon, e.rival and e.rival.name or e.name) or T("ANOTHER")
		end
		table.sort(out, function(a, b)
			if a.ignored ~= b.ignored then return not a.ignored end
			if a.title ~= b.title then return a.title < b.title end
			return a.id < b.id
		end)
		return out
	end

	-- A binding's name in the game's Key Bindings list (BINDING_NAME_<action>), or nil.
	function I.BindingName(action)
		if type(action) ~= "string" then return nil end
		local v = rawget(_G, "BINDING_NAME_" .. action)
		if Secret(v) or type(v) ~= "string" or v == "" then return nil end
		return v
	end

	-- The buttons a row shows, as I.Actions makes them: our Settings, their Settings.
	function I.HasOurSettings(e)
		local page = (e.feature and e.feature.page) or e.page
		local p = S.owners[e.owner]
		return page ~= nil and type(p) == "table" and type(p.Host) == "table" and type(p.Host.OpenOptions) == "function"
	end

	-- Where a side's settings are, for a step line: its Settings button on this row when there is
	-- one ("Polestar Settings"), else "<name>'s own settings" (no button named that isn't there).
	function I.Place(name, button)
		if button then return F("BTN", T("SETTINGS"):format(name)) end
		return F("OWN", name)
	end

	-- The one step for the row: what to do about it, naming only the buttons it has (MINOR 2).
	function I.Next(e, ours, them)
		local ignore = F("BTN", T("IGNORE"))
		local ourPlace = I.Place(ours, I.HasOurSettings(e))
		if e.kind == "rival" or e.kind == "provided" then
			if e.canUse then
				if e.status == "ours" then return F("NEXT_SWITCH", them, F("BTN", T("USE"):format(them))) end
				if e.status == "theirs" then return F("NEXT_SWITCH", ours, F("BTN", T("USE"):format(ours))) end
				return F("NEXT_PICK", F("BTN", T("USE"):format(ours)), F("BTN", T("USE"):format(them)))
			end
			if e.status == "ours" or e.status == "theirs" then return F("NEXT_NONE", ignore) end
			if e.status == "none" then return F("NEXT_ON", ourPlace) end
			local theirPlace = I.Place(them, I.Opener(e.addon, e.rival or e) ~= nil)
			return F("NEXT_OFF", theirPlace, ourPlace, ignore)
		elseif e.kind == "slash" then
			local d = e.feature
			return F("NEXT_SLASH", (d and d.label) or e.label or ours, ourPlace, ignore)
		elseif e.kind == "key" and e.action then
			return F("NEXT_KEY", ignore)
		elseif e.kind == "key" then
			return F("NEXT_KEY_SAME", ourPlace, ignore)
		elseif e.kind == "touch" then
			return F("NEXT_TOUCH", I.Place(them, I.Opener(e.addon, e) ~= nil), ignore)
		end
		return nil
	end

	-- The sentences of a row: what it does, who does it now, what to do (MINOR 2), and where it was
	-- seen (a file and line, for the tooltip on the row's name: never a line of its own).
	function I.Words(e)
		local d = e.feature
		local label = (d and d.label) or e.label or "?"
		local ours = e.ours or I.Title(e.owner)
		local them = e.title or e.addon or T("ANOTHER")
		local what, now, site
		if e.kind == "rival" or e.kind == "provided" then
			what = F("RIVAL", label, ours)
		elseif e.kind == "slash" then
			what = F("SLASH", e.cmd, label, ours)
			local win = I.SlashWinner(e.cmd, e.ourKey, e.otherKey)
			now = (win == "theirs" and F("SLASH_THEIRS", e.cmd, them, ours))
				or (win == "ours" and F("SLASH_OURS", e.cmd, ours, them)) or F("SLASH_EITHER", e.cmd)
		elseif e.kind == "key" and e.action then
			-- (The title names the addon; the line names its binding as the Key Bindings list does,
			-- never the game's inside name for it.)
			local key = I.KeyText(e.key)
			local mine = I.BindingName(e.action) or label
			local theirs = I.BindingName(e.other)
			if theirs then
				what = F("KEY", key, theirs, key, mine, ours)
			else
				what = F("KEY_NONAME", key, key, mine, ours)
			end
		elseif e.kind == "key" then
			what = F("KEY_SAME", I.KeyText(e.key), label, ours)
		elseif e.kind == "touch" then
			what = F("TOUCH_" .. e.verb, label, ours)
			site = e.site
		end
		if e.status == "ours" then
			now = F("NOW_OURS", ours)
		elseif e.status == "theirs" then
			now = F("NOW_THEIRS", them)
		elseif e.status == "both" then
			now = T("NOW_BOTH")
		elseif e.status == "none" then
			now = T("NOW_NONE")
		end
		return what or label, now, I.Next(e, ours, them), site
	end

	function I.Use(e, side)
		if type(e) ~= "table" or (side ~= "ours" and side ~= "theirs") then return end
		-- (In a fight a pick waits for its end: a plugin's switch may move protected frames, as
		-- Recipes' Profession Window does. Host.AfterFight runs it once then.)
		if Fighting() then
			local p = S.owners[e.owner]
			local H = type(p) == "table" and p.Host
			if type(H) == "table" and type(H.AfterFight) == "function" then
				pcall(H.AfterFight, function() lib.impl.Use(e, side) end, "clash:" .. tostring(e.id))
			end
			return
		end
		if e.kind == "rival" then
			local d, r = e.feature, e.rival
			if type(d.use) == "function" then Safe(d.use, side, r.addon) end
			local H = Handover()
			if r.handover and H then
				if side == "ours" then H.Take(d.owner, HandKey(d, r), r.handover) else H.Give(d.owner, HandKey(d, r)) end
			end
			local st = I.Store(d.owner)
			if st then st.picks[e.id] = side end
		elseif type(e.use) == "function" then
			Safe(e.use, side)
		end
		I.Changed()
	end

	-- At login: a rival's switch taken before is kept off (the addon may have put it back on), and
	-- given back where "theirs" was picked. Only rivals with a hand-over spec; nothing unpicked.
	function I.Reapply()
		local H = Handover()
		if not H then return end
		for _, d in ipairs(S.features) do
			local st = I.Store(d.owner)
			for _, r in ipairs(type(d.rivals) == "table" and d.rivals or EMPTY) do
				if type(r) == "table" and r.handover and st and I.Loaded(r.addon) then
					local pick = st.picks["rival:" .. d.owner .. ":" .. d.id .. ":" .. r.addon]
					if pick == "ours" then
						H.Take(d.owner, HandKey(d, r), r.handover)
					elseif pick == "theirs" then
						H.Give(d.owner, HandKey(d, r))
					end
				end
			end
		end
	end

	function I.Ignore(e, on)
		if type(e) == "table" then I.Mark("ignored", e.id, on) end
		I.Changed()
	end

	-- -----------------------------------------------------------------------------------------
	-- Looking
	-- -----------------------------------------------------------------------------------------
	function I.Scan(full)
		I.HookAll()
		I.ScanKeys()
		if full then I.ScanSlash() end
	end

	function I.Changed()
		if S.win and S.win:IsShown() and not S.paintSoon and type(C_Timer) == "table" then
			S.paintSoon = true
			C_Timer.After(0, function()
				S.paintSoon = false
				lib.impl.Paint()
			end)
		end
	end

	-- The plugin whose ns draws (its API widgets, Host, Pad, guide note): the first bound with them.
	function I.Host()
		for _, a in ipairs(S.order) do
			local p = S.owners[a]
			local A = type(p) == "table" and p.API
			if type(A) == "table" and type(A.Button) == "function" and type(A.Text) == "function"
				and type(A.Skin) == "function" and type(A.Close) == "function" then
				return p, a
			end
		end
		return nil
	end

	-- How the player types the window's command here.
	function I.Command()
		local p = I.Host()
		local H = p and p.Host
		if type(H) == "table" and not p.standalone and S.ownSlash then return "/glowey overlaps" end
		if type(H) == "table" and type(H.Command) == "function" then
			local ok, s = pcall(H.Command, "overlaps")
			if ok and type(s) == "string" then return s end
		end
		return "/glowey overlaps"
	end

	-- The note: once per login, only with a row not seen at an earlier login.
	function I.Notice(tries)
		if S.noticed and tries == nil then return end
		S.noticed = true
		local items, fresh = I.Items(), {}
		for _, e in ipairs(items) do
			if not e.ignored and not I.Marked("seen", e.id) then fresh[#fresh + 1] = e end
		end
		if #fresh == 0 then return end
		local function Seen()
			for _, e in ipairs(items) do I.Mark("seen", e.id, true) end
		end
		local lines, names = {}, {}
		for _, e in ipairs(fresh) do
			local d = e.feature
			local line = e.title .. ": " .. ((d and d.label) or e.label or "?")
			if not names[line] then
				names[line] = true
				lines[#lines + 1] = line
			end
		end
		local shown = {}
		for i = 1, math.min(5, #lines) do shown[i] = "  " .. lines[i] end
		if #lines > 5 then shown[#shown + 1] = "  " .. T("MORE"):format(#lines - 5) end
		local body = T("NOTE_BODY"):format(table.concat(shown, "\n"), I.Command())
		local p = nil
		for _, a in ipairs(S.order) do
			local q = S.owners[a]
			if type(q) == "table" and type(q.Guide) == "table" and type(q.Guide.Note) == "function" then
				p = q
				break
			end
		end
		local up = false
		if p and not Fighting() then
			local ok, r = pcall(p.Guide.Note, T("NOTE_TITLE"), body,
				{ T("SHOW"), function() lib.impl.Open() end }, { T("NOT_NOW"), function() end }, function() end)
			if not ok then Report(r) end
			up = ok and r and true or false
		end
		if up then return Seen() end
		tries = (tries or 0) + 1
		if p and tries < I.TRIES and type(C_Timer) == "table" then
			C_Timer.After(I.GAP, function() lib.impl.Notice(tries) end)
			return
		end
		Seen()
		local chat = DEFAULT_CHAT_FRAME
		local line = "|cffa335eeGlowey's|r: " .. T("CHAT"):format(#fresh, I.Command())
		if type(chat) == "table" and type(chat.AddMessage) == "function" then pcall(chat.AddMessage, chat, line) end
	end

	-- -----------------------------------------------------------------------------------------
	-- The command: /glowey overlaps without Daylight UI (Host's), /dui overlaps with it, and there
	-- a plain /glowey too while nobody has it (Host makes /glowey only without Daylight UI).
	-- -----------------------------------------------------------------------------------------
	function I.Commands()
		if S.commanded then return end
		S.commanded = true
		local p, owner = I.Host()
		local A = p and p.API
		if type(A) == "table" and type(A.For) == "function" then
			local ok, me = pcall(A.For, owner)
			if ok and type(me) == "table" and type(me.RegisterCommand) == "function" then
				pcall(me.RegisterCommand, "overlaps", function() lib.impl.Toggle() end, T("HELP"))
			end
		end
		if p and not p.standalone and type(SlashCmdList) == "table" and SlashCmdList.GLOWEYHOST == nil then
			local taken = false
			for name, v in pairs(_G) do
				if type(name) == "string" and type(v) == "string" and name:sub(1, 6) == "SLASH_" and v:lower() == "/glowey" then
					taken = true
					break
				end
			end
			if not taken then
				S.ownSlash = true
				_G.SLASH_GLOWEYCLASH1 = "/glowey"
				SlashCmdList.GLOWEYCLASH = function(msg) lib.impl.Slash(msg) end
			end
		end
	end

	function I.Slash(msg)
		local word = tostring(msg or ""):match("^%s*(%S*)") or ""
		if word:lower() == "overlaps" then return I.Toggle() end
		local p = I.Host()
		local H = p and p.Host
		if type(H) == "table" and type(H.OpenOptions) == "function" then pcall(H.OpenOptions) end
	end

	-- -----------------------------------------------------------------------------------------
	-- Events
	-- -----------------------------------------------------------------------------------------
	function I.Login()
		if S.started then return end
		S.started = true
		S.loggedIn = true
		local After = type(C_Timer) == "table" and C_Timer.After
		if type(After) ~= "function" then return end
		After(0, function()
			lib.impl.Commands()
			lib.impl.HookAll()
		end)
		After(I.FIRST, function()
			lib.impl.Scan(false)
			lib.impl.Reapply()
		end)
		After(I.SECOND, function()
			lib.impl.Scan(true)
			lib.impl.Changed()
			lib.impl.Notice()
		end)
	end

	function I.OnEvent(event, arg)
		if event == "PLAYER_LOGIN" then
			I.Login()
		elseif event == "PLAYER_ENTERING_WORLD" then
			if S.frame then S.frame:UnregisterEvent("PLAYER_ENTERING_WORLD") end
			I.HookAll()
		elseif event == "ADDON_LOADED" then
			if S.loggedIn and S.rivalSet[arg] then I.Changed() end
		end
	end

	function I.Start()
		if S.frame or type(CreateFrame) ~= "function" then return end
		local f = CreateFrame("Frame")
		S.frame = f
		f:RegisterEvent("PLAYER_LOGIN")
		f:RegisterEvent("PLAYER_ENTERING_WORLD")
		f:RegisterEvent("ADDON_LOADED")
		f:SetScript("OnEvent", function(_, event, arg) lib.impl.OnEvent(event, arg) end)
		if type(IsLoggedIn) == "function" and IsLoggedIn() then I.Login() end
	end

	-- -----------------------------------------------------------------------------------------
	-- The window
	-- -----------------------------------------------------------------------------------------
	local W, H_, EDGE, FOOT, GAP = 640, 500, 16, 26, 8
	local BTN_H = 28   -- a row's buttons: tall enough to hit easily, with a mouse or the controller

	local function Ink(p, fs, role)
		local H = p.Host
		if type(H) == "table" and type(H.Ink) == "function" then
			pcall(H.Ink, fs, role)
			return
		end
		local ok, colors = pcall(p.API.Colors)
		local c = ok and type(colors) == "table" and colors[role]
		if type(c) == "table" then fs:SetTextColor(c[1], c[2], c[3]) end
	end

	local function Width(fs)
		local ok, w = pcall(fs.GetStringWidth, fs)
		if not ok or Secret(w) or type(w) ~= "number" then return 0 end
		return w
	end

	-- A button as wide as its words: its own text's width, or (a widget whose text can't be found)
	-- the same words measured in the window's body text.
	local function Fit(b, text, min)
		-- Daylight UI's buttons (and Host's stand-in) draw their words on their own b.text, not
		-- the Button's own font string, which they never make: b:SetText alone left them blank.
		local own = type(b.text) == "table" and type(b.text.SetText) == "function" and b.text or nil
		if own then own:SetText(text) end
		if not own or (type(b.GetFontString) == "function" and b:GetFontString()) then b:SetText(text) end
		local fs = own or (type(b.GetFontString) == "function" and b:GetFontString())
		local w = (type(fs) == "table" and type(fs.GetStringWidth) == "function") and Width(fs) or 0
		local m = S.win and S.win.measure
		if m then
			m:SetText(text)
			w = math.max(w, Width(m))
		end
		b:SetWidth(math.max(min or 90, math.ceil(w) + 32))
	end

	-- The list's thumb: its size and place, Host.ScrollArt (Blizzard Style's bar) and Host.Grip.
	function I.Thumb()
		local f = S.win
		if not f then return end
		local p = f.p
		local H = p.Host
		local s, t = f.scroll, f.thumb
		local range, h = f.range or 0, s:GetHeight() or 0
		if range > 0 and h > 0 then
			local size = math.max(16, h * h / (h + range))
			local at = math.max(0, math.min(range, s:GetVerticalScroll() or 0)) / range * (h - size)
			t:SetHeight(size)
			t:ClearAllPoints()
			t:SetPoint("TOPRIGHT", s, "TOPRIGHT", 6, -at)
			t:Show()
		else
			t:Hide()
		end
		if type(H) == "table" and type(H.ScrollArt) == "function" then
			local ok, real = pcall(H.ScrollArt, t, s, -6, f.ctl)
			t:SetAlpha((ok and real) and 0 or 1)
		end
		if type(H) == "table" and type(H.Grip) == "function" then pcall(H.Grip, t, s, f.ctl, 6) end
	end

	function I.ScrollTo(v)
		local f = S.win
		if not f then return end
		f.scroll:SetVerticalScroll(math.max(0, math.min(f.range or 0, v)))
		I.Thumb()
	end

	-- A button the controller (or the mouse) reaches, scrolled into view.
	function I.Into(b)
		local f = S.win
		if not f or not b.__y then return end
		local top, h = b.__y, b:GetHeight() or 0
		local at, view = f.scroll:GetVerticalScroll() or 0, f.scroll:GetHeight() or 0
		if top < at then
			I.ScrollTo(top - 4)
		elseif top + h > at + view then
			I.ScrollTo(top + h - view + 4)
		end
	end

	function I.Build()
		if S.win then return S.win end
		local p = I.Host()
		if not p then return nil end
		local A, H = p.API, p.Host
		local f = CreateFrame("Frame", "GloweyClashWindow", UIParent)
		f.p = p
		f:SetSize(W, H_)
		f:SetPoint("CENTER", 0, 40)
		f:SetFrameStrata("DIALOG")
		f:SetToplevel(true)
		f:SetClampedToScreen(true)
		f:EnableMouse(true)
		f:SetMovable(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		f:Hide()
		if type(H) == "table" and type(H.Skin) == "function" then H.Skin(f, { window = true }) else A.Skin(f, { window = true }) end
		f.title = A.Text(f, "head", "LEFT")
		f.title:SetPoint("TOPLEFT", f, "TOPLEFT", EDGE, -14)
		f.title:SetWidth(W - EDGE * 2 - 24)
		f.title:SetWordWrap(true)
		f.close = A.Close(f, function() lib.impl.Close() end)
		f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
		if type(H) == "table" and type(H.Chrome) == "function" then
			pcall(H.Chrome, f, { title = function() return T("TITLE") end, close = f.close, hide = { f.title } })
		end
		f.sub = A.Text(f, "small", "LEFT")
		f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
		f.sub:SetWidth(W - EDGE * 2)
		f.sub:SetWordWrap(true)

		f.scroll = CreateFrame("ScrollFrame", nil, f)
		f.child = CreateFrame("Frame", nil, f.scroll)
		f.child:SetSize(W - EDGE * 2 - 14, 1)
		f.scroll:SetScrollChild(f.child)
		f.scroll:EnableMouseWheel(true)
		f.scroll:SetScript("OnMouseWheel", function(self, delta)
			lib.impl.ScrollTo((self:GetVerticalScroll() or 0) - delta * 44)
		end)
		f.scroll:SetScript("OnVerticalScroll", function() lib.impl.Thumb() end)
		f.thumb = f:CreateTexture(nil, "OVERLAY")
		f.thumb:SetWidth(4)
		f.thumb:SetColorTexture(1, 1, 1, 0.22)
		f.thumb:Hide()
		f.ctl = {
			range = function() return f.range or 0 end,
			at = function() return f.scroll:GetVerticalScroll() or 0 end,
			set = function(v) lib.impl.ScrollTo(v) end,
			view = function() return f.scroll:GetHeight() or 0 end,
		}
		f.empty = A.Text(f.child, "body", "LEFT")
		f.empty:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -6)
		f.empty:SetWidth(W - EDGE * 2 - 14)
		f.empty:SetWordWrap(true)
		f.ignoredHead = A.Text(f.child, "body", "LEFT")
		f.measure = A.Text(f, "body", "LEFT")
		f.measure:Hide()
		f.rows, f.lines = {}, {}

		f.again = A.Button(f, T("AGAIN"), FOOT)
		f.again:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", EDGE, EDGE)
		f.again:SetScript("OnClick", function()
			lib.impl.Scan(true)
			lib.impl.Paint()
		end)
		f.done = A.Button(f, T("CLOSE"), FOOT)
		f.done:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -EDGE, EDGE)
		f.done:SetScript("OnClick", function() lib.impl.Close() end)

		-- Escape, the sounds, the fade and the controller (B closes): Host.Window; without it the
		-- game's Escape list.
		if type(H) == "table" and type(H.Window) == "function" then
			pcall(H.Window, f, { close = function() lib.impl.Close() end })
		elseif type(UISpecialFrames) == "table" then
			table.insert(UISpecialFrames, "GloweyClashWindow")
		end
		if type(H) == "table" and type(H.Scaled) == "function" then pcall(H.Scaled, f, {}) end
		-- (Where the controller's cursor starts: the first row's first button, else Close.)
		f.padFirst = function()
			local b = f.rows.__buttons and f.rows.__buttons[1]
			if b and b:IsShown() then return b end
			return f.done
		end
		-- (The right stick scrolls the list.)
		local P = p.Pad
		if type(P) == "table" and type(P.Stick) == "function" then pcall(P.Stick, f, f.scroll) end
		if type(H) == "table" and type(H.OnStyle) == "function" then
			pcall(H.OnStyle, function() if f:IsShown() then lib.impl.Paint() end end)
		end
		S.win = f
		return f
	end

	-- The side picked now, shown on its Use button: always the Daylight gradient behind the words,
	-- blue to pink, left to right, at 0.9 (Daylight UI's Style.GRADIENT_SHAPE, as its picked chips
	-- fill), whatever accent or gradient setting the player has: the author's pick, so every
	-- Overlaps window reads the same. The words in full white. A client without SetGradient: its
	-- middle purple, flat. The button stays clickable: picking the side
	-- already picked only puts it in place again.
	local PICK_ALPHA = 0.9
	local PICK_LEFT, PICK_RIGHT = { 0.118, 0.565, 1 }, { 0.902, 0.353, 0.447 }   -- #1e90ff, #e65a72
	local PICK_MID = { 0.635, 0.369, 0.780 }                                     -- #a25ec7
	I.PICK_ALPHA, I.PICK_LEFT, I.PICK_RIGHT = PICK_ALPHA, PICK_LEFT, PICK_RIGHT
	local function Picked(_, b, on)
		local t = b.__pick
		if on and not t then
			t = b:CreateTexture(nil, "BACKGROUND", nil, 7)
			t:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
			t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
			b.__pick = t
		end
		-- (PaintAccent only tints: the texture needs a plain white image under it, as Daylight
		-- UI's own layers have. Without one nothing drew.)
		if on then t:SetTexture("Interface\\Buttons\\WHITE8X8") end
		local fs = (type(b.text) == "table" and b.text) or (type(b.GetFontString) == "function" and b:GetFontString()) or nil
		if on then
			if type(t.SetGradient) == "function" and type(CreateColor) == "function" then
				local a, z = PICK_LEFT, PICK_RIGHT
				t:SetVertexColor(1, 1, 1, PICK_ALPHA)
				t:SetGradient("HORIZONTAL", CreateColor(a[1], a[2], a[3], PICK_ALPHA), CreateColor(z[1], z[2], z[3], PICK_ALPHA))
			else
				t:SetVertexColor(PICK_MID[1], PICK_MID[2], PICK_MID[3], PICK_ALPHA)
			end
			t:Show()
			if fs then
				if not b.__ink then b.__ink = { fs:GetTextColor() } end
				fs:SetTextColor(1, 1, 1)
			end
		else
			if t then t:Hide() end
			if fs and b.__ink then
				local c = b.__ink
				b.__ink = nil
				fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
			end
		end
		b.__picked = on and true or nil
	end
	I.Picked = Picked

	local function Button(f, i)
		local b = f.rows.__buttons and f.rows.__buttons[i]
		if b then return b end
		f.rows.__buttons = f.rows.__buttons or {}
		b = f.p.API.Button(f.child, "", BTN_H)
		b:HookScript("OnEnter", function(self) lib.impl.Into(self) end)
		f.rows.__buttons[i] = b
		return b
	end

	local function Line(f, i, size)
		local key = size .. i
		local fs = f.lines[key]
		if not fs then
			fs = f.p.API.Text(f.child, size, "LEFT")
			fs:SetWordWrap(true)
			f.lines[key] = fs
		end
		return fs
	end

	local function Rule(f, i)
		f.rules = f.rules or {}
		local t = f.rules[i]
		if not t then
			t = f.child:CreateTexture(nil, "ARTWORK")
			t:SetColorTexture(1, 1, 1, 0.07)
			t:SetHeight(1)
			f.rules[i] = t
		end
		return t
	end

	-- The tooltip over a row's name: "Where It Was Seen", the file and line, who it's for. A strip
	-- the mouse only hovers (clicks and drags go on through to the window); pooled, one per row.
	function I.SiteStrip(f, i, fs, y, site, title)
		f.sites = f.sites or {}
		local s = f.sites[i]
		if not s then
			s = CreateFrame("Frame", nil, f.child)
			if type(s.SetMouseClickEnabled) == "function" then
				s:SetMouseClickEnabled(false)
				s:SetMouseMotionEnabled(true)
			else
				s:EnableMouse(true)
			end
			s:SetScript("OnEnter", function(self) lib.impl.SiteTip(self) end)
			s:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
			f.sites[i] = s
		end
		s.site, s.title = site, title
		s:ClearAllPoints()
		s:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -y)
		s:SetSize(math.max(20, math.ceil(Width(fs))), math.max(12, math.ceil(fs:GetStringHeight() or 14)))
		s:Show()
		return s
	end

	function I.SiteTip(s)
		local f = S.win
		if not f or not s.site then return end
		local lines = { s.site, F("SITE_FOR", s.title or T("ANOTHER")) }
		local H = f.p.Host
		if type(H) == "table" and type(H.Tip) == "function" then
			pcall(H.Tip, s, T("SITE_HEAD"), lines, nil, "ANCHOR_RIGHT")
			return
		end
		local tip = GameTooltip
		if not tip then return end
		tip:SetOwner(s, "ANCHOR_RIGHT")
		tip:AddLine(T("SITE_HEAD"))
		for _, l in ipairs(lines) do tip:AddLine(l, 1, 1, 1, true) end
		tip:Show()
	end

	-- The actions a row offers, in order: { label, fn, picked } (picked: the side chosen now).
	function I.Actions(e)
		local out = {}
		if e.canUse and not e.ignored then
			-- Named for each side ("Use Daylight UI", "Use Polestar"): no guessing which is "ours".
			out[#out + 1] = { T("USE"):format(e.ours or I.Title(e.owner)), function() lib.impl.Use(e, "ours") end, e.status == "ours" }
			out[#out + 1] = { T("USE"):format(e.title or e.addon or "?"), function() lib.impl.Use(e, "theirs") end, e.status == "theirs" }
		end
		local page = (e.feature and e.feature.page) or e.page
		local p = S.owners[e.owner]
		if page and not e.ignored and type(p) == "table" and type(p.Host) == "table" and type(p.Host.OpenOptions) == "function" then
			out[#out + 1] = { T("SETTINGS"):format(I.Title(e.owner)), function() pcall(p.Host.OpenOptions, page) end }
		end
		local open = not e.ignored and I.Opener(e.addon, e.rival or e) or nil
		if open then out[#out + 1] = { T("SETTINGS"):format(e.title or e.addon or "?"), function() Safe(open) end } end
		if e.ignored then
			out[#out + 1] = { T("WATCH"), function() lib.impl.Ignore(e, false) end }
		else
			out[#out + 1] = { T("IGNORE"), function() lib.impl.Ignore(e, true) end }
		end
		return out
	end

	function I.Paint()
		local f = S.win
		if not f then return end
		local p = f.p
		local CW = W - EDGE * 2 - 14
		f.title:SetText(T("TITLE"))
		Ink(p, f.title, "VALUE")
		f.sub:SetText(T("INTRO"))
		Ink(p, f.sub, "TEXT")
		local items = I.Items()
		for _, fs in pairs(f.lines) do fs:Hide() end
		for _, b in ipairs(f.rows.__buttons or EMPTY) do
			b:Hide()
			b.__y = nil
		end
		for _, t in ipairs(f.rules or EMPTY) do t:Hide() end
		for _, s in ipairs(f.sites or EMPTY) do s:Hide() end
		local nsite = 0
		f.ignoredHead:Hide()
		f.empty:SetShown(#items == 0)
		f.empty:SetText(T("EMPTY"))
		Ink(p, f.empty, "LABEL")
		local y, nb, nl, nr, ignoredSeen = 0, 0, 0, 0, false
		local function Put(size, text, role)
			nl = nl + 1
			local fs = Line(f, nl, size)
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -y)
			fs:SetWidth(CW)
			fs:SetText(text)
			Ink(p, fs, role)
			fs:Show()
			y = y + math.ceil(fs:GetStringHeight() or 14) + 3
			return fs
		end
		for i, e in ipairs(items) do
			if e.ignored and not ignoredSeen then
				ignoredSeen = true
				y = y + 8
				f.ignoredHead:ClearAllPoints()
				f.ignoredHead:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -y)
				f.ignoredHead:SetText(T("IGNORED"))
				Ink(p, f.ignoredHead, "LABEL")
				f.ignoredHead:Show()
				y = y + math.ceil(f.ignoredHead:GetStringHeight() or 14) + 6
			end
			if i > 1 then
				nr = nr + 1
				local r = Rule(f, nr)
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -(y + 2))
				r:SetPoint("TOPRIGHT", f.child, "TOPRIGHT", 0, -(y + 2))
				r:Show()
				y = y + 8
			end
			local what, now, step, site = I.Words(e)
			local titleY = y
			local titleFs = Put("body", e.title, e.ignored and "OFF" or "VALUE")
			-- (Where it was seen: a tooltip on the name, for a bug report. Not a stop for the controller.)
			if site then
				nsite = nsite + 1
				I.SiteStrip(f, nsite, titleFs, titleY, site, e.title)
			end
			Put("small", what, e.ignored and "OFF" or "TEXT")
			-- (A hidden row keeps its first line only: nothing there is acted on.)
			if not e.ignored then
				if now then Put("small", now, "LABEL") end
				if step then Put("small", step, "VALUE") end
			end
			y = y + 3
			local x, rowH = 0, BTN_H
			for _, act in ipairs(I.Actions(e)) do
				nb = nb + 1
				local b = Button(f, nb)
				Fit(b, act[1], 90)
				local bw = b:GetWidth() or 90
				if x > 0 and x + bw > CW then
					x = 0
					y = y + rowH + 4
				end
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", f.child, "TOPLEFT", x, -y)
				b.__y = y
				b:SetEnabled(true)
				Picked(f.p, b, act[3] and true or false)
				b:SetScript("OnClick", act[2])
				b:Show()
				x = x + bw + GAP
			end
			y = y + rowH + 6
		end
		if #items == 0 then y = math.ceil(f.empty:GetStringHeight() or 14) + 12 end
		f.child:SetHeight(math.max(1, y))
		-- (The list fills what the header leaves.)
		local top = 14 + math.ceil(f.title:GetStringHeight() or 18) + 6 + math.ceil(f.sub:GetStringHeight() or 28) + 12
		f.scroll:ClearAllPoints()
		f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", EDGE, -top)
		f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(EDGE + 8), EDGE + FOOT + 10)
		local view = H_ - top - (EDGE + FOOT + 10)
		f.range = math.max(0, y - view)
		if (f.scroll:GetVerticalScroll() or 0) > f.range then f.scroll:SetVerticalScroll(f.range) end
		Fit(f.again, T("AGAIN"), 110)
		Fit(f.done, T("CLOSE"), 110)
		I.Thumb()
		-- (A controller: the game finds the buttons again; the cursor stays on its button, the pool
		-- keeps them, or goes to the first one when its own is gone.)
		local P = p.Pad
		if type(P) == "table" and type(P.On) == "function" and P.On() and type(P.Settle) == "function" then
			pcall(P.Settle)
		end
	end

	function I.Open()
		local f = I.Build()
		if not f then return false end
		I.Scan(true)
		I.Paint()
		local H = f.p.Host
		if type(H) == "table" and type(H.Open) == "function" then
			pcall(H.Open, f)
			if not f:IsShown() then f:Show() end
		else
			f:Show()
		end
		return true
	end

	function I.Close()
		local f = S.win
		if not f then return end
		local H = f.p.Host
		if type(H) == "table" and type(H.Close) == "function" then pcall(H.Close, f) else f:Hide() end
	end

	function I.Toggle()
		local f = S.win
		if f and f:IsShown() then return I.Close() end
		return I.Open()
	end

	-- -----------------------------------------------------------------------------------------
	-- Ways in: an options group (each plugin's first page) and the hub's row (Hub.lua)
	-- -----------------------------------------------------------------------------------------
	function I.Summary()
		local n, names, seen = 0, {}, {}
		for _, e in ipairs(I.Items()) do
			if not e.ignored then
				n = n + 1
				if not seen[e.title] and #names < 3 then
					seen[e.title] = true
					names[#names + 1] = e.title
				end
			end
		end
		if n == 0 then return T("NONE") end
		return T("FOUND"):format(n, table.concat(names, ", "))
	end

	function I.Item()
		return { type = "button", label = T("WINDOW"), text = T("OPEN"), desc = T("DESC"),
			func = function() lib.impl.Open() end }
	end

	function I.Group(_addon)
		return { label = T("TITLE"), items = {
			{ type = "text", label = function() return lib.impl.Summary() end },
			I.Item(),
		} }
	end

	function I.HubItem(_addon) return I.Item() end

	return I
end)()
end

-- ns.Clash for every plugin: each name read from the newest impl at the time of the call.
if not lib.api then
	lib.api = setmetatable({}, { __index = function(t, k)
		local v = lib.impl and lib.impl[k]
		if type(v) ~= "function" then return v end
		local fw = function(...) return lib.impl[k](...) end
		rawset(t, k, fw)
		return fw
	end })
end

-- (The dev .toc loads the library as an addon of its own: the code goes in, the folder binds nothing.)
if ADDON == "GloweyLib" then return end

ns.Clash = lib.api
ns.ClashGroup = function() return lib.impl.Group(ADDON) end
lib.impl.Bind(ADDON, ns)
