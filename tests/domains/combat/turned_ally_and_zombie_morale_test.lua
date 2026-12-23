-- @allow-fault-injection: isolated unit seam stubs for Phase R4/R5 zombie morale wiring, turned-ally push_only hesitation & mercy-kill arc, debug telemetry, and combat performance guardrail
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat.turned_ally_and_zombie_morale", function()
    T.test("zombie morale breaks non-companions into flee while player companions stay loyal_cautious", function()
        local now = 10000
        local fleeCalls = {}

        PNC = {
            Core = { Now = function() return now end },
            Const = { ATTACK_TYPE_NONE = "none" },
            Factions = {
                GetFactionID = function(rec) return rec.factionID end,
            },
            SpatialIndex = {
                QueryNPCs = function() return {} end,
            },
            BehaviorFlee = {
                StartFlee = function(rec, spec)
                    fleeCalls[#fleeCalls + 1] = { id = rec.id, reason = spec.reason }
                    rec.fleeState = { active = true, reason = spec.reason }
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "server", "PNC/Combat/PNC_CombatMoraleService.lua")

        -- 1. Player companion bitten at 20% HP stays loyal (never flees/abandons player).
        local companion = {
            id = "npc_carroll",
            x = 10, y = 10, z = 0,
            alive = true,
            recruited = true,
            ownerUsername = "psychopatz",
            personality = { bravery = 0.2 },
            health = { current = 20, max = 100, state = "normal" },
            runtime = { combatStyle = { archetype = "skirmisher" } },
        }
        local compOutcome = PNC.CombatMoraleService.OnZombieDamaged(companion, {
            now = now,
            woundType = "bite",
            threatCount = 5,
            threatX = 12, threatY = 10,
        })
        T.equal(compOutcome, "loyal_cautious",
            "player companion stays loyal under zombie bite and horde pressure")
        T.equal(#fleeCalls, 0, "companion never triggers morale-break flee")
        T.equal(companion.runtime.combatStyle, nil,
            "companion invalidates cached combatStyle to refresh cautious spacing")

        -- 2. Non-companion neutral/raider bitten & low HP breaks morale into BehaviorFlee.
        local neutral = {
            id = "npc_raider_1",
            x = 30, y = 30, z = 0,
            alive = true,
            factionID = "fac_raiders",
            personality = { bravery = 0.35 },
            health = { current = 28, max = 100, state = "normal" },
            runtime = {},
        }
        local neutralOutcome = PNC.CombatMoraleService.OnZombieDamaged(neutral, {
            now = now,
            woundType = "bite",
            threatCount = 4,
            threatX = 32, threatY = 30,
        })
        T.equal(neutralOutcome, "flee",
            "non-companion bitten at low HP breaks morale and flees")
        T.equal(#fleeCalls, 1, "triggered BehaviorFlee.StartFlee")
        T.equal(fleeCalls[1].reason, "zombie_bite_morale_break",
            "records zombie_bite_morale_break flee reason")
    end)

    T.test("turned ally triggers automatic push_only hesitation for bonded/squad allies, skips strangers, and emits mercy-kill + explored container on second death", function()
        local now = 20000
        local hesitationBarks = {}
        local mercyKills = {}
        local meleeCalls = 0
        local shoveCalls = 0

        local zombieModData = {
            PNC_ReanimatedFrom = "npc_carroll",
            PNC_ReanimatedFromVersion = 1,
            PNC_ReanimatedName = "Carroll patz",
            PNC_ReanimatedFactionId = "fac_patz",
            PNC_ReanimatedColonyOwned = true,
        }
        local zombieInvExplored = false
        local zombieHealth = 1.0
        local zombieDead = false
        local turnedZombieObj = {
            getModData = function() return zombieModData end,
            getX = function() return 1.0 end,
            getY = function() return 0.0 end,
            getZ = function() return 0 end,
            getHealth = function() return zombieHealth end,
            setHealth = function(_, v) zombieHealth = v; if v <= 0 then zombieDead = true end end,
            isDead = function() return zombieDead end,
            Kill = function() zombieDead = true; zombieHealth = 0 end,
            getInventory = function()
                return {
                    setExplored = function(_, v) zombieInvExplored = v == true end,
                    getItems = function() return { size = function() return 0 end } end,
                }
            end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(ax, ay, bx, by)
                    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
                    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
                    return (dx * dx) + (dy * dy)
                end,
                LogRecordDebug = function() end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Perception = {
                FindZombieByID = function(id)
                    return id == "z_carroll" and turnedZombieObj or nil
                end,
            },
            Relationships = {
                GetPair = function(a, b)
                    if a == "npc_sara" and b == "npc_carroll" then
                        return { bondClass = "family" }
                    end
                    return nil
                end,
            },
            Equipment = {
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "melee_ready", hasWeapon = true }
                end,
                ApplyCombatState = function() end,
            },
            Combat = {
                TryMelee = function()
                    meleeCalls = meleeCalls + 1
                    return true, "melee_attack_started"
                end,
                TryShove = function(_, _, _, reason)
                    shoveCalls = shoveCalls + 1
                    return true, reason or "shove_started"
                end,
                PumpAttackAction = function() return false, nil end,
                FaceTarget = function() end,
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                ClearCombatTarget = function(rec) rec.runtime.target = nil end,
                HaltMovement = function() end,
                ResolveCombatApproachMode = function(_, m) return m end,
                MoveRecord = function() return true end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    OnTurnedAllyHesitation = function(speaker, victim)
                        hesitationBarks[#hesitationBarks + 1] = {
                            speaker = speaker.id,
                            victim = victim.id,
                            bondTier = victim.bondTier,
                        }
                    end,
                    OnTurnedAllyPutDown = function(killer, victim)
                        mercyKills[#mercyKills + 1] = {
                            killer = killer.id,
                            victim = victim.id,
                            name = victim.name,
                        }
                    end,
                },
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Constraints.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatResolution/PNC_CombatResolution.lua")

        local target = {
            kind = "zombie",
            zombieId = "z_carroll",
            worldObject = turnedZombieObj,
            x = 1.0, y = 0.0, z = 0,
            distSq = 1.0,
            visible = true,
        }

        -- 1. Family member Sara automatically hesitates (push_only, ~4.2s), shoves, and barks once.
        local sara = {
            id = "npc_sara",
            x = 0, y = 0, z = 0,
            alive = true,
            factionID = "fac_patz",
            personality = { bravery = 0.5 },
            runtime = {},
        }
        local body = { getX = function() return 0 end, getY = function() return 0 end }
        T.equal(PNC.CombatEngagement.Tick(sara, body, target), true, "Sara enters hesitation push_only")
        T.equal(shoveCalls, 1, "Sara shoves her turned family member instead of swinging")
        T.equal(meleeCalls, 0, "Sara does not swing lethally during hesitation")
        T.equal(#hesitationBarks, 1, "Sara emits turned-ally hesitation bark")
        T.equal(hesitationBarks[1].bondTier, "family", "bark uses family bond tier")
        T.truthy(sara.runtime.activeCombatConstraint ~= nil
            and sara.runtime.activeCombatConstraint.mode == "push_only",
            "activeCombatConstraint telemetry populated for debug UI")

        -- 2. Unrelated stranger does NOT hesitate and swings immediately.
        local stranger = {
            id = "npc_stranger",
            x = 0, y = 0, z = 0,
            alive = true,
            factionID = "fac_other",
            runtime = {},
        }
        T.equal(PNC.CombatEngagement.Tick(stranger, body, target), true, "stranger engages normally")
        T.equal(meleeCalls, 1, "stranger swings lethally with zero hesitation")

        -- 3. After Sara's hesitation window expires, she resumes lethal melee cleanly.
        now = now + 5000
        T.equal(PNC.CombatEngagement.Tick(sara, body, target), true, "Sara resumes combat after hesitation expires")
        T.equal(meleeCalls, 2, "Sara performs lethal melee after hesitation expires")

        -- 4. Putting down the turned ally marks its container explored and triggers mercy-kill beat.
        local applied = PNC.CombatResolution.ApplyZombieDamage(sara, body, target, {
            amount = 50,
            attackType = "melee",
            attackKind = "melee",
        })
        T.equal(applied, true, "ApplyZombieDamage kills turned ally")
        T.equal(zombieDead, true, "turned ally zombie is dead")
        T.equal(zombieInvExplored, true,
            "second death marks turned ally container explored so ItemPickerJava never injects vanilla loot")
        T.equal(#mercyKills, 1, "emits OnTurnedAllyPutDown mercy-kill beat")
        T.equal(mercyKills[1].victim, "npc_carroll", "mercy-kill references original NPC id")
    end)

    T.test("24-NPC combat tactics and constraints hot-path stays well under 2ms per tick", function()
        local now = 50000
        local zombies = {}
        for i = 1, 20 do
            zombies[i] = {
                zombieId = "z_" .. tostring(i),
                x = (i % 5) * 2.0,
                y = math.floor(i / 5) * 2.0,
                z = 0,
                distSq = ((i % 5) * 2.0) ^ 2 + (math.floor(i / 5) * 2.0) ^ 2,
                visible = true,
            }
        end
        local npcs = {}
        for i = 1, 24 do
            npcs[i] = {
                id = "npc_" .. tostring(i),
                x = (i % 6) * 1.8,
                y = math.floor(i / 6) * 1.8,
                z = 0,
                alive = true,
                tacticalClass = "colonist",
                presenceState = "live",
                personality = { bravery = (i % 10) * 0.1, aggression = 0.5, loyalty = 0.7, compassion = 0.6 },
                stamina = { current = 100, max = 130 },
                health = { current = 90, max = 100, state = "normal" },
                runtime = {},
            }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(ax, ay, bx, by)
                    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
                    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function() return false end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Perception = {
                GetZombieFrame = function() return { entries = zombies } end,
                GetVisibleZombieEntries = function() return zombies end,
                GetZombieCandidatesAt = function() return {} end,
                IsAssistTargetSuppressed = function() return false end,
            },
            SpatialIndex = { QueryNPCs = function() return npcs end },
            TraversalQuery = {
                CanOccupy = function() return true end,
                CanStep = function() return true end,
            },
            Stamina = {
                GetRatio = function() return 0.77 end,
                CanSpendAttack = function() return true end,
            },
            Sandbox = {
                NPCZombieDamageModelEnabled = function() return true end,
                NPCZombieDamageStaminaStartRatio = function() return 0.30 end,
            },
            BehaviorMoveIntent = {
                RequestMove = function() return true end,
                Hold = function() return true end,
                ReleaseLock = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Constraints.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")

        local sampleTarget = { kind = "zombie", zombieId = "z_1", x = 2.0, y = 0.0, z = 0, distSq = 4.0 }
        local t0 = os.clock()
        local ticks = 100
        for tick = 1, ticks do
            now = now + 50
            for i = 1, #npcs do
                local rec = npcs[i]
                PNC.CombatTactics.GetCombatStyleProfile(rec, now)
                PNC.CombatTactics.Internal.AssessThreat(rec, sampleTarget)
                PNC.CombatConstraints.Resolve(rec, sampleTarget, now)
                if tick % 4 == 0 then
                    PNC.CombatTactics.FindBestTacticalZombieTarget(rec, sampleTarget, 3, 10.0)
                    PNC.CombatTactics.Internal.BuildRetreatFromSource(rec, sampleTarget, 3.0, 2.0, 0.0, 0, nil)
                end
            end
        end
        local elapsedMs = (os.clock() - t0) * 1000
        local avgPerTickMs = elapsedMs / ticks
        T.truthy(avgPerTickMs < 2.0,
            "24-NPC combat tactics + constraints avg per tick stays under 2.0ms (actual="
                .. tostring(math.floor(avgPerTickMs * 1000) / 1000) .. "ms)")
    end)
end)

T.finish("combat.turned_ally_and_zombie_morale")
