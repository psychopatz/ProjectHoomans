# Unified Loadout, Faction/Archetype Decoupling & Core Weather Dressing

## Objective
Fix unarmed settlements/groups, eliminate the split Core vs. ProjectHoomans equipment-generation pipeline, decouple `factionType` / `factionRole` / `archetypeID`, add self-registering Lua loadout pools & overrides (with opt-out MarketSense modded weapon/item safety gates), and move dynamic weather dressing + thermal protection into `PsychopatzCore` so `ProjectHoomans` and `DynamicTrading` share one authoritative pipeline with zero legacy shims.

## Participating Repositories (Strict Dependency Order)
1. `psychopatzCore` — Canonical loadout pools, resolver, MarketSense bridge, Core sandbox options, faction profiles/rosters, archetypes, and Core weather dressing.
2. `ProjectHoomans` — Purge split equipment pools/generator & duplicate sandbox options; adopt Core resolver, faction rosters, weather dressing, real clothing insulation/waterRes in physiology, and weapon-to-skill synergy.
3. `DynamicTrading` — Align `DTCommon_TraderPresets` and `Trader` faction profile onto Core's single resolver and portrait weather dressing.
4. `MarketSense` — Read-only catalog/sampler participant (no breaking changes).

## Documents
- `ARCHITECTURE.md` — Single-authority contracts, schemas, decoupling rules, MarketSense safety gates, and weather dressing boundary.
- `ROADMAP.md` — Phased deliverables (Phases 0–5) and behavioral acceptance gates.
- `PROGRESS.md` — Live execution log and verified test/lint evidence.
- `HANDOFF.md` — Multi-repo HEAD vector and user native SP/MP acceptance checklist.
