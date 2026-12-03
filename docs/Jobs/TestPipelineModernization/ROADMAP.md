# Roadmap: 3-Mod Test Pipeline Modernization

## Parent Goal
Modernize, unify, de-mock, and aggressively consolidate the test pipelines of `psychopatzCore`, `DynamicTrading`, and `ProjectHoomans` onto one canonical Lua 5.1 / Kahlua2-accurate test kernel (`psychopatzCore/tools/test_kernel/`), removing `pz-runtime-harness` native test clutter and cutting test code/output token overhead by ≥60% while making regression detection strictly more accurate.

## Why
- **Inaccurate runtime & over-mocking:** Tests previously ran on Lua 5.3.6 (masking 7 real Lua 5.1/Kahlua2 bugs immediately exposed after switching to `lua5.1`), 579 files monkey-patched first-party `PNC.*`/`PsychopatzCore.*`/`DT*` modules, and hand-rolled PZ mocks drifted silently from Build 42 Java signatures.
- **Spaghetti & duplication:** Three diverged `run_tests.py` scripts, three diverged `tests/support/test.lua` shims (including a `package.path` multiplication leak in `DynamicTrading`), 342 files hand-rolling `Events`, 264 hand-rolling `package.path`, 107 standalone `*_presence_boundary_smoke.lua` boilerplate files, 105 silently skipped orphan files, and 73 hardcoded `42.xx` pins.
- **Token & maintenance waste:** ~3.53M tokens of flat test files (1,675 Lua + 290 Python), noisy per-test output logs, 84 idle `tests/native/*` files tied to the high-churn `pz-runtime-harness`, and broken baselines across Core and DynamicTrading.

## Verified Baseline (2026-12-03, Lua 5.1.5)
- **Runtime:** `/usr/bin/lua` & `/usr/bin/lua5.1` = `Lua 5.1.5` (`lua5.3` purged); decompiled B42 Java baseline present at `/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie`; `pz-verify` available in `/home/psychopatz/Zomboid-devSkills/skills/pz-verify/scripts/pz_verify.py`.
- **`psychopatzCore` (`main@6da931a5`):** 240 Lua files (36,519 LOC, 8 orphans incl. all 7 `tests/radio_os/*`), 122 Python files (23,533 LOC). Lua 5.1 baseline: **230/232 PASS (2 failing: `psychopatz_map_debug_tools_smoke`, `psychopatz_storage_perf_and_framing_smoke`)**. Python: `profiler` 57/57 PASS, `steam_uploader_gui` 9/9 `ModuleNotFoundError`, `asset_harness` slow/timeout.
- **`DynamicTrading` (`main@3cf36c92`):** 106 Lua files (20,416 LOC, 4 `tests/native/*` + 4 root orphans). Lua 5.1 baseline: **95/98 PASS (3 failing: `dt_actor_lifecycle_gc_adoption_smoke`, `dt_m9b_recovery_runtime_smoke`, `dt_trader_roster_conversation_smoke`)**.
- **`ProjectHoomans` (`main@2894742e4`):** 1,329 Lua files (251,398 LOC, 80 `tests/native/*` + 8 `benchmarks/*` + 107 `*_presence_boundary_smoke.lua`, 510 first-party mock files), 168 Python files (29,770 LOC, 16-min slow semantic tail). Lua 5.1 baseline: **1,234/1,240 PASS (6 failing on Lua 5.1: `pnc_debug_spawn_menu_smoke`, `pnc_lightweight_runtime_l6_smoke`, `pnc_nameplate_debug_smoke`, `pnc_nameplate_relationship_feedback_smoke`, `pnc_pilot_domain_boundaries_smoke`, `pnc_world_event_dialogue_branching_smoke`)**.

## Scope & Non-Goals
- **Scope:** Phases T0–T5 across `psychopatzCore`, `DynamicTrading`, and `ProjectHoomans` in strict dependency order (`psychopatzCore` → `DynamicTrading` → `ProjectHoomans`).
- **Non-Goals:** Deleting `/home/psychopatz/Desktop/Projects/pz-runtime-harness` repository; rewriting working production gameplay systems (except fixing real bugs exposed by Lua 5.1 or de-mocked tests); dropping meaningful behavioral assertions to chase a smaller line count; launching native Project Zomboid.

---

## Phases & Acceptance Gates

### Phase T0 — Charter, Freeze, Native Harness Removal & Hygiene
- **Purpose:** Lock architecture, remove the 84 unused `tests/native/*` harness fixtures from `ProjectHoomans` (80) and `DynamicTrading` (4), add `.cbmignore` hygiene, and freeze `DISPOSITION_MANIFEST.json`.
- **Acceptance:** 0 `tests/native/*` files in `HEAD`; 0 root-owned files in `tests/`; `lua -v` reports `Lua 5.1.5`; all 5 job docs + `DISPOSITION_MANIFEST.json` committed locally on `main`.

