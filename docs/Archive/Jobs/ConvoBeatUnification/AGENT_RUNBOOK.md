# Agent Runbook: Convo & Beat Unification (`ConvoBeatUnification`)

## 1. Execution Discipline
- **Single-Agent Sequential Flow:** Execute `B1 -> B2 -> B3 -> B4` sequentially as one agent without spawning sub-agents or swarms.
- **Surgical Discovery:** Use `codebase-memory-mcp` (`search_graph`, `get_code_snippet`, `trace_path`) and targeted line-range reads instead of dumping entire large Lua modules.
- **Strict Repo Order:** Always implement and test `psychopatzCore` changes first, then `ProjectHoomans`, then run regression verification in `DynamicTrading` (both Standalone `PNC == nil` and Expanded).
- **Clean In-Place Refactor:** Never keep parallel legacy dialogue brains, fallback shims, or duplicate polling loops after migrating a caller. Delete or fold replaced code in the same phase.

## 2. Coding & Kahlua2 Rules
- **Runtime Topology:** Use `PsychopatzCore.RuntimeRole` (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`) and `PsychopatzCore.Players` — zero raw `isServer()` / `isClient()` / `getSpecificPlayer(0)` on server paths.
- **Kahlua2 Safety:**
  - Zero bare `table.sort` — use `PsychopatzCore.Util.sort` or `PNC.Core.Sort` with static module-level comparators.
  - Zero per-tick closures or hot-path scratch-table churn.
  - Iterative loops only; safe Java interop via `PC_Util.hasMethod` / `PC_Util.className` (never fragile `instanceof` on unexposed Java classes).
  - No `pcall` for normal control flow — guard explicitly; use `PC_Util.safeBoundary` only at genuine external/subsystem boundaries.
  - Flat ModData/network payloads; `WorldAgeHours` for simulation-time logic.
- **Modularity:** Keep refactored files cohesive (`<= 350 LOC` target per slice).
- **Zero-Cost Debug OFF:** Guard all audit logging and trace-ring writes behind `BeatsAuditEnabled == true` so normal gameplay pays zero allocation or formatting overhead.
- **Media Watcher Safety:** Never create temporary staging directories inside `Contents/mods/**/media/`.

## 3. Canonical Test & Verification Commands
Run from each repository root:
- **Targeted fast loop:**
  - `python3 tests/run_tests.py --domain convo` (or `--locate <keyword>` / `--affected`)
  - `python3 tests/run_tests.py --tier 0` (static/Kahlua/B42 signature/API boundary gates)
- **After adding or removing any test file under `tests/domains/<domain>/*_test.lua`:**
  - `python3 tests/run_tests.py --rebuild-manifest`
- **Phase gate acceptance (all participating repos):**
  - `python3 tests/run_tests.py --suite all`
- **Test quality rules:**
  - Use `require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")` (or `"PsychopatzCore"`).
  - Mock **only** the Project Zomboid engine boundary — load real production `ConvoEngine`, `DialogueBeats`, `ConversationDirector`, `SpeechTransport`, `SceneAdopters`, and `SocialFlavorClient` modules so tests catch real integration bugs.
  - Test both **SP loopback** (`isServer=false, isClient=false`) and **Dedicated MP** (`isServer=true, isClient=false`) topologies.

## 4. Git & Phase Checkpoint Procedure
At every phase gate (`B1`, `B2`, `B3`, `B4`):
1. Run phase-gate tests and `--tier 0` static gates in every touched repo (plus `DynamicTrading` verification when Core changed).
2. Run `git diff --check` and inspect `git status -sb` to confirm unrelated dirty files remain completely untouched.
3. Update `ROADMAP.md`, `PROGRESS.md`, and `HANDOFF.md` with exact passing evidence and HEAD hashes.
4. Stage **only** exact phase-owned paths (never `git add -A`) and commit locally on existing `main` (`psychopatzCore` first → `ProjectHoomans` last).
5. Never create branches, push, force-push, rebase, amend, stash, or launch native Project Zomboid unless explicitly authorized.
6. Continue automatically to the next phase until `B4` passes.
