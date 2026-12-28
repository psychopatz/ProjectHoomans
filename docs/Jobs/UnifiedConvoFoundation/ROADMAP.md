# Roadmap: Unified N-Actor Conversation, Self-Registering Lexicon, World-Perspective & Beat Bridge Foundation (`F1`–`F5`)

## Parent Objective
Consolidate the conversational foundation across `psychopatzCore` -> `ProjectHoomans` (with `DynamicTrading` Standalone & Expanded parity) so that:
1. New knowledge domains & pragmatic hooks drop in as 100% self-registering packs with zero Core edits (`F1`),
2. 2 to 6 actors share **one** Core `ConversationFloor`, epistemic per-turn token binding, live `WorkingMemory`, and world-perspective patience/hooks — including graceful small-talk refusal when patience is exhausted in rain/cold/injury/guard watch while keeping urgent commands/medical/trade open (`F2`–`F3`),
3. Group chat eliminates chorus spam and cuts CPU ~60-80% via a single shared per-turn player/world snapshot (`F3`),
4. Multi-domain scaling is proved end-to-end with **Proof Pack #2 (`survival_slang`)**, a 3-6 actor `convo_sandbox` eval suite, and a read-only retirement manifest for legacy `Conversation/Blocks/` & `PNC_DialogueMicroBeatDirector` (`F4`), and
5. Overhead world-event beats and player-relative directional zombie callouts (*"Heads up - 2 walkers to your left!"*) bridge directly into Core `EventBeatRegistry`, `WorkingMemory`, `ConversationFloor`, `PsychopatzCore.Gossip`, and `convo_sandbox --beat` so overhead callouts and interactive NLP chat act as **one continuous emergent conversation** (`F5`).

## Non-Goals
- No breaking `PsychopatzSemanticIR` (`v1`), `Dialogue` (`v1`), or ModData save schema version bumps (`0` extra persisted bytes).
- No `.convo` files, no `OnTick` polling, no new parallel conversation directors.
- Do NOT delete legacy `Conversation/Blocks/` in this job — produce the verified read-only retirement manifest in `F4` so the next cleanup pass retires them safely after the new foundation is green.
- No remote Git push, Workshop publication, or native Project Zomboid launch.

---

