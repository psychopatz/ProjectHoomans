# Roadmap: Social Affection, Human Cadence & Autonomous Initiative (`SA1`–`SA4`)

## Parent Objective
Deliver the full, scalable, memory-backed, non-repetitive **Social Affection & Autonomous Initiative** system across `psychopatzCore` -> `ProjectHoomans` (verifying `DynamicTrading` non-regression), fixing all live `"I love you"` / Hug / Kiss / Spouse / Family / InlineChat / ambient-repeat defects and wiring NPC<->NPC (Mom & Dad, family, friends) plus NPC->Player overhead `/` prompt affection with contextual cancel/witness reactions.

## Non-Goals
- No new polling loops or parallel AI director (extend `PNC_CoPresenceService` + `PNC_ConvoSessionService` + `PNC_Choreography_Authority`).
- No `.convo` files or CodeBuilder artifacts (pure-data Lua `Dialogue` packs only).
- No forced WASD/camera hijacking on NPC->Player hugs (always opt-in via overhead prompt -> `/` reply, or explicit player command/speech).
- No modification or reversion of unrelated pre-existing dirty/untracked files on `main`.
- No remote Git push, Workshop publication, or native Project Zomboid launch.

---

## Phase `SA1` — Core Registries, Human Cadence, NLU Speech Acts & Pure-Data Dialogue (`psychopatzCore`)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore`
1. **Declarative Registry & Cadence Primitives:**
   - Add `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/Social/SocialInteractionRegistry.lua` (`PC_Registry`-backed, order-independent `:Extend()`, `Evaluate(id, rel, ctx)` enforcing despise/enmity/estranged/bond/channel rules, `PickVariant(id, ctx)`).
   - Add `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/Social/SocialCadence.lua` (RAM-only bounded LRU ring, 0 persisted bytes, 4-stage `genuine -> amused -> weirded_out -> annoyed` escalation modulated by numeric `personality` + `ConvoAtmosphere` strain + crisis/reunion resets, unmount/reset cleanup).
2. **Core Social NLU & SocialActRegistry:**
   - Add `EXPRESS_LOVE` and `MISS_YOU` to `PsychopatzSocialNLU.lua` (compositional patterns covering `"i love you"`, `"love you"`, `"love ya"`, `"i love u"`, `"love you too"`, `"love you mom/dad/sis/bro/hon/babe"`, `"i adore you"`, `"you mean the world to me"`, `"i missed you"`, `"glad you're still alive"`, `"thought i lost you"`) and `SocialActRegistry.lua`.
   - Extend `PsychopatzFeeling.lua` (`ResolveStimulus`) to map `EXPRESS_LOVE` and `MISS_YOU` across bond/approval tiers (`flirty`/`happy`/`grateful`/`suspicious`/`annoyed`).
   - Add `EXPRESS_LOVE` / `MISS_YOU` fallbacks in `PsychopatzActorSocialServer.lua`.
3. **Pure-Data Lua `Dialogue` Packs (EN + TL Parity, Pure ASCII `-`):**
   - `common/media/lua/shared/PsychopatzCore/Dialogue/Social/social_acts_love.lua`: `social.act.express_love` and `social.act.miss_you` branching on `bondClass`, `bondKind`, `isEstranged`, `rel.tier`, and `feeling`.
   - `common/media/lua/shared/PsychopatzCore/Dialogue/Social/social_affection.lua`: `social.affection.hug.accept`, `social.affection.kiss.accept`, `social.affection.kiss_forehead.accept`, `social.affection.refuse`, `social.affection.afterglow`, `social.affection.cancelled` (all 5 abort buckets), `social.affection.hug.offer`, `social.affection.kiss.offer`, `social.affection.witness`, `social.affection.spam_amused`, `social.affection.spam_weirded`, `social.affection.spam_annoyed`.
   - `common/media/lua/shared/PsychopatzCore/Dialogue/Stories/social_core_stories.lua`: add closed-end `core.social.affection_moment` story (usable by NPC<->NPC circles and NPC->Player offers).
   - Matching Tagalog (`Text/TL/`) overlays.
4. **Memory Callbacks:**
   - Extend `PsychopatzConvoHooks.lua` (`MEMORY_TEMPLATES`) with `affection_comfort` and `affection_reunion` callbacks (still `MAX_MEMORY_SCAN = 8`, 0 extra persisted bytes).

