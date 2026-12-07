-- Domain test suite: Immersive NPC Retaliation, Combat Morale Break,
-- and Last-Man-Standing Surrender.
-- @allow-fault-injection: isolated combat morale harness stubs
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function bootstrapMoraleEnv()
    for k in pairs(package.loaded) do
        if type(k) == "string" and string.sub(k, 1, 4) == "PNC/" then
            package.loaded[k] = nil
        end
    end

    local nowVal = 10000
    local records = {}

    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
            HasServerAuthority = function() return true end,
        },
    }

    PNC = {
        Const = {
            ATTACK_TYPE_NONE = "none",
        },
        Core = {
            Now = function() return nowVal end,
            NowWorldAgeHours = function() return 10.0 end,
        },
        Registry = {
            Data = records,
            Get = function(id) return records[tostring(id)] end,
        },
        Factions = {
            GetFactionID = function(r) return r and r.factionID or nil end,
        },
    }

    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
    })

    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Flee.lua")
    T.load("ProjectHoomans", "server", "PNC/Social/PNC_CeasefireService.lua")
    T.load("ProjectHoomans", "server", "PNC/Combat/PNC_CombatMoraleService.lua")

    return {
        addNPC = function(r) records[tostring(r.id)] = r end,
    }
end

T.suite("combat.combat_retaliation_morale", function()
    T.test("brave_armed_retaliates_while_cowardly_unarmed_flees", function()
        local env = bootstrapMoraleEnv()
        local brave = {
            id = "npc_brave",
            alive = true,
            factionID = "fac_a",
            x = 100,
            y = 100,
            z = 0,
            armed = true,
            personality = { bravery = 0.85 },
            health = { state = "normal", current = 80, max = 100 },
            runtime = {},
        }
        local coward = {
            id = "npc_coward",
            alive = true,
            factionID = "fac_b",
            x = 120,
            y = 100,
            z = 0,
            armed = false,
            personality = { bravery = 0.15 },
            health = { state = "normal", current = 80, max = 100 },
            runtime = {},
        }
        env.addNPC(brave)
        env.addNPC(coward)

        local player = { isPlayer = true, username = "attacker", x = 98, y = 100 }
        local resBrave = PNC.CombatMoraleService.OnActorDamaged(brave, player, { now = 10000 })
        T.equal(resBrave, "retaliate", "brave armed NPC retaliates")
        T.truthy((brave.runtime.factionSelfDefenseUntil or 0) > 10000, "retaliation window set")

        local resCoward = PNC.CombatMoraleService.OnActorDamaged(coward, player, { now = 10000 })
        T.equal(resCoward, "flee", "cowardly unarmed NPC flees instead of fighting to death")
        T.truthy(coward.fleeState and coward.fleeState.active == true, "coward entered BehaviorFlee")
    end)

    T.test("ally_reactions_split_by_personality", function()
        local env = bootstrapMoraleEnv()
        local victim = {
            id = "v_1",
            alive = true,
            factionID = "fac_squad",
            x = 100,
            y = 100,
            z = 0,
            armed = true,
            personality = { bravery = 0.75 },
            health = { state = "normal", current = 75, max = 100 },
            runtime = {},
        }
        local braveAlly = {
            id = "a_brave",
            alive = true,
            factionID = "fac_squad",
            x = 103,
            y = 100,
            z = 0,
            armed = true,
            personality = { bravery = 0.85 },
            health = { state = "normal", current = 100, max = 100 },
            runtime = {},
        }
        local timidAlly = {
            id = "a_timid",
            alive = true,
            factionID = "fac_squad",
            x = 104,
            y = 100,
            z = 0,
            armed = false,
            personality = { bravery = 0.15 },
            health = { state = "normal", current = 100, max = 100 },
            runtime = {},
        }
        env.addNPC(victim)
        env.addNPC(braveAlly)
        env.addNPC(timidAlly)

        local player = { isPlayer = true, username = "attacker", x = 97, y = 100 }
        local outcome, allyReactions = PNC.CombatMoraleService.OnActorDamaged(victim, player, { now = 10000 })
        T.equal(outcome, "retaliate", "victim retaliated")
        T.equal(allyReactions.retaliate, 1, "brave armed ally rallied to defend")
        T.equal(allyReactions.flee, 1, "unarmed timid ally broke morale and fled")
        T.truthy((braveAlly.runtime.factionSelfDefenseUntil or 0) > 10000, "brave ally has self-defense active")
        T.truthy(timidAlly.fleeState and timidAlly.fleeState.active == true, "timid ally is fleeing")
    end)

    T.test("last_man_standing_surrender_on_damage_and_ally_downed", function()
        local env = bootstrapMoraleEnv()
        local loneRaider = {
            id = "raider_last",
            alive = true,
            factionID = "fac_raiders",
            x = 100,
            y = 100,
            z = 0,
            armed = true,
            personality = { bravery = 0.5 },
            health = { state = "normal", current = 25, max = 100 },
            runtime = {},
        }
        env.addNPC(loneRaider)
        local player = { isPlayer = true, username = "hero", x = 98, y = 100 }

        local outcome = PNC.CombatMoraleService.OnActorDamaged(loneRaider, player, { now = 10000 })
        T.equal(outcome, "surrender:pending_player_mercy", "critically wounded lone human raider pleads for mercy")
        T.truthy((loneRaider.runtime and loneRaider.runtime.surrenderingUntil or 0) > 10000, "surrendering raider enters hold-fire window")

        -- Verify drop_gear mercy choice strips non-worn gear/cash and starts flee!
        loneRaider.cash = 25
        loneRaider.inventory = { items = { { fullType = "Base.Crowbar", equipped = false }, { fullType = "Base.Jacket", equipped = true } } }
        local okDrop, dropReason, dropDetail = PNC.CeasefireService.ResolveMercyDecision(
            loneRaider,
            { isPlayer = true, key = "player:hero", id = "hero", x = 98, y = 100 },
            "drop_gear",
            { now = 11000 }
        )
        T.truthy(okDrop, "drop_gear mercy decision succeeded")
        T.equal(dropReason, "dropped_gear_and_fleeing", "surrenderer drops gear and flees")
        T.equal(loneRaider.cash, 0, "cash dropped")
        T.equal(#loneRaider.inventory.items, 1, "only worn clothing kept")
        T.equal(dropDetail.dropped, 2, "dropped 1 item + cash")
        T.truthy(loneRaider.fleeState and loneRaider.fleeState.active == true, "spared surrenderer enters BehaviorFlee")

        -- Verify client InlineChat exposes 3 surrender mercy quick-reply chips.
        T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_FactionTollConversation.lua")
        local mercyChoices = PNC.FactionTollConversation.BuildChoices({ kind = "surrender_mercy", demandID = "surrender:raider_lone" })
        T.equal(#mercyChoices, 3, "InlineChat exposes 3 surrender mercy chips")
        T.equal(mercyChoices[1].id, "spare", "first chip is spare")
        T.equal(mercyChoices[2].id, "drop_gear", "second chip is drop_gear")
        T.equal(mercyChoices[3].id, "no_mercy", "third chip is no_mercy")
    end)

    T.test("unified_conflict_policy_prevents_flee_overwrite_and_handles_npc_vs_npc", function()
        bootstrapMoraleEnv()
        PNC.Const = {
            TACTICAL_CLASS_NEUTRAL = "neutral",
            TACTICAL_CLASS_HOSTILE = "hostile",
            ORDER_HOSTILE_HUNT = "hostile_hunt",
        }
        PNC.Types = {
            ResolveTacticalClass = function(r) return type(r) == "table" and (r.tacticalClass or "neutral") or "neutral" end,
            NormalizeTacticalClass = function(v) return tostring(v or "neutral") end,
            DefaultHostility = function(c) return { attackPlayers = (c == "hostile"), attackNPCs = (c == "hostile") } end,
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_ConflictPolicy.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_Relationships.lua")

        -- 1. NPC-vs-NPC hit through ConflictPolicy.OnDamageEvent triggers flee on unarmed neutral.
        local coward = {
            id = "npc_coward_u2",
            alive = true,
            tacticalClass = "neutral",
            factionID = "fac_civ",
            x = 100, y = 100, z = 0,
            armed = false,
            personality = { bravery = 0.2 },
            health = { state = "normal", hp = 80, maxHp = 100 },
            runtime = {},
        }
        local attackerNPC = {
            id = "npc_bandit_u2",
            alive = true,
            tacticalClass = "hostile",
            factionID = "fac_raiders",
            x = 96, y = 100, z = 0,
            armed = true,
            health = { state = "normal", hp = 100, maxHp = 100 },
            runtime = {},
        }
        local outcome = PNC.ConflictPolicy.OnDamageEvent(coward, attackerNPC, {
            attackerKind = "npc",
            damage = 15,
            now = 12000,
        })
        T.equal(outcome, "flee", "NPC-vs-NPC damage routed through ConflictPolicy triggers morale flee")
        T.truthy(coward.fleeState and coward.fleeState.active == true, "victim entered active fleeState")

        -- 2. EvaluateRelation respects fleeing posture and CanAttack returns false.
        local stance, reason = PNC.ConflictPolicy.EvaluateRelation(coward, attackerNPC)
        T.equal(stance, "fleeing", "fleeing observer evaluates as fleeing")
        T.equal(reason, "observer_fleeing", "fleeing reason reported")
        T.falsy(PNC.ConflictPolicy.CanAttack(coward, attackerNPC), "fleeing observer cannot initiate attack")

        -- 3. ProvokeNeutralByPlayer does NOT overwrite a fleeing neutral into hostile hunt.
        local provoked, provokeReason = PNC.Relationships.ProvokeNeutralByPlayer(coward)
        T.falsy(provoked, "ProvokeNeutralByPlayer refuses to overwrite fleeing neutral")
        T.equal(provokeReason, "fleeing", "provoke refusal reason is fleeing")
        T.equal(coward.tacticalClass, "neutral", "fleeing neutral remains neutral, not hostile hunt")

        -- 4. ShouldReconciliationPreserveState preserves active flee.
        local preserve, preserveReason = PNC.ConflictPolicy.ShouldReconciliationPreserveState(coward, 12000)
        T.truthy(preserve, "reconciliation preserves active flee state")
        T.equal(preserveReason, "active_flee", "preserve reason is active_flee")

        -- 5. Stomp / BareHands / Blunt attacks never resolve to laceration; sharp blades do.
        PNC.CombatResolution = {}
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_HitEvent.lua")
        local bareHands = { getFullType = function() return "Base.BareHands" end }
        local baseballBat = {
            getFullType = function() return "Base.BaseballBat" end,
            getCategories = function() return { "Blunt" } end,
        }
        local kitchenKnife = {
            getFullType = function() return "Base.KitchenKnife" end,
            getCategories = function() return { "SmallBlade" } end,
        }
        T.equal(PNC.CombatResolution.ResolveWoundType("melee", bareHands, nil, "stomp", "Base.BareHands"), "bruise", "stomp inflicts non-bleeding bruise instead of laceration")
        T.equal(PNC.CombatResolution.ResolveWoundType("melee", baseballBat, nil, "player_weapon", "Base.BaseballBat"), "bruise", "blunt weapon inflicts bruise instead of laceration")
        T.equal(PNC.CombatResolution.ResolveWoundType("melee", kitchenKnife, nil, "player_weapon", "Base.KitchenKnife"), "laceration", "sharp blade still causes laceration")

        -- 6. Player surrender 1-grace lifecycle: holds fire immediately, revoked permanently on re-provocation.
        PNC.CeasefireService.ResetRuntime()
        local hostileNPC = {
            id = "raider_grace_1",
            alive = true,
            tacticalClass = "hostile",
            factionID = "fac_bandits_grace",
            hostility = { attackPlayers = true, attackNPCs = true },
            x = 100, y = 100, z = 0,
            armed = true,
            health = { state = "normal", current = 100, max = 100 },
            runtime = {},
        }
        local pGrace = { isPlayer = true, key = "player:donnie", username = "donnie", x = 102, y = 100 }
        T.truthy(PNC.ConflictPolicy.CanAttack(hostileNPC, pGrace), "hostile NPC can attack before surrender")
        local okSurr, surrRes = PNC.CeasefireService.AttemptSurrender(pGrace, { hostileNPC }, { roll = 0.1, worldAgeHours = 10.0 })
        T.truthy(okSurr and surrRes == "ceasefire_accepted", "first surrender accepted (1 grace)")
        T.falsy(PNC.ConflictPolicy.CanAttack(hostileNPC, pGrace), "hostile NPC immediately holds fire under active ceasefire")

        -- Re-provoking revokes ceasefire permanently; second surrender is rejected for good.
        PNC.ConflictPolicy.OnDamageEvent(hostileNPC, pGrace, { attackerKind = "player", attackerUsername = "donnie", damage = 10, now = 15000 })
        T.truthy(PNC.ConflictPolicy.CanAttack(hostileNPC, pGrace), "re-provoked NPC immediately resumes attacking")
        local okAgain, againRes = PNC.CeasefireService.AttemptSurrender(pGrace, { hostileNPC }, { roll = 0.1, worldAgeHours = 10.1 })
        T.falsy(okAgain, "second surrender rejected after re-provocation")
        T.equal(againRes, "ceasefire_revoked", "grace permanently revoked")

        -- 7. Trait-driven AI-vs-AI mercy: compassionate neutral spares freely; ruthless raider gives no mercy.
        PNC.CeasefireService.ResetRuntime()
        local surrenderingNeutral = {
            id = "neutral_surr_1",
            alive = true,
            tacticalClass = "neutral",
            x = 100, y = 100, z = 0,
            cash = 15,
            health = { state = "normal", current = 25, max = 100 },
            runtime = {},
        }
        local compassionateVictor = {
            id = "medic_victor",
            alive = true,
            personality = { compassion = 0.85, aggression = 0.2 },
            x = 102, y = 100, z = 0,
            runtime = {},
        }
        local okSpareAI, spareAIRes = PNC.CeasefireService.AttemptSurrender(surrenderingNeutral, { compassionateVictor }, { worldAgeHours = 10.0 })
        T.truthy(okSpareAI and spareAIRes == "ceasefire_accepted", "compassionate AI spares surrendering neutral freely")
        T.equal(surrenderingNeutral.cash, 15, "compassionate victor did not loot the neutral")
    end)
end)

T.finish()
