"""Esegue i test Lua simulati. Non avvia FS25 e non modifica salvataggi.

Richiede un interprete Lua 5.1+ nel PATH, LUA_EXE, oppure il pacchetto Python
`lupa` (python -m pip install lupa). Lupa resta uno strumento di sviluppo:
la mod installabile contiene solo i file necessari a Farming Simulator.
"""

from __future__ import annotations

import importlib
import os
from pathlib import Path
import shutil
import subprocess
import sys


def main() -> int:
    root = Path(__file__).resolve().parent
    test_files = [root / "tests" / name for name in (
        "test_smart_autofill.lua", "test_menu.lua", "test_settings.lua", "test_fleet_screen.lua", "test_countdown.lua"
    )]
    for test_file in test_files:
        if not test_file.is_file():
            print(f"File di test assente: {test_file}", file=sys.stderr)
            return 2

    requested = os.environ.get("LUA_EXE")
    candidates = [requested] if requested else ["lua", "lua5.4", "lua5.3", "luajit"]
    for candidate in candidates:
        executable = shutil.which(candidate) if candidate else None
        if executable:
            print(f"Interprete: {executable}", flush=True)
            failed = False
            for test_file in test_files:
                print(f"Suite: {test_file.name}", flush=True)
                status = subprocess.run([executable, str(test_file)], cwd=root, check=False).returncode
                failed = failed or status != 0
            return 1 if failed else 0
    if requested:
        print("LUA_EXE non identifica un interprete disponibile.", file=sys.stderr)
        return 2

    # Questo percorso serve solo nel workspace di sviluppo; non e' richiesto
    # nel pacchetto distribuito e non viene incluso nello ZIP dei sorgenti.
    development_packages = root.parent / "python_deps"
    if development_packages.is_dir():
        sys.path.insert(0, str(development_packages))
    try:
        # Lua 5.1 e' una verifica di sintassi piu' restrittiva del Lua moderno:
        # la produzione non dipende da costrutti introdotti in Lua 5.2+.
        try:
            lupa = importlib.import_module("lupa.lua51")
        except ImportError:
            lupa = importlib.import_module("lupa")
    except ImportError:
        print(
            "Serve Lua nel PATH oppure Lupa: python -m pip install lupa\n"
            "Poi esegui nuovamente: python run_offline_tests.py",
            file=sys.stderr,
        )
        return 2

    os.chdir(root)
    failed = False
    for test_file in test_files:
        try:
            # Ogni suite parte da un motore fittizio nuovo: gli hook installati
            # dalla suite precedente non devono contaminare la successiva.
            lua = lupa.LuaRuntime(unpack_returned_tuples=True)
            print(f"Suite: {test_file.name}; {lupa.__name__} ({lua.eval('_VERSION')})", flush=True)
            lua.execute(test_file.read_text(encoding="utf-8"))
            lua.execute("io.stdout:flush(); io.stderr:flush()")
        except Exception as exc:
            print(f"TEST FALLITO ({test_file.name}): {exc}", file=sys.stderr)
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
