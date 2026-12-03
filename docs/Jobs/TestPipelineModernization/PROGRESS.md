# Progress: TestPipelineModernization

**Parent goal:** COMPLETE
**Final phase:** Phase T5 — Anti-Drift Guardrails & `AGENTS.md` Finalization (COMPLETE)

## Accepted Phases
- **Phase T0 — Charter, Freeze, Native Harness Removal & Hygiene:**
  - Switched host Lua runtime to `Lua 5.1.5` (`/usr/bin/lua` & `/usr/bin/lua5.1`); verified 0 root-owned files in `tests/`.
  - Removed all 84 unused `pz-runtime-harness` native fixtures (`ProjectHoomans`: 80; `DynamicTrading`: 4) and added `.cbmignore` hygiene across all 3 repos.
  - Captured live Lua 5.1 baseline and froze `DISPOSITION_MANIFEST.json`.
- **Phase T1 — Canonical Test Kernel & Unified Runner (`psychopatzCore`):**
  - Built `psychopatzCore/tools/test_kernel/` (`kernel.lua`, `kahlua51_guard.lua`, `pz_boundary_fakes.lua`, `topology_driver.lua`, `contract_matrix_runner.lua`, `b42_signature_guard.py`, `tier0_gates.py`, `manifest_builder.py`, `unified_runner.py`) with 100% passing self-tests and negative guardrail proofs.
- **Phase T2 — `psychopatzCore` Suite Migration & Consolidation:**
  - Switched `psychopatzCore/tests/run_tests.py` to `unified_runner.py`; fixed both Lua 5.1 failures (`77` bare `table.sort` + F64 `-0.0` codec bug); adopted all 7 orphaned `tests/radio_os/*` tests; consolidated 240 flat Lua tests into 20 domain suites; fixed `steam_uploader_gui` Python imports; routed `asset_harness` to Tier 3; deleted legacy `tests/support/test.lua`.
- **Phase T3 — `DynamicTrading` Dual-Profile Migration & Consolidation:**
  - Switched `DynamicTrading/tests/run_tests.py` to `unified_runner.py`; fixed 11 bare `table.sort` and all 3 baseline failures; consolidated 102 Lua files into 10 domain suites enforcing `DT_STANDALONE` (`PNC == nil`) and `DT_EXPANDED` (`DTHoomans`); deleted legacy `tests/support/test.lua` and `tests/test_config.lua`.
- **Phase T4 — `ProjectHoomans` Aggressive Consolidation & De-Mocking:**
  - Extracted `tests/support/npc_foundation_fixture.lua` and `tests/support/seed_delta_fixture.lua`.
  - Collapsed all 107 `*_presence_boundary_smoke.lua` files into Tier 0 `tests/contracts/api_boundaries.lua`.
  - Consolidated all 1,133 remaining flat Lua smokes into 76 cohesive domain suites across 18 domains on `psychopatzCore/tools/test_kernel/lua/kernel.lua` (preserving `PNC_FishingExecutor`/`PNC_LumberExecutor` retirement guards in `farming_lumber_fishing`, removing hardcoded `42.20–42.22` pins, fixing all 6 Lua 5.1 failures and cross-mod `DTCommon/SocialPolicy/Registry` real-wiring assertions).
  - Replaced `ProjectHoomans/tests/run_tests.py` with the thin shim to `unified_runner.py`; routed the slow 16-minute `tools/providers/pnc/tests` semantic sweep to `--tier 3`; deleted all 1,240 superseded flat smokes and legacy `tests/support/test.lua` / `tests/test_config.lua`; rebuilt `tests/test_manifest.json`.
- **Phase T5 — Anti-Drift Guardrails & `AGENTS.md` Finalization:**
  - Verified cross-repo Tier 0–2 100% green under `Lua 5.1.5` across all 3 repositories.
  - Updated root `AGENTS.md` in `psychopatzCore`, `DynamicTrading`, and `ProjectHoomans` with the lean canonical `python3 tests/run_tests.py --suite all` invocation and authoring rules.
  - Reconciled `ROADMAP.md`, `PROGRESS.md`, and `HANDOFF.md` to `COMPLETE`.

## Final Verified Evidence (2026-12-04, Lua 5.1.5)
- `psychopatzCore`: `PASS 20/20 lua | py=3/3 | tier0=8/8` (240 -> 22 Lua files, **-90.8%**)
- `DynamicTrading`: `PASS 10/10 lua | tier0=8/8` (106 -> 12 Lua files, **-88.7%**)
- `ProjectHoomans`: `PASS 76/76 lua | py=1/1 | tier0=8/8` (1,329 -> 97 Lua files, **-92.7%**)
- Combined: **1,675 -> 131 Lua test files (-92.2%)**, **0 flat smokes**, **0 `tests/native/*` files**, **0 root-owned files**, **0 failures** across Tier 0–2.
