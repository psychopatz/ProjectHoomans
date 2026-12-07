# Roadmap: Convo & Beat Unification (`B0`–`B4R2` & `C1`–`C5R2` Complete)

## Parent Goal
Make Project Hoomans' conversation and beat system trigger reliably, sound coherent and immersive across SP and Dedicated MP, eliminate split dialogue directors, duplicate queues, and polling overhead, and maintain `< 0.5 ms` average tick cost — strictly by improving the existing `ConvoDSL` + `PC_EngineSignals` + `DialogueBeats` + `ConversationDirector` + `SpeechTransport` + `SocialFlavorClient` architecture in place (zero CodeBuilder, zero vanilla file patches, zero parallel systems).

---

## Completed Foundation (`B0`–`B4R2`)
- `[x]` **Phase B0 — Live Forensic Audit & Plan Freeze (`COMPLETE`)**
- `[x]` **Phase B1 — Kill Silent Drops, Acoustic `CanHear` & Native Build 42 Signals (`COMPLETE`: `psychopatzCore @ 5a5b4435`, `ProjectHoomans @ 9018d0ed8`)**
- `[x]` **Phase B2 — Turn-by-Turn Paced Runner, Bubble Floor, Non-Repetition & Director Consolidation (`COMPLETE`: `ProjectHoomans @ 520660731`)**
- `[x]` **Phase B3 — Retire Polling Watchers, Eliminate O(N)/O(L²) Scans & Unify Direct Emitters (`COMPLETE`: `ProjectHoomans @ 7618b3236`)**
- `[x]` **Phase B4 — Debug Observatory, Full Multi-Repo Acceptance & Performance Gate (`COMPLETE`: `ProjectHoomans @ 8f493bd48`)**
- `[x]` **Phase B4R1 / B4R2 — Post-Audit Repair & 3-Spot Verification Closure (`COMPLETE`: `psychopatzCore @ 30ca1229`, `ProjectHoomans @ bce236686`, `DynamicTrading @ ff9abeee`)**

---

## Phase C: Full Split-System Consolidation & Dynamic Immersion (`C1`–`C5`)

