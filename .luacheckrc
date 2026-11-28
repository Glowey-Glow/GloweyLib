-- luacheck config: run `luacheck .` from this folder.
std = "lua51"
max_line_length = false
exclude_files = { ".release/" }
-- Unused arguments and loop variables named _ or _name are placeholders.
ignore = { "212/_.*", "213/_.*" }
-- Each module names the game's globals it reads in its own "luacheck: read globals" lines.
