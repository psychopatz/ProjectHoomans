# Progress: TestPipelineModernization

**Parent goal:** IN PROGRESS
**Current phase:** Phase T1 — Canonical Test Kernel & Unified Runner (`psychopatzCore`)

## Accepted
- **Phase T0 — Charter, Freeze, Native Harness Removal & Hygiene:**
  - Verified host switched cleanly to `Lua 5.1.5` (`/usr/bin/lua` & `/usr/bin/lua5.1`; `lua5.3` purged) and 0 root-owned files remain in `ProjectHoomans/tests/`.
  - Removed all 84 unused `pz-runtime-harness` native test fixtures from `HEAD` (`ProjectHoomans/tests/native/`: 80 files; `DynamicTrading/tests/native/`: 4 files).
  - Added `.cbmignore` hygiene to `psychopatzCore`, `DynamicTrading`, and `ProjectHoomans`.
  - Captured verified live Lua 5.1 baseline across all 3 repos (immediately exposing 7 real Lua 5.1/Kahlua2 bugs masked by Lua 5.3) and froze `DISPOSITION_MANIFEST.json`.

## Current Evidence (Lua 5.1.5 Baseline)
- `psychopatzCore`: 230/232 Lua PASS (2 failing: `psychopatz_map_debug_tools_smoke`, `psychopatz_storage_perf_and_framing_smoke`); `profiler` Python 57/57 PASS; `steam_uploader_gui` Python 9/9 import error.
- `DynamicTrading`: 95/98 Lua PASS (3 failing: `dt_actor_lifecycle_gc_adoption_smoke`, `dt_m9b_recovery_runtime_smoke`, `dt_trader_roster_conversation_smoke`).
- `ProjectHoomans`: 1,234/1,240 Lua PASS (6 failing under Lua 5.1: `pnc_debug_spawn_menu_smoke`, `pnc_lightweight_runtime_l6_smoke`, `pnc_nameplate_debug_smoke`, `pnc_nameplate_relationship_feedback_smoke`, `pnc_pilot_domain_boundaries_smoke`, `pnc_world_event_dialogue_branching_smoke`).

## Known Gap
- Canonical `psychopatzCore/tools/test_kernel/` does not yet exist; all 3 repos still run legacy diverged runners and `tests/support/test.lua` shims.

## Next Chunk
Implement Phase T1 (`psychopatzCore/tools/test_kernel/`): build the shared Lua 5.1 kernel, `kahlua51_guard.lua`, `@b42-class`-annotated `pz_boundary_fakes.lua`, `topology_driver.lua`, `contract_matrix_runner.lua`, `b42_signature_guard.py`, `tier0_gates.py`, `manifest_builder.py`, `unified_runner.py`, and self-tests (including negative guardrail proofs).

## Immediate Acceptance
- All `tools/test_kernel/tests/` Lua 5.1 and Python self-tests pass 100%.
- `b42_signature_guard.py` validates every faked Build 42 Java method against `/home/psychopatz/Desktop/Projects/ZomboidDecompiler/output/source/zombie` and fails on injected mismatches.
- `kahlua51_guard.lua` blocks bare `table.sort(t)`.
