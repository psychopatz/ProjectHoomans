# Architecture: In-Place Convo & Beat Unification

## 1. Guiding Principles
- **Improve in place — zero split systems.** Extend the existing `PC_EngineSignals`, `ConvoDSL` (`.convo`), `ConversationDirector`, `DialogueBeats`, `SceneAdopters`, `SpeechTransport`, and `PsychopatzSocialFlavorClient` modules. Never create a second dialogue engine, a second client speech queue, or revive CodeBuilder.
- **Zero vanilla game-file patching.** Consume native Build 42 Java events cleanly via `PC_EngineSignals` so weather, alarm, and helicopter mods remain 100% conflict-free.
- **Zero cooldown burn-on-drop (Hades rule).** No cooldown, speech floor, saturation window, or `StoryRecall` credit is consumed unless a line is actually resolved and delivered to at least one listener (or queued with a verified valid turn).
- **Dynamic turn-by-turn pacing (RDR2 / Firewatch rule).** Multi-turn beats and NPC scenes advance one turn at a time on a bubble-scoped speech floor, re-checking safety/proximity between turns, pausing for non-fatal distractions, and aborting cleanly into `StoryRecall` on fatal danger.

---

## 2. Unified In-Place Pipeline

```text
[1. EVENT-DRIVEN INTAKE]
  ├─ PsychopatzCore.EngineSignals (SP/MP unified):
  │    HOUSE_ALARM, WORLD_SOUND, AMBIENT_META, DEVICE_TEXT,
  │    WEATHER_THUNDER, WEATHER_PERIOD (NEW), ELECTRICITY_CHANGED (NEW)
  ├─ Domain Transition Emitters (ProjectHoomans):
  │    Combat, Medical, Needs threshold crossing, Loot, SkillLevelUp,
  │    TaskLease, Excursion, CoPresence, StreetInteraction
  ├─ Native Events.EveryTenMinutes (zero OnTick polling):
  │    Water shutoff, Exposure dwell/relief, Helicopter state
  └─ Single Lightweight Local-Bubble Ambient Heartbeat (every 6–8s, SpatialIndex near live players only)
        ▼
[2. SERVER ADMISSION & PACING]
  ├─ ConversationDirector (single scoring, voice chattiness, saturation, StoryRecall, non-repetition LRU)
  ├─ Acoustic Pre-Check (cheap earshot check BEFORE committing cooldowns)
  ├─ Bubble-Scoped Speech Floor (floorByBubble[bubbleKey] instead of 1 global NextFloorAt)
  └─ Turn-by-Turn Thread / Scene Runner (in PNC_SemanticDialogueBeats & SceneAdopters):
       • Lane A ("beat"): transient 1–3 turn dynamic thread (never written to persistent history)
       • Lane B ("scene"): stateful interactive scene (JointSceneLease, player handoff, offers)
       • StreetInteraction (GREET/ANTAGONIZE/DEFUSE): wired directly to .convo + SpeechTransport
        ▼
[3. SINGLE SPEECH TRANSPORT] (PNC_SemanticSpeechTransport)
  ├─ Acoustic CanHear (squared distance + Z-band + room/building muffling; NO visual CheckTileLOS lock)
  ├─ Unified SP loopback / MP sendServerCommand via PNC.Network.SendToPlayer / PC_Transport
  └─ Authoritative semantic/topic cooldown commit ONLY when sent > 0
        ▼
[4. THIN CLIENT PRESENTATION ARBITRATOR] (PsychopatzCore.SocialFlavorClient)
  ├─ Owns presentation floor ONLY (nameplate readability hold, TTS lifecycle finish, emergency preemption, dedupe)
  ├─ Admitted server threadID / sceneID continuations bypass redundant client family/ambientCadence drops
  └─ Optional PBrainZ rephrasing & VoiceGateway TTS remain strictly presentation-only
```

---

## 3. Core Technical Contracts

### A. Native Signals Extension (`psychopatzCore` — `PC_EngineSignals.lua`)
Add two additive signal types with lazy hook registration (zero cost if unsubscribed; 100% compatible with `DynamicTrading` standalone & expanded):
- **`WEATHER_PERIOD`:** Hooks `OnWeatherPeriodStart`, `OnWeatherPeriodStage`, `OnWeatherPeriodComplete`, `OnWeatherPeriodStop` (all verified live in Build 42 `WeatherPeriod.java`). Emits normalized payload `{ phase, stageID, weather, intensity, isRaining, isSnowing, isStorm, isBlizzard, isFog, worldAgeHours }`.
- **`ELECTRICITY_CHANGED`:** Hooks `OnElectricityChanged` (verified live in `AmbientStreamManager.java`, `AmbientSoundManager.java`, `IsoGenerator.java`). Emits normalized payload `{ hydroPowerOn, squareX?, squareY?, squareZ?, worldAgeHours }`.

