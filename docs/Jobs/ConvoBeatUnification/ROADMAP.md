# Roadmap: Convo & Beat Unification (`B0`–`B4`)

## Parent Goal
Make Project Hoomans' conversation and beat system trigger reliably, sound coherent and immersive across SP and Dedicated MP, eliminate split dialogue directors and polling overhead, and maintain `< 0.5 ms` average tick cost — strictly by improving the existing `ConvoDSL` + `PC_EngineSignals` + `DialogueBeats` + `ConversationDirector` + `SpeechTransport` + `SocialFlavorClient` architecture in place (zero CodeBuilder, zero vanilla file patches, zero parallel systems).

---

## Phases & Acceptance Gates

### Phase B0 — Live Forensic Audit & Plan Freeze (`COMPLETE`)
- **Deliverables:**
  - Verified live repo state (`psychopatzCore @ ba08652c`, `ProjectHoomans @ b9b162b22`, `DynamicTrading @ ff9abeee`) and Build 42 Java event emitters in `pz-java-baseline`.
  - Frozen disposition manifest for all 4 dialogue brains, 22 `Semantics/Beats/*.lua` modules, and 32 `SendConversationRelationshipForNPC` call sites in `AUDIT.md`.
  - Written canonical job docs under `docs/Jobs/ConvoBeatUnification/`.
- **Gate:** Verified on disk; ready for B1 execution.

### Phase B1 — Kill Silent Drops, Acoustic `CanHear` & Native Build 42 Signals
- **Owned Repos & Paths:**
  1. `psychopatzCore`:
     - `common/media/lua/shared/PsychopatzCore/Events/PC_EngineSignals.lua`: Add `WEATHER_PERIOD` (`OnWeatherPeriodStart`/`Stage`/`Complete`/`Stop`) and `ELECTRICITY_CHANGED` (`OnElectricityChanged`).
     - `common/media/lua/client/PsychopatzCore/Conversation/PsychopatzSocialFlavorClient.lua`: Ensure admitted `threadID`/`sceneID` continuations are never silently purged by `ambient_cadence`, `family_cooldown`, or `discardSuppressed`.
  2. `ProjectHoomans`:
     - `42.23/media/lua/server/PNC/Semantics/PNC_SemanticSpeechTransport_Resolve.lua` & `PNC_SemanticSpeechTransport.lua`: Replace `CanSeeWorldObject` inside `Transport.CanHear` with acoustic distance + Z + building/room muffling; return explicit drop codes when audit is ON.
     - `42.23/media/lua/server/PNC/Semantics/PNC_SemanticDialogueBeats.lua`: Enforce zero cooldown/floor burn-on-drop (`Beats.Emit` / `Beats.StartThread` return `true` only on actual delivery or verified valid deferral).
