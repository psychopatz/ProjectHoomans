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
    end)
end)

T.finish()
