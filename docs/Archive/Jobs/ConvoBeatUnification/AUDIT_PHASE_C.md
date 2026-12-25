# Phase C Split-System & Pipeline Consolidation Audit (`C0`)

Verified against live workspace repositories on `main`:
- `psychopatzCore` @ `30ca1229`
- `ProjectHoomans` @ `bce236686`
- `DynamicTrading` @ `ff9abeee`

Following completion of Phases `B0`–`B4R2`, the core beat firing, acoustic `CanHear`, turn-by-turn pacing, bubble floor, and native Build 42 `PC_EngineSignals` pipeline are working and verified. This C0 audit documents the **6 remaining split systems** inside `ProjectHoomans` so Phases `C1`–`C5` collapse them cleanly without adding any new parallel stack.

---

## 1. Three Parallel Pending-Turn Queues & Pumps
1. **`DialogueBeats.PendingTurns`** (`PNC_SemanticDialogueBeats.lua`) — Turn-by-turn paced, bubble-scoped floor, live combat/separation re-checks, `ShockingEventBus` pause/resume.
2. **`CombatTargetCallouts.PendingReplies`** (`PNC_SemanticCombatTargetCallouts_AllyReplies.lua`, pumped separately in `PNC_Server_SubsystemPumps.lua:295`) — Fixed-delay queue (`500 / 1150 / 1850 ms`) with its own `syncMeta`, `CancelPendingRepliesForThread`, and `PumpPendingReplies`.
3. **`SceneAdopters.pendingSceneSteps`** (`SceneAdopters.lua:86`) — Paced via `Beats.Pump`, but does **not** re-check actor death, active combat, or spatial separation before firing Steps 2–3.

**Target (C1):** Consolidate `CombatTargetCallouts` ally replies and `SceneAdopters` paced scene steps onto one shared paced-turn runner in `DialogueBeats` (supporting `allowInCombat = true` for combat threads and `lane = "scene"` callback delivery for scene steps), removing the separate `server_finish.ally_warn_replies` pump and giving `SceneAdopters` Steps 2–3 full live safety/availability re-checks.

---

## 2. Three Separate Speech Wire Paths & Global Floor Straggler
1. **`PNC_SemanticSpeechTransport.Deliver`** (acoustic `CanHear`, recent-realization LRU, `BeatsAudit` trace ring) — Used by `DialogueBeats`, `CombatTargetCallouts`, and `StreetInteraction`.
2. **`SceneTransport.Deliver` / `DeliverAffordance`** (`CMD_SEMANTIC_SCENE_SPEECH`) — Legitimate interactive scene lane, but needs bubble-floor & live participant checks on paced steps.
3. **Direct `SendConversationRelationshipForNPC` + `SendSocialGreeting` emitters:**
   - `PNC_SemanticCombatTargetCallouts.lua:140` calls `Beats.NotifyExternalSpeech(now, 1500)` **without `(record.x, record.y)`**, polluting the `"global"` floor instead of the local bubble floor.
   - `PNC_SemanticCombatReactionService.lua:330` sends directly through `Network.SendConversationRelationshipForNPC`, bypassing `SpeechTransport`'s acoustic `CanHear`, recent-line LRU, and `BeatsAudit` traces.
   - `PNC_SocialGreetingService_TryGreet.lua:255–270` sends **two** packets (`SendConversationRelationshipForNPC` + `SendSocialGreeting`) and bypasses `SpeechTransport` / `SpeechPerformance`.
   - `SocialEventHooks` (`DamageAdapter`, `LeaderLoss`, `Treatment`) and `FollowerAbandonmentService` emit speech directly via `SendConversationRelationshipForNPC`.

**Target (C1):** Fix `NotifyExternalSpeech(now, 1500, record.x, record.y)` and migrate combat/social reaction speech delivery (`CombatReactionService`, `SocialGreetingService_TryGreet` speech path, `DamageAdapter`, `Treatment`, `LeaderLoss`, `FollowerAbandonment`) through `SpeechTransport.Deliver` while keeping relationship-summary sync intact (zero duplicate packets).

---

## 3. Hardcoded Street-Act Prose & Third Director (`DialogueMicroBeatDirector`)
- `PNC_DialogueMicroBeatDirector.lua:296–305` hardcodes English prose (`STREET_ACT_FALLBACKS`) inside Lua instead of `.convo`, and runs a third selector over legacy `DIRECTOR_INDEX` + `InteractionDirector` exclusively for `PNC_StreetInteractionService` and Debug UI.
- `Reaction_Pools.lua` has no `"street.*"` mapping, so `street.greet` / `street.antagonize` / `street.defuse` fall through to generic `"semantic.social.reaction"`.

