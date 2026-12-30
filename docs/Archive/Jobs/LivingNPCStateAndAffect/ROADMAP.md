# Roadmap: Living NPC Affect, Conversation Gist, Pronouns & Personality Voice (`E1`–`E7`)

## Parent Objective
Upgrade the existing Core emotional, memory, token, and voice authorities across `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` (+ `convo_sandbox`) so NPCs retain conversational gist across cleared chat logs, mutate feelings continuously via personality-modulated `PAD` affect, use real pronouns/names (~35% natural `{listener.vocative}` cadence), push back with realistic personality-gated 1993 profanity and earned apology recovery, and scale cleanly to 1,000+ NPCs with zero split systems and `< 2.0 ms/turn` latency.

## Non-Goals
- **Zero Split Systems:** Do NOT create a 7th memory store, a parallel `ConvoTokenHydrator`, a second mood system, or a separate sandbox-only relationship mock. Upgrade `PsychopatzFeeling`, `ConvoSessionMemory`, `EpistemicReference`, `PsychopatzActorPersonality`, `SurfaceLexicon`, `MicroPlanner`, and `PsychopatzActorSocialServer` in place.
- **EN-Only First:** Keep `lang = "EN"` extensible; no Tagalog or non-EN work in this job.
- No breaking `IR` (`v1`), `Dialogue` (`v1`), `TopicRegistry` (`v1`), or ModStorage schema bumps (`0` save bytes for `PAD` and personality cadence; consolidated `memoryBank` writes only).
- No `.convo` files, no `OnTick` polling, no Mad-Libs (`<= 3` `{lex.*}` slots/line), no remote Git push, no Workshop upload, no native PZ launch.

---

## Phase `E1` — Unify Social Act Mutation, Upgrade `PsychopatzFeeling` (`PAD`) & Add `ConversationGist` (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` Verify)

### `E1-Core` (`psychopatzCore`)
1. **Continuous 3-Axis `PAD` State Inside `PsychopatzFeeling.lua` (RAM-Only, `0` Save Bytes):**
   - Add sparse LRU `PAD` (`V: -100..+100`, `A: 0..100`, `D: -100..+100`, `MAX_STIMULUS_ENTRIES = 128`) keyed by `"actorKey::targetKey"`.
   - Derive baseline `(V0, A0, D0)` from `PsychopatzActorPersonality` 7 axes + physical condition (`stress`/`pain`/`injured`/`tired`) + `PsychopatzSocial` standing.
   - Apply personality-modulated impulses (`Feeling.PushImpulse` / upgraded `Feeling.RecordStimulus`) for `VILE_HARASSMENT`, `HATE_SPEECH`, `INSULT`, `HOSTILE_REMARK`, `THREATEN`, `APOLOGIZE`, `MEDICAL_AID`, `SAVED`, `GIFT`, `COMPLIMENT`, `THANK`, `COMFORT`, `FLIRT`.
   - Decay lazily toward `(V0, A0, D0)` via `WorldAgeHours` scaled by `forgiveness` (zero `OnTick` loops).
   - Project `(V, A, D)` + active grievance deterministically into the **12 canonical feelings + intensity (`mild`/`moderate`/`strong`) + read-only `legacyMood` (`fed_up` / `annoyed` / `cheerful` / `tired` / `calm`)**.
2. **Compact 8-Field `ConversationGist` Inside `ConvoSessionMemory.lua` (Tier-2 RAM -> Tier-3 Consolidated Save):**
   - Add `GetGist(actorID, targetKey)`, `UpdateGist(actorID, targetKey, patch)`, `ClearChatKeepGist(actorID, targetKey)`, and `CompactGistToSocial(actorID, targetKey, socialState, nowHours)` (sparse LRU `MAX_TRACKED_ACTORS = 128`).
   - Track both grudges (`unresolvedOffense`, `offenseCount`, `offenseSeverity`, `offenseRef`, `tension`) AND positive deeds (`lastGoodTurnTag`, `lastGoodTurnRef`).
   - Compact ONLY significant grievances (`moderate`/`severe`) or major good deeds into existing `PsychopatzSocial.memoryBank` using `consolidationKey` (merging N insults into 1 memory row; small talk NEVER writes to `memoryBank`; `0` new ModStorage schemas).
3. **Unify Turn-by-Turn Social Mutation (`TurnPipeline.lua` + `sandbox_worker.lua`):**
   - Fix `sandbox_worker.lua:780, 1561` so `primaryBond(npc)` persists back onto the NPC's relationship record (fixing `approval: 0 -> -3 -> -3 -> 0` reset!) and runs the **exact same** Core `SocialActRegistry` + `SocialConsequences` + `SocialApology` + `Feeling.RecordStimulus` + `ConvoSessionMemory.UpdateGist` path used in live play.
   - Add `CLEAR_CHAT` (retaining `PAD` + `Gist`) and `ADVANCE_TIME` (`+2h` / `+24h` `WorldAgeHours` decay) RPCs in `sandbox_worker.lua`.

### `E1-Hoomans` (`ProjectHoomans`) & `DynamicTrading` Verify
1. **Unify Interactive Social Acts & Retire Legacy `npc.mood` Drift:**
   - Route PH interactive chat social acts (`Single_Commit.lua` / `TurnPipeline.lua`) through Core's shared social-act + `Feeling` + `Gist` update path so live PH conversations mutate `PAD`, `ConversationGist`, and `PsychopatzSocial` identically to `DynamicTrading` and `sandbox_worker`.
   - Delegate `PatienceTracker.ResolveMood` thinly to `PsychopatzFeeling` + `ConvoAtmosphere` (retiring split `npc.mood` drift while keeping `PNC_Mood` strictly as upstream physical stats).