## Phase `F1` — Self-Registering Lexicon & Pragmatic Foundation + Compact/Sharded Compiler (`psychopatzCore`)
*(Supersedes queued `L6` cleanly)*
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore`
1. **Declarative `LexiconRegistry.RegisterDomain(domainID, schema)` (`LexiconRegistry.lua` + `LexiconRegistry_Audit.lua`):**
   - Replace hardcoded `DOMAIN_KINDS` / `VALID_FORMS` / `VALID_SEVERITIES` with per-domain registration `{ owner, whenKeys, forms, kinds, severities, forbidMirrorKinds }`.
   - Auto-register `whenKeys` onto `Dialogue.RegisterKnownWhenKeys(...)`; enforce `forbidMirrorKinds` (e.g. `hate_speech => mirrorable == false`) in `RegisterPack` and `Audit(domain)`.
   - Default omitted `exceptions` to `nil` (zero empty `{}` allocations) and omitted `mirrorable` to `false`. Keep both files `<= 350 LOC`.
2. **Self-Registering `Parser.RegisterPragmaticAnnotator(id, fn, opts)` (`PsychopatzSemanticParser.lua` + `PsychopatzSemanticParser_Pipeline.lua` + `ProfanityPragmatics.lua`):**
   - Priority-sorted (`priority_desc`, `PC_Util.sort` static comparator, `PC_Util.safeBoundary`) annotator list replacing hardcoded `require(".../ProfanityPragmatics")` in `Parser_Pipeline.lua`, passing `(text, result, options)`.
   - `ProfanityPragmatics.lua` self-registers `"core.profanity"` (`priority = 80`).
   - Coreference-safe `ParseCacheKey`: keep O(1) cache hits on normal text; include `workingMemory.lastActorName` (or bypass cache) ONLY when text contains a 3rd-person pronoun (`he/she/him/her/they/his/hers/them`) or target-flip cue (`"not him"`, `"not her"`, `"not you"`, `"no, you"`).
3. **Schema-Driven, Compact, Auto-Sharded `tools/compile_lexicon.py` + 1993 Knox Curation + `LoadBuiltins.lua`:**
   - Read domain `enums`, `whenKeys`, `forbidMirrorKinds` from each `<domain>_en.json` header (`schemaVersion = 1`).
   - Emit compact Lua (omit empty `exceptions` & default `mirrorable = false`), auto-shard at `<= 600` entries/file (`*_EN_01.lua`, `_02.lua`), and prune modern post-1993 internet-meme / porn-site noise (`1m1j`, `2g1c`, `bangbros`, `bangbus`, `bellesa`, `babeland`, `alabama hot pocket`, `ballcuzi`, `blue waffle`, `blumpkin`, `boston george`, etc.) from `profanity_en.json` while keeping 100% of real profanity, survival insults, and hate speech.
   - Emit `common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/LoadBuiltins.lua` for headless `lua5.1` tests & `sandbox_worker.lua`.

**Acceptance Gate `F1`:**
- Measure `ProfanityLexicon_EN.lua` RAM under `lua5.1` (target `<= 550 KB`, down from `1,026 KB`).
- Synthetic 2nd-domain + custom annotator extensibility unit test passes with zero Core edits.
- `compile_lexicon.py --all --check`, `convo_sandbox.py --audit-lexicon all`, `convo_sandbox.py --eval-nlu --repo all` (`72/72`), `psychopatzCore` `social_conversation` + `--tier 0`, and `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `psychopatzCore` `main`.

---

## Phase `F2` — Core N-Actor `ConversationFloor`, Epistemic Token Binding & World-Perspective Patience/Hooks (`psychopatzCore`)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore`
1. **Unified Core `ConversationFloor.lua` (`<= 350 LOC`):**
   - Consolidate the best of orphaned `DialogueCircle.lua` (numeric personality + `SocialBonds` kin-defend/loyalty/compassion + heat) and PH `GroupFloor.lua` (bounded 32-floor / 8-turn ring, command non-redundancy, 1-hop interjection cap) into `PsychopatzCore/ConvoEngine/ConversationFloor.lua` (`MAX_PARTICIPANTS = 6`).
   - Delete orphaned `DialogueCircle.lua` (migrating any unit tests cleanly to `ConversationFloor`).
   - `ResolveTurn(groupID, participants, turn, addressing, opts)` returns `{ primaryID, commandTargetIDs, interjector = { id, kind, sideWithPrimary } | nil }` — strictly 1 primary responder + 0-1 bystander interjector (`back_up`, `calm_down`, `concern`, `chime_in`, `disagree`).
2. **Per-Turn Epistemic Token Binder (`ConvoEngine.BindTurnTokens`):**
   - Bind `{speaker.*}`, `{listener.*}`, and `{target.*}` dynamically per turn via `EpistemicReference.BuildTokens(observer, actor, prefix)` inside `ConvoSession_Support.lua` and export cleanly for `ProjectHoomans` group turns.
3. **World-Perspective Patience Exhaustion & Living Hooks:**
   - Add pure-data pool `social.patience.exhausted` (`common/.../Dialogue/Social/social_patience.lua`) covering `injured`, `raining`, `snowing`/`cold`, `role = "guard"`, `voiceRegister = "rough"`, `bondClass = "lover"|"family"`, `channel = "radio"`, plus fallback (pure ASCII `-`, 1993 Knox Country voice).
   - Add `Atmosphere.IsSmallTalkIntent(ir)` helper so urgent/gameplay turns (commands, medical aid, active trade/haggle/rendezvous, threats/combat, apologies, farewells) ALWAYS bypass exhaustion while routine small talk politely refuses and wraps up (`closeConversation = true`).
   - Wire `Atmosphere.NewPatience` + `TickTurn` and `ConvoHooks.Collect` (deduplicated via `RepeatHistory`, `maxUses = 1` per hook `id`) cleanly into `PsychopatzConversationSession` & `ConvoSession`.

