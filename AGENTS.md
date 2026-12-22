# Project Hoomans — Agent Policy

## Repository instruction-file hygiene
Keep `AGENTS.md` small and durable. Never put active goals, phases, Next Chunks, progress, audit findings, or obsolete/historical instructions here—store goal state under `docs/Jobs/<Goal>/` (`ROADMAP.md`, `PROGRESS.md`, `HANDOFF.md`, `ARCHITECTURE.md`). Keep `/goal` bootstraps conversational (no checked-in `GOAL_PROMPT.md`). A phase/chunk is not the parent goal's completion boundary.

## Mod layout
- `Contents/mods/ProjectHoomans/42.23/media/` — active Build 42 runtime Lua, services, UI, registries, and adapters.
- `Contents/mods/ProjectHoomans/common/media/` — version-agnostic assets, declarative definitions, and Build 42 JSON translations (`common/media/lua/shared/Translate/<LANG>/*.json`; no repo-root translation tree).
- **Watched `media/` safety:** While `ProjectZomboid` is running, never create temporary staging directories (e.g. `*.tmpdir`) inside `Contents/mods/**/media/` (`DebugFileWatcher` breaks until game restart). Only create or rename files into place; keep staging outside `media/`.

## Unified SP/MP & Kahlua2 rules
- **Single authority:** Use `PsychopatzCore.RuntimeRole` (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`) and `PsychopatzCore.Players` instead of raw `isServer()`/`isClient()` or server-side `getSpecificPlayer(0)`. Delete superseded branches/shims immediately.
- **Readiness, transport & signals:** Gate world-anchored startup on `PsychopatzCore.WorldReadiness` (`IsSimulationActive()`), route server→client packets through `PNC.Network.SendToPlayer` / `PsychopatzCore.Transport.SendToClient` (zero raw `triggerEvent("OnServerCommand")` copies), and use `PsychopatzCore.EngineSignals` + `PsychopatzCore.TickBus`.
- **Kahlua2 & modularity:** Coarse public APIs, cohesive internals (`<= 350 LOC` target). Use `PNC.Core.Sort` / `PsychopatzCore.Util.sort` with static comparators (zero bare `table.sort`), zero hot-path closures/allocations, iterative loops, `WorldAgeHours` clocks, flat network/ModData payloads, and `PsychopatzCore.Util.safeBoundary` at real boundaries.
- **No `pcall`/`xpcall` for control flow:** Use explicit guards/direct fixes; reserve protected calls strictly for unavoidable external/addon callback boundaries with a reason comment.
- **B42 engine gotchas:** `instanceof` misses unexposed Java classes (e.g. `zombie.iso.Alarm` in SP) — verify in `pz-java-baseline` or check `typeof(obj)` / `getClassSimpleName(obj)`. SP (`AmbientStreamManager`) and MP (`AmbientSoundManager`) can emit different events (`OnWorldSound` vs `OnAmbientSound`). Debug silent beats via `ProjectHoomans.BeatsAudit` (`beats_audit` in Debug Hub).
- **Execution hygiene:** Work sequentially (no swarms); use `codebase-memory-mcp` (`search_graph`, `get_file_outline`, `get_code_snippet`) before broad reads. Search and reuse existing Core / MarketSense / Hoomans modules before writing new helpers or widgets.

## Semantic CodeBuilder generated artifacts
- Canonical semantic source/manifests and the PsychopatzCore CodeBuilder recipe/reconciler (`reconcile.py --check` / `--apply`) are the sole authority. Never hand-edit generated Lua/translation outputs or manually delete suspected leftovers; fix generator lifecycle defects at the source.
- Keep dialogue semantics portable in canonical ConvoEngine source (`psychopatz.convo-engine.v1`), reusable algorithms in Core runtime, and PZ-specific mechanics behind typed adopter adapters. Group generated modules by domain/subdomain before hash sharding (ban `PartNN`/migration-history trees and per-file preserve lists).
- Behavioral acceptance for ConvoEngine/runtime semantics belongs in provider-owned declarative Semantic Test fixtures; keep imperative tests for compiler, GUI, save/native, perf, protocol, and static contracts. Use domain-first names (no `C0A`, `R6`, `A6R2`, `PartNN`, `batch1`).

## Semantic Speech: Scene vs. Beat & Canonical Tokens
- **Scene vs. Beat (`PsychopatzCore.ConvoEngine.SceneLock` via `PNC_SemanticSpeechTransport.lua`):** 1-shot barks use `lane = "beat"` (never lock). Sustained/interactive events (Hold-Up, Surrender, Helicopter, Knox intervention, Trader haggle, Checkpoints) use `lane = "scene"` with `SpeechTransport.AcquireSceneLock(sceneKey, npcIds, { ownerFamily, ownerTopic, minPriority, ttlMs })` (or `lane = "scene", sceneLockMs = ...` via `Beats.BuildWorldThread`) and call `ReleaseSceneLock(sceneKey)` on exit.
- **Unified Lua `Dialogue` standard (replaces `.convo`):** Author **all** new spoken dialogue, stories, and overlays as self-registering pure-data Lua packs under `media/lua/shared/<Mod>/Dialogue/{Social,Stories,Text/<LANG>}/` using `PsychopatzCore/ConvoEngine/Dialogue`, `DialogueStories`, and `DialogueCircle` (see Core `ConvoEngine/DIALOGUE_GUIDE.md`). Zero manual priority numbers, pure ASCII (`-`), 1993 Knox Country voice, closed-end story leaves, `EN` + `TL` overlay parity, and zero inline spoken strings in handlers/UI. Legacy `.convo` files remain read-only until Wave 3 conversion.
- **Canonical tokens (`PsychopatzCore.ConvoEngine.Pronouns` / `TextFilters` — zero legacy shims):**
  - Prefixes: `speaker.*`, `listener.*`, `target.*` only (never `addressee.*`, `victim.*`, `thief.*`, `lost.*`, `delegate.*`).
  - Pronouns: `.name`, `.he_she`, `.him_her`, `.his_her`, `.his_hers`, `.himself_herself`, `.is_are`, `.was_were` (+ `|cap`; never `.sub`/`.obj`/`.pos`/`.poss`/`.ref`/`.subj`/`*_pronoun`).
  - Items/locations: `{slot.item}` and `{scene.location}` only.
  - Filters: `|plural`, `|plural:k`, `|count:k`, `|approx`, `|duration`, `|ordinal`, `|possessive`, `|money`, `|commas`, `|verb:k`, `|a`, `|list`, `|list_a`, `|cap`, `|lower` (never `|s`).

## Canonical test suite
- Run `python3 tests/run_tests.py --suite all` (use `--domain`, `--case`, `--locate`, `--affected`, `--tier 0`, `--tier 3`).
- Place new Lua tests in `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")` (no flat `*_smoke.lua`, no bare `table.sort`, no hardcoded `42.xx` paths, no phase-named files). Run `python3 tests/run_tests.py --rebuild-manifest` when adding/removing tests.

## Git, native runtime & publication
- Stay on existing `main` (never create branches across ProjectHoomans/psychopatzCore/DynamicTrading). Verify local HEAD, dirty work, and worktrees before editing; preserve unrelated work; never blind-pull, force-push, reset, rebase, or auto-stash.
- Local commit != push != Steam Workshop publication. Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
