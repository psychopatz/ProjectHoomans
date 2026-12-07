# Phase D Forensic Audit: Silence, Sandbox Wiring, Blank Bubble & Split-System Bypasses

- **Audit Date:** 2026-12-07
- **Scope:** `ProjectHoomans`, `psychopatzCore`, `DynamicTrading` (read-only forensic pass before Phase D edits)
- **Baseline HEADs:** `ProjectHoomans @ 396b92e61`, `psychopatzCore @ 94bbe0d4`, `DynamicTrading @ ff9abeee`

---

## 1. Sandbox Options Audit Matrix

Authoritative option in `Contents/mods/ProjectHoomans/42.23/media/sandbox-options.txt`:
- `ProjectHoomans.ChatterDensity` (`enum`, `numValues = 3`, `default = 2`; `1 = Quiet`, `2 = Cinematic`, `3 = Lively`)

| Subsystem / File | Reads `ChatterDensity`? | Current Behavior | Phase D Action |
| :--- | :---: | :--- | :--- |
| `shared/PNC/Core/Base/PNC_Sandbox.lua` | **YES** | `ChatterDensity()` clamps `1..3` (default `2`); `ChatterDensityProfile()` maps to `"quiet"` / `"cinematic"` / `"lively"`. | Keep backward-compatible; support `0` / `"off"` / `"silent"` in `ConversationDirector.GetSandboxTuning()` when explicitly configured or overridden. |
| `server/PNC/Semantics/PNC_ConversationDirector.lua` | **YES** | `GetDensityProfile()` scales `thresholdScale` (`1.25 / 1.00 / 0.80`) and `cooldownScale` (`1.65 / 1.00 / 0.65`). | Promote to authoritative `Director.GetSandboxTuning()` returning unified `level`, `name`, `ambientEnabled`, `thresholdScale`, `cooldownScale`, `envCheckIntervalMs`, `floorGapMs`, `clientAmbientCadenceMs`, `banterGlobalCooldownMs`, `banterGroupCooldownMs`. |
| `server/PNC/Semantics/PNC_SemanticDialogueBeats.lua` | **NO** | Hardcodes `FLOOR_GAP_MS = 1650`, hook `cooldownMs`, and `FloorByBubble` spacing. | Scale floor gap and non-urgent hook cooldowns via `GetSandboxTuning()`; silence non-urgent ambient hooks when `ambientEnabled == false`. |
| `server/PNC/Semantics/PNC_SemanticDialogueBeats_Environment.lua` | **NO** | Hardcodes `ENV_CHECK_INTERVAL_MS = 10000`. | Read `tuning.envCheckIntervalMs` dynamically in `CheckEnvironment`. |
| `server/PNC/Semantics/Beats/PNC_SemanticBeats_GroupBanter.lua` | **PARTIAL** | Applies `density.cooldownScale` to post-emit cooldowns only; ignores `ambientEnabled == false` and misses nearby non-squad pairs. | Read `GetSandboxTuning()`, respect `ambientEnabled == false`, and add bounded nearby neighbor/roamer 1–2 turn exchanges. |
| `server/PNC/Semantics/Beats/PNC_SemanticBeats_StrangerEncounters.lua` | **PARTIAL** | Applies `density.cooldownScale` to `STANDOFF_COOLDOWN_MS` / `REUNION_COOLDOWN_MS` only. | Respect `GetSandboxTuning()` (`cooldownScale` and `ambientEnabled`). |
| `server/PNC/Semantics/Beats/PNC_SemanticBeats_WeatherAndExposure.lua` | **NO** | Hardcodes `WEATHER_CONDITION_COOLDOWN_MS = 180000`, `EXPOSURE_GLOBAL_COOLDOWN_MS = 95000`, `EXPOSURE_CONDITION_COOLDOWN_MS = 180000`. | Scale non-urgent weather/exposure cooldowns via `GetSandboxTuning()`. |
| `server/PNC/Semantics/Beats/PNC_SemanticBeats_CompanionNeeds.lua` | **NO** | Hardcodes `CHECK_COOLDOWN_MS = 10000`, `SUGGEST_COOLDOWN_MS = 180000`, `NEED_REQUEST_COOLDOWN_MS = 180000`, `SELF_NEED_COOLDOWN_MS = 150000`. | Scale non-critical ambient need suggestion cooldowns via `GetSandboxTuning()`. |
| `server/PNC/Tasking/Autonomy/PNC_CoPresenceService.lua` & `SceneAdopters` | **NO** | Hardcodes `DEFAULT_COOLDOWN_MS = 45000` and scene adopter cooldowns. | Scale ambient social cooldowns via `GetSandboxTuning()` when available. |
| `psychopatzCore/.../PsychopatzSocialFlavorClient.lua` | **NO** | Hardcodes `DEFAULT_AMBIENT_CADENCE_MS = 4500`, `DEFAULT_FAMILY_COOLDOWN_MS = 30000`, `DEFAULT_SPEAKER_COOLDOWN_MS = 20000`. | Add optional `SetCadenceScale(scale)` / `GetCadenceConfig()` hook (default `1.0`) + zero-cost-when-OFF drop/delivery telemetry observer hook. |

---

## 2. Live Silence & `.convo` Resolution Audit