### Phase T1 — Canonical Test Kernel & Unified Runner (`psychopatzCore`)
- **Purpose:** Build `psychopatzCore/tools/test_kernel/` (`kernel.lua`, `kahlua51_guard.lua`, `pz_boundary_fakes.lua`, `topology_driver.lua`, `contract_matrix_runner.lua`, `b42_signature_guard.py`, `tier0_gates.py`, `manifest_builder.py`, `unified_runner.py`).
- **Acceptance:** All kernel self-tests pass under `lua5.1` and `python3`; negative tests prove `kahlua51_guard` blocks bare `table.sort`, `b42_signature_guard` catches injected bad PZ method signatures against decompiled Java, `contract_matrix_runner` catches load-order/export breaks, and `tier0_gates` flags hardcoded `42.xx` and unapproved first-party mocks.

### Phase T2 — `psychopatzCore` Suite Migration & Consolidation
- **Purpose:** Switch `psychopatzCore/tests/run_tests.py` to `unified_runner.py`; fix both Lua 5.1 failures (`psychopatz_map_debug_tools_smoke`, `psychopatz_storage_perf_and_framing_smoke`); adopt all 7 orphaned `tests/radio_os/*` tests; merge 240 flat Lua tests into cohesive `tests/domains/<domain>/` suites (~18–22 files); fix `tools/steam_uploader_gui/tests` imports and route slow `asset_harness` to Tier 3; delete legacy `tests/support/test.lua`.
- **Acceptance:** 100% PASS Tier 0–2 under `lua5.1` + fast Python; 0 orphans; `tests/test_manifest.json` generated; `--affected` verified.

### Phase T3 — `DynamicTrading` Dual-Profile Migration & Consolidation
- **Purpose:** Switch `DynamicTrading/tests/run_tests.py` to `unified_runner.py` (parallel); fix all 3 baseline failures (`dt_actor_lifecycle_gc_adoption_smoke`, `dt_m9b_recovery_runtime_smoke`, `dt_trader_roster_conversation_smoke`); fold `dt_m9*`/`dt_m10*` and 102 Lua files into `tests/domains/<domain>/` (~10–14 suites) enforcing both `DT_STANDALONE` (`PNC == nil`) and `DT_EXPANDED` (`DTHoomans`) across SP/MP; delete legacy `tests/support/test.lua` and `tests/test_config.lua`.
- **Acceptance:** 100% PASS Tier 0–2 across both DT profiles under `lua5.1`; 0 orphans; 0 baseline failures.

### Phase T4 — `ProjectHoomans` Aggressive Consolidation & De-Mocking
- **Purpose:** Collapse all 107 `*_presence_boundary_smoke.lua` into Tier 0 `tests/contracts/api_boundaries.lua`; fix all 6 Lua 5.1 failures; purge/update retired symbol tests (`PNC_FishingExecutor`, `PNC_LumberExecutor`, `HydrateCoreActors`, `CORE_GENERATION_REQUIRED`) and stale `42.20–42.22` pins; merge flat + phase-named smokes into 19 cohesive `tests/domains/<domain>/` suites (~65–80 files) in verified domain batches; strip first-party `PNC.*` mocks starting with top 20 offenders onto real production wiring + `pz_boundary_fakes.lua`; split fast Python unit tests from Tier 3 16-minute semantic sweep; delete legacy `tests/support/test.lua`, `domain_bootstrap.lua`, and `tests/test_config.lua`.
- **Acceptance:** 100% PASS Tier 0–2 under `lua5.1` + fast Python; ≥60% token/LOC reduction measured and recorded with zero lost behavioral assertions; 0 root-owned files.

### Phase T5 — Anti-Drift Guardrails & `AGENTS.md` Finalization
- **Purpose:** Enforce strict Tier 0 anti-drift gates across all 3 repos; add concise canonical test invocation rules to each repo's `AGENTS.md`; run full cross-repo Tier 0–2 acceptance and reconcile job docs to `COMPLETE`.
- **Acceptance:** Negative guardrail checks fail on deliberate violations; all 3 repos pass Tier 0–2 cleanly from one command under `lua5.1`; `git diff --check` clean; 0 root-owned files.

---

## Final Outcome (COMPLETE — 2026-12-04)

| Repository | Before (Lua files / Baseline) | After (Lua files / Suites) | File Reduction | Tier 0–2 Result (`lua5.1`) |
| --- | --- | --- | --- | --- |
| `psychopatzCore` | 240 (`230/232` PASS, 8 orphans) | 22 (`20` domain suites, 0 flat smokes, 0 orphans) | **-90.8%** | `PASS 20/20 lua \| py=3/3 \| tier0=8/8` |
| `DynamicTrading` | 106 (`95/98` PASS, 4 `tests/native/*`) | 12 (`10` domain suites, 0 flat smokes, 0 native) | **-88.7%** | `PASS 10/10 lua \| tier0=8/8` |
| `ProjectHoomans` | 1,329 (`1,234/1,240` PASS, 80 `tests/native/*`, 107 presence-boundary) | 97 (`76` domain suites + `1` Tier 0 `api_boundaries.lua` contract + fixtures/benchmarks, 0 flat smokes, 0 native) | **-92.7%** | `PASS 76/76 lua \| py=1/1 \| tier0=8/8` |
| **Total (3 mods)** | **1,675 Lua files (11 failures, 84 native)** | **131 Lua files (106 domain suites + 1 contract, 0 failures, 0 native)** | **-92.2%** | **100% PASS (0 root-owned files)** |
