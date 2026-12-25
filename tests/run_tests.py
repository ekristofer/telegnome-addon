#!/usr/bin/env python3
"""Telegnome test runner.

Loads a stand-in for the WoW client (wow_mock.lua), then the addon's files in TOC order, logs in, and runs
each tests/test_*.lua in its own fresh Lua state. Needs lupa:  pip install lupa

    python3 tests/run_tests.py              all test files
    python3 tests/run_tests.py guild lobby  only files whose name contains one of the words
    python3 tests/run_tests.py -v           also list every passing test

Exit code 0 when everything passes.
"""
import os
import sys
import glob

try:
    import lupa
except ImportError:
    sys.exit("lupa is missing: pip install lupa")

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(os.path.dirname(HERE), "Telegnome")


def toc_files():
    files = []
    with open(os.path.join(ADDON, "Telegnome.toc"), encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            files.append(line.replace("\\", "/"))
    return files


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def new_state():
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    load = lua.eval("function(src, name) local f, e = load(src, '@' .. name) if not f then error(e, 0) end return f end")
    load(read(os.path.join(HERE, "wow_mock.lua")), "wow_mock.lua")()

    def load_addon():  # also called by T.Relog, for a fresh login with the same saved data
        ns = lua.table()
        for rel in toc_files():
            load(read(os.path.join(ADDON, rel)), rel)("Telegnome", ns)
        lua.globals().ns = ns

    load_addon()
    lua.globals().LoadAddon = load_addon
    load(read(os.path.join(HERE, "testlib.lua")), "testlib.lua")()
    lua.execute("T.Boot()")
    return lua, load


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    verbose = "-v" in sys.argv
    files = sorted(glob.glob(os.path.join(HERE, "test_*.lua")))
    if args:
        files = [f for f in files if any(a in os.path.basename(f) for a in args)]
    total = failed = 0
    for path in files:
        name = os.path.basename(path)
        try:
            lua, load = new_state()
            load(read(path), name)()
            results = lua.execute("return T.Results()")
        except Exception as e:  # a crash while loading counts as one failure
            print(f"{name}: CRASH {e}")
            total += 1
            failed += 1
            continue
        passed = [r for r in results.values() if r.ok]
        fails = [r for r in results.values() if not r.ok]
        total += len(passed) + len(fails)
        failed += len(fails)
        print(f"{name}: {len(passed)} passed, {len(fails)} failed")
        for r in fails:
            print(f"  FAIL {r.name}: {r.msg}")
        if verbose:
            for r in passed:
                print(f"  ok   {r.name}")
    print(f"\n{total - failed} of {total} tests passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