**Acceptance Gate `SA1`:**
- Add `psychopatzCore/tests/domains/social_conversation/social_interaction_cadence_and_love_test.lua`.
- `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --domain social_conversation && python3 tests/run_tests.py --tier 0` PASS.
- `pz_verify.py --kahlua --severity WARNING` reports 0 errors/warnings on touched files.
- Local commit on `psychopatzCore` `main` (staging only `SA1` files).

---

## Phase `SA2` — Live Affection Fixes, Policy Unification, Family Graph & Ambient Repeat Fix (`ProjectHoomans`)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans`
1. **Self-Registering ProjectHoomans Affection Definitions:**
   - Add `common/media/lua/shared/PNC/Definitions/Social/SocialAffectionInteractions.lua` registering `social.hug`, `social.kiss`, `social.kiss_forehead`, and `social.express_love` onto `PsychopatzCore.ConvoEngine.SocialInteractionRegistry` with context-smart blueprint picker (`kiss_short` in danger/outdoors, `kiss`/`kiss_long` in safe camp, `kiss_forehead`/`hug` for hurt/scared/family) and 1st-person spoken pill copy (`EN` + `TL` JSON keys).
2. **Fix NLU, Policy & Dispatch Pipeline:**
   - Upgrade `PNC_SemanticCatalog_ConversationPatterns_Social_SpeechActs.lua` with compositional Hug/Kiss/Forehead-Kiss patterns (`"hug"`, `"kiss"`, `"forehead kiss"`, `"lets kiss and hug"`, `"i love you, hug me"`) so bare `"hug"` never misparses as `QUESTION(health_state)`.
   - Wire `EXPRESS_LOVE` and `MISS_YOU` through `Policy_IntentBranch.lua` + `LocalResponse_Resolve.lua` + `Input_Actions_Social.lua` (applying `SocialCadence` stages so rapid `"I love you"` spam escalates `genuine -> amused -> weirded_out -> annoyed` and writes real memory/bond deltas on `genuine`).
   - Route `SOCIAL_HUG`, `SOCIAL_KISS`, and `SOCIAL_KISS_FOREHEAD` pre-act replies through `social.affection.*.accept` / `social.affection.refuse` instead of `COMMAND_ACCEPTED -> "Okay."`.
   - Fix `SocialProvider.lua` to query `SocialInteractionRegistry` dynamically (1st-person spoken utterances, strict romantic-only kiss vs. family hug + forehead kiss, despise cutoff respected, guaranteed 1 contextual affection slot in `TALK TO` for spouse/family/friends without crowding core commands).
3. **Fix Player Key Mismatch, InlineChat Handoff & Seated Preemption:**
   - Unify canonical `ResolvePlayerTargetKey(player)` lookup in `PNC_Choreography_ConversationBridge.lua` and `PNC_Choreography_Authority_Requests.lua`, routing eligibility strictly through `SocialInteractionRegistry.Evaluate` (eliminating `"player"` vs. UUID rejection and `"debug_not_authorized"`).
   - Hide and cleanly restore `PNC.Conversation.InlineChat` alongside `ConversationView` in `ConversationBridge` during paired choreography.
   - Preempt/stand seated NPCs (`facility.living.sit`) cleanly before entering paired `MOVING` instead of failing or triggering `conversation_scene_orphaned`.
4. **Inter-Companion Family Graph & Ambient Repeat Fix:**
   - Wire `Relationships.SeedReciprocalBond` in `PNC_StartingCompanionService_Ensure.lua` (+ idempotent repair for already-granted saves) so **Mom <-> Dad = `spouse`**, **Parents <-> Siblings = `mother`/`father`/`son`/`daughter`**, **Siblings <-> Siblings = `brother`/`sister`**, and player spouse <-> player kin = warm `friend`.
   - Fix `PNC_ConvoSessionService_Delivery.lua` (`recordSessionTopicMemory` / `SessionMemory.RecordDiscussed`) and `PNC_CoPresenceService_Ambient.lua` (`resolveSubmitter` cooldown stamping) so `"convo.camp_rest_break"` stops looping back-to-back.

