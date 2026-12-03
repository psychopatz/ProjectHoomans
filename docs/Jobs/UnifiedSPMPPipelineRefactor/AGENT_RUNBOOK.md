# Agent Runbook: UnifiedSPMPPipelineRefactor

## 1. Execution & Coordination Rules
- **Strict Repo Order:** Always implement, test, and locally commit in dependency order:
  1. `psychopatzCore`
  2. `ProjectHoomans`
  3. `DynamicTrading`
  Never build downstream adopter code against an unverified Core contract.
- **Reuse First:** Always inspect and extend `PC_RuntimeRole.lua`, `PC_Util.lua`, `PC_TickBus.lua`, and `PsychopatzStoreManager.lua` before introducing any new Core module.
- **Zero Shims / Clean New Save:** When migrating a module off raw `isServer()`/`isClient()`, ad-hoc `triggerEvent("OnServerCommand")`, or legacy pre-anchor fallbacks, delete the old path immediately in the same phase.
- **No Hand-Editing Generated ConvoEngine Artifacts:** If any ConvoEngine semantic source changes, regenerate via PsychopatzCore CodeBuilder `reconcile.py --apply` and verify `--check`.
- **No Staging Directories Under Watched `media/`:** Never create temporary directories inside `Contents/mods/**/media/` while PZ could be watching.

## 2. Surgical Discovery & Token Discipline
- Prefer `codebase-memory-mcp` (`search_graph`, `get_code_snippet`, `trace_path`, `get_file_outline`) and bounded line-range reads over full reads of large files.
- Work sequentially as a single agent; do not spawn sub-agents or swarms. Keep edits focused to one phase and one repository boundary at a time.
- Run focused tests during implementation; run full 3-repo suites at phase boundaries (`R0` baseline and `R6` closure, plus repo-local full checks where risk warrants).

## 3. Mandatory Verification Commands (Discover & Verify Locally)
Run commands from each repository root:

- **`psychopatzCore`:**
  - Lua smokes: discover runner/files under `tests/` (e.g., `lua tests/<smoke>.lua` or repo test runner).
  - Python suite: `python3 -m unittest discover -s tools/semantic_harness/tests -p "test_*.py"` and `python3 -m unittest discover -s tools/profiler/tests -p "test_*.py"`.
- **`ProjectHoomans`:**
  - Focused Lua smokes: `lua tests/<smoke>.lua` (e.g., `pnc_population_director_smoke.lua`, `pnc_mp_server_file_guard_smoke.lua`, new dual-topology SP/MP pipeline smokes).
  - Full Lua suite: `python3 tests/run_tests.py --jobs 8`.
  - Benchmarks (R6 non-regression): `lua tests/benchmarks/lightweight_npc_runtime.lua` and `lua tests/benchmarks/npc_replication.lua`.
- **`DynamicTrading`:**
  - Focused & full Lua suite under `tests/` covering both **Standalone** (`PNC == nil`) and **Expanded** (`ProjectHoomans` loaded) profiles.
- **Kahlua2 Static Lint (All 3 Repos):**
  - Run the workspace Kahlua verifier (`pz-verify --kahlua --severity ERROR` or `pz-kahlua-lint --severity=ERROR` — verify exact installed CLI name in `R0`) on every added/modified Lua file. Require **0 errors** and **0 bare `table.sort`**.

## 4. Evidence Tiers (Strict Reporting)
Never overstate test evidence:
`STATIC_ONLY < CODE_VERIFIED < TEST_VERIFIED < HARNESS_VERIFIED < RUNTIME_VERIFIED < SP_VERIFIED < MP_VERIFIED < USER_ACCEPTED`
- Headless Lua dual-topology simulations prove `TEST_VERIFIED`, never `SP_VERIFIED` or `MP_VERIFIED`.
- Do not launch or drive native Project Zomboid unless explicitly authorized by the user.

## 5. Git & Continuity Closure Protocol
- **Never create a new Git branch** in `psychopatzCore`, `ProjectHoomans`, or `DynamicTrading` — always use existing `main`.
- **Never** run `git add -A`, `git push`, `git push --force`, `git reset --hard`, `git rebase`, `git amend`, or `git stash` over unrelated work.
- **At every phase gate (`R0–R6`):**
  1. Confirm all phase acceptance gates pass and record exact commands + outputs in `PROGRESS.md`.
  2. Update `ROADMAP.md` phase status, replace `PROGRESS.md` with current accepted truth, and rewrite `HANDOFF.md` with updated 3-repo commit SHAs.
  3. Run `git diff --check` in every touched repo.
  4. Stage **only** phase-owned paths and commit locally in dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).
  5. Continue automatically to the next mandatory phase until `R6` is closed.
