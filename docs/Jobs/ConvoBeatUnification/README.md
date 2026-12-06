# Convo & Beat Unification (`ConvoBeatUnification`)

## Objective
Fix silent/missed triggers, eliminate awkward overlapping or repetitive overhead speech, collapse split dialogue directors, and reduce beat tick overhead to `< 0.5 ms` average by improving the **existing** `ConvoDSL` (`.convo`) + `PC_EngineSignals` + `DialogueBeats` + `ConversationDirector` + `SpeechTransport` + `SocialFlavorClient` stack **in place** — with zero new parallel systems, zero CodeBuilder revival, and zero vanilla game-file patches.

## Scope & Participating Repositories (Strict Dependency Order)
1. **`psychopatzCore`** (`Contents/mods/PsychopatzCore/{common,42.23}`) — Extend `PC_EngineSignals.lua` with native Build 42 `WEATHER_PERIOD` and `ELECTRICITY_CHANGED` signals; align `PsychopatzSocialFlavorClient.lua` floor arbitration so server-admitted `threadID` / `sceneID` continuations are paced cleanly rather than silently dropped.
2. **`ProjectHoomans`** (`Contents/mods/ProjectHoomans/{common,42.23}`) — Fix cooldown burn-on-drop and acoustic `CanHear`, upgrade `DialogueBeats` and `SceneAdopters` to turn-by-turn pacing with bubble-scoped floors and non-repetition LRU, wire `StreetInteraction` to real `.convo` realization (retiring the stubbed `DialogueMicroBeatDirector` dead end), replace the starved `1ms × 10s` watcher carousel and `Registry.ForEach` beat scans with event-driven triggers, and upgrade `PNC_BeatDebugWindow`.
3. **`DynamicTrading`** (`Contents/mods/{DTCommon,DTAbstract,DTHoomans}/{common,42.23}`) — Verification participant only (confirm zero regressions in both Standalone `PNC == nil` and Expanded profiles after `PC_EngineSignals` / `SocialFlavorClient` updates).

## Document Map
- `AUDIT.md` — Source-verified B0 audit of defects, 4 split brains, 22 beat watcher files, 32 direct emitters, and Build 42 Java event verification.
- `ARCHITECTURE.md` — Target in-place architecture, acoustic hearing model, turn-by-turn paced runner, event intake, and Kahlua2/performance contracts.
- `ROADMAP.md` — Phased execution plan (`B0`–`B4`) and acceptance gates.
- `PROGRESS.md` — Accepted status, verified repo baseline, and active Next Chunk.
- `HANDOFF.md` — Resumable multi-repo state vector and exact verification status.
- `AGENT_RUNBOOK.md` — Single-agent sequential execution rules, Kahlua2 safety rules, and canonical test commands.