### Phase C1 — Single Paced-Turn Queue & Unified Speech Transport (`ProjectHoomans`)
- **Targets (from `AUDIT_PHASE_C.md` #1 & #2):**
  - Collapse `CombatTargetCallouts.PendingReplies` (`PNC_SemanticCombatTargetCallouts_AllyReplies.lua`) and `SceneAdopters.pendingSceneSteps` (`SceneAdopters.lua`) onto `DialogueBeats`'s single paced-turn queue (`Beats.SchedulePacedStep` / `Beats.StartThread` supporting `allowInCombat = true` and `lane = "scene"` custom deliver callbacks).
  - Remove the separate `server_finish.ally_warn_replies` pump from `PNC_Server_SubsystemPumps.lua` once `Beats.Pump` owns all paced turns; ensure `SceneAdopters` Steps 2–3 re-verify actor liveness, non-combat (when non-combat scene), and acoustic proximity before firing.
  - Fix `PNC_SemanticCombatTargetCallouts.lua:140` to pass `(record.x, record.y)` into `Beats.NotifyExternalSpeech(now, 1500, record.x, record.y)` so combat barks reserve the local bubble floor instead of `"global"`.
  - Route remaining direct speech emitters (`PNC_SemanticCombatReactionService.lua`, `PNC_SocialGreetingService_TryGreet.lua` removing duplicate speech packet send, `PNC_SocialEventHooks_DamageAdapter_*`, `Treatment`, `LeaderLoss`, `FollowerAbandonmentService`) through `PNC_SemanticSpeechTransport.Deliver` (or bubble-floor-aware unified transport) so they inherit acoustic `CanHear`, recent-line LRU, and `BeatsAudit` traces.
- **Acceptance Gate:**
  - Real-runtime SP & MP domain tests prove:
    - Combat ally warning replies and `SceneAdopters` Steps 2–3 advance strictly via `Beats.Pump(now)` with live death/combat abort protection.
    - Combat callouts reserve the local bubble floor only (zero `"global"` floor spillover to distant bubbles).
    - `CombatReactionService` and `SocialGreetingService_TryGreet` respect acoustic `CanHear` and emit zero duplicate greeting packets.
  - `python3 tests/run_tests.py --suite all` + `--tier 0` green.

### Phase C2 — Move Street Acts Into `.convo` & Slim `DialogueMicroBeatDirector` (`ProjectHoomans`)
- **Targets (from `AUDIT_PHASE_C.md` #3):**
  - Create `Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/social/street_interactions.convo` defining `dialogue semantic.social.street` with grounded 1990s Kentucky survivor variants for `GREET`, `AGREE`, `PRAISE`, `ANTAGONIZE`, `CRITICIZE`, `DISAGREE`, `DEFUSE`, `PACIFY` using `[role=...]`, `[rel.tier=...]`, `[actor.style=...]`, and `[mood.primary=...]`.
  - Map `"street.*"` in `Reaction_Pools.lua` to `"semantic.social.street"`.
  - Remove hardcoded English `STREET_ACT_FALLBACKS` prose from `PNC_DialogueMicroBeatDirector.lua` and remove its redundant legacy `DIRECTOR_INDEX` selection fallback so `DialogueMicroBeatDirector` acts purely as a thin `JointSceneLease` + tension/mixin state controller backed by `.convo` + `SpeechTransport`.
- **Acceptance Gate:**
  - `.convo` runtime loader test parses `street_interactions.convo` with 0 errors.
  - SP & MP tests prove `GREET`, `ANTAGONIZE`, and `DEFUSE` resolve varied, personality/relationship-aware lines from `semantic.social.street` (zero hardcoded Lua fallback prose; `opts.surfaceRephraser` still honored).

### Phase C3 — Unify `CombatBanterArbiter` Into `ConversationDirector` (`ProjectHoomans`)
- **Targets (from `AUDIT_PHASE_C.md` #4):**
  - Absorb combat stream coalescing, max-speakers-per-moment, team priority-hold, and burst tracking into `PNC_ConversationDirector.lua` so combat chatter and ambient beats share one admission brain, one saturation/LRU table, and one `BeatsAudit` trace stream.
  - Keep `PNC_ConvoEngine/CombatBanterArbiter.lua` as a minimal zero-state delegating adapter (if external callers/tests still require its API) with zero duplicated cooldown/stream/speaker/family maps.
- **Acceptance Gate:**
  - Existing combat callout / horde / combat observatory tests and new unified director tests prove combat bursts coalesce cleanly, never duplicate cooldown storage, and emit structured `BeatsAudit` traces when Audit is ON (zero cost when OFF).

### Phase C4 — True Event-Driven Needs & Room-Transition World Objects (`ProjectHoomans`)
- **Targets (from `AUDIT_PHASE_C.md` #5):**
  - Add O(1) active-alarm counter fast-path in `PNC_SemanticBeats_HouseAlarm.lua` (`CheckHouseAlarmEnded` skips immediately when `activeAlarmCount == 0`).
  - Wire a dirty-threshold notification from `PNC_NeedsScheduler.lua` (also replacing bare `table.sort` at line 54 with `PNC.Core.Sort` + static comparator) into `PNC_SemanticBeats_CompanionNeeds.lua` and `PNC_SemanticBeats_GroupItemShare.lua` so need-distress and teammate item-share checks only run for live local companions whose needs crossed a hysteresis threshold—retiring blind 10s spatial polling for those two beats.
  - Gate `PNC_SemanticBeats_WorldObjects.lua` (`CheckNearbyWorldObjects`) on room/building or `>= 4`-tile movement delta per anchor so stationary NPCs perform **0** `IsoGridSquare` object scans.
- **Acceptance Gate:**
  - Real-runtime tests prove: stationary NPC triggers 0 `getGridSquare` object scans on repeated `CheckEnvironment` ticks; moving into a new room/square triggers the television vicinity hook; crossing a hunger/thirst threshold in `NeedsScheduler` triggers companion need / item-share evaluation without 10s polling.

### Phase C5 — Dynamic Turn-2 Selection, Speech Performance Unification & Multi-Repo Closure (`ProjectHoomans` + `psychopatzCore` & `DynamicTrading` verification)
- **Targets (from `AUDIT_PHASE_C.md` #6):**
  - Add dynamic Turn $N+1$ responder & stance resolution in `PNC_SemanticDialogueBeats.lua` (optional `resolveNextTurn` callback used by `GroupBanter` and `BuildWorldThread` multi-NPC beats) so Turn 2 dynamically picks the best live calm nearby listener and stance via `ConversationDirector.SelectSuggestionForNPC` **when Turn 2 actually fires**, adapting naturally if someone walked away, joined, or got injured.
  - Unify `PNC_SemanticSpeechPerformance.lua`, `PNC_SecondaryChannel.lua`, and `PNC_SocialGreetingService_TryGreet.lua` so speaking animations, `faceLocation`, bark posture cues, and `VoiceMale*`/`VoiceFemale*` cues go through one coordinated `SpeechPerformance.Perform` seam without double-firing.
  - Attach contextual reply `offerIDs` on player-directed ambient beats (exposure suggestions, companion need requests, post-chopper debriefs) so players can respond seamlessly from the inline bar and promote into an interactive `sceneID` only when they engage.
  - Update `convo_beat_performance_test.lua` (24 live NPCs / 3 bubbles, `< 0.5 ms` avg / `< 2.0 ms` peak), run full `python3 tests/run_tests.py --suite all` + `--tier 0` across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, reconcile `docs/01_SYSTEM_MAP.md` and `docs/Jobs/ConvoBeatUnification/*`, and commit locally on `main`.
- **Acceptance Gate:** All 3 repos 100% green, zero split queues/arbiters/fallback prose remaining, `< 0.5 ms` average tick cost verified, `git diff --check` clean, `READY FOR USER LIVE TEST`.
- **Completed SHAs:** `C1 @ 785cf4a80`, `C2 @ 105e5fc16`, `C3 @ a84ec9934`, `C4 @ cfe89aa84`, `C5 @ 2c5caee8e`, `C5R1 @ 0cfdca879`, `C5R2` (`psychopatzCore @ 94bbe0d4`, `ProjectHoomans @ 396b92e61`), `Phase D` (`psychopatzCore @ 80f86c2c`, `ProjectHoomans` Phase D closure commit on `main`).

## Phase D — Director X-Ray Debug, Sandbox Wiring, Blank-Bubble Fix & Live Silence Audit
- `[x]` **D0:** Forensic audit of SandboxVar readers, real `.convo` packs, silence causes, blank bubble root cause, and split-system bypasses (`AUDIT_PHASE_D.md`).
- `[x]` **D1:** Zero-cost-when-OFF X-Ray Debug Observatory (`PNC_SemanticBeats_Audit`, `PNC_BeatDebugModel`, `PNC_BeatDebugWindow`, `PsychopatzSocialFlavorClient`).
- `[x]` **D2:** Authoritative `ConversationDirector.GetSandboxTuning()` + `SyncClientCadence()` wired end-to-end and missing `Reaction_Pools.lua` ambient entries fixed.
- `[x]` **D3:** Blank Conversation Log bubble eliminated, `PathService` faction logging reconciled, and bounded nearby roamer/neighbor 2-turn exchanges enabled in `GroupBanter`.
- `[x]` **D4:** Real-runtime verification (`director_xray_sandbox_and_neighbor_banter_test.lua`, sequential `--suite all` across all 3 repos) and local commit closure on `main`.
