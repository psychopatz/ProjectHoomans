# Project Hoomans working rules

## Repository instruction-file hygiene

`AGENTS.md` is always-loaded repository policy. Keep it small, durable, and useful across unrelated goals.

- Never put the active goal, current phase, current Next Chunk, implementation progress, accepted-phase history, migration status, audit findings, or superseded instructions in this file.
- Goal-specific execution truth belongs under `docs/Jobs/<Goal>/`: use that job's roadmap for the full objective and gates, progress ledger for current state, and runbook/architecture documents for job-specific procedure and contracts.
- Do not preserve obsolete instructions here as `HISTORICAL`, `SUPERSEDED`, or `DO NOT EXECUTE`. Git history and job-local historical documents are the archive.
- The executable `/goal` bootstrap is delivered in ChatGPT. Do not create or update checked-in `GOAL_PROMPT.md` files unless the user explicitly changes this repository-wide policy.
- A phase or bounded implementation chunk is an execution unit, not the completion boundary for the parent goal.

## Project Zomboid mod layout

- Treat `Contents/mods/ProjectHoomans/42.23/` as the current Project Zomboid runtime layer. Executable Lua, lifecycle services, UI integrations, registries, and engine/API adapters belong under its `media/` tree.
- Treat `Contents/mods/ProjectHoomans/common/` as version-agnostic packaged content. Keep reusable declarative definitions, translations, animations, clothing, sounds, textures, and similar shared assets under its `media/` tree.
- Keep Build 42 JSON translations at `common/media/lua/shared/Translate/<LANG>/*.json`. Do not create a repository-root translation source tree outside the Project Zomboid mod.

## Unified SP/MP & Kahlua2 structural creed

