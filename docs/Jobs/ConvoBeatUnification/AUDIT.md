# Forensic Audit (`ConvoBeatUnification` — Phase B0)

Verified against live workspace repositories on `main`:
- `psychopatzCore` @ `ba08652c` (`Contents/mods/PsychopatzCore/{common,42.23}`)
- `ProjectHoomans` @ `b9b162b22` (`Contents/mods/ProjectHoomans/{common,42.23}`)
- `DynamicTrading` @ `ff9abeee` (`Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}`)
- `pz-java-baseline` (Build 42 decompiled Java source for `LuaEventManager.java`, `WeatherPeriod.java`, `AmbientStreamManager.java`, `AmbientSoundManager.java`, `IsoGenerator.java`, `IsoWorld.java`)

---

## 1. Confirmed Authoring & Engine Reality
- **CodeBuilder is retired.** Active dialogue authoring is runtime-streamed **`ConvoDSL`** (`PsychopatzCore/ConvoEngine/ConvoDSL/*`, thin adopter in `ProjectHoomans/.../PNC/ConvoEngine/ConvoDSL/ConvoDSL.lua`) loading **166 `.convo` packs** under `ProjectHoomans/common/media/translation/EN/ConvoBlocks/`. Do not revive CodeBuilder or introduce a second authoring pipeline.
- **No vanilla file patching.** House alarms (`AmbientStreamManager`/`AmbientSoundManager`), weather (`WeatherPeriod`/`ClimateManager`), and hydro power/water (`IsoWorld`) run in compiled Java. Patching vanilla Lua wrappers also risks mod conflicts.

### Verified Build 42 Native Java Event Coverage (`pz-java-baseline`)
| Signal | Java Event Status | Verified Emitter(s) | Target Intake |
| :--- | :--- | :--- | :--- |
| House Alarms / World Sounds / Ambient Meta | **LIVE** (`OnWorldSound` SP, `OnAmbientSound` MP) | Already normalized in `PC_EngineSignals.lua` | Keep in `PC_EngineSignals` |
| Thunder / Lightning | **LIVE** (`OnThunderEvent`) | Already normalized in `PC_EngineSignals.lua` | Keep in `PC_EngineSignals` |
| TV / Radio Text | **LIVE** (`OnDeviceText`) | Already normalized in `PC_EngineSignals.lua` | Keep in `PC_EngineSignals` |
| Weather Periods (Rain/Storm/Blizzard/Fog/Clear) | **LIVE** (`OnWeatherPeriodStart`, `OnWeatherPeriodStage`, `OnWeatherPeriodComplete`, `OnWeatherPeriodStop`) | `WeatherPeriod.java:302,430,1063,1144` | **Add `WEATHER_PERIOD` to `PC_EngineSignals.lua`** |
| Electricity Shutoff & Generators | **LIVE** (`OnElectricityChanged`) | `AmbientStreamManager.java:636`, `AmbientSoundManager.java:249`, `IsoGenerator.java:551,641` | **Add `ELECTRICITY_CHANGED` to `PC_EngineSignals.lua`** |
| Rain Start / Weather Change / Dusk | **DEAD** (`OnRainStart`, `OnChangeWeather`, `OnDusk`) | Registered in `LuaEventManager.java` only; 0 Java callers | Never hook dead events |
| Water Shutoff, Exposure Dwell, Helicopter Active | No dedicated Java event | Engine state getters | Run on native `Events.EveryTenMinutes` (never `OnTick`) |

---

## 2. Four Uncoordinated Dialogue Brains (Split-Authority Defects)
1. **`DialogueBeats` + `ConversationDirector`** (`server/PNC/Semantics/PNC_SemanticDialogueBeats.lua`, `..._Environment.lua`, `PNC_ConversationDirector.lua`, + 22 files under `Semantics/Beats/` ~360 KB): Owns overhead beats, banter, state watchers, StoryRecall, and global `NextFloorAt`.
2. **`SceneAdopters` + `SocialDirector` + `SocialConversation`** (`server/PNC/ConvoEngine/Interaction/SceneAdopters*.lua`, `shared/PNC/ConvoEngine/Social/Director.lua`, `SceneTransport.lua`): Runs `socialConversation:Run(..., { maxSteps = 3 })` **synchronously in one tick** (`SceneAdopters.lua:142–150`), blasting all 3 turns at once into `SocialFlavorClient`.
3. **`DialogueMicroBeatDirector` + `StreetInteraction`** (`server/PNC/ConvoEngine/Social/PNC_DialogueMicroBeatDirector.lua`, `PNC_StreetInteractionService.lua`): Only called by `PNC_SocialGreetingService.HandleStreetAct` and `PNC_UnifiedAIDebugService`. `selectBeatAndBehavior` (`PNC_DialogueMicroBeatDirector.lua:206–295`) feeds hardcoded dummy stats (`confidence=0.7, approval=0, panic=0, immediateDanger=false`), sets `canonicalText = tostring(act)` (`"GREET"`), and **never calls `SpeechTransport` or `SceneTransport`**.
4. **Direct `SendConversationRelationshipForNPC` Emitters (32 call sites across server Lua):** `CombatTargetCallouts`, `CombatReactionService`, `SocialGreetingService_TryGreet`, `SocialEventHooks_*` (CombatAwareness, DamageAdapter, LeaderLoss, Treatment), `FollowerAbandonmentService`, `MedicalCareExecutor_Supply`, `ServerInventory_GiftEffects`, `Necroa_ExposureServer_Social`. Only `CombatTargetCallouts` notifies `Beats.NotifyExternalSpeech`.

---

