# GloweyLib

The shared code of Glowey's plugins (Glowey's Essentials, Fishing, Gear, and later Recipes and
Addon Skins), in one repository. Players never install it: the BigWigs packager copies it into each
plugin's zip at `Libs/GloweyLib`. All Rights Reserved (see `LICENSE`).

| Module | MINOR | What it is | Shared global |
|---|---|---|---|
| `ErrorTag.lua` | 1 | Tags a plugin's BugGrabber errors with its name and version | `_G.GloweyErrorTag` |
| `Host.lua` | 14 | Daylight UI's stand-in (settings window, looks, widgets); `ns.Host` | `_G.GloweyHost` |
| `Hub.lua` | 2 | Folds the plugins into one "Glowey's" entry in Daylight UI's options | `_G.GloweyHub` |
| `Update.lua` | 1 | "A newer version is out" over addon messages; `ns.UpdateGroup()` | `_G.GloweyUpdate` |
| `Guide.lua` | 1 | Welcome, What's New, tours, `ns.Guide` and `ns.Pad` (per plugin) | `_G.GloweyGuide` |
| `TipFallback.lua` | 1 | Item tooltip lines when Daylight UI's tooltips are off; `ns.TipFallback(fn)` | `_G.GloweyTipFallback` |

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
   `ErrorTag.lua` first of all, then after the locales `Host.lua`, `Hub.lua`, `Update.lua`,
   `Guide.lua`, and `TipFallback.lua` where the plugin needs it. Only the modules it uses.
4. `## X-Glowey-Prefix: <prefix>` in the `.toc` names its addon-message prefix (16 characters at
   most). Keep the one the plugin always had, or older releases stop hearing newer ones.
5. Local work: make the plugin's `Libs\GloweyLib` a junction to this folder:

   ```powershell
   New-Item -ItemType Junction -Path E:\daylight\<Plugin>\Libs\GloweyLib -Target E:\daylight\GloweyLib
   ```

   The plugin repos are junctioned into the game's AddOns folder, so the game loads the library in
   place. Edit the library here, never inside a plugin.

`GloweyLib.toc` is a dev `.toc` only: loaded as an addon, the modules install their code and
register nothing for the GloweyLib folder itself (Host.lua is left out of it). The plugins don't
need it.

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

## Checks

    python -I ~/tools/compile51.py E:\daylight\GloweyLib
    ~/tools/luacheck/luacheck.exe -q .
    python -I E:\daylight\standalone-harness\run_all.py E:\daylight\<Plugin> [...]