2. **Acceptance Gate `E1`:**
   - Non-mocked Core & PH tests proving: `approval` accumulates (`0 -> -3 -> -6 -> ...`, never snapping back to `0`), `PAD` escalates continuously and decays lazily via `WorldAgeHours` scaled by `forgiveness`, `ClearChatKeepGist` retains grievances & good deeds, and repeated insults consolidate into **1** `memoryBank` row via `consolidationKey`.
   - Core/PH/DT (`dt_standalone` + `dt_expanded`) suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans`).

---

## Phase `E2` — Universal Pronoun/Vocative Hydration (`EpistemicReference`) & Personality Cadence (`ActorPersonality` + `SurfaceLexicon`) (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)

1. **`EpistemicReference.HydrateTurnTokens(ctx, tokens)` (`EpistemicReference.lua`, `<= 350 LOC`):**
   - Attach `Pronouns.Attach` for `speaker.*`, `listener.*`, and `target.*` (`he_she`, `him_her`, `his_her`, `himself_herself`, `is_are`, `was_were`) using reusable scratch logic (zero hot-path closures).
   - Compute dynamic, knowledge- & mood-aware `{listener.vocative}`:
     - When `listener` name is known: use the player's first name on **~35% of turns** (deterministically hashed per turn, boosted to ~70% on high-emphasis turns like `strong` anger/disgust, sincere comfort, greetings/reunions), and otherwise use bond/register/mood-appropriate vocatives (`"friend"` / `"pal"` / `"stranger"`) — never static robotic `"Survivor"`.
   - Populate `{gist.offense_ref}`, `{gist.good_deed_ref}`, `{npc.role_label}`, and `{speaker.name}`.
   - Invoke `EpistemicReference.HydrateTurnTokens` once per turn in `TurnPipeline.lua`, `LocalResponse_Resolve.lua`, `DTCommon_TraderConvoContext.lua`, and `sandbox_worker.lua` (unlocking all existing `{listener.vocative}`, `{listener.name}`, and `{target.*}` lines across `1,003` pools).
2. **Personality Micro-Cadence (`PsychopatzActorPersonality.lua`, `0` Save Bytes):**
   - Derive 3 deterministic zero-byte cadence fields from the 7 axes: `verbosity` (`terse` | `normal` | `chatty`), `profanityStyle` (`clean` | `mild` | `rough`), and `warmth` (`cold` | `steady` | `warm`).
   - Project `voiceRegister`, `profanityStyle`, `warmth`, and `verbosity` into `Dialogue` context and `SurfaceLexicon.Expand` so two NPCs with the same role (`guard/shotgun`) speak in measurably distinct cadences.
3. **Acceptance Gate `E2`:**
   - Non-mocked tests proving: pronouns (`he/she/they`), `{listener.name}`, ~35% `{listener.vocative}` cadence, and `{gist.offense_ref}` render with `0` unexpanded `{...}` tokens across Core, PH, DT, and `sandbox_worker`; `SurfaceLexicon` varies output cleanly by `voiceRegister` + `profanityStyle` + `warmth`.
   - `--audit-all --repo all --strict` (`0` findings), `--stress-surface` (`0` issues), Core/PH/DT suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `E3` — Semantic Offense Tiers, Personality-Gated Profanity, Grievance Interruption Gate, Earned Apology & `PAD -> PerformancePipeline` Sync (All 3 Repos)

1. **Semantic Offense Tiers & Realistic 1993 Profanity (`ProfanityPragmatics.lua`, `SocialActRegistry.lua`, `SocialApology.lua`, `social_acts.lua`, `social_profanity.lua`):**
   - Classify severe/vile accusations & harassment (`"pedophile"`, `"sex with the dead"`, etc.) into `offenseKind = "vile_harassment"` (`severity = "severe"`, `dV = -45, dA = +35`, `disgust`/`angry` `strong`) and register `"vile_harassment"` in `PsychopatzSocialApology`.
   - Add personality-gated realistic 1993 profanity reactions (preserving hard `hate_speech => mirrorable == false` invariant):
     - `profanityStyle == "rough"` / high `aggression`: raw curses readily on provocation.
     - `warm` / `tactical` (e.g., `High Compassion` guard Angelita): restrained on Strike 1, snaps with raw profanity when pushed to `strong` anger/disgust on Strike 2+.
     - Low `bravery` (`<= 35`, `aggression < 50`): recoils in fear/disgust and breaks off chat.
   - Add in-person (`channelMedium == "in_person"`) escalation hook metadata on Strike 2+ severe strikes / `V <= -70`: `hostile_cutoff` + `escalationAction = "weapon_warning"` (`aggression >= 65, bravery >= 55`) or `"step_back"` (`bravery <= 35`), never firing over radio.
2. **Scalable Grievance Interruption Gate & Fallback Tail-Stripper (`MicroPlanner.lua`, `qa.lua`, `TurnPipeline.lua`):**
   - **Grievance Interruption Gate:** When `gist.unresolvedOffense ~= nil` and `V <= -25` and the player pivots to casual small talk (*"are you ok?"*, *"what's up?"*, *"tell me a joke"*), intercept BEFORE `qa_wb_default` with a personality/register-matched callback referencing `{gist.offense_ref}` and optional `{listener.vocative}` (e.g., *"Seriously, Patz? After the sick garbage you just said, you're asking if I'm okay?"*).
   - **Positive Gist Callback:** When `gist.lastGoodTurnTag ~= nil` (`healed_me`, `shared_food`, `saved_in_combat`) and `V >= 10`, let wellbeing/greeting checks reference `{gist.good_deed_ref}` naturally.
   - **Fallback Tail-Stripper:** Across ALL `1,003` pools, whenever a neutral fallback line emits while `V <= -15` or `feelingFamily == "aversive"`, strip warm reciprocation tails (`"How about you?"`, `"Glad you asked"`) and apply terse/cold framing via `SurfaceLexicon`.
   - Also add explicit `annoyed` / `angry` / `disgust` variants to `ProjectHoomans/.../Dialogue/Questions/qa.lua` (`semantic.question.wellbeing`).
3. **Earned Apology Recovery, Dynamic Repair Chips & `PAD -> PerformancePipeline` Resting Mood:**
   - Bare `"sorry"` after `vile_harassment` / `offenseCount >= 2` fails `SocialApology.Evaluate` (*"A quick sorry doesn't erase that..."*); offense-specific apology (*"I'm sorry about my mouth earlier, I crossed the line"*) or peace-offering gift lowers `tension`, decrements `offenseCount`, and nudges `V` upward gradually (zero instant amnesia!).
   - In `TopicRegistry_Shortcuts` / PH suggestion providers: suppress cheerful chitchat pills (`What's up?`, `I hear you.`) whenever `gist.unresolvedOffense ~= nil` and float contextual repair / de-escalation chips (*"Look, I crossed the line - I'm sorry."*, *"Alright, I'll back off."*).
   - Sync `PAD -> PsychopatzFeeling -> PerformancePipeline` so portrait & world resting idle (`idle_aversive` / `idle_vulnerable` / `idle_positive` / `idle_calm`) update live on every emotional shift.