- **Acceptance Gate:**
  - New domain tests in `psychopatzCore` and `ProjectHoomans` prove:
    - `WEATHER_PERIOD` and `ELECTRICITY_CHANGED` normalize and dispatch cleanly without errors.
    - Undelivered beats burn **0** hook cooldown, **0** floor time, and **0** `ConversationDirector` saturation.
    - NPCs 3–10 tiles away behind counters/interior walls are heard (`CanHear == true`); different floors / out-of-range remain culled.
    - Multi-turn `threadID` / `sceneID` replies survive `SocialFlavorClient.Pump` cleanly across SP loopback and MP delivery.
  - `python3 tests/run_tests.py --suite all` green in `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (Standalone + Expanded).

### Phase B2 — Turn-by-Turn Paced Runner, Bubble Floor, Non-Repetition & Director Consolidation
- **Owned Repos & Paths (`ProjectHoomans`):**
  - `42.23/media/lua/server/PNC/Semantics/PNC_SemanticDialogueBeats.lua` & `..._Environment.lua`:
    - Replace global `Beats.NextFloorAt` with bubble-scoped floor (`floorByBubble`).
    - Upgrade `BuildWorldThread` / `StartThread` / `Pump` to advance multi-turn threads **one turn at a time** (speech-length + breath-gap pacing, live proximity/combat re-check, non-fatal `ShockingEventBus` pause/resume via `SecondaryChannel`, fatal abort → `ConversationDirector.RecordInterruption`).
  - `42.23/media/lua/server/PNC/Semantics/PNC_ConversationDirector.lua` & `PNC_SemanticSpeechTransport_Resolve.lua`:
    - Add bounded per-speaker recent-realization LRU so `.convo` variant selection avoids immediate repeats.
  - `42.23/media/lua/server/PNC/ConvoEngine/Interaction/SceneAdopters.lua`:
    - Pace multi-step `SocialConversation` turns instead of dumping 3 turns synchronously in 1 tick.
  - `42.23/media/lua/server/PNC/ConvoEngine/Social/PNC_StreetInteractionService.lua` & `PNC_DialogueMicroBeatDirector.lua`:
    - Wire `StreetInteraction` (`GREET`/`ANTAGONIZE`/`DEFUSE`, etc.) to real `.convo` realization + `SpeechTransport.Deliver` using real actor disposition/relationship; remove the hardcoded `0.7 / 0` dummy projection and `canonicalText = tostring(act)` dead end.
- **Acceptance Gate:**
  - Real-runtime Lua tests (no over-mocking first-party modules) prove:
    - 3-turn beat advances turn-by-turn with natural hold + breath gaps.
    - Mid-conversation combat aborts turn 2 cleanly and records a `StoryRecall` interruption; non-fatal shock pauses and resumes.
    - Distant bubble A does not block bubble B's speech floor.
    - Repeated calls to the same pool rotate realizations without immediate back-to-back repeats.
    - `StreetInteraction.HandleStreetAct("GREET" / "ANTAGONIZE" / "DEFUSE")` emits real spoken `.convo` text through `SpeechTransport` in both SP and MP.

### Phase B3 — Retire Polling Watchers, Eliminate O(N)/O(L²) Scans & Unify Direct Emitters
- **Owned Repos & Paths (`ProjectHoomans`):**
  - Dismantle the `1ms × 10s` 9-task `CheckEnvironment` carousel and `Beats.LastWeather ~= nil` startup deadlock in `PNC_SemanticDialogueBeats_Environment.lua`.
  - Subscribe `Utilities` and `WeatherAndExposure` directly to `PC_EngineSignals` (`ELECTRICITY_CHANGED`, `WEATHER_PERIOD`, `WEATHER_THUNDER`).
  - Move water shutoff, exposure dwell/relief (`StateWatcher`/`DefaultWatchers`), and helicopter checks onto one lightweight `Events.EveryTenMinutes` handler (zero `OnTick` polling).
  - Replace `Registry.ForEach` O(N)/O(L²) scans in `PNC_SemanticBeats_CompanionNeeds.lua`, `PNC_SemanticBeats_GroupItemShare.lua`, and `PNC_SemanticBeats_WorldObjects.lua` with bounded local-bubble `SpatialIndex` queries and domain transition triggers (e.g., need-threshold / room-entry / co-presence events).
  - Remove remaining bare `table.sort` calls and hot-path closure allocations across `Semantics/Beats/*`, `PNC_SemanticDialogueBeats.lua`, `PNC_DialogueMicroBeatDirector.lua`, and `PNC_BeatDebugModel.lua` (`PC_Util.sort` / `PNC.Core.Sort` with static comparators).
  - Audit and unify direct `SendConversationRelationshipForNPC` emitters (`SocialGreeting`, `CombatReactionService`, `SocialEventHooks_*`, `Medical`, etc.) so they notify the bubble speech floor (or route through `SpeechTransport`) and never talk over active threads/scenes.
- **Acceptance Gate:**
  - Zero `Registry.ForEach` inside `server/PNC/Semantics/Beats/`.
  - Zero bare `table.sort` inside touched Convo/Beat modules (Tier 0 static gate passes cleanly).
  - Banter fires cleanly on fresh world start without waiting for weather cycles; weather/electricity beats fire immediately on `PC_EngineSignals` events.

### Phase B4 — Debug Observatory, Full Multi-Repo Acceptance & Performance Gate
- **Owned Repos & Paths (`ProjectHoomans`, plus cross-repo verification in `psychopatzCore` & `DynamicTrading`):**
  - Upgrade `PNC_BeatDebugModel.lua` and `PNC_BeatDebugWindow.lua` (strictly zero-cost when Debug/Audit OFF) to inspect live beat/convo decisions (`signal → pool → score/threshold → acousticListeners → floorWaitMs → turnState → dropReason`).
  - Add a repeatable headless benchmark test (`tests/domains/convo/convo_beat_performance_test.lua`) simulating 24 live NPCs across 3 bubbles proving `< 0.5 ms` average and `< 2.0 ms` peak tick cost with zero hot-path regressions.
  - Run full canonical test suites (`python3 tests/run_tests.py --suite all`) across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (Standalone + Expanded), plus `--tier 0` static/Kahlua checks.
  - Reconcile `PROGRESS.md`, `HANDOFF.md`, `ROADMAP.md`, and `docs/01_SYSTEM_MAP.md` to `READY FOR USER LIVE TEST`.
- **Acceptance Gate:** All 3 repos green, benchmark under budget, `git diff --check` clean, local phase commits complete, and concise user SP/MP live test checklist delivered.

### Phase B4R1 / B4R2 — Post-Audit Repair & 3-Spot Verification Closure (`COMPLETE`)
- Closed all post-B4 audit defects across `psychopatzCore @ 30ca1229` and `ProjectHoomans` (real Build 42 `WeatherPeriod` Java methods & stage IDs, `InteractionSceneAdopters` pump & server tick wake with unconditional multi-step `Beats.Pump` regression test, `StreetInteractionService` `scene.lastUtterance` wiring, `Utilities` generator-toggle false-trigger guard, `WeatherAndExposure` `weather_condition_changed` routing, live `director_eval`/`transport_drop` trace capture without recursion, real 2-return `PsychopatzCore.Require("core.shocking_events")` unpack, and hoisted module-scope sort comparators).
- **Acceptance Gate:** `psychopatzCore` 22/22 Lua + 3/3 Py + 13/13 Tier 0; `ProjectHoomans` 82/82 Lua + 1/1 Py + 13/13 Tier 0; `DynamicTrading` 11/11 Lua + 13/13 Tier 0. `READY FOR USER LIVE TEST`.
