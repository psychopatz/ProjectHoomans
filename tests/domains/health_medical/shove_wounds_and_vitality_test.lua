-- @allow-fault-injection: isolated unit seam stubs for Phases H1-H4 (standing shove vs ground stomp, unified wound healing for all wound types + foreign-object extraction cap + passive body recovery, invisible downed vitality pool scaling/shock/debug, phase-aware distress speech, and 3-zombie eating animation + hit interrupt + IsoDeadBody handoff)
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.shove_wounds_and_vitality", function()
    T.test("H1 standing shove vs ground stomp: standing shove deals 0 lethal HP, ground stomp caps at 6..12 HP", function()
        local now = 10000
        local combatDamageCalls = {}
        local assaultCalls = {}

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
            },
            Const = {
                TACTICAL_CLASS_COLONIST = "colonist",
                TACTICAL_CLASS_HOSTILE = "hostile",
                PLAYER_HIT_DAMAGE_SCALE = 10,
                PLAYER_HIT_DAMAGE_MAX = 50,
                DEFAULT_ENGINE_BUFFER = 1000,
                INCAPACITATED_ENGINE_BUFFER = 1000,
            },
            CombatResolution = {
                ApplyTargetDamage = function(_, _, target, opts)
                    combatDamageCalls[#combatDamageCalls + 1] = { target = target, opts = opts }
                    return true, "hit_npc"
                end,
            },
            ConvoEngine = {
                PlayerAssaultReactions = {
                    OnFriendlyPushOrStrike = function(_, _, spec)
                        assaultCalls[#assaultCalls + 1] = { kind = "friendly", spec = spec }
                    end,
                    OnHostileAttackedByPlayer = function(_, _, spec)
                        assaultCalls[#assaultCalls + 1] = { kind = "hostile", spec = spec }
                    end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PlayerDamage/PNC_PlayerDamage_Runtime.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PlayerDamage/PNC_PlayerDamage_Policy.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PlayerDamage/PNC_PlayerDamage_Application.lua")

        local crowbar = {
            getMaxDamage = function() return 2.5 end,
            getFullType = function() return "Base.Crowbar" end,
        }
        local player = {
            getOnlineID = function() return 1 end,
            getUsername = function() return "Tester" end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getPerkLevel = function() return 8 end,
        }
        _G.Perks = { Strength = "Strength" }
        local standingHostile = {
            id = "npc_raider_shove",
            alive = true,
            tacticalClass = "hostile",
            health = { current = 100, max = 100, state = "normal" },
            runtime = {},
        }
        local standingBody = {
            isOnFloor = function() return false end,
            isProne = function() return false end,
            isCrawling = function() return false end,
            getModData = function() return {} end,
            setHealth = function() end,
        }

        -- Standing shove with heavy crowbar equipped must deal 0 HP damage (knockback + reaction only).
        local ok, reason = PNC.PlayerDamage.Apply(
            standingHostile, standingBody, player, crowbar, 2.0, "player_weapon_event", { isShove = true }
        )
        T.equal(ok, true, "standing shove returns handled")
        T.equal(reason, "shoved", "standing shove resolves as non-lethal shoved")
        T.equal(#combatDamageCalls, 0, "standing shove does NOT inflict weapon-scaled HP damage")
        T.equal(#assaultCalls, 1, "standing shove still triggers assault social reaction")

        -- Ground stomp against an already-downed NPC caps damage cleanly to 6..12 HP (not 50 HP).
        local downedBody = {
            isOnFloor = function() return true end,
            isProne = function() return true end,
            isCrawling = function() return false end,
            getModData = function() return {} end,
            setHealth = function() end,
        }
        local okStomp = PNC.PlayerDamage.Apply(
            standingHostile, downedBody, player, crowbar, 2.5, "player_weapon_event", { isShove = true }
        )
        T.equal(okStomp, true, "ground stomp applies damage to downed NPC")
        T.equal(#combatDamageCalls, 1, "ground stomp routes through CombatResolution")
        local stompDmg = combatDamageCalls[1].opts.damage
        T.truthy(stompDmg >= 6 and stompDmg <= 12,
            "ground stomp damage is capped to 6..12 HP instead of 10x crowbar maxDamage")
        T.equal(combatDamageCalls[1].opts.woundType, "bruise", "ground stomp inflicts bruise")
    end)

    T.test("H1 unified wound healing: bruise self-heals non-infecting, stitched/cauterized/clean scratch heal, bullet/glass cap at 50% until extracted, passive recovery restores part HP", function()
        local now = 20000
        local worldHour = 10.0
        _G.getGameTime = function()
            return { getWorldAgeHours = function() return worldHour end }
        end
        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Const = {
                DEFAULT_HP_MAX = 100,
                BANDAGE_HEAL_PER_WORLD_HOUR = 1.5,
                BANDAGE_DIRTY_AFTER_WORLD_HOURS = 8,
                WOUND_BLEED_UPDATE_MS = 1000,
                WOUND_DIRTY_FLUSH_MS = 5000,
            },
            Health = {
                Ensure = function(r)
                    r.health = r.health or { current = 100, max = 100, state = "normal", body = {} }
                    return r.health
                end,
                ApplyDamage = function() return true, "applied" end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Mutation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Treatment.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Update.lua")

        local rec = {
            id = "npc_heal_test",
            alive = true,
            health = { current = 100, max = 100, state = "normal" },
            runtime = {},
        }
        local W = PNC.NPCWounds

        -- 1. Bruise: closed self-healing, cannot get ordinary infection, heals cleanly to removal.
        W.Internal.AddWound(rec, W.Parts.UpperArm_L, "bruise", now, 6)
        local bruise = rec.health.body.wounds.UpperArm_L
        bruise.woundInfectionLevel = 2.0
        bruise.infectedWound = true
        -- Prime clocks at hour 10.0, then advance 3.0 world hours -> bruise heals (3.0/hr * 3h = 9 >= 6) and infection clears.
        W.Update(rec, nil, now)
        worldHour = 13.0
        W.Update(rec, nil, now + 1000)
        T.equal(rec.health.body.wounds.UpperArm_L, nil,
            "bruise self-heals cleanly without bandage and is removed when damage reaches 0")

        -- 2. Bullet wound: bandaged healing caps at 50% while bullet is lodged, then heals fully after RemoveBullet.
        W.Internal.AddWound(rec, W.Parts.Torso_Upper, "bullet", now, 14)
        W.Bandage(rec, "Torso_Upper", now, { bandageType = "Base.Bandage", virtualDressing = true })
        worldHour = 13.0
        W.Update(rec, nil, now + 2000)
        worldHour = 30.0
        W.Update(rec, nil, now + 3000)
        local bw = rec.health.body.wounds.Torso_Upper
        T.truthy(bw ~= nil and bw.haveBullet == true and bw.damage >= 6.9 and bw.damage <= 7.1,
            "bandaged bullet wound caps healing at 50% while bullet remains lodged")
        local okRem = W.RemoveBullet(rec, "Torso_Upper")
        T.equal(okRem, true, "RemoveBullet succeeds")
        worldHour = 45.0
        W.Update(rec, nil, now + 4000)
        T.equal(rec.health.body.wounds.Torso_Upper, nil,
            "after RemoveBullet, wound heals cleanly to full removal")

        -- 3. Stitched deep wound without bandage heals cleanly over time instead of being permanent.
        W.Internal.AddWound(rec, W.Parts.ForeArm_R, "deep_wound", now, 8)
        W.Stitch(rec, "ForeArm_R", now)
        W.Update(rec, nil, now + 5000)
        worldHour = 55.0
        W.Update(rec, nil, now + 6000)
        T.equal(rec.health.body.wounds.ForeArm_R, nil,
            "stitched deep wound heals cleanly without requiring a second bandage")

        -- 4. Passive whole-body recovery regenerates residual non-bleeding part HP deficits back to 100%.
        rec.health.body.parts.LowerLeg_L.current = 60
        W.SyncOverallHealth(rec)
        W.Update(rec, nil, now + 7000)
        worldHour = 75.0
        W.Update(rec, nil, now + 8000)
        T.truthy(rec.health.body.parts.LowerLeg_L.current > 80,
            "passive whole-body recovery heals residual limb HP deficit when non-bleeding")
    end)

    T.test("H2 & H3 invisible downed vitality pool: skill/trait/shock scaling, torso+bleed+incubating-Knox incap entry, phase distress transitions, and debug snapshot", function()
        local now = 30000
        local distressEvents = {}
        local activeEaters = 0

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
            },
            Const = {},
            Skills = {
                GetLevel = function(rec, id) return rec.skills and rec.skills[id] or 0 end,
            },
            NPCTraits = {
                HasTrait = function(rec, id) return rec.traits and rec.traits[id] == true or false end,
            },
            ZombieAggro = {
                CountActiveEaters = function() return activeEaters end,
            },
            SocialEventHooks = {
                OnIncapacitated = function(r, reason)
                    distressEvents[#distressEvents + 1] = { kind = "call", id = r.id, reason = reason }
                end,
                OnIncapacitatedStatusChanged = function(r, reason)
                    distressEvents[#distressEvents + 1] = { kind = "update", id = r.id, reason = reason }
                end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants/HealthThreats.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_LiveState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Incapacitation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Damage.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Update.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Activities/PNC_ActivityStatus.lua")

        PNC.Health.Kill = function(rec, _, reason)
            rec.alive = false
            rec.health.state = "dead"
            rec.deathReason = reason
            return true
        end

        -- 1. Tough/Hardy veteran has significantly higher vitalityMax than a Delicate civilian.
        local hardyVet = {
            id = "npc_hardy",
            alive = true,
            skills = { Strength = 8, Fitness = 8 },
            traits = { pnc_hardy = true, pnc_veteran = true },
            runtime = {},
        }
        local delicateCiv = {
            id = "npc_delicate",
            alive = true,
            skills = { Strength = 1, Fitness = 1 },
            traits = { pnc_delicate = true },
            runtime = {},
        }
        local vHardy = PNC.Health.ComputeVitalityMax(hardyVet, 1)
        local vDelicate = PNC.Health.ComputeVitalityMax(delicateCiv, 1)
        T.truthy(vHardy > vDelicate * 2,
            "hardy high-Strength/Fitness veteran has >2x downed vitality of a delicate civilian")
        T.equal(PNC.Health.ComputeVitalityMax(hardyVet, 2), math.floor(vHardy * 0.60 + 0.5),
            "2nd down applies 60% repeated-down shock multiplier")
        T.equal(PNC.Health.ComputeVitalityMax(hardyVet, 3), math.floor(vHardy * 0.30 + 0.5),
            "3rd+ down applies 30% repeated-down shock multiplier")

        -- 2. Torso_Upper failure enters incapacitated instead of instant death; Head failure kills instantly.
        PNC.NPCWounds = {
            ApplyBodyDamage = function(r, amt) r.health.current = math.max(0, r.health.current - amt) end,
            GetVitalPartFailure = function(_, partId)
                if partId == "Torso_Upper" or partId == "Head" then
                    return { id = partId, current = 0, max = 100 }
                end
                return nil
            end,
            HasActiveInfection = function(r) return r._infected == true end,
            TriggerInfectionDeath = function(r) PNC.Health.Kill(r, nil, "zombie_infection") end,
            SetOverallHealth = function(r, v) r.health.current = v end,
        }
        hardyVet.health = { current = 40, max = 100, state = "normal", body = { bleedingRate = 0.08, openWoundCount = 1, wounds = {} } }
        local okTorso, outTorso = PNC.Health.ApplyDamage(hardyVet, nil, { amount = 18, partId = "Torso_Upper", type = "combat_laceration" })
        T.equal(okTorso, true, "torso failure applies")
        T.equal(outTorso, "incapacitated", "torso 0 HP drops NPC into incapacitated instead of instant death")
        T.equal(hardyVet.health.state, "incapacitated", "NPC state is incapacitated")
        T.equal(hardyVet.health.vitalityMax, vHardy, "initializes vitalityMax from skill/trait formula")
        T.equal(PNC.ActivityStatus.Build(hardyVet).fallback, "Downed", "fresh downed nameplate shows Downed")

        -- 3. Phase transitions: fresh -> fading -> critical -> mauled -> debug snapshot matches.
        PNC.Health.DebugSetVitality(hardyVet, vHardy * 0.45, nil)
        T.equal(hardyVet.health.vitalityPhase, "fading", "45% vitality enters fading phase")
        T.equal(PNC.ActivityStatus.Build(hardyVet).fallback, "Bleeding Out", "fading nameplate shows Bleeding Out")

        PNC.Health.DebugSetVitality(hardyVet, vHardy * 0.15, nil)
        T.equal(hardyVet.health.vitalityPhase, "critical", "15% vitality enters critical phase")
        T.equal(PNC.ActivityStatus.Build(hardyVet).fallback, "Dying", "critical nameplate shows Dying")

        activeEaters = 2
        local snap = PNC.Health.BuildVitalityDebugSnapshot(hardyVet, now)
        T.equal(snap.phase, "mauled", "active zombie eaters override phase to mauled")
        T.equal(snap.eaterCount, 2, "debug snapshot exposes live eaterCount")
        T.equal(PNC.ActivityStatus.Build(hardyVet).fallback, "Being Mauled!", "mauled nameplate shows Being Mauled!")

        -- 4. Bandaged + no eaters + > 25% vitality stabilizes cleanly (0 drain).
        activeEaters = 0
        hardyVet.health.body.bleedingRate = 0
        hardyVet.health.body.openWoundCount = 0
        PNC.Health.DebugSetVitality(hardyVet, vHardy * 0.50, nil)
        T.equal(PNC.Health.ResolveVitalityPhase(hardyVet, now), "stabilized", "bandaged downed NPC enters stabilized phase")
        T.equal(PNC.ActivityStatus.Build(hardyVet).fallback, "Stabilized", "stabilized nameplate shows Stabilized")

        -- 5. Direct Head failure remains an instant kill.
        delicateCiv.health = { current = 40, max = 100, state = "normal", body = { wounds = {} } }
        local _, outHead = PNC.Health.ApplyDamage(delicateCiv, nil, { amount = 20, partId = "Head", type = "combat_bullet" })
        T.equal(outHead, "killed", "Head 0 HP remains an instant kill")
        T.equal(delicateCiv.alive, false, "delicateCiv killed by Head vital failure")

        -- 6. Incubating Knox infection (progress 0.25) enters incapacitated on trauma depletion with 1.45x drain.
        local knoxNpc = {
            id = "npc_knox_down",
            alive = true,
            _infected = true,
            health = {
                current = 10, max = 100, state = "normal",
                body = {
                    bleedingRate = 0.05, openWoundCount = 1, wounds = {},
                    infection = { active = true, progress = 0.25, pendingFatal = false },
                },
            },
            runtime = {},
        }
        local _, knoxOut = PNC.Health.ApplyDamage(knoxNpc, nil, { amount = 15, type = "zombie_bite" })
        T.equal(knoxOut, "incapacitated", "early incubating Knox NPC enters incapacitated instead of instant death")
        local startV = knoxNpc.health.vitality
        PNC.Health.UpdateIncapacitatedVitality(knoxNpc, nil, knoxNpc.health, now + 2000)
        T.truthy(knoxNpc.health.vitality < startV and knoxNpc.health.lastVitalityDrainPerSec > 4.0,
            "infected downed NPC drains vitality at 1.45x accelerated rate if unhelped")
    end)

    T.test("H4 zombie eating on downed NPC: 3-eater cap, blood splats, hit interrupt, and seamless IsoDeadBody handoff", function()
        local now = 40000
        local splats = 0
        local dispatches = {}
        local handedCorpses = {}
        local zCounter = 0

        local function makeWildZombie(id)
            local z = {
                _id = id,
                _action = "bumped",
                _bump = "",
                isDead = function() return false end,
                getX = function() return 10 end,
                getY = function() return 10 end,
                getZ = function() return 0 end,
                getActionStateName = function(self) return self._action end,
                getBumpType = function(self) return self._bump end,
                setBumpType = function(self, v) self._bump = v end,
                setBumpedChr = function() end,
                setNoTeeth = function() end,
                isNoTeeth = function() return false end,
                faceThisObject = function() end,
                setVariable = function() end,
                setBumpDone = function() end,
                playSound = function() end,
                setEatBodyTarget = function(self, corpse)
                    handedCorpses[self._id] = corpse
                end,
            }
            return z
        end

        local npcBody = {
            isDead = function() return false end,
            isOnFloor = function() return true end,
            getX = function() return 10.2 end,
            getY = function() return 10.0 end,
            getZ = function() return 0 end,
            setZombiesDontAttack = function() end,
            getCurrentSquare = function()
                return {
                    getChunk = function()
                        return {
                            addBloodSplat = function() splats = splats + 1 end,
                        }
                    end,
                }
            end,
        }
        local downedRec = {
            id = "npc_downed_eat",
            alive = true,
            presenceState = "live",
            health = { state = "incapacitated", vitality = 100, vitalityMax = 100, vitalityPhase = "fresh" },
            runtime = {},
        }

        PNC = {
            Core = {
                Now = function() return now end,
                Distance = function() return 0.3 end,
                LogRecordDebug = function() end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                VITALITY_MAX_EATERS = 3,
                ZOMBIE_BITE_DISTANCE = 0.8,
                BITE_RELEASE_TIMEOUT_MS = 650,
            },
            Registry = { Get = function(id) return id == downedRec.id and downedRec or nil end },
            Sandbox = { CanZombieTargetRecord = function() return true end },
            Health = { ResolveVitalityPhase = function() return "mauled" end },
            CombatZombieReaction = {
                IsDamageReactionStateName = function(s) return s == "staggerback" end,
            },
            ZombieAggro = {
                State = { bites = {} },
                Internal = {
                    ensureZombieID = function(z) return z._id end,
                    canZombieAttack = function() return true end,
                },
                BiteInternal = {
                    ShouldPreventZombieAttack = function() return false end,
                    RememberAttackLane = function() end,
                    ActionState = function(z) return z._action end,
                    GetBiteEntry = function(id) return PNC.ZombieAggro.State.bites[id] end,
                    SetBiteDiagnostic = function() end,
                    SignalBumpFinish = function() end,
                    HasLocalClientPresentation = function() return true end,
                    DispatchBitePhase = function(_, _, _, phase, bump)
                        dispatches[#dispatches + 1] = { phase = phase, bump = bump }
                        return true
                    end,
                },
                HasBiteLane = function() return true, "clear" end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Start.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Release.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Update.lua")

        local z1, z2, z3, z4 = makeWildZombie("z1"), makeWildZombie("z2"), makeWildZombie("z3"), makeWildZombie("z4")
        z1._action, z2._action, z3._action, z4._action = "idle", "idle", "idle", "idle"

        T.equal(PNC.ZombieAggro.TryStartBite(z1, npcBody, downedRec), true, "1st eater latches on")
        T.equal(PNC.ZombieAggro.TryStartBite(z2, npcBody, downedRec), true, "2nd eater latches on")
        T.equal(PNC.ZombieAggro.TryStartBite(z3, npcBody, downedRec), true, "3rd eater latches on")
        T.equal(PNC.ZombieAggro.TryStartBite(z4, npcBody, downedRec), false, "4th eater rejected by 3-eater cap")
        T.equal(PNC.ZombieAggro.CountActiveEaters(downedRec.id), 3, "tracks 3 active eaters")

        -- Periodic eating tick produces blood splats without triggering 3.5s bite hard timeout.
        now = now + 4500
        PNC.ZombieAggro.UpdateBiteState(z1, now)
        T.truthy(splats >= 1, "eating downed NPC emits periodic native blood splat")
        T.equal(PNC.ZombieAggro.CountActiveEaters(downedRec.id), 3, "eating does not prematurely expire at 3.5s bite timeout")

        -- Hitting/staggering z3 immediately interrupts its eating lease.
        z3._action = "staggerback"
        PNC.ZombieAggro.UpdateBiteState(z3, now + 100)
        T.equal(PNC.ZombieAggro.CountActiveEaters(downedRec.id), 2, "staggered feeder immediately releases eating lease")

        -- When downed NPC dies and IsoDeadBody spawns, remaining 2 feeders hand off cleanly to vanilla setEatBodyTarget.
        local fakeCorpse = { kind = "IsoDeadBody" }
        local handed = PNC.ZombieAggro.HandoffEatersToCorpse(downedRec, fakeCorpse)
        T.equal(handed, 2, "hands off remaining 2 feeders to newly spawned IsoDeadBody")
        T.equal(handedCorpses.z1, fakeCorpse, "z1 handed to vanilla setEatBodyTarget")
        T.equal(handedCorpses.z2, fakeCorpse, "z2 handed to vanilla setEatBodyTarget")
        T.equal(PNC.ZombieAggro.CountActiveEaters(downedRec.id), 0, "all downed eating leases cleared after handoff")
    end)
end)

T.finish("health_medical.shove_wounds_and_vitality")
