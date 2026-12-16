#!/usr/bin/env python3
"""Run the addon's Lua tests headless under Lua 5.1 (via lupa).

Usage: python3 tests/run.py [test_name_filter]

Each tests/test_*.lua gets a fresh Lua state: WoW stub -> addon files in .toc order -> helpers -> test.
"""
import glob
import os
import sys

try:
    from lupa import lua51
except ImportError:
    sys.exit("lupa is not installed for this Python: pip install --user lupa")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON_DIR = os.path.join(ROOT, "ProfitPathfinder")
TESTS_DIR = os.path.join(ROOT, "tests")


def toc_files():
    files = []
    with open(os.path.join(ADDON_DIR, "ProfitPathfinder.toc"), encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                files.append(line.replace("\\", "/"))
    return files


def load_chunk(lua, path, *args):
    with open(path, encoding="utf-8") as f:
        src = f.read()
    rel = os.path.relpath(path, ROOT)
    result = lua.globals().loadstring(src, "@" + rel)
    if isinstance(result, tuple):  # (nil, message) on a syntax error
        raise SyntaxError(f"{rel}: {result[1]}")
    chunk = result
    return chunk(*args)


def run_file(test_path):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    load_chunk(lua, os.path.join(TESTS_DIR, "wow_stub.lua"))
    pp = lua.table()
    lua.globals().PP_TEST = pp
    for rel in toc_files():
        load_chunk(lua, os.path.join(ADDON_DIR, rel), "ProfitPathfinder", pp)
    load_chunk(lua, os.path.join(TESTS_DIR, "helpers.lua"))
    load_chunk(lua, test_path)
    return list(lua.globals().TestResults().values())


def main():
    pattern = sys.argv[1] if len(sys.argv) > 1 else ""
    failed = total = 0
    for path in sorted(glob.glob(os.path.join(TESTS_DIR, "test_*.lua"))):
        name = os.path.basename(path)
        if pattern not in name:
            continue
        try:
            results = run_file(path)
        except Exception as e:  # load-time failure: report it as one failed test
            total += 1
            failed += 1
            print(f"FAIL {name}: failed to load\n     {e}")
            continue
        for r in results:
            total += 1
            if r["ok"]:
                print(f"ok   {name} :: {r['name']}")
            else:
                failed += 1
                print(f"FAIL {name} :: {r['name']}\n     {r['err']}")
    print(f"\n{total - failed}/{total} passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