### B. Acoustic `CanHear` Contract (`PNC_SemanticSpeechTransport_Resolve.lua`)
Replace visual `PNC.Perception.CanSeeWorldObject(rec, p)` inside `Transport.CanHear` with a fast, zero-raycast acoustic check:
- **Vertical (`Z`) gate:** `math.abs(pz - nz) < 1` for normal speech; `<= 1` for shouts/alarms (`priority >= 60` or `acousticClass == "shout"`).
- **Horizontal radius & muffling:**
  - Base radius: `opts.witnessRadius` (default `14` tiles normal, `22` tiles shout/alarm, `8` tiles whisper).
  - If speaker and player are in **different buildings** (one indoors / different `IsoBuilding` reference via safe `getCurrentSquare():getBuilding()`), attenuate radius to `0.55 * baseRadius` (min `7` tiles for normal speech, `14` for shouts) rather than hard-dropping behind a shelf/counter or interior doorway.
  - Same building / both outdoors: full `baseRadius` with zero tile LOS raycast.
- Keep `PNC.Perception.CanSeeWorldObject` strictly for **visual** reactions (spotting wounds, corpses, stealth, gaze).

### C. Zero Cooldown Burn-on-Drop Contract (`PNC_SemanticDialogueBeats.lua`)
- `Beats.StartThread` returns `tid, deliveredOrQueued, failReason`.
- If turn 1 is immediate (`slot <= now`) and `deliverTurn` returns `false`, `Beats.StartThread` **rolls back** the bubble floor reservation, does **not** enqueue dependent replies, and returns `nil, false, failReason`.
- `Beats.Emit` returns `true, tid` **only** when `deliveredOrQueued == true`, and writes `hookCooldowns[h.id]` **only** on `true`.

### D. Turn-by-Turn Dynamic Paced Runner (`PNC_SemanticDialogueBeats.lua` & `SceneAdopters.lua`)
- **Thread state (`ActiveThreads[tid]`):** Stores `{ threadID, bubbleKey, poolID, eventType, domain, topic, family, participants, stepIndex, maxSteps, nextTurnAt, expiresAt, pauseCount, interrupted, ctx, stepsSpec }`.
- **Pacing calculation:** After delivering Turn $N$ with resolved `lineText`, compute:
  `holdMs = clamp(1500 + #lineText * 28, 1800, 4200)` (plus TTS margin when active) + `breathGapMs` (`450–750ms`).
  Schedule `nextTurnAt = now + holdMs + breathGapMs`.
- **Dynamic re-evaluation on Turn $N+1$:**
  - Verify speaker & addressee are still alive, live-present, within acoustic range of each other (`<= 12` tiles), and not in active combat (`runtime.target == nil`, `attackAction == nil`).
  - If a non-fatal `ShockingEventBus` event fired (capped `<= 1` pause per thread), trigger `SecondaryChannel` gaze/bark and shift `nextTurnAt` by `+2200ms` so the thread resumes naturally.
  - If fatal emergency or combat starts, cancel thread cleanly and call `ConversationDirector.RecordInterruption` so `StoryRecall` can naturally follow up later.
  - Select next realization via `.convo` pool + per-speaker **recent-realization LRU** (cap `16` per speaker, `64` speakers max) so NPCs avoid repeating the same phrase back-to-back.
- **`SceneAdopters` parity:** Replace synchronous 3-step loop in `SceneAdopters.lua:142–150` with paced step execution (step 1 immediate; steps 2–3 scheduled via `Beats`/scene pump using the exact same `holdMs + breathGapMs` cadence).
- **Consolidate `DialogueMicroBeatDirector`:** Wire `PNC_StreetInteractionService` (`GREET`/`ANTAGONIZE`/`DEFUSE` etc.) to resolve real `.convo` lines via `SpeechTransport.Deliver` using real actor disposition/relationship (removing the hardcoded `0.7 / 0` projection and `canonicalText = tostring(act)` stub).

### E. Client Presentation Alignment (`PsychopatzSocialFlavorClient.lua`)
- Server `ConversationDirector` + `SpeechTransport` is the **sole authority** for semantic/topic cooldowns.
- Inside `PsychopatzSocialFlavorClient.lua`:
  - Items with an active server `threadID` or `sceneID` (`sameActiveThread` / `sameActiveScene`) must **never** be rejected by `ambient_cadence` or `family_cooldown`, and `discardSuppressed` must not wipe queued follow-up turns of the currently active thread/scene.
  - `speaker_cooldown` on an active multi-speaker thread must never block Speaker B replying to Speaker A, and when Speaker A wraps Turn 3 after Speaker B spoke, the active thread continuity overrides generic `recentSpeaker` suppression.

