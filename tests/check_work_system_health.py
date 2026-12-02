#!/usr/bin/env python3
"""Fast health guard for UnifiedWorkSystemV2, Combat ThreatGuard, and Animation Scenes.

Runs in ~2-3s:
1. Static Kahlua2 linter (--severity=ERROR) across work/combat/animation Lua trees.
2. Zero bare table.sort(...) audit across those same trees.
3. Core integrity, combat, animation, and W0-W5 scale smoke tests.
"""

import os
import re
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINTER = "/home/psychopatz/Desktop/Projects/Zomboid-devSkills/skills/pz-kahlua-lint/scripts/pz_kahlua_lint.py"

WATCH_DIRS = [
    "Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Production",
    "Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Tasking",
    "Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Farming",
    "Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Lumber",
    "Contents/mods/ProjectHoomans/42.20/media/lua/server/PNC/Fishing",
    "Contents/mods/ProjectHoomans/42.20/media/lua/shared/PNC/Core/Production",
    "Contents/mods/ProjectHoomans/42.20/media/lua/shared/PNC/Core/Behaviors/ThreatGuard",
    "Contents/mods/ProjectHoomans/42.20/media/lua/shared/PNC/Core/Visuals/PNC_AnimationScenes",
]

CORE_SMOKES = [
    "pnc_mp_server_file_guard_smoke",
    "pnc_animation_scene_id_integrity_smoke",
    "pnc_work_animation_cleanup_smoke",
    "pnc_base_combat_and_home_race_smoke",
    "pnc_unified_combat_and_task_animation_smoke",
    "pnc_unified_work_v2_scale_smoke",
    "pnc_w0_work_unblock_smoke",
    "pnc_w1_world_effect_journal_clock_smoke",
    "pnc_w2_work_giver_blackboard_smoke",
    "pnc_w3_unified_work_fidelity_smoke",
    "pnc_w4_policy_debug_observability_smoke",
]

ALL_MOD_LUA_ROOT = "Contents/mods/ProjectHoomans/42.20/media/lua"
BARE_SORT_RE = re.compile(r"table\.sort\s*\(\s*[A-Za-z_][A-Za-z0-9_.\[\]\"']*\s*\)")


def collect_lua_files(dirs=None):
    files = []
    for rel in (dirs if dirs is not None else WATCH_DIRS):
        root = os.path.join(REPO_ROOT, rel)
        if not os.path.isdir(root):
            continue
        for dirpath, _, filenames in os.walk(root):
            for name in sorted(filenames):
                if name.endswith(".lua"):
                    files.append(os.path.join(dirpath, name))
    return sorted(files)


def check_bare_sort():
    files = collect_lua_files([ALL_MOD_LUA_ROOT])
    hits = []
    for path in files:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            for lineno, line in enumerate(fh, 1):
                if line.lstrip().startswith("--"):
                    continue
                if BARE_SORT_RE.search(line):
                    hits.append(f"{os.path.relpath(path, REPO_ROOT)}:{lineno}: {line.strip()}")
    if hits:
        print("[FAIL] Bare table.sort calls found:")
        for h in hits:
            print("  " + h)
        return False
    print(f"[PASS] 0 bare table.sort calls across entire mod ({len(files)} Lua files)")
    return True


def run_kahlua_lint(files):
    if not os.path.isfile(LINTER):
        print(f"[WARN] Linter not found at {LINTER}; skipping lint step")
        return True
    res = subprocess.run(
        [sys.executable, LINTER, "--severity=ERROR", *files],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        print("[FAIL] Kahlua2 linter reported errors:")
        print(res.stdout)
        print(res.stderr)
        return False
    print(f"[PASS] pz-kahlua-lint (--severity=ERROR): 0 errors across {len(files)} Lua files")
    return True


def run_smokes():
    res = subprocess.run(
        [sys.executable, "tests/run_tests.py", *CORE_SMOKES],
        cwd=REPO_ROOT,
    )
    return res.returncode == 0


def main():
    files = collect_lua_files()
    ok = True
    ok = check_bare_sort() and ok
    ok = run_kahlua_lint(files) and ok
    ok = run_smokes() and ok
    if not ok:
        sys.exit(1)
    print("[PASS] All ProjectHoomans work/combat/animation health checks green.")


if __name__ == "__main__":
    main()