**Acceptance Gate `F2`:**
- Add `psychopatzCore/tests/domains/social_conversation/unified_convo_foundation_test.lua` proving:
  - 3-6 actor `ConversationFloor` (vocative, broadcast, `GROUP_EXCEPT`, Mom-insult -> Dad `back_up` 1-hop cap, zero chorus).
  - Epistemic per-turn token binding (Mom knows Marcus -> `"Marcus"`; newly met Trader -> `"your friend"`/`"stranger"`).
  - `ConvoAtmosphere` patience drain in rain/injury -> wrap-up cue -> exhausted small-talk refusal (`closeConversation = true`), while `FOLLOW` / medical / trade still pass through!
  - `ConvoHooks` deduped via `RepeatHistory` (`maxUses = 1`).
- `psychopatzCore` `--rebuild-manifest`, `--domain social_conversation`, `--tier 0`, and `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `psychopatzCore` `main`.

---

## Phase `F3` — ProjectHoomans N-Actor Group Convergence, Shared Per-Turn Context & Patience/Coreference Wiring (`ProjectHoomans` + `DynamicTrading` Verify)
**Owned Repo:** `/home/psychopatz/Zomboid/Workshop/ProjectHoomans` (+ `DynamicTrading` read-only non-regression)
1. **Fold PH `GroupFloor.lua` Onto Core `ConversationFloor`:**
   - Delegate `PNC/ConvoEngine/GroupFloor.lua` to `PsychopatzCore.ConvoEngine.ConversationFloor` (deleting duplicated scoring/interjection logic).
2. **Replace Chorus Fanout & Share 1× Player/World Context Snapshot Per Turn:**
   - Update `PNC_ConversationGroup.lua` / `PNC_ConversationGroup_Fanout.lua` / `..._MemberDispatch.lua` to:
     - Build the shared player/world/location observation snapshot **once** per submit (cutting group-chat CPU ~60-80%),
     - Resolve speaker selection via Core `ConversationFloor.ResolveTurn`: execute server gameplay commands on all addressed `commandTargetIDs` (`INDIVIDUAL` / `GROUP` / `GROUP_EXCEPT`), while queuing dialogue strictly for **1 Primary Responder + 0-1 Bystander Interjector** (with per-turn epistemic tokens via `BindTurnTokens`).
   - Remove duplicated raw name scanning in `PNC_ConversationGroup:AddressedIDs` where Core `GroupAddressing` already resolved scope/vocative.
3. **Wire `WorkingMemory`, `groupFloor`, Patience Cutoff & `ConvoHooks` Into Live PH Submissions:**
   - Attach RAM-only `WorkingMemory.New()` to conversation sessions and group coordinators; pass `workingMemory` and `groupFloor` into `Parser.Parse` inside `Input_Lifecycle_Submission_Single_Interpretation.lua`.
   - Tick `ConvoAtmosphere` patience on PH turns; when `exhausted` and `Atmosphere.IsSmallTalkIntent(ir) == true`, resolve `social.patience.exhausted` and signal graceful wrap-up (`closeConversation = true`) while leaving commands/medical/trade unblocked.
   - Surface top unseen `ConvoHooks` (deduped via `RepeatHistory`) on opening / landing nudges.

**Acceptance Gate `F3`:**
- Add `ProjectHoomans/tests/domains/semantics_convo_engine/multi_actor_floor_and_patience_test.lua` proving:
  - 4-NPC group `"everyone follow me"` executes `FOLLOW` on all 4 while only 1 primary + <=1 bystander speaks (zero chorus).
  - Insulting Mom in a 4-NPC family group triggers Mom's response + Dad's `back_up` interjection (strict 1-hop cap).
  - `"Where's Dennis?"` -> `"He's an idiot"` resolves `resolvedTargetName = "Dennis"` via live `WorkingMemory`.
  - Exhausted patience in rain declines `"How's the weather?"` with `social.patience.exhausted` + `closeConversation = true` while `"follow me"` still succeeds.
- `ProjectHoomans`: `--rebuild-manifest`, `--domain semantics_convo_engine`, `--domain animation_choreography`, `--case mp_server_file_guard`, `--tier 0` PASS.
- `DynamicTrading`: `--suite all --profile dt_standalone` and `--profile dt_expanded` PASS.
- `pz_verify.py --kahlua --severity WARNING` PASS.
- Local commit on `ProjectHoomans` `main`.

---

## Phase `F4` — Proof Pack #2 (`survival_slang`), Multi-Actor `convo_sandbox` Eval & Legacy Retirement Audit (All 3 Repos)
1. **Proof Pack #2 — `survival_slang` (`psychopatzCore`):**
   - Create `tools/nlp_datasets/lexicons/survival_slang_en.json` (~`30-40` authentic 1993 survival slang entries: `zed`/`deadheads`/`biters`/`rotters` -> `zombies`, `banged up`/`patched up`/`bleeding out` -> `injury`, `wiped out`/`beat`/`running on fumes` -> `fatigue`, `starving`/`grub`/`chow` -> `food`, `shells`/`brass`/`lead` -> `ammo`, `smokes`/`cigs` -> `cigarettes`, `pouring`/`soaked`/`freezing` -> `weather`), compile cleanly via `compile_lexicon.py --all --check` into `SurvivalSlangLexicon_EN.lua`, and register a tiny self-registering `"core.survival_slang"` annotator/alias bridge with **zero Core parser edits**.
2. **Multi-Actor Eval Suite (`psychopatzCore/tools/convo_sandbox/eval_suites/multi_actor_group.json`):**
   - Covers 3-6 actor vocative addressing, `GROUP` broadcast, `GROUP_EXCEPT`, 3rd-person coreference (`"he's an idiot"`), `survival_slang` inputs (`"any deadheads outside?"`, `"you look banged up"`, `"got any shells?"`), and exhausted-patience small-talk refusal vs. command bypass.
   - Verify `convo_sandbox_gui.py` **Lexicons** tab shows both `profanity` and `survival_slang` domains cleanly.
3. **Read-Only Legacy Retirement Manifest (`ProjectHoomans/docs/Jobs/UnifiedConvoFoundation/LEGACY_AUDIT.md`):**
   - Audit every file under `client/PNC/Conversation/Blocks/ConversationComposer/` (`18` files) and `PNC_DialogueMicroBeatDirector.lua`, classifying each strictly as **KEEP (Stateful Gameplay Flow)** vs. **RETIRE (Duplicate Small-Talk / Static Menu)** with exact caller counts so the next cleanup pass deletes dead code safely.
4. **Verify & Commit `F4`:**
   - Run `compile_lexicon.py --all --check`, `convo_sandbox.py --audit-lexicon all`, `convo_sandbox.py --eval-nlu --repo all`, `convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict`, `pz_verify.py --kahlua --severity WARNING`, update `PROGRESS.md`, and commit locally (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `F5` — Unified Beat-to-Conversation Bridge, Player-Relative Directional Callouts & Final Cross-Repo Closure (`psychopatzCore` -> `ProjectHoomans` + `DynamicTrading` Verify)
1. **Core Self-Registering `EventBeatRegistry.lua` (`psychopatzCore`, `<= 350 LOC`):**
   - Add `PC_Registry`-backed `PsychopatzCore.ConvoEngine.EventBeatRegistry` (`RegisterBeat(id, spec)`, `MatchSignal(eventName, payload)`, `List()`, `Audit()`) so PH, `DynamicTrading`, and future mods can register reactive event beats consuming `PC_EngineSignals` cleanly without hardcoding beat registration inside `ProjectHoomans`.
   - Extend `PsychopatzConvoWorkingMemory.lua` with compact scalar overhead-beat fields (`lastThreatBearing`, `lastThreatCount`, `lastBeatEventType`, `lastBeatSpeakerID`, `lastBeatAt`) — strictly RAM-only (`0` ModData bytes) — so NLU follow-ups (`"where?"`, `"how many?"`, `"what was that?"`) resolve seamlessly from the most recent overhead callout or world beat.
2. **Bridge PH Beats & Directional Callouts to Core Kernel (`ProjectHoomans`):**
   - Bridge `PNC_SemanticDialogueBeats.RegisterHook` onto Core `EventBeatRegistry` (preserving all existing 40 world/event sensors with zero parallel beat runners).
   - Switch `DialogueBeats.BuildDynamicResponderResolver` (`PNC_SemanticDialogueBeats_Environment_Threads.lua`) from closest-tile `dSq` selection onto Core `ConversationFloor` (relational/personality-aware Turn-2 responder + 1-hop cap).
   - Feed delivered overhead beats (`PNC_SemanticSpeechTransport.Deliver` / `CombatTargetCallouts`) into shared client `WorkingMemory` (and emit significant world/combat events into `PsychopatzCore.Gossip` / `WorldKnowledge` without duplicate detectors).
   - **Player-Relative Directional Bearing (`< 0.002 ms`, zero allocations):** Update `PNC_SemanticCombatTargetCallouts_Context.lua` (`resolveRelativeBearing`) so when warning the player directly (`addressee == player`), relative left/right/behind/ahead is computed from the player's facing vector (`getForwardDirection()` + 2D dot/cross product).
   - Move the remaining 4 inline English strings in `PNC_SemanticBeats_MedicalRescue.lua` (`no_rags_curtain`, `scavenge_open`, etc.) into pure-data Lua `Dialogue` pools (`DialogueQualityAudit` clean).
   - Verify single blocking authority (urgent server-admitted callouts are never silently dropped by client `SocialFlavorClient` cooldowns; audible-radius check stays player-bubble anchored with zero per-line Java doorway/building lookups).
3. **`convo_sandbox` `--beat` Injection & Emergent Loop Tests (`psychopatzCore` + `ProjectHoomans`):**
   - Add `--beat spatial_contact|door_breach|house_alarm` to `convo_sandbox.py` + `sandbox_worker.lua` so the full emergent loop (*NPC shouts "Heads up - 2 walkers to your left!" -> player asks `"where?"` / `"how many?"` / `"ignore the zeds, follow me"`*) runs deterministically in CLI and eval suites.
   - Add real non-mocked Lua tests in `psychopatzCore` and `ProjectHoomans` proving:
     - Player-relative `"to your left"` / `"to your right"` / `"behind us"` accuracy across player facing directions.
     - Overhead callout -> `WorkingMemory` -> player `"where?"` / `"how many?"` grounded reply + `survival_slang` `"ignore the zeds, follow me"` command execution.
     - `BuildDynamicResponderResolver` picks relational/personality-driven Turn-2 responder via `ConversationFloor` instead of naive closest tile.
     - `EventBeatRegistry` self-registration + `MedicalRescue` pure-data pool parity (`0` inline English strings left in `Beats/`).
4. **Full Cross-Repo Closure Verification (All 3 Repos):**
   - `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all` (100% pass, `0` OOD false positives)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --audit-ui --audit-affordances --strict` (`0` findings)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --beat spatial_contact --say "where?" --say "ignore the zeds, follow me"` (grounded threat-location answer + `FOLLOW` execution)
   - Full domain & Tier-0 Lua tests across `psychopatzCore` (`social_conversation`, `--tier 0`), `ProjectHoomans` (`semantics_convo_engine`, `animation_choreography`, `mp_server_file_guard`, `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`)
   - `pz_verify.py --file <each touched Lua file> --kahlua --severity WARNING` (`0` errors/warnings) + `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans`), and report back with commit SHAs, RAM metrics, dataset counts, and a concise live playtest checklist.

---

## Phase `F6` — Post-`F5` 3-Pass Audit Closure (20 Verified Live-Wiring, Regression & Hygiene Fixes)
Close all 20 line-verified defects uncovered across `psychopatzCore` (`672bfeb8`), `ProjectHoomans` (`acaa58452`), and `DynamicTrading` (`9eb0e262`) before live playtesting:
1. **`psychopatzCore` (`F6-Core`):**
   - Preserve keyed callback map `spec.hooks` (`onTurn`, `onAction`, `onClose`, `filterOffer`) in `ConvoSession.Open` and store `ConvoHooks` on `session.openingHooks`.
   - Fix `ConvoSession.lua:84-90` to call real `RepeatHistory.Check` / `RepeatHistory.Commit` (not non-existent `IsExhausted` / `Record`).
   - Invoke `ConvoEngine.BindTurnTokens` inside `ConvoSession_Support.BuildStepContext` so ambient 3-6 actor circles get per-turn epistemic names/pronouns.
   - Pass turn/choice IR into `PsychopatzConversationSession:tickAtmosphere(isRepeat, ir)` (line `1235`), wire `tickAtmosphere` into `PsychopatzActorConversationInput.lua`, and wire `ConvoSession:TickPatience` into live session turns.
   - Split `ConversationFloor.lua` (`445` LOC) into cohesive `<= 350` LOC modules (`ConversationFloor.lua` + `ConversationFloor_Interjections.lua`).
   - Unify `WorkingMemory` `lastActorName` / `lastPeerName` across `WM.RecordTurn` and `PragmaticCoherency.ResolveCoreference`.
   - Upgrade `WM.AnswerBeatFollowUp` to use pure-data `Dialogue` lines (zero raw snake_case `eventType` leaks like `"spatial_contact to your left."`) and enforce a `<= 90s` staleness TTL on `lastBeatAt`.
   - Clean ambiguous single words (`lead`, `beat`, `squares`, `smoke`, `geezers`) out of `survival_slang_en.json`, guard `"i'm wiped out"` as fatigue ahead of `BRAG`, and route `"any deadheads outside?"` (grounded threat/safety reply, not `"Let me think about that."`) & `"it's pouring out here"` cleanly.
   - Add stale-shard cleanup (`*_02.lua`+) to `compile_lexicon.py`; add a domain selector dropdown (`profanity`, `survival_slang`, all registered domains) to `convo_sandbox_gui.py` **Lex** tab; reload `SurvivalSlangAnnotator` in `sandbox_worker.lua` `RELOAD` and remove the `sandbox_worker.lua:3484` hardcoded beat bypass once real PH beat follow-up is wired.
2. **`ProjectHoomans` (`F6-Hoomans`):**
   - Fix `_sharedTurnSnapshot` in `PNC_ConversationGroup.lua` / `_MemberDispatch.lua` to share ONLY actor-independent player/world fields (`playerTraits`, `worldContext`, `locationObservation`, `engineFacts`, `llmEnabled`/`llmProviderStatus`) while preserving each member's own `npcID`, `relationship`, `npcState`, `npcKnowledge`, and `actorConversationContext`.
   - Fix `PNC_ConversationGroup_Fanout.lua` so vocative addressing (`"Dad, follow me"` when Mom is primary) NEVER suppresses dialogue on `resolved.primaryID`, and iterate deterministically via `ipairs(self.members)`.
   - Feed real `rec.social.relationships` into `ConversationFloor` (`PNC_ConversationGroup_Fanout.lua:86`) and `BuildDynamicResponderResolver` (`PNC_SemanticDialogueBeats_Environment_Threads.lua:37`) so Mom/Dad kin-defend (`bondPriority >= 3`) triggers live.
   - Pass real player identity/name into `BindTurnTokens` in `_MemberDispatch.lua:51` (never fake `{ name = "you" }`).
   - Honor `decision.route == "patience_cutoff"` in `Input_Lifecycle_Submission_Single_Commit.lua` (do not overwrite `preview.decision` via `ProcessIR`), flatten weather/injury fields from `worldContext`/`dialogueSituation` before calling `Atmo.NewPatience`/`TickTurn`/`Dialogue.Select`, and wire `ConvoHooks` landing nudges into PH conversation open/landing suggestions.
   - Wire real `WM.RecordBeat` in `PNC_SemanticSpeechPresentation_Receive.lua` (plus significant world/combat beat emission into `PsychopatzCore.Gossip` / `WorldKnowledge`) and `WM.AnswerBeatFollowUp` in PH input interpretation so `"where?"` / `"how many?"` / `"what was that?"` work live in `/` chat.
   - Pass the real player object (`aud.player` / `getSpecificPlayer(0)`) to `BuildRichSpeechTokens` in `PNC_SemanticCombatTargetCallouts.lua:225, 421` so `resolvePlayerRelativeBearing` receives live `x`/`y`/`getForwardDirection()` and fires `"to your left"` / `"right behind you"` in live play.
   - Move `medical_rescue.lua` from `common/media/lua/shared/ProjectHoomans/Dialogue/Social/medical_rescue.lua` to `common/media/lua/shared/PNC/Dialogue/Social/medical_rescue.lua`, update `PNC_SemanticBeats_MedicalRescue.lua:30`, delete dead `resolvePlayerBuilding`/`resolveSpeakerBuilding` locals in `PNC_SemanticSpeechTransport_Resolve.lua`, require & unify `EventBeatRegistry` in `PNC_SemanticDialogueBeats.lua` / `_Pump.lua`, fix `profanity_lexicon_routing_test.lua:8` (`isIdentityClaim`), and commit the 2 dirty doc files (`LexiconAndProfanityFramework/{PROGRESS.md,ROADMAP.md}`).
3. **`DynamicTrading` (`F6-DT`):**
   - Add a `tier = "fallback"` variant to `dt.trader.referral` in `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Dialogue/Social/trader_trade_ops.lua:283` so `convo_sandbox.py --audit-all --repo all --strict` returns **`0` findings**.
4. **Mandatory Non-Mocked E2E Verification & Closure (`F6`):**
   - Add real non-mocked E2E tests proving every critical fix (`ConvoSession.hooks` preserved + `RepeatHistory` dedup, per-member group identity + vocative + Mom/Dad kin-defend from `rec.social.relationships`, live `Single_Commit` `PATIENCE_EXHAUSTED` with nested `worldContext.raining`, live `Receive` -> `WM.RecordBeat` -> `AnswerBeatFollowUp` with `<= 90s` TTL and human text, live player object bearing, `"who leads this place?"` & `"i'm wiped out"` not hijacked).
   - All gates must pass (`compile_lexicon.py --all --check`, `--audit-lexicon all`, `--eval-nlu --repo all`, `--audit-all --audit-ui --audit-affordances --strict` with **`0` findings**, `--beat spatial_contact`, Core `social_conversation` + `--tier 0`, PH `semantics_convo_engine` (100% pass on all F-scope tests + `profanity_lexicon_routing`) + `animation_choreography` + `mp_server_file_guard` + `--tier 0`, DT `dt_standalone` + `dt_expanded`, `pz_verify.py --kahlua --severity WARNING` = `0`, `git diff --check` clean across all 3 repos).
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`** and commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).