- **Real `.convo` Pack Load Verification:** Loaded all **153** `.convo` files under `common/media/translation/EN/ConvoBlocks/` with **0 parse errors** and **770 registered pools**.
- **Ambient Beat Resolution Gaps Found:**
  1. `shared/PNC/ConvoEngine/Social/Reaction_Pools.lua` (`DIRECT_EVENT_POOLS`) omits direct event mappings for `ambient_group_banter`, `ambient_npc_introduction`, `ambient_stranger_encounter`, `ambient_chopper_shelter_enter`, `ambient_chopper_shelter_clear`, `ambient_rain_shelter_enter`, `ambient_rain_shelter_clear`, `ambient_world_event_react`, `ambient_player_sight`, and `ambient_neighbor_exchange`. Any beat or probe resolving by `eventType` without explicit `poolID` falls back to generic `semantic.social.reaction`.
  2. `PNC_SemanticDialogueBeats_Environment.lua:199` computes group key as `tostring(tk or rec.factionID or ("solo:" .. tostring(rec.id)))`, ignoring `rec.affiliation.factionID` when `Perception.GetTeamKey` is absent or returns nil.
- **Root Causes of Live Silence Between Nearby Roamers / Same-Faction Neighbors:**
  1. **1-Member Group Isolation:** Independent/roaming NPCs receive unique team keys (`actor:<id>`), so `findCalmGroupsNearPlayer` puts each roamer in its own 1-member group (`#ordered == 1`).
  2. **High-Bar Stranger Encounters Only:** `TryCrossFactionEncounter` only triggers on armed high-wariness standoffs (`>= 0.55`), camped territory challenges, hurt/hungry micro-aid, or already-acquainted reunions; `tryCrossFactionIntroduction` fires once per pair (`not KnowsName`) then cools down for 180s.
  3. **No Passing Neighbor/Roamer Exchange Path:** After introduction (or when two calm roamers/passersby within 6–8 tiles already know each other or share no squad `teamKey`), `CheckGroupBanter` requires `#ordered >= 2 or aud.includesPlayer == true`, so two calm nearby non-squad NPCs never hold a brief 1–2 turn passing exchange.
  4. **Stacked Unscaled Cooldowns:** `ENV_CHECK_INTERVAL_MS (10s)` + `GLOBAL_BANTER_COOLDOWN_MS (28s)` + `GROUP_BANTER_COOLDOWN_MS (55s)` + `SocialFlavorClient.DEFAULT_AMBIENT_CADENCE_MS (4.5s)` stack, making `Lively (3)` feel almost indistinguishable from `Cinematic (2)`.

---

## 3. Blank Conversation Log Bubble & `faction=neutral` Discrepancy Audit

- **Blank NPC Bubble Root Causes (on `"what faction are you with"` and empty semantic/disclosure replies):**
  1. `client/PNC/ConvoEngine/Dialogue/Input_Presentation_Responses_Payloads.lua:198-232`: `payloadsForResponse` returns `{ { key = nil, text = nil, fallback = "" } }` when `decision.response` has no template/text/fallback, instead of returning `{}`.
  2. `client/PNC/ConvoEngine/Dialogue/Input_Presentation.lua:377-408`: `QueueDeterministicResponse` queues every payload in `responses` into `session:queueMessage("npc", payload, ...)` without rejecting empty text/key payloads.
  3. `client/PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Disclosure.lua:176-181`: checks `elseif result.responseText` (in Lua, `""` is truthy) without trimming/checking for non-empty text.
  4. `client/PNC/Conversation/PNC_SemanticSpeechPresentation_Delivery.lua:79-90`: appends `message` to `view.historyPart:addMessage(message)` without verifying non-empty resolved text.
  5. `psychopatzCore/.../PsychopatzConversationSession.lua:135, 233` (`append`, `queueMessage`) and `PsychopatzConversationChat_Layout.lua:22, 48` (`addMessage`, `buildLayout`): zero non-empty text guard; an empty message produces `wrap("") == {}` -> `height = math.max(46, 31) = 46px`, rendering an empty `KRISTI DUCKETT` bubble immediately before `"I'm with Copper Exchange."`.
- **`faction=neutral` Console Log Discrepancy:**
  - `shared/PNC/Core/Pathing/PNC_PathService/PNC_PathService_Logging.lua:42-43` formats `.. " faction=" .. tostring(record.tacticalClass or "unknown")`, mislabeling `tacticalClass` (`"neutral"`) as `faction=`. Actual faction identity lives on `record.affiliation.factionID` (or `record.factionID`).

---

## 4. Split-System / Bypass Audit

- **Direct `Network.SendConversationRelationshipForNPC` callers outside `SpeechTransport`:**
  - `PNC_SocialEventHooks_Treatment.lua:152`
  - `PNC_SocialEventHooks_DamageAdapter_TeammateDelivery.lua:256`
  - `PNC_SocialGreetingService_TryGreet.lua:301`
  - `PNC_FollowerAbandonmentService.lua:424`
  - `PNC_ServerSemanticSocialInteractionCommandHandler.lua:110`
  - `PNC_ServerSemanticInteractionLifecycleCommandHandler.lua:215`
  - `PNC_Necroa_ExposureServer_Social.lua:176`
  - `PNC_ServerInventory_GiftEffects.lua:147`
- **Direct `:Say()` / `addLineChatElement()` callers:**
  - `PNC_CompanionCommandInteractionQueue.lua:38`, `PNC_CompanionCommandPresentation.lua:62` (command fallback), `PNC_PlayerSpeech.lua:178` (player speech), `PNC_Necroa_ZombieCaptionAdapter.lua:55` (zombie caption).
- **Direct `historyPart:addMessage` writers bypassing `Session`:**
  - `PNC_SemanticSpeechPresentation_Delivery.lua:88`, `PNC_PBrainZ_ResponsePresentation.lua:99`.
- **Observatory Tagging Plan (D1):** Tag every delivered utterance in `PNC_BeatDebugModel` / `BeatsAudit` with its origin (`DialogueBeats`, `SceneAdopters`, `StreetInteraction`, `InteractiveConvo`, `Combat`, or `BYPASS_DIRECT`) and flag empty-text or duplicate deliveries.
