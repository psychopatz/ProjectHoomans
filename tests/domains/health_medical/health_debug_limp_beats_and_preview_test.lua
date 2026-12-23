-- @allow-fault-injection: isolated unit seam stubs for Phases D1-D4 (unified wound cure telemetry & HP math, standing next-down vitality breakdown, bruise-only incap stability, injury + critical-HP limp, hostile/fleeing tone gates, repeatable turned-ally sightings & staggered bubbles, and Preview Hub CorpseTriggers + PC_WorldOutline integration)
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.health_debug_limp_beats_and_preview", function()
    T.test("D1 & D2 unified wound cure telemetry, HP math, standing vitality breakdown, and injury + critical-HP limp", function()
        local now = 10000
        local worldHour = 12.0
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
                LIMP_HEALTH_RATIO = 0.40,
                VITALITY_BASE = 100,
                VITALITY_STRENGTH_BONUS = 5,
                VITALITY_FITNESS_BONUS = 6,
                INCAPACITATED_HP = 1,
                INCAPACITATED_ENGINE_BUFFER = 1000,
                DEFAULT_ENGINE_BUFFER = 1000,
                RECENT_DAMAGE_SHOW_MS = 4000,
                DEBUG_COMBAT_HOLD_MS = 2500,
                REVIVE_PROTECTION_MS = 3000,
            },
            Skills = {
                GetLevel = function(r, id) return r.skills and r.skills[id] or 0 end,
            },
            NPCTraits = {
                HasTrait = function(r, id) return r.traits and r.traits[id] == true or false end,
            },
            Sandbox = { CanZombieTargetRecord = function() return true end },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_LiveState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Health/PNC_Health_Incapacitation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Mutation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Update.lua")

        local W = PNC.NPCWounds
        local rec = {
            id = "npc_debug_math",
            alive = true,
            skills = { Strength = 6, Fitness = 4 },
            traits = { pnc_hardy = true },
            health = { current = 100, max = 100, state = "normal" },
            runtime = {},
        }

        -- 1. Standing next-down vitality debug snapshot exposes Str/Fit/Trait/Shock breakdown.
        local vSnap = PNC.Health.BuildVitalityDebugSnapshot(rec, now)
        T.equal(vSnap.active, false, "standing NPC vitality snapshot active=false")
        T.equal(vSnap.strBonus, 30, "Strength 6 -> +30")
        T.equal(vSnap.fitBonus, 24, "Fitness 4 -> +24")
        T.equal(vSnap.traitMult, 1.25, "pnc_hardy -> x1.25")
        T.equal(vSnap.nextDownMax, 193, "(100+30+24)*1.25 = 192.5 -> 193 nextDownMax")

        -- 2. DescribeWoundHealing across bruise, capped bullet, and open bleeding laceration.
        W.Internal.AddWound(rec, W.Parts.ForeArm_L, "bruise", now, 6)
        local bruiseInfo = W.DescribeWoundHealing(rec.health.body.wounds.ForeArm_L, worldHour)
        T.equal(bruiseInfo.status, "healing", "bruise reports active healing status")
        T.equal(bruiseInfo.ratePerHour, 3.0, "bruise heals at 3.0 pts/h")
        T.equal(bruiseInfo.etaHours, 2.0, "6 pts / 3.0/h = 2.0h ETA")

        W.Internal.AddWound(rec, W.Parts.Torso_Upper, "bullet", now, 14)
        local bulletWound = rec.health.body.wounds.Torso_Upper
        bulletWound.bandaged = true
        bulletWound.damage = 7.0
        local bulletInfo = W.DescribeWoundHealing(bulletWound, worldHour)
        T.equal(bulletInfo.status, "capped", "lodged bullet at 50% reports capped status")
        T.equal(bulletInfo.reason, "extract_bullet", "reports extract_bullet blocker")

        W.Internal.AddWound(rec, W.Parts.UpperArm_R, "laceration", now, 8)
        local lacInfo = W.DescribeWoundHealing(rec.health.body.wounds.UpperArm_R, worldHour)
        T.equal(lacInfo.status, "paused", "open bleeding laceration reports paused")
        T.equal(lacInfo.reason, "open_bleeding", "reports open_bleeding pause reason")

        -- 3. DescribeBodyHealthMath aggregates wound healing, passive pause reason, and bleed rate.
        local mathInfo = W.DescribeBodyHealthMath(rec.health.body, "normal", true, false, worldHour)
        T.equal(mathInfo.woundHealPerHour, 3.0, "sums active healing wound rates")
        T.equal(mathInfo.passivePauseReason, "bleeding", "passive recovery paused while bleeding")
        T.truthy(mathInfo.bleedPerSec > 0, "reports live bleed/sec")

        -- 4. D2 Unified Limp: heavy leg bruise (>= 6) triggers limp even above 55% part HP;
        --    overall critical HP <= 45% also triggers limp even with uninjured legs.
        local limbNpc = {
            id = "npc_limp_leg",
            alive = true,
            health = { current = 90, max = 100, state = "normal" },
            runtime = {},
        }
        W.Ensure(limbNpc)
        T.equal(W.GetMobilityState(limbNpc), nil, "healthy NPC does not limp")
        W.Internal.AddWound(limbNpc, W.Parts.UpperLeg_L, "bruise", now, 6)
        local legMob = W.GetMobilityState(limbNpc)
        T.truthy(legMob ~= nil and legMob.mode == "limp",
            "heavy thigh bruise (>= 6 dmg) triggers unified limp mobility state")

        local critNpc = {
            id = "npc_limp_crit",
            alive = true,
            health = { current = 42, max = 100, state = "normal" },
            runtime = {},
        }
        W.Ensure(critNpc)
        local critMob = W.GetMobilityState(critNpc)
        T.truthy(critMob ~= nil and critMob.mode == "limp" and critMob.criticalOverall == true,
            "overall HP <= 45% triggers unified limp visual indicator even without leg wounds")
    end)

    T.test("D3 hostile/fleeing tone gates, repeatable turned-ally sightings, hesitation 60s reset, and unambiguous dialogue pools", function()
        local now = 50000
        local seenCalls = {}

        -- 1. ZombieObservation repeats turned-ally sighting after 45s cooldown (up to 3 times) with reencounter=true.
        local turnedZombie = {
            getModData = function()
                return {
                    PNC_ReanimatedFrom = "npc_emm",
                    PNC_ReanimatedName = "Emmanuel",
                    PNC_ReanimatedFactionId = "fac_camp",
                }
            end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        PNC = {
            Core = { Now = function() return now end },
            Const = { PRESENCE_LIVE = "live", ZOMBIE_TARGET_RADIUS = 12, COMBAT_HORDE_RADIUS = 5.5, COMBAT_HORDE_COUNT = 4 },
            Perception = {
                CountZombiesInFrame = function() return 1 end,
                GetVisibleZombieEntries = function()
                    return { { zombie = turnedZombie, visible = true, distSq = 9 } }
                end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    OnNPCReanimated = function(vic, _, at, opts)
                        seenCalls[#seenCalls + 1] = { id = vic.id, at = at, reencounter = opts and opts.reencounter == true }
                    end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_ZombieObservation.lua")
        local obs = { id = "npc_jav", alive = true, presenceState = "live", x = 8, y = 10, z = 0, factionID = "fac_camp", health = { state = "normal" }, runtime = {} }

        PNC.ZombieObservation.ObserveRecord(obs, now)
        T.equal(#seenCalls, 1, "first turned-ally sighting emits immediately")
        T.equal(seenCalls[1].reencounter, false, "first sighting is not marked reencounter")

        -- 10s later -> still inside 45s cooldown -> no repeat.
        obs.runtime.zombieObservation.expiresAt = 0
        PNC.ZombieObservation.ObserveRecord(obs, now + 10000)
        T.equal(#seenCalls, 1, "respects 45s reencounter cooldown")

        -- 46s later -> repeats with reencounter=true!
        obs.runtime.zombieObservation.expiresAt = 0
        PNC.ZombieObservation.ObserveRecord(obs, now + 46000)
        T.equal(#seenCalls, 2, "repeats turned-ally sighting on later reencounter after 45s")
        T.equal(seenCalls[2].reencounter, true, "second sighting tagged reencounter=true")

        -- 2. CombatConstraints hesitation resets after 60s disengagement TTL.
        PNC = { Core = { Now = function() return now end } }
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Constraints.lua")
        local cRec = { id = "npc_c", runtime = {} }
        local zTgt = { kind = "zombie", zombieId = "z_1" }
        PNC.CombatConstraints.ClearTargetConstraint(cRec, zTgt, true, now)
        T.equal(PNC.CombatConstraints.WasResolved(cRec, zTgt, now + 10000, 60000), true,
            "resolved hesitation blocks repeat inside 60s window")
        T.equal(PNC.CombatConstraints.WasResolved(cRec, zTgt, now + 61000, 60000), false,
            "resolved hesitation resets cleanly after 60s disengagement")

        -- 3. Verify conflict_and_reactions.lua defines fleeing_scared + reencounter + expanded unambiguous turned_hesitation lines.
        local pools = nil
        package.loaded["PsychopatzCore/ConvoEngine/Dialogue"] = {
            Define = function(def) pools = def.pools end,
        }
        T.load("ProjectHoomans", "common_shared", "PNC/Dialogue/Social/conflict_and_reactions.lua")
        T.truthy(pools["semantic.combat.assault.fleeing_scared"] ~= nil,
            "fleeing_scared pool exists for fleeing/scared hostiles")
        local squadHesitLines = 0
        for _, rule in ipairs(pools["semantic.corpse.turned_hesitation"] or {}) do
            if rule.id == "ph_hesit_squad" then
                squadHesitLines = #(rule.lines or {})
            end
        end
        T.truthy(squadHesitLines >= 6, "turned_hesitation squad pool has >= 6 unambiguous zombie-context variations")

        local hasReenc = false
        for _, rule in ipairs(pools["semantic.corpse.reanimated"] or {}) do
            if rule.when and rule.when.combatReactionRole == "reencounter" then
                hasReenc = true
                break
            end
        end
        T.equal(hasReenc, true, "semantic.corpse.reanimated includes reencounter role lines")
    end)

    T.test("D4 Preview Hub CorpseTriggers collects named corpses, infected corpses, live turned zeds, and fallen turned zeds + outlines via PC_WorldOutline", function()
        local now = 60000
        PsychopatzCore = {}
        local Outline = T.load("PsychopatzCore", "client", "PsychopatzCore/Preview/PC_WorldOutline.lua")
        package.loaded["PsychopatzCore/Preview/PC_WorldOutline"] = Outline

        local function makeEngineObj(x, y, md, cardId, isDeadFlag)
            local o = {
                highlighted = false,
                col = nil,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isDead = function() return isDeadFlag == true end,
                isOnFloor = function() return false end,
                isCrawling = function() return false end,
                getModData = function() return md end,
                setOutlineHighlight = function(self, _, en) self.highlighted = en == true end,
                setOutlineHighlightCol = function(self, _, r, g, b, a) self.col = { r = r, g = g, b = b, a = a } end,
            }
            if cardId then
                local card = {
                    getModData = function()
                        return { PNC_IDCard = true, PNC_IDCardNPCId = cardId, PNC_IDCardNPCName = "Card Fallback Guy" }
                    end,
                }
                o.getInventory = function()
                    return {
                        getItems = function()
                            return { size = function() return 1 end, get = function(_, idx) return idx == 0 and card or nil end }
                        end,
                    }
                end
            end
            return o
        end

        local infectedCorpse = makeEngineObj(10, 10, { PNC_DeathMarkerID = "npc_inf", PNC_DeathName = "Infected Joe", PNC_Infected = true, PNC_CorpseToken = "tok_i" }, nil, true)
        local fallenTurned = makeEngineObj(11, 10, { PNC_ReanimatedFrom = "npc_fall", PNC_ReanimatedName = "Fallen Emm", PNC_ReanimatedPutDown = true }, nil, true)
        -- Real Build 42 IsoDeadBody uses getContainer() (no getInventory()):
        -- verify a corpse whose ModData was stripped is still discovered via PNC_IDCard + dogtag in getContainer().
        local containerOnlyCorpse = {
            highlighted = false,
            col = nil,
            getX = function() return 13 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            isDead = function() return true end,
            getModData = function() return {} end,
            setOutlineHighlight = function(self, _, en) self.highlighted = en == true end,
            setOutlineHighlightCol = function(self, _, r, g, b, a) self.col = { r = r, g = g, b = b, a = a } end,
            getContainer = function()
                local card = {
                    getModData = function()
                        return {
                            PNC_IDCard = true,
                            PNC_IDCardNPCId = "npc_container_card",
                            PNC_IDCardNPCName = "Container Card Corpse",
                            PNC_IDCardFactionId = "fac_camp",
                            PNC_IDCardOwnerOnlineID = 1,
                        }
                    end,
                }
                return {
                    getItems = function()
                        return { size = function() return 1 end, get = function(_, idx) return idx == 0 and card or nil end }
                    end,
                }
            end,
        }
        local liveTurned = makeEngineObj(12, 10, {}, "npc_live_card", false)

        local cell = {
            getGridSquare = function(_, x, y, z)
                local list = {}
                if x == 10 and y == 10 and z == 0 then list = { infectedCorpse }
                elseif x == 11 and y == 10 and z == 0 then list = { fallenTurned }
                elseif x == 13 and y == 10 and z == 0 then list = { containerOnlyCorpse } end
                return {
                    getDeadBodys = function()
                        return { size = function() return #list end, get = function(_, i) return list[i + 1] end }
                    end,
                }
            end,
            getZombieList = function()
                return { size = function() return 1 end, get = function(_, i) return i == 0 and liveTurned or nil end }
            end,
        }

        local witness = { id = "npc_wally", name = "Wally", alive = true, x = 10, y = 12, z = 0, factionID = "fac_camp", ownerOnlineID = 1, health = { state = "normal" }, runtime = {} }
        PNC = {
            Core = { Now = function() return now end },
            SpatialIndex = { QueryNPCs = function() return { witness } end },
            Perception = { CanSeeWorldObject = function() return true end },
            Registry = {
                GetDeathMarker = function(id)
                    return id == "npc_inf" and { id = "npc_inf", name = "Infected Joe", infected = true } or nil
                end,
                GetDeathMarkerRuntime = function(id)
                    return id == "npc_inf" and { reanimateAt = now + 2500 } or nil
                end,
            },
        }
        local CT = T.load("ProjectHoomans", "client", "PNC/UI/PerceptionDebug/PNC_PerceptionDebug_CorpseTriggers.lua")

        local triggers = CT.Collect(cell, 10, 10, 0, 12)
        T.equal(#triggers, 4, "collects infected corpse, fallen reanimated corpse, getContainer()-only ID-card corpse, and live reanimated zed")

        local byKind = {}
        local foundContainerCard = nil
        for i = 1, #triggers do
            byKind[triggers[i].facts.corpseTriggerKind] = triggers[i]
            if triggers[i].facts.victimId == "npc_container_card" then
                foundContainerCard = triggers[i]
            end
        end
        T.truthy(byKind.corpse_infected ~= nil and byKind.corpse_infected.facts.witnessCount == 1,
            "infected corpse reports live witness count and countdown")
        T.truthy(byKind.reanimated_fallen ~= nil and byKind.reanimated_fallen.facts.victimName == "Fallen Emm",
            "fallen reanimated zombie corpse is tracked and named")
        T.truthy(byKind.reanimated_live ~= nil and byKind.reanimated_live.facts.identitySource == "PNC_IDCard",
            "live reanimated zombie discovered via PNC_IDCard fallback")
        T.truthy(foundContainerCard ~= nil
            and foundContainerCard.facts.identitySource == "PNC_IDCard"
            and foundContainerCard.facts.factionID == "fac_camp",
            "IsoDeadBody with getContainer() (no getInventory) is discovered via PNC_IDCard with faction preserved")

        -- SyncOutlines uses shared PC_WorldOutline with preview_hub owner.
        local outlined = CT.SyncOutlines(triggers, { showCorpseTriggers = true }, true)
        T.equal(outlined, 4, "outlines all 4 triggers through shared PC_WorldOutline")
        T.equal(containerOnlyCorpse.highlighted, true, "getContainer()-only corpse receives native IsoObject outline")
        T.equal(liveTurned.highlighted, true, "live turned zombie receives native IsoObject outline")
        T.equal(Outline.ActiveOwner(0, liveTurned), "preview_hub", "tracked under preview_hub lease")

        CT.ClearOutlines()
        T.equal(liveTurned.highlighted, false, "ClearOutlines cleanly releases native outline")
        T.equal(infectedCorpse.highlighted, false, "ClearOutlines clears corpse outline")
        T.equal(containerOnlyCorpse.highlighted, false, "ClearOutlines clears container-only corpse outline")
    end)

    T.test("D4 unified reanimated-zombie death pipeline: player kills & NPC kills share Lifecycle.OnReanimatedZombieKilled (PNC_IDCard fallback + explored container + mercy-kill beat)", function()
        local now = 70000
        local mercyBeats = {}
        local exploredMarked = false
        local squadWitness = {
            id = "npc_wally",
            name = "Wally",
            alive = true,
            x = 12, y = 10, z = 0,
            factionID = "fac_camp",
            ownerOnlineID = 1,
            health = { state = "normal" },
        }
        PNC = {
            Core = { Now = function() return now end, IsAuthority = function() return true end },
            Const = {},
            SpatialIndex = { QueryNPCs = function() return { squadWitness } end },
            ConvoEngine = {
                DialogueBeats = {
                    OnTurnedAllyPutDown = function(speaker, victim)
                        mercyBeats[#mercyBeats + 1] = { speaker = speaker.id, victim = victim.id, name = victim.name }
                    end,
                },
            },
            BodyLifecycle = { Internal = {} },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseItems_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Reanimation.lua")

        -- Turned zombie whose ModData was cleared on chunk reload, carrying only PNC_IDCard with factionID.
        local zModData = {}
        local card = {
            getModData = function()
                return {
                    PNC_IDCard = true,
                    PNC_IDCardNPCId = "npc_brad",
                    PNC_IDCardNPCName = "Brad Helton",
                    PNC_IDCardFactionId = "fac_camp",
                    PNC_IDCardOwnerOnlineID = 1,
                }
            end,
        }
        local turnedBrad = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getModData = function() return zModData end,
            getInventory = function()
                return {
                    setExplored = function() exploredMarked = true end,
                    getItems = function()
                        return { size = function() return 1 end, get = function(_, i) return i == 0 and card or nil end }
                    end,
                }
            end,
        }
        local player = { getUsername = function() return "Tester" end }

        local ok, reason = PNC.BodyLifecycle.OnReanimatedZombieKilled(turnedBrad, player, { killerKind = "player", now = now })
        T.equal(ok, true, "player kill routes cleanly through Lifecycle.OnReanimatedZombieKilled")
        T.equal(reason, "reanimated_put_down", "reports reanimated_put_down")
        T.equal(zModData.PNC_ReanimatedFrom, "npc_brad", "recovers & stamps PNC_ReanimatedFrom onto corpse ModData")
        T.equal(zModData.PNC_ReanimatedPutDown, true, "stamps PNC_ReanimatedPutDown for fallen-corpse detection")
        T.equal(zModData.PNC_ReanimatedPutDownBy, "player:Tester", "records player killer provenance")
        T.equal(exploredMarked, true, "keeps re-killed turned zombie container explored (no vanilla loot injection)")
        T.equal(#mercyBeats, 1, "nearby squadmate reacts to player putting down their turned comrade")
        T.equal(mercyBeats[1].speaker, "npc_wally", "selected same-faction witness Wally")
        T.equal(mercyBeats[1].victim, "npc_brad", "mercy-kill beat references Brad Helton")

        -- Second call on same zombie is idempotent (no duplicate beat).
        local ok2, reason2 = PNC.BodyLifecycle.OnReanimatedZombieKilled(turnedBrad, player, { killerKind = "player", now = now })
        T.equal(ok2, true, "idempotent repeat succeeds")
        T.equal(reason2, "already_handled", "prevents duplicate put-down beat")
        T.equal(#mercyBeats, 1, "does not fire duplicate mercy-kill beat")
    end)
end)

T.finish("health_medical.health_debug_limp_beats_and_preview")