### F. Performance & Kahlua2 Safety Invariants
- Target tick budget: **`< 0.5 ms` average, `< 2.0 ms` peak** for `server_finish.dialogue_beats` + ambient social triggers at 15–30 live NPCs.
- Zero `Registry.ForEach` full-world scans inside beat evaluators — use `SpatialIndex.QueryNPCs` around live players (`PC_Players` / `Core.ForEachPlayer`) or event-driven triggers only.
- Zero bare `table.sort` — use `PC_Util.sort` / `PNC.Core.Sort` with static module-level comparator functions.
- Zero per-tick closure allocations or debug string building when `BeatsAuditEnabled ~= true`.
- Active caps: `MAX_THREADS = 16`, `MAX_BUBBLES = 16`, `MAX_RECENT_LINES_PER_SPEAKER = 16`, `MAX_TRACE_RING = 64` (allocated/written only when audit/debug is enabled).

---

## 4. Phase C Consolidation Contracts (`C1`–`C5`)

### G. Single Paced-Turn Queue (`DialogueBeats` as Sole Server Turn Scheduler)
- `DialogueBeats` (`PNC_SemanticDialogueBeats.lua`) is the **only** server-side pending-turn scheduler:
  - **Combat Ally Replies (`CombatTargetCallouts`):** Submit follow-up ally replies into `DialogueBeats` (`allowInCombat = true`, `channel = "combat"`, custom `deliver` hook for `DispatchPendingReply`) instead of maintaining a separate `CombatTargetCallouts.PendingReplies` array and `server_finish.ally_warn_replies` pump.
  - **Interactive Multi-Step Scenes (`SceneAdopters`):** Submit Steps 2..N into `DialogueBeats` (`lane = "scene"`, `allowInCombat = (social.topic == "COMBAT")`, custom `deliver` hook calling `SceneTransport`) so Steps 2–3 automatically inherit live death/combat/acoustic-separation checks and `ShockingEventBus` interruption handling instead of running a separate `pendingSceneSteps` queue.

### H. Single Speech Transport & Bubble-Floor Discipline
- All spoken NPC lines (`DialogueBeats`, `CombatTargetCallouts`, `CombatReactionService`, `StreetInteraction`, `SocialGreetingService_TryGreet`, `DamageAdapter`, `Treatment`, `LeaderLoss`, `FollowerAbandonment`) route speech delivery through `PNC_SemanticSpeechTransport.Deliver` (preserving relationship-summary updates without sending duplicate packets).
- Every `Beats.NotifyExternalSpeech` call passes `(now, holdMs, x, y)` so combat/social lines reserve only the local 24-tile bubble floor.

### I. `.convo`-Backed Street Interactions & Unified Combat/Ambient Arbiter
- Street acts (`GREET`, `AGREE`, `PRAISE`, `ANTAGONIZE`, `CRITICIZE`, `DISAGREE`, `DEFUSE`, `PACIFY`) are authored in `common/media/translation/EN/ConvoBlocks/social/street_interactions.convo` (`dialogue semantic.social.street`), mapped in `Reaction_Pools.lua`, with zero hardcoded English fallback prose in `PNC_DialogueMicroBeatDirector.lua`.
- `CombatBanterArbiter` stream/team coalescing and priority-hold state folds into `PNC_ConversationDirector.lua` (keeping `CombatBanterArbiter.lua` as a thin zero-state delegating facade only if external callers/tests require its entry points).

### J. Event-Driven Needs & Room-Transition World Objects
- `PNC_NeedsScheduler.lua` notifies `DialogueBeats` when a live local companion's need crosses a hysteresis threshold, retiring blind 10s spatial polling in `CheckCompanionNeeds` and `CheckGroupItemShare`.
- `PNC_SemanticBeats_WorldObjects.lua` caches each anchor's last `(room/building, quantizedTile)` so stationary NPCs perform **0** `IsoGridSquare` scans; scans run only on room entry or `>= 4`-tile movement.
- `PNC_SemanticBeats_HouseAlarm.lua` tracks `activeAlarmCount` for an O(1) skip when no alarms are ringing.

### K. Dynamic Turn-2 Responder Selection, Seamless Player Handoff & Unified Speech Performance
- `DialogueBeats` supports an optional `resolveNextTurn(thread, now)` callback invoked when Turn $N+1$ becomes due—allowing multi-NPC banter/world threads to dynamically pick the best live calm nearby responder and stance (`ConversationDirector.SelectSuggestionForNPC`) at delivery time rather than freezing Turn 2–4 at `T = 0`.
- `PNC_SemanticSpeechPerformance.Perform` is the single animation + base-game `VoiceMale*`/`VoiceFemale*` + `SecondaryChannel` bark coordinator so greetings, combat callouts, and beats never double-fire audio or gesture animations.
- Player-directed ambient beats (exposure advice, companion need requests, post-chopper debriefs) attach bounded `offerIDs` for non-modal inline quick-replies that promote cleanly into an interactive `sceneID` only if the player responds.
