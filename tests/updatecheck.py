"""Update.lua (version news between players) on its own small fake game: tests/test_update.lua in a
Lua 5.1 state. python -I tests/updatecheck.py [path/to/Update.lua] (exit 1 if a check fails)."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LIB = os.path.dirname(HERE)


def main():
    import lupa.lua51 as l51
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.join(LIB, "Update.lua")
    L = l51.LuaRuntime(unpack_returned_tuples=True)
    with open(os.path.join(HERE, "test_update.lua"), encoding="utf-8-sig") as f:
        src = f.read()
    run = L.eval("function(src, path) local f, e = loadstring(src, '@test_update.lua') if not f then error(e, 0) end return f(path) end")
    failed = run(src, target)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