**Acceptance Gate `SA2`:**
- Add `ProjectHoomans/tests/domains/animation_choreography/social_affection_policy_and_nlu_test.lua` proving `"I love you"`, `"hug"`, `"forehead kiss"`, `"lets kiss"`, `"lets kiss and hug"`, spouse/family/friend/despised gates, canonical UUID key resolution, Mom<->Dad reciprocal bond seeding, and non-repeating ambient sessions.
- Targeted domain tests + `--tier 0` + `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `ProjectHoomans` `main` (staging only `SA2` files).

---

## Phase `SA3` — AI Director Autonomous Affection, Overhead `/` Offers, Cancel Lines & Witness Banter (`ProjectHoomans`)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans`
1. **Server-Side Autonomous NPC<->NPC Affection (Mom & Dad, Family, Friends):**
   - Register server-side `DialogueStories` actions `social_hug`, `social_kiss`, `social_kiss_forehead` onto `PNC.Choreography.Authority.StartAutonomousSession` (gated by `SocialInteractionRegistry.Evaluate`, `SocialCadence`, range, non-combat, and per-pair affection cooldown).
   - Upgrade `PNC_CoPresenceService_Topics.lua` and `PNC_CoPresenceService_Ambient.lua` to select `core.social.affection_moment` for bonded pairs (especially Mom & Dad `spouse`, family, close friends) on situational triggers (`post_combat_relief`, `comfort_injured`, `grief_support`, `quiet_camp`), weighted cleanly and strictly rate-limited so it feels rare, human, and grounded.
2. **NPC->Player Overhead Prompt -> Press `/` Initiative:**
   - Add bounded NPC->Player affection offer probe inside `PNC_CoPresenceService_Ambient.lua` (with RAM-only `lastSeenNearPlayerHour` for `>= 12h` reunion detection, 0 save bytes).
   - Deliver via `PNC_ConvoSessionService` -> `SpeechTransport` (`promptKind = "affection"`, `offerIDs` carrying 1st-person 1-tap replies: Hug / Kiss [spouse only] / `"I love you too."` / `"Rain check - not right now."`, ~14s TTL + `> 7`-tile walk-away soft expiry).
   - Generalize `CombatResponseSurface.lua`, `PNC_InlineChat.lua` / `PNC_InlineChatOpen.lua`, and `PNC_NameplateDialoguePromptIndicator.lua` so `promptKind = "affection"` renders `media/ui/emotes/thankyou.png` (`"social"` -> `wavehello.png`, `"tactical"` -> `insult.png`) and pressing `/` opens `TALK TO` pre-targeted with those exact 1-tap 1st-person pills.
3. **Unified `Authority.CloseListeners` Feedback, Cancel Lines & Witness Banter:**
   - Register `Authority.CloseListeners["social_interaction_feedback"]` in `server/PNC/Choreography/PNC_Choreography_SocialFeedback.lua`:
     - **`COMPLETED`:** commits `SocialMemory` + bounded bond/morale deltas + bounded player stress/unhappiness/panic relief (on cooldown) + `SocialCadence` tick + `afterglow` line + `PsychopatzCore.Feeling` sync + `PNC_SocialWitnessService` witness banter (~25% chance, long cooldown, e.g., siblings teasing Mom & Dad).
     - **`ABORTED`:** classifies exact abort reason into the 5 canonical buckets (`voluntary_cancel`, `weapon_drawn`, `danger_combat`, `cramped_blocked`, `distracted_busy`) and emits a grounded `social.affection.cancelled` line via `SpeechTransport` (both Player<->NPC and NPC<->NPC).

