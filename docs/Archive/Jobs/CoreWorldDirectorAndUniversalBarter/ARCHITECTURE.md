# Architecture — Core World Director, Population & Universal Barter

## 1. Core World Population Registry (`PsychopatzCore.SurvivorWorld.PopulationRegistry`)
- Self-registering entries under `common/.../Definitions/PopulationEntries/*.lua` (`SettlerCommunity`, `LooterBand`, `ScavengerCrew`, `RefugeeGroup`), plus `DTCommon/common/.../Definitions/Population/CaravanEntry.lua` and any future mod's `common/` files.
- Fields: `id`, `kind` (`"group" | "community"`), `factionType`, `groupType`, `requiresMod`, `weight`, `memberCount = { min, max }`, `minWorldAgeDays`, `minPlayerDistance` (`>= 250`), `startPresence` (`"abstract"` default), `maxActiveGlobal`, `maxPerSector`, `allowPassiveScavenge`, `mobilityProfile`, `onCommitted(group, plan, ctx)`.
- Global pacing invariant: `MAX_NEW_GROUPS_PER_TICK = 1` across the world director; new groups start `abstract` at `>= 250` tiles so world boot never freezes.
- When `ProjectHoomans` is loaded, `PNC.PopulationDirector` is the sole spatial/sector spawn coordinator; `DTAbstract_SurvivorWorldRuntime` bootstraps only in standalone mode (`PNC == nil`).

## 2. Core Destination & Mobility Director (`PsychopatzCore.SurvivorWorld.DestinationDirector`)
- Replaces the 4 split destination loops (`PNC_AbstractTraversal_Destinations`, `PNC_MobileGroupDirector_DepartureTargets`, `PNC_CommercialMobilityService`, `DTCommon_TraderWorld.SelectDestination`) with one pluggable Core pipeline:
  - `RegisterLocationProvider(id, fn)` — Core settlements/POIs/corridor ambush points + Hoomans `player_bases` + future mod landmarks.
  - `RegisterScorer(id, spec)` — priority-ordered, scope-filtered scoring factors (Core built-ins: distance, danger, resource need, `ScavengeLedger` depletion, revisit cooldown, recent threat, looter raid, desperation, home return; DT plugs in `dt.commercial_opportunity`).
  - `RegisterMobilityProfile(groupType, profile)` — declarative weights, pit-stop/shelter flags, speed, visit duration, cooldown.
  - `RegisterArrivalHandler(id, fn)` — fires cleanly on `ARRIVED` (Hoomans visit/admission/aftermath; DT `MarkSettlementVisit` + gossip).
- Zero bare `table.sort`; `PC_Util.sort` + static comparators throughout.

## 3. Core Trade Provider Registry & Barter Eval (`PsychopatzCore.Actors.TradeRegistry` & `BarterEval`)
- `TradeRegistry`: priority providers (`dt.merchant @ 100`, `dt.caravan_guard_referral @ 90`, `pnc.survivor_barter @ 50`, plus future mod fixers) rendering through `PsychopatzTradeWindow` + `PsychopatzTradeEndpoint`.
- `BarterEval`: shared hygiene/condition gate (rotten/tainted/poison/waste/broken), protected-essentials filter (worn outfit/armor/bag, primary & reserve weapons, matching ammo, radio, last 2 bandages, last water bottle, last 1-2 food items), live need & upgrade appetite scoring (`★ Upgrade`, `★ Desperate Need`), no-arbitrage guard (`sell <= floor(buy * 0.92)`), pure item-for-item + pocket cash settlement (`$0-$80`), and `SelectBestSquadUpgradeRecipient` for shared squad/caravan gear pooling.

## 4. Startup Freeze, Guard Decoupling & Churn Eliminations
- Starting companions: staggered `MAX_COMPANION_SPAWNS_PER_TICK = 1` in `PNC_StartingCompanionService_Ensure`.
- Caravans: remove `force = true` Frame-0 dump in `DTLive_CaravanService.OnWorldSeedCommitted`; replace `45-90` tile ring with `>= 250-600` tile abstract spawn; pass real merchant `displayName` to `Service.Create`; reject placeholder `"Caravan Trader"` in `DTCommon_TraderReferral`; strip merchant-only choices from guards.
- Scavenge & Provision churn: respect `allowPassiveScavenge = false` for `DT.trader` / caravans; add `scavengePackFullUntil` cooldown (cleared on barter/drop/bag upgrade); gate `ProvisionScheduler` away from unbacked wild NPCs.
