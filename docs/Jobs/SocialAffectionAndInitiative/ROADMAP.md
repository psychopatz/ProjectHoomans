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