4. **Acceptance Gate `E3`:**
   - Live `convo_sandbox.py` proof of the exact Angelita screenshot scenario + 3 distinct NPC personalities + earned apology recovery + repair chips.
   - `--eval-nlu --repo all --strict` (`100%`), `--eval-roleplay` (`6/6`), `--audit-all --audit-ui --audit-affordances --strict` (`0` findings), Core/PH/DT suites PASS, `pz_verify.py --kahlua --severity WARNING` = `0`; local commits (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `E4` — Sandbox GUI Live Telemetry, `--eval-emotion` Continuity Gate & 1,000-NPC Memory-Scale Proof (All 3 Repos)

1. **Convo Sandbox GUI Live Telemetry (`psychopatzCore/tools/convo_sandbox/convo_sandbox_gui.py`):**
   - Sync right-hand Quick sliders (`Approval`, `Respect`, `Familiarity`, `Mood/Feeling`) live after every turn so they never freeze at `0 / 0 / 0`.
   - Display a compact live **`PAD / Feeling / Gist / Vocative`** telemetry strip (`PAD: V=-65 A=78 D=+20 | disgust(strong) | gist=vile_harassment x2 | voc="Patz"`).
   - Add **Clear Chat (Keep Gist)** and **+2h / +24h Decay** test buttons wired to `CLEAR_CHAT` and `ADVANCE_TIME` RPCs.
2. **Add `--eval-emotion` Suite (`psychopatzCore/tools/convo_sandbox/eval_suites/emotion_continuity.json` + `stress_lab.py` / `convo_sandbox.py`):**
   - Scenario 1 (**Angelita Screenshot Regression**): `vile_harassment` ×2 -> `approval` drops cumulatively (never resets to `0`), `feeling` escalates to `disgust`/`angry (strong)`, `"are you ok"` is intercepted (NEVER `"I'm okay. How about you?"`), cheerful pills hidden in favor of repair chips, **Clear Chat** retains `gist`, bare `"sorry"` is rejected, specific apology / gift recovers gradually, **+24h** decays residual `PAD`.
   - Scenario 2 (**3-Personality Divergence**): `High Compassion Guard`, `High Aggression Bandit`, and `Low Bravery Civilian` receive the exact same transcript and must produce measurably distinct `PAD` trajectories, feelings, and realized replies.
   - Scenario 3 (**Positive Gist & Pronouns/Vocatives**): Medical aid / kindness -> **Clear Chat** -> `"are you ok"` references positive gist + renders pronouns & ~35% `{listener.vocative}` cleanly (`0` unexpanded `{...}` tokens).
   - Scenario 4 (**1,000-NPC Sparse Memory-Scale Benchmark**): Synthesize 1,000 NPCs under `lua5.1` (`950` uncontacted, `50` active) and prove `PAD + Gist` RAM stays **`<= 25 KB`** total, `consolidationKey` merges 10 repeated insults into **1** `memoryBank` row, and `0` new ModStorage schemas are created.
3. **Final Mandatory All-3-Repo Verification Gates:**
   - `python3 psychopatzCore/tools/compile_lexicon.py --all --check`
   - `python3 psychopatzCore/tools/compile_affect_lexicon.py --check`
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-lexicon all` (`0` errors)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-shortcuts` (`0` errors, `0` warnings)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-all --repo all --strict` (`0` findings)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --audit-ui --audit-affordances --strict` (`0` findings, `10/10` affordances)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-nlu --repo all --strict` (`343+` cases, `100.0%`, `0` OOD FP)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-roleplay` (`6/6` PASS)
   - `python3 psychopatzCore/tools/convo_sandbox/convo_sandbox.py --eval-emotion` (`4/4` scenarios PASS)
   - All 6 Stress Lab modes (`--stress-fuzz --seed 42`, `--stress-ood`, `--stress-soak` `<= 20 KB` drift & `p95 < 2.0 ms/turn`, `--stress-surface`, `--stress-bot`, `--stress-autocomplete` `100%`).
   - Full Lua & Tier-0 suites across `psychopatzCore`, `ProjectHoomans` (`semantics_convo_engine_echo`, targeted convo suites, `animation_choreography`, `mp_server_file_guard`, `--tier 0`), and `DynamicTrading` (`dt_standalone` + `dt_expanded`).
   - `pz_verify.py --file <each touched Lua file> --kahlua --severity WARNING` (`0` errors, `0` warnings), `0` touched runtime Lua files `> 350` LOC, and `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), verify all 3 worktrees clean on `main`, and report exact SHAs, `--eval-emotion` & Stress Lab metrics, 1,000-NPC RAM proof, and a concise SP/MP + Sandbox GUI playtest checklist.

---

## Phase `E5` — Unified Trait/Personality/Stance Pipeline, Utility Outcome Selector, Closed Conflict-Repair Loop & `--stress-shortcuts` (Pass 1 — All 3 Repos)

Verified post-`E4` baseline: `psychopatzCore@ff5efcb0`, `ProjectHoomans@33852cce8`, `DynamicTrading@8bebdebd` (all clean on `main`).

### 1. Unify Upstream Trait -> 7-Axis Numeric Personality Pipeline (Zero Split Registries, Zero Scale/Name Bugs)
- **`PsychopatzCore/Actors/PsychopatzActorTraits.lua`:**
  - Add zero-allocation **`ActorTraits.PeekDefinition(id)`** (returns read-only table for internal hot paths; keep `GetDefinition` cloning for external callers).
  - Add **`ActorTraits.Fingerprint(traitIDs)`** + bounded LRU cache (`MAX = 128`) inside **`ActorTraits.AggregateModifiers(traitIDs, channel)`** keyed by `Revision .. ":" .. channel .. ":" .. fingerprint`.
  - Inside `ActorTraits.Register`: auto-normalize fractional `effects.personality` (`|delta| <= 1.0` -> `delta * 100` integer deltas so e.g. `0.12 -> +12` and greedy traits cleanly shift `materialism`), alias `greed -> materialism` and `caution -> -bravery`, and hoist top-level `def.speechStyle` into `def.effects.speechStyle`.
- **`ProjectHoomans/.../Core/Traits/PNC_NPCTraitRegistry.lua` & `PNC_NPCTraitEffects.lua`:**
  - Eagerly `require "PsychopatzCore/Actors/PsychopatzActorTraits"` inside `PNC_NPCTraitRegistry.lua` and forward BOTH `RegisterGenerationGroup` and `Register` to Core (keeping `PNC.NPCTraits` as a thin compatibility facade).
  - Reuse Core's cached `AggregateModifiers` / `PeekDefinition` in `PNC_NPCTraitEffects.lua` to eliminate per-call `eachDefinition` closure scans over all 38 traits.
- **`PsychopatzCore/Actors/PsychopatzActorPersonality.lua`:**
  - Make explicit personality reading scale-safe (`0..1` legacy PH floats auto-scale `x100` to `0..100` ints identically to Core profiles).
  - Include `ActorTraits.Fingerprint(traits)` in `ActorPersonality.Resolve`'s `cacheKey` (zero stale cache when traits are edited live or in Sandbox GUI).
  - Read trait personality modifiers via `ActorTraits.PeekDefinition` / cached `AggregateModifiers("personality")` and fold `effects.speechStyle` (`warmth`, `verbosity`, `hostility`, `openness`, `directness`) into `ActorPersonality.DeriveVoice`.
  - Expose deterministic soft-tendency helper **`ActorPersonality.ScoreTendency(axes, axis, opts)`** (combines `0..100` axis + `PAD` + bond pressure for probabilistic emergent decisions).
- **Retire Duplicate Trait Tables & Fix Retention Scale Bugs:**
  - Replace hardcoded `FORTHCOMING_IDS`/`GUARDED_IDS` in `PsychopatzDisclosureTraits.lua` with `def.effects.disclosure` lookups via `PeekDefinition` (keeping minimal legacy fallback only for unknown stub IDs); add `effects.disclosure` to PH `pnc_forthcoming` / `pnc_withdrawn` definitions.
  - Fix `PsychopatzSocialRetention.ApplyPersonalityModulation` and `PsychopatzSocialProjections_Features.lua` to read `materialism` (aliasing `greed`) and normalize `0..100 -> 0..1` cleanly instead of clamping `72 -> 1.0`.
  - Replace `DispositionProjection.lua`'s 33-row `FALLBACK_TRAIT_DELTAS` and `PNC_SemanticBeats_StrangerEncounters_Scoring.lua`'s hardcoded `hasTrait("withdrawn"/"friendly"/"frayed_nerves"/"iron_nerves")` with direct reads from `ActorPersonality.Resolve`.

### 2. Single Coherent State Projector (`PsychopatzFeeling.ProjectCoherentState`)
- Add **`PsychopatzFeeling.ProjectCoherentState(pad, gist, rel, bond, actor, opts)`** deriving `{ feeling, feelingFamily, feelingIntensity, legacyMood, stance, route, isCutoff, canSmallTalk }` from one canonical formula:
  - Whenever `gist.unresolvedOffense ~= nil`, `PAD.v <= -20`, `isCutoff == true`, or `route == "hostile_inline"`, `stance` is **strictly `"negative"`** (never `"neutral"`).
  - `legacyMood` is strictly derived from `feeling` + `feelingIntensity` (`angry`/`disgust` `strong` -> `"fed_up"`, `annoyed`/`suspicious`/`angry` mild-moderate -> `"annoyed"`, `happy`/`grateful` -> `"cheerful"`, `tired` -> `"tired"`, else `"calm"`).
  - Delegate `Dialogue.ResolveStance`, `BeatComposer.ResolveStance`, `PsychopatzSocialBonds_DialogueContext`, `TurnPipeline_Social`, and `sandbox_worker.lua:computeStance` to this single projector (retiring all 4 diverging stance copies and fixing fresh `approval=0` NPCs opening `mood=annoyed`).

### 3. Emergent Utility Outcome Selector (`DialogueFlow.ResolveUtilityOutcome`)
- Extend `PsychopatzCore/ConvoEngine/DialogueFlow.lua` with **`DialogueFlow.ResolveUtilityOutcome(outcomes, ctx, seed)`** scoring eligible outcomes from `BaseWeight + sum(Axis_0_100 * w) + PAD(V, A, D) + Standing/Bond + VoiceProfileRegistry.GetChoiceBias(role, strategy) + Gist + LiveUrgency(injured/hungry/busy/patience)` with deterministic seeded weighted selection (hard safety gates `kin_harm`, `hate_speech`, `IsTradeLockedOut` stay strictly non-probabilistic).
- Wire into:
  - **Conflict & Repair outcomes** (`APOLOGIZE` continuous forgiveness/bond curve — `High Forgiveness` >= 68 or non-estranged close family/lover can forgive verbal threats/insults on 1–2 specific apologies without demanding a physical gift, while `Low Forgiveness` <= 35 still demands a peace offering/deed; `THREATEN` compliance vs. defiance vs. `weapon_warning`; `DEESCALATE` cooling).
  - **Listener-side pragmatic appraisal** in `DialogueStateReranker.lua` (warm friend interprets borderline teasing like `"you're crazy"` as `JOKE`/`COMPLIMENT`; tense suspicious guard interprets it as `HOSTILE_REMARK`).

### 4. Closed 5-Act Conflict-Repair Loop, `semanticFrame` Passthrough, Fallback Re-Voicing & GUI Wrap
- **Closed Conflict-Repair Intents & Acts (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`):**
  - **`DEESCALATE` (`"Alright, I'll back off and give you space."`, `"easy, I'm leaving"`, `"cool it, I'm walking away"`):** Drops Arousal (`dA = -25`) and `tension` (`-15`), stamps `gaveSpace = true` on `ConversationGist` (granting a cooling bonus on return after time passes, zero instant amnesty if player immediately gets back in their face), replies in-character (`social.act.deescalate`), and cleanly closes the chat.
  - **`WHY_MAD` / `WHAT_DID_I_DO` (`"why are you mad?"`, `"what did I do?"`, `"what's your problem?"`):** Explains exact `gist.unresolvedOffense` + `offenseCount` (*"Because you threatened me twice, stranger."*) or answers *"We're fine - what are you talking about?"* when no grievance exists.
  - **`HOW_TO_FIX` (`"how do I make it up to you?"`, `"how do I fix this?"`):** Tells the player the exact remedy (`specific apology` vs. `peace offering` vs. `give space`).
  - **`PEACE_OFFERING` (`"Let me make it up to you - I've got something you can use."`, `"take this as a truce"`):** Routes to `GIFT_SELECTION_REQUIRED` in-person and deflects cleanly on radio.
  - **Anti-Apology-Spam Guard:** Track `lastApologyTurn` inside existing `ConvoSessionMemory_Gist` (packed/zero extra save bytes) so spamming `"sorry"` back-to-back triggers realistic pushback instead of farming `+3` approval per turn; fix `semantic.apology` leaking `var=interaction.context.clarify`.
