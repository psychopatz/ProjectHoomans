---
handoff_schema: 1
state: CLEAN_CHECKPOINT
parent_status: IN PROGRESS
primary_repo: /home/psychopatz/Zomboid/Workshop/ProjectHoomans
current_phase: Phase T1 — Canonical Test Kernel & Unified Runner
current_chunk: Build psychopatzCore/tools/test_kernel/ and verify self-tests
---

# Handoff: TestPipelineModernization

## Repository Vector (Pre-T0 Commit)
- `psychopatzCore`: `main` @ `6da931a5` (adding `.cbmignore`)
- `DynamicTrading`: `main` @ `3cf36c92` (removing 4 `tests/native/*` files + adding `.cbmignore`)
- `ProjectHoomans`: `main` @ `2894742e4` (removing 80 `tests/native/*` files + updating `.cbmignore` + creating `docs/Jobs/TestPipelineModernization/*`)

## What Was Verified
- Host Lua runtime switched to `Lua 5.1.5` (`lua5.3` purged); 0 root-owned files in `ProjectHoomans/tests/`.
- Live Lua 5.1 baseline run exposed 7 real Lua 5.1/Kahlua2 compatibility failures across `psychopatzCore` (1) and `ProjectHoomans` (6), plus 4 pre-existing baseline failures (`psychopatzCore`: 1, `DynamicTrading`: 3).
- `pz-runtime-harness` permanently removed from the active 3-mod test pipeline (84 `tests/native/*` files removed from `HEAD`; external `pz-runtime-harness` repo untouched).

## Exact Resume Action
1. Commit Phase T0 locally across `psychopatzCore`, `DynamicTrading`, and `ProjectHoomans`.
2. Build `psychopatzCore/tools/test_kernel/` (Lua 5.1 kernel + guards + boundary fakes + topology driver + contract matrix runner + Python unified runner + B42 signature guard + Tier 0 gates + manifest builder).
3. Run and verify all kernel self-tests and negative guardrail tests under `lua5.1` and `python3`.
4. Commit Phase T1 locally in `psychopatzCore` and proceed to Phase T2 (`psychopatzCore` suite migration).
