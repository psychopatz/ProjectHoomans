# Agent Runbook: 3-Mod Test Pipeline

## 1. Canonical Commands (Once Unified Runner Is Active)
Run from the target repository root (`psychopatzCore`, `DynamicTrading`, or `ProjectHoomans`):

```bash
# Default fast developer loop (Tier 0 + Tier 1 + Tier 2, compact 1-line agent output)
python3 tests/run_tests.py

# Run only tests affected by current git diff (fastest loop)
python3 tests/run_tests.py --affected

# Run a single domain
python3 tests/run_tests.py --domain tasking_work

# Run static & contract gates only (Tier 0: pz-verify, b42 signature guard, contract matrix, anti-drift)
python3 tests/run_tests.py --tier 0

# Run DynamicTrading dual-profile verification explicitly
python3 tests/run_tests.py --profile dt_standalone
python3 tests/run_tests.py --profile dt_expanded

# Run on-demand Tier 3 benchmarks / heavy Python lanes
python3 tests/run_tests.py --tier 3

# Regenerate compact test_manifest.json after adding/moving suites
python3 ../psychopatzCore/tools/test_kernel/py/manifest_builder.py --repo .
```

## 2. External Tooling Paths (Host-Verified)
- **Lua 5.1 Runtime:** `/usr/bin/lua` (`Lua 5.1.5`)
- **Kahlua2 Static Verifier:** `/home/psychopatz/Zomboid-devSkills/skills/pz-verify/scripts/pz_verify.py`
- **Build 42 Decompiled Java Baseline:** `/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie`

## 3. Rules When Consolidating Domain Suites
1. Always preserve every distinct behavioral assertion as a named `T.test("...", function() ... end)` inside `tests/domains/<domain>/<suite>_test.lua`.
2. Reset module/global state cleanly per test case using `Kernel.Reset()` or `Topology.Boot(...)` so test cases remain order-independent.
3. Never hardcode `42.xx` runtime paths inside tests; use `T.path(mod, layer, relative)` / `T.load(mod, layer, relative)`.
4. Never mock first-party `PsychopatzCore.*`, `PNC.*`, or `DT*` production modules unless testing an explicit fault-injection boundary annotated with `-- @allow-fault-injection: <reason>`.
5. Verify the merged domain suite passes 100% under `lua5.1` before deleting the superseded micro-smoke files.

## 4. Git & Hygiene Rules
- Work strictly on `main` across all 3 repos (no new branches, no `git push`, no `git add -A`, no `git stash`/`reset`/`rebase`).
- Commit locally at phase gates in dependency order: `psychopatzCore` → `DynamicTrading` → `ProjectHoomans`.
- Verify `git diff --check` and `find tests -user root` (must be empty) before every commit.
- Never create temporary staging directories inside `Contents/mods/**/media/`.