- **Single authority, zero split systems:** Query `PsychopatzCore.RuntimeRole` (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`) and `PsychopatzCore.Players` instead of raw `isServer()`/`isClient()` or server-side `getSpecificPlayer(0)`. Delete superseded branches and shims rather than keeping dual paths.
- **Unified readiness, transport & signals:** Bind world-anchored startup to `PsychopatzCore.WorldReadiness` (gate generation on `IsSimulationActive()`), route server→client packets through `PNC.Network.SendToPlayer` / `PsychopatzCore.Transport.SendToClient` (zero raw `triggerEvent("OnServerCommand")` copies), and consume SP/MP sound/ambient hooks via `PsychopatzCore.EngineSignals` and `PsychopatzCore.TickBus`.
- **Modular boundaries & Kahlua2 safety:** Keep coarse public APIs with cohesive internal slices (`<= 350 LOC` target for refactored domains). Use `PNC.Core.Sort` / `PsychopatzCore.Util.sort` with static comparators (zero bare `table.sort`), zero hot-path allocations/closures, iterative loops, `WorldAgeHours` simulation clocks, flat network/ModData payloads, and `PsychopatzCore.Util.safeBoundary` at real subsystem boundaries.
- **Execution hygiene:** Work sequentially as a single agent (no swarms); use `codebase-memory-mcp` for structural discovery before broad reads. Before implementing any helper, UI widget, math utility, or taxonomy (e.g. spatial/compass bearings, inline chat widgets, item semantics), search and reuse existing PsychopatzCore / MarketSense / Hoomans modules rather than creating duplicate or split systems.

## Protected calls

- Do not use `pcall` or `xpcall` for normal control flow, input validation, or engine-bug workarounds. Prefer explicit guards and direct fixes.
- Use a protected call only when an external or addon-owned callback is an unavoidable failure boundary after ordinary validation, and document that reason beside the call.

## PZ Build 42 engine gotchas

- `instanceof(obj, "ClassName")` only checks `LuaManager.exposer.typeMap` and returns `false` for unexposed Java classes (e.g., `zombie.iso.Alarm` in SP). Verify exposure in `pz-java-baseline` or also check `typeof(obj)` / `getClassSimpleName(obj)` (which read `Object.getClass().getSimpleName()` directly).
- SP (`AmbientStreamManager`) and MP dedicated server (`AmbientSoundManager`) can emit different Lua events for the same world occurrence (e.g., SP house alarms fire `OnWorldSound` with `zombie.iso.Alarm`, not `OnAmbientSound("burglar2")`). Verify both paths in `pz-java-baseline`.
- For silent dialogue beats, enable `ProjectHoomans.BeatsAudit` (`beats_audit`) in the Debug Hub to inspect registered hooks, cooldowns, state variables, and `Transport.CanHear` (12-tile, same-Z, LOS) drops.

## Never stage a temporary directory under watched `media/`

Project Zomboid recursively watches every loaded mod's `media/` tree with `DebugFileWatcher`. A short-lived staging directory can break the watcher for the rest of the running session.

- While `ProjectZomboid64`/`ProjectZomboid` is running, only write or replace files under `Contents/mods/**/media/` in ways that create a file or rename a file into place.
- Never create a staging directory inside a watched `media/` tree, including `.Foo.lua.<pid>.<uuid>.tmpdir`-style directories.
- Treat `git checkout`, `git stash`, `rsync`, `unzip`, and tooling that stages directory swaps as potentially unsafe while the watched tree is live.
- If a staging directory is required, keep it outside `media/` or stop Project Zomboid first. Restarting the game is the only reliable way to re-arm a broken watcher.

## Git and concurrent-work policy

- Never create a new Git branch for ProjectHoomans work. This standing user rule also applies when coordinating PsychopatzCore and DynamicTrading.
- Use the existing `main` branch for authorized new work only after checking the actual local branch/HEAD, upstream/remote state, dirty worktree, worktrees, and concurrent edits.
- Remote GitHub state does not prove the user's local worktree is clean.
- Preserve unrelated user/agent work. Never use blind `git pull`, force-push, destructive reset, destructive rebase, automatic stash/discard, or conflict resolution that overwrites uncertain changes.
- If safe integration cannot be proven, report the concrete conflict or ownership ambiguity rather than creating another branch or discarding work.

## Semantic CodeBuilder generated artifacts

- Treat canonical semantic source/manifests and the PsychopatzCore CodeBuilder recipe/reconciler as authority. Generated Lua/translation artifacts are downstream output, not hand-edit targets.
- For semantic generation drift or cleanup, use the canonical recipe-driven check/apply workflow. Do not manually delete or patch suspected generated leftovers, and do not infer staleness from hash-suffixed filenames.
- Safe cleanup must be owner-scoped and closed-set: remove only artifacts/keys proven CodeBuilder-owned, preserve authored or mixed-package content, and treat unexpected leftovers as a generator-lifecycle defect to fix at the source.
- Normal semantic content must not grow per-file preserve/retirement lists. Keep dialogue wording in canonical CodeBuilder families, ordinary application/tooling text outside generated ownership, and preserve the accepted ConvoEngine semantic naming/sharding rules (including valid deterministic hash shards and the ban on arbitrary `PartNN`/migration-history source trees).
- Keep reusable dialogue semantics portable: declarative dialogue/behavior/beat/recognition logic belongs in canonical ConvoEngine source, reusable algorithms (for example fuzzy matching/directors/predicates) belong in the standard runtime, and Project Zomboid-specific mechanics belong behind typed adopter capability adapters rather than in the language/compiler core.
- Optimize ConvoEngine for compact human/agent authoring through explicit semantic IDs, shallow package/profile defaults and progressive-disclosure tooling; keep the normalized canonical IR explicit and validation-friendly rather than minifying semantics with cryptic keys or deep inheritance.
- Each adopter owns its game/domain ConvoEngine package and semantic programs; Core owns reusable compiler/stdlib semantics and must not hard-code adopter source roots. Generated grouping must split by coherent semantic domain/subdomain before byte/record safety sharding, generated modules must mirror source-package ownership, and compact hashes are only a last-resort collision fallback.
- Prefer the provider-owned declarative Semantic Test fixture system as the behavioural acceptance authority for ConvoEngine/runtime semantics (dialogue, knowledge, beats, behaviors, realizations, flows/actions and multi-turn outcomes); keep imperative tests for low-level compiler, fixture-engine, GUI, save/native, performance, protocol and static contracts, and migrate behavioural Python orchestration only after fixture parity is proven.
- Keep active semantic tests self-describing and domain-first: fixture paths/suites/case IDs and retained imperative test filenames must describe the current semantic or implementation contract, not historical phase/migration labels such as `C0A`, `R6`, `A6R2`, `PartNN`, or `batch1`; Git history is the provenance archive, and duplicate behavioral fixture authorities are not allowed.

## Canonical test suite

- Run `python3 tests/run_tests.py --suite all` (Lua 5.1.5 + Tier 0 static/B42 signature/`tests/contracts/api_boundaries.lua` gates + fast Python). Use `--domain <name>`, `--case <name>`, `--locate <name>`, or `--affected` for targeted runs, `--tier 0` for static/contract gates only, and `--tier 3` for benchmarks and the slow semantic Python sweep (`tools/providers/pnc/tests`).
- Author new Lua tests under `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")` (no flat root `*_smoke.lua`, no bare `table.sort`, no hardcoded `42.xx` paths, no phase-named filenames). Run `python3 tests/run_tests.py --rebuild-manifest` after adding or removing test files.

## Native runtime and publication authority

- A Git commit or GitHub push is not Steam Workshop publication.
- Do not publish or republish Workshop content unless the user explicitly authorizes that action.
- Do not launch, drive, or require native Project Zomboid as part of ordinary developer-side acceptance unless the active user request explicitly assigns that work.
- When live SP/MP validation is user-owned, complete every developer-implementable code, harness, and regression gate before handing off the remaining live test.

## Semantic Speech: Scene vs. Beat & Canonical Pronouns
- **Scene vs. Beat (`PsychopatzCore.ConvoEngine.SceneLock` via `PNC_SemanticSpeechTransport.lua`):** Short 1-shot reactions (loot remarks, idle chatter, weather, routine combat barks) emit on `lane = "beat"` and never lock the floor. Stateful or sustained dramatic/interactive events (Looter Hold-Up, Surrender Mercy, Helicopter event, Knox Virus intervention, Trader haggle, Checkpoints) MUST emit on `lane = "scene"` and acquire a bounded **Scene Speech Lock** (`SpeechTransport.AcquireSceneLock(sceneKey, npcIds, { ownerFamily, ownerTopic, minPriority, ttlMs })`, or `lane = "scene", sceneLockMs = ...` via `Beats.BuildWorldThread`), releasing via `ReleaseSceneLock(sceneKey)` on completion/interrupt so unrelated beats drop cleanly (`scene_lock_active`) instead of overwriting active scenes.
- **Canonical Actor, Pronoun & Slot Tokens (`PsychopatzCore.ConvoEngine.Pronouns` — Zero Legacy Shims):**
  - Only 3 actor prefixes: **`speaker.*`** (talking), **`listener.*`** (spoken to), **`target.*`** (3rd person talked about). Never use `addressee.*`, `victim.*`, `thief.*`, `lost.*`, or `delegate.*`.
  - Plain-English pronoun suffixes only: `.name`, `.he_she`, `.him_her`, `.his_her`, `.his_hers`, `.himself_herself`, `.is_are`, `.was_were` (plus `|cap`, e.g. `{target.he_she|cap}`). Never use `.sub`, `.obj`, `.pos`, `.poss`, `.ref`, `.subj`, or `*_pronoun`.
  - Canonical item & location tokens: **`{slot.item}`** (never `slot.item.name` or `slot.loot.name`) and **`{scene.location}`** (never `location.phrase`, `place.name`, or `slot.gossip_location`).
  - Smart number & grammar filters (`PsychopatzCore.ConvoEngine.TextFilters`): use `|plural`, `|plural:countKey`, `|count:countKey`, `|approx`, `|duration`, `|ordinal`, `|possessive`, `|money`, `|commas`, `|verb:actorOrCountKey`, `|a`, `|list`, `|list_a`, `|cap`, `|lower` (never `|s`).
