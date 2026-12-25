# Core World Director, Plug-and-Play Population & Universal Survivor Barter

## Objective
1. Eliminate first-start freezing (~7.2s Frame-0 8-caravan live spawn storm + 6,036ms Frame-1 6-companion burst) and Day-1 NPC clustering around spawn.
2. Standardize World Population (`PopulationRegistry`), World Destination & Mobility Direction (`DestinationDirector`), and Actor Trade/Barter Providers (`TradeRegistry` + `BarterEval`) in `psychopatzCore` so `ProjectHoomans`, `DynamicTrading`, and any future mod plug into **one** self-registering authority with zero split systems.
3. Fix the `"Caravan"` guard referral bug and cleanly decouple guards/non-traders from merchant UI.
4. Implement grounded, emergent **Universal Survivor Barter** with **Shared Squad/Caravan Gear Adoption** (`ReconcileSquadLoadout`) so items traded to any non-hostile NPC or caravan (bags, weapons, armor, winter coats, meds, food) are actually adopted, equipped, and used.

## Participating Repositories (Strict Dependency Order)
1. `psychopatzCore` — `PopulationRegistry`, `DestinationDirector`, `TradeRegistry`, `BarterEval`, self-registering `Definitions/PopulationEntries/*.lua`, and updated `README_MODDING.md`.
2. `ProjectHoomans` — Staggered starting companions (1/tick), unified `PopulationDirector` / `AbstractTraversal` adoption of Core registries, zero-churn scavenging/provisioning fixes, `PNC_Inventory_BagAdoption` (`cond` + `PC_Util.sort` + `ReconcileSquadLoadout`), and `PNC_SurvivorBarter`.
3. `DynamicTrading` — Plug-in `CaravanEntry` + `dt.commercial_opportunity` scorer + `dt.merchant`/`dt.caravan_guard_referral` trade providers, kill Frame-0 `force=true` caravan dump & `45-90` tile ring, gate `DTAbstract` bootstrap to standalone (`PNC == nil`), fix `"Caravan"` referral & guard choices, and wire squad upgrade adoption on player sales.
4. `MarketSense` — Read-only verification participant (no changes).
