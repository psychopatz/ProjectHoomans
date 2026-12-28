# Progress: Social Affection, Human Cadence & Autonomous Initiative

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** None (`SA1`–`SA6` complete and verified across `ProjectHoomans`, `psychopatzCore`, and `DynamicTrading`).

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note (Preserve Unrelated Dirty Work) |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `8122d2ba` | 15 unrelated modified files (Portrait/Map/DebugHub/ActorInteraction) - **do not touch or stage** |
| `ProjectHoomans` | `main` | `e20335d9b` | 25 unrelated modified files + 1 untracked camp test - **do not touch or stage** |
| `DynamicTrading` | `main` | `e91803e4` | 7 unrelated modified files + 1 untracked movement file - **read-only verification participant** |

## Verified Live Audit Evidence (Pre-`SA1`)
1. **`"I love you"` unmapped (0 matches across both repos):** `convo_sandbox.py --say "I love you"` returns `parse=?(0%) -> ASK_CLARIFICATION` (triggering the Semantic Telemetry popup). `PsychopatzSocialNLU.lua` covers `FLIRT_PHRASE` and `"i hate you"`, but has no `EXPRESS_LOVE` / `MISS_YOU` social act.
2. **Rigid Kiss/Hug NLU:** `PNC_SemanticCatalog_ConversationPatterns_Social_SpeechActs.lua:206-263` only matches 10 hardcoded literal sequences per act; `convo_sandbox.py --say "hug"` misparses bare `"hug"` as `QUESTION(69%) -> semantic.question.health_state`.
3. **Spouse/Family/Friend Kiss & Hug Rejection:**
   - `TriggerRegistry.PickBest` (`PNC_Choreography_TriggerRegistry.lua:167-172`) and server `isGameplaySocialStartPermitted` (`PNC_Choreography_Authority_Requests.lua:138-178`) gate solely on numeric `minAffinity` (`35`/`45`/`50`/`65`) and ignore `bond`.
   - `StartingCompanionService_Assignment.lua:51-78` writes starting baselines (`lover=90`, `family=85`, `friend=75`) under canonical `ResolvePlayerTargetKey(player)` (UUID), while `PNC_Choreography_ConversationBridge.lua:256` falls back to `"player"`, resolving `affinity = nil` -> client `no_matching_blueprint` / server `debug_not_authorized`.
   - `SocialProvider.lua:59-138` lacks romantic-only kiss guarding (allowing high-approval relatives to pass kiss threshold), omits explicit `family`/`friend` hug rules, uses 3rd-person meta labels (`"Give a hug"`, `"Comfort with a hug"`), and gets crowded out of `TALK TO` by higher-order landing pills.
4. **Robotic Accept, InlineChat Handoff & Seated Preemption:**
   - `SOCIAL_HUG` / `SOCIAL_KISS` route through `COMMAND_ACCEPTED -> "Okay."` (`Policy_Core.lua:112`).
   - `ConversationBridge.hideConversationView` calls `view:setVisible(false)` on headless `InlineChat` hosts instead of hiding/restoring `PNC_InlineChat`.
   - Live `console.txt` logged `facility.living.sit` preemption and 3x `watchdog domain=animation_scene reason=conversation_scene_orphaned` on `npcCyruspatz_MBRY`.
5. **Missing Inter-Companion Family Graph & Ambient Repeat Leak:**
   - `Relationships.SeedReciprocalBond` (`PNC_RelationshipService_Bond.lua:262`) has **0 callers** in `StartingCompanionService` - Mom and Dad currently spawn as strangers (`bondClass = "none"`) to each other and to siblings.
   - `PNC_ConvoSessionService_Delivery.lua` (`recordSessionTopicMemory`) returns early when no player is in `participants`, and `PNC_CoPresenceService_Ambient.lua` fallback submitter does not stamp `StoryCooldownUntil`, causing `convo.camp_rest_break` (`"Been on our feet for hours..."`) to repeat back-to-back in live `console.txt`.
6. **Silent Abort & Overhead Prompt Icon:**
   - `Authority.CloseListeners` (`PNC_Choreography_Authority_Lifecycle.lua:78,217`) has **0 subscribers**, so cancelled/interrupted hugs/kisses end in silence.
   - `PNC_NameplateDialoguePromptIndicator.lua:10` hardcodes `media/ui/emotes/insult.png` (`#@!`); verified native Build 42 textures `media/ui/emotes/thankyou.png`, `media/ui/emotes/comehere.png`, and `media/ui/emotes/wavehello.png` exist on disk for warm/social `promptKind` differentiation.

