# GloweyLib changelog

Each module carries its own MINOR (the version that counts in game); the tag is the release the
plugins pin in their .pkgmeta.

## v1.0.0 (unreleased)

- First version: the files the plugins each carried, now in one place.
- Host.lua MINOR 14, unchanged.
- Hub.lua MINOR 2: the member list is open (`ns.Hub.Register(addon)`, or `## X-Glowey-Hub: 1` in
  a .toc); every plugin embedding it registers itself. The five plugins named before stay first.
- ErrorTag.lua MINOR 1: one BugGrabber callback tags errors for every plugin.
- Update.lua MINOR 1: one addon-message listener and one login send per plugin; each keeps its own
  prefix (`## X-Glowey-Prefix`, or the list in the file).
- TipFallback.lua MINOR 1: one tooltip post-call runs every plugin's lines.
- Guide.lua MINOR 1: each plugin keeps its own ns.Guide and ns.Pad; the code is installed once and
  one frame hands ADDON_LOADED, PLAYER_LOGIN and PLAYER_REGEN_DISABLED to every plugin's guide.
