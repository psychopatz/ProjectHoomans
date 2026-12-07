-- Consolidated ProjectHoomans domain test suite: combat_zombies/combat_zombies_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat_zombies.combat_zombies_alpha", function()
    T.test("abstract_combat_scorer", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_AbstractCombatProfile.lua")

        local function assertTrue(cond, label)
            if not cond then error((label or "assertTrue") .. " failed") end
        end

        local Profile = PNC.AbstractCombatProfile
        assertTrue(type(Profile.ScoreActor) == "function", "ScoreActor exists")
        assertTrue(type(Profile.BuildForParticipants) == "function", "BuildForParticipants exists")

        local armedColonist = {
            id = "col_armed_1",
            alive = true,
            affiliation = { role = "guard" },
            health = { current = 100, max = 100 },
            equipment = {
                primaryFullType = "Base.AssaultRifle",
                primaryCondition = 10,
                primaryConditionMax = 10,
                ammoCount = 60,
                wornItems = { "Base.Vest_BulletArmy", "Base.Hat_Army", "Base.Jacket_ArmyCamoGreen" },
            },
            skills = { Aiming = 7, Reloading = 5, Doctor = 3, Fitness = 6 },
            inventory = {
                { fullType = "Base.Bandage", count = 3 },
            },
        }

        local wornOutColonist = {
            id = "col_worn_1",
            alive = true,
            affiliation = { role = "guard" },
            health = { current = 100, max = 100 },
            equipment = {
                primaryFullType = "Base.AssaultRifle",
                primaryCondition = 1,
                primaryConditionMax = 10,
                ammoCount = 60,
            },
            skills = { Aiming = 7, Reloading = 5 },
        }

        local civilian = {
            id = "civ_1",
            alive = true,
            affiliation = { role = "civilian" },
            health = { current = 50, max = 100 },
            equipment = {},
        }

        local sArmed = Profile.ScoreActor(armedColonist, { applyPersonalAmmo = true })
        local sWorn = Profile.ScoreActor(wornOutColonist, { applyPersonalAmmo = true })
        local sCiv = Profile.ScoreActor(civilian, { applyPersonalAmmo = true })

        assertTrue(sArmed ~= nil and sWorn ~= nil and sCiv ~= nil, "all actors scored")
        assertTrue(sArmed.armorRating > 0.7, "bulletproof vest + helmet + army jacket gives strong armorRating")
        assertTrue(sArmed.defense > sWorn.defense, "armored colonist has higher defense than unarmored")
        assertTrue(sArmed.ranged > sWorn.ranged, "full-condition rifle outscores degraded rifle")
        assertTrue(sArmed.ranged > sCiv.ranged and sArmed.defense > sCiv.defense, "armed guard outscores injured civilian")
        assertTrue(sArmed.medical > 0, "doctor skill + bandages contribute to medical score")

        -- Test BuildForParticipants on a 2-colonist squad (no AbstractGroup required).
        local squadProfile = Profile.BuildForParticipants({ armedColonist, civilian }, { ammo = 20 })
        assertTrue(squadProfile.memberCount == 2, "squad memberCount == 2")
        assertTrue(squadProfile.ammoState == 80, "pool ammo (20) + personal ammo (60) == 80")
        assertTrue(squadProfile.rangedPower > 0, "squad rangedPower > 0")
        assertTrue(squadProfile.overallPower > 0, "squad overallPower > 0")

        -- Test unpromoted PsychopatzCore actor resolution.
        local prevActors = PsychopatzCore and PsychopatzCore.Actors
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = {
            DefaultRegistry = {
                Get = function(_, id)
                    if id == "core_unpromoted_1" then
                        return {
                            actorId = "core_unpromoted_1",
                            status = "active",
                            role = "raider",
                            equipment = { primaryFullType = "Base.Shotgun", ammoCount = 30 },
                            outfit = "BulletproofVest",
                        }
                    end
                    return nil
                end,
            },
        }

        local coreScore = Profile.ScoreActor("core_unpromoted_1", { applyPersonalAmmo = true })
        assertTrue(coreScore ~= nil and coreScore.source == "core_actor", "unpromoted Core actor resolved")
        assertTrue(coreScore.weaponClass == "shotgun", "unpromoted Core actor shotgun detected")
        assertTrue(coreScore.armorRating > 0, "unpromoted Core actor outfit armor detected")

        PsychopatzCore.Actors = prevActors
        print("PASS: pnc_abstract_combat_scorer_smoke")
    end)

    T.test("actual_zombie_target_contract", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local now = 1000

        local function body(id, managed)
            return {
                id = id,
                managed = managed == true,
                getX = function() return 2 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                getModData = function()
                    return { PNC_ZombieID = id }
                end,
                isZombie = function() return true end,
                isDead = function() return false end,
                isAlive = function() return true end,
                getTarget = function() return nil end,
            }
        end

        local actualZombie = body("real-zed", false)
        local managedNPCBody = body("managed-npc", true)
        local registryManagedBody = body("registry-managed-npc", false)

        PNC = {
            Const = {
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                ZOMBIE_TARGET_RADIUS = 12,
                ROAM_TARGET_RADIUS = 12,
                TARGET_RECENT_ATTACKER_MS = 5000,
                ZOMBIE_ATTACKER_OBSERVATION_MS = 1500,
                PERCEPTION_CANDIDATE_CACHE_MS = 100,
                PERCEPTION_CANDIDATE_CACHE_MAX = 8,
                PERCEPTION_FRAME_MS = 200,
                PERCEPTION_FRAME_MOVE_TOLERANCE = 0.5,
                PERCEPTION_LOS_MAX_CANDIDATES = 6,
                COMBAT_TARGET_CROWD_RADIUS = 2.2,
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
            },
            Types = {},
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
                    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function(bodyValue)
                    return bodyValue and bodyValue.managed == true or false
                end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    return { actualZombie, managedNPCBody, registryManagedBody }
                end,
                FindZombieByID = function(id)
                    if id == actualZombie.id then return actualZombie end
                    if id == managedNPCBody.id then return managedNPCBody end
                    if id == registryManagedBody.id then return registryManagedBody end
                    return nil
                end,
            },
            Registry = {
                FindRecordByZombie = function(bodyValue)
                    if bodyValue == managedNPCBody
                        or bodyValue == registryManagedBody
                    then
                        return { id = "managed-npc" }
                    end
                    return nil
                end,
                Get = function() return nil end,
                GetLiveZombie = function(id)
                    if id == "observer" then return body("observer", true) end
                    return nil
                end,
            },
            Relationships = {},
            Stealth = {},
        }

        T.load(ROOT .. "Base/PNC_Types/PNC_Types_TacticalClasses.lua")
        T.equal(
            PNC.Types.DefaultHostility("neutral").attackZombies,
            true,
            "neutral NPCs retain universal real-zombie defense"
        )
        T.equal(
            PNC.Types.NormalizeHostility("neutral", {
                attackZombies = false,
            }).attackZombies,
            true,
            "legacy false zombie policy cannot disable real-zombie defense"
        )

        T.load(ROOT .. "Perception/PNC_Perception.lua")
        T.load(ROOT .. "Perception/PNC_Perception_Frame.lua")
        PNC.Perception.CanSeeWorldObject = function()
            return true, "clear"
        end

        T.truthy(
            PNC.Perception.IsActualZombieBody(actualZombie),
            "unmanaged IsoZombie is an actual zombie target"
        )
        T.falsy(
            PNC.Perception.IsActualZombieBody(managedNPCBody),
            "repurposed managed IsoZombie is not an actual zombie target"
        )
        T.falsy(
            PNC.Perception.IsActualZombieBody(registryManagedBody),
            "registry-managed IsoZombie is not an actual zombie target"
        )

        local record = {
            id = "observer",
            x = 0,
            y = 0,
            z = 0,
            attackType = "auto",
            hostility = { attackZombies = false },
            runtime = {},
        }

        local actualTarget = PNC.Perception.Internal.BuildZombieTarget(
            record, actualZombie, 4, "clear"
        )
        T.truthy(actualTarget, "actual zombie target was built")
        T.equal(actualTarget.kind, "zombie", "actual zombie target kind is stable")
        T.falsy(
            PNC.Perception.Internal.BuildZombieTarget(
                record, managedNPCBody, 4, "clear"
            ),
            "managed NPC body cannot enter the zombie target path"
        )
        T.falsy(
            PNC.Perception.Internal.BuildZombieTarget(
                record, registryManagedBody, 4, "clear"
            ),
            "registry-managed NPC body cannot enter the zombie target path"
        )
        T.equal(
            #PNC.Perception.GetVisibleZombieEntries(record, 12),
            1,
            "visible zombie frame excludes the managed NPC body"
        )

        T.truthy(
            PNC.Perception.FindBestEnemyZombie(record, 12),
            "neutral record still acquires an actual zombie"
        )
        T.truthy(
            PNC.Perception.FindNearestEnemyZombie(record, 12),
            "neutral record still acquires a nearby actual zombie"
        )
        T.equal(
            PNC.Perception.CountEnemyZombies(record, 12),
            1,
            "managed NPC body is excluded from the actual-zombie count"
        )

        record.runtime.recentThreat = {
            kind = "zombie",
            id = actualZombie.id,
            expiresAt = now + 100,
        }
        T.truthy(
            PNC.Perception.ResolveRecentAttacker(record, now),
            "actual zombie recent attacker remains actionable"
        )
        record.runtime.recentThreat.id = managedNPCBody.id
        T.falsy(
            PNC.Perception.ResolveRecentAttacker(record, now),
            "managed NPC body cannot masquerade as a zombie recent attacker"
        )
        T.falsy(
            PNC.Perception.IsTargetThreatening(record, {
                kind = "zombie",
                zombieId = managedNPCBody.id,
            }),
            "managed NPC body cannot masquerade as a threatening zombie target"
        )

        record.runtime.recentThreat = nil
        record.runtime.zombieAttacker = {
            zombieId = actualZombie.id,
            observedAt = now,
        }
        T.truthy(
            PNC.Perception.FindImmediateZombieThreat(record, 6),
            "actual zombie observed attacker remains actionable"
        )
        record.runtime.zombieAttacker.zombieId = managedNPCBody.id
        T.falsy(
            PNC.Perception.FindImmediateZombieThreat(record, 6),
            "managed NPC body cannot masquerade as an observed zombie attacker"
        )

        PNC.BehaviorThreatGuard = { Internal = {} }
        PNC.BehaviorCommon = {}
        PNC.BehaviorCompanion = {}
        PNC.AnimationScenes = {}
        PNC.CombatTactics = {}
        T.load(ROOT .. "Behaviors/ThreatGuard/PNC_BehaviorThreatGuard_Transitions_Combat.lua")

        T.truthy(
            PNC.BehaviorThreatGuard.Internal.CanAttackTarget(
                record, actualTarget
            ),
            "real zombie is attackable even with legacy neutral hostility"
        )
        T.falsy(
            PNC.BehaviorThreatGuard.Internal.CanAttackTarget(
                record, { kind = "zombie", zombieId = managedNPCBody.id }
            ),
            "managed NPC body is rejected by the combat authorization boundary"
        )
    end)

    T.test("ally_threat_warning", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 100 end,
            }
        end

        local nowMs = 10000
        local deliveredBarks = {}
        local busEvents = {}

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = {
            AllowsServerCode = function() return true end,
        }
        PsychopatzCore.ShockingEventBus = {
            Emit = function(ev)
                busEvents[#busEvents + 1] = ev
                return true, "emitted"
            end,
        }

        PNC = PNC or {}
        PNC.Const = {
            ZOMBIE_TARGET_RADIUS = 16,
            ALLY_WARNING_RADIUS = 16,
            ATTACK_TYPE_NONE = "none",
            ATTACK_TYPE_AUTO = "auto",
            TACTICAL_CLASS_HOSTILE = "hostile",
            PRESENCE_LIVE = "live",
            ORDER_FOLLOW = "follow",
        }

        local playerWorldObj = {
            _x = 12, _y = 10, _z = 0, _alive = true,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function(self) return self._z end,
            isAlive = function(self) return self._alive end,
            getOnlineID = function() return 77 end,
            getUsername = function() return "OwnerPlayer" end,
        }

        PNC.Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            IsClientOnly = function() return false end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
                return dx * dx + dy * dy
            end,
            ForEachPlayer = function(cb) cb(playerWorldObj) end,
            ResolvePlayerByOnlineID = function(oid)
                if tostring(oid) == "77" then return playerWorldObj end
                return nil
            end,
            ResolvePlayerByUsername = function(u)
                if tostring(u) == "OwnerPlayer" then return playerWorldObj end
                return nil
            end,
        }

        PNC.EntityRef = {
            ForNPC = function(id) return "npc:" .. tostring(id) end,
        }

        PNC.Network = {
            SendConversationRelationshipForNPC = function(player, npcId, eventType, payload)
                deliveredBarks[#deliveredBarks + 1] = {
                    npcId = tostring(npcId),
                    eventType = tostring(eventType),
                    text = payload and payload.ambientFlavor and payload.ambientFlavor.text or nil,
                    ambientFlavor = payload and payload.ambientFlavor or nil,
                    lightweightBark = payload and payload.lightweightBark or nil,
                    at = nowMs,
                }
                return true
            end,
        }

        local npcStore = {}
        local liveBodies = {}
        PNC.Registry = {
            Data = npcStore,
            Get = function(id) return npcStore[tostring(id)] end,
            GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
        }

        PNC.SpatialIndex = {
            QueryNPCs = function()
                local out = {}
                for _, rec in pairs(npcStore) do out[#out + 1] = rec end
                return out
            end,
        }

        local alliedFactions = { ["alpha:bravo"] = true, ["bravo:alpha"] = true }
        local hostileFactions = { ["alpha:raiders"] = true, ["raiders:alpha"] = true, ["survivors:raiders"] = true, ["raiders:survivors"] = true }
        PNC.Factions = {
            GetFactionID = function(rec)
                return rec and (rec.factionID or (rec.affiliation and rec.affiliation.factionID)) or nil
            end,
            AreAllied = function(f1, f2)
                if f1 == f2 then return true end
                return alliedFactions[tostring(f1) .. ":" .. tostring(f2)] == true
            end,
            CanNPCTargetPlayer = function(rec)
                return rec and (rec.factionID == "raiders" or rec.tacticalClass == "hostile") or false
            end,
        }

        PNC.Relationships = {
            Get = function(observerId, targetKey)
                local rec = npcStore[tostring(observerId)]
                local rels = rec and rec.social and rec.social.relationships or nil
                return type(rels) == "table" and rels[targetKey] or nil
            end,
            AreNPCsEnemies = function(a, b, opts)
                if not a or not b then return false end
                if a.attackType == "none" and not (opts and opts.ignoreAttackNPCPolicy) then return false end
                local fa = PNC.Factions.GetFactionID(a)
                local fb = PNC.Factions.GetFactionID(b)
                if fa and fb and hostileFactions[tostring(fa) .. ":" .. tostring(fb)] then return true end
                local key = "npc:" .. tostring(b.id)
                local rel = a.social and a.social.relationships and a.social.relationships[key] or nil
                return type(rel) == "table" and (rel.state == "enemy" or rel.state == "rival")
            end,
        }

        PNC.SecondaryChannel = {
            alerts = {},
            gazes = {},
            barks = {},
            SetAlertLevel = function(rec, level)
                PNC.SecondaryChannel.alerts[tostring(rec.id)] = level
            end,
            RequestGaze = function(rec, tx, ty, dur, at)
                PNC.SecondaryChannel.gazes[tostring(rec.id)] = { tx = tx, ty = ty, dur = dur, at = at }
            end,
            ApplyGazeToBody = function() end,
            RequestBark = function(rec, barkId, at)
                PNC.SecondaryChannel.barks[#PNC.SecondaryChannel.barks + 1] = {
                    npcId = tostring(rec.id), barkId = barkId, at = at,
                }
            end,
        }

        PNC.PerceptionService = {
            clues = {},
            GetProfile = function(rec)
                return { id = rec.tacticalRole or "default", hearingRange = rec.hearingRange or 34, tactical = rec.tactical == true }
            end,
            RecordClue = function(rec, clue, at)
                PNC.PerceptionService.clues[tostring(rec.id)] = clue
            end,
        }

        -- Load ConvoEngine catalog, SpatialRelation, Compatibility API, Perception AllyThreat stack, and Callouts.
        T.load("PsychopatzCore", "common", "PsychopatzCore/Spatial/PsychopatzSpatialRelation.lua")
        T.load("ProjectHoomans", "common_lua", "PNC/ConvoEngine/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/SpeechRealization.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Social/Reaction.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Compatibility/PNC_Compatibility_API.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/Visibility.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatEligibility.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatMeta.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatSkirmish.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatTargets.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatAlert.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatPublish.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Compatibility/PNC_Compatibility_Targeting.lua")

        local losAllowed = true
        PNC.Perception.CanSeeWorldObject = function()
            return losAllowed == true, losAllowed and "los_clear" or "blocked"
        end

        local zombieWorld = {
            _x = 18, _y = 10, _z = 0, _dead = false,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function(self) return self._z end,
            isDead = function(self) return self._dead end,
            isAlive = function(self) return not self._dead end,
        }
        PNC.Perception.FindZombieByID = function(zid)
            if tostring(zid) == "z-101" then return zombieWorld end
            return nil
        end

        local Callouts = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts.lua")

        local function makeNPC(id, opts)
            opts = opts or {}
            local rec = {
                id = id,
                name = "NPC_" .. tostring(id),
                x = opts.x or 10,
                y = opts.y or 10,
                z = opts.z or 0,
                alive = opts.alive ~= false,
                presenceState = opts.presenceState or "live",
                factionID = opts.factionID,
                ownerOnlineID = opts.ownerOnlineID,
                ownerUsername = opts.ownerUsername,
                attackType = opts.attackType or "auto",
                tacticalClass = opts.tacticalClass,
                tactical = opts.tactical,
                hearingRange = opts.hearingRange,
                social = opts.social or { relationships = {} },
                runtime = opts.runtime or {},
            }
            npcStore[tostring(id)] = rec
            liveBodies[tostring(id)] = {
                getX = function() return rec.x end,
                getY = function() return rec.y end,
                getZ = function() return rec.z end,
                isDead = function() return rec.alive == false end,
                isAlive = function() return rec.alive ~= false end,
                getForwardDirection = function()
                    local rt = rec.runtime or {}
                    return {
                        getX = function() return tonumber(rt.facingDirX) or 1 end,
                        getY = function() return tonumber(rt.facingDirY) or 0 end,
                    }
                end,
            }
            return rec
        end

        -- 1. Verify all 5 ally eligibility tiers + exclusions.
        do
            PNC.Perception.ResetAllyThreatWarnings()
            local callerOwner = makeNPC("c-owner", { x = 10, y = 10, ownerOnlineID = 77 })
            local allyOwner = makeNPC("a-owner", { x = 12, y = 10, ownerOnlineID = 77 })
            T.equal(select(2, PNC.Perception.AreWarningAllies(callerOwner, allyOwner)), "same_owner", "tier 1 same_owner")

            local callerFac = makeNPC("c-fac", { x = 10, y = 10, factionID = "alpha" })
            local allySameFac = makeNPC("a-same-fac", { x = 12, y = 10, factionID = "alpha" })
            local allyAlliedFac = makeNPC("a-allied-fac", { x = 13, y = 10, factionID = "bravo" })
            local enemyFac = makeNPC("e-raider", { x = 11, y = 10, factionID = "raiders" })
            local diffFloor = makeNPC("a-floor1", { x = 11, y = 10, z = 1, factionID = "alpha" })
            local neutral = makeNPC("n-stranger", { x = 11, y = 10 })

            T.equal(select(2, PNC.Perception.AreWarningAllies(callerFac, allySameFac)), "same_faction", "tier 2 same_faction")
            T.equal(select(2, PNC.Perception.AreWarningAllies(callerFac, allyAlliedFac)), "allied_faction", "tier 3 allied_faction")
            T.falsy(PNC.Perception.AreWarningAllies(callerFac, enemyFac), "must exclude enemy faction")
            T.falsy(PNC.Perception.AreWarningAllies(callerFac, diffFloor), "must exclude different floor")
            T.falsy(PNC.Perception.AreWarningAllies(callerFac, neutral), "must exclude neutral stranger")

            callerFac.social.relationships["npc:a-friend"] = { state = "friend" }
            local allyFriend = makeNPC("a-friend", { x = 12, y = 10 })
            T.equal(select(2, PNC.Perception.AreWarningAllies(callerFac, allyFriend)), "personal_friend", "tier 4 personal_friend")

            local packCaller = makeNPC("p-1", { x = 10, y = 10, tacticalClass = "hostile" })
            local packAlly = makeNPC("p-2", { x = 18, y = 10, tacticalClass = "hostile" })
            local okPack, relPack, radPack = PNC.Perception.AreWarningAllies(packCaller, packAlly)
            T.truthy(okPack, "tier 5 hostile_pack must match")
            T.equal(relPack, "hostile_pack", "relation kind must be hostile_pack")
            T.equal(radPack, 12.0, "hostile_pack radius capped at 12m")
        end

        -- 2. Verify max 8 cap, cooldowns, cone swing, clue memory, LOS gate, and hopDepth == 0.
        do
            npcStore, liveBodies, busEvents = {}, {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()

            local caller = makeNPC("c1", { x = 10, y = 10, factionID = "survivors", tactical = true })
            local allies = {}
            for i = 1, 10 do
                allies[i] = makeNPC("s" .. tostring(i), {
                    x = 10 + i, y = 10, factionID = "survivors",
                    runtime = { facingDirX = -1, facingDirY = 0 },
                })
            end
            local farClamped = makeNPC("s-ear-clamped", { x = 18, y = 10, factionID = "survivors", hearingRange = 4.0 })
            local passiveAlly = makeNPC("s-passive", { x = 10.5, y = 10, factionID = "survivors", attackType = "none" })

            local threat = { kind = "zombie", zombieId = "z-101", x = 22, y = 10, z = 0 }
            local res = PNC.Perception.PublishAllyThreatWarning(caller, threat, { at = nowMs })
            T.truthy(res.emitted, "warning must emit to nearby faction allies")
            T.equal(#res.notified, 8, "notified allies must be capped at MAX_WARN_ALLIES=8")
            T.falsy(farClamped.runtime.allyThreatAlert, "hearingRange clamp must exclude ally beyond earshot")
            T.equal(passiveAlly.runtime.allyThreatAlert.canEngage, false, "passive ally receives warning with canEngage=false")

            -- Verify gaze swing + clue memory + LOS wall gate.
            local turned = allies[1]
            T.truthy(turned.runtime.facingDirX > 0.9, "warned ally must turn facingDir toward threat")
            T.truthy(PNC.SecondaryChannel.gazes["s1"] ~= nil, "warned ally must request SecondaryChannel gaze")
            T.truthy(PNC.PerceptionService.clues["s1"] ~= nil, "warned ally must record ClueMemory")
            T.truthy(PNC.Perception.IsWarnedThreat(turned, "zombie", "z-101", nil, nowMs),
                "IsWarnedThreat must allow vision cone bypass ONLY for warned threat")

            losAllowed = false
            local blockedTarget = PNC.Perception.FindAllyThreatAlert(turned, 16)
            T.falsy(blockedTarget, "wall/LOS block must prevent engagement despite warning cone bypass")

            nowMs = nowMs + 300
            losAllowed = true
            local acquiredTarget = PNC.Perception.FindAllyThreatAlert(turned, 16)
            T.truthy(acquiredTarget and acquiredTarget.viaAllyWarning == true,
                "once LOS clears, FindAllyThreatAlert must acquire warned threat")

            -- Anti-cascade hopDepth == 0.
            local cascade = PNC.Perception.PublishAllyThreatWarning(turned, acquiredTarget, { at = nowMs })
            T.falsy(cascade.emitted, "hopDepth == 0 must block re-broadcasting viaAllyWarning targets")
            T.equal(cascade.reason, "hop_limit", "cascade rejection reason must be hop_limit")
            T.equal(PNC.Perception.AllyWarningStats.hopBlocked, 1, "hopBlocked telemetry must increment")

            -- Caller cooldown & team threat dedup using separate eviction queues.
            local repeatCaller = PNC.Perception.PublishAllyThreatWarning(caller, { kind = "zombie", zombieId = "z-other", x = 20, y = 10, z = 0 }, { at = nowMs })
            T.falsy(repeatCaller.emitted, "caller cooldown must throttle immediate second warning")
            local repeatTeam = PNC.Perception.PublishAllyThreatWarning(allies[2], threat, { at = nowMs })
            T.falsy(repeatTeam.emitted, "team-threat dedup must throttle duplicate warning from teammate")
        end

        -- 3. Verify all 4 target kinds (zombie, npc, player, foreign_npc) + Compatibility cone filter.
        do
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()
            nowMs = 30000

            local modHostileBody = {
                _x = 18, _y = 10, _z = 0, _dead = false,
                getX = function(self) return self._x end,
                getY = function(self) return self._y end,
                getZ = function(self) return self._z end,
                isDead = function(self) return self._dead end,
                isAlive = function(self) return not self._dead end,
            }
            PNC.PerceptionService.PassesBodyVisionCone = function(source, targetObj, _profile, _observer, opts)
                if opts and opts.bypassCone == true then return true end
                local rt = source and source.runtime or {}
                local fx, fy = tonumber(rt.facingDirX) or 1, tonumber(rt.facingDirY) or 0
                local tx = (targetObj and targetObj.getX and targetObj:getX()) or 0
                local ty = (targetObj and targetObj.getY and targetObj:getY()) or 0
                return (fx * (tx - (source.x or 0)) + fy * (ty - (source.y or 0))) >= 0
            end

            PNC.Compatibility.API.RegisterAdapter({
                id = "mock_mod",
                capabilities = { targeting = true, relationships = true },
                enumerateTargets = function()
                    return {
                        {
                            kind = "foreign_npc",
                            provider = "mock_mod",
                            actorId = "f-1",
                            generation = 1,
                            worldObject = modHostileBody,
                            x = 18, y = 10, z = 0,
                            distSq = 64,
                            threatClass = "human_hostile",
                        },
                    }
                end,
                canAttack = function(ctx)
                    local rec = ctx and ctx.attacker
                    return rec and rec.factionID == "survivors"
                end,
                resolveTarget = function(ctx)
                    local ref = ctx and ctx.ref
                    if ref and tostring(ref.actorId or "") == "f-1" then
                        return {
                            kind = "foreign_npc",
                            provider = "mock_mod",
                            actorId = "f-1",
                            generation = 1,
                            worldObject = modHostileBody,
                            threatClass = "human_hostile",
                        }
                    end
                    return nil
                end,
            })

            local spotter = makeNPC("spotter", { x = 10, y = 10, factionID = "survivors", tactical = true })
            -- Ally facing away (-1, 0) initially fails cone filter on mock foreign_npc!
            local guard = makeNPC("guard", {
                x = 10, y = 11, factionID = "survivors", tactical = true,
                runtime = { facingDirX = -1, facingDirY = 0 },
            })
            local preWarned = PNC.Compatibility.Targeting.FindNearestEnemy(guard, 20)
            T.falsy(preWarned, "foreign_npc behind NPC cone must be hidden before warning")

            local passiveBuddy = makeNPC("passive-buddy", { x = 10, y = 12, factionID = "survivors", attackType = "none" })

            -- Spotter warns team via unified CombatTargetCallouts against foreign_npc!
            local ok, callRes = Callouts.OnTargetChanged({
                target = { kind = "foreign_npc", provider = "mock_mod", actorId = "f-1", x = 18, y = 10, z = 0 },
                at = nowMs,
            }, spotter)
            T.truthy(ok and callRes.warning and callRes.warning.emitted, "OnTargetChanged must trigger unified warning for foreign_npc")
            T.truthy(#deliveredBarks >= 1, "callout bark must be delivered")
            T.truthy(Callouts.PendingReplyCount >= 1, "staggered ally replies must be queued")

            local postWarned = PNC.Compatibility.Targeting.FindNearestEnemy(guard, 20)
            T.truthy(postWarned ~= nil and tostring(postWarned.actorId) == "f-1",
                "warned foreign_npc must pass Compatibility_Targeting once alerted")

            -- Before dueAt: pump should not fire yet.
            local early = Callouts.PumpPendingReplies(nowMs + 200)
            T.equal(early, 0, "staggered replies must not fire before dueAt")

            -- After 1500ms: staggered replies fire through ConvoEngine & arbiter.
            nowMs = nowMs + 1500
            local fired = Callouts.PumpPendingReplies(nowMs)
            T.truthy(fired >= 1, "staggered ally replies must fire after dueAt")
            T.equal(Callouts.PendingReplyCount, 0, "PendingReplyCount must reset to zero after pumping")
            T.truthy(deliveredBarks[#deliveredBarks].text and #deliveredBarks[#deliveredBarks].text > 0,
                "ally reply bark must resolve real ConvoEngine localized text")

            -- Hostile faction warns hostile peers against player!
            local bandit1 = makeNPC("bandit-1", { x = 10, y = 10, factionID = "raiders", runtime = { attackPlayers = true } })
            local bandit2 = makeNPC("bandit-2", { x = 11, y = 10, factionID = "raiders" })
            local hostileWarn = PNC.Perception.PublishAllyThreatWarning(bandit1, {
                kind = "player", onlineID = 77, x = 12, y = 10, z = 0,
            }, { at = nowMs, ignoreCooldown = true })
            T.truthy(hostileWarn.emitted, "hostile faction must warn its teammates against player")
            T.equal(hostileWarn.notified[1].canEngage, true, "hostile teammate must be allowed to engage player")
            -- Owner companion will NOT engage owner even if warned.
            local ownerNpc = makeNPC("comp-owner", { x = 10, y = 10, ownerOnlineID = 77 })
            local canEngageOwner, _, reasonOwner = PNC.Perception.CanAllyEngageThreat(ownerNpc, hostileWarn.descriptor)
            T.falsy(canEngageOwner, "companion must refuse to engage its own player owner")
            T.equal(reasonOwner, "cannot_attack_owner")
        end

        -- 4. Verify ShockingReactionTaskProvider WarnGroup reuses PublishAllyThreatWarning cleanly.
        do
            npcStore, liveBodies = {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            nowMs = 50000
            PNC.Core.RegisterModule = function() end
            PNC.Tasking = PNC.Tasking or {}
            local shockProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/Reactions/PNC_ShockingReactionTaskProvider.lua")
            local sCaller = makeNPC("shock-caller", {
                x = 10, y = 10, factionID = "alpha",
                runtime = {
                    reactionState = {
                        intent = "WarnGroup",
                        expiresAt = nowMs + 5000,
                        targetX = 18, targetY = 10, targetZ = 0,
                    },
                },
            })
            local sAlly = makeNPC("shock-ally", { x = 12, y = 10, factionID = "alpha" })
            shockProvider.ActiveByLease["lease-1"] = {
                event = { sourceId = "z-101", sourceKind = "zombie" },
            }
            shockProvider.Tick({ leaseId = "lease-1", npcId = "shock-caller" })
            T.truthy(sAlly.runtime.allyThreatAlert ~= nil, "WarnGroup must populate unified allyThreatAlert")
            T.equal(sAlly.runtime.allyThreatAlert.kind, "zombie", "WarnGroup must forward normalized zombie target")
        end

        -- 5. Verify rich contextual callouts and replies (target names, counts/types, locations, defensive, rotation, 3-beat squad).
        do
            local function assertNoRawTokens(text, label)
                T.truthy(type(text) == "string" and text ~= "", label .. ": empty text")
                if string.find(text, "{", 1, true) or string.find(text, "}", 1, true) then
                    error(label .. ": unresolved token in: " .. tostring(text))
                end
            end
            local function assertNoLLMHyphens(text, label)
                if string.find(text, "\226\128\148", 1, true)
                    or string.find(text, "\226\128\147", 1, true)
                    or string.find(text, " - ", 1, true)
                then
                    error(label .. ": LLM dash/hyphen found in: " .. tostring(text))
                end
            end

            -- 5a. Named hostile NPC ("Marcus") inside named room ("kitchen") with engaging + defensive allies.
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            PNC.ConvoEngine.SpeechRealization.ResetSelections()
            Callouts.ResetRuntime()
            nowMs = 70000

            local sammie = makeNPC("sammie", { x = 10, y = 10, factionID = "survivors", tactical = true })
            sammie.name = "Sammie"
            local adrienne = makeNPC("adrienne", { x = 11, y = 10, factionID = "survivors", tactical = true })
            adrienne.name = "Adrienne"
            local pete = makeNPC("pete", { x = 12, y = 10, factionID = "survivors", attackType = "none" })
            pete.name = "Pete"
            local marcus = makeNPC("marcus", { x = 14, y = 10, factionID = "raiders" })
            marcus.name = "Marcus"

            local ok, _ = Callouts.OnTargetChanged({
                target = { kind = "npc", id = "marcus", x = 14, y = 10, z = 0, roomName = "kitchen" },
                at = nowMs,
            }, sammie)
            T.truthy(ok, "named hostile NPC warning must emit")
            T.equal(#deliveredBarks, 1, "caller bark must deliver immediately")
            local calloutText = deliveredBarks[1].text
            assertNoRawTokens(calloutText, "5a callout")
            assertNoLLMHyphens(calloutText, "5a callout")
            T.contains(calloutText, "Marcus", "callout must name target Marcus")
            T.contains(calloutText, "in the kitchen", "callout must name kitchen location")

            nowMs = nowMs + 1500
            local fired = Callouts.PumpPendingReplies(nowMs)
            T.equal(fired, 2, "both Adrienne (engaging) and Pete (defensive) must reply")
            T.equal(#deliveredBarks, 3, "two reply barks must deliver")
            assertNoRawTokens(deliveredBarks[2].text, "5a engaging reply")
            assertNoLLMHyphens(deliveredBarks[2].text, "5a engaging reply")
            assertNoRawTokens(deliveredBarks[3].text, "5a defensive reply")
            assertNoLLMHyphens(deliveredBarks[3].text, "5a defensive reply")
            T.contains(deliveredBarks[2].text, "Sammie", "engaging reply must address caller Sammie")
            T.contains(deliveredBarks[2].text, "Marcus", "engaging reply must name Marcus")
            T.contains(deliveredBarks[2].text, "in the kitchen", "engaging reply must name kitchen")
            T.contains(deliveredBarks[3].text, "Sammie", "defensive reply must address caller Sammie")
            T.contains(deliveredBarks[3].text, "Marcus", "defensive reply must name Marcus")
            T.equal(deliveredBarks[3].eventType, "combat_ally_warn_reply_defensive",
                "passive ally must use defensive reply type")

            -- 5b. Multiple zombies (count = 4 from cached perceptionFrame) with tactical bearing.
            deliveredBarks = {}
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()
            nowMs = 85000

            local zNear = function(zx, zy)
                return { getX = function() return zx end, getY = function() return zy end, isDead = function() return false end }
            end
            local tacticalSpotter = makeNPC("tact-1", {
                x = 10, y = 10, factionID = "survivors", tactical = true,
                runtime = {
                    facingDirX = 1, facingDirY = 0,
                    perceptionFrame = {
                        entries = {
                            { zombie = zombieWorld },
                            { zombie = zNear(18.5, 10) },
                            { zombie = zNear(19, 11) },
                            { zombie = zNear(17.5, 9) },
                        },
                    },
                },
            })
            tacticalSpotter.name = "Clay"
            local tacticalAlly = makeNPC("tact-2", {
                x = 10, y = 11, factionID = "survivors", tactical = true,
                runtime = { facingDirX = 1, facingDirY = 0 },
            })
            tacticalAlly.name = "Adrienne"

            local okZ, _ = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-101", x = 18, y = 10, z = 0 },
                at = nowMs,
                ignoreWarningCooldown = true,
            }, tacticalSpotter)
            T.truthy(okZ, "multi-zombie warning must emit")
            assertNoRawTokens(deliveredBarks[1].text, "5b zombie callout")
            assertNoLLMHyphens(deliveredBarks[1].text, "5b zombie callout")
            T.contains(deliveredBarks[1].text, "a few walkers", "callout must use natural few-walkers phrasing")
            T.contains(deliveredBarks[1].text, "o'clock", "tactical callout must include clock bearing")

            nowMs = nowMs + 1500
            Callouts.PumpPendingReplies(nowMs)
            T.truthy(#deliveredBarks >= 2, "tactical ally reply must deliver")
            assertNoRawTokens(deliveredBarks[2].text, "5b zombie reply")
            assertNoLLMHyphens(deliveredBarks[2].text, "5b zombie reply")
            T.contains(deliveredBarks[2].text, "Clay", "reply must address caller Clay")
            T.contains(deliveredBarks[2].text, "a few walkers", "reply must repeat natural enemy phrasing")

            -- 5c. Modded foreign_npc group (bandits x2) + ConvoEngine variant rotation across waves.
            deliveredBarks = {}
            PNC.Compatibility.API.RegisterAdapter({
                id = "bandits",
                capabilities = { targeting = true, relationships = true },
                canAttack = function() return true end,
                resolveTarget = function(ctx)
                    local ref = ctx and ctx.ref
                    if ref and tostring(ref.actorId or "") == "b-99" then
                        return {
                            kind = "foreign_npc", provider = "bandits", actorId = "b-99",
                            displayName = "Viper", factionName = "Marauders",
                            worldObject = zombieWorld, threatClass = "human_hostile",
                        }
                    end
                    return nil
                end,
            })
            nowMs = 100000
            Callouts.OnTargetChanged({
                target = {
                    kind = "foreign_npc", provider = "bandits", actorId = "b-99",
                    x = 18, y = 10, z = 0, enemyCount = 2,
                },
                at = nowMs, ignoreWarningCooldown = true,
            }, tacticalSpotter)
            local bText1 = deliveredBarks[#deliveredBarks].text
            assertNoRawTokens(bText1, "5c foreign_npc callout 1")
            assertNoLLMHyphens(bText1, "5c foreign_npc callout 1")
            T.contains(bText1, "Viper and their crew", "named multi-hostile foreign target must mention leader and crew")

            nowMs = 110000
            Callouts.OnTargetChanged({
                target = {
                    kind = "foreign_npc", provider = "bandits", actorId = "b-88",
                    worldObject = zombieWorld, x = 18, y = 10, z = 0, enemyCount = 2,
                },
                at = nowMs, ignoreWarningCooldown = true,
            }, tacticalSpotter)
            local bText2 = deliveredBarks[#deliveredBarks].text
            assertNoRawTokens(bText2, "5c foreign_npc callout 2")
            assertNoLLMHyphens(bText2, "5c foreign_npc callout 2")
            T.contains(bText2, "a couple of bandits", "unnamed bandit pair must mention couple of bandits")
            T.truthy(bText1 ~= bText2, "variant rotation must vary callout wording across events")

            -- 5d. 5-person squad coherent 3-beat reply chain (Spotter -> Lead -> Wingman -> Anchor), zero shock spam.
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()
            nowMs = 130000

            local sqSammie = makeNPC("sq-sammie", {
                x = 10, y = 10, factionID = "survivors", tactical = true,
                runtime = {
                    facingDirX = 1, facingDirY = 0,
                    perceptionFrame = {
                        entries = {
                            { zombie = zombieWorld },
                            { zombie = zNear(18.5, 10) },
                            { zombie = zNear(19.0, 10.5) },
                        },
                    },
                },
            })
            sqSammie.name = "Sammie"
            local sqAdrienne = makeNPC("sq-adrienne", { x = 11, y = 10, factionID = "survivors", tactical = true })
            sqAdrienne.name = "Adrienne"
            local sqClay = makeNPC("sq-clay", { x = 12, y = 10, factionID = "survivors", tactical = true })
            sqClay.name = "Clay"
            local sqVonda = makeNPC("sq-vonda", { x = 13, y = 10, factionID = "survivors", tactical = true })
            sqVonda.name = "Vonda"
            local sqDante = makeNPC("sq-dante", { x = 14, y = 10, factionID = "survivors", tactical = true })
            sqDante.name = "Dante"

            local okSq, resSq = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-101", x = 18, y = 10, z = 0 },
                at = nowMs, ignoreWarningCooldown = true,
            }, sqSammie)
            T.truthy(okSq and resSq and resSq.warning and #resSq.warning.notified == 4, "all 4 nearby squadmates must be alerted")
            T.truthy(sqDante.runtime.allyThreatAlert ~= nil, "4th ally Dante still receives tactical threat alert")
            T.equal(Callouts.PendingReplyCount, 3, "only 3 allies may queue speech replies")
            T.truthy(Callouts.NextReplyDueAt ~= nil, "NextReplyDueAt must be armed after enqueue")
            T.equal(Callouts.PumpPendingReplies(nowMs + 100), 0, "PumpPendingReplies must fast-exit before NextReplyDueAt")

            assertNoRawTokens(deliveredBarks[1].text, "5d callout")
            assertNoLLMHyphens(deliveredBarks[1].text, "5d callout")

            nowMs = nowMs + 800
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "Beat 1 Lead reply must fire at +800ms")
            T.equal(deliveredBarks[2].npcId, "sq-adrienne", "Beat 1 must come from closest Lead ally Adrienne")
            assertNoRawTokens(deliveredBarks[2].text, "5d beat1 lead")
            assertNoLLMHyphens(deliveredBarks[2].text, "5d beat1 lead")
            T.contains(deliveredBarks[2].text, "Sammie", "Beat 1 Lead must address spotter Sammie")
            T.contains(deliveredBarks[2].text, "a few walkers", "Beat 1 Lead must use natural few-walkers phrasing")
            T.contains(deliveredBarks[2].text, "o'clock", "Beat 1 Lead must include location")

            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "Beat 2 Wingman reply must fire at +1500ms")
            T.equal(deliveredBarks[3].npcId, "sq-clay", "Beat 2 must come from second ally Clay")
            assertNoRawTokens(deliveredBarks[3].text, "5d beat2 wingman")
            assertNoLLMHyphens(deliveredBarks[3].text, "5d beat2 wingman")
            T.contains(deliveredBarks[3].text, "Adrienne", "Beat 2 Wingman must chain directly off Lead Adrienne")
            T.contains(deliveredBarks[3].text, "a few walkers", "Beat 2 Wingman must reference natural threat phrasing")

            nowMs = nowMs + 800
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "Beat 3 Anchor reply must fire at +2300ms")
            T.equal(deliveredBarks[4].npcId, "sq-vonda", "Beat 3 must come from third ally Vonda")
            assertNoRawTokens(deliveredBarks[4].text, "5d beat3 anchor")
            assertNoLLMHyphens(deliveredBarks[4].text, "5d beat3 anchor")
            T.contains(deliveredBarks[4].text, "Clay", "Beat 3 Anchor must close the beat addressing Clay")
            T.equal(#deliveredBarks, 4, "5-person squad must stay capped at 1 callout + 3 coherent replies")
            T.equal(Callouts.PendingReplyCount, 0, "PendingReplyCount must drain to 0")
            T.equal(Callouts.NextReplyDueAt, nil, "NextReplyDueAt must clear when queue drains")

            if PNC.ShockingReactionTaskProvider and PNC.ShockingReactionTaskProvider.HandleShockingEvent then
                T.equal(PNC.ShockingReactionTaskProvider.HandleShockingEvent({
                    eventType = "shock.ally_threat_warning", x = 10, y = 10, z = 0, radius = 16,
                }), 0, "ShockingReactionTaskProvider must skip duplicate shock.ally_threat_warning fanout")
            end

            -- 5e. Mid-fight target switching (already-aware squad + active skirmish) produces zero countdown spam.
            deliveredBarks = {}
            sqAdrienne.runtime.target = { kind = "zombie", zombieId = "z-101" }
            sqClay.runtime.target = { kind = "zombie", zombieId = "z-101" }
            sqVonda.runtime.target = { kind = "zombie", zombieId = "z-101" }
            sqDante.runtime.target = { kind = "zombie", zombieId = "z-101" }
            sqSammie.runtime.perceptionFrame.entries = {
                { zombie = zombieWorld },
                { zombie = zNear(18.5, 10) },
            }
            nowMs = nowMs + 2000
            local okSw, reasonSw = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-102", x = 18.5, y = 10, z = 0 },
                at = nowMs,
            }, sqSammie)
            T.falsy(okSw, "mid-fight switch within active skirmish must not emit countdown callout")
            T.equal(reasonSw, "skirmish_already_active", "mid-fight switch must return skirmish_already_active")
            T.equal(#deliveredBarks, 0, "zero barks allowed when teammates are already fighting same skirmish")

            -- Verify 2-walker phrasing produces "a couple of stragglers" when a fresh skirmish starts with 2 normal walkers.
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()
            sqAdrienne.runtime.target = nil
            sqClay.runtime.target = nil
            nowMs = nowMs + 20000
            local okPair = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-101", x = 18, y = 10, z = 0 },
                at = nowMs, ignoreWarningCooldown = true,
            }, sqSammie)
            T.truthy(okPair, "2-zombie warning must emit")
            assertNoRawTokens(deliveredBarks[#deliveredBarks].text, "5e couple stragglers")
            assertNoLLMHyphens(deliveredBarks[#deliveredBarks].text, "5e couple stragglers")
            T.contains(deliveredBarks[#deliveredBarks].text, "a couple of stragglers", "2 walkers must say a couple of stragglers")

            -- 5f. Crawler posture detection, blindside save warning, and Last Straggler beat.
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()
            nowMs = 170000

            local crawlSammie = makeNPC("cr-sammie", {
                x = 10, y = 10, factionID = "survivors", tactical = true,
                runtime = { facingDirX = 1, facingDirY = 0, perceptionFrame = { entries = {
                    { zombie = zombieWorld }, { zombie = zNear(18.5, 10) }, { zombie = zNear(19, 10.5) },
                } } },
            })
            crawlSammie.name = "Sammie"
            local crawlClay = makeNPC("cr-clay", { x = 12, y = 10, factionID = "survivors", tactical = true })
            crawlClay.name = "Clay"
            local origZ = zombieWorld.isCrawling
            zombieWorld.isCrawling = function() return true end
            local okCr = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-101", x = 18, y = 10, z = 0 },
                at = nowMs,
            }, crawlSammie)
            zombieWorld.isCrawling = origZ
            T.truthy(okCr, "crawler warning must emit")
            assertNoRawTokens(deliveredBarks[1].text, "5f crawler")
            assertNoLLMHyphens(deliveredBarks[1].text, "5f crawler")
            T.contains(deliveredBarks[1].text, "crawler", "crawling zombie target must mention crawler")

            -- Blindside save inside active skirmish (enemy at x=10.5, y=10 behind Clay facing east at x=12, y=10).
            deliveredBarks = {}
            Callouts.ResetRuntime()
            crawlClay.runtime.target = { kind = "zombie", zombieId = "z-101" }
            crawlClay.runtime.facingDirX, crawlClay.runtime.facingDirY = 1, 0
            nowMs = nowMs + 7000
            local okBl, reasonBl = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-behind", x = 10.5, y = 10, z = 0 },
                at = nowMs,
            }, crawlSammie)
            T.truthy(okBl, "blindside threat behind ally cone must emit warning")
            T.equal(reasonBl, "blindside_warning", "blindside save reason must be blindside_warning")
            assertNoRawTokens(deliveredBarks[1].text, "5f blindside callout")
            assertNoLLMHyphens(deliveredBarks[1].text, "5f blindside callout")
            T.contains(deliveredBarks[1].text, "Clay", "blindside callout must warn Clay directly")
            T.truthy(crawlClay.runtime.facingDirX < -0.5, "blindside warning must turn ally toward rear threat")

            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "blindsided ally must reply")
            assertNoRawTokens(deliveredBarks[2].text, "5f blindside reply")
            assertNoLLMHyphens(deliveredBarks[2].text, "5f blindside reply")
            T.contains(deliveredBarks[2].text, "Sammie", "blindside reply must thank Sammie")

            -- Last straggler beat when multi-enemy skirmish drops to 1 remaining walker.
            deliveredBarks = {}
            crawlSammie.runtime.perceptionFrame.entries = { { zombie = zNear(15, 10) } }
            nowMs = nowMs + 7000
            local okLast, reasonLast = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-last", x = 15, y = 10, z = 0 },
                at = nowMs,
            }, crawlSammie)
            T.truthy(okLast, "dropping to 1 remaining enemy from initialCount>=3 must emit last_straggler")
            T.equal(reasonLast, "last_straggler")
            assertNoRawTokens(deliveredBarks[1].text, "5f last_one callout")
            assertNoLLMHyphens(deliveredBarks[1].text, "5f last_one callout")
            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "last straggler beat must trigger 1 ally reply")
            assertNoRawTokens(deliveredBarks[2].text, "5f last_one reply")
            assertNoLLMHyphens(deliveredBarks[2].text, "5f last_one reply")
            -- Repeating with 1 remaining enemy must NOT fire last_straggler twice.
            local okLastRep, rLastRep = Callouts.OnTargetChanged({
                target = { kind = "zombie", zombieId = "z-last", x = 15, y = 10, z = 0 },
                at = nowMs + 5000,
            }, crawlSammie)
            T.falsy(okLastRep)
            T.equal(rLastRep, "skirmish_already_active", "last_straggler must fire at most once per skirmish")

            -- 5g. Mid-fight bandaging cover callout + bandage-aware post-fight check-ins.
            local bandages = {}
            PNC.Treatment = {
                HasNPCBandage = function(rec) return bandages[tostring(rec and rec.id or "")] == true end,
            }
            -- Calm base: bandaging emits nothing.
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            PNC.Registry.Data = npcStore
            PNC.Perception.ResetAllyThreatWarnings()
            Callouts.ResetRuntime()
            nowMs = 220000
            local medSam = makeNPC("med-sam", { x = 10, y = 10, factionID = "survivors", tactical = true })
            medSam.name = "Sammie"
            local medAdri = makeNPC("med-adri", { x = 11, y = 10, factionID = "survivors", tactical = true })
            medAdri.name = "Adrienne"
            local medClay = makeNPC("med-clay", { x = 12, y = 10, factionID = "survivors", tactical = true })
            medClay.name = "Clay"
            T.falsy(Callouts.OnAllyBandagingUnderThreat(medSam, medSam, nowMs), "calm bandaging must not shout cover callout")
            T.equal(#deliveredBarks, 0)

            -- Under threat: bandaging self asks teammate to cover -> teammate replies.
            PNC.Perception.RecordSkirmishContact("faction:survivors", { x = 16, y = 10, z = 0, enemyCount = 3 }, nowMs, true)
            medAdri.runtime.target = { kind = "zombie", zombieId = "z-201" }
            T.truthy(Callouts.OnAllyBandagingUnderThreat(medSam, medSam, nowMs), "bandaging under threat must request cover")
            assertNoRawTokens(deliveredBarks[1].text, "5g bandaging_self")
            assertNoLLMHyphens(deliveredBarks[1].text, "5g bandaging_self")
            T.contains(deliveredBarks[1].text, "Adrienne", "bandaging cover request must address teammate")
            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1)
            assertNoRawTokens(deliveredBarks[2].text, "5g cover_bandage")
            assertNoLLMHyphens(deliveredBarks[2].text, "5g cover_bandage")
            T.contains(deliveredBarks[2].text, "Sammie", "covering reply must reassure Sammie")

            -- Post-fight check-in subcase A: injured teammate HAS bandage.
            deliveredBarks = {}
            Callouts.ResetRuntime()
            medAdri.runtime.target = nil
            medSam.health = { bleeding = true, state = "injured" }
            bandages["med-sam"] = true
            nowMs = nowMs + 1000
            T.truthy(Callouts.OnTargetCleared(medAdri, { kind = "zombie", zombieId = "z-201" }, "no_target", nowMs),
                "clearing last target must start post-fight medical check-in")
            assertNoRawTokens(deliveredBarks[1].text, "5g checkin_injured")
            assertNoLLMHyphens(deliveredBarks[1].text, "5g checkin_injured")
            T.contains(deliveredBarks[1].text, "Sammie", "check-in must address injured Sammie")
            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1)
            assertNoRawTokens(deliveredBarks[2].text, "5g injured_has_bandage")
            assertNoLLMHyphens(deliveredBarks[2].text, "5g injured_has_bandage")
            T.contains(string.lower(deliveredBarks[2].text), "bandage", "injured ally with bandage must confirm bandage")

            -- Post-fight check-in subcase B: injured has NO bandage, teammate DOES -> 3-beat offer.
            deliveredBarks = {}
            Callouts.ResetRuntime()
            nowMs = nowMs + 2000
            bandages["med-sam"] = false
            bandages["med-adri"] = true
            PNC.Perception.RecordSkirmishContact("faction:survivors", { x = 16, y = 10, z = 0, enemyCount = 2 }, nowMs, true)
            T.truthy(Callouts.OnTargetCleared(medAdri, { kind = "zombie", zombieId = "z-202" }, "no_target", nowMs))
            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "injured without bandage replies")
            assertNoRawTokens(deliveredBarks[2].text, "5g injured_no_bandage")
            assertNoLLMHyphens(deliveredBarks[2].text, "5g injured_no_bandage")
            nowMs = nowMs + 900
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "teammate with bandage offers spare wrap")
            assertNoRawTokens(deliveredBarks[3].text, "5g medic_has_bandage")
            assertNoLLMHyphens(deliveredBarks[3].text, "5g medic_has_bandage")
            T.contains(deliveredBarks[3].text, "Sammie", "medic offer must address injured Sammie")

            -- Post-fight check-in subcase C: NOBODY has bandages -> scavenge/pressure line.
            deliveredBarks = {}
            Callouts.ResetRuntime()
            nowMs = nowMs + 2000
            bandages["med-sam"], bandages["med-adri"], bandages["med-clay"] = false, false, false
            PNC.Perception.RecordSkirmishContact("faction:survivors", { x = 16, y = 10, z = 0, enemyCount = 2 }, nowMs, true)
            T.truthy(Callouts.OnTargetCleared(medAdri, { kind = "zombie", zombieId = "z-203" }, "no_target", nowMs))
            nowMs = nowMs + 1600
            T.equal(Callouts.PumpPendingReplies(nowMs), 2)
            assertNoRawTokens(deliveredBarks[3].text, "5g medic_no_bandage")
            assertNoLLMHyphens(deliveredBarks[3].text, "5g medic_no_bandage")
            T.contains(deliveredBarks[3].text, "Sammie", "no-bandage follow-up must address injured Sammie")

            -- Post-fight check-in subcase D: everyone unhurt after 3+ enemies -> clean area check-in.
            deliveredBarks = {}
            Callouts.ResetRuntime()
            nowMs = nowMs + 2000
            medSam.health = { bleeding = false, state = "healthy" }
            PNC.Perception.RecordSkirmishContact("faction:survivors", { x = 16, y = 10, z = 0, enemyCount = 4 }, nowMs, true)
            T.truthy(Callouts.OnTargetCleared(medAdri, { kind = "zombie", zombieId = "z-204" }, "no_target", nowMs))
            assertNoRawTokens(deliveredBarks[1].text, "5g checkin_clear")
            assertNoLLMHyphens(deliveredBarks[1].text, "5g checkin_clear")
            nowMs = nowMs + 1500
            T.equal(Callouts.PumpPendingReplies(nowMs), 2, "unhurt team replies all clear")
            assertNoRawTokens(deliveredBarks[2].text, "5g checkin_ok_1")
            assertNoLLMHyphens(deliveredBarks[2].text, "5g checkin_ok_1")
            assertNoRawTokens(deliveredBarks[3].text, "5g checkin_ok_2")
            assertNoLLMHyphens(deliveredBarks[3].text, "5g checkin_ok_2")

            -- Load shared/client/server semantic & flavor modules for end-to-end thread, stat, and beat verification.
            T.addPackagePaths({
                { "PsychopatzCore", "common" },
                { "PsychopatzCore", "common_client" },
                { "ProjectHoomans", "shared" },
                { "ProjectHoomans", "server" },
                { "ProjectHoomans", "common_lua" },
            })
            Events = Events or { OnTick = { Add = function() end } }
            getTimeInMillis = function() return nowMs end
            PNC.NPCTraitContext = PNC.NPCTraitContext or {
                Collect = function(record) return record and record.npcTraits or {} end,
            }
            T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_SemanticCombatReactionProfile.lua")
            T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_SemanticCombatWeaponContext.lua")
            T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_SemanticCombatMoment.lua")
            local CombatReactionService = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticCombatReactionService.lua")
            local BeatContext = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticBeatContext.lua")
            local DialogueBeats = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticDialogueBeats.lua")
            local EventBus = require "PsychopatzCore/Events/PC_EventBus"
            local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
            local FlavorClient = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"

            -- 5i. Real PsychopatzCore.SocialFlavorClient multi-NPC thread + weapon kill reaction (long_blunt, priority 24).
            do
                for k in pairs(npcStore) do npcStore[k] = nil end
                for k in pairs(liveBodies) do liveBodies[k] = nil end
                for i = #deliveredBarks, 1, -1 do deliveredBarks[i] = nil end
                PNC.Perception.ResetAllyThreatWarnings()
                Callouts.ResetRuntime()
                PNC.ConvoEngine.SpeechRealization.ResetSelections()
                PNC.ConvoEngine.CombatBanterArbiter.ResetRuntime()
                FlavorClient.Reset()
                FlavorClient.SetLLMProvider(nil)
                zombieWorld._dead = false
                zombieWorld._x, zombieWorld._y, zombieWorld._z = 18, 10, 0
                nowMs = 400000

                local published = {}
                local capture5i = true
                EventBus.subscribe(Message.EVENT_TYPE, function(msg)
                    if capture5i then published[#published + 1] = msg end
                end, "test-5i-thread")

                local pushedIndex = 0
                local function pumpNewBarksToClient()
                    while pushedIndex < #deliveredBarks do
                        pushedIndex = pushedIndex + 1
                        local b = deliveredBarks[pushedIndex]
                        local af = b.ambientFlavor or {}
                        FlavorClient.Enqueue({
                            eventID = af.eventID or (b.eventType .. ":" .. tostring(pushedIndex)),
                            speakerID = b.npcId,
                            family = af.family,
                            priority = af.priority,
                            text = af.text or af.resolvedText or b.text,
                            threadID = af.threadID,
                            cooldowns = af.cooldowns,
                            holdMs = af.holdMs,
                            ttlMs = af.ttlMs,
                        })
                    end
                    FlavorClient.Pump(nowMs)
                end

                local caller = makeNPC("i-caller", { x = 10, y = 10, factionID = "survivors", tactical = true })
                caller.name = "Sammie"
                local lead = makeNPC("i-lead", { x = 11, y = 10, factionID = "survivors", tactical = true })
                lead.name = "Adrienne"
                local wingman = makeNPC("i-wingman", { x = 12, y = 10, factionID = "survivors" })
                wingman.name = "Pete"

                local okCall = Callouts.OnTargetChanged({
                    target = { kind = "zombie", zombieId = "z-101", x = 18, y = 10, z = 0 },
                    at = nowMs,
                }, caller)
                T.truthy(okCall, "5i caller warning emits")
                T.equal(#deliveredBarks, 1, "5i caller bark delivered")
                T.truthy(deliveredBarks[1].ambientFlavor and deliveredBarks[1].ambientFlavor.threadID,
                    "5i caller bark carries threadID")
                pumpNewBarksToClient()
                T.equal(#published, 1, "5i caller bark publishes via SocialFlavorClient")

                nowMs = nowMs + 750
                Callouts.PumpPendingReplies(nowMs)
                T.equal(#deliveredBarks, 2, "5i Lead reply delivered at +750ms")
                pumpNewBarksToClient()
                T.equal(#published, 1, "5i Lead reply waits on serialized speech floor instead of overlapping caller")
                nowMs = nowMs + 3200
                pumpNewBarksToClient()
                T.equal(#published, 2, "5i Lead reply publishes through same threadID once floor clears")

                nowMs = nowMs + 750
                Callouts.PumpPendingReplies(nowMs)
                T.equal(#deliveredBarks, 3, "5i Wingman reply delivered sequentially")
                pumpNewBarksToClient()
                T.equal(#published, 2, "5i Wingman reply waits on serialized speech floor instead of overlapping Lead")
                nowMs = nowMs + 3200
                pumpNewBarksToClient()
                T.equal(#published, 3, "5i Wingman reply publishes through same threadID once floor clears")

                nowMs = nowMs + 1100
                local savedSkills = PNC.Skills
                PNC.Skills = {
                    ResolveWeaponSkill = function(_, fullType)
                        if fullType == "Base.BaseballBat" then return "LongBlunt" end
                        return "Strength"
                    end,
                    GetEffectiveSkillLevel = function() return 4 end,
                }
                local killEmitted = CombatReactionService.OnNPCKill(caller, zombieWorld, {
                    attackType = "melee",
                    weaponFullType = "Base.BaseballBat",
                    now = nowMs,
                })
                PNC.Skills = savedSkills
                T.truthy((killEmitted or 0) >= 1, "5i CombatReactionService.OnNPCKill emits blunt weapon reaction")
                T.equal(#deliveredBarks, 4, "5i blunt weapon kill bark delivered")
                T.equal(deliveredBarks[4].lightweightBark, true, "5i kill reaction uses lightweightBark fast-path")
                T.equal(deliveredBarks[4].ambientFlavor.context.combatWeaponFamily, "long_blunt",
                    "5i kill reaction preserves long_blunt weapon family")
                nowMs = nowMs + 3200
                pumpNewBarksToClient()
                T.equal(#published, 4, "5i all 4 lines (callout, Lead, Wingman, blunt kill) publish serially on client")
                capture5i = false
            end

            -- 5j. Bravery, personality, and conditionStats routing in ally warn replies.
            do
                for k in pairs(npcStore) do npcStore[k] = nil end
                for k in pairs(liveBodies) do liveBodies[k] = nil end
                BeatContext.ResetRuntime()
                PNC.ConvoEngine.SpeechRealization.ResetSelections()
                nowMs = 420000

                local toneCases = {
                    {
                        id = "j-shaken",
                        opts = { attackType = "auto", social = { personality = { bravery = 0.15 } }, conditionStats = { panic = 75 } },
                        style = "shaken", engTpl = "hoomans.combat.ally_warn.reply.engaging.engaging_shaken",
                        altTpl = "hoomans.combat.ally_warn.reply.alerted.engaging_shaken", wingTpl = "hoomans.combat.ally_warn.reply.engaging.wingman_shaken",
                    },
                    {
                        id = "j-brave",
                        opts = { attackType = "auto", social = { personality = { bravery = 0.90 } } },
                        style = "brave", engTpl = "hoomans.combat.ally_warn.reply.engaging.engaging_brave",
                        wingTpl = "hoomans.combat.ally_warn.reply.engaging.wingman_brave",
                    },
                    {
                        id = "j-agg",
                        opts = { attackType = "auto", social = { personality = { aggression = 0.85 } } },
                        style = "aggressive", engTpl = "hoomans.combat.ally_warn.reply.engaging.engaging_aggressive",
                        wingTpl = "hoomans.combat.ally_warn.reply.engaging.wingman_aggressive",
                    },
                    {
                        id = "j-exh",
                        opts = { attackType = "auto", conditionStats = { fatigue = 0.85, bleeding = true } },
                        style = "exhausted", engTpl = "hoomans.combat.ally_warn.reply.engaging.engaging_exhausted",
                    },
                    {
                        id = "j-sup",
                        opts = { attackType = "auto", social = { personality = { compassion = 0.88 } } },
                        style = "supportive", engTpl = "hoomans.combat.ally_warn.reply.engaging.engaging_supportive",
                    },
                }
                local callerStub = { id = "j-caller", name = "Sammie" }
                local threatDesc = {
                    semanticClass = "human_hostile", enemyType = "bandit", displayName = "Marcus",
                    enemyCount = 1, x = 14, y = 10, z = 0, roomName = "kitchen",
                }
                for _, tc in ipairs(toneCases) do
                    local rec = makeNPC(tc.id, tc.opts)
                    rec.social = tc.opts.social or { relationships = {} }
                    rec.conditionStats = tc.opts.conditionStats or {}
                    local tone = Callouts.ResolveAllyWarnTone(rec, nil)
                    T.equal(tone, tc.style, "5j tone matches stats for " .. tc.style)

                    local toks = Callouts.BuildRichSpeechTokens(rec, callerStub, threatDesc, nowMs, tone)
                    local txt, res = Callouts.ResolveSemanticLine(rec, "combat_ally_warn_reply_engaging", "ACK",
                        "human_hostile", "j:eng:" .. tc.style, nil, toks, { replyRole = "lead" })
                    T.truthy(res, "5j engaging resolution exists for " .. tc.style)
                    T.equal(res.templateID, tc.engTpl, "5j engaging template for " .. tc.style)
                    assertNoRawTokens(txt, "5j engaging " .. tc.style)
                    assertNoLLMHyphens(txt, "5j engaging " .. tc.style)

                    if tc.altTpl then
                        local altTxt, altRes = Callouts.ResolveSemanticLine(rec, "combat_ally_warn_reply_alerted", "ACK",
                            "human_hostile", "j:alt:" .. tc.style, nil, toks, { replyRole = "lead" })
                        T.truthy(altRes, "5j alerted resolution exists for " .. tc.style)
                        T.equal(altRes.templateID, tc.altTpl, "5j alerted template for " .. tc.style)
                        assertNoRawTokens(altTxt, "5j alerted " .. tc.style)
                        assertNoLLMHyphens(altTxt, "5j alerted " .. tc.style)
                    end
                    if tc.wingTpl then
                        local wTxt, wRes = Callouts.ResolveSemanticLine(rec, "combat_ally_warn_reply_engaging", "ACK",
                            "human_hostile", "j:wing:" .. tc.style, nil, toks, { replyRole = "wingman" })
                        T.truthy(wRes, "5j wingman resolution exists for " .. tc.style)
                        T.equal(wRes.templateID, tc.wingTpl, "5j wingman template for " .. tc.style)
                        assertNoRawTokens(wTxt, "5j wingman " .. tc.style)
                        assertNoLLMHyphens(wTxt, "5j wingman " .. tc.style)
                    end
                end
            end

            -- 5k. Extensible BeatContext + DialogueBeats weather/rain 2-beat + ObserveZombieHorde active-skirmish dedup.
            do
                for k in pairs(npcStore) do npcStore[k] = nil end
                for k in pairs(liveBodies) do liveBodies[k] = nil end
                for i = #deliveredBarks, 1, -1 do deliveredBarks[i] = nil end
                BeatContext.ResetRuntime()
                DialogueBeats.ResetRuntime()
                PNC.Perception.ResetAllyThreatWarnings()
                Callouts.ResetRuntime()
                PNC.ConvoEngine.SpeechRealization.ResetSelections()
                PNC.ConvoEngine.CombatBanterArbiter.ResetRuntime()
                nowMs = 440000

                BeatContext.RegisterProvider("custom_test", function(ctx)
                    ctx.custom_test = { customFlag = true }
                end)
                local provList = BeatContext.ListProviders()
                local foundProv = false
                for _, id in ipairs(provList) do if id == "custom_test" then foundProv = true end end
                T.truthy(foundProv, "5k BeatContext.ListProviders includes custom_test")

                local rainA = makeNPC("k-sammie", { x = 10, y = 10, factionID = "survivors" })
                rainA.name = "Sammie"
                local rainB = makeNPC("k-adrienne", { x = 11, y = 10, factionID = "survivors" })
                rainB.name = "Adrienne"

                local builtCtx = BeatContext.Build(rainA, rainB, { now = nowMs })
                T.truthy(builtCtx.custom_test and builtCtx.custom_test.customFlag == true,
                    "5k BeatContext.Build runs custom provider")
                BeatContext.UnregisterProvider("custom_test")

                DialogueBeats.RegisterHook("custom.test_hook", {
                    eventTypes = { "custom.ping" },
                    evaluate = function() return nil end,
                })
                local hooks = DialogueBeats.ListHooks()
                local hasCustomHook, hasRainHook = false, false
                for _, id in ipairs(hooks) do
                    if id == "custom.test_hook" then hasCustomHook = true end
                    if id == "environment.weather_rain" then hasRainHook = true end
                end
                T.truthy(hasCustomHook, "5k DialogueBeats.ListHooks includes custom hook")
                T.truthy(hasRainHook, "5k DialogueBeats.ListHooks includes weather_rain hook")
                DialogueBeats.UnregisterHook("custom.test_hook")

                local rainOk = DialogueBeats.Emit("environment.weather_changed", {
                    weather = "rain", previous = "clear", anchor = rainA, partner = rainB,
                }, nowMs)
                T.truthy(rainOk, "5k rain transition emits opening beat for calm pair")
                T.equal(#deliveredBarks, 1, "5k rain opening bark delivers")
                assertNoRawTokens(deliveredBarks[1].text, "5k rain open")
                assertNoLLMHyphens(deliveredBarks[1].text, "5k rain open")

                nowMs = nowMs + 1000
                DialogueBeats.Pump(nowMs)
                T.equal(#deliveredBarks, 2, "5k rain reply beat delivers on DialogueBeats.Pump")
                T.contains(deliveredBarks[2].text, "Sammie", "5k rain reply addresses Sammie")
                assertNoRawTokens(deliveredBarks[2].text, "5k rain reply")
                assertNoLLMHyphens(deliveredBarks[2].text, "5k rain reply")

                rainA.runtime.target = { kind = "zombie", id = "z-101" }
                nowMs = nowMs + 130000
                local rainCombat = DialogueBeats.Emit("environment.weather_changed", {
                    weather = "rain", previous = "clear", anchor = rainA, partner = rainB,
                }, nowMs)
                T.falsy(rainCombat, "5k weather beat stays silent while actor is in combat")
                T.equal(#deliveredBarks, 2, "5k no bark delivered in combat rain attempt")

                PNC.SocialEventHooks = PNC.SocialEventHooks or {}
                PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {
                    WorldAgeHours = function() return 1 end,
                }
                PNC.Relationships = PNC.Relationships or { AddMemory = function() return true end }
                PNC.ConvoEngine.SocialReactions = PNC.ConvoEngine.SocialReactions or PNC.ConvoEngine.SocialReactions
                PNC.ConvoEngine.SocialContext = PNC.ConvoEngine.SocialContext or {
                    ResolveNPCType = function() return "companion" end,
                }
                T.load("ProjectHoomans", "server",
                    "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness.lua")

                rainA.runtime.target = nil
                zombieWorld._dead = false
                zombieWorld._x, zombieWorld._y, zombieWorld._z = 18, 10, 0
                local rainWing = makeNPC("k-pete", { x = 12, y = 10, factionID = "squad5k" })
                rainWing.name = "Pete"
                rainA.factionID, rainB.factionID = "squad5k", "squad5k"
                local okSkirmish = Callouts.OnTargetChanged({
                    target = { kind = "zombie", zombieId = "z-101", x = 18, y = 10, z = 0 },
                    at = nowMs,
                }, rainA)
                T.truthy(okSkirmish, "5k active team skirmish established")
                local beforeHorde = #deliveredBarks
                PNC.SocialEventHooks.ObserveZombieHorde(rainA, 5, 4, nowMs, "zombie_observation")
                T.equal(#deliveredBarks, beforeHorde,
                    "5k ObserveZombieHorde suppresses duplicate non-prompt chatter during active team skirmish")

                -- 5j. Winded & exhausted stamina callouts + coherent cover_winded squadmate reply.
                Callouts.ResetRuntime()
                local fatigueTeam = "squad5j"
                rainA.factionID, rainB.factionID, rainWing.factionID = fatigueTeam, fatigueTeam, fatigueTeam
                rainA.runtime.lastWindedCalloutAt = nil
                rainA.runtime.lastExhaustedCalloutAt = nil
                rainA.runtime.target = nil
                rainB.runtime.target = nil
                local beforeWinded = #deliveredBarks
                local wAt = nowMs + 200000
                local okW = Callouts.OnStaminaFatigue(rainA, "winded", wAt)
                T.truthy(okW, "5j winded callout emits with nearby squadmate")
                T.equal(#deliveredBarks, beforeWinded + 1, "5j winded emits one bark")
                assertNoRawTokens(deliveredBarks[#deliveredBarks].text, "5j winded")
                assertNoLLMHyphens(deliveredBarks[#deliveredBarks].text, "5j winded")

                local throttleOk = Callouts.OnStaminaFatigue(rainWing, "winded", wAt + 1000)
                T.falsy(throttleOk, "5j team-wide throttle blocks rapid consecutive winded barks")

                local beforeExh = #deliveredBarks
                local exAt = wAt + 7000
                local okExh = Callouts.OnStaminaFatigue(rainA, "exhausted", exAt)
                T.truthy(okExh, "5j exhausted overrides winded after cooldowns")
                T.equal(#deliveredBarks, beforeExh + 1, "5j exhausted callout emits")
                assertNoRawTokens(deliveredBarks[#deliveredBarks].text, "5j exhausted")
                assertNoLLMHyphens(deliveredBarks[#deliveredBarks].text, "5j exhausted")
                Callouts.PumpPendingReplies(exAt + 800)
                T.equal(#deliveredBarks, beforeExh + 2, "5j exhausted queues cover_winded ally reply")
                T.contains(deliveredBarks[#deliveredBarks].text, "Sammie", "5j cover_winded addresses exhausted NPC")
                assertNoRawTokens(deliveredBarks[#deliveredBarks].text, "5j cover_winded")
                assertNoLLMHyphens(deliveredBarks[#deliveredBarks].text, "5j cover_winded")

                local solo = makeNPC("j-solo", { x = 500, y = 500, factionID = "solo5j" })
                solo.name = "Lonely"
                local oldPX, oldPY = playerWorldObj._x, playerWorldObj._y
                playerWorldObj._x, playerWorldObj._y = 10, 10
                local soloSilent = Callouts.OnStaminaFatigue(solo, "exhausted", exAt + 20000)
                T.falsy(soloSilent, "5j solo NPC without nearby allies or player stays silent")
                playerWorldObj._x, playerWorldObj._y = 502, 500
                local beforePlayerFallback = #deliveredBarks
                local soloNearPlayer = Callouts.OnStaminaFatigue(solo, "exhausted", exAt + 20500)
                playerWorldObj._x, playerWorldObj._y = oldPX, oldPY
                T.truthy(soloNearPlayer, "5j solo NPC speaks winded line to nearby player")
                T.equal(#deliveredBarks, beforePlayerFallback + 1, "5j solo player fallback emits one bark")
            end

            -- 5h. Lightweight transient bark fast-path skips full conversation assembly & relationship UI sync.
            local presCalls, relUiCalls, recvCalls, cmdHandlers = 0, 0, {}, {}
            local savedPNC = PNC
            PNC = {
                Const = { MODULE = "PNC", CMD_CONVERSATION_RELATIONSHIP = "ConvRel" },
                Core = { Now = function() return 300000 end },
                Registry = { Get = function(id) return { id = id, name = "Sammie" } end },
                RelationshipPresentation = {
                    BuildForConversation = function() presCalls = presCalls + 1; return { npcID = "s1" } end,
                },
                Network = { ClientState = {} },
                Conversation = { Relationship = { ReceivePresentation = function() relUiCalls = relUiCalls + 1 end } },
                SemanticSpeechPresentation = {
                    Receive = function(af, summary) recvCalls[#recvCalls + 1] = { af = af, summary = summary } end,
                },
                Client = {
                    Internal = {
                        RegisterServerCommand = function(cmd, fn) cmdHandlers[cmd] = fn end,
                    },
                },
            }
            PNC.Network.SendConversationRelationship = function(_, summary, _, ctx)
                cmdHandlers[PNC.Const.CMD_CONVERSATION_RELATIONSHIP]({
                    summary = summary, ambientFlavor = ctx and ctx.ambientFlavor,
                })
                return true
            end
            T.load("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Social.lua")
            T.load("ProjectHoomans", "client", "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_RelationshipResult.lua")
            local sentFast, _, stubSummary = PNC.Network.SendConversationRelationshipForNPC(
                playerWorldObj, "s1", "combat_ally_warn_callout",
                { lightweightBark = true, ambientFlavor = { observerOnly = true, text = "Test bark!" } }
            )
            PNC = savedPNC
            T.truthy(sentFast, "lightweightBark server helper must send cleanly")
            T.equal(stubSummary.lightweightBark, true, "server stub must carry lightweightBark flag")
            T.equal(presCalls, 0, "lightweightBark must skip Presentation.BuildForConversation")
            T.equal(relUiCalls, 0, "lightweightBark must skip client Relationship UI update")
            T.equal(#recvCalls, 1, "lightweightBark must route directly to SemanticSpeechPresentation.Receive")
        end
    end)

    T.test("at_home_combat", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_AtHome.lua"
        )
        local STATIC_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_StaticOrders.lua"
        )

        local cleared = 0
        local halted = 0
        local applied = 0

        PNC = {
            Const = { GUARD_ENGAGE_RADIUS = 4 },
            Core = {
                Distance = function(x, y, targetX, targetY)
                    local dx = (tonumber(x) or 0) - (tonumber(targetX) or 0)
                    local dy = (tonumber(y) or 0) - (tonumber(targetY) or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function(record)
                    cleared = cleared + 1
                    record.runtime.inCombatUntil = 0
                end,
                HaltMovement = function() halted = halted + 1 end,
                MoveRecord = function() end,
            },
            Animation = { Apply = function() applied = applied + 1 end },
            NavigationRouter = { Clear = function() end },
            OrderSystem = { RegisterNormalizer = function() end },
            JobSystem = { RegisterOrder = function() end },
            BehaviorRegistry = { Register = function() end },
        }

        T.load(FILE)

        PNC.BehaviorCompanion = { Internal = {} }
        T.load(STATIC_FILE)

        local record = {
            id = "resident",
            x = 10,
            y = 10,
            z = 0,
            runtime = { inCombatUntil = 999999 },
            orderSpec = {
                kind = "colony_home",
                baseId = "base-1",
                x = 10,
                y = 10,
                z = 0,
                radius = 2,
            },
        }

        T.truthy(PNC.BehaviorAtHome.Tick(record, {}),
            "At Home resumes its idle behavior")
        T.equal(record.activeBehavior, "AtHome",
            "At Home keeps passive ownership when ThreatGuard is not running")
        T.equal(cleared, 1,
            "At Home clears stale combat state while idling")

        T.truthy(PNC.BehaviorAtHome.Tick(record, {}),
            "At Home resumes after its threat disappears")
        T.equal(record.activeBehavior, "AtHome",
            "At Home returns to idle behavior after combat")
        T.equal(cleared, 2,
            "At Home clears the stale combat lease after combat")
        T.equal(halted, 2, "At Home resumes its idle movement hold")
        T.equal(applied, 2, "At Home resumes its idle animation")
        T.equal(record.orderSpec.kind, "colony_home",
            "temporary combat does not replace the durable home order")

        local stayRecord = {
            id = "guard",
            x = 10,
            y = 10,
            z = 0,
            anchorX = 10,
            anchorY = 10,
            anchorZ = 0,
            orderSpec = { kind = "guard", x = 10, y = 10, z = 0 },
            runtime = {},
        }
        T.truthy(PNC.BehaviorCompanion.Internal.TickGuardAnchor(stayRecord, {}),
            "GuardAnchor advances its passive behavior")
        T.equal(stayRecord.activeBehavior, "GuardAnchor",
            "GuardAnchor keeps passive ownership when ThreatGuard is not running")
        T.truthy(PNC.BehaviorCompanion.Internal.TickGuardAnchor(stayRecord, {}),
            "Stay resumes after its threat disappears")
        T.equal(stayRecord.activeBehavior, "GuardAnchor",
            "Stay returns to its idle behavior after combat")

        -- GuardAnchor must not reissue its anchor route if a seat presentation still
        -- owns the body during an order/scene handoff.
        local guardMoves = 0
        local guardHolds = 0
        PNC.BehaviorCommon.MoveRecord = function()
            guardMoves = guardMoves + 1
        end
        PNC.BehaviorCommon.HaltMovement = function()
            guardHolds = guardHolds + 1
        end
        PNC.LiveBodyControl = {
            IsSeated = function() return true end,
            IsPresentationCombatActive = function() return false end,
        }
        stayRecord.x = 20
        T.truthy(PNC.BehaviorCompanion.Internal.TickGuardAnchor(stayRecord, {}),
            "seated guard stays handled by GuardAnchor")
        T.equal(stayRecord.activeBehavior, "GuardAnchor:seated",
            "seated guard exposes its presentation hold")
        T.equal(guardMoves, 0,
            "seated guard reissued movement to its anchor")
        T.equal(guardHolds, 1,
            "seated guard did not hold its movement lane")
    end)

    T.test("attack_animation_pipeline", function()
        -- uses shared kernel T
        local ANIMATION =
            T.path("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation.lua")
        local ANIMATION_PROVIDERS =
            T.path("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/")
        local CLIENT_ATTACK =
            T.path("ProjectHoomans", "client", "PNC/PresenceSync/")
            .. "PresenceVisuals/PNC_ClientPresenceVisuals_Attack.lua"
        local CLIENT_MOTION =
            T.path("ProjectHoomans", "client", "PNC/PresenceSync/")
            .. "PresenceVisuals/PNC_ClientPresenceVisuals_ActionMotion.lua"
        local PATH_MOTION =
            T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")
            .. "PNC_PathService/PNC_PathService_Motion.lua"
        local PATH_MOTION_PUMP =
            T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")
            .. "PNC_PathService/Motion/PNC_PathService_MotionPump.lua"
        local ATTACK_XML =
            T.path("ProjectHoomans", "common", "AnimSets/zombie/bumped/PNC_Attack1H1.xml")
        local ATTACK_VARIANT_XML =
            T.path("ProjectHoomans", "common", "AnimSets/zombie/bumped/PNC_Attack1H2.xml")
        local SHOVE_VARIANT_XML =
            T.path("ProjectHoomans", "common", "AnimSets/zombie/bumped/PNC_ShoveBat.xml")

        local bumpPlayback = T.read(
            ANIMATION_PROVIDERS .. "PNC_Animation_BumpPlayback.lua"
        )
        local animation = T.read(ANIMATION)
            .. T.read(ANIMATION_PROVIDERS .. "PNC_Animation_BumpState.lua")
            .. bumpPlayback
            .. T.read(ANIMATION_PROVIDERS .. "PNC_Animation_BumpLifecycle.lua")
        local clientSync = T.read(CLIENT_ATTACK) .. T.read(CLIENT_MOTION)
        local pathMotion = T.read(PATH_MOTION) .. T.read(PATH_MOTION_PUMP)
        local attackXML = T.read(ATTACK_XML)
        local attackVariantXML = T.read(ATTACK_VARIANT_XML)
        local shoveVariantXML = T.read(SHOVE_VARIANT_XML)
        local combat = T.read(
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/")
                .. "PNC_Combat.lua"
        )
        local melee = T.read(
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/")
                .. "PNC_Combat_Melee.lua"
        )
        local attackActions = T.read(
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/AttackExecution/")
                .. "PNC_AttackExecution_Pump.lua"
        )
        local unarmed = T.read(
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/")
                .. "PNC_Combat_Unarmed.lua"
        )
        local firearms = T.read(
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/")
                .. "PNC_Combat_Firearms.lua"
        )
        T.contains(
            bumpPlayback,
            "function Animation.PlayBump",
            "bump playback provider"
        )
        local playBump = bumpPlayback

        T.contains(
            playBump,
            'zombie:setVariable("BumpDone", false)',
            "known-good bump completion mirror"
        )
        T.contains(
            playBump,
            'zombie:setVariable("BumpFall", false)',
            "known-good bump fall mirror"
        )
        T.contains(
            playBump,
            'zombie:setVariable("BumpFallType", "")',
            "known-good bump fall type"
        )
        T.contains(
            playBump,
            'zombie:setVariable("PNCAttackVariationX", "1.0")',
            "private melee X blend scalar"
        )
        T.contains(
            playBump,
            'zombie:setVariable("PNCAttackVariationY", "0.0")',
            "private melee Y blend scalar"
        )
        T.contains(
            playBump,
            'zombie:setVariable("BumpAnimFinished", false)',
            "stale bump completion latch reset"
        )
        T.truthy(
            not string.find(
                playBump,
                'zombie.reportEvent',
                1,
                true
            ),
            "manual reportEvent must not replace the setter-driven transition"
        )
        T.truthy(
            not string.find(
                playBump,
                'zombie.changeState',
                1,
                true
            ),
            "PlayBump must not force the legacy state machine"
        )
        T.contains(
            playBump,
            "zombie:setBumpType(resolvedBumpType)",
            "setter-driven action-group handoff"
        )
        T.contains(
            playBump,
            "applyBumpLeaseBodyMode(zombie)",
            "bumped action-context lease"
        )
        T.contains(
            clientSync,
            "Animation.PlayBump(zombie, recordView, anim,",
            "client attack presentation uses shared trigger"
        )
        T.truthy(
            not string.find(
                clientSync,
                "attack_anim_retry",
                1,
                true
            ),
            "client attack presentation must not restart Bandits-style bumps"
        )
        T.contains(
            clientSync,
            "observeClientAttackBump(zombie, modData)",
            "client records the live action graph without replaying it"
        )
        T.contains(
            attackXML,
            "<m_StringValue>PNC_Attack1H1</m_StringValue>",
            "PNC-namespaced Bandits attack node bump type"
        )
        T.contains(
            attackXML,
            "<m_Scalar>PNCAttackVariationX</m_Scalar>",
            "PNC-private attack blend scalar"
        )
        T.contains(
            attackXML,
            "<m_Scalar2>PNCAttackVariationY</m_Scalar2>",
            "PNC-private secondary attack blend scalar"
        )
        T.truthy(
            not string.find(attackXML, "Bandit", 1, true),
            "Bandits identifier leaked into canonical PNC combat XML"
        )
        T.contains(
            attackXML,
            "<m_ParameterValue>BumpAnimFinished=true</m_ParameterValue>",
            "attack node completion"
        )
        T.contains(
            attackVariantXML,
            "<m_AnimName>Bob_Attack1Hand01_HitB</m_AnimName>",
            "Bandits-compatible second one-handed melee animation"
        )
        T.contains(
            shoveVariantXML,
            "<m_Name>PNCPrimaryType</m_Name>",
            "Bandits shove weapon selector renamed for PNC"
        )
        T.truthy(
            not string.find(shoveVariantXML, "BanditPrimaryType", 1, true),
            "Bandits-only shove selector leaked into PNC XML"
        )
        T.contains(
            combat,
            'onehanded = { "PNC_Attack1H1", "PNC_Attack1H2" }',
            "namespaced network melee vocabulary"
        )
        T.contains(
            animation,
            "PNC_Attack1H1 = true",
            "namespaced combat bump ownership"
        )
        T.truthy(
            not string.find(combat, "Animation.PlayBump", 1, true),
            "server animation selector still renders attack bumps"
        )
        T.truthy(
            not string.find(melee, "Animation.PlayBump", 1, true),
            "server melee commit still renders attack bumps"
        )
        T.truthy(
            not string.find(attackActions, "Animation.FinishBump", 1, true),
            "server attack completion still owns the client bump"
        )
        T.truthy(
            not string.find(unarmed, "Animation.PlayBump", 1, true),
            "server unarmed combat still renders attack bumps"
        )
        T.truthy(
            not string.find(firearms, "Animation.PlayBump", 1, true),
            "server reload action still renders attack bumps"
        )
        T.contains(
            pathMotion,
            "holdAttackLease(record, zombie, lane, now)",
            "path service attack animation lease"
        )
        local pathPump = T.read(PATH_MOTION_PUMP)
        local actionLockAt = T.truthy(string.find(
            pathPump,
            "holdAttackLease(record, zombie, lane, now)",
            1,
            true
        ))
        local consumeIntentAt = T.truthy(string.find(
            pathPump,
            "Internal.consumeMoveIntent(record, lane, zombie)",
            1,
            true
        ))
        T.truthy(
            actionLockAt < consumeIntentAt,
            "movement intent mutates locomotion before the body action lease"
        )
    end)

    T.test("attack_animation_retry", function()
        -- uses shared kernel T
        local SHARED_ROOT =
            T.path("ProjectHoomans", "shared", "")
        local FILE = SHARED_ROOT
            .. "PNC/Core/Combat/AttackExecution/PNC_AttackExecution.lua"

        T.addPackagePaths()

        local now = 1000
        local replayCount = 0
        local bumpTypeWritten = false
        local targetBody = {
            isDead = function() return false end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getActionStateName = function() return "pathfind" end,
            getBumpType = function() return "PNC_Attack1H1" end,
            setBumpType = function(_, value)
                bumpTypeWritten = true
            end,
            getVariableBoolean = function() return false end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                ResolvePlayerByOnlineID = function() return nil end,
                ResolvePlayerByUsername = function() return nil end,
                Log = function() end,
            },
            Const = {
                MELEE_RANGE = 1.3,
                MELEE_HIT_TOLERANCE = 0.12,
            },
            Registry = {
                Get = function() return nil end,
                GetLiveZombie = function() return nil end,
            },
            Perception = {
                FindZombieByID = function() return targetBody end,
                CanSeeWorldObject = function() return true, "clear" end,
            },
            Animation = {
                PlayBump = function()
                    replayCount = replayCount + 1
                end,
                FinishBump = function() end,
            },
            Combat = {
                Internal = {
                    ATTACK_TIMINGS = {
                        melee = { hitDelay = 320, duration = 760 },
                    },
                    faceTarget = function() end,
                },
            },
            PathService = {
                IsTraversalActive = function() return false end,
            },
        }

        T.load(FILE)

        local record = {
            id = "animation_retry",
            alive = true,
            runtime = {
                attackAction = {
                    attackKind = "melee",
                    attackType = "melee",
                    anim = "PNC_Attack1H1",
                    hitAt = 1400,
                    finishAt = 1800,
                    hitDone = false,
                    animationRetries = 0,
                    animationRetryAt = 1000,
                    target = {
                        kind = "zombie",
                        zombieId = "zed",
                        worldObject = targetBody,
                    },
                },
            },
        }

        local active, reason = PNC.Combat.PumpAttackAction(record, body)
        T.equal(active, true, "attack remains active during retry")
        T.equal(reason, "attack_anim_melee", "attack retry reason")
        T.equal(
            bumpTypeWritten,
            false,
            "attack pump does not rewrite BumpType"
        )
        T.equal(replayCount, 0, "attack pump does not replay the bump trigger")
        T.equal(
            record.runtime.attackAction.animationRetries,
            0,
            "animation retry remains disabled"
        )
    end)

    T.test("base_combat_and_home_race", function()
        -- Regression smoke proving:
        -- 1. colony_home colonists with a 1-tile interior slot radius engage enemies on/near base
        --    (COLONY_HOME_ENGAGE_RADIUS = 12 + anywhere inside base zone via IsWithinHome).
        -- 2. SetAtHome + BehaviorAtHome.normalize preserve homeZoneId/stockpileNodeId so building
        --    a stockpile never triggers an Idle -> Returning Home -> Idle loop.
        -- 3. EnsureHomeAnchor never starts return_home travel while ThreatGuard / combat is active.
        -- 4. Local return_home travel near/inside base enters unified ThreatGuard defense.
        -- 5. ThreatGuard O(1) idle throttle skips scans, urgent signals wake immediately (0ms),
        --    and SpatialIndex 0-zombie fast-path skips redundant zombie perception sweeps.
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 10000
        local engagements = 0
        local immediateZombieScans = 0
        local proximityZombieScans = 0
        local spatialZombies = {}
        local activeTarget = nil
        local sendHomeCalls = 0

        local baseZoneGeometry = {
            bounds = { minX = 100, maxX = 140, minY = 100, maxY = 140, z = 0 },
        }

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return {
                get = function(id)
                    if id == "zone:base-1" then
                        return { id = id, geometry = baseZoneGeometry, revision = 1 }
                    end
                    return nil
                end,
            }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            return {
                containsXY = function(geom, x, y)
                    local b = geom and geom.bounds
                    if not b then return false end
                    return x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY
                end,
                containsPoint = function(geom, x, y)
                    local b = geom and geom.bounds
                    if not b then return false end
                    return x >= b.minX and x <= b.maxX and y >= b.minY and y <= b.maxY
                end,
            }
        end

        local normalizers = {}
        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_ROAM = "roam",
                ORDER_FOLLOW = "follow",
                ORDER_TRAVEL = "travel",
                ORDER_IDLE = "idle",
                ORDER_LUMBER = "lumber",
                ORDER_FISHING = "fishing",
                ORDER_SCAVENGE = "scavenge",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                CAMP_ENGAGE_RADIUS = 3,
                CAMP_RADIUS = 3,
                GUARD_ENGAGE_RADIUS = 3,
                GUARD_RADIUS = 3,
                COLONY_HOME_ENGAGE_RADIUS = 12,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                THREAT_GUARD_SCAN_MS = 350,
                THREAT_GUARD_VALIDATE_MS = 250,
                THREAT_GUARD_RELEASE_GRACE_MS = 900,
            },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = (x1 or 0) - (x2 or 0), (y1 or 0) - (y2 or 0)
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            BaseService = {
                Get = function(id)
                    if id == "base-1" then
                        return { id = "base-1", baseZoneId = "zone:base-1", factionId = "fac-1" }
                    end
                    return nil
                end,
                FindByColony = function() return nil end,
            },
            StockpileAccessService = {
                -- Stockpile now exists (just built!)
                FindNearest = function() return { id = "node-1", x = 105, y = 105, z = 0 } end,
            },
            OrderSystem = {
                RegisterNormalizer = function(kind, fn) normalizers[kind] = fn end,
                SetOrder = function(record, spec)
                    if type(spec) == "table" and normalizers[spec.kind] then
                        record.orderSpec = normalizers[spec.kind](record, spec)
                    else
                        record.orderSpec = spec
                    end
                end,
            },
            JobSystem = { RegisterOrder = function() end },
            BehaviorRegistry = { Register = function() end },
            Registry = { MarkDirty = function() end },
            Animation = { Apply = function() end },
            SpatialIndex = {
                QueryZombies = function() return spatialZombies end,
            },
            Perception = {
                IsActualZombieTarget = function(v) return v and v.kind == "zombie" end,
                FindProximityZombieAlert = function()
                    proximityZombieScans = proximityZombieScans + 1
                    return activeTarget
                end,
            },
            BehaviorTargeting = {
                UpdateTargetFromWorld = function(_, cur) return activeTarget end,
                ResolveImmediateZombieThreat = function()
                    immediateZombieScans = immediateZombieScans + 1
                    return activeTarget
                end,
            },
            BehaviorCompanion = {
                Internal = {
                    ResolveThreatTarget = function() return activeTarget end,
                    EngageResolvedTarget = function(rec, _, resolved)
                        engagements = engagements + 1
                        rec.runtime.target = resolved
                        return true
                    end,
                },
            },
            BehaviorCommon = {
                SetCombatDebug = function() end,
                SetCombatTarget = function(rec, resolved)
                    rec.runtime.target = resolved
                    return true
                end,
                ClearCombatTarget = function(rec)
                    rec.runtime.target = nil
                    rec.runtime.inCombatUntil = 0
                end,
                HaltMovement = function() end,
                MoveRecord = function() end,
            },
            AnimationScenes = {
                Interrupt = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_AtHome.lua")
        PNC.HomeDutyService = { Internal = {} }
        T.load("ProjectHoomans", "server", "PNC/Production/HomeDutyService/PNC_HomeDutyService_Core.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/HomeDutyService/PNC_HomeDutyService_Queries.lua")
        PNC.HomeDutyService.SendHome = function()
            sendHomeCalls = sendHomeCalls + 1
            return true, "RETURNING_HOME"
        end
        local ThreatGuard = T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua")

        -- ---------------------------------------------------------------------------
        -- 1. Stockpile built -> SetAtHome + normalize preserve homeZoneId -> NO Returning Home loop!
        -- ---------------------------------------------------------------------------
        local colonist = {
            id = "colonist-def-1",
            alive = true,
            attackType = "auto",
            x = 110, y = 110, z = 0,
            runtime = { homeBaseId = "base-1" },
        }
        local base = PNC.BaseService.Get("base-1")
        -- Non-slot zone anchor (just like ZoneInteriorPoint fallback or OnTravelFailed)
        local okHome = PNC.HomeDutyService.Internal.SetAtHome(colonist, base, {
            x = 110, y = 110, z = 0, radius = 3, homeZoneId = "zone:base-1",
        })
        T.equal(okHome, true, "SetAtHome succeeds")
        T.equal(colonist.orderSpec.homeZoneId, "zone:base-1",
            "BehaviorAtHome.normalize preserves homeZoneId after SetAtHome")
        T.equal(PNC.HomeDutyService.Internal.HomeAnchorInZone(colonist, base), true,
            "HomeAnchorInZone stays true even when a stockpile exists")
        local ensOk, ensState = PNC.HomeDutyService.EnsureHomeAnchor(colonist, "base-1", "idle")
        T.equal(ensOk, true, "EnsureHomeAnchor accepts valid home anchor")
        T.equal(ensState, "AT_HOME", "EnsureHomeAnchor stays AT_HOME instead of flashing RETURNING_HOME")
        T.equal(sendHomeCalls, 0, "zero spurious SendHome calls when already at home with stockpile")

        -- ---------------------------------------------------------------------------
        -- 2. colony_home with 1-tile interior slot engages enemy 8 tiles away & enemy inside base 20 tiles away
        -- ---------------------------------------------------------------------------
        colonist.orderSpec = normalizers.colony_home(colonist, {
            kind = "colony_home", baseId = "base-1", x = 110, y = 110, z = 0,
            radius = 1, hasSlot = true, homeZoneId = "zone:base-1",
        })
        local ctx = ThreatGuard.Internal.ResolveContext(colonist)
        T.truthy(ctx ~= nil, "colony_home resolves ThreatGuard context")
        T.equal(ctx.radius, 12, "colony_home uses COLONY_HOME_ENGAGE_RADIUS (12), NOT 1-tile slot radius")
        T.equal(ctx.baseId, "base-1", "colony_home ThreatGuard context attaches baseId")

        -- Enemy 8 tiles away (would have failed 1-tile and 3-tile leash before fix!)
        local nearEnemy = {
            kind = "zombie", zombieId = 501, x = 118, y = 110, z = 0,
            visible = true, threatening = true,
        }
        T.equal(ThreatGuard.Internal.IsThreat(nearEnemy, ctx), true,
            "enemy 8 tiles away on base is eligible threat")

        -- Enemy 22 tiles away, still inside base zone (100..140)
        local farBaseEnemy = {
            kind = "zombie", zombieId = 502, x = 132, y = 110, z = 0,
            visible = true, threatening = true,
        }
        T.equal(ThreatGuard.Internal.IsThreat(farBaseEnemy, ctx), true,
            "enemy 22 tiles away inside base zone is eligible via IsWithinHome")

        -- Engage through ThreatGuard.Tick!
        spatialZombies = { { id = 501 } }
        activeTarget = nearEnemy
        T.equal(ThreatGuard.Tick(colonist, {}, now), true,
            "idle colonist at base immediately engages enemy 8 tiles away")
        T.equal(colonist.activeBehavior, "CombatGuard:engaged",
            "colonist enters CombatGuard:engaged")
        T.equal(engagements, 1, "shared combat engagement pipeline invoked")

        -- EnsureHomeAnchor MUST NOT fire SendHome while combat/ThreatGuard is active!
        colonist.x = 142 -- stepped 2 tiles outside base edge while fighting
        local combatEnsOk, combatEnsReason = PNC.HomeDutyService.EnsureHomeAnchor(
            colonist, "base-1", "idle_home_anchor")
        T.equal(combatEnsOk, false, "EnsureHomeAnchor yields while ThreatGuard active")
        T.equal(combatEnsReason, "COMBAT_ACTIVE", "reports COMBAT_ACTIVE")
        T.equal(sendHomeCalls, 0, "combat active blocks spurious SendHome")

        -- ---------------------------------------------------------------------------
        -- 3. Local return_home travel near/inside base enters unified ThreatGuard defense
        -- ---------------------------------------------------------------------------
        local returningColonist = {
            id = "colonist-ret-2",
            alive = true,
            attackType = "auto",
            x = 108, y = 108, z = 0,
            runtime = {},
            orderSpec = { kind = "travel", journeyId = "j-home-1" },
            travel = {
                journeyId = "j-home-1",
                state = "en_route",
                destination = { x = 110, y = 110, z = 0 },
                metadata = { purpose = "return_home", baseId = "base-1" },
            },
        }
        local retCtx = ThreatGuard.Internal.ResolveContext(returningColonist)
        T.truthy(retCtx ~= nil and retCtx.source == "return_home",
            "local return_home travel near base is admitted into unified ThreatGuard")
        T.equal(ThreatGuard.Tick(returningColonist, {}, now), true,
            "returning colonist near base immediately defends against enemy on base")
        T.equal(engagements, 2, "returning colonist engages through unified combat pipeline")

        -- ---------------------------------------------------------------------------
        -- 4. Performance: SpatialIndex 0-zombie fast-path + O(1) idle throttle + 0ms urgent wakeup
        -- ---------------------------------------------------------------------------
        local calmColonist = {
            id = "colonist-calm-3",
            alive = true,
            attackType = "auto",
            x = 112, y = 112, z = 0,
            runtime = {},
            orderSpec = normalizers.colony_home(colonist, {
                kind = "colony_home", baseId = "base-1", x = 112, y = 112, z = 0,
                radius = 1, hasSlot = true, homeZoneId = "zone:base-1",
            }),
        }
        spatialZombies = {}
        activeTarget = nil
        local immBefore, proxBefore = immediateZombieScans, proximityZombieScans
        T.equal(ThreatGuard.Tick(calmColonist, {}, now), false, "no threat in calm base")
        T.equal(immediateZombieScans, immBefore,
            "SpatialIndex 0-zombie fast-path skips ResolveImmediateZombieThreat")
        T.equal(proximityZombieScans, proxBefore,
            "SpatialIndex 0-zombie fast-path skips FindProximityZombieAlert")
        T.truthy((calmColonist.runtime.threatGuardNextScanAt or 0) >= now + 350,
            "nextScanAt scheduled with per-NPC stagger")

        -- Next tick inside throttle window: O(1) fast-out without re-scanning
        local queriesBefore = immediateZombieScans + proximityZombieScans
        T.equal(ThreatGuard.Tick(calmColonist, {}, now + 50), false,
            "idle tick inside scan throttle returns false in O(1)")
        T.equal(immediateZombieScans + proximityZombieScans, queriesBefore,
            "zero zombie scans inside throttle window")

        -- Urgent zombieAttacker wakes IMMEDIATELY (0ms) even inside throttle window!
        calmColonist.runtime.zombieAttacker = { zombieId = 501, observedAt = now + 55 }
        activeTarget = nearEnemy
        T.equal(ThreatGuard.Tick(calmColonist, {}, now + 55), true,
            "urgent zombieAttacker bypasses scan throttle with 0ms latency")
        T.equal(engagements, 3, "urgent threat immediately enters combat")
    end)

    T.test("body_factory_zombie_none", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")

        local owned = 0
        local fallbackRecord
        local primaryCalls = 0
        local primaryArgs
        local fallbackCalls = 0
        local primaryResult
        local fallbackBody
        local spawnsDisabled = true
        local nowMs = 100

        -- Kahlua throws when Lua indexes a member the exposer does not publish, and
        -- the engine dumps a stack trace for every caught Java exception. Model that
        -- strictly so the factory can never regress into touching an unexposed member.
        -- Applied values are recorded outside the body so the test never indexes a
        -- member the strict metatable would reject.
        local function makeBody()
            local record = {}
            local body = {
                modData = {},
                getModData = function(self) return self.modData end,
                isGodMod = function() return record.godMod == true end,
                setGodMod = function(_, value) record.godMod = value end,
                setHealth = function(_, value) record.health = value end,
                setFemaleEtc = function(_, value) record.female = value end,
                setSceneCulled = function(_, value) record.sceneCulled = value == true end,
                dressInPersistentOutfit = function(_, outfit)
                    record.carrierOutfit = outfit
                    record.outfitID = 424242
                end,
                getPersistentOutfitID = function() return record.outfitID or 0 end,
            }
            setmetatable(body, {
                __index = function(_, key)
                    error("attempted index of non-table: " .. tostring(key))
                end,
                __newindex = function(_, key)
                    error("attempted index of non-table (write): " .. tostring(key))
                end,
            })
            return body, record
        end

        PNC = {
            Core = {
                Now = function() return nowMs end,
                LogInfo = function() end,
                LogWarn = function() end,
                LogDebug = function() end,
                IsManagedNPCBody = function() return false end,
            },
            Const = { BODY_FACTORY_ALLOW_FALLBACK = true },
            Compatibility = {
                ActorOwnership = {
                    MarkHoomansOwned = function()
                        owned = owned + 1
                        return true
                    end,
                },
            },
        }

        addZombiesInOutfit = function(...)
            primaryCalls = primaryCalls + 1
            primaryArgs = { ... }
            return primaryResult
        end

        createZombie = function()
            fallbackCalls = fallbackCalls + 1
            return fallbackBody
        end

        IsoWorld = { getZombiesDisabled = function() return spawnsDisabled end }
        IsoDirections = { getRandom = function() return "S" end }

        T.load(SHARED
            .. "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_BodyFactory.lua")

        local Lifecycle = PNC.BodyLifecycle
        local Internal = Lifecycle.Internal
        Lifecycle.PreclaimLiveBody = function()
            error("factory must leave lease stamping to materialization")
        end
        PNC.LiveBodyControl = {
            EnforceManagedSafety = function()
                error("factory must leave managed safety to materialization")
            end,
        }
        local position = { x = 10, y = 20, z = 0 }

        T.truthy(Lifecycle.AreZombieSpawnsDisabled(),
            "zombie spawn gate was not detected")

        -- Primary factory yields no body because zombie creation is disabled. The
        -- verified carrier fallback still creates a usable NPC shell.
        primaryResult = { size = function() return 0 end }
        fallbackBody, fallbackRecord = makeBody()
        local zombie, factory = Lifecycle.SpawnLiveBody(
            { id = "npc_1", isFemale = true }, position, "test_disabled")
        T.truthy(zombie, "verified fallback produced no body")
        T.equal(factory, "createZombie", "fallback factory was not reported")
        T.equal(primaryCalls, 1, "primary factory was not attempted first")
        T.equal(primaryArgs[11], false,
            "primary factory requested an invulnerable body")
        T.equal(fallbackCalls, 1, "fallback factory call count")
        T.equal(fallbackRecord.carrierOutfit, "PNCShellCarrier",
            "fallback body did not receive the durable carrier outfit")
        T.equal(fallbackRecord.godMod, false,
            "fallback body retained engine invulnerability")
        T.equal(fallbackRecord.health, 1,
            "fallback body health does not match the shell")
        T.equal(fallbackRecord.sceneCulled, true,
            "fallback body was exposed to the renderer before configuration")
        T.equal(fallbackRecord.female, true,
            "fallback body gender hint was not applied")
        T.equal(owned, 1, "fallback body was not marked as owned")
        T.equal(fallbackBody:getModData().PNC_UUID, nil,
            "factory stamped identity before materialization")
        T.falsy(Internal.SpawnInProgress, "spawn window was left open")

        -- An explicit disable remains available for deployments that want to fail
        -- closed while diagnosing an unavailable engine surface.
        PNC.Const.BODY_FACTORY_ALLOW_FALLBACK = false
        fallbackBody, fallbackRecord = makeBody()
        zombie, factory = Lifecycle.SpawnLiveBody(
            { id = "npc_1_opt_in", isFemale = true }, position, "test_opt_in")
        T.falsy(zombie, "disabled fallback produced a body")
        T.equal(factory, "spawn_disabled_no_factory",
            "disabled fallback did not report the disabled-world reason")
        T.equal(fallbackCalls, 1, "disabled fallback was not blocked")
        T.equal(owned, 1, "disabled fallback body was marked as owned")
        T.falsy(Internal.SpawnInProgress, "spawn window was left open")
        T.equal(Lifecycle.BodyFactory.lastFactory, "createZombie",
            "last factory was not recorded")

        -- Primary factory succeeds: no fallback, no extra cost.
        primaryResult = {
            size = function() return 1 end,
            get = function() return fallbackBody end,
        }
        fallbackBody, fallbackRecord = makeBody()
        zombie, factory = Lifecycle.SpawnLiveBody(
            { id = "npc_2" }, position, "test_primary")
        T.equal(factory, "addZombiesInOutfit", "primary factory was not preferred")
        T.equal(fallbackCalls, 1, "fallback ran even though the primary succeeded")
        T.equal(fallbackBody:getModData().PNC_UUID, nil,
            "primary factory stamped identity before materialization")
        T.equal(fallbackRecord.female, nil,
            "primary bodies must not be re-configured by the factory")
        T.equal(fallbackRecord.sceneCulled, true,
            "primary body was exposed to the renderer before configuration")
        T.truthy(Lifecycle.ReleaseInitialBodyRender(fallbackBody),
            "render gate could not be released")
        T.equal(fallbackRecord.sceneCulled, false,
            "render gate did not release the configured body")

        -- Both factories fail: a typed reason must be returned, and the spawn window
        -- must still close so the next spawn is not rejected as re-entrant.
        primaryResult = { size = function() return 0 end }
        fallbackBody = nil
        zombie, factory = Lifecycle.SpawnLiveBody({ id = "npc_3" }, position, "test_fail")
        T.falsy(zombie, "exhausted factories produced a body")
        T.equal(factory, "spawn_disabled_no_factory",
            "disabled-world failure reason was not reported")
        T.falsy(Internal.SpawnInProgress, "spawn window was left open after failure")

        -- The spawn gate is cached for a short window; advance past it before changing
        -- the configuration so the factory sees the new value.
        spawnsDisabled = false
        nowMs = nowMs + 2000
        primaryResult = nil
        zombie, factory = Lifecycle.SpawnLiveBody({ id = "npc_4" }, position, "test_no_factory")
        T.falsy(zombie, "missing factories produced a body")
        T.equal(factory, "spawn_returned_no_body",
            "enabled-world failure reason was not reported")

        -- Re-entrancy guard: an OnZombieCreate that reached back into the factory must
        -- never recurse.
        Internal.SpawnInProgress = true
        zombie, factory = Lifecycle.SpawnLiveBody({ id = "npc_5" }, position, "test_reentrant")
        T.falsy(zombie, "re-entrant spawn produced a body")
        T.equal(factory, "spawn_reentrant", "re-entrant spawn reason")
        Internal.SpawnInProgress = false
    end)

    T.test("client_native_firearm_effects", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        local muzzleCalls = 0
        local ballisticsUpdates = 0
        local weaponStateCalls = 0
        local tracerCalls = {}
        local currentUseWeapon
        local animationReadinessProbes = 0

        local nativeManager = {
            startMuzzleFlash = function(_, body, lightMode)
                T.truthy(body, "native muzzle flash lost the firing body")
                T.equal(lightMode, 1, "native muzzle flash used the wrong mode")
                muzzleCalls = muzzleCalls + 1
            end,
        }

        local nativeTracer = {
            addEffect = function(_, body, range, x, y, z)
                T.truthy(body, "native tracer lost the firing body")
                T.truthy(range > 0, "native tracer range was not resolved")
                tracerCalls[#tracerCalls + 1] = { x = x, y = y, z = z }
                return {}
            end,
        }

        zombie = {
            EffectsManager = {
                getInstance = function() return nativeManager end,
            },
            iso = {
                objects = {
                    IsoBulletTracerEffects = {
                        getInstance = function() return nativeTracer end,
                    },
                },
            },
        }

        local weapon = {
            isAimedFirearm = function() return true end,
            getFullType = function() return "ExampleMod.CustomCarbine" end,
            getMuzzleFlashModelKey = function() return "MuzzleFlash" end,
            getAmmoType = function() return "Base.Bullet" end,
            getMaxRange = function(_, body)
                T.truthy(body, "weapon range was not evaluated against the firing body")
                return 18
            end,
            getProjectileCount = function() return 3 end,
            getProjectileSpread = function() return 2 end,
            getSwingSound = function() return nil end,
            getSoundGain = function() return 1 end,
        }

        local controller
        local body = {
            getPrimaryHandItem = function() return weapon end,
            getUseHandWeapon = function() return currentUseWeapon end,
            setUseHandWeapon = function(_, value)
                currentUseWeapon = value
                weaponStateCalls = weaponStateCalls + 1
            end,
            getAttackingWeapon = function() return currentUseWeapon end,
            updateBallistics = function()
                ballisticsUpdates = ballisticsUpdates + 1
                controller = {}
            end,
            getBallisticsController = function() return controller end,
            getAnimationPlayer = function()
                return {
                    isReady = function()
                        animationReadinessProbes = animationReadinessProbes + 1
                        error("AnimationPlayer:isReady must not be called from Kahlua")
                    end,
                }
            end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getEmitter = function() return nil end,
        }

        PNC = {
            Core = {
                Now = function() return 100 end,
                Log = function() end,
            },
            Network = {
                FindZombieByOnlineID = function() return body end,
            },
        }

        local Effects = T.load(
            "ProjectHoomans",
            "client",
            "PNC/PNC_ClientFirearmEffects.lua"
        )

        local payload = {
            shotId = "custom-weapon-shot-1",
            shooterOnlineID = 22,
            weaponFullType = "ExampleMod.CustomCarbine",
            sx = 10,
            sy = 10,
            sz = 0,
            tx = 20,
            ty = 10,
            tz = 1,
            maxRange = 18,
            projectileCount = 3,
            projectileSpread = 2,
        }

        T.truthy(Effects.Play(payload), "weapon-agnostic native effects did not play")
        T.equal(muzzleCalls, 1, "native muzzle flash was not used")
        T.equal(ballisticsUpdates, 1, "native ballistics was not refreshed")
        T.equal(#tracerCalls, 3, "weapon projectile count was not honored")
        T.equal(currentUseWeapon, nil, "temporary native weapon state was not restored")
        T.equal(weaponStateCalls, 2, "native weapon state was not scoped")
        T.equal(#Effects.ActiveLights, 0, "fallback light was spawned beside native flash")
        T.equal(#Effects.ActiveTracers, 0, "fallback tracer was spawned beside native tracer")
        T.equal(animationReadinessProbes, 0, "Kahlua probed opaque AnimationPlayer userdata")

        local capabilities = Effects.GetNativeCapabilities(body, payload)
        T.truthy(capabilities.effectsManager, "native effects manager was not detected")
        T.truthy(capabilities.bulletTracerEffects, "native tracer service was not detected")
        T.truthy(capabilities.aimedFirearm, "custom firearm was rejected as a firearm")
        T.equal(animationReadinessProbes, 0, "capability inspection probed opaque AnimationPlayer userdata")

        T.falsy(Effects.Play(payload), "duplicate firearm shot was replayed")
        T.equal(#tracerCalls, 3, "duplicate shot created additional native tracers")

        weapon.getProjectileCount = function() return 32 end
        payload.shotId = "custom-weapon-visual-budget"
        T.truthy(Effects.Play(payload), "high-count native shot plays")
        T.equal(#tracerCalls, 8, "native visual work is capped at five tracers per shot")
    end)

    T.test("client_zombie_kill_reporting", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
        })

        local handlers = {}
        local sent = {}

        Events = {
            OnWeaponHitCharacter = {
                Add = function(handler) handlers.hit = handler end,
            },
            OnZombieDead = {
                Add = function(handler) handlers.dead = handler end,
            },
            OnClientCommand = {
                Add = function(handler) handlers.command = handler end,
            },
        }

        local player = {
            kind = "player",
            getOnlineID = function() return 7 end,
            getPlayerNum = function() return 0 end,
            isLocalPlayer = function() return true end,
            getUsername = function() return "tester" end,
            getZombieKills = function() return 12 end,
        }
        local zombie = {
            kind = "zombie",
            getOnlineID = function() return 42 end,
            getPersistentOutfitID = function() return 99 end,
            getAttackedBy = function() return player end,
            isDead = function() return true end,
            isOnKillDone = function() return true end,
        }

        isClient = function() return true end
        isServer = function() return false end
        instanceof = function(value, className)
            return (className == "IsoPlayer" and value.kind == "player")
                or (className == "IsoZombie" and value.kind == "zombie")
        end
        getPlayer = function() return player end
        getSpecificPlayer = function() return player end
        getTimeInMillis = function() return 1000 end
        sendClientCommand = function(receivedPlayer, module, command, args)
            sent[#sent + 1] = {
                player = receivedPlayer,
                module = module,
                command = command,
                args = args,
            }
        end

        PsychopatzCore = {}
        local Detector = require
            "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector"
        T.truthy(Detector.RegisterConsumer("retirement_test", {}),
            "core detector installs without any Hoomans client consumer")
        T.truthy(handlers.hit, "core detector owns the client hit observer")
        T.truthy(handlers.dead, "core detector owns the zombie death observer")

        handlers.hit(player, zombie, {}, 1)
        T.equal(#sent, 0, "client hit observation does not send a kill report")
        handlers.dead(zombie)
        T.equal(#sent, 1, "pure client sends the authoritative death report")
        T.equal(sent[1].player, player, "kill report uses the local player sender")
        T.equal(sent[1].module, "PsychopatzCore",
            "kill report uses the core command module")
        T.equal(sent[1].command, "ZombieKillReport",
            "kill report uses the core detector command")
        T.equal(sent[1].args.zombieOnlineID, 42,
            "kill report carries the zombie online ID")
        T.equal(sent[1].args.bodyInstanceID, 99,
            "kill report carries the body identity")
        T.equal(sent[1].args.nativeZombieKills, 12,
            "kill report carries the native kill counter")

        isServer = function() return true end
        handlers.dead(zombie)
        T.equal(#sent, 1,
            "SP/listen authority path does not duplicate the client report")

        isServer = function() return false end
        zombie.getAttackedBy = function() return nil end
        Detector.ClientKillReports = {}
        handlers.hit(player, zombie, {}, 1)
        handlers.dead(zombie)
        T.equal(#sent, 2,
            "MP reports a kill when replicated attackedBy is unavailable")
        T.equal(sent[2].args.killerOnlineID, 7,
            "MP fallback uses the player from the weapon-hit event")
    end)

    T.test("client_zombie_reaction_replica", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "Networking/PNC_ClientCombatCommands.lua"

        local now = 1000
        local handlers = {}
        local applied = 0
        local pumped = 0
        local target = {}
        local attacker = {}

        PNC = {
            Const = {
                CMD_ZOMBIE_REACTION = "zombie_reaction",
                CMD_ZOMBIE_BITE = "zombie_bite",
                CMD_FIREARM_SHOT = "firearm_shot",
            },
            Core = {
                Now = function() return now end,
            },
            Network = {
                ClientState = {},
                FindZombieByOnlineID = function(id)
                    if id == 11 then return target end
                    if id == 22 then return attacker end
                    return nil
                end,
            },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, callback)
                        handlers[command] = callback
                    end,
                },
            },
            CombatZombieReaction = {
                ApplyReplicatedHit = function(source, victim)
                    T.truthy(source == attacker and victim == target,
                        "replicated reaction resolved the wrong bodies")
                    applied = applied + 1
                    return true
                end,
                Pump = function(victim)
                    T.truthy(victim == target,
                        "client reaction pump lost its target body")
                    pumped = pumped + 1
                    return false
                end,
            },
        }

        T.load(FILE)

        T.truthy(handlers.zombie_reaction,
            "zombie reaction command was not registered")
        handlers.zombie_reaction({
            targetOnlineID = 11,
            attackerOnlineID = 22,
        })
        T.truthy(applied == 1,
            "replicated zombie reaction was not applied")
        T.truthy(PNC.Client.ZombieReactionReplicas["11"] ~= nil,
            "client did not retain the reaction release lease")

        PNC.Client.PumpCombatReplicas()
        T.truthy(pumped == 1,
            "client combat tick did not pump zombie reaction release")
        T.truthy(PNC.Client.ZombieReactionReplicas["11"] == nil,
            "completed client reaction lease was not removed")
        T.truthy(
            PNC.Client.Internal.PumpBiteReplicas
                == PNC.Client.PumpCombatReplicas,
            "legacy combat-pump alias no longer points at the unified pump"
        )
    end)

    T.test("client_zombie_stimulus", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "client",
            "PNC/PresenceSync/PNC_ClientZombieStimulus.lua"
        )

        local now = 1000
        local queryCalls = 0

        local function makeEvent()
            local handlers = {}
            return {
                Add = function(handler)
                    handlers[#handlers + 1] = handler
                end,
                Remove = function(handler)
                    for index = #handlers, 1, -1 do
                        if handlers[index] == handler then
                            table.remove(handlers, index)
                        end
                    end
                end,
                Fire = function(...)
                    for index = 1, #handlers do
                        handlers[index](...)
                    end
                end,
            }
        end

        local function makeZombie()
            local zombie = {
                x = 10.8,
                y = 20.2,
                z = 0,
                useless = true,
            }
            function zombie:getX() return self.x end
            function zombie:getY() return self.y end
            function zombie:getZ() return self.z end
            function zombie:isRemoteZombie() return false end
            function zombie:isDead() return false end
            function zombie:isUseless() return self.useless end
            function zombie:setUseless(value) self.useless = value end
            return zombie
        end

        PNC = {
            ClientPresenceSync = { Internal = {} },
            Const = { ZOMBIE_NPC_STIMULUS_PROBE_MS = 250 },
            Core = { Now = function() return now end },
            PerformanceScalingDiagnostics = { Increment = function() end },
        }

        Events = {
            OnWorldSound = makeEvent(),
            OnZombieUpdate = makeEvent(),
            OnResetLua = makeEvent(),
        }

        WorldSoundManager = {
            instance = {
                getHearingMultiplier = function() return 1 end,
                getBiggestSoundZomb = function()
                    queryCalls = queryCalls + 1
                    return io.tmpfile()
                end,
            },
        }

        isClient = function() return true end
        T.load(FILE)

        -- OnWorldSound carries primitive data for both local sounds and sounds
        -- reconstructed from a multiplayer WorldSoundPacket. The probe must use it
        -- instead of indexing Build 42's opaque ResultBiggestSound userdata.
        Events.OnWorldSound.Fire(10, 20, 0, 72, 1, nil)
        local zombie = makeZombie()
        local observation = PNC.ClientPresenceSync.Internal
            .GetClientZombieSoundObservation(zombie, now)
        T.truthy(observation.available, "world-sound mirror was unavailable")
        T.truthy(observation.found, "world-sound mirror missed the sound")
        T.equal(observation.x, 10, "world-sound mirror stored the wrong X")
        T.equal(queryCalls, 0, "event-backed probe called the opaque-result API")
        T.truthy(
            PNC.ClientPresenceSync.Internal.OnClientZombieStimulusUpdate(zombie),
            "sound did not reactivate the useless zombie"
        )
        T.falsy(zombie.useless, "sound probe left the zombie useless")

        -- Compatibility fallback: a Java ResultBiggestSound is userdata, not a Lua
        -- table. It must be treated as unavailable without attempting result.sound.
        now = 2000
        Events = {
            OnZombieUpdate = makeEvent(),
            OnResetLua = makeEvent(),
        }
        T.load(FILE)
        local fallbackZombie = makeZombie()
        local fallbackObservation = PNC.ClientPresenceSync.Internal
            .GetClientZombieSoundObservation(fallbackZombie, now)
        T.falsy(
            fallbackObservation.available,
            "opaque Java result was reported as a readable Lua result"
        )
        T.falsy(
            fallbackObservation.found,
            "opaque Java result falsely reactivated a zombie"
        )
        T.equal(queryCalls, 1, "opaque-result compatibility fallback was skipped")
    end)

    T.test("combat_audio", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function item(fullType, swing, impact, zombieHit)
            return {
                IsWeapon = function() return true end,
                getFullType = function() return fullType end,
                getSwingSound = function() return swing end,
                getImpactSound = function() return impact end,
                getZombieHitSound = function() return zombieHit end,
            }
        end

        PNC = {
            Core = {},
            Equipment = {
                Internal = {
                    buildWeaponDescriptor = function(fullType)
                        return {
                            hasUsableFirearm = string.find(
                                tostring(fullType or ""),
                                "Pistol",
                                1,
                                true
                            ) ~= nil,
                        }
                    end,
                },
            },
            Combat = {},
        }

        T.load(ROOT .. "Combat/PNC_Combat.lua")
        T.load(ROOT .. "Combat/PNC_Combat_Audio.lua")

        local Internal = PNC.Combat.Internal
        local axeRecord = { equipment = { primaryFullType = "Base.Axe" } }
        local knifeRecord = { equipment = { primaryFullType = "Base.HuntingKnife" } }
        local firearmRecord = { equipment = { primaryFullType = "Base.TestPistol" } }
        local axe = item("Base.Axe", "AxeSwing", "AxeImpact", "AxeZombieHit")
        local knife = item("Base.HuntingKnife", "KnifeSwing", "KnifeImpact", "KnifeZombieHit")
        local firearm = item("Base.TestPistol", "Gunshot", "GunImpact", "GunZombieHit")

        local axeAudio = Internal.resolveMeleeAudio(
            axeRecord,
            axe,
            { primaryType = "twohanded", hasUsableFirearm = false },
            "melee",
            "PNC_Attack2H1"
        )
        T.equal(axeAudio.swingSound, "AxeSwing", "melee swing sound comes from weapon")
        T.equal(axeAudio.voiceSuffix, "MeleeAttack", "blunt melee uses attack voice")
        T.equal(axeAudio.impactSound, "AxeImpact", "player impact uses weapon impact sound")
        T.equal(axeAudio.zombieHitSound, "AxeZombieHit", "zombie impact uses zombie hit sound")

        local knifeAudio = Internal.resolveMeleeAudio(
            knifeRecord,
            knife,
            { primaryType = "onehanded", hasUsableFirearm = false },
            "melee",
            "PNC_AttackKnife"
        )
        T.equal(knifeAudio.voiceSuffix, "MeleeStab", "knife uses stab voice")
        T.equal(knifeAudio.swingSound, "KnifeSwing", "knife keeps its swing sound")

        local firearmAudio = Internal.resolveMeleeAudio(
            firearmRecord,
            firearm,
            { primaryType = "onehanded", hasUsableFirearm = true },
            "melee",
            "PNC_AttackBareHands1"
        )
        T.equal(firearmAudio.swingSound, nil, "firearm has no melee swing sound")
        T.equal(firearmAudio.impactSound, nil, "firearm has no melee impact sound")
        T.equal(firearmAudio.voiceSuffix, "MeleeAttack", "firearm fallback still has melee voice")

        local firearmGroundAudio = Internal.resolveMeleeAudio(
            firearmRecord,
            firearm,
            { primaryType = "onehanded", hasUsableFirearm = true },
            "ground",
            "PNC_Attack2HStamp"
        )
        T.equal(firearmGroundAudio.swingSound, "AttackStomp",
            "firearm ground fallback keeps safe stomp sound")
        T.equal(firearmGroundAudio.voiceSuffix, "MeleeStomp",
            "firearm ground fallback keeps stomp voice")

        local action = { attackType = "melee", audio = axeAudio }
        local attackRecord = { runtime = {} }
        T.truthy(
            Internal.commitMeleeImpactAudio(
                attackRecord,
                action,
                { kind = "zombie" }
            ),
            "successful zombie hit commits impact audio"
        )
        T.equal(action.audio.hitSound, "AxeZombieHit", "zombie hit selects zombie sound")
        T.falsy(
            Internal.commitMeleeImpactAudio(
                attackRecord,
                action,
                { kind = "zombie" }
            ),
            "repeated hit pump does not commit impact twice"
        )

        local shoveAudio = Internal.resolveMeleeAudio(
            {},
            nil,
            nil,
            "shove",
            "PNC_Shove"
        )
        T.equal(shoveAudio.swingSound, "AttackShove", "shove keeps shove sound")
        T.equal(shoveAudio.voiceSuffix, "MeleeAttack", "shove uses melee voice")
    end)

    T.test("combat_behavior_tactics", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Combat.lua")
        local ENGAGEMENT_FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")

        local calls = {}
        local mode = "melee"
        local preMoved = false
        local preAction = "shove"
        local rangedReason = "friendly_fire_risk"
        local reloadPressure = false

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogRecordDebug = function() end,
            },
            Const = {
                MELEE_RANGE = 1.3,
                RANGED_RANGE = 8.5,
                RANGED_MIN_STANDOFF = 2.2,
                COMBAT_BLOCK_LOG_REPEAT_MS = 5000,
            },
            Combat = {
                Internal = {
                    ATTACK_TIMINGS = {
                        ranged = { duration = 620 },
                    },
                },
                PumpAttackAction = function() return false, "no_attack" end,
                TryShove = function()
                    calls[#calls + 1] = "shove"
                    return true, "pressure_shove"
                end,
                TryMelee = function()
                    calls[#calls + 1] = "melee"
                    return true, "melee_attack_started"
                end,
                TryRanged = function()
                    calls[#calls + 1] = "ranged"
                    return false, rangedReason
                end,
                FaceTarget = function() calls[#calls + 1] = "face" end,
                CancelAttackAction = function(record)
                    calls[#calls + 1] = "cancel_reload"
                    record.runtime.attackAction = nil
                    return true
                end,
            },
            Equipment = {
                Describe = function()
                    return {
                        combatModeResolved = mode,
                        weaponStatus = mode .. "_ready",
                        hasWeapon = true,
                    }
                end,
                ActivateMeleeFallback = function(_, _, reason)
                    calls[#calls + 1] = "fallback:" .. tostring(reason)
                    return true, "switched_to_melee"
                end,
                ApplyCombatState = function() end,
            },
            CombatTactics = {
                PreAttackDecision = function()
                    calls[#calls + 1] = "pre"
                    return preMoved, preMoved and "melee_pressure_retreat"
                        or (preAction == "shove" and "pressure_shove" or nil),
                        preAction
                end,
                MaintainRangedSpacing = function()
                    calls[#calls + 1] = "spacing"
                    return false
                end,
                TryReposition = function(_, _, _, _, reason)
                    calls[#calls + 1] = "reposition:" .. tostring(reason)
                    return reason == "friendly_fire_risk", "clearing_fire_lane"
                end,
                ClearRetreatState = function() end,
                ShouldInterruptReload = function()
                    return reloadPressure, "reload_interrupted_by_pressure"
                end,
            },
            BehaviorCommon = {
                HaltMovement = function() calls[#calls + 1] = "hold" end,
                SetCombatDebug = function(record, _, reason)
                    record.runtime.combatBlockReason = reason
                end,
                MoveRecord = function() calls[#calls + 1] = "move" end,
                ResolveCombatApproachMode = function(_, preferred) return preferred end,
            },
            PathService = {
                IsTraversalActive = function() return false end,
            },
        }

        T.load(ENGAGEMENT_FILE)
        T.load(FILE)

        local record = {
            id = "fighter",
            runtime = {},
        }
        local target = {
            kind = "zombie",
            zombieId = "z1",
            x = 1,
            y = 0,
            z = 0,
            distSq = 1,
            visible = true,
        }

        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(calls[1], "pre", "tactical decision runs before attacks")
        T.equal(calls[2], "shove", "pressure shove runs before melee strike")
        T.equal(calls[3], "hold", "shove owns movement")
        for i = 1, #calls do
            T.truthy(calls[i] ~= "melee", "normal melee bypassed tactical shove")
        end

        calls = {}
        preMoved = true
        preAction = nil
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(calls[1], "pre", "retreat decision evaluated")
        T.equal(#calls, 1, "retreat prevents attack commitment")

        calls = {}
        preMoved = false
        mode = "ranged"
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(calls[1], "pre", "ranged precheck runs")
        T.equal(calls[2], "hold", "ranged attack holds before spacing")
        T.equal(calls[#calls - 1], "ranged", "ranged attack checks fire lane")
        T.equal(
            calls[#calls],
            "reposition:friendly_fire_risk",
            "blocked fire lane causes strafe request"
        )

        calls = {}
        mode = "mixed"
        target.distSq = 2.25
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.equal(calls[1], "pre", "mixed close-range precheck runs")
        T.equal(calls[2], "fallback:mixed_close",
            "mixed close-range selects the melee lane")
        T.equal(calls[3], "melee",
            "mixed close-range combat commits melee before ranged spacing")
        for i = 1, #calls do
            T.truthy(calls[i] ~= "spacing",
                "mixed melee switch backed away through ranged spacing")
        end

        calls = {}
        target.distSq = 9
        PNC.BehaviorCombat.TickEngage(record, {}, target)
        T.truthy(calls[#calls] == "hold",
            "blocked mixed firearm lane did not commit melee fallback")
        local sawMeleeFallback = false
        for i = 1, #calls do
            if calls[i] == "melee" then sawMeleeFallback = true end
            T.truthy(calls[i] ~= "reposition:friendly_fire_risk",
                "mixed friendly-fire block strafed instead of melee fallback")
        end
        T.truthy(sawMeleeFallback,
            "mixed friendly-fire block never attempted melee fallback")

        calls = {}
        reloadPressure = true
        record.runtime.attackAction = { attackType = "reload" }
        T.equal(
            PNC.BehaviorCombat.TickCommittedAction(record, {}),
            false,
            "unsafe reload releases committed behavior"
        )
        T.equal(calls[1], "cancel_reload", "unsafe reload is cancelled")
        T.equal(record.runtime.attackAction, nil, "cancelled reload state cleared")
    end)

    T.test("combat_commitment", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Combat.lua")

        local handApplications = 0
        local attackPumps = 0
        local movementHolds = 0
        local keepActionActive = true

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogRecordDebug = function() end,
            },
            Const = {},
            Combat = {
                Internal = {
                    ATTACK_TIMINGS = {
                        ranged = { duration = 620 },
                    },
                },
                HasActiveAttack = function()
                    return true
                end,
                PumpAttackAction = function(record)
                    attackPumps = attackPumps + 1
                    if not keepActionActive then
                        record.runtime.attackAction = nil
                        return false, "attack_finished"
                    end
                    return true, "attack_in_progress"
                end,
            },
            Equipment = {
                Describe = function()
                    return {
                        combatModeResolved = "melee",
                        weaponStatus = "equipped_onehanded",
                    }
                end,
                ApplyCombatState = function(_, _, attackMode)
                    T.truthy(attackMode == true,
                        "committed attack attempted to holster its weapon")
                    handApplications = handApplications + 1
                    return true
                end,
            },
            CombatTactics = {},
            BehaviorCommon = {
                HaltMovement = function()
                    movementHolds = movementHolds + 1
                end,
                SetCombatDebug = function() end,
            },
            PathService = {},
        }

        T.load(FILE)

        local record = {
            weaponMode = "melee",
            runtime = {
                attackAction = {
                    finishAt = 1500,
                },
                -- A transiently empty target is the regression case: the committed
                -- action must still finish independently of fresh perception.
                target = nil,
            },
        }

        T.truthy(PNC.BehaviorCombat.TickCommittedAction(record, {}) == true,
            "committed attack did not retain behavior ownership")
        T.truthy(handApplications == 1,
            "committed attack did not maintain combat hands")
        T.truthy(attackPumps == 1,
            "committed attack was not pumped without a fresh target")
        T.truthy(movementHolds == 1,
            "committed attack did not retain its movement hold")

        keepActionActive = false
        record.runtime.attackAction = {
            finishAt = 900,
        }
        T.truthy(PNC.BehaviorCombat.TickCommittedAction(record, {}) == false,
            "finished attack retained behavior ownership")
        T.truthy(record.runtime.attackAction == nil,
            "finished attack was not cleared without a fresh target")
        T.truthy(attackPumps == 2,
            "expired committed attack skipped its finish pump")

        local behaviorSource = T.read(
            "ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership.lua"
        )
        local committedAt = T.truthy(string.find(
            behaviorSource,
            "Combat.TickCommittedAction(record, zombie)",
            1,
            true
        ))
        local treatmentAt = T.truthy(string.find(
            behaviorSource,
            "Treatment.Tick(record, zombie, now)",
            1,
            true
        ))
        T.truthy(committedAt < treatmentAt,
            "self-treatment can preempt a committed attack")
        local guardAt = string.find(
            behaviorSource,
            "ThreatGuard.Tick(record, zombie, now)",
            1,
            true
        )
        local safetyAt = string.find(
            behaviorSource,
            "AnimationScenes.InterruptForSafety(",
            1,
            true
        )
        T.truthy(guardAt and safetyAt and guardAt < safetyAt,
            "passive threat arbitration must precede presentation safety")
    end)

    T.test("combat_defense", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Combat/PNC_Combat_Defense.lua"

        local now = 1000
        local fitness = 2
        local protection = 0
        local nearby = 1
        local randomValues = {}
        local staggerCount = 0
        local nearMissCount = 0
        local broadcastCount = 0

        ZombRand = function()
            return table.remove(randomValues, 1) or 0
        end

        local function makeZombie(x)
            return {
                isDead = function() return false end,
                getX = function() return x end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
        end

        local zombies = {}
        local function refreshZombies()
            zombies = {}
            for i = 1, nearby do
                zombies[i] = makeZombie(0.3 + i * 0.2)
            end
        end

        PNC = {
            Const = {
                NPC_ZOMBIE_DEFENSE_RADIUS = 2.2,
                NPC_ZOMBIE_DEFENSE_FITNESS_BASE = 0.90,
                NPC_ZOMBIE_DEFENSE_FITNESS_STEP = 0.04,
                NPC_ZOMBIE_DEFENSE_FITNESS_TWO_CHANCE = 0.98,
                NPC_ZOMBIE_DEFENSE_HIGH_FITNESS_STEP = 0.0015,
                NPC_ZOMBIE_DEFENSE_CROWD_PENALTY = 0.14,
                NPC_ZOMBIE_DEFENSE_MIN_CROWD_PENALTY = 0.075,
                NPC_ZOMBIE_DEFENSE_PUSH_CHANCE = 0.50,
                NPC_ZOMBIE_DEFENSE_MIN_CHANCE = 0.05,
                NPC_ZOMBIE_DEFENSE_MAX_CHANCE = 0.995,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function() return false end,
            },
            Skills = {
                GetLevel = function(_, skill)
                    T.equal(skill, "Fitness", "defense skill")
                    return fitness
                end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    refreshZombies()
                    return zombies
                end,
            },
            Perception = {
                GetZombieCandidatesAt = function()
                    refreshZombies()
                    return zombies
                end,
            },
            NPCWounds = {
                GetProtection = function(_, _, damageType)
                    T.equal(damageType, "scratch", "damage-specific armor")
                    return protection
                end,
                ChooseZombieAttackPart = function()
                    return { id = "Torso_Upper" }
                end,
                RollZombieAttackType = function()
                    return "scratch"
                end,
            },
            CombatZombieReaction = {
                Start = function(_, target, options)
                    T.truthy(target ~= nil, "stagger target missing")
                    T.equal(options.stagger, true, "stagger option")
                    staggerCount = staggerCount + 1
                    return true
                end,
            },
            CombatTactics = {
                MarkZombieNearMiss = function()
                    nearMissCount = nearMissCount + 1
                end,
            },
            Network = {
                BroadcastZombieReaction = function(target, attacker, options)
                    T.truthy(target ~= nil and attacker ~= nil, "reaction replication target")
                    T.equal(options.kind, "npc_zombie_parry", "reaction replication kind")
                    broadcastCount = broadcastCount + 1
                    return true
                end,
            },
        }

        T.load(FILE)

        local record = {
            id = "defender",
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
        }
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local chance = PNC.CombatDefense.CalculateAvoidChance(
            record,
            body,
            "scratch",
            1,
            { id = "Torso_Upper" }
        )
        T.near(chance, 0.98, 0.00001, "fitness two single-zombie dodge")

        local crowdedChance = PNC.CombatDefense.CalculateAvoidChance(
            record,
            body,
            "scratch",
            4,
            { id = "Torso_Upper" }
        )
        T.truthy(crowdedChance < chance, "four-zombie crowd did not lower dodge")

        protection = 50
        local armoredChance = PNC.CombatDefense.CalculateAvoidChance(
            record,
            body,
            "scratch",
            4,
            { id = "Torso_Upper" }
        )
        T.truthy(armoredChance > crowdedChance, "matching armor did not reduce harm")

        protection = 0
        nearby = 1
        randomValues = { 100, 1000 }
        local avoided, result = PNC.CombatDefense.ResolveZombieAttack(
            record,
            body,
            makeZombie(0.5),
            now
        )
        T.equal(avoided, true, "successful defense roll")
        T.equal(result.nearbyCount, 1, "live nearby count")
        T.equal(result.pushed, true, "failed zombie attack stagger roll")
        T.equal(staggerCount, 1, "stagger dispatched")
        T.equal(broadcastCount, 1, "stagger replicated")
        T.equal(nearMissCount, 1, "reactive kite armed")

        fitness = 0
        nearby = 4
        randomValues = { 9999 }
        avoided = PNC.CombatDefense.ResolveZombieAttack(
            record,
            body,
            makeZombie(0.5),
            now + 1
        )
        T.equal(avoided, false, "failed defense roll")
        T.equal(staggerCount, 1, "hit incorrectly staggered attacker")
        T.equal(broadcastCount, 1, "hit incorrectly replicated stagger")
        T.equal(nearMissCount, 1, "hit incorrectly armed near-miss kite")
    end)

    T.test("combat_disengage", function()
        -- uses shared kernel T
        local appliedMode
        PNC = {
            Core = { Now = function() return 1000 end },
            Const = {},
            PathService = {},
            NavigationRouter = {},
            Combat = { HasActiveAttack = function(record)
                return record.runtime.attackAction ~= nil
            end },
            Equipment = {
                Describe = function() return { combatModeResolved = "melee",
                    weaponStatus = "equipped" } end,
                ApplyCombatState = function(_, _, attackMode)
                    appliedMode = attackMode
                    return true
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Common.lua")
        local Common = PNC.BehaviorCommon
        local body = {}
        local record = { id = "npc:1", runtime = {
            target = { kind = "zombie" }, inCombatUntil = 9000,
        } }
        local target = { kind = "zombie", zombieId = 7 }
        T.truthy(Common.SetCombatTarget(record, target, "smoke_test"),
            "combat target setter rejected a valid target")
        T.equal(record.runtime.target, target,
            "combat target setter did not publish the target")
        T.equal(record.runtime.targetSource, "smoke_test",
            "combat target setter did not retain its source")
        Common.ClearCombatTarget(record, "target_lost", body)
        T.equal(record.runtime.target, nil, "disengage clears target")
        T.equal(record.runtime.targetSource, nil,
            "disengage clears the target source")
        T.equal(record.runtime.inCombatUntil, 0, "disengage clears combat lease")
        T.equal(appliedMode, false, "disengage restores non-combat hands")

        record.runtime.attackAction = { finishAt = 1200 }
        record.runtime.inCombatUntil = 9000
        Common.ClearCombatTarget(record, "perception_gap", body)
        T.equal(record.runtime.inCombatUntil, 9000,
            "committed attack retains combat lease")
        T.equal(appliedMode, true, "committed attack retains combat hands")
    end)

    T.test("combat_firearm_melee_guard", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local emittedSounds = {}

        local function item(fullType, sound)
            return {
                IsWeapon = function() return true end,
                getFullType = function() return fullType end,
                getSwingSound = function() return sound end,
            }
        end

        PNC = {
            Core = {},
            Registry = {},
            Perception = {},
            Equipment = {
                DescribeWeapon = function(fullType)
                    local firearm = string.find(
                        tostring(fullType or ""), "Pistol", 1, true) ~= nil
                    return { hasUsableFirearm = firearm }
                end,
                CreateItem = function(fullType)
                    return item(fullType, "melee_swing")
                end,
            },
        }

        T.load(ROOT .. "Combat/PNC_Combat.lua")

        local firearm = item("Base.TestPistol", "firearm_shot")
        local melee = item("Base.HuntingKnife", "melee_swing")
        local zombie = {
            getPrimaryHandItem = function() return firearm end,
            getEmitter = function()
                return {
                    playSound = function(_, sound)
                        emittedSounds[#emittedSounds + 1] = sound
                    end,
                }
            end,
        }

        local firearmRecord = {
            equipment = { primaryFullType = "Base.TestPistol" },
        }
        local resolved = PNC.Combat.Internal.resolveWeaponItem(
            firearmRecord,
            zombie
        )
        T.equal(resolved, firearm, "matching firearm hand item resolves")

        firearmRecord.equipment.primaryFullType = "Base.HuntingKnife"
        resolved = PNC.Combat.Internal.resolveWeaponItem(
            firearmRecord,
            zombie
        )
        T.equal(resolved:getFullType(), "Base.HuntingKnife",
            "stale firearm hand item is rejected after melee switch")

        PNC.Combat.Internal.playAttackSound(zombie, firearmRecord, firearm)
        T.equal(#emittedSounds, 0,
            "firearm cannot emit shot audio through the melee sound path")
        PNC.Combat.Internal.playAttackSound(zombie, firearmRecord, melee)
        T.equal(emittedSounds[1], "melee_swing",
            "melee weapon retains its swing audio")

        firearmRecord.equipment.primaryFullType = nil
        resolved = PNC.Combat.Internal.resolveWeaponItem(firearmRecord, zombie)
        T.equal(resolved, nil, "barehand fallback rejects stale firearm hand item")
    end)
end)

return T.finish("combat_zombies.combat_zombies_alpha")
