"""The MINOR rule, checked: one MINOR means one content. Every copy of a shared module (Host.lua,
Hub.lua, ...) that carries a MINOR, in every release tag of every plugin, in each plugin's working
copy (its own files, not the Libs/GloweyLib junction), and in this repo (working copy and its own
tags), is grouped by (module, MINOR); a group holding two different files fails. Line endings and a
BOM don't count as differences (git stores LF; the packager ships what git holds).

    python -I tests/minors.py          every group, the failing ones in full
"""
import collections
import hashlib
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as C  # noqa: E402


def norm(text):
    return text.replace("\r\n", "\n").encode("utf-8")


def copies():
    """(module, minor) -> {hash: [where, ...]}"""
    seen = collections.defaultdict(lambda: collections.defaultdict(list))

    def add(where, path, text):
        base = path.replace("\\", "/").split("/")[-1]
        if base not in C.MODULES or text is None:
            return
        minor = C.minor_of(text)
        if minor is None:
            return
        h = hashlib.sha1(norm(text)).hexdigest()[:10]
        seen[(base, minor)][h].append(where)

    for name in C.PLUGINS:
        for tag in C.tags(name):
            listing = C.git(name, "ls-tree", "-r", "--name-only", tag) or ""
            for path in listing.splitlines():
                if path.split("/")[-1] in C.MODULES:
                    add("%s@%s:%s" % (name, tag, path), path, C.read(name, path, tag))
        # The working copy's own files (the junction is this repo, checked below).
        top = C.repo(name)
        for dirpath, dirnames, files in os.walk(top):
            rel = os.path.relpath(dirpath, top).replace("\\", "/")
            dirnames[:] = [d for d in dirnames if d not in (".git", ".release") and not (rel == "." and d == "Libs")]
            for f in files:
                if f in C.MODULES:
                    path = f if rel == "." else rel + "/" + f
                    add("%s (working copy):%s" % (name, path), path, C.read(name, path))
    for f in C.MODULES:
        p = os.path.join(C.LIB, f)
        if os.path.isfile(p):
            with open(p, encoding="utf-8-sig") as fh:
                add("GloweyLib (working copy):" + f, f, fh.read())
    for tag in (C.git("GloweyLib", "tag", "--list") or "").split():
        for f in C.MODULES:
            data = C.git("GloweyLib", "show", "%s:%s" % (tag, f))
            if data is not None:
                add("GloweyLib@%s:%s" % (tag, f), f, data)
    return seen


def main():
    seen = copies()
    bad = 0
    for (base, minor) in sorted(seen):
        group = seen[(base, minor)]
        n = sum(len(v) for v in group.values())
        if len(group) == 1:
            print("ok   %s MINOR %d: %d copies, one content" % (base, minor, n))
            continue
        bad += 1
        print("FAIL %s MINOR %d: %d contents in %d copies" % (base, minor, len(group), n))
        for h, where in group.items():
            print("     %s  %s%s" % (h, ", ".join(where[:4]), " (+%d more)" % (len(where) - 4) if len(where) > 4 else ""))
    print("%d groups, %d failed" % (len(seen), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