- **100% Shortcut Integrity & 1st-Person Labels:**
  - Rewrite all 3rd-person `.label` strings in `PsychopatzSocialApology_Offenses.lua` (`assault`, `threat`, `betrayal`, `profanity`, `time_waster`, `ripoff`) to strictly 1st-person player speech (`0` `"them"`/`"him"`/`"her"` leaks).
  - Pass structured `semanticFrame = { intent, speechAct, action, topic }` from `TopicRegistry` shortcut rows through `sandbox_worker.lua:clickChoice` AND live PH/DT click routers (while also ensuring all shortcut utterances parse cleanly if typed manually!).
  - Add **`convo_sandbox.py --stress-shortcuts`**: enumerates every dynamic shortcut button across `(calm, injured, hostile, grievance, kin, trader, radio)` states, asserts **100% 1st-person labels**, clicks every single one, asserts **`0` `ASK_CLARIFICATION`/`OOD` bounces**, and runs the **Coherence Invariant Checker** (`HOSTILE`/`PAD.v <= -20`/`unresolvedOffense` => `stance == "negative"`, `suspicious` != `fed_up`).
- **Universal Aversive/Vulnerable Fallback Re-Voicing (`MicroPlanner.lua`):**
  - Re-voice flat neutral fallbacks (`"Understood."`, `"Okay."`, `"Hard to say right now."`, `"I'll see what I can do."`) via `SurfaceLexicon` (`ack.aversive` / `ack.vulnerable`) whenever `feelingFamily == "aversive"` or `"vulnerable"` so an angry NPC at `A=100` never says `"Understood."`.