## 3. Six Verified Root Causes of Silent, Awkward & Expensive Beats
1. **Cooldown & Floor Burn-on-Drop (`PNC_SemanticDialogueBeats.lua:608–626`):** `Beats.Emit` returns `tid ~= nil, tid`, which is **always `true`** even when `openOk == false` (`ResolveLine` nil, `CanHear` false, 0 players heard). Callers (`GroupBanter`, `WeatherAndExposure`, `OnThunderEvent`, etc.) immediately burn 28s–180s cooldowns, `NextFloorAt`, and `ConversationDirector.MarkSpoken`.
2. **Strict Visual LOS Blocking Hearing (`PNC_SemanticSpeechTransport_Resolve.lua:76–91`, `Visibility.lua:137–156`):** `Transport.CanHear` requires `PNC.Perception.CanSeeWorldObject(rec, p) == true` (`CheckTileLOS` + `zDiff < 1` + 12-tile radius). NPCs talking 3 tiles away behind a counter, shelf, doorway, or partition wall are silently dropped.
3. **Four Stacked Suppression Walls + Timing Collision:** A beat passes (1) hook/watcher cooldowns, (2) `ConversationDirector.EvaluateCandidate`, (3) `SpeechTransport.ReserveNeutralCooldown`, and (4) `PsychopatzCore.SocialFlavorClient` (`recentFamily`, `recentSpeaker`, `ambientCadenceMs`, `activeUntil`, `discardSuppressed`). `BuildWorldThread` schedules blind server offsets (`900–4700ms`) while `SocialFlavorClient.computeFloorHold` holds `1800–3800ms` (or `4500–9000ms` with TTS), causing turns 2–4 to collide or be discarded.
4. **1ms × 10s Watcher Carousel Starvation & Startup Deadlock (`PNC_SemanticDialogueBeats_Environment.lua:424–489`):** `CheckEnvironment` runs every 10s with `envBudgetMs = 1` across 9 tasks (taking up to 90s for one rotation). Task #5 (`CheckGroupBanter`) is gated on `Beats.LastWeather ~= nil`, which isn't populated until Task #8 (`CheckWeatherAndExposure`) runs—deadlocking banter on startup.
5. **Pre-Baked Static Threads:** `BuildWorldThread` (`PNC_SemanticDialogueBeats_Environment.lua:252–407`) freezes all 2–4 speakers, roles, and delays at `T = 0` without re-evaluating combat danger, proximity, or mood when turns 2–4 fire.
6. **O(N) / O(L²) Polling & Kahlua2 Hot-Path Overhead:**
   - `CheckCompanionNeeds` (`PNC_SemanticBeats_CompanionNeeds.lua:1079`) runs `PNC.Registry.ForEach` across **all** registry records (not bounded to local live NPCs).
   - `CheckGroupItemShare` (`PNC_SemanticBeats_GroupItemShare.lua:872`) runs `PNC.Registry.ForEach` followed by an **O(L²)** nested donor/recipient scan with inventory item searches.
   - `CheckNearbyWorldObjects` (`PNC_SemanticBeats_WorldObjects.lua:206`) scans grid squares inspecting up to 128 IsoObjects via `pcall` every 15s.
   - Hot-path inline `table.sort` closures exist in `PNC_SemanticDialogueBeats.lua:149,604`, `PNC_SemanticBeats_GroupBanter.lua:366,455`, `PNC_DialogueMicroBeatDirector.lua:669,708,779`, `PNC_BeatDebugModel.lua:93`, and `CheckEnvironment` allocates 9 closures every cycle.

---

## 4. Disposition Manifest for Existing `Semantics/Beats/*.lua` (22 Files)
| Category | Files | Target Disposition (Phase B3) |
| :--- | :--- | :--- |
| **Pure Engine/Domain Event Hooks** (Keep thin, event-driven) | `HouseAlarm`, `CombatAssist`, `FinalKill`, `MedicalRescue`, `SkillLevelUp`, `BaseSetup`, `NightCamp`, `Vehicles`, `Television`, `BroadcastClassifier`, `BroadcastRules_StoriesAndOpenBand`, `WorldLoot` | Keep event-triggered; route through unified `Beats.Emit` with zero cooldown burn-on-drop and bubble-scoped floor. Replace `CheckHouseAlarmEnded` polling with a due timer on active alarms only. |
| **Migrate from Polling → `PC_EngineSignals` + `EveryTenMinutes`** | `Utilities`, `WeatherAndExposure`, `StateWatcher`, `DefaultWatchers` | Power shutoff → `ELECTRICITY_CHANGED`; weather transitions → `WEATHER_PERIOD`; thunder → `WEATHER_THUNDER`; water shutoff + exposure dwell/relief + chopper → single `EveryTenMinutes` handler (zero `OnTick` polling). |
| **Eliminate O(N) / O(L²) Scans → Local Bubble / Domain Events** | `CompanionNeeds` (60 KB), `GroupItemShare` (39 KB), `StrangerEncounters` (44 KB), `GroupBanter` (28 KB), `WorldObjects` (19 KB) | Replace `Registry.ForEach` with local live player-bubble `SpatialIndex` queries or domain-emitted need-threshold / co-presence events; cap item-share checks to the active local group only; remove `LastWeather ~= nil` startup gate; run `DeviceText` hooks purely from `PC_EngineSignals.DEVICE_TEXT` and gate object banter to arrival/room-entry transitions instead of periodic 128-object cell scans. |
| **Diagnostics** | `Audit` (+ client `PNC_BeatDebugModel.lua`, `PNC_BeatDebugWindow.lua`) | Upgrade to zero-cost-when-OFF structured trace ring (`signal → pool → score/threshold → acousticListeners → floorWaitMs → turnState → dropReason`) and replace bare `table.sort`. |
