# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** Phase B1 complete and verified across all 3 repos (`psychopatzCore`, `ProjectHoomans`, `DynamicTrading`). Advancing directly to **Phase B2**.
- **Phase B1 Verification Evidence:**
  - `psychopatzCore @ 5a5b4435`: `PASS 22/22 lua | py=3/3 | tier0=13/13` (23.32s)
  - `ProjectHoomans`: `PASS 79/79 lua | py=1/1 | tier0=13/13` (44.36s)
  - `DynamicTrading @ ff9abeee`: `PASS 11/11 lua | tier0=13/13` (1.48s)

## Repository State Vector
- `/home/psychopatz/Zomboid/Workshop/psychopatzCore`: `main` @ `5a5b4435` (2 unrelated modified files preserved untouched)
- `/home/psychopatz/Zomboid/Workshop/ProjectHoomans`: `main` (committing B1; 2 unrelated modified files preserved untouched)
- `/home/psychopatz/Zomboid/Workshop/DynamicTrading`: `main` @ `ff9abeee` (clean)

## Critical Context
1. **Do not revive CodeBuilder.** All dialogue authoring uses runtime `ConvoDSL` (`.convo` files under `common/media/translation/<LANG>/ConvoBlocks/`).
2. **Do not patch vanilla PZ files.** Native Build 42 Java events (`OnWeatherPeriodStart`/`Stage`/`Complete`/`Stop`, `OnElectricityChanged`) are now live in `PC_EngineSignals.lua`.
3. **Single-agent sequential execution only** (zero swarm / zero sub-agents).
4. **Canonical test authoring:** Put new Lua tests in `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("<ModName>")`, mock only the PZ engine boundary, run `python3 tests/run_tests.py --rebuild-manifest`, and verify with `python3 tests/run_tests.py --suite all`.
5. **Preserve unrelated work:** Stage only exact phase-owned files; commit `psychopatzCore` first, then `ProjectHoomans`. Never push or launch native PZ.
