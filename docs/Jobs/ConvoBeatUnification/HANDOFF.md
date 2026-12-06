# Handoff: Convo & Beat Unification (`ConvoBeatUnification`)

## Session Baton
- **Status:** Phase **C1** complete and verified (`ProjectHoomans`: `PASS 83/83 lua | py=1/1 | tier0=13/13`, 53.73s). Advancing directly to **Phase C2**.
- **Phase C1 Deliverables:**
  - Single server paced-turn queue (`DialogueBeats.SchedulePacedStep`, `CountPendingByTag`, `CancelPendingByTag`, `PumpByTag`) absorbing `CombatTargetCallouts` ally replies and `SceneAdopters` Steps 2..N; removed separate `server_finish.ally_warn_replies` pump and `pendingSceneSteps` array.
  - Fixed global floor straggler in `PNC_SemanticCombatTargetCallouts.lua` (`NotifyExternalSpeech(now, 1500, record.x, record.y)`).
  - Added `Transport.DeliverToPlayer`, routed `CombatReactionService` and `SocialGreetingService_TryGreet` (single-packet delivery, zero duplicate send) through `SpeechTransport`, and unified external `SendConversationRelationshipForNPC` recent-line LRU + `BeatsAudit` tracking in `PNC_Network_Server_Social.lua`.