**Acceptance Gate `SA3`:**
- Add `ProjectHoomans/tests/domains/animation_choreography/social_affection_director_and_feedback_test.lua` proving: (1) Mom<->Dad autonomous kiss/hug + sibling witness reaction; (2) NPC->Player overhead `/` prompt accept, rain-check, walk-away timeout, and `promptKind` texture selection (`thankyou.png` vs `insult.png`); (3) all 5 cancel/abort reason dialogue reactions; (4) 4-stage rapid-spam escalation (`genuine -> amused -> weirded_out -> annoyed`) + post-combat/reunion reset; (5) memory write + `ConvoHooks` callback; (6) SP loopback + Dedicated MP parity.
- Targeted domain tests + `--tier 0` + `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `ProjectHoomans` `main` (staging only `SA3` files).

---

## Phase `SA4` — Cross-Repo Verification, Sandbox Audit & Closure (`psychopatzCore` · `ProjectHoomans` · `DynamicTrading`)
1. Rebuild manifests (`--rebuild-manifest`) in `psychopatzCore` and `ProjectHoomans`.
2. Run full verification gates:
   - `psychopatzCore`: `python3 tests/run_tests.py --suite all`, `python3 tools/convo_sandbox/convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`, `pz_verify.py --kahlua --severity WARNING`.
   - `ProjectHoomans`: `python3 tests/run_tests.py --suite all`, `pz_anim_verify.py`, `pz_verify.py --kahlua --severity WARNING`.
   - `DynamicTrading`: `python3 tests/run_tests.py --suite all --profile dt_standalone` and `--profile dt_expanded` (zero regressions).
   - `git diff --check` clean on all staged/committed changes across all 3 repos.
3. Update `PROGRESS.md` with final commit SHAs, test/audit counts, and a concise native SP/MP playtest checklist, setting status to **`READY FOR USER LIVE TEST`**.

---

## Phase `SA5` — Audit Hardening & Real-Path Parity (`psychopatzCore` -> `ProjectHoomans`)
Close all 17 line-verified runtime, NLU, persistence, MP-payload, UI, and hygiene defects uncovered during post-`SA4` audit:
1. **`psychopatzCore` (`SA5-Core`):**
   - Fix `SocialCadence.lua:153` (`RepeatHistory.GetLastVisitGapHours(characterUUID, npcID, nowHours)` 3-arg call) and `SocialCadence.lua:214-225` (smooth spouse/high-tolerance progression so `amused` scales with tolerance instead of 3 consecutive `weirded_out` turns).
   - Guard `PsychopatzSocialNLU.lua:575-576` against leading negation (`"i don't love you"`, `"i dont love you"`, `"never loved you"`, `"don't miss you"`) so `optLead` never turns negation into `EXPRESS_LOVE`/`MISS_YOU`.
2. **`ProjectHoomans` (`SA5-Hoomans`):**
   - **Real Memory & B42 Relief (`PNC_Choreography_SocialFeedback.lua`):** Pass full valid `mutation.memory` table (`id`, `type`, `aboutKey`, `createdAt`, `lastEvaluatedAt`, `approvalEffect`, `respectEffect`, `strength`, `decayPerDay`, `permanent`, `retentionClass`, `shareable`, `knowledgeSource`, `tags`) matching `PNC_RelationshipService_EventMutation_Apply.lua:79`; replace B41 `stats:getStress()`/`setPanic()` with B42 `CharacterStat.STRESS`/`CharacterStat.PANIC` (`stats:get`/`stats:set`, keeping safe fallback); read `opts.worldAgeHours` before `ctx.worldAgeHours`; check `actor.bindingID` in `extractSessionParticipants`; split into modular `<= 350` LOC files.
   - **Eliminate Witness Duplicate & Fix `mp_server_file_guard`:** Fold affection witness banter into existing `server/PNC/Social/PNC_SocialWitnessService.lua`, delete duplicate `server/PNC/Choreography/PNC_SocialWitnessService.lua`, and update `mp_server_file_guard` cleanly so `--case mp_server_file_guard` passes.
   - **SP Story Action Single Router:** Unify `"social_hug"`, `"social_kiss"`, `"social_kiss_forehead"` under one SP/MP-safe `DialogueStories` router (autonomous / `npc:*` partner -> `SocialFeedback.StartAutonomousSocialAct`; player -> `ConversationBridge.Perform`) so SP load order never clobbers one with the other.
   - **Server-Authoritative `EXPRESS_LOVE` / `MISS_YOU`:** Route `EXPRESS_LOVE` and `MISS_YOU` through directed social server authority (`Input_Actions_Core`/`Input_Actions_Social` -> `PNC_ServerSemanticSocialInteractionCommandHandler` or `ActorSocialServer`) respecting `SocialCadence` (genuine writes memory + approval; amused/weirded = 0 gain; Stage 4 `annoyed` = `-2` approval, `-1` morale).
   - **SelectorContext, Bond Extraction & Refusal/Dispatch Alignment:** Preserve `bondClass`, `bondKind`, `isEstranged`, `feeling`, `feelingFamily`, `cadenceStage`, `topic` in `LocalResponse_SelectorContext.lua`; read top-level `context.bond`/`context.bondClass`/`context.bondKind` in `extractAffectionRelAndCtx`; restrict `social.kiss` to romantic bonds (`lover`/`spouse`, removing `friend = { minApproval = 45 }` and `none = { minApproval = 45 }` so platonic starting friends and mothers never pass romantic kiss); honor `resp.affectionBlocked` in `Input_Actions_Dispatch.lua` (do not double-dispatch blocked acts to `ConversationBridge`) and handle `SOCIAL_KISS_FOREHEAD` + `cadence_*`/`despised`/`bond_forbidden` cleanly in `Input_Presentation_Responses_Actions.lua`; ensure neutral stranger (`approval = 0`) hits `aff_ref_low_approval`, not `aff_ref_despised`.
   - **NLU Paraphrases & Negation Guard:** Fix `PNC_SemanticCatalog_ConversationPatterns_Social_SpeechActs.lua` (and `RiskPolicy`/pattern confidence) so `"can i hug you"`, `"give me a forehead kiss"`, and `"kiss me on the forehead"` resolve cleanly to `COMMAND_ACCEPTED` (never `ASK_CLARIFICATION` or stolen by `SOCIAL_KISS`), and negated inputs (`"dont kiss me"`, `"don't kiss me"`, `"i don't want a hug"`, `"don't hug me"`) never emit `SOCIAL_KISS`/`SOCIAL_HUG`.
   - **Group NPC->Player Offers, Flat MP Payloads, Clear-on-Accept & Non-Silent Clicks:** Run `TryTriggerPlayerAffectionOffer` even when `#calm >= 2` (weighted/rate-limited alongside NPC<->NPC bubbles); transmit flat `offerIDs` + `promptKind` (reconstruct click frames client-side in `CombatResponseSurface` with zero nested wire frames); clear `Service._activePlayerAffectionOffer` when the player replies/accepts/refuses so no ghost `"Alright - later then."` fires 14s later; fix `CombatResponseSurface` `buildTransientView` + `Surface.Submit` so clicking `"I love you too."` or `"Rain check - not right now."` speaks the NPC's reply instead of suppressing it via `deferResponse = true`, and tag `promptKind == "affection"` as `SOCIAL_PROMPT` / `"relationship"` (not `TACTICAL_PROMPT` / `"combat"`).
   - **Persist `interCompanionBondsVersion` & `TALK TO` Landing Pills:** Preserve `interCompanionBondsVersion` in `PNC_PlayerCharacterTypes.NormalizeStartingCompanionState` so Mom<->Dad seeding runs once instead of resetting standing on every load; surface 1 contextual affection pill on `TALK TO` (`/`) open for spouse/family/friends (hiding physical pills when `SocialCadence` is Stage 4 `annoyed`); add `UI_PNC_Conversation_Suggestion_ForeheadKiss_Utterance` and `UI_PNC_Conversation_Suggestion_ExpressLove_Utterance` to `Translate/{EN,TL}/*.json`.
