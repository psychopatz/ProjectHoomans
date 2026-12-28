# Progress: Social Affection, Human Cadence & Autonomous Initiative

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** None (`SA1`–`SA5` complete and verified across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`).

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
- [x] **`SA5`** (`psychopatzCore` @ `e1bdb67f` + `b2dcf1ff`, `ProjectHoomans` @ pending local commit, `DynamicTrading` read-only non-regression verified): Closed all 17 verified real-path defects with zero first-party mocks:
  - **Core (`e1bdb67f`, `b2dcf1ff`):** 3-arg `RepeatHistory.GetLastVisitGapHours` reunion reset + smooth tolerance-scaled cadence curves; bounded `AFFECTION_SAFE_LEAD` (priority 1, 0 alias collisions with DT) + explicit negation guards in `PsychopatzSocialNLU.lua`, `PsychopatzSemanticClausePreParser.lua`, and `PsychopatzSemanticParser.lua`; `sandbox_worker.lua` top-level `bond.class`/`bond.kind` resolution.
  - **Hoomans:** Canonical `BuildAffectionMutation` (`mutation.memory`) proven on real `PNC.Relationships.ApplyEventMutation`; Build 42 `CharacterStat.STRESS`/`PANIC` relief; `PNC_Choreography_SocialFeedback.lua` (`<= 350` LOC) + `PNC_Choreography_SocialAutonomous.lua` (`<= 190` LOC) split with unified SP/MP `DialogueStories` action router, `actor.bindingID`, and `opts.worldAgeHours`; duplicate `Choreography/PNC_SocialWitnessService.lua` deleted into canonical `Social/PNC_SocialWitnessService.lua` (`mp_server_file_guard` PASS); server-authoritative `EXPRESS_LOVE`/`MISS_YOU` mutation with `SocialCadence` genuine memory + Stage 4 `-2` approval penalty; `LocalResponse_SelectorContext` preserves all 7 affection predicates + `topic`; `LocalResponse_Resolve` top-level `bond`/`relBond` extraction + `affectionBlocked` dispatch guard + `SOCIAL_KISS_FOREHEAD` refusal preservation; `social.kiss` restricted to `lover` only; natural Hug/Kiss/Forehead-Kiss exact NLU paraphrases + negation guard in `Policy_IntentBranch`; group (`#calm >= 2`) NPC->Player offers + flat wire `offerIDs` + clear-on-reply + `CombatResponseSurface` non-suppressed affection `Submit` with real NPC reply; `NormalizeStartingCompanionState` preserves `interCompanionBondsVersion`; `SocialProvider` reserves 1 contextual affection pill on `TALK TO` (`conversation_landing`) + hides physical pills on Stage 4 `annoyed` + EN/TL `UI.json` keys.
  - **Verification Gates Passed:**
    - `psychopatzCore`: `PASS 61/61 lua | py=19/19 | tier0=18/18`
    - `ProjectHoomans`: `animation_choreography` `PASS 7/7 lua | tier0=18/18`, `mp_server_file_guard` `PASS 1/1 lua | tier0=18/18`, `--tier 0` `PASS 18/18`
    - `DynamicTrading`: `dt_standalone` `PASS 26/26 lua | tier0=18/18`, `dt_expanded` `PASS 26/26 lua | tier0=18/18`
    - `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`: `findings=0` across 42 files
    - Live `convo_sandbox.py` 4-persona matrix (Neutral Stranger, Spouse, Mother, Platonic Friend + negated phrases): 19/19 exact expected variants & parses
    - `pz_anim_verify.py`: `0` errors (`60` `.x` clips, `1958` AnimSet XMLs, `88` blueprint tracks)
    - `pz_verify.py --kahlua --severity WARNING` across all 23 touched Lua files: `0` errors, `0` warnings; `git diff --check` clean across all 3 repos.
