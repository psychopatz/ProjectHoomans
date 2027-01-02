# Project Hoomans — Agent Policy

## Repository instruction-file hygiene
Keep `AGENTS.md` small and durable. Never put active goals, phases, Next Chunks, progress, audit findings, or obsolete/historical instructions here—store goal state under `docs/Jobs/<Goal>/` (`ARCHITECTURE.md`, `ROADMAP.md`, `PROGRESS.md` — no `HANDOFF.md`). Keep `/goal` bootstraps conversational (no checked-in `GOAL_PROMPT.md`). A phase/chunk is not the parent goal's completion boundary.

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
- **Execution hygiene:** Work sequentially (no swarms); default to `rg` + targeted `read_file` (tight line ranges on >400 LOC files) for Lua/JSON discovery, reserving `codebase-memory-mcp` for `pz-java-baseline` and opt-in structural tracing. Search and reuse existing Core / MarketSense / Hoomans modules before writing new helpers or widgets.

## Semantic Speech, Unified Lua Dialogue & Registries
- **Self-registering registries (`PC_Registry`):** Back extensible definitions (behaviors, facilities, needs, social events, scene director entries) on `PsychopatzCore/Collections/PC_Registry` with order-independent `:Extend()` and `PC_Util.safeBoundary` fault containment.
- **Scene vs. Beat (`PsychopatzCore.ConvoEngine.SceneLock` via `PNC_SemanticSpeechTransport.lua`):** 1-shot barks use `lane = "beat"` (never lock). Sustained/interactive events (Hold-Up, Surrender, Helicopter, Knox intervention, Trader haggle, Checkpoints) use `lane = "scene"` with `SpeechTransport.AcquireSceneLock(sceneKey, npcIds, { ownerFamily, ownerTopic, minPriority, ttlMs })` (or `lane = "scene", sceneLockMs = ...` via `Beats.BuildWorldThread`) and call `ReleaseSceneLock(sceneKey)` on exit.
- **Unified Lua `Dialogue` standard (`0` `.convo` files; CodeBuilder retired):** Author **all** spoken dialogue, stories, and overlays as self-registering pure-data Lua packs under `media/lua/shared/<Mod>/Dialogue/{Social,Stories,Text/<LANG>}/` using `PsychopatzCore/ConvoEngine/Dialogue`, `DialogueStories`, and `DialogueCircle` (see Core `ConvoEngine/DIALOGUE_GUIDE.md`). Zero manual priority numbers, pure ASCII (`-`), 1993 Knox Country voice, closed-end story leaves, `EN` + `TL` overlay parity, and zero inline spoken strings in handlers/UI.
- **Unified Primitive Feeling (`PsychopatzCore.Feeling`):** Never invent parallel Hoomans-only demeanor enums or bespoke social-act routers. Route transient emotional states (including world-event `temporaryDemeanor`, moodle/survival stress, and social-act reactions) through `PsychopatzCore.Feeling` (12 canonical feelings in 4 families; 0 bytes persisted) and `SocialActRegistry.RegisterConsequenceHook`, authoring PH dialogue variants with canonical `feeling` / `feelingFamily` predicates (see Core `Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md`).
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