3. **Mandatory Non-Mocked Acceptance Gates (`SA5`):**
   - Real `ApplyEventMutation` test (no stub!) verifying `relationship.memories` + `approval` actually change on hug/kiss/love completion and `Stage 4` spam applies `-2` approval.
   - Live `convo_sandbox.py` verification across **neutral stranger**, **spouse (`bond.class=lover`)**, **mother (`bond.class=family, bond.kind=mother`)**, and **platonic friend (`bond.class=friend, approval=75`)** for `"I love you"`, `"i don't love you"`, `"hug"`, `"can i hug you"`, `"dont kiss me"`, `"lets kiss"`, `"forehead kiss"`, `"kiss me on the forehead"`, `"give me a forehead kiss"`.
   - `mp_server_file_guard`, `animation_choreography`, `social_conversation`, `dt_standalone`, `dt_expanded`, `convo_sandbox --audit-all --audit-ui --audit-affordances --strict`, `pz_anim_verify.py`, and `pz_verify.py --kahlua --severity WARNING` all PASS with `0` regressions.

---

## Phase `SA6` — Final Live-Path Runtime & UX Closure (`ProjectHoomans`)
Close the 7 verified live-path runtime/UX defects remaining after `SA5`:
1. **Read-Only `LocalResponse_Resolve` & Single-Record Cadence:** Remove `cadence.Record` from `LocalResponse_Resolve.lua:669` (called twice per submit via `Preview` + `ProcessIR`); record cadence strictly once on commit (server `ApplyAffectionSocialEvent` in SP/MP, and remote-client-only mirror after submit if needed) so Turn-1 `"I love you"` always plays the genuine line AND commits real memory/approval in SP.
2. **Client Transport Whitelist (`PNC_ClientRequests_Semantic.lua:269-272`):** Add `EXPRESS_LOVE` and `MISS_YOU` to `Client.RequestSemanticSocialInteraction` so love/miss-you actually reach `Authority.Handle` in both SP and Dedicated MP.
3. **Overhead `/` Offer Frame Submission & Lease Parity (`CombatResponseSurface.lua:539-541`, `PNC_InlineChatOpen.lua`, `PNC_ServerSemanticSocialInteractionCommandHandler_Handle.lua`):** Submit `"Rain check - not right now."` via `row.frame` (`REFUSE`, never raw text -> `ASK_CLARIFICATION`), route `/` offer clicks through `State.host` when InlineChat is open (or allow active `eventRef` offer validation in server handler), and clear server `_activePlayerAffectionOffer` in MP too.
4. **Real Overhead Speech + TTS on `/` Offer Replies (`CombatResponseSurface.lua:218-221`):** Replace non-existent `PNC.Registry.GetLive(npcID)` with `PsychopatzCore.SocialFlavorClient.Enqueue` (with `PNC.Registry.GetLiveZombie` / `PNC.ClientPresenceSync` fallback) so clicking `"I love you too."` or `"Rain check - not right now."` visibly speaks overhead with TTS in SP & MP.
5. **Group Offer Pacing (`PNC_CoPresenceService_Ambient.lua:133-151, 580-715`):** Honor `opts.preferUrgentInGroup == true` inside `TryTriggerPlayerAffectionOffer` so in `#calm >= 2` groups it preempts NPC<->NPC circles only for urgent contexts (`reunion_12h`, `post_combat_relief`, `comfort_injured`, `grief_support`) or a bounded ~25% quiet-camp roll, letting Mom<->Dad and squad circles breathe.
6. **`TALK TO` (`/`) Opening Affection Pill & Active-Offer Targeting (`PNC_InlineChat.lua:218`, `PNC_InlineChatTargets.lua`):** Surface the promoted `conversation_landing` affection pill on `TALK TO` open (without requiring `hasUserSubmitted == true`) and prefer an active `CombatResponseSurface` prompt NPC when resolving recipients on `/`.
7. **Target Resolution & `promptKind` Transport Polish (`PNC_Choreography_Authority_Requests.lua:284`, `PNC_SemanticSpeechTransport.lua`):** Pass `resolveRequestedTargetNPC(args, bp)` into `ClearPlayerAffectionOffer`, and copy `promptKind = opts.promptKind or ctx.promptKind` onto top-level `ambientFlavor.promptKind`.

**Acceptance Gate `SA6`:**
- Add real non-mocked E2E test covering `Preview -> ProcessIR -> Input_Actions_Social -> Client.RequestSemanticSocialInteraction -> Authority.Handle -> ApplyAffectionSocialEvent` in SP (shared VM): Turn 1 `"I love you"` returns genuine spouse line, records `count == 1` (NOT 3), increases real `relationship.approval`, and writes `affection_love` memory; Stage 4 deducts `-2` approval.
- Prove `CombatResponseSurface.Submit("social.offer.rain_check")` -> `REFUSE` (NOT `ASK_CLARIFICATION`), `"social.offer.say_love_too"` enqueues real `SocialFlavorClient` overhead speech, `#calm == 6` group does not starve Mom<->Dad circles on `quiet_camp`, `InlineChat` shows the promoted landing affection pill on open (`hasUserSubmitted == false`) and targets the active offer NPC, and all domain/Tier-0/DT/sandbox/Kahlua2 checks PASS.