**Target (C2):** Author `common/media/translation/EN/ConvoBlocks/social/street_interactions.convo` (`dialogue semantic.social.street`) with personality/relationship/mood/tension predicates (`GREET`, `AGREE`, `PRAISE`, `ANTAGONIZE`, `CRITICIZE`, `DISAGREE`, `DEFUSE`, `PACIFY`), map `"street.*"` in `Reaction_Pools.lua`, remove hardcoded English prose from Lua, and slim `DialogueMicroBeatDirector` into a focused `JointSceneLease` + tension state controller backed by `.convo` realization.

---

## 4. Split Server Arbiters (`CombatBanterArbiter` vs. `ConversationDirector`)
- `ConversationDirector` (`PNC_ConversationDirector.lua`) owns topic saturation, chattiness, StoryRecall, urgency overrides, and recent-line LRU.
- `CombatBanterArbiter` (`shared/PNC/ConvoEngine/CombatBanterArbiter.lua`) maintains a separate set of bounded `Streams`, `Speakers`, `Families`, `Teams`, and `Decisions` maps for `CombatTargetCallouts`, `CombatReactionService`, `CombatAdapter_Awareness_Emit`, and `SceneAdopters_Triggers`.

**Target (C3):** Unify combat stream/team-coalescing and priority-hold arbitration inside `ConversationDirector` (keeping `CombatBanterArbiter` as a thin delegating facade only if external tests require its public signature, or folding directly with zero duplicated cooldown maps) so ambient and combat speech share one admission brain and one `BeatsAudit` trace stream.

---

## 5. Remaining Periodic Polling in `CheckEnvironment`
- `PNC_SemanticDialogueBeats_Environment.lua:528–552` still polls 5 functions every 10s:
  1. `CheckHouseAlarmEnded` — should early-exit in O(1) when `activeAlarmCount == 0`.
  2. `CheckCompanionNeeds` & `CheckGroupItemShare` — `PNC_NeedsScheduler.lua:149–195` already iterates eligible NPCs and updates `IndividualNeeds` + `ConditionStats` (note: line 54 also still has a bare `table.sort`). Emitting a lightweight dirty-threshold notification (`Beats.OnCompanionNeedUpdated(record, now)`) from `NeedsScheduler` for live local NPCs eliminates blind 10s polling when no companion crossed a need threshold.
  3. `CheckNearbyWorldObjects` — only **1** `RegisterObjectBeatHook` exists in the entire codebase (`world_object.television_vicinity` in `PNC_SemanticBeats_Television.lua:263`), yet `WorldObjects` still scans up to 128 `IsoObject`s every 15s even for stationary NPCs. Gate scanning strictly on `(room/building or >= 4-tile movement)` change so stationary NPCs perform **0** grid scans.
  4. `CheckGroupBanter` — remains the single lightweight local-bubble ambient heartbeat.

**Target (C4):** Make `HouseAlarmEnded` O(1)-gated, move `CompanionNeeds` / `GroupItemShare` to dirty-threshold triggers from `NeedsScheduler` (fixing bare `table.sort` in `PNC_NeedsScheduler.lua:54`), and gate `WorldObjects` to movement/room transitions.

---

## 6. Dynamic Turn-2 Selection, Seamless Player Reply Handoff & Unified Speech Performance
- `BuildWorldThread` pre-picks Turn 2–4 speakers and roles at `T = 0` rather than selecting the best calm nearby responder and stance dynamically when Turn $N+1$ actually fires.
- `SpeechPerformance.Perform`, `SecondaryChannel.RequestBark`, and direct `PresentationAnimations.Request` (`SocialGreetingService_TryGreet.lua:244`) run side-by-side with separate voice/animation cooldowns.
- Player-directed ambient beats (exposure advice, companion need requests, road morale, post-chopper debriefs) can surface lightweight contextual `offerIDs` without forcing a modal conversation window unless the player engages.

**Target (C5):** Add optional dynamic responder/act resolution at Turn $N+1$ in `DialogueBeats` (`resolveNextTurn`), unify `SpeechPerformance.Perform` with `SecondaryChannel` / `SocialGreeting` so animations and base-game `VoiceMale*`/`VoiceFemale*` cues never double-fire, wire contextual beat `offerIDs` for player-directed ambient beats, and run full 3-repo + benchmark closure.
