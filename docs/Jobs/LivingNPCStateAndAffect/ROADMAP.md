# Roadmap: Living NPC Affect, Conversation Gist, Pronouns & Personality Voice (`E1`–`E4`)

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