## Phase Tracker
- [x] **`SA1`** (`psychopatzCore` @ `1333d502`): `SocialInteractionRegistry`, `SocialCadence`, `EXPRESS_LOVE` / `MISS_YOU` NLU & SocialActs, pure-data Lua `Dialogue` packs (`EN` + `TL`), `ConvoHooks` callbacks, domain tests (`27/27 lua`, `18/18 tier0`, `pz_verify` 0 warnings) + local commit.
- [x] **`SA2`** (`ProjectHoomans` @ `b63ebae74`): Self-registering PH affection definitions, compositional NLU, policy/UUID/InlineChat/auto-stand fixes, Mom<->Dad & family `SeedReciprocalBond` backfill (+ `SetDurableBond` before `SetInitialBaseline` fix), ambient repeat fix, domain tests (`6/6 animation_choreography`, `18/18 tier0`, `pz_verify` 0 warnings) + local commit.
- [x] **`SA3`** (`ProjectHoomans` @ `d40c11347`): Server autonomous NPC<->NPC affection (`StartAutonomousSession`), NPC->Player overhead `/` prompt offers + 12h reunion + `promptKind` icon (`thankyou.png` / `wavehello.png` / `insult.png`), `Authority.CloseListeners` memory/relief/afterglow/5-bucket cancel lines + `SocialWitness` banter, domain tests (`7/7 animation_choreography`, `18/18 tier0`, `pz_verify` 0 warnings) + local commit.
- [x] **`SA4`** (All 3 Repos): Initial cross-repo test run completed, then reopened by independent real-path audit (`17` defects found; see `SA5` below).
- [x] **`SA5`** (`psychopatzCore` @ `e1bdb67f` + `b2dcf1ff`, `ProjectHoomans` @ `54201ccac`, `DynamicTrading` read-only non-regression verified): Closed 13/17 defects and achieved 19/19 live `convo_sandbox.py` 4-persona matrix pass (`Stranger`, `Spouse`, `Mother`, `Friend` + negations), real `ApplyEventMutation` memory payload, Build 42 `CharacterStat` relief, `mp_server_file_guard` pass, and `interCompanionBondsVersion` persistence.
- [x] **`SA6`** (`ProjectHoomans`, with `psychopatzCore` & `DynamicTrading` non-regression): Closed all 7 remaining verified live-path runtime/UX defects caught in post-`SA5` audit, backed by real non-mocked E2E tests:
  1. Removed `cadence.Record` side effect from read-only `LocalResponse_Resolve.lua` and mirrored cadence only on pure remote MP clients (`Core.IsClientOnly()`) in `Input_Actions_Social.lua` so SP `Preview` -> `ProcessIR` -> Server `ApplyAffectionSocialEvent` records strictly once (`GetCount == 1` on Turn 1, real `+4` approval + `affection_love` memory, Turns 2–4 `0` delta, Turn 5 `-2` approval).
  2. Allowed `EXPRESS_LOVE`, `MISS_YOU`, and `REFUSE` (with `offerEventRef`) in `PNC_ClientRequests_Semantic.lua` (`RequestSemanticSocialInteraction`) so love/miss-you/rain-check packets reach the server in SP and MP.
  3. Handled `"social.offer.rain_check"` cleanly in `CombatResponseSurface.lua` (grounded polite ack, never `ASK_CLARIFICATION`), routed clicks through open `PNC_InlineChat` host when present, and added active-offer authorization + MP `"Rain check"` clear in `PNC_ServerSemanticSocialInteractionCommandHandler_Handle.lua`.
  4. Replaced non-existent `PNC.Registry.GetLive(npcID)` in `CombatResponseSurface.lua` with real `PsychopatzCore.SocialFlavorClient.Enqueue` (`nameplate = true, tts = true`) plus `PNC.Registry.GetLiveZombie` / `PNC.ClientPresenceSync` fallback.
  5. Honored `preferUrgentInGroup` in `PNC_CoPresenceService_Ambient.lua` (`TryTriggerPlayerAffectionOffer`): urgent triggers (`reunion_12h`, `post_combat_relief`, `comfort_injured`, `grief_support`) fire immediately in groups while plain `quiet_camp` offers gate behind `<= 0.25` (injectable `groupQuietRoll`).
  6. Surfaced the single promoted `conversation_landing` affection pill before first submit in `PNC_InlineChat.lua`, and preferred an active unexpired `CombatResponseSurface` offering NPC (across `resolved.scope or scope`) in `PNC_InlineChatTargets.lua`.
  7. Resolved `resolveRequestedTargetNPC(args, bp)` into `ClearPlayerAffectionOffer` in `PNC_Choreography_Authority_Requests.lua` and forwarded top-level `promptKind` onto `ambientFlavor` in `PNC_SemanticSpeechTransport.lua`.
  8. Added single canonical `PNC.Definitions.SocialAffection.ResolveCanonicalPlayerKey(context, player)` across `LocalResponse_Resolve.lua`, `SocialProvider.lua`, and `Input_Actions_Social.lua` so live SP bare `char_...` UUIDs match server `PlayerCharacters.GetEntityKey` (`player:<account>:char_...`) in `SocialCadence`, plus tightened `InlineChat.GetState` landing-pill and bare-UUID Stage-4 tests.
  - **Verification Gates Passed:**
    - `ProjectHoomans`: `animation_choreography` `PASS 7/7 lua | tier0=18/18`, `mp_server_file_guard` `PASS 1/1 lua | tier0=18/18`, `--tier 0` `PASS 18/18`
    - `psychopatzCore`: `social_conversation` `PASS 27/27 lua | tier0=18/18`, `--tier 0` `PASS 18/18`
    - `DynamicTrading`: `dt_standalone` `PASS 26/26 lua | tier0=18/18`, `dt_expanded` `PASS 26/26 lua | tier0=18/18`
    - `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`: `findings=0` across 42 files
    - `pz_anim_verify.py`: `0` errors (`60` `.x` clips, `1958` AnimSet XMLs, `88` blueprint tracks)
    - `pz_verify.py --kahlua --severity WARNING` across all 10 SA6 touched Lua files: `0` errors, `0` warnings; `git diff --check` clean across all 3 repos.
