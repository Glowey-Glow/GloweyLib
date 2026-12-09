"""Shared helpers for GloweyLib's checks: where the plugin repos are, reading a plugin's files from
its working copy or from a released tag (git show <tag>:<file>), and a Lua 5.1 state on the
standalone harness's fake game (wow.lua).

Layout: the plugin repos sit beside GloweyLib (E:\\daylight\\<Plugin>), the harness in
E:\\daylight\\standalone-harness. GLOWEY_ROOT and GLOWEY_HARNESS override either.
"""
import os
import re
import subprocess

TESTS = os.path.dirname(os.path.abspath(__file__))
LIB = os.path.dirname(TESTS)
ROOT = os.environ.get("GLOWEY_ROOT") or os.path.dirname(LIB)
HARNESS = os.environ.get("GLOWEY_HARNESS") or os.path.join(ROOT, "standalone-harness")

# Every plugin that embeds GloweyLib, in the order of Hub.lua's MEMBERS.
PLUGINS = ["DaylightAddonSkins", "DaylightEssentials", "DaylightFishing", "DaylightRecipes", "GloweyGear"]

# The shared modules and the global each one keeps.
MODULES = {
    "ErrorTag.lua": "GloweyErrorTag",
    "Host.lua": "GloweyHost",
    "Hub.lua": "GloweyHub",
    "Update.lua": "GloweyUpdate",
    "Guide.lua": "GloweyGuide",
    "TipFallback.lua": "GloweyTipFallback",
    "Locale.lua": "GloweyLocale",
    "Text.lua": "GloweyText",
    "Items.lua": "GloweyItems",
    "Settings.lua": "GloweySettings",
    "AH.lua": "GloweyAH",
    "Handover.lua": "GloweyHandover",
    "Notices.lua": "GloweyNotices",
    "Clash.lua": "GloweyClash",
    "Dock.lua": "GloweyDock",
}


def repo(name):
    return os.path.join(ROOT, name)


def git(name, *args, binary=False):
    out = subprocess.run(["git", "-C", repo(name)] + list(args), capture_output=True)
    if out.returncode != 0:
        return None
    return out.stdout if binary else out.stdout.decode("utf-8", "replace")


def tags(name):
    """The plugin's release tags (v1.2.3), oldest first."""
    got = git(name, "tag", "--list", "v*", "--sort=v:refname") or ""
    return [t for t in got.split() if t]


def latest_tag(name):
    t = tags(name)
    return t[-1] if t else None


LIB_DIR = "Libs/GloweyLib/"


def pinned_lib(name, tag):
    """The GloweyLib tag a plugin's release pins in its .pkgmeta (externals Libs/GloweyLib), or None."""
    meta = git(name, "show", "%s:.pkgmeta" % tag) or ""
    m = re.search(r"^\s*Libs/GloweyLib:\s*\n(?:\s+\w+:.*\n)*?\s+tag:\s*(\S+)", meta, re.M)
    return m.group(1) if m else None


def read(name, path, tag=None):
    """A plugin's file as text (BOM dropped), from its working copy or a tag; None when missing.
    Libs/GloweyLib/<file> in a working copy is the junction to this repo."""
    path = path.replace("\\", "/")
    if tag is None:
        full = os.path.join(repo(name), *path.split("/"))
        if not os.path.isfile(full):
            return None
        with open(full, "rb") as f:
            data = f.read()
    else:
        data = git(name, "show", "%s:%s" % (tag, path), binary=True)
        if data is None and path.startswith(LIB_DIR):
            # The tag holds no Libs/GloweyLib (a gitignored junction): the packager fetches it at
            # the tag the plugin's .pkgmeta pins, so read it from there, as the zip ships it.
            pin = pinned_lib(name, tag)
            if pin:
                data = subprocess.run(["git", "-C", LIB, "show", "%s:%s" % (pin, path[len(LIB_DIR):])],
                                      capture_output=True)
                data = data.stdout if data.returncode == 0 else None
        if data is None:
            return None
    text = data.decode("utf-8", "replace")
    return text[1:] if text.startswith("\ufeff") else text


def toc(name, tag=None):
    """(files, metadata) from the plugin's .toc."""
    src = read(name, name + ".toc", tag)
    if src is None:
        raise SystemExit("no %s.toc in %s%s" % (name, name, "@" + tag if tag else ""))
    files, meta = [], {}
    for line in src.splitlines():
        line = line.strip()
        m = re.match(r"^##\s*([^:]+):\s*(.*)$", line)
        if m:
            meta[m.group(1).strip()] = m.group(2).strip()
        elif line and not line.startswith("#") and line.lower().endswith(".lua"):
            files.append(line.replace("\\", "/"))
    return files, meta


def minor_of(src):
    m = re.search(r"^local MINOR\s*=\s*(\d+)", src or "", re.M)
    return int(m.group(1)) if m else None


def lua():
    """A Lua 5.1 state with the harness's fake game loaded, and a compile helper."""
    import lupa.lua51 as l51
    L = l51.LuaRuntime(unpack_returned_tuples=True)
    comp = L.eval("function(src, n) local f, e = loadstring(src, n) if not f then error(e, 0) end return f end")
    with open(os.path.join(HARNESS, "wow.lua"), encoding="utf-8-sig") as f:
        comp(f.read(), "@wow.lua")()
    return L, comp


def spec_arg(s):
    """'Plugin' (working copy) or 'Plugin@v1.2.3' / 'Plugin@latest' (a release)."""
    if "@" in s:
        name, tag = s.split("@", 1)
        if tag == "latest":
            tag = latest_tag(name)
            if tag is None:
                raise SystemExit("%s has no release tag" % name)
        return name, tag
    return s, None