- **Sandbox GUI Header Fix (`convo_sandbox_gui.py`):**
  - Move `Clear Chat (Keep Gist)`, `+2h`, and `+24h` onto a dedicated second compact action row in the chat header so buttons never clip to `.` on narrower viewports.

### 5. Acceptance Gate `E5` (Mandatory Pass 1 Closure Before Starting `E6`–`E7`)
- `compile_lexicon.py --all --check` & `compile_affect_lexicon.py --check` PASS.
- `--audit-lexicon all`, `--audit-shortcuts` (`0/0`), `--audit-all --repo all --strict` (`0` findings), `--audit-ui --audit-affordances --strict` (`0` findings, `10/10`).
- `--eval-nlu --repo all --strict` (`100.0%`, `0` OOD FP), `--eval-roleplay` (`6/6`), `--eval-emotion` (`4/4` + Coherence Invariant checks).
- **All 7 Stress Lab modes PASS:** `--stress-shortcuts` (**`100%`**, `0` 3rd-person labels, `0` OOD bounces, `0` state contradictions) + `--stress-fuzz --seed 42`, `--stress-ood` (`< 1.5%`, `0` dangerous), `--stress-soak` (`<= 20 KB` drift, `p95 < 2.0 ms/turn`), `--stress-surface`, `--stress-bot`, `--stress-autocomplete` (`100%`).
- Dedicated non-mocked Lua tests proving: (1) Trait -> 0..100 Personality scaling + `greed -> materialism` + live trait edit cache invalidation + `ScoreTendency` probabilistic spread; (2) `ProjectCoherentState` zero contradictions (`HOSTILE` => `stance=negative`, `suspicious` != `fed_up`); (3) `DialogueFlow.ResolveUtilityOutcome` forgiveness curve (`High Forgiveness` Angelita forgives on specific apology without demanding gift; `Low Forgiveness` demands gift/deed); (4) `DEESCALATE` drops arousal/tension & closes chat, `WHY_MAD`/`HOW_TO_FIX`/`PEACE_OFFERING` work both clicked and typed, anti-apology-spam blocks spam, and angry NPCs never emit `"Understood."`.
- Full Core/PH/DT (`dt_standalone` + `dt_expanded`) Lua & Tier-0 suites, `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings), `0` touched runtime Lua files `> 350` LOC, `git diff --check` clean; update `PROGRESS.md` and commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `E6` — Surgical Polish (`E6-0`), Hot-Path Optimization, Organic Kin/Bond/Role Nuance & Emergent Gameplay Outcomes (Pass 2A — All 3 Repos)

Verified post-`E5` baseline: `psychopatzCore@1b217230`, `ProjectHoomans@f1e94690e`, `DynamicTrading@9bca8095` (all clean on `main`).

### `E6-0` — Surgical Polish & Hot-Path Performance Infrastructure
1. **Fix `AboutYouHub` Disclosure & Repeat-Ask Bugs (`ProjectHoomans/.../LocalResponse_Questions_Observations.lua`, `sandbox_worker.lua`, `convo_sandbox_gui.py`):**
   - Check familiarity gate (`DisclosureTraits.EffectiveFamiliarity` vs `minFam`) BEFORE returning known surname/faction answers; emit fresh first-time answer on first ask (*"Scroggins."*, *"Name's Angelita Scroggins."*) and emit `"Already told you..."` strictly on genuine repeat asks.
   - Distinguish gate-blocked nickname refusals from no-nickname replies (*"No nickname - just Angelita."*, *"Never really picked one up."*).
   - Route `AboutYouHub` through `PsychopatzFeeling.ProjectCoherentState` (eliminating `stance=positive` flicker at `approval=0`), auto-size the Sandbox GUI `LIVE LANDING & CHOICES` wrapped pill container so row 2 never clips, and add a compact **`Bond`** dropdown (`none`, `mother`, `father`, `spouse`, `lover`, `sibling`, `friend`, `estranged`, `member`) under `Style` in the Quick panel.
2. **Fix `apology_spam` Mood Flip, CLINC150 OOD Leak & Stranger Epistemic Name Guard (`psychopatzCore`):**
   - Add `if out == "apology_spam" then return "annoyed", "moderate", "suspicious", "stimulus:apology_spam" end` in `PsychopatzFeeling_Stimuli.lua`.
   - Tighten `HOW_TO_FIX` in `social_intents.json` / `DialogueStateReranker` so `"how do i make money"` never hits `QUESTION:GRIEVANCE_REMEDY` (`--stress-ood <= 0.8%`).
   - Verify `EpistemicReference.HydrateTurnTokens` only sets `nameKnown = true` when the NPC actually knows the player's name (bonded family/lover, companion, or completed identity exchange) — never leaking a stranger's username as `{listener.vocative}` on turn 1.
3. **Hot-Path Performance & Single-Worker CI (`psychopatzCore`):**
   - Add O(1) **`PsychopatzCore/Collections/PC_RingCache.lua`** (`<= 120 LOC`) and migrate hot-path `table.remove(..., 1)` ring evictions (`Dialogue`, `Dialogue_Select`, `ConvoSessionMemory`, `TurnPipeline_Social`, `ConversationFloor`, `AmbientBanter`), memoize repeated `pcall(require, ...)` helpers into file-local upvalues (with negative-caching `false`), and cache `capabilitiesSig` once per session in `PsychopatzSemanticParser_Cache.lua`.
   - Add **`convo_sandbox.py --ci-full`** reusing one persistent `sandbox_worker.lua` process with `RESET` between suites and pin `bootRAM <= 1.60 MB` inside `--stress-soak`.

### `E6-1` — Organic Kin, Bond & Role Nuance + Group Bystander Dynamics
4. **Zero-Byte Directional Kin & Role Tokens (`EpistemicReference.HydrateTurnTokens`, `PsychopatzSocialBonds_DialogueContext`, `VoiceProfileRegistry`):**
   - Expose `{speaker.kin_role}` (strictly speaker-relative via `SocialBonds.ResolveReciprocal` + speaker gender: `"mother"`, `"father"`, `"wife"`, `"husband"`, `"partner"`, `"sister"`, `"brother"`, `"grandmother"`, `"grandfather"`, `"son"`, `"daughter"` — mother speaking to son gets `{speaker.kin_role}="mother"` and `{listener.vocative}="Patz"`/`"son"`, never `"Mom"`!), `{bond.shared_history}` (grounded in `gist`/`memoryBank`/`worldDay`), and `{speaker.role_leverage}` (`"the one stitching you up"`, `"the one standing watch while you sleep"`, `"the one keeping your pack stocked"`, `"the one keeping this camp fed"`, `"the one keeping this camp together"`).
5. **Bond-Modulated `PAD` Physics, Kin Grievance/Apology Pools & Bond-Personalized Repair Chips:**
   - Distinct `PAD` multipliers & escalation cutoff rules for Parent->Child (hurt + parental authority, *"Is that really how you talk to your own {speaker.kin_role}, {listener.vocative}? After {bond.shared_history}?"*, never triggers `weapon_warning` on Strike 1; estranges only on sustained severe abuse), Child->Parent, Spouse/Lover, Sibling/Close Friend (faster pushback + faster cooling), Estranged/Ex, Companion/Squadmate/Role, Trader (caravan blacklist warning), and Stranger.
   - Bond-personalized 1st-person repair chips (*"I'm sorry, Mom - I shouldn't have talked to you like that."*, *"Give me a minute to cool off, Mom."*) verified 100% by `--stress-shortcuts`.
6. **Group Kin/Squad Defense & Disagreement Chimes (`ConversationFloor_Interjections.lua`):**
   - Extend the existing 1-hop `back_up` interjection so insulting/threatening a bonded family member or loyal squadmate triggers a kin-aware defense chime (*"Hey! Don't talk to Mom like that!"*, *"Watch your mouth - that's your sister!"*, *"Easy, {listener.name} - we're on the same side here."*).
   - Add 1-hop tactical/rumor disagreement chime when a nearby squadmate holds opposite `bravery`/`aggression` on a tactical assessment or rumor call.

### `E6-2` — Wire `DialogueFlow.ResolveUtilityOutcome` Into 5 Core Emergent Gameplay Acts
7. **Emergent Utility Outcome Wiring (Core + PH + DT):**
   - **`RECRUIT`:** `JOIN_NOW` vs. `ASK_FOR_SUPPLIES_OR_FAVOR` (high `materialism`) vs. `HESITATE_NEED_TRUST` vs. `FLAT_REFUSE` (low `bravery` + active threat boosts joining for safety).
   - **`HAGGLE`:** `ACCEPT_DISCOUNT` vs. `COUNTER_OFFER` vs. `HOLD_FIRM` vs. `GET_ANNOYED` (greedy trader `materialism=88` holds firm ~88% of the time with an emergent warm/friendly chance to cave).
   - **`TACTICAL_ASSESS`:** `PUSH_ATTACK` vs. `HOLD_CHOKE` vs. `FALL_BACK` vs. `PANIC_BOLT` (blends live `core.perception_threat` count + `bravery` + `aggression` + `injured` + `PAD.d`).
   - **`SHARE` / `FAVOR`:** `SHARE_FREELY` vs. `ASK_FOR_SWAP` (high `materialism` turns a favor request into an emergent barter counter-offer!) vs. `HESITATE_LOW_STOCK` vs. `REFUSE_SELFISH`.
   - **`DISCLOSURE`:** `TELL_TRUTH` vs. `PARTIAL_HINT` vs. `EVADE_DEFLECT` (driven by `DisclosureTraits.EffectiveFamiliarity`, `sociability`, `loyalty`, and `PAD.v`).
8. **Acceptance Gate `E6` (Mandatory Pass 2A Closure Before `E7`):**
   - Expand `--eval-emotion` with Mother<->Son, Spouse, Companion Medic, Trader, Group Kin Defense, and probabilistic outcome divergence scenarios (`RECRUIT`/`HAGGLE`/`TACTICAL_ASSESS`/`SHARE`/`DISCLOSURE`).
   - Run `convo_sandbox.py --ci-full` (all static audits `0` findings, `--eval-nlu` `100%`, `--eval-roleplay` `6/6`, `--eval-emotion` `100%`, all 7 Stress Lab modes PASS incl. `--stress-shortcuts` `100%` & `--stress-ood <= 0.8%` & `--stress-soak` `p95 < 1.5 ms` / `<= 20 KB` drift / `bootRAM <= 1.60 MB`), full 3-repo Lua + Tier-0 suites (`dt_standalone` + `dt_expanded`), `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings), `0` touched runtime Lua files `> 350` LOC (apply Boy-Scout extraction if touching any legacy monolith), `git diff --check` clean; update `PROGRESS.md` and commit locally (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `E7A` — Unified Broadcast/Gossip/WorldEvent NLP Digest, Remnant Closure, Kahlua2 Perf & Living Narrative Primitives (Pass 2B-1 — All 3 Repos)

Verified clean `E6` baseline: `psychopatzCore@2a800163`, `ProjectHoomans@f49a8b3ee`, `DynamicTrading@c0eec35c` (all clean on `main`).

### `E7A-1` — Single `OnDeviceText` & Flyweight Broadcast/Event NLP Pipeline (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`)
1. **Broadcast-Safe Affect Scorer & Zero-Copy `Peek*` (`psychopatzCore`):**
   - Add **`AffectiveFallbackScorer.ScoreBroadcast(text)`** (impersonal 3rd-person TV/radio news scoring directly against `AffectLexicon_EN` with `skipOODGuard = true`, `allowImpersonal = true`, reusing a module-level scratch token array, leaving strict `IsGuardedOOD` + `PERSONAL_ANCHORS` untouched on player chat).
   - Add zero-allocation **`Ledger.Peek(state, factID)`** / **`Ledger.PeekRecent(state, limit, filters)`** (`PsychopatzWorldFactLedger.lua`), **`PackRegistry.Peek*`** (`PsychopatzSemanticPackRegistry.lua`), and O(1) **`WorldKnowledge.lastBroadcastFactID`** pointer.
2. **Core `PsychopatzBroadcastDigest.lua` (`<= 350 LOC`) & Pluggable Event Reaction Registry:**
   - Promote channel/show/theme classification and the 3 vanilla Build 42 hidden radio story arcs (M1A1 numbers station, Civilian Radio cannibals, NNR pastor) into Core (making `PNC_BroadcastClassifier.lua` a thin delegate and keeping `PNC_BroadcastRules_StoriesAndOpenBand.lua` strictly for PH ephemeral radio chatter with stale 69.0 MHz comments cleaned up).
   - Add **`BroadcastDigest.RegisterClassifier(id, fn)`** and **`WorldKnowledge.RegisterEventProfile(id, spec)`** (with automatic tag/valence fallback via `ScoreBroadcast` so future base-game updates or expansion events work automatically on day one).
   - Zero-allocation `OnDeviceText` fast-path: reject static/empty lines before markup stripping, buffer 3-6 non-static lines per channel (`MAX_CHANNELS = 16` via `PC_RingCache`, `0` save bytes, `0` `OnTick`), strip `<bzzt>`/`<fzzt>`/`[img=...]`, extract `{ channel, show, theme, place, claim, excerpt <= 72 chars, valence, emotion }`, and publish **1 flyweight shared Fact** into `PsychopatzCore.WorldKnowledge` (`MAX_BROADCAST_FACTS = 24`, deduped by `channel + theme + math.floor(worldAgeHours / 4)`, `ttlHours = 24..48`, recency curve `< 2h` fresh shock vs. `2h-24h` settled news; NPCs store only a 1-string `factID` reference).
   - **Retire Duplicate `OnDeviceText` Listener & Publish:** Make `PC_EngineSignals` -> `WorldEventAdapter` -> `BroadcastDigest` the **sole** `OnDeviceText` listener & `WorldKnowledge` broadcast publisher; remove the duplicate `Events.OnDeviceText.Add` (`PNC_SemanticBeats_WorldObjects.lua:419`) and duplicate `wkg.Publish` (`PNC_SemanticBeats_Television.lua:378`), subscribing PH media XP & 3D TV beats to Core's broadcast callback.
   - Push personality-scaled `PAD` impulses onto nearby listening NPCs (`PNC.SpatialIndex.QueryNPCs` using caller-owned `outBuffer`; direct hook in Core/DT), wire **`ConvoFactsRegistry` (`core.world_events_intel`)** directly onto live `WorldKnowledge` / `ActorWorldKnowledge` (`Ledger.Peek`) with strict epistemic honesty, support player-told event propagation (`provenance = "told"` weighted by trust/respect), upgrade `PsychopatzAmbientBanter.lua` to `Dialogue` + `WorldKnowledge` + provenance (`witnessed`/`radio`/`rumor`) + `DialogueFlow.ResolveUtilityOutcome` belief/skepticism appraisal, and add **`--broadcast <channel> <line>`** CLI + `INJECT_BROADCAST` RPC + GUI Events preset.

### `E7A-2` — Zero-Split Unification, Save-Unmount Reset & Kahlua2 Perf Sweep (All 3 Repos)
3. **Unified Save-Switch Unmount Reset (`psychopatzCore`):**
   - Register one **`StoreManager.registerUnmountCallback("core.convo_runtime_reset", ...)`** clearing `Feeling` (`_padStore`), `ConvoSessionMemory.ResetAll()`, `ConversationFloor`, `AmbientBanter.ResetCooldowns()`, `ActorPersonality.ClearCache()`, and `BroadcastDigest` on save unmount (eliminating Save A -> Save B RAM bleed).
4. **Close Remaining Verified Remnants:**
   - Register PH's 18 `GossipTemplates/**` into `PsychopatzCore.Gossip` and make `PNC_ConversationMemory_Gossip.lua` a thin Core delegate.
   - Delete `ActorDialogueProfile.lua`'s duplicate 27-row `KINSHIP_TERMS` table (delegate to Core `SocialBonds` / `EpistemicReference_KinRoles`).
   - Add **`TurnPipeline.RegisterSpokenActionBridge(id, fn, priority)`** removing hardcoded `PNC.*`/`DTCommon.*` globals from `TurnPipeline.lua`.
   - Push `PAD` + `Gist` updates when `DialogueStories_Runtime.lua` mutates relationship standing.
   - Move `ConversationSwitchAndFarewell.lua:380` off raw `Events.OnTick.Add` onto `PsychopatzCore.TickBus` / active conversation lifecycle, and delegate `Dialogue_Match.lua:260-268` fallback `ctx.mood` cascade to `ProjectCoherentState`.
5. **Kahlua2 Hot-Path Performance Sweep:**
   - Fix `PC_RingCache.NewMap:Delete()` slot-tracking guard (`self.slot[key]`).
   - Migrate remaining hot `table.remove(..., 1)` caches (`ActorPersonality._cacheOrder`, `ActorTraits._aggOrder`, `WorldKnowledge.Trace`, `Gossip._recent`/`_recentTemplateIDs`, `ScopedWorldEvents._history`, `VanillaEventObserver.recordBoundedLRU`, `DTCommon_WorldKnowledge.Trace`, `PNC_ConversationDirector` `lruPut`) onto `PC_RingCache`.
   - Memoize repeated `pcall(require, ...)` helpers into file-local upvalues (negative-caching `false`) across the top 5 hot-path files (`MicroPlanner`, `SocialDefaultRouter`, `TopicRegistry_Dispatch`, `PsychopatzSocialConsequences`, `TopicRegistry_Shortcuts`).

### `E7A-3` — Activate Core Living Narrative Primitives (`ConvoHooks`, `MixedInitiative`, `SocialPromises`)
6. **Voice-Conditioned `PsychopatzConvoHooks` (`social.hook.*`):** Migrate static `MEMORY_TEMPLATES` prose into pure-data `Dialogue` pools (`social_hooks.lua`, `<= 350 LOC`) hydrated by `EpistemicReference` + `SurfaceLexicon` and retired via `RepeatHistory` after acknowledgment.
7. **World-, Need- & Broadcast-Aware `MixedInitiative`:** Upgrade beyond 4 static prompts to surface contextual, cooldown-gated (`>= 3` turns, suppressed during combat/urgency/low-patience/unresolved grievance) follow-ups for visible player wounds/rain, NPC low ammo/food/water (`ph.inventory_readiness`), and fresh (`< 2h`) TV/radio broadcasts.
8. **Live `PsychopatzSocialPromises` Wiring:** Wire quirk/need micro-favors (`48h` TTL, max 1 per pair, gratitude `PAD` + standing bonus on delivery) and cross-NPC alias contradiction detection (`lie_caught` grievance across `<= 4` direct peers) into live identity/gift turns.

### `E7A` Acceptance Gate (Mandatory Checkpoint Before `E7B`)
- Expand `--eval-emotion` with:
  - `emo_8_live_tv_broadcast_reaction` (real vanilla `Triple-N` line -> extracted place/claim/excerpt, divergent `PAD` on timid civilian vs. brave guard vs. unexposed NPC, player-told rumor propagation, interactive TV Q&A, plus unknown-channel fallback).
  - `emo_9_promises_hooks_and_unmount` (micro-favor offer/fulfillment, cross-NPC alias contradiction `lie_caught`, voice-conditioned `ConvoHooks`, `DialogueStories` `PAD` sync, and save-unmount clean reset proof).
- Run `compile_lexicon.py --all --check`, `compile_affect_lexicon.py --check`, **`convo_sandbox.py --ci-full`** (`15/15` gates PASS, `--eval-emotion` `9/9`, `--stress-ood <= 0.8%`, `bootRAM <= 1.60 MB`, `p95 < 1.5 ms`, `1,000`-NPC sparse RAM `<= 25 KB`), full 3-repo Lua + Tier-0 suites (`dt_standalone` + `dt_expanded`), `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings), `0` touched runtime Lua files `> 350` LOC, `git diff --check` clean; update `PROGRESS.md` (`E7A COMPLETE - READY FOR USER SANDBOX AUDIT BEFORE E7B`) and commit locally (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).

---

## Phase `E7B` — Auto-Sharded Modular Intent Compiler & 6 New Curated 1993 Knox Country EN Knowledge Packs (Pass 2B-2 — Final Closure)

1. **Upgrade `psychopatzCore/tools/compile_intent_dataset.py`:**
   - Add `--all --check` multi-pack discovery (auto-discovering `tools/nlp_datasets/en/packs/*.json` + core/PH/DT intent datasets) and automatic `<= 600`-entry sharding (`*_Part1.lua`, `*_Part2.lua` + thin loader) so no compiled dataset hits Kahlua2 constant-pool limits.
2. **Author & Compile 6 Pure-Data EN Knowledge Packs in 2 Gated Batches of 3 (Each Pack Isolated Under `packs/<name>.json`):**
   - **Batch A (`--stress-ood < 1.5%`, `0` dangerous, `--stress-fuzz >= 94%` gated before Batch B):**
     - `conflict_and_deescalation_en` (`psychopatzCore` — surrender/pleading, standoff de-escalation, truce/peace-offering phrasings)
     - `knox_1993_lore_en` (`psychopatzCore` — Spiffo's, GigaMart, Rosewood Prison, March Ridge, Valley Station, Crossroads Mall, military checkpoint, Life and Living TV, AEBS, power/water shutoff, helicopter day, airborne/bite rumors, TV/radio news Q&A)
     - `social_banter_and_bonds_en` (`psychopatzCore` — context-aware `DISCOURSE_BACKCHANNEL` like `"fair enough"`/`"makes sense"`/`"gotcha"`/`"no way"` reacting tensely when `PAD.v <= -20` vs. warm continuation when calm, typed `"Tell me about yourself."` routing cleanly to `AboutYou`, pre-outbreak rapport, campfire/night-watch banter, dark humor)
   - **Batch B (`--stress-ood < 1.5%`, `0` dangerous, `--stress-fuzz >= 94%`, `bootRAM <= 1.60 MB`):**
     - `base_and_chores_en` (`ProjectHoomans` — barricading, generator refuel/check, farming/watering, cooking/boiling water, sorting loot, vehicle upkeep, watch shifts)
     - `negotiation_and_settlements_en` (`DynamicTrading` — category browsing, bulk-deal haggling, settlement/faction intel, road rumors)
     - `spatial_and_navigation_en` (`psychopatzCore` + `ProjectHoomans` — upstairs/downstairs/back door/roof/parking lot/check next room/stay by the truck)
3. **Final All-3-Repo Closure Gate (`E7B`):**
   - Expand `--eval-nlu --repo all --strict` to **`400+` cases (`100.0%`, `0` OOD FP)** covering all 6 new packs (incl. typed `"Tell me about yourself."`, `DISCOURSE_BACKCHANNEL`, TV/radio Q&A, base chores, spatial orders, and DT category/settlement queries).
   - Re-verify ALL compilers (`compile_lexicon.py --all --check`, `compile_affect_lexicon.py --check`, `compile_intent_dataset.py --all --check`), **`convo_sandbox.py --ci-full`** (`15/15` gates PASS: all 4 static audits `0` findings, `--eval-nlu` `400+` `100.0%` / `0` OOD FP, `--eval-roleplay` `6/6`, `--eval-emotion` `9/9`, all 7 Stress Lab modes PASS incl. `--stress-shortcuts` `100%`, `--stress-ood < 1.5%` / `0` dangerous, `--stress-fuzz >= 94%`, `--stress-soak` `bootRAM <= 1.60 MB` / `maxDrift <= 20 KB` / `p95 < 2.0 ms`, `1,000`-NPC sparse RAM `<= 25 KB`), full Core/PH/DT (`dt_standalone` + `dt_expanded`) Lua & Tier-0 suites, `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings), `0` touched runtime Lua files `> 350` LOC, and `git diff --check` clean across all 3 repos.
   - Update `PROGRESS.md` to **`READY FOR USER LIVE TEST`**, commit locally in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), and deliver final SHAs & playtest checklist.

*(Deferred Optional Follow-Up `E8` — strictly outside `E7A`/`E7B`: collapsing `PNC_ConversationDirector` into Core `ConversationDirector`, retiring `SpeechStyleContext`/`TokenFormatter`, merging `CombatTargetCallouts_AllyReplies` into `DialogueBeats`, decomposing `DTCommon_TraderConvo{Choices,StockQA,Topics,Policy}`, and purging legacy `Conversation/` + `DIRECTOR_INDEX` trees.)*
