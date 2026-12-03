-- Consolidated ProjectHoomans domain test suite: combat_zombies/combat_zombies_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("combat_zombies.combat_zombies_bravo", function()
    T.test("combat_overlay_toggle", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/UI/PNC_Nameplates.lua")

        local writes = {}
        local halos = {}
        local settingsStore
        local nameplateDebugBootHook

        ISUIElement = {}
        function ISUIElement:derive()
            local class = {}
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function ISUIElement:initialise() end
        function ISUIElement:new()
            return setmetatable({}, { __index = self })
        end

        package.preload["ISUI/ISUIElement"] = function() return ISUIElement end
        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function()
            PsychopatzCore = PsychopatzCore or {}
            PsychopatzCore.Settings = {
                Open = function(_, specification)
                    local values = {}
                    for key, value in pairs(specification.defaults or {}) do
                        values[key] = value
                    end
                    settingsStore = {
                        values = values,
                        Set = function(_, key, value)
                            values[key] = value
                            writes[#writes + 1] = { key = key, value = value }
                        end,
                    }
                    return settingsStore
                end,
            }
            return PsychopatzCore.Settings
        end

        local dependencies = {
            "PNC/UI/Nameplates/PNC_NameplatePresentation",
            "PNC/UI/Nameplates/PNC_NameplateFirearmAnchor",
            "PNC/UI/Nameplates/PNC_NameplateDebug",
            "PNC/UI/Nameplates/PNC_NameplateBodies",
            "PNC/UI/Nameplates/PNC_NameplateEntries",
            "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer",
        }
        for _, dependency in ipairs(dependencies) do
            package.preload[dependency] = function() return true end
        end
        local rendererDependencyLoaded = false
        package.preload[
            "PNC/UI/Nameplates/NameplateRenderer/PNC_NameplateRenderer"
        ] = function()
            rendererDependencyLoaded = true
            return true
        end

        PNC = {
            NameplateDebug = {
                DescribeSnapshot = function() return "" end,
            },
            NameplateEntries = {
                Refresh = function() end,
            },
            NameplateRenderer = {
                Render = function() end,
            },
        }
        Events = {
            OnCreatePlayer = { Add = function() end },
            OnGameBoot = { Add = function(callback) nameplateDebugBootHook = callback end },
            OnGameStart = { Add = function() end },
            OnPreUIDraw = { Add = function() end },
            OnResetLua = { Add = function() end },
        }
        getSpecificPlayer = function() return {} end
        getText = function(key) return key end
        HaloTextHelper = {
            addText = function(_, text) halos[#halos + 1] = text end,
        }

        T.load(FILE)
        T.truthy(
            rendererDependencyLoaded,
            "nameplate manager loads the canonical renderer entry"
        )

        T.equal(
            PNC.Nameplates.IsCombatDebugEnabled(),
            false,
            "combat overlay defaults off"
        )
        T.equal(
            PNC.Nameplates.ToggleCombatDebug(),
            true,
            "combat overlay toggles on"
        )
        T.equal(writes[1].key, "showCombatDebug", "combat setting persisted")
        T.equal(writes[1].value, true, "combat enabled persisted")
        T.equal(
            halos[1],
            "UI_PNC_CombatOverlayEnabled",
            "combat enabled feedback"
        )
        T.equal(
            PNC.Nameplates.ToggleCombatDebug(),
            false,
            "combat overlay toggles off"
        )
        T.equal(writes[2].value, false, "combat disabled persisted")
        T.equal(
            halos[2],
            "UI_PNC_CombatOverlayDisabled",
            "combat disabled feedback"
        )
        T.equal(
            PNC.Nameplates.IsAnimationDebugEnabled(),
            false,
            "animation overlay defaults off"
        )
        T.equal(
            PNC.Nameplates.ToggleAnimationDebug(),
            true,
            "animation overlay toggles on"
        )
        T.equal(
            writes[3].key,
            "showAnimationDebug",
            "animation setting persisted"
        )
        T.equal(writes[3].value, true, "animation enabled persisted")
        T.equal(
            halos[3],
            "PNC animation tracks enabled",
            "animation enabled feedback"
        )
        T.equal(
            PNC.Nameplates.ToggleAnimationDebug(),
            false,
            "animation overlay toggles off"
        )
        T.equal(writes[4].value, false, "animation disabled persisted")
        T.equal(
            PNC.Nameplates.IsAnimationSceneDebugEnabled(),
            false,
            "scene overlay defaults off"
        )
        T.equal(
            PNC.Nameplates.ToggleAnimationSceneDebug(),
            true,
            "scene overlay toggles on"
        )
        T.equal(
            writes[5].key,
            "showAnimationSceneDebug",
            "scene overlay setting persisted"
        )
        T.equal(
            halos[5],
            "PNC scene overlay enabled",
            "scene overlay enabled feedback"
        )
        T.equal(
            PNC.Nameplates.ToggleAnimationSceneDebug(),
            false,
            "scene overlay toggles off"
        )
        T.equal(writes[6].value, false,
            "scene overlay disabled persisted")

        T.equal(
            PNC.Nameplates.IsFactionDebugEnabled(),
            false,
            "faction world overlay defaults off"
        )
        T.equal(
            PNC.Nameplates.ToggleFactionDebug(),
            true,
            "faction world overlay toggles on"
        )
        T.equal(writes[7].key, "showFactionDebug",
            "faction overlay setting persisted")
        T.equal(halos[7], "UI_PNC_FactionOverlayEnabled",
            "faction overlay enabled feedback")
        T.equal(
            PNC.Nameplates.ToggleFactionDebug(),
            false,
            "faction world overlay toggles off"
        )
        T.equal(writes[8].value, false,
            "faction overlay disabled persisted")

        T.equal(
            PNC.Nameplates.IsCampDebugEnabled(),
            false,
            "camp facility overlay defaults off"
        )
        T.equal(
            PNC.Nameplates.ToggleOverlay("camp"),
            true,
            "central dispatcher toggles camp facility overlay"
        )
        T.equal(writes[9].key, "showCampDebug",
            "camp facility setting persisted")
        T.equal(writes[9].value, true,
            "camp facility overlay enabled persisted")
        T.equal(halos[9], "UI_PNC_CampOverlayEnabled",
            "camp facility enabled feedback")
        T.equal(
            PNC.Nameplates.GetOverlaySummary(),
            "ON: Camp",
            "central overlay summary lists camp facility overlay"
        )
        T.equal(
            PNC.Nameplates.ToggleCampDebug(),
            false,
            "camp facility overlay toggles off"
        )
        T.equal(writes[10].value, false,
            "camp facility overlay disabled persisted")

        T.equal(
            #PNC.Nameplates.GetOverlayDefinitions(),
            9,
            "all overlay types share one registry"
        )
        T.equal(
            PNC.Nameplates.ToggleOverlay("nameplate_debug"),
            true,
            "canonical nameplate debug overlay toggles on"
        )
        T.equal(
            writes[11].key,
            "showNameplateDebug",
            "nameplate debug setting persisted under canonical key"
        )
        T.equal(
            PNC.Nameplates.IsOverlayEnabled("ai"),
            true,
            "legacy AI overlay id resolves to nameplate debug"
        )
        T.equal(
            PNC.Nameplates.ToggleOverlay("ai"),
            false,
            "legacy AI overlay id toggles canonical setting off"
        )
        T.equal(
            writes[12].key,
            "showNameplateDebug",
            "legacy AI overlay id persists canonical setting"
        )
        T.equal(
            PNC.Nameplates.GetOverlaySummary(),
            "ON: none",
            "central overlay summary reports inactive state"
        )
        T.equal(
            PNC.Nameplates.ToggleOverlay("path"),
            true,
            "central dispatcher toggles path overlay"
        )
        T.equal(
            PNC.Nameplates.IsOverlayEnabled("path"),
            true,
            "central registry reports path overlay state"
        )
        T.equal(
            PNC.Nameplates.GetOverlaySummary(),
            "ON: Paths",
            "central overlay summary lists active type"
        )
        settingsStore.values.showNameplateDebug = false
        settingsStore.values.showAIDebug = true
        nameplateDebugBootHook()
        T.equal(PNC.Nameplates.Settings.showNameplateDebug, true,
            "legacy AI setting migrates to canonical nameplate debug setting")
        T.equal(writes[14].key, "showNameplateDebug",
            "legacy setting migration stages canonical key first")
        T.equal(writes[15].key, "showAIDebug",
            "legacy setting migration clears old key")
    end)

    T.test("combat_resolution_standardization", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local CORE_ROOT = T.path("PsychopatzCore", "common", "")
        T.addPackagePaths()
    end)

    T.test("combat_stance", function()
        --[[
            Combat stance policy: a fighting NPC presents its weapon in hand, and an
            idle one holsters it again once the fighting-mode hold expires.
        ]]
        -- uses shared kernel T
        local now = 100000
        local Core = {
            Now = function() return now end,
        }

        PNC = PNC or {}
        PNC.Core = Core
        PNC.Const = {
            ATTACK_TYPE_NONE = "none",
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Base/PNC_Constants/HealthThreats.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Combat/PNC_Combat_Stance.lua")

        local Stance = PNC.CombatStance
        local holdMs = tonumber(PNC.Const.COMBAT_STANCE_HOLD_MS)

        T.truthy(Stance, "combat stance module did not load")
        T.truthy(holdMs and holdMs > 0, "combat stance hold constant missing")

        local function armedRecord()
            return {
                id = "npc_stance",
                alive = true,
                health = { state = "normal" },
                activeBehavior = "Combat",
                runtime = {},
            }
        end

        -- Idle NPCs must never present a weapon.
        local idle = armedRecord()
        T.falsy(Stance.IsArmed(idle), "idle npc is not armed")
        T.falsy(Stance.Snapshot(idle), "idle npc snapshot is not armed")

        -- Acquiring a target is the instant fighting mode begins, before any tick.
        local engaged = armedRecord()
        engaged.runtime.target = { kind = "zombie", zombieId = 42 }
        T.truthy(Stance.IsArmed(engaged), "combat target arms the stance")

        -- A gesture-only target must not draw a weapon.
        local alerted = armedRecord()
        alerted.runtime.target = { kind = "zombie", alertOnly = true }
        T.falsy(Stance.IsArmed(alerted), "alert-only target does not arm the stance")

        -- An attack action in flight arms the stance.
        local attacking = armedRecord()
        attacking.runtime.attackAction = { attackType = "melee", finishAt = now + 400 }
        T.truthy(Stance.IsArmed(attacking), "attack action arms the stance")

        -- Repositioning between shots: no target lease and no attack action, but the
        -- refreshed hold keeps the weapon in hand.
        local repositioning = armedRecord()
        Stance.Maintain(repositioning)
        repositioning.runtime.target = nil
        repositioning.runtime.attackAction = nil
        T.truthy(Stance.IsArmed(repositioning),
            "refreshed hold keeps the weapon in hand between shots")

        now = now + holdMs - 1
        T.truthy(Stance.IsArmed(repositioning), "hold survives just inside the window")

        now = now + 1
        T.falsy(Stance.IsArmed(repositioning),
            "expired hold returns the weapon to the holster")

        -- A live engagement tick keeps refreshing, so the hold never lapses mid-fight.
        for _ = 1, 12 do
            now = now + 900
            Stance.Maintain(repositioning)
            T.truthy(Stance.IsArmed(repositioning),
                "engagement tick keeps the weapon drawn mid-fight")
        end

        -- Disengaging stops the refresh and the weapon holsters.
        now = now + holdMs + 1
        T.falsy(Stance.IsArmed(repositioning), "disengage holsters the weapon")

        -- An explicit parley/disengage clears the hold immediately.
        local parley = armedRecord()
        Stance.Maintain(parley)
        T.truthy(Stance.IsArmed(parley), "parley subject starts armed")
        Stance.Clear(parley)
        T.falsy(Stance.IsArmed(parley), "parley clears the weapon-drawn hold")

        -- Attack disabled: never present a weapon, even with a stale target lease.
        local disarmed = armedRecord()
        disarmed.attackType = "none"
        disarmed.runtime.target = { kind = "zombie" }
        Stance.Maintain(disarmed)
        T.falsy(Stance.IsArmed(disarmed),
            "attack type none suppresses the weapon-drawn stance")

        -- Non-combat body states never present a weapon.
        local dead = armedRecord()
        dead.alive = false
        dead.runtime.target = { kind = "zombie" }
        T.falsy(Stance.IsArmed(dead), "dead npc is not armed")

        local downed = armedRecord()
        downed.health.state = "incapacitated"
        downed.runtime.target = { kind = "zombie" }
        T.falsy(Stance.IsArmed(downed), "incapacitated npc is not armed")

        local downedBehavior = armedRecord()
        downedBehavior.activeBehavior = "Downed"
        Stance.Maintain(downedBehavior)
        T.falsy(Stance.IsArmed(downedBehavior), "downed behavior is not armed")

        -- The stance boolean is what the network snapshot publishes for remote bodies.
        local broadcast = armedRecord()
        Stance.Maintain(broadcast)
        T.equal(Stance.Snapshot(broadcast), true, "snapshot publishes fighting mode")
        T.equal(Stance.Snapshot(armedRecord()), false, "snapshot publishes idle mode")

        -- Equipment presentation must translate the stance into a weapon in hand.
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Equipment/PNC_Equipment/PNC_Equipment_Hands.lua")
        local HandsInternal = PNC.Equipment.Internal
        T.truthy(HandsInternal and HandsInternal.isAttackMode,
            "equipment hands internal did not load")

        -- A remote record view carries only the mirrored stance boolean.
        local view = { id = "npc_view", runtime = { combatStance = false } }
        T.falsy(HandsInternal.isAttackMode(view),
            "idle record view keeps the weapon holstered")
        view.runtime.combatStance = true
        T.truthy(HandsInternal.isAttackMode(view),
            "fighting record view presents the weapon in hand")

        -- An authority record with a refreshed hold presents the weapon even with no
        -- target lease and no attack action in flight.
        local authority = armedRecord()
        Stance.Maintain(authority)
        T.truthy(HandsInternal.isAttackMode(authority),
            "authority record in fighting mode presents the weapon in hand")

        -- The same record holsters once the hold expires.
        now = now + holdMs + 1
        T.falsy(HandsInternal.isAttackMode(authority),
            "disengaged authority record holsters the weapon")
    end)

    T.test("combat_tactical_decisions", function()
        -- uses shared kernel T
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local ROOT = SHARED_ROOT .. "PNC/Core/"
        T.addPackagePaths()

        local now = 1000
        local pressureCount = 0
        local visiblePressureCount = 0
        local hordeCount = 0
        local visibleHordeCount = 0
        local worldPressureCount = 0
        local worldHordeCount = 0
        local targetCrowd = {}
        local nearbyNPCs = {}
        local nearbyPlayers = {}
        local moves = {}
        local skillLevel = 0
        local grounded = false
        local canSpendAttack = true
        local holds = 0
        local npcX = 1
        local npcY = 0
        local hordeMemoryWrites = {}
        local hordeEncounterMarks = {}

        local targetZombie = {
            isDead = function() return false end,
            isOnFloor = function() return grounded end,
            isCrawling = function() return grounded end,
            getX = function() return npcX end,
            getY = function() return npcY end,
            getZ = function() return 0 end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "LIVE",
                MELEE_RANGE = 1.3,
                RANGED_RANGE = 8.5,
                RANGED_MIN_STANDOFF = 2.2,
                RANGED_PREFERRED_MIN_DISTANCE = 5,
                RANGED_RETREAT_STEP = 3.2,
                RANGED_PRESSURE_COUNT = 2,
                RANGED_AIM_BASE_MS = 460,
                RANGED_AIM_MIN_MS = 140,
                RANGED_AIM_SKILL_REDUCTION_MS = 32,
                RANGED_AIM_DISTANCE_PENALTY_MS = 22,
                RANGED_AIM_PRESSURE_PENALTY_MS = 65,
                RANGED_AIM_MOVE_TOLERANCE = 0.35,
                RANGED_FRIENDLY_FIRE_CORRIDOR = 0.62,
                RANGED_FIRE_LANE_CACHE_MS = 120,
                RANGED_FIRE_LANE_STRAFE_DISTANCE = 1.6,
                RANGED_FIRE_LANE_LOCK_MS = 500,
                RANGED_RELOAD_BREAK_DISTANCE = 2.35,
                RANGED_RELOAD_BREAK_PRESSURE_COUNT = 2,
                COMBAT_RETREAT_STAMINA_RATIO = 0.1,
                COMBAT_RETREAT_STAMINA_CURRENT = 20,
                NPC_ZOMBIE_DEFENSE_RADIUS = 2.2,
                COMBAT_KITE_NEAR_MISS_WINDOW_MS = 1400,
                COMBAT_REENGAGE_STAMINA_RATIO = 0.28,
                COMBAT_EXHAUSTED_COUNTER_MS = 1800,
                COMBAT_EXHAUSTED_REENGAGE_CURRENT = 35,
                COMBAT_RETREAT_SAFETY_BUFFER = 0.25,
                COMBAT_SURROUND_RADIUS = 1.8,
                COMBAT_SURROUND_COUNT = 3,
                COMBAT_PRESSURE_RADIUS = 3,
                COMBAT_PRESSURE_COUNT = 4,
                COMBAT_HORDE_RADIUS = 5.5,
                COMBAT_HORDE_COUNT = 4,
                COMBAT_TARGET_CROWD_RADIUS = 2.2,
                COMBAT_TARGET_CROWD_COUNT = 3,
                COMBAT_KITE_MELEE_ENTER_BUFFER = 0.25,
                COMBAT_KITE_MELEE_HOLD_BUFFER = 0.45,
                COMBAT_KITE_MELEE_STOP_BUFFER = 0.16,
                COMBAT_KITE_RETREAT_LOCK_MS = 450,
                COMBAT_KITE_DAMAGE_PRESSURE_MS = 2500,
                COMBAT_KITE_DAMAGE_LOCK_MS = 900,
                COMBAT_KITE_DAMAGE_DISTANCE = 2.2,
                COMBAT_SHOVE_RANGE = 1.35,
                COMBAT_SHOVE_PRESSURE_COUNT = 2,
                COMBAT_GROUND_FINISHER_MAX_PRESSURE = 1,
                COMBAT_FORMATION_QUERY_RADIUS = 2.4,
                COMBAT_FORMATION_SLOT_RADIUS = 1.05,
                COMBAT_TACTICAL_DIAGNOSTIC_MS = 200,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function() return false end,
                IsAuthority = function() return true end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
            Conversation = {
                Memory = {
                    Events = {
                        RecordRelationshipMemory = function(record, memory, targetKey)
                            hordeMemoryWrites[#hordeMemoryWrites + 1] = {
                                npcID = record and record.id,
                                type = memory and memory.type,
                                aboutKey = memory and memory.aboutKey,
                                targetKey = targetKey,
                                shareable = memory and memory.shareable,
                            }
                            return true
                        end,
                    },
                },
            },
            SocialEncounterTracker = {
                MarkHordeAttack = function(npcID)
                    hordeEncounterMarks[#hordeEncounterMarks + 1] = npcID
                    return true
                end,
            },
            PathService = {
                MoveToward = function(_, _, x, y, _, mode, _, reason)
                    moves[#moves + 1] = {
                        x = x,
                        y = y,
                        mode = mode,
                        reason = reason,
                    }
                    return true
                end,
            },
            BehaviorMoveIntent = {
                Hold = function()
                    holds = holds + 1
                    return true
                end,
                RequestMove = function(_, x, y, _, mode, _, reason)
                    moves[#moves + 1] = {
                        x = x,
                        y = y,
                        mode = mode,
                        reason = reason,
                    }
                    return true
                end,
            },
            BehaviorCommon = {
                SetCombatTarget = function(record, target)
                    record.runtime.target = target
                    return true
                end,
                GetOwner = function()
                    return {
                        getX = function() return 10 end,
                        getY = function() return 0 end,
                        getZ = function() return 0 end,
                    }
                end,
            },
            Perception = {
                CountEnemyZombies = function(_, radius)
                    if radius == 1.8 then return math.min(pressureCount, 2) end
                    if radius == 3 then return pressureCount end
                    if radius == 5.5 then return hordeCount end
                    if radius == 2.6 then return pressureCount end
                    return 0
                end,
                CountZombiesInFrame = function(_, radius)
                    local physicalPressure = worldPressureCount > 0
                        and worldPressureCount or pressureCount
                    local physicalHorde = worldHordeCount > 0
                        and worldHordeCount or hordeCount
                    if radius == 3 then return physicalPressure end
                    if radius == 5.5 then return physicalHorde end
                    if radius == 1.8 then return math.min(physicalPressure, 2) end
                    return physicalPressure
                end,
                GetVisibleZombieEntries = function(_, radius)
                    local count = radius == 3
                        and visiblePressureCount or visibleHordeCount
                    local result = {}
                    for i = 1, count do result[i] = {} end
                    return result
                end,
                GetZombieCandidatesAt = function()
                    return targetCrowd
                end,
                FindImmediateZombieThreat = function(record)
                    return record.runtime and record.runtime.forcedZombieThreat or nil
                end,
                FindZombieByID = function() return targetZombie end,
            },
            SpatialIndex = {
                QueryZombies = function() return targetCrowd end,
                QueryNPCs = function() return nearbyNPCs end,
                QueryPlayers = function() return nearbyPlayers end,
            },
            Skills = {
                GetLevel = function() return skillLevel end,
                ResolveWeaponSkill = function() return "LongBlade" end,
            },
            Stamina = {
                GetRatio = function() return 1 end,
                CanSpendAttack = function() return canSpendAttack end,
            },
            TraversalQuery = {
                CanStep = function() return true end,
                CanOccupy = function() return true end,
            },
            Relationships = {
                AreNPCsEnemies = function() return false end,
            },
            CombatUnarmed = {
                IsGroundTarget = function() return grounded end,
            },
        }

        T.load(ROOT .. "Combat/CombatTactics/PNC_Combat_Tactics.lua")

        local function makeRecord(id)
            return {
                id = id,
                tacticalClass = "colonist",
                presenceState = "LIVE",
                alive = true,
                x = 0,
                y = 0,
                z = 0,
                runtime = {},
                equipment = {},
                stamina = { current = 100, max = 100 },
            }
        end

        local target = {
            kind = "zombie",
            zombieId = "z1",
            x = 1,
            y = 0,
            z = 0,
            distSq = 1,
            visible = true,
        }

        -- An unarmed novice uses a shove when two zombies enter its pressure bubble.
        pressureCount = 2
        visiblePressureCount = 2
        hordeCount = 2
        visibleHordeCount = 2
        local record = makeRecord("novice")
        local moved, reason, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = false }
        )
        T.equal(moved, false, "pressure shove does not move before committing")
        T.equal(reason, "pressure_shove", "pressure shove reason")
        T.equal(action, "shove", "pressure shove directive")

        -- Skill and a weapon raise pressure tolerance, preserving an attack window.
        now = now + 250
        skillLevel = 8
        record = makeRecord("veteran")
        moved, reason, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "skilled equipped melee does not panic")
        T.equal(action, nil, "skilled equipped melee keeps strike choice")
        T.equal(
            record.runtime.combatTactical.pressureTolerance,
            4,
            "skill and equipment influence pressure tolerance"
        )

        -- An avoided bite from one zombie opens a counter-shove instead of making
        -- the NPC turn its back and enter a retreat path.
        now = now + 250
        pressureCount = 1
        visiblePressureCount = 1
        hordeCount = 1
        visibleHordeCount = 1
        record = makeRecord("lone_counter")
        PNC.CombatTactics.MarkZombieNearMiss(record, 1, 0, 0, now)
        moved, reason, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "lone near miss incorrectly triggered retreat")
        T.equal(reason, "lone_threat_counter", "lone counter reason")
        T.equal(action, "shove", "lone near miss did not counter-shove")

        -- An exhausted fighter commits a weakened emergency strike against one
        -- adjacent zombie instead of entering a stamina-draining shove loop.
        now = now + 250
        canSpendAttack = false
        record = makeRecord("exhausted_counter")
        record.stamina.current = 5
        moved, reason, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "exhausted lone fighter entered retreat first")
        T.equal(reason, "exhausted_lone_counter",
            "exhausted lone counter reason")
        T.equal(action, nil, "exhausted lone fighter did not commit melee")
        T.equal(record.runtime.emergencyMeleeUntil, now + 300,
            "emergency melee lease was not armed")

        -- The counter window is finite. Afterwards the NPC takes one bounded step
        -- outside the red circle, then holds position until enough stamina returns.
        now = now + 1801
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "exhausted counter never yielded to retreat")
        T.equal(reason, "exhausted_recovery_retreat",
            "exhausted recovery retreat reason")
        local recoverySnapshot = PNC.CombatTactics.BuildStaminaRecoverySnapshot(record)
        T.equal(recoverySnapshot.active, true,
            "accepted low-stamina retreat did not open recovery presentation")
        T.equal(recoverySnapshot.sessionId, 1,
            "first recovery presentation session was not numbered")
        T.truthy(recoverySnapshot.emoteKey ~= nil,
            "recovery presentation did not select an emote")
        local firstRecoveryEmote = recoverySnapshot.emoteKey
        record.x = -1.3
        target.distSq = 5.29
        now = now + 250
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "safe exhausted fighter did not hold to recover")
        T.equal(reason, "recovering_stamina_safe",
            "safe recovery hold reason")
        T.equal(holds > 0, true, "safe recovery did not stop locomotion")
        recoverySnapshot = PNC.CombatTactics.BuildStaminaRecoverySnapshot(record)
        T.equal(recoverySnapshot.emoteKey, firstRecoveryEmote,
            "recovery emote changed inside one recovery session")
        record.stamina.current = 35
        record.x = 0
        target.distSq = 1
        now = now + 250
        moved = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "recovered fighter did not re-engage")
        recoverySnapshot = PNC.CombatTactics.BuildStaminaRecoverySnapshot(record)
        T.equal(recoverySnapshot.active, false,
            "recovery presentation remained active after re-engagement")
        T.equal(recoverySnapshot.sessionId, 1,
            "recovery presentation session changed while ending")

        local secondRecovery = PNC.CombatTactics.BeginStaminaRecovery(
            record,
            "recovering_stamina"
        )
        T.equal(secondRecovery.sessionId, 2,
            "new recovery did not receive a new session ID")
        T.truthy(secondRecovery.emoteKey ~= firstRecoveryEmote,
            "new recovery session did not rotate its emote")
        PNC.CombatTactics.EndStaminaRecovery(record)
        canSpendAttack = true

        -- Crowd pressure alone must not make a healthy follower abandon the player.
        -- A real avoided zombie impact arms the short reactive kite.
        now = now + 250
        pressureCount = 4
        visiblePressureCount = 4
        hordeCount = 4
        visibleHordeCount = 4
        record = makeRecord("boundary_retreat")
        moved, reason, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "pressure boundary does not trigger proactive retreat")
        PNC.CombatTactics.MarkZombieNearMiss(record, 1, 0, 0, now)
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "near miss triggers reactive kite")
        T.equal(reason, "near_miss_kite", "reactive kite reason")
        T.truthy(
            moves[#moves].x < record.x,
            "retreat goal must increase distance from the threat"
        )
        record.x = -0.5
        now = now + 250
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "locked retreat remains authoritative")
        T.truthy(
            moves[#moves].x < record.x,
            "fixed retreat leg must continue away from danger"
        )
        local boundaryRetreat = record.runtime.combatRetreat
        T.equal(boundaryRetreat.retreatDistance, 5.75,
            "near-miss retreat clears the detected horde radius")
        T.equal(boundaryRetreat.safetyRadius, nil,
            "near-miss retreat cannot stop at one attacker's defense radius")
        T.truthy(boundaryRetreat.hordeSurvivalPending,
            "detected horde retreat arms a survival memory")
        T.equal(hordeEncounterMarks[1], record.id,
            "horde retreat marks its active shared encounter")
        T.equal(#hordeMemoryWrites, 0,
            "horde survival is not recorded before the retreat reaches safety")
        npcX = boundaryRetreat.goalX
        npcY = boundaryRetreat.goalY
        record.x = npcX
        record.y = npcY
        now = now + 250
        local boundaryContinued, boundarySafeReason =
            PNC.CombatTactics.Internal.ContinueLockedRetreat(
                record,
                targetZombie,
                target,
                boundaryRetreat,
                now
            )
        T.equal(boundaryContinued, false,
            "near-miss horde retreat ends after reaching safety")
        T.equal(boundarySafeReason, "retreat_complete",
            "near-miss retreat completes the full horde escape leg")
        T.equal(#hordeMemoryWrites, 1,
            "safe near-miss retreat records exactly one horde story")
        T.equal(hordeMemoryWrites[1].type, "survived_horde_attack",
            "near-miss survival uses the gossip event type")
        T.equal(hordeMemoryWrites[1].aboutKey, "npc:boundary_retreat",
            "horde story is about the NPC who escaped")
        T.equal(hordeMemoryWrites[1].targetKey, "npc:boundary_retreat",
            "horde story is stored in the NPC's own gossip journal")
        T.equal(hordeMemoryWrites[1].shareable, true,
            "horde story is shareable")
        npcX = 1
        npcY = 0

        -- The direct threat-avoidance path also records horde survival only after
        -- its retreat endpoint is reached.
        now = now + 250
        record = makeRecord("avoid_horde")
        PNC.CombatTactics.MarkZombieNearMiss(record, 1, 0, 0, now)
        local avoided = PNC.CombatTactics.AvoidThreat(record, targetZombie, target, {})
        T.equal(avoided, true, "horde detector starts threat avoidance")
        local avoidRetreat = record.runtime.combatRetreat
        T.equal(avoidRetreat.retreatDistance, 5.75,
            "threat avoidance clears the detected horde radius")
        T.truthy(avoidRetreat.hordeSurvivalPending,
            "threat avoidance arms a horde survival memory")
        T.equal(hordeEncounterMarks[2], record.id,
            "threat avoidance marks its active shared encounter")
        T.equal(#hordeMemoryWrites, 1,
            "threat avoidance does not record survival at retreat start")
        npcX = avoidRetreat.goalX
        npcY = avoidRetreat.goalY
        record.x = npcX
        record.y = npcY
        now = now + 250
        local avoidContinued, avoidSafeReason =
            PNC.CombatTactics.Internal.ContinueLockedRetreat(
                record,
                targetZombie,
                target,
                avoidRetreat,
                now
            )
        T.equal(avoidContinued, false,
            "threat-avoidance retreat ends at its endpoint")
        T.equal(avoidSafeReason, "retreat_complete",
            "threat-avoidance reaches the retreat endpoint")
        T.equal(#hordeMemoryWrites, 2,
            "threat-avoidance survival is recorded once at the endpoint")
        T.equal(hordeMemoryWrites[2].npcID, record.id,
            "threat-avoidance story belongs to the escaping NPC")
        npcX = 1
        npcY = 0

        -- Follow leash clamping can shorten a retreat. It must not turn that into
        -- a survivor story while the NPC is still inside the detected horde radius.
        now = now + 250
        record = makeRecord("leashed_horde")
        record.orderSpec = { kind = "follow" }
        PNC.CombatTactics.MarkZombieNearMiss(record, 1, 0, 0, now)
        local leashedAvoided = PNC.CombatTactics.AvoidThreat(
            record, targetZombie, target, {}
        )
        T.equal(leashedAvoided, true, "follow-order horde avoidance starts")
        local leashedRetreat = record.runtime.combatRetreat
        T.truthy(leashedRetreat.goalX < 5.75,
            "follow leash shortened the horde escape endpoint")
        npcX = leashedRetreat.goalX
        npcY = leashedRetreat.goalY
        record.x = npcX
        record.y = npcY
        now = now + 250
        local leashedContinued = PNC.CombatTactics.Internal.ContinueLockedRetreat(
            record, targetZombie, target, leashedRetreat, now
        )
        T.equal(leashedContinued, false, "leashed horde retreat reaches its endpoint")
        T.equal(#hordeMemoryWrites, 2,
            "leashed retreat inside the horde radius does not create survivor gossip")
        T.equal(leashedRetreat.hordeSurvivalPending, false,
            "incomplete horde escape clears its pending survivor story")
        npcX = 1
        npcY = 0

        -- A successful zombie hit uses the same horde gate as an avoided hit, then
        -- keeps a low-stamina fighter safe until the re-engagement threshold is met.
        now = now + 250
        record = makeRecord("damage_retreat")
        record.stamina.current = 20
        record.orderSpec = { kind = "follow" }
        PNC.CombatTactics.MarkZombieDamage(record, 1, 0, 0, now)
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "zombie damage triggers horde retreat")
        T.equal(reason, "zombie_damage_retreat", "damage retreat reason")
        local retreatState = record.runtime.combatRetreat
        local retreatGoalX = retreatState.goalX
        record.x = retreatGoalX
        now = now + 250
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "damaged fighter does not attack below stamina threshold")
        T.equal(reason, "recovering_stamina_safe", "damage retreat recovery reason")
        record.stamina.current = 35
        now = now + 250
        moved = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "fighter re-engages at stamina threshold")

        -- A ranged attack arbitration pass must not erase the zombie-attack marker
        -- before the ranged tactical precheck gets a chance to retreat.
        now = now + 250
        record = makeRecord("ranged_damage_retreat")
        PNC.CombatTactics.MarkZombieDamage(record, 1, 0, 0, now)
        PNC.CombatTactics.ClearRetreatState(record)
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "ranged",
            { hasWeapon = true }
        )
        T.equal(moved, true, "ranged damage marker reaches retreat arbitration")
        T.equal(reason, "zombie_damage_retreat", "ranged damage retreat reason")
        record.runtime.target = target
        local interruptAttack, interruptReason =
            PNC.CombatTactics.ShouldInterruptAttackForRetreat(record)
        T.equal(interruptAttack, true, "active attack yields to retreat")
        T.equal(interruptReason, "zombie_damage_retreat",
            "active attack retreat handoff reason")

        -- Neutral records do not initiate against zombies, so CountEnemyZombies is
        -- intentionally zero for them. A recent zombie attack must still use the
        -- physical world horde count and hand the actor to retreat.
        now = now + 250
        pressureCount = 0
        hordeCount = 0
        visiblePressureCount = 6
        visibleHordeCount = 6
        worldPressureCount = 6
        worldHordeCount = 6
        record = makeRecord("neutral_damage_retreat")
        record.hostility = { attackZombies = false }
        PNC.CombatTactics.MarkZombieDamage(record, 1, 0, 0, now)
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true,
            "neutral zombie attack uses physical horde retreat gate")
        T.equal(reason, "zombie_damage_retreat",
            "neutral physical horde retreat reason")
        T.equal(record.runtime.combatThreatAssessment.hordeCount, 6,
            "neutral threat assessment counts physical horde")

        -- A hostile NPC may still have a player target when the zombie attack lands.
        -- The committed-action handoff must promote the immediate zombie threat
        -- before checking the horde retreat gate.
        now = now + 250
        record = makeRecord("hostile_target_switch")
        record.tacticalClass = "hostile"
        record.runtime.target = { kind = "player", id = "player-1" }
        record.runtime.forcedZombieThreat = target
        PNC.CombatTactics.MarkZombieDamage(record, 1, 0, 0, now)
        interruptAttack, interruptReason =
            PNC.CombatTactics.ShouldInterruptAttackForRetreat(record)
        T.equal(interruptAttack, true,
            "hostile active target yields to zombie retreat")
        T.equal(interruptReason, "zombie_damage_retreat",
            "hostile target-switch retreat reason")
        T.equal(record.runtime.target.kind, "zombie",
            "hostile zombie threat became the tactical target")

        -- Follow-mode retreat destinations stay inside the owner leash even when the
        -- raw retreat vector points away from the owner.
        record = makeRecord("follow_clamp")
        record.orderSpec = { kind = "follow" }
        local clamped = PNC.CombatTactics.Internal.BuildRetreatFromSource(
            record, target, 20, 1, 0, 0,
            PNC.CombatTactics.Internal.EnsureRetreatState(record)
        )
        local ownerDistance = math.sqrt((clamped.x - 10) ^ 2 + clamped.y ^ 2)
        T.truthy(ownerDistance <= 5.5 + 0.0001, "follow retreat exceeded owner leash")

        -- A native route that makes no physical progress releases combat ownership
        -- instead of rebuilding the same retreat forever while the NPC is mauled.
        now = now + 250
        record = makeRecord("stalled_retreat")
        PNC.CombatTactics.MarkZombieNearMiss(record, 1, 0, 0, now)
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, true, "stalled-retreat fixture starts movement")
        now = now + 1000
        moved, reason = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "stalled retreat did not release combat")
        T.equal(reason, "retreat_stalled", "stalled retreat reason")
        T.equal(record.runtime.retreatMode, false,
            "stalled retreat retained movement ownership")

        -- A crawler is only finished when the immediate area is safe.
        now = now + 250
        grounded = true
        pressureCount = 1
        visiblePressureCount = 1
        record = makeRecord("stomper")
        moved, _, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "safe crawler does not trigger retreat")
        T.equal(action, "ground", "safe crawler opens ground finisher")

        now = now + 250
        pressureCount = 3
        visiblePressureCount = 3
        hordeCount = 6
        visibleHordeCount = 6
        record = makeRecord("crawler_pressure")
        moved, reason, action = PNC.CombatTactics.PreAttackDecision(
            record,
            {},
            target,
            "melee",
            { hasWeapon = true }
        )
        T.equal(moved, false, "crawler pressure alone does not trigger retreat")
        T.equal(action, "ground", "crawler pressure leaves attack arbitration active")

        -- Friendly humans crossing the shot corridor block fire.
        grounded = false
        pressureCount = 0
        visiblePressureCount = 0
        hordeCount = 0
        visibleHordeCount = 0
        nearbyNPCs = {
            {
                id = "ally",
                tacticalClass = "colonist",
                alive = true,
                x = 3,
                y = 0.1,
                z = 0,
            },
        }
        target.x = 6
        target.distSq = 36
        record = makeRecord("shooter")
        local safe
        safe, reason = PNC.CombatTactics.IsFriendlyFireSafe(record, target)
        T.equal(safe, false, "ally blocks firearm lane")
        T.equal(reason, "friendly_fire_risk", "friendly fire reason")

        nearbyNPCs = {}
        now = now + 121
        safe = PNC.CombatTactics.IsFriendlyFireSafe(record, target)
        T.equal(safe, true, "clear firearm lane")

        -- Ranged fire waits for skill/distance-based aim confidence.
        skillLevel = 0
        local ready
        ready, reason = PNC.CombatTactics.CanTakeRangedShot(record, target)
        T.equal(ready, false, "new target requires aim settle")
        T.equal(reason, "aiming", "aim settle reason")
        now = now + 1000
        ready = PNC.CombatTactics.CanTakeRangedShot(record, target)
        T.equal(ready, true, "settled clear shot becomes available")

        -- Reload is abandoned when the threat reaches point-blank range.
        record.runtime.attackAction = { attackType = "reload" }
        target.x = 1
        target.distSq = 1
        local interrupt
        interrupt, reason = PNC.CombatTactics.ShouldInterruptReload(record, target)
        T.equal(interrupt, true, "point-blank threat interrupts reload")
        T.equal(reason, "reload_interrupted_by_pressure", "reload interruption reason")

        -- Multiple allies receive a stable offset approach slot instead of stacking.
        nearbyNPCs = {
            {
                id = "ally",
                tacticalClass = "colonist",
                alive = true,
                x = 1,
                y = 0.5,
                z = 0,
            },
        }
        local approachX
        local approachY
        local formation
        approachX, approachY, formation =
            PNC.CombatTactics.GetMeleeApproachPoint(record, target)
        T.equal(formation, true, "nearby ally enables melee formation slot")
        T.truthy(
            math.abs(approachX - target.x) > 0.01
                or math.abs(approachY - target.y) > 0.01,
            "formation slot differs from target center"
        )
    end)

    T.test("combat_weapon_priority", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local now = 1000
        local mode = "armed"
        local shoveCount = 0
        local weaponAnimationCount = 0
        local groundAnimationCount = 0
        local unarmedAnimationCount = 0
        local attackSoundCount = 0
        local grounded = false
        local action
        local canSpendAttack = true
        local targetZombie = { isDead = function() return false end }
        local equippedWeapon = {
            IsWeapon = function() return true end,
        }

        PNC = {
            Core = { Now = function() return now end },
            Const = {
                MELEE_RANGE = 2,
                UNARMED_COOLDOWN_MS = 900,
                UNARMED_DAMAGE = 5,
                UNARMED_GROUND_DAMAGE = 8,
                COMBAT_SHOVE_RANGE = 1.35,
                INCAP_SHOVE_COOLDOWN_MS = 1200,
                DEBUG_COMBAT_HOLD_MS = 2500,
            },
            Combat = {
                Internal = {
                    ATTACK_TIMINGS = {
                        melee = { duration = 500 },
                        shove = { duration = 420 },
                    },
                    canAttack = function() return true end,
                    faceTarget = function() end,
                    resolveWeaponItem = function() return mode == "armed" and equippedWeapon or nil end,
                    playAttackSound = function() attackSoundCount = attackSoundCount + 1 end,
                    triggerMeleeWeaponAnim = function()
                        weaponAnimationCount = weaponAnimationCount + 1
                        return "PNC_Attack1H1"
                    end,
                    triggerUnarmedAttackAnim = function()
                        unarmedAnimationCount = unarmedAnimationCount + 1
                        return "PNC_AttackBareHands1"
                    end,
                    buildAttackAction = function(_, _, attackKind, attackType, anim)
                        action = { attackKind = attackKind, attackType = attackType, anim = anim }
                    end,
                },
            },
            Equipment = {
                Describe = function()
                    -- A valid weapon can lack a specialized WeaponType animation
                    -- classification. It must still attack instead of shoving.
                    return {
                        primaryType = "barehand",
                        hasWeapon = mode == "armed" or mode == "firearm",
                        hasUsableFirearm = mode == "firearm",
                    }
                end,
            },
            Perception = { FindZombieByID = function() return targetZombie end },
            CombatUnarmed = {
                IsGroundTarget = function() return grounded end,
                PlayShove = function() shoveCount = shoveCount + 1 end,
                PlayGroundAttack = function()
                    groundAnimationCount = groundAnimationCount + 1
                    return "PNC_Attack2HStamp"
                end,
            },
            CombatTactics = {
                ShouldUseGroundFinisher = function() return true end,
            },
            Stamina = {
                CanSpendAttack = function() return canSpendAttack end,
            },
        }

        T.load(ROOT .. "Combat/PNC_Combat_Melee.lua")

        local function record()
            return {
                runtime = {},
                combatProfile = { meleeDamage = 10, meleeCooldownMs = 900, unarmedDamage = 5 },
                equipment = { primaryFullType = "Base.Axe" },
            }
        end

        local target = { kind = "zombie", zombieId = 12, distSq = 1 }
        local started, reason = PNC.Combat.TryMelee(record(), {}, target)
        T.equal(started, true, "armed attack starts")
        T.equal(reason, "melee_attack_started", "armed attack reason")
        T.equal(action.attackKind, "melee", "armed attack kind")
        T.equal(action.anim, "PNC_Attack1H1", "weapon animation retained")
        T.equal(weaponAnimationCount, 1, "weapon animation count")
        T.equal(shoveCount, 0, "armed attack never shoves")

        mode = "barehand"
        action = nil
        started, reason = PNC.Combat.TryMelee(record(), {}, target)
        T.equal(started, true, "barehand attack starts")
        T.equal(reason, "unarmed_attack_started", "barehand attack reason")
        T.equal(action.attackKind, "melee", "barehand attack kind")
        T.equal(action.anim, "PNC_AttackBareHands1",
            "barehand attack animation retained")
        T.equal(unarmedAnimationCount, 1, "barehand animation count")
        T.equal(shoveCount, 0, "ordinary barehand attack became a shove")

        now = now + 1000
        canSpendAttack = false
        action = nil
        local exhaustedRecord = record()
        exhaustedRecord.runtime.emergencyMeleeUntil = now + 300
        started, reason = PNC.Combat.TryMelee(
            exhaustedRecord,
            {},
            target
        )
        T.equal(started, true, "exhausted lone emergency attack starts")
        T.equal(reason, "unarmed_attack_started",
            "exhausted lone emergency attack reason")
        T.equal(action.attackKind, "melee",
            "exhausted lone emergency attack kind")
        T.equal(exhaustedRecord.runtime.emergencyMeleeUntil, nil,
            "emergency melee lease was not consumed")
        canSpendAttack = true

        now = now + 1000
        mode = "armed"
        grounded = true
        action = nil
        started, reason = PNC.Combat.TryMelee(record(), {}, target)
        T.equal(started, true, "armed ground finisher starts")
        T.equal(reason, "ground_attack_started", "armed ground finisher reason")
        T.equal(action.attackKind, "ground", "armed crawler uses ground attack")
        T.equal(action.anim, "PNC_Attack2HStamp", "ground finisher animation retained")
        T.equal(groundAnimationCount, 1, "ground finisher animation count")

        now = now + 1000
        grounded = false
        action = nil
        local shoveRecord = record()
        started, reason = PNC.Combat.TryShove(
            shoveRecord,
            {},
            target,
            "pressure_shove"
        )
        T.equal(started, true, "armed tactical shove starts")
        T.equal(reason, "pressure_shove", "tactical shove reason")
        T.equal(action.attackKind, "shove", "tactical shove action kind")
        T.equal(shoveCount, 1, "tactical shove animation count")

        now = now + 1000
        mode = "firearm"
        action = nil
        local weaponAnimationsBeforeFirearm = weaponAnimationCount
        local soundsBeforeFirearm = attackSoundCount
        started, reason = PNC.Combat.TryMelee(record(), {}, target)
        T.equal(started, true, "firearm fallback melee starts")
        T.equal(reason, "unarmed_attack_started",
            "firearm fallback melee uses the unarmed lane")
        T.equal(weaponAnimationCount, weaponAnimationsBeforeFirearm,
            "firearm fallback does not trigger a melee weapon animation")
        T.equal(attackSoundCount, soundsBeforeFirearm,
            "firearm fallback does not trigger weapon swing audio")

        now = now + 1000
        action = nil
        canSpendAttack = false
        started, reason = PNC.Combat.TryShove(
            record(),
            {},
            target,
            "exhausted_defensive_shove"
        )
        T.equal(started, true, "exhausted defensive shove was stamina-blocked")
        T.equal(reason, "exhausted_defensive_shove",
            "exhausted defensive shove reason")
        T.equal(action.attackKind, "shove",
            "exhausted defense did not build a shove action")

        local biteSource = T.read(
            "ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite.lua"
        )
        T.truthy(not string.find(biteSource, "npc_parry", 1, true), "wound-roll rejection must not force a parry shove")

        local actionSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_HitResolution.lua"
        )
        T.truthy(not string.find(actionSource, "pressure_shove", 1, true), "armed hits must not be replaced by pressure shoves")
    end)

    T.test("combat_zombie_reaction_weapon_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local strengthLevel = 5
        local sentServerCommands = {}

        local function makeZombie(opts)
            opts = opts or {}
            local modData = opts.modData or {}
            local vars = {}
            local z = {
                x = opts.x or 1,
                y = opts.y or 0,
                z = opts.z or 0,
                health = opts.health or 1.5,
                dead = opts.dead == true,
                onFloor = opts.onFloor == true,
                knockedDown = opts.knockedDown == true,
                crawling = opts.crawling == true,
                prone = opts.prone == true,
                onlineID = opts.onlineID or 42,
                actionState = opts.actionState or "idle",
                hitReaction = "",
                hitForce = 0,
                staggerTimeMod = nil,
                staggerBack = false,
                bumpType = "",
                bumpDone = true,
                attackedBy = nil,
                hitFromBehind = false,
                playerAttackPosition = nil,
                criticalHit = false,
                target = nil,
                events = {},
                stateChanges = {},
                hitCalls = {},
                pathRequests = 0,
                vars = vars,
            }
            function z:isDead() return self.dead or self.health <= 0 end
            function z:getX() return self.x end
            function z:setX(v) self.x = v end
            function z:getY() return self.y end
            function z:setY(v) self.y = v end
            function z:getZ() return self.z end
            function z:setZ(v) self.z = v end
            function z:getHealth() return self.health end
            function z:setHealth(v) self.health = v end
            function z:Kill() self.dead = true; self.health = 0 end
            function z:getOnlineID() return self.onlineID end
            function z:getModData() return modData end
            function z:getActionStateName() return self.actionState end
            function z:isOnFloor() return self.onFloor end
            function z:isKnockedDown() return self.knockedDown end
            function z:isCrawling() return self.crawling end
            function z:isProne() return self.prone end
            function z:isUseless() return false end
            function z:setUseless() end
            function z:setAttackedBy(v) self.attackedBy = v end
            function z:getAttackedBy() return self.attackedBy end
            function z:setTarget(v) self.target = v end
            function z:getTarget() return self.target end
            function z:clearAggroList() end
            function z:setTargetSeenTime() end
            function z:setHitForce(v) self.hitForce = v end
            function z:setStaggerTimeMod(v) self.staggerTimeMod = v end
            function z:setHitReaction(v) self.hitReaction = v end
            function z:setStaggerBack(v) self.staggerBack = v end
            function z:setKnockedDown(v) self.knockedDown = v end
            function z:setHitFromBehind(v) self.hitFromBehind = v end
            function z:setPlayerAttackPosition(v) self.playerAttackPosition = v end
            function z:setBumpType(v) self.bumpType = v end
            function z:getBumpType() return self.bumpType end
            function z:setBumpDone(v) self.bumpDone = v end
            function z:setStateEventDelayTimer(v) self.delayTimer = v end
            function z:reportEvent(ev) self.events[#self.events + 1] = ev end
            function z:setVariable(k, v) self.vars[k] = v end
            function z:getVariableString(k) return tostring(self.vars[k] or "") end
            function z:clearVariable(k) self.vars[k] = nil end
            function z:setCriticalHit(v) self.criticalHit = v == true end
            function z:isCriticalHit() return self.criticalHit == true end
            function z:isBehind() return opts.isBehind == true end
            function z:testDotSide() return opts.dotSide or "FRONT" end
            function z:changeState(st)
                self.stateChanges[#self.stateChanges + 1] = st and st.name or tostring(st)
            end
            function z:getCurrentState() return nil end
            function z:getPathFindBehavior2()
                return {
                    cancel = function() end,
                    reset = function() end,
                    pathToLocationF = function() z.pathRequests = z.pathRequests + 1 end,
                }
            end
            function z:pathToLocationF() self.pathRequests = self.pathRequests + 1 end
            function z:setPath2() end
            function z:faceLocation() end
            function z:faceThisObject() end
            function z:Hit(weapon, wielder, dmg)
                self.hitCalls[#self.hitCalls + 1] = {
                    weapon = weapon,
                    wielder = wielder,
                    dmg = dmg,
                    zombieHitReaction = wielder and wielder.vars and wielder.vars.ZombieHitReaction or nil,
                    wielderCrit = wielder and wielder.criticalHit == true or false,
                }
                if opts.hitFails ~= true then
                    self.health = self.health - (tonumber(dmg) or 0)
                    -- Mirror IsoZombie.java:4275 installing wielder as native target.
                    self.target = wielder
                end
            end
            return z
        end

        local function makeWeapon(spec)
            return {
                getFullType = function() return spec.fullType or "" end,
                getSubCategory = function() return spec.subCategory or "" end,
                getCategory = function() return spec.category or "Weapon" end,
                getDamageCategory = function() return spec.damageCategory or "" end,
                isRanged = function() return spec.isRanged == true end,
                isTwoHandWeapon = function() return spec.twoHanded == true end,
                getPushBackMod = function() return spec.pushBackMod end,
                getKnockdownMod = function() return spec.knockdownMod end,
                isAlwaysKnockdown = function() return spec.alwaysKnockdown == true end,
                isKnockBackOnNoDeath = function() return spec.knockBackOnNoDeath end,
                getCriticalChance = function() return spec.critChance or 15 end,
                getStaggerBackTimeMod = function() return spec.staggerTimeMod end,
            }
        end

        StaggerBackState = {
            instance = function() return { name = "staggerback" } end,
        }
        PathFindState = {
            instance = function() return { name = "pathfind" } end,
        }
        isServer = function() return true end
        isClient = function() return false end
        sendServerCommand = function(player, mod, cmd, payload)
            sentServerCommands[#sentServerCommands + 1] = {
                player = player,
                mod = mod,
                cmd = cmd,
                payload = payload,
            }
        end
        getCell = function()
            return {
                getFakeZombieForHit = function() return makeZombie({ onlineID = -1 }) end,
            }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x1 - x2
                    local dy = y1 - y2
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function() return false end,
            },
            Const = {
                CMD_ZOMBIE_REACTION = "ZombieReaction",
                ZOMBIE_BITE_DISTANCE = 1.2,
                ZOMBIE_NPC_AGGRO_LEASE_MS = 1100,
            },
            Skills = {
                GetLevel = function(_, skill)
                    if skill == "Strength" then return strengthLevel end
                    return 0
                end,
            },
            Network = {
                Internal = {
                    SendToInterestedNPC = function(_, cmd, payload)
                        sentServerCommands[#sentServerCommands + 1] = {
                            cmd = cmd,
                            payload = payload,
                        }
                        return 1
                    end,
                    SendToPlayer = function() end,
                },
            },
            Combat = { Internal = { AttackExecution = {} } },
            CombatResolution = {},
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Unarmed.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_Network_CombatEvents.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Zombie.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Damage.lua")

        local ZR = PNC.CombatZombieReaction
        local Unarmed = PNC.CombatUnarmed
        local Resolution = PNC.CombatResolution

        local attackerRecord = { id = "npc-1", traits = {}, x = 0, y = 0, z = 0 }
        local attacker = makeZombie({ x = 0, y = 0, onlineID = 101 })
        local victim = makeZombie({ x = 0.8, y = 0, onlineID = 202 })

        -- 1. Heavy 2H vs 1H Blunt vs Short Blade vs Spear vs Barehand profiles
        local sledge = makeWeapon({
            fullType = "Base.Sledgehammer",
            subCategory = "TwoHanded",
            twoHanded = true,
            pushBackMod = 1.0,
            knockdownMod = 2.0,
        })
        local heavyProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee", weaponItem = sledge },
            { roll = 0.05 }
        )
        T.equal(heavyProfile.weaponFamily, "heavy_2h", "sledgehammer should classify as heavy_2h")
        T.equal(heavyProfile.mode, "hitreaction", "heavy_2h uses hitreaction mode")
        T.truthy(heavyProfile.hitReaction ~= nil and heavyProfile.hitReaction ~= "HitReaction",
            "heavy_2h must resolve a valid vanilla HitReaction")
        T.truthy(heavyProfile.hitForce >= 0.90, "heavy_2h hitForce should be high")
        T.equal(heavyProfile.knockdown, true, "heavy_2h low roll should roll knockdown")

        local hammer = makeWeapon({
            fullType = "Base.Hammer",
            subCategory = "Swinging",
            twoHanded = false,
            pushBackMod = 0.5,
            knockdownMod = 1.0,
        })
        local oneHandProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee", weaponItem = hammer },
            { roll = 0.80 }
        )
        T.equal(oneHandProfile.weaponFamily, "onehanded", "hammer should classify as onehanded")
        T.truthy(oneHandProfile.hitForce > 0.40 and oneHandProfile.hitForce < heavyProfile.hitForce,
            "1H blunt hitForce should exceed 0.4 stagger threshold and stay below heavy 2H")

        local knife = makeWeapon({
            fullType = "Base.HuntingKnife",
            subCategory = "SmallBlade",
            twoHanded = false,
            pushBackMod = 0.3,
            staggerTimeMod = 0.0,
        })
        local knifeProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee", weaponItem = knife },
            { roll = 0.50 }
        )
        T.equal(knifeProfile.weaponFamily, "small_blade", "knife should classify as small_blade")
        T.equal(knifeProfile.hitReaction, "Uppercut", "non-lethal knife uses Uppercut")
        T.equal(knifeProfile.staggerTimeMod, 0.0, "knife preserves Build 42 0.0 staggerTimeMod")
        T.truthy(knifeProfile.hitForce < 0.45, "knife hitForce stays in short flinch range")

        local knifeKillProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee", weaponItem = knife, lethal = true },
            { roll = 0.50 }
        )
        T.equal(knifeKillProfile.hitReaction, "KnifeDeath", "lethal knife uses KnifeDeath")

        local spear = makeWeapon({
            fullType = "Base.SpearCrafted",
            subCategory = "Spear",
            twoHanded = true,
            pushBackMod = 0.55,
        })
        local spearProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee", weaponItem = spear },
            { roll = 0.60 }
        )
        T.equal(spearProfile.weaponFamily, "spear", "spear should classify as spear")
        T.equal(spearProfile.hitReaction, "HeadRight", "non-lethal spear uses HeadRight")

        local spearKillProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee", weaponItem = spear, lethal = true },
            { roll = 0.10 }
        )
        T.equal(spearKillProfile.hitReaction, "HitSpearDeath1", "lethal spear uses HitSpearDeath1/2")

        local barehandProfile = ZR.ResolveReactionProfile(
            attackerRecord, attacker, victim,
            { attackType = "melee", attackKind = "melee" },
            { roll = 0.80 }
        )
        T.equal(barehandProfile.weaponFamily, "barehand", "unarmed melee classifies as barehand")
        T.equal(barehandProfile.mode, "stagger", "barehand uses stagger mode")
        T.equal(barehandProfile.hitReaction, nil, "barehand does not write HitReaction")
        T.equal(barehandProfile.stagger, true, "barehand latches stagger")

        -- 2. Shove scaling by strength/traits + no invalid "HitReaction" or BumpType("stagger")
        local weakRecord = { id = "npc-weak", traits = { "Weak" } }
        local strongRecord = { id = "npc-strong", traits = { "Strong" } }
        strengthLevel = 2
        local weakShove = ZR.ResolveReactionProfile(
            weakRecord, attacker, victim,
            { attackType = "melee", attackKind = "shove" },
            { attackKind = "shove", roll = 0.90 }
        )
        strengthLevel = 9
        local strongShove = ZR.ResolveReactionProfile(
            strongRecord, attacker, victim,
            { attackType = "melee", attackKind = "shove" },
            { attackKind = "shove", hitFromBehind = true, roll = 0.10 }
        )
        strengthLevel = 5
        T.equal(weakShove.hitReaction, nil, "shove must not emit HitReaction")
        T.equal(weakShove.stagger, true, "shove uses staggerback")
        T.truthy(strongShove.hitForce > weakShove.hitForce, "strong shove exceeds weak shove force")
        T.equal(strongShove.knockdown, true, "strong shove from behind rolls knockdown")

        local shoveVictim = makeZombie({ x = 0.7, y = 0, onlineID = 203 })
        T.truthy(Unarmed.ApplyZombieShove(attacker, shoveVictim, { attackerRecord = strongRecord, heavy = true }))
        T.equal(shoveVictim.hitReaction, "", "ApplyZombieShove must not set invalid HitReaction")
        T.equal(shoveVictim.staggerBack, true, "ApplyZombieShove must set staggerBack")
        T.equal(shoveVictim.bumpType, "", "ApplyZombieShove must not set BumpType('stagger')")
        T.equal(shoveVictim.knockedDown, true, "heavy shove sets knockedDown")

        -- 3. Ground finisher preserves attackKind="ground" -> "Floor"
        local capturedTargetDamage = nil
        Resolution.ApplyTargetDamage = function(rec, atkZ, tgt, opts)
            capturedTargetDamage = opts
            return Resolution.ApplyZombieDamage(rec, atkZ, tgt, {
                amount = opts.damage,
                attackType = opts.attackType,
                attackKind = opts.attackKind,
                weaponItem = opts.weaponItem,
                weaponFullType = opts.weaponFullType,
            })
        end
        local floorVictim = makeZombie({ x = 0.5, y = 0, onFloor = true, onlineID = 204 })
        local okGround = PNC.Combat.Internal.applyDamageToZombie(
            attackerRecord, attacker, { worldObject = floorVictim, zombieId = 204 },
            10, "melee", hammer, "Base.Hammer", "ground"
        )
        T.truthy(okGround, "ground finisher damage applied")
        T.equal(capturedTargetDamage.attackKind, "ground", "applyDamageToZombie preserved ground attackKind")
        T.equal(floorVictim.hitCalls[#floorVictim.hitCalls].zombieHitReaction, "Floor",
            "ground finisher passed Floor into IsoZombie:Hit")

        -- 4. Firearms never emit bare "Shot"
        local shotgun = makeWeapon({ fullType = "Base.Shotgun", isRanged = true, twoHanded = true, pushBackMod = 0.8 })
        local rifle = makeWeapon({ fullType = "Base.AssaultRifle", isRanged = true, twoHanded = true, pushBackMod = 0.5 })
        local pistol = makeWeapon({ fullType = "Base.Pistol", isRanged = true, twoHanded = false, pushBackMod = 0.3 })
        local gunTests = {
            { weapon = shotgun, pos = "FRONT", behind = false, crit = false, family = "shotgun" },
            { weapon = rifle, pos = "LEFT", behind = false, crit = false, family = "rifle" },
            { weapon = pistol, pos = "RIGHT", behind = true, crit = false, family = "handgun" },
            { weapon = pistol, pos = "FRONT", behind = false, crit = true, family = "handgun" },
            { weapon = rifle, pos = "FRONT", behind = true, crit = true, family = "rifle" },
        }
        for i = 1, #gunTests do
            local g = gunTests[i]
            local p = ZR.ResolveReactionProfile(
                attackerRecord, attacker, victim,
                { attackType = "ranged", attackKind = "ranged", weaponItem = g.weapon, critical = g.crit },
                { playerAttackPosition = g.pos, hitFromBehind = g.behind, roll = 0.4 }
            )
            T.equal(p.weaponFamily, g.family, "ranged family match #" .. tostring(i))
            T.truthy(p.hitReaction ~= nil and p.hitReaction ~= "Shot",
                "firearm must never emit bare 'Shot'")
            T.truthy(string.find(p.hitReaction, "Shot", 1, true) == 1,
                "firearm must emit specific Shot* reaction, got " .. tostring(p.hitReaction))
        end
        T.equal(ZR.NormalizeHitReaction("Shot", nil), nil, "NormalizeHitReaction rejects bare 'Shot'")
        T.equal(ZR.NormalizeHitReaction("HitReaction", nil), nil, "NormalizeHitReaction rejects 'HitReaction'")

        -- 5. ApplyWeaponHit: attackerZombie passed, ZombieHitReaction transiently set & cleared,
        --    close lunge interrupt, and fallback behavior
        local lungeVictim = makeZombie({ x = 0.6, y = 0, actionState = "lunge", onlineID = 205 })
        local appliedHit = ZR.ApplyWeaponHit(attacker, lungeVictim, sledge, 0.5, {
            kind = "melee",
            hitReaction = "HeadTop",
            hitForce = 1.25,
            staggerTimeMod = 1.2,
            knockdown = true,
            critical = true,
            settleMs = 800,
        })
        T.truthy(appliedHit, "ApplyWeaponHit succeeded")
        T.equal(lungeVictim.hitCalls[1].wielder, attacker, "ApplyWeaponHit passes attackerZombie to Hit()")
        T.equal(lungeVictim.hitCalls[1].zombieHitReaction, "HeadTop", "transient ZombieHitReaction set before Hit()")
        T.equal(lungeVictim.hitCalls[1].wielderCrit, true, "transient critical flag set before Hit()")
        T.equal(attacker.vars.ZombieHitReaction, nil, "transient ZombieHitReaction cleared after Hit()")
        T.equal(attacker.criticalHit, false, "transient critical flag cleared after Hit()")
        T.equal(lungeVictim.hitForce, 1.25, "post-Hit hitForce restored")
        T.equal(lungeVictim.staggerTimeMod, 1.2, "post-Hit staggerTimeMod restored")
        T.equal(lungeVictim.knockedDown, true, "post-Hit knockdown applied")
        T.equal(lungeVictim.stateChanges[#lungeVictim.stateChanges], "staggerback",
            "close-range lunge victim interrupted into StaggerBackState")
        T.equal(lungeVictim.target, nil,
            "ApplyWeaponHit must clear IsoZombie shell from native target after Hit()")

        local knifeLungeVictim = makeZombie({ x = 0.6, y = 0, actionState = "attack", onlineID = 207 })
        T.truthy(ZR.ApplyWeaponHit(attacker, knifeLungeVictim, knife, 0.3, {
            kind = "melee",
            hitReaction = "Uppercut",
            hitForce = 0.35,
            staggerTimeMod = 0.0,
        }))
        T.equal(knifeLungeVictim.hitForce, 0.5,
            "close-range lunge interrupt enforces 0.5F hitForce floor (IsoZombie.java:1405)")
        T.equal(knifeLungeVictim.stateChanges[#knifeLungeVictim.stateChanges], "staggerback",
            "close-range attack interrupt enters StaggerBackState")

        local fallbackVictim = makeZombie({ x = 0.8, y = 0, hitFails = true, onlineID = 206 })
        local fallbackOk = ZR.ApplyWeaponHit(attacker, fallbackVictim, hammer, 0.4, {
            kind = "melee",
            hitReaction = "HeadLeft",
            hitForce = 0.72,
            stagger = false,
        })
        T.equal(fallbackOk, false, "failed Hit() reports false")
        T.equal(fallbackVictim.hitReaction, "HeadLeft", "fallback applies valid HitReaction")
        T.equal(fallbackVictim.staggerBack, false, "fallback HitReaction does not force staggerBack")
        T.equal(fallbackVictim.events[#fallbackVictim.events], "wasHit", "fallback signals wasHit")

        -- 6. MP BroadcastZombieReaction -> ApplyReplicatedHit payload fidelity
        sentServerCommands = {}
        local broadcastVictim = makeZombie({ x = 0.9, y = 0, onlineID = 301 })
        T.truthy(PNC.Network.BroadcastZombieReaction(broadcastVictim, attacker, heavyProfile))
        T.equal(#sentServerCommands, 1, "BroadcastZombieReaction emitted 1 command")
        local payload = sentServerCommands[1].payload
        T.equal(payload.weaponFamily, "heavy_2h", "payload includes weaponFamily")
        T.equal(payload.hitReaction, heavyProfile.hitReaction, "payload includes valid hitReaction")
        T.equal(payload.hitForce, heavyProfile.hitForce, "payload includes hitForce")
        T.equal(payload.knockdown, true, "payload includes knockdown")
        T.equal(payload.settleMs, heavyProfile.settleMs, "payload includes settleMs")

        local replicaVictim = makeZombie({ x = 0.9, y = 0, onlineID = 301 })
        T.truthy(ZR.ApplyReplicatedHit(attacker, replicaVictim, payload))
        T.equal(replicaVictim.hitReaction, heavyProfile.hitReaction, "replica applied hitReaction")
        T.equal(replicaVictim.hitForce, heavyProfile.hitForce, "replica applied hitForce")
        T.equal(replicaVictim.knockedDown, true, "replica applied knockdown")
        T.equal(replicaVictim.bumpType, "", "replica never wrote BumpType('stagger')")

        -- 7. Shared & Client ZombieAggro damage-reaction locks
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update_Core.lua")
        local lockedStates = {
            "hitreaction",
            "hitreaction-knockeddown",
            "hitwhilestaggered",
            "staggerback",
            "staggerback-knockeddown",
            "falldown",
            "falldown-front",
            "knockeddown",
            "onground",
            "lunge-network",
        }
        for i = 1, #lockedStates do
            local lockedZombie = makeZombie({ actionState = lockedStates[i] })
            local requested, reason = PNC.ZombieAggro.RequestCoordinatePath(lockedZombie, 5, 5, 0)
            T.equal(requested, false, "RequestCoordinatePath must lock state: " .. lockedStates[i])
            T.truthy(string.find(tostring(reason), "action_state_locked:", 1, true) == 1,
                "RequestCoordinatePath lock reason for " .. lockedStates[i])
        end
        local freeZombie = makeZombie({ actionState = "idle" })
        local freeOk = PNC.ZombieAggro.RequestCoordinatePath(freeZombie, 5, 5, 0)
        T.equal(freeOk, true, "RequestCoordinatePath allows idle zombie")

        -- Shared pursuit must not repath while hitSettling == true
        local pursuitRepathCalls = 0
        local aggroInternal = PNC.ZombieAggro.Internal
        aggroInternal.getZombieModData = function(z) return z:getModData() end
        aggroInternal.CanWriteNativeControl = function() return true, "ProjectHoomans" end
        aggroInternal.AcquirePursuitLease = function() return true end
        aggroInternal.refreshPursuitPath = function()
            pursuitRepathCalls = pursuitRepathCalls + 1
            return true
        end
        aggroInternal.Multiplayer.publish = function() end
        aggroInternal.Multiplayer.clear = function() end
        isServer = function() return false end
        isClient = function() return false end
        T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update_Pursuit.lua")
        local settlingZombie = makeZombie({ x = 0, y = 0, actionState = "hitreaction" })
        local npcSquare = { isSomethingTo = function() return false end }
        settlingZombie.getSquare = function() return npcSquare end
        settlingZombie.isFacingObject = function() return true end
        local npcBody = makeZombie({ x = 0.8, y = 0 })
        npcBody.getSquare = function() return npcSquare end
        aggroInternal.pursueForcedTarget(settlingZombie, npcBody, attackerRecord, now, true, settlingZombie:getModData())
        T.equal(pursuitRepathCalls, 0,
            "shared pursueForcedTarget must not repath while hitSettling is true")

        -- Client ApplyCoordinateDirective must NOT repath while in staggerback / hitreaction / falldown
        isServer = function() return false end
        isClient = function() return true end
        PNC.ClientPresenceSync = { Internal = {} }
        PNC.ZombieAggroEffects = {
            Internal = {
                IsMultiplayerMode = function() return true end,
                IsManagedBody = function() return false end,
                LogPursuitDiagnostic = function() end,
                HasActivePNCBite = function() return false end,
            },
        }
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientZombieAggroController_BodyEffects_Pursuit.lua")
        local Effects = PNC.ZombieAggroEffects
        Effects.ClearHeldItems = function() end
        Effects.ClearNativeCombatTarget = function() end
        Effects.ShouldRefreshPath = function() return true end

        for i = 1, #lockedStates do
            local mpZombie = makeZombie({ x = 0, y = 0, actionState = lockedStates[i] })
            Effects.ApplyCoordinateDirective(mpZombie, 0.9, 0, 0, now, "npc-1", true)
            T.equal(mpZombie.pathRequests, 0,
                "MP ApplyCoordinateDirective must not repath during " .. lockedStates[i])
        end

        -- Client UpdateClientZombieAggro skips all damage-reaction states
        PNC.ClientPresenceSync.Internal.TargetIndex = { Reset = function() end, FindNearestBody = function() return nil end }
        PNC.ClientPresenceSync.Internal.Effects = {
            EnforceManagedSafetyGuard = function() return false end,
            ApplyCoordinateDirective = function() error("must not apply directive during damage reaction") end,
        }
        PNC.ClientPresenceSync.Internal.AggroTierMS = 50
        PNC.ClientPresenceSync.Internal.AggroTierCount = 4
        PNC.Network.ClientState = {
            zombiePursuitDirectives = {
                ["42"] = { active = true, npcId = "npc-1", x = 5, y = 0, z = 0, expiresAt = now + 5000, revision = 1 },
            },
        }
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientZombieAggroController_Targeting.lua")
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientZombieAggroController_Update.lua")
        for i = 1, #lockedStates do
            local mpZombie = makeZombie({ x = 0, y = 0, onlineID = 42, actionState = lockedStates[i] })
            local ran = PNC.ClientPresenceSync.Internal.UpdateClientZombieAggro(mpZombie, now)
            T.equal(ran, false, "UpdateClientZombieAggro must skip " .. lockedStates[i])
        end

        -- 8. Attacker NPC unfreeze: BeginClientAttackBump passes bounded leaseUntil,
        --    FinishBump caps stale 10s lease, and FinishAttackAction clears attack moveIntent hold.
        local capturedPlayOpts = nil
        PNC.Animation = {
            PlayBump = function(_, _, _, opts) capturedPlayOpts = opts end,
            ResolveBumpType = function(anim) return anim end,
        }
        PNC.ClientPresenceSync.Internal.LogClientMotionDebug = function() end
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Attack.lua")
        local atkBody = makeZombie({ x = 0, y = 0 })
        PNC.ClientPresenceSync.Internal.BeginClientAttackBump(
            { id = "npc-1", visualState = { attackFinishAt = now + 760 } },
            atkBody,
            { id = "npc-1" },
            atkBody:getModData(),
            "atk-1",
            "PNC_Attack1H1",
            now
        )
        T.truthy(capturedPlayOpts and capturedPlayOpts.leaseUntil == (now + 760),
            "BeginClientAttackBump must pass bounded attackFinishAt leaseUntil")

        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/PNC_Animation_BumpState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation/PNC_Animation_BumpLifecycle.lua")
        local staleBody = makeZombie({ x = 0, y = 0 })
        staleBody:getModData().PNC_BumpActionLease = true
        staleBody:getModData().PNC_BumpActionLeaseUntil = now + 10000
        PNC.Animation.FinishBump(staleBody, true)
        T.truthy(staleBody:getModData().PNC_BumpActionLeaseUntil <= (now + 1000),
            "FinishBump must cap stale 10s bump lease to bounded release window")

        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_Lifecycle.lua")
        local holdRecord = {
            id = "npc-hold",
            runtime = {
                attackAction = { attackKind = "melee", finishAt = now + 760 },
                moveIntent = { kind = "hold", reason = "melee_windup" },
            },
        }
        PNC.Combat.FinishAttackAction(holdRecord, atkBody)
        T.equal(holdRecord.runtime.attackAction, nil, "FinishAttackAction clears attackAction")
        T.equal(holdRecord.runtime.moveIntent, nil, "FinishAttackAction releases attack-owned moveIntent hold")

        local keepHoldRecord = {
            id = "npc-other-hold",
            runtime = {
                attackAction = { attackKind = "melee", finishAt = now + 760 },
                moveIntent = { kind = "hold", reason = "recovering_stamina_safe" },
            },
        }
        PNC.Combat.FinishAttackAction(keepHoldRecord, atkBody)
        T.truthy(keepHoldRecord.runtime.moveIntent ~= nil,
            "FinishAttackAction preserves non-attack moveIntent holds")
    end)

    T.test("companion_attack_type", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        T.addPackagePaths()

        local engaged = 0
        local avoided = 0
        local shoved = 0
        local moved = 0
        local cleared = 0
        local stealthSuspended = 0
        local immediateThreat = nil

        local owner = {
            getUsername = function() return "alice" end,
            getOnlineID = function() return 7 end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getVehicle = function() return nil end,
        }

        PNC = {
            Const = {
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                COMBAT_SHOVE_RANGE = 1.35,
                PRESENCE_LIVE = "live",
                ORDER_FOLLOW = "follow",
                FOLLOW_IDLE_ENTER_DISTANCE = 2.4,
                FOLLOW_IDLE_EXIT_DISTANCE = 3.2,
                FOLLOW_SLOT_DISTANCE = 1.5,
                FOLLOW_SLOT_LATERAL = 0.95,
                FOLLOW_SLOT_ROW_DISTANCE = 0.75,
                FOLLOW_SLOT_ROW_LATERAL = 0.2,
                FOLLOW_SLOT_STOP_DISTANCE = 0.65,
                FOLLOW_DISTANCE = 1.8,
                FOLLOW_RUN_DISTANCE = 8,
            },
            Core = {
                Now = function() return 1000 end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            BehaviorCommon = {
                GetOwner = function() return owner end,
                SetCombatTarget = function(record, target)
                    record.runtime.target = target
                    return true
                end,
                ClearCombatTarget = function(record, reason)
                    cleared = cleared + 1
                    record.runtime.target = nil
                    record.runtime.combatBlockReason = reason
                end,
                SetCombatDebug = function(record, _, reason, mode, status)
                    record.runtime.combatBlockReason = reason
                    record.runtime.combatModeResolved = mode
                    record.runtime.weaponStatus = status
                end,
                MoveRecord = function()
                    moved = moved + 1
                    return true
                end,
                HaltMovement = function() end,
            },
            BehaviorTargeting = {
                ResolveCompanionProtectionTarget = function()
                    return {
                        kind = "zombie",
                        x = 2,
                        y = 0,
                        z = 0,
                        distSq = 4,
                        immediateSelfDefense = true,
                    }
                end,
            },
            BehaviorCombat = {
                TickEngage = function()
                    engaged = engaged + 1
                end,
            },
            Combat = {
                TryShove = function()
                    shoved = shoved + 1
                    return true, "follow_no_attack_shove"
                end,
            },
            Perception = {
                FindImmediateZombieThreat = function()
                    return immediateThreat
                end,
                ResolveCompanionProtectionTarget = function()
                    return {
                        kind = "zombie",
                        x = 2,
                        y = 0,
                        z = 0,
                        distSq = 4,
                        immediateSelfDefense = true,
                    }
                end,
            },
            CombatTactics = {
                AvoidThreat = function()
                    avoided = avoided + 1
                    return true, "companion_avoiding_threat"
                end,
            },
            Stealth = {
                UpdateFollowState = function() end,
                SuspendForCombat = function(record)
                    stealthSuspended = stealthSuspended + 1
                    record.runtime.stealthActive = false
                    return true
                end,
            },
            Registry = {
                ForEach = function(callback)
                    callback(PNC.TestRecord)
                end,
                MarkDirty = function() end,
            },
        }

        T.load(
            ROOT
                .. "Behaviors/BehaviorCompanion/PNC_BehaviorCompanion.lua"
        )

        local record = {
            id = "companion",
            alive = true,
            ownerUsername = "alice",
            ownerOnlineID = 7,
            attackType = "none",
            presenceState = "live",
            x = 4,
            y = 0,
            z = 0,
            orderSpec = { kind = "follow" },
            runtime = {
                target = { kind = "zombie" },
            },
        }
        PNC.TestRecord = record

        -- Threat outside shove range: follower ignores horde and follows owner directly.
        immediateThreat = { kind = "zombie", x = 6, y = 0, z = 0, distSq = 4 }
        T.equal(PNC.BehaviorCompanion.Tick(record, {}, "FollowOwner"),
            true, "don't attack follow tick handled")
        T.equal(avoided, 0, "don't attack should not flee with AvoidThreat")
        T.equal(engaged, 0, "don't attack engaged a target")
        T.equal(shoved, 0, "don't attack should not shove distant threat")
        T.equal(moved, 1, "don't attack should continue following owner")
        T.equal(record.runtime.target, nil, "don't attack retained combat target")
        T.equal(record.activeBehavior, "FollowOwner:moving",
            "don't attack keeps following owner")

        -- Immediate zombie inside shove range: follower pushes threat without engaging.
        immediateThreat = { kind = "zombie", x = 4.8, y = 0, z = 0, distSq = 0.64 }
        T.equal(PNC.BehaviorCompanion.Tick(record, {}, "FollowOwner"),
            true, "don't attack shove tick handled")
        T.equal(shoved, 1, "don't attack should push nearby threat")
        T.equal(engaged, 0, "don't attack shove should not enter combat engage")
        T.equal(record.activeBehavior, "FollowOwner:push_threat",
            "push behavior label")
        T.equal(record.runtime.combatModeResolved, "none",
            "push debug combat mode")

        immediateThreat = nil
        record.attackType = "auto"
        record.runtime.stealthActive = true
        T.equal(PNC.BehaviorCompanion.Tick(record, {}, "FollowOwner"),
            true, "auto attack follow tick handled")
        T.equal(engaged, 1, "auto attack did not engage")
        T.equal(avoided, 0, "auto attack used avoid-only branch")
        T.truthy(cleared >= 1, "don't attack did not clear combat state")
        T.equal(stealthSuspended, 1,
            "combat target did not suspend follow stealth")
        T.equal(record.runtime.stealthActive, false,
            "combat engagement retained sneak locomotion")
    end)

    T.test("companion_owner_defense", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception.lua")
        local spatialQueries = 0

        local owner = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        local passiveZombie = {
            isZombie = function() return true end,
            isDead = function() return false end,
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getTarget = function() return nil end,
            getModData = function()
                return { PNC_ZombieID = "passive" }
            end,
        }

        local attackingZombie = {
            isZombie = function() return true end,
            isDead = function() return false end,
            getX = function() return 2 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getTarget = function() return owner end,
            getModData = function()
                return { PNC_ZombieID = "owner_attacker" }
            end,
        }

        PNC = {
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
            },
            Core = {
                Now = function() return 1000 end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return dx * dx + dy * dy
                end,
                IsManagedNPCBody = function() return false end,
                ResolvePlayerByOnlineID = function() return owner end,
                ResolvePlayerByUsername = function() return nil end,
            },
            SpatialIndex = {
                QueryZombies = function()
                    spatialQueries = spatialQueries + 1
                    return { passiveZombie, attackingZombie }
                end,
                GetZombieID = function(zombie)
                    return zombie:getModData().PNC_ZombieID
                end,
            },
            Registry = {
                Get = function() return nil end,
                GetLiveZombie = function() return nil end,
            },
            Relationships = {},
            Stealth = {
                ShouldSuppressCompanionCombat = function()
                    return true
                end,
            },
        }

        T.load(FILE)

        local record = {
            id = "companion",
            ownerOnlineID = 7,
            x = 3,
            y = 0,
            z = 0,
            hostility = {
                attackZombies = true,
            },
            runtime = {
                stealthActive = true,
            },
        }

        local target = PNC.Perception.ResolveCompanionTarget(record)
        T.truthy(target ~= nil, "owner attacker was suppressed by follow stealth")
        T.truthy(target.kind == "zombie", "owner attacker target kind")
        T.truthy(target.zombieId == "owner_attacker", "wrong owner-defense zombie")
        T.truthy(target.threatening == true, "owner attacker was not prioritized")
        T.truthy(target.defendingOwner == true, "owner-defense marker missing")

        local secondRecord = {
            id = "companion_2",
            ownerOnlineID = 7,
            x = 4,
            y = 0,
            z = 0,
            hostility = {
                attackZombies = true,
            },
            runtime = {},
        }
        T.truthy(PNC.Perception.ResolveCompanionTarget(secondRecord).zombieId
            == "owner_attacker", "shared owner threat cache lost its target")
        T.truthy(spatialQueries == 1,
            "companions with one owner repeated the same spatial threat query")
    end)

    T.test("firearm_anchor", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "client",
            "PNC/UI/Nameplates/PNC_NameplateFirearmAnchor.lua"
        )

        local now = 1000
        local lineCount = 0
        local textCount = 0
        local facingState = { x = 1, y = 0 }
        local facingVector = {
            getX = function() return facingState.x end,
            getY = function() return facingState.y end,
        }
        local body = {
            getForwardDirection = function() return facingVector end,
        }
        local manager = {
            playerIndex = 0,
            x = 100,
            y = 20,
        }

        function manager:drawLine2()
            lineCount = lineCount + 1
        end

        function manager:drawText()
            textCount = textCount + 1
        end

        getTimeInMillis = function() return now end
        getCore = function()
            return {
                getZoom = function() return 2 end,
            }
        end
        UIFont = { Small = {} }
        Events = nil
        PNC = {}

        T.load(FILE)

        local Anchor = PNC.NameplateFirearmAnchor
        Anchor.Config.sideOffset = 18
        local cache = Anchor.Update(
            body,
            "npc_anchor",
            0,
            manager.x,
            manager.y,
            2,
            300,
            400,
            300,
            500,
            10,
            20,
            0
        )
        T.truthy(cache, "nameplate anchor cached")
        local renderX, renderY = Anchor.GetRenderMuzzle(body, "npc_anchor")
        T.truthy(
            math.abs(renderX - 859.0322) < 0.1,
            "cached muzzle render X includes the side-relative offset"
        )
        T.truthy(
            math.abs(renderY - 957.6158) < 0.1,
            "cached muzzle render Y includes the shoulder and side offsets"
        )
        local debugState = Anchor.GetDebugState(body, "npc_anchor")
        T.equal(debugState.status, "LIVE", "coordinate inspector reports a fresh cache")
        T.equal(debugState.nameplateX, 300, "coordinate inspector reports nameplate X")
        T.equal(debugState.worldY, 20, "coordinate inspector reports world Y")
        local screenX, screenY = Anchor.GetScreenMuzzle(body, "npc_anchor")
        T.truthy(math.abs(debugState.renderX - screenX) < 0.1,
            "inspector launch X is the actual screen coordinate")
        T.truthy(math.abs(debugState.renderY - screenY) < 0.1,
            "inspector launch Y is the actual screen coordinate")
        T.truthy(math.abs(renderX - (screenX * 2)) < 0.1,
            "renderer coordinate remains correctly zoom-buffered")
        T.equal(Anchor.AdjustOffset("x", 4), 88,
            "coordinate inspector can adjust local forward offset")
        T.equal(Anchor.FlipSide(), -1,
            "coordinate inspector can flip the hand-side direction")
        Anchor.ResetOffsets()
        T.equal(Anchor.GetConfig().sideOffset, 18,
            "coordinate inspector restores default offsets")
        T.equal(Anchor.GetConfig().forwardOffset, 84,
            "coordinate inspector restores local forward offset")

        -- Turning the same body must rotate the side offset around the cached
        -- nameplate starter point instead of leaving it on a fixed screen axis.
        facingState.x = 0
        facingState.y = 1
        local rotatedX, rotatedY = Anchor.GetRenderMuzzle(body, "npc_anchor")
        T.truthy(math.abs(rotatedX - 708.7684) < 0.1,
            "rotated side offset keeps the facing-relative lateral projection")
        T.truthy(math.abs(rotatedY - 941.5161) < 0.1,
            "rotated side offset updates the isometric vertical projection")
        debugState = Anchor.GetDebugState(body, "npc_anchor")
        T.equal(debugState.localSide, 18,
            "local side coordinate remains stable after rotation")
        T.equal(debugState.facingY, 1,
            "inspector reports the current facing after rotation")
        T.truthy(debugState.sideScreenY < 0,
            "inspector reports the rotated side basis")

        T.truthy(Anchor.SetTarget(body, "npc_anchor", 0), "anchor target selected")
        T.truthy(
            Anchor.Render(
                manager,
                body,
                "npc_anchor",
                300,
                400,
                300,
                500,
                10,
                20,
                0
            ),
            "selected anchor rendered"
        )
        T.truthy(lineCount >= 4, "anchor probe draws reference lines")
        T.truthy(textCount >= 4, "anchor probe draws relative coordinates")
        local visibleTextCount = textCount
        Anchor.SetDebugTextVisible(false)
        Anchor.Render(
            manager,
            body,
            "npc_anchor",
            300,
            400,
            300,
            500,
            10,
            20,
            0
        )
        T.equal(textCount, visibleTextCount, "anchor text can be hidden independently")
        Anchor.SetDebugTextVisible(true)
        T.falsy(Anchor.ToggleTarget(body, "npc_anchor", 0), "anchor target toggled off")
        T.falsy(Anchor.IsTarget(body, "npc_anchor"), "anchor target cleared")

        now = now + 1001
        T.falsy(Anchor.Get(body, "npc_anchor"), "stale anchor is not reused")
    end)

    T.test("firearm_cadence_and_holster_stability", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        local function assertEq(actual, expected, msg)
            if actual ~= expected then
                error(string.format("%s (expected %s, got %s)", tostring(msg), tostring(expected), tostring(actual)), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then
                error(tostring(msg or "expected truthy value"), 2)
            end
        end

        local nowMs = 10000
        PNC = {
            Const = {
                RANGED_RANGE = 10,
                RANGED_AIM_BASE_MS = 460,
                RANGED_AIM_MIN_MS = 140,
                RANGED_AIM_MOVE_TOLERANCE = 0.35,
                COMBAT_STANCE_HOLD_MS = 6000,
            },
            Core = {
                Now = function() return nowMs end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                    return dx * dx + dy * dy
                end,
            },
            Skills = { GetLevel = function() return 4 end },
            Firearms = {},
            Combat = { Internal = {} },
            CombatResolution = {},
            CombatTactics = {
                Internal = {
                    AssessThreat = function() return { visiblePressureCount = 0 } end,
                },
                IsFriendlyFireSafe = function() return true, "clear" end,
            },
            Equipment = { Internal = {} },
            Visuals = {},
        }

        require "PNC/Core/Combat/PNC_Combat_Firearms/PNC_Combat_Firearms_Descriptors"
        require "PNC/Core/Combat/PNC_Combat_Firearms/PNC_Combat_Firearms_State"
        require "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_RangedOutcome"
        require "PNC/Core/Combat/CombatTactics/PNC_CombatTactics_RangedReadiness"
        local Stance = require "PNC/Core/Combat/PNC_Combat_Stance"

        local Firearms = PNC.Firearms
        local Tactics = PNC.CombatTactics

        local function makeGun(fullType, opts)
            opts = opts or {}
            return {
                getFullType = function() return fullType end,
                getFireMode = function() return opts.fireMode end,
                getFireModePossibilities = function() return opts.modes end,
                getRecoilDelay = function() return opts.recoilDelay end,
                getCyclicRateMultiplier = function() return opts.cyclic end,
                isRackAfterShoot = function() return opts.rack == true end,
                getMaxAmmo = function() return opts.cap or 10 end,
            }
        end

        local rec = { id = "npc_gunner", alive = true, x = 10, y = 10, z = 0, runtime = {} }

        local dAuto = Firearms.Describe(rec, makeGun("Base.AssaultRifle", { fireMode = "Auto", recoilDelay = 12 }))
        local dPistol = Firearms.Describe(rec, makeGun("Base.Pistol", { fireMode = "Single", recoilDelay = 18 }))
        local dRevolver = Firearms.Describe(rec, makeGun("Base.Revolver", { fireMode = "Single", recoilDelay = 28 }))
        local dDB = Firearms.Describe(rec, makeGun("Base.DoubleBarrelShotgun", { fireMode = "Single", recoilDelay = 45 }))
        local dPump = Firearms.Describe(rec, makeGun("Base.Shotgun", { fireMode = "Single", recoilDelay = 50, rack = true }))
        local dBolt = Firearms.Describe(rec, makeGun("Base.VarmintRifle", { fireMode = "Single", recoilDelay = 65, rack = true }))

        assertEq(dAuto.cadenceClass, "auto", "M16 should classify as auto")
        assertEq(dAuto.isAutomatic, true, "M16 should be marked automatic")
        assertTruthy(dAuto.burstSize >= 3, "Automatic rifle should configure burst size")
        assertEq(dPistol.cadenceClass, "semipistol", "M9 should classify as semipistol")
        assertEq(dRevolver.cadenceClass, "revolver", "Revolver should classify as revolver")
        assertEq(dDB.cadenceClass, "dbshotgun", "Double-barrel should classify as dbshotgun")
        assertEq(dPump.cadenceClass, "pump_shotgun", "Pump shotgun should classify as pump_shotgun")
        assertEq(dBolt.cadenceClass, "bolt_rifle", "Bolt-action rifle should classify as bolt_rifle")

        assertTruthy(dAuto.fireCooldownMs < dPistol.fireCooldownMs, "Auto rifle must fire faster than semi pistol")
        assertTruthy(dPistol.fireCooldownMs < dRevolver.fireCooldownMs, "Semi pistol must fire faster than revolver")
        assertTruthy(dDB.fireCooldownMs < dPump.fireCooldownMs, "Double-barrel must tap faster than pump shotgun")
        assertTruthy(dPump.fireCooldownMs < dBolt.fireCooldownMs, "Pump shotgun must cycle faster than bolt rifle")
        assertTruthy(dAuto.shotDurationMs < 200, "Auto rifle action duration must stay short for rapid fire")

        -- Follow-up shot aim settle should be much faster than initial aim settle.
        local target = { kind = "zombie", zombieId = 99, x = 15, y = 10, distSq = 25 }
        local okFirst = Tactics.CanTakeRangedShot(rec, target)
        assertEq(okFirst, false, "Initial aim should require settle time")
        local initialSettle = rec.runtime.combatAim.settleMs

        Tactics.MarkRangedShot(rec, dAuto.followUpAimScale)
        nowMs = nowMs + 100
        local okFollow = Tactics.CanTakeRangedShot(rec, target)
        local followSettle = rec.runtime.combatAim.settleMs
        assertTruthy(followSettle < initialSettle * 0.4, "Follow-up auto shot settle should be much shorter than initial aim")
        assertEq(okFollow, true, "Follow-up auto shot should be ready quickly without re-aiming from scratch")

        -- Holster stability: ApplyCombatState must keep weapon drawn during active CombatStance
        -- AND stay idempotent across fresh snapshot recordViews via body modData.
        local refreshCount = 0
        local presentCalls = 0
        PNC.Visuals.RefreshModel = function() refreshCount = refreshCount + 1 end
        PNC.Equipment.PRESENTATION_REVISION = 1
        PNC.Equipment.EnsureRecordEquipment = function() return { primaryFullType = "Base.AssaultRifle" } end
        PNC.Equipment.Internal.isNetworkedGame = function() return false end
        PNC.Equipment.Internal.peekWeaponDescriptor = function(ft)
            return { fullType = ft, hasWeapon = true, isContainer = false }
        end
        PNC.Equipment.Internal.buildWeaponDescriptor = function(ft)
            return { fullType = ft, hasWeapon = true, isContainer = false }
        end
        PNC.Equipment.Internal.isPrimaryHandStateCurrent = function() return true end
        PNC.Equipment.Internal.applyCombatPresentation = function(z, r, eq, desc, held)
            presentCalls = presentCalls + 1
            r.runtime = r.runtime or {}
            r.runtime.equipmentAttackModeApplied = held == true
            r.runtime.equipmentPresentationRevision = PNC.Equipment.PRESENTATION_REVISION
            return true, "ok", "ok"
        end

        require "PNC/Core/Equipment/PNC_Equipment/PNC_Equipment_CombatState"

        local modData = {}
        local fakeBody = { getModData = function() return modData end }
        Stance.Maintain(rec, nowMs)

        local ok1, reason1 = PNC.Equipment.ApplyCombatState(fakeBody, rec, true)
        assertEq(ok1, true, "Initial armed ApplyCombatState should succeed")
        assertEq(presentCalls, 1, "Initial presentation should apply once")

        -- Stray call with attackMode=false while CombatStance is still armed must NOT holster!
        local ok2, reason2 = PNC.Equipment.ApplyCombatState(fakeBody, rec, false)
        assertEq(ok2, true, "ApplyCombatState(false) during active CombatStance should succeed")
        assertEq(reason2, "unchanged", "Weapon must remain drawn (unchanged) while CombatStance is armed")
        assertEq(presentCalls, 1, "Must not re-holster during active CombatStance")

        -- Fresh temporary snapshot recordView with empty runtime must STILL be idempotent via body modData!
        local freshRecordView = { id = rec.id, alive = true, runtime = {} }
        local ok3, reason3 = PNC.Equipment.ApplyCombatState(fakeBody, freshRecordView, true)
        assertEq(ok3, true, "Snapshot recordView ApplyCombatState should succeed")
        assertEq(reason3, "unchanged", "Fresh snapshot recordView must not clear/re-equip hands")
        assertEq(presentCalls, 1, "Body presentation must not thrash across presence snapshots")
        assertEq(refreshCount, 1, "RefreshModel must not be spammed on unchanged presentation")

        -- Continuous ranged aiming: armed firearm keeps PNCRangedAiming=true and upgrades Walk -> WalkAim.
        require "PNC/Core/Visuals/PNC_Animation/PNC_Animation_LocomotionVariables"
        local AnimInternal = PNC.Animation.Internal
        local animVars = { PNCPrimaryType = "handgun" }
        local animBody = {
            getVariableString = function(_, k) return animVars[k] end,
            setVariable = function(_, k, v) animVars[k] = v end,
        }

        local walkOut, aimingOut = AnimInternal.resolveContinuousRangedAim(animBody, rec, "Walk", false)
        assertEq(aimingOut, true, "Armed handgun NPC should continuously aim")
        assertEq(animVars.PNCRangedAiming, true, "PNCRangedAiming should be set true for IdleAimHandgun")
        assertEq(walkOut, "WalkAim", "Walking while armed with handgun should use WalkAim")

        local runOut, aimingRun = AnimInternal.resolveContinuousRangedAim(animBody, rec, "Run", false)
        assertEq(aimingRun, true, "Running armed handgun NPC still keeps PNCRangedAiming flag")
        assertEq(runOut, "Run", "Full sprint should preserve Run walkType")

        Stance.Clear(rec)
        local relaxedWalk, relaxedAim = AnimInternal.resolveContinuousRangedAim(animBody, rec, "Walk", false)
        assertEq(relaxedAim, false, "Cleared combat stance should lower weapon aim")
        assertEq(animVars.PNCRangedAiming, false, "PNCRangedAiming should reset to false out of combat")
        assertEq(relaxedWalk, "Walk", "Out-of-combat walking should return normal Walk")

        -- Regression: even if CombatStance is still armed, a body whose gun is holstered
        -- (empty primary hand) must NEVER enter PNCRangedAiming / WalkAim.
        Stance.Maintain(rec, 4000)
        local holsteredVars = { PNCPrimaryType = "rifle", PNCRangedAiming = true }
        local holsteredBody = {
            getVariableString = function(_, k) return holsteredVars[k] end,
            setVariable = function(_, k, v) holsteredVars[k] = v end,
            getPrimaryHandItem = function() return nil end,
        }
        local holsteredWalk, holsteredAim = AnimInternal.resolveContinuousRangedAim(
            holsteredBody, rec, "Walk", false
        )
        assertEq(holsteredAim, false, "Holstered rifle (empty primary hand) must not aim empty air")
        assertEq(holsteredVars.PNCRangedAiming, false, "PNCRangedAiming must be false when primary hand is empty")
        assertEq(holsteredWalk, "Walk", "Holstered rifle must walk normally instead of WalkAim")

        -- Regression: NPC undergoing suicide keeps CombatStance (weapon in hand) during
        -- forced holster checks, while resolveContinuousRangedAim keeps PNCRangedAiming=false
        -- so WalkAim/IdleAim never fights the suicide animation scene.
        local suicideRec = { id = "npc_suicide_guard", alive = true, runtime = { suicideState = { phase = "resolve" } } }
        Stance.Maintain(suicideRec, 4000)
        local suicideVars = { PNCPrimaryType = "handgun", PNCRangedAiming = true }
        local suicideBody = {
            getVariableString = function(_, k) return suicideVars[k] end,
            setVariable = function(_, k, v) suicideVars[k] = v end,
            getPrimaryHandItem = function() return { getFullType = function() return "Base.Pistol" end } end,
        }
        local suicideWalk, suicideAim = AnimInternal.resolveContinuousRangedAim(
            suicideBody, suicideRec, "Walk", false
        )
        assertEq(suicideAim, false, "Suicide scene must not be overridden by continuous ranged aiming")
        assertEq(suicideVars.PNCRangedAiming, false, "PNCRangedAiming must be false during suicide scene")
        assertEq(suicideWalk, "Walk", "Suicide scene must not upgrade walkType to WalkAim")

        print("PASS: pnc_firearm_cadence_and_holster_stability_smoke")
    end)

    T.test("firearm_effects", function()
        -- uses shared kernel T
        local SHARED_FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_FirearmEffects.lua")
        local CLIENT_FILE = T.path("ProjectHoomans", "client", "PNC/PNC_ClientFirearmEffects.lua")

        local now = 1000
        local published
        local worldNoise
        local auditEvents = {}
        local ammoKey = {
            getItemKey = function() return "ModdedAmmo.556Tracer" end,
        }
        local weapon = {
            getFullType = function() return "ModdedGuns.TestRifle" end,
            getAmmoType = function() return ammoKey end,
            getClipSize = function() return 30 end,
            getAmmoPerShoot = function() return 2 end,
            getSwingSound = function() return "ModdedRifleShot" end,
            getSoundRadius = function() return 95 end,
            getSoundVolume = function() return 48 end,
            getSoundGain = function() return 0.8 end,
            getProjectileCount = function() return 3 end,
            getProjectileSpread = function() return 1.5 end,
            getMaxRange = function() return 18 end,
            isPiercingBullets = function() return true end,
            getImpactSound = function() return "ModdedBulletImpact" end,
            getShellFallSound = function() return "ModdedShellFall" end,
            isManuallyRemoveSpentRounds = function() return false end,
            isRackAfterShoot = function() return false end,
        }
        local shooter = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            isOutside = function() return true end,
            addWorldSoundUnlessInvisible = function(_, radius, volume, stress)
                worldNoise = { radius = radius, volume = volume, stress = stress }
            end,
        }

        getScriptManager = function()
            return {
                getItem = function() return nil end,
            }
        end
        getSandboxOptions = nil
        isServer = function() return true end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_FIREARM_SHOT = "FirearmShot",
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
            },
            PerformanceScalingDiagnostics = {
                FirearmAuditEnabled = true,
                LogFirearmAudit = function(eventName)
                    auditEvents[eventName] = (auditEvents[eventName] or 0) + 1
                    return true
                end,
            },
            Firearms = {},
            Network = {
                GetZombieOnlineID = function() return 77 end,
                BroadcastFirearmShot = function(payload)
                    published = payload
                    return true
                end,
            },
        }

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Firearms.lua"))
        T.load(SHARED_FILE)

        local record = {
            id = "npc_modded_rifle",
            x = 10,
            y = 20,
            z = 0,
            equipment = { primaryFullType = "ModdedGuns.TestRifle" },
            runtime = {},
        }
        local emitted, payload = PNC.FirearmEffects.Emit(record, shooter, {
            kind = "zombie",
            x = 16,
            y = 22,
            z = 0,
        }, weapon)
        T.equal(emitted, true, "authoritative shot emitted")
        T.equal(payload, published, "published payload identity")
        T.equal(payload.shotId, "npc_modded_rifle:body:1:1000", "shot sequence")
        T.equal(payload.weaponFullType, "ModdedGuns.TestRifle", "modded weapon type")
        T.equal(payload.ammoType, "ModdedAmmo.556Tracer", "ItemKey ammo type")
        T.equal(payload.ammoPerShot, 2, "modded ammo consumption metadata")
        T.equal(payload.shotSound, "ModdedRifleShot", "modded weapon sound")
        T.equal(payload.projectileCount, 3, "modded projectile count")
        T.equal(payload.projectileSpread, 1.5, "modded projectile spread")
        T.equal(payload.shellFallSound, "ModdedShellFall", "modded shell sound")
        T.equal(worldNoise.radius, 95, "weapon-driven world noise radius")
        T.equal(worldNoise.volume, 48, "weapon-driven world noise volume")
        T.truthy(auditEvents.emit_start, "firearm audit recorded authority entry")
        T.truthy(auditEvents.payload_built, "firearm audit recorded payload build")
        T.truthy(auditEvents.emit_complete, "firearm audit recorded authority dispatch")

        local played = {}
        local rendered = 0
        local renderLines = {}
        local muzzleFlash = 0
        local nativeTracerCalls = 0
        local anchorAvailable = false
        local currentUseWeapon
        local controller
        local removedLights = 0
        local lightCreated = 0
        local lastLight
        local impactSound
        local freeEmitterSound
        local liveWeapon = {
            getFullType = function() return "ModdedGuns.TestRifle" end,
            isAimedFirearm = function() return true end,
            getMuzzleFlashModelKey = function() return "MuzzleFlash" end,
            getAmmoType = function() return ammoKey end,
            getMaxRange = function() return 18 end,
            getProjectileCount = function() return 3 end,
            getProjectileSpread = function() return 1.5 end,
            getSwingSound = function() return "LiveModdedRifleShot" end,
            getShellFallSound = function() return "LiveModdedShellFall" end,
            isTwoHandWeapon = function() return true end,
            getStaticModel = function() return nil end,
        }
        local emitter = {
            playSound = function(_, sound)
                played[#played + 1] = sound
            end,
        }
        local body = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getAnimAngleRadians = function() return 0 end,
            getPrimaryHandItem = function() return liveWeapon end,
            getUseHandWeapon = function() return currentUseWeapon end,
            setUseHandWeapon = function(_, value) currentUseWeapon = value end,
            getAttackingWeapon = function() return currentUseWeapon end,
            updateBallistics = function() controller = {} end,
            getBallisticsController = function() return controller end,
            getAnimationPlayer = function()
                return { isReady = function() return true end }
            end,
            getEmitter = function() return emitter end,
        }
        local cell = {
            addLamppost = function(_, light)
                lightCreated = lightCreated + 1
                lastLight = light
            end,
            removeLamppost = function() removedLights = removedLights + 1 end,
            getGridSquare = function()
                return {
                    getX = function() return 10 end,
                    getY = function() return 20 end,
                    getZ = function() return 0 end,
                    playSound = function(_, sound) impactSound = sound end,
                }
            end,
        }

        PNC.Network.FindZombieByOnlineID = function() return body end
        PNC.ClientPresenceSync = { BodyByID = {} }
        getTexture = function() return {} end
        getCell = function() return cell end
        getCore = function()
            return {
                getZoom = function() return 1 end,
            }
        end
        getRenderer = function()
            return {
                render = function()
                    rendered = rendered + 1
                end,
                renderline = function(_, _, x1, y1, x2, y2)
                    rendered = rendered + 1
                    renderLines[#renderLines + 1] = {
                        x1 = x1,
                        y1 = y1,
                        x2 = x2,
                        y2 = y2,
                    }
                end,
            }
        end
        getWorld = function()
            return {
                getFreeEmitter = function()
                    return {
                        playSound = function(_, sound)
                            freeEmitterSound = sound
                            return 91
                        end,
                        setVolume = function() end,
                    }
                end,
            }
        end
        ISCoordConversion = {
            ToScreen = function(x, y, z)
                return (x * 10) - (y * 10), ((x + y) * 5) - (z * 10)
            end,
        }
        IsoLightSource = {
            new = function(...) return { args = { ... } } end,
        }
        Events = {
            OnTick = { Add = function() end },
            OnPreUIDraw = { Add = function() end },
            OnResetLua = { Add = function() end },
        }
        local nativeEffectsManager = {
            startMuzzleFlash = function() muzzleFlash = muzzleFlash + 1 end,
        }
        local nativeBulletTracerEffects = {
            addEffect = function()
                nativeTracerCalls = nativeTracerCalls + 1
                return {}
            end,
        }
        zombie = {
            EffectsManager = {
                getInstance = function() return nativeEffectsManager end,
            },
            iso = {
                objects = {
                    IsoBulletTracerEffects = {
                        getInstance = function() return nativeBulletTracerEffects end,
                    },
                },
            },
        }

        PNC.NameplateFirearmAnchor = {
            GetRenderMuzzle = function()
                if not anchorAvailable then return nil, nil, nil end
                return 1234, 5678, {}
            end,
            GetScreenDirection = function()
                return 0.6, 0.8
            end,
        }
        isServer = function() return false end
        isIngameState = function() return true end
        T.load(CLIENT_FILE)

        T.equal(PNC.ClientFirearmEffects.Play(payload), true, "client shot rendered")
        T.equal(played[1], "LiveModdedRifleShot", "live equipped gun sound preferred")
        T.equal(played[2], "LiveModdedShellFall", "live equipped shell sound preferred")
        T.equal(muzzleFlash, 1, "native muzzle flash used")
        T.equal(nativeTracerCalls, 3, "native projectile count rendered")
        T.equal(currentUseWeapon, nil, "temporary native weapon state restored")
        T.equal(#PNC.ClientFirearmEffects.ActiveLights, 0, "fallback light avoided beside native flash")
        T.equal(#PNC.ClientFirearmEffects.ActiveTracers, 0, "fallback tracer avoided beside native tracer")
        T.equal(impactSound, "ModdedBulletImpact", "weapon impact sound")
        T.equal(PNC.ClientFirearmEffects.Play(payload), false, "duplicate shot ignored")
        PNC.ClientFirearmEffects.OnPreUIDraw()
        T.equal(rendered, 0, "native tracers bypass screen-space renderer")
        PNC.ClientFirearmEffects.OnPreUIDraw()
        T.equal(rendered, 0, "native tracers remain outside fallback renderer")
        PNC.ClientFirearmEffects.OnTick()
        PNC.ClientFirearmEffects.OnTick()
        T.equal(#PNC.ClientFirearmEffects.ActiveLights, 0, "muzzle light cleaned")
        T.equal(removedLights, 0, "native muzzle light is engine-owned")

        -- A tracked shooter must render Hoomans' own effect path, but the origin has to
        -- be the world-space barrel tip, not the nameplate anchor. The expected tip is
        -- derived here from the fixture geometry and the documented bore constants,
        -- independently of the module: shooter (10,20) aiming at (16,22), so the unit
        -- bearing is (6,2)/sqrt(40); 0.55 tiles along that bore, 0.05 tiles to the
        -- right of it, and 0.45 tiles up from the floor.
        anchorAvailable = true
        PNC.Network.FindZombieByOnlineID = function() return body end
        local boreSpan = math.sqrt((6 * 6) + (2 * 2))
        local boreX, boreY = 6 / boreSpan, 2 / boreSpan
        local tipX = 10 + (boreX * 0.55) - (boreY * 0.05)
        local tipY = 20 + (boreY * 0.55) + (boreX * 0.05)
        local tipScreenX, tipScreenY = ISCoordConversion.ToScreen(tipX, tipY, 0.45)
        local aimScreenX, aimScreenY = ISCoordConversion.ToScreen(16, 22, 0)
        local aimDX = aimScreenX - tipScreenX
        local aimDY = aimScreenY - tipScreenY
        local aimSpan = math.sqrt((aimDX * aimDX) + (aimDY * aimDY))
        local anchoredPayload = {}
        for key, value in pairs(payload) do anchoredPayload[key] = value end
        anchoredPayload.shotId = "npc_modded_rifle:anchored:1:1100"
        T.equal(PNC.ClientFirearmEffects.Play(anchoredPayload), true,
            "tracked anchored shot rendered")
        T.equal(muzzleFlash, 1, "tracked anchored shot bypasses native muzzle flash")
        T.equal(nativeTracerCalls, 3, "tracked anchored shot bypasses native tracer")
        T.near(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].x, tipScreenX, 0.0001,
            "tracked muzzle flash starts at the projected barrel tip")
        T.near(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].y, tipScreenY, 0.0001,
            "tracked muzzle flash uses barrel height, not the old 1.1-tile lift")
        T.equal(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].anchorSource,
            "world_bore", "tracked flash records the world bore origin")
        T.equal(PNC.ClientFirearmEffects.ActiveTracers[1].anchorSource,
            "world_bore", "tracked tracer records the world bore origin")
        T.near(PNC.ClientFirearmEffects.ActiveTracers[1].x, tipScreenX, 0.0001,
            "tracked tracer starts at the projected barrel tip")
        T.near(PNC.ClientFirearmEffects.ActiveTracers[1].y, tipScreenY, 0.0001,
            "tracked tracer starts at barrel height")
        -- Origin and direction must come from the same world line. That agreement is
        -- what puts the tracer on the bore instead of beside it. The middle pellet of
        -- the three-shot fan carries the unpolluted bore line; the outer two bracket it
        -- by the weapon's spread.
        local centerPellet = PNC.ClientFirearmEffects.ActiveTracers[2]
        T.near(centerPellet.x, tipScreenX, 0.0001,
            "every pellet leaves the same barrel tip")
        T.near(centerPellet.dx, aimDX / aimSpan, 0.0001,
            "centre pellet points from the barrel tip to the aim point")
        T.near(centerPellet.dy, aimDY / aimSpan, 0.0001,
            "centre pellet vertical component follows the bore line")
        T.truthy(PNC.ClientFirearmEffects.ActiveTracers[1].direction
                < centerPellet.direction
                and centerPellet.direction
                < PNC.ClientFirearmEffects.ActiveTracers[3].direction,
            "pellet spread fans around the bore line instead of displacing it")
        PNC.ClientFirearmEffects.Reset()
        local selfPayload = {}
        for key, value in pairs(anchoredPayload) do selfPayload[key] = value end
        selfPayload.shotId = "npc_modded_rifle:self:1:1100"
        selfPayload.tx = 10
        selfPayload.ty = 20
        selfPayload.tz = 0
        selfPayload.targetKind = nil
        selfPayload.projectileCount = 1
        selfPayload.projectileSpread = 0
        T.equal(PNC.ClientFirearmEffects.Play(selfPayload), true,
            "self-targeted anchored shot rendered")
        T.truthy(math.abs(PNC.ClientFirearmEffects.ActiveTracers[1].dx - 0.6) < 0.001,
            "self-targeted tracer follows the NPC forward screen X")
        T.truthy(math.abs(PNC.ClientFirearmEffects.ActiveTracers[1].dy - 0.8) < 0.001,
            "self-targeted tracer follows the NPC forward screen Y")
        do
            local effects = PNC.ClientFirearmEffects
            effects.Reset()
            anchorAvailable = false
            local groundedBody = {
                getX = function() return 45 end,
                getY = function() return 22 end,
                getZ = function() return 0 end,
            }
            PNC.CombatUnarmed = { IsGroundTarget = function(target)
                return target == groundedBody
            end }
            local grounded = assert(PNC.FirearmEffects.BuildShotPayload(record, shooter, {
                kind = "zombie", worldObject = groundedBody,
            }, weapon))
            T.equal(grounded.targetOnFloor, true, "authoritative shot captures target posture")
            grounded.projectileCount = 1
            local project = ISCoordConversion.ToScreen
            local cameraX = 0
            getCameraOffX = function() return cameraX end
            ISCoordConversion.ToScreen = function(x, y, z)
                local screenX, screenY = project(x, y, z)
                return screenX - cameraX, screenY
            end
            local startLine = #renderLines
            local beforeNative = nativeTracerCalls
            T.truthy(effects.Play(grounded), "grounded shot plays without a nameplate anchor")
            T.equal(nativeTracerCalls, beforeNative, "grounded tracer uses the low screen endpoint")
            T.equal(#effects.ActiveTracers, 1, "one projectile uses one visual")
            local tracer = effects.ActiveTracers[1]
            local targetX, targetY = project(45, 22, 0.10)
            T.equal(tracer.endX, targetX, "endpoint uses the target's position")
            T.equal(tracer.endY, targetY, "endpoint stays near the floor")
            effects.OnPreUIDraw()
            cameraX = 17
            for _ = 1, 12 do effects.OnPreUIDraw() end
            T.equal(#effects.ActiveTracers, 0, "tracer expires when it reaches the target")
            local first, second, last = renderLines[startLine + 1],
                renderLines[startLine + 2], renderLines[#renderLines]
            T.equal(second.x1 + cameraX, first.x2, "camera pan keeps adjoining segments joined")
            T.equal(second.y1, first.y2, "segments have no random height changes")
            T.equal(last.x2, math.floor(targetX - cameraX), "last segment stops at target X")
            T.equal(last.y2, math.floor(targetY), "last segment stops at target height")
            T.equal(#renderLines - startLine, math.ceil(tracer.distance / tracer.step),
                "renderer submits no segments beyond impact")
            ISCoordConversion.ToScreen = project
            getCameraOffX = nil
            anchorAvailable = true
        end

        PNC.ClientFirearmEffects.Reset()
        lightCreated = 0

        PNC.Network.FindZombieByOnlineID = function() return nil end
        local remotePayload = {}
        for key, value in pairs(payload) do remotePayload[key] = value end
        remotePayload.shotId = "npc_modded_rifle:remote:2:1100"
        remotePayload.shellFallSound = nil
        T.equal(PNC.ClientFirearmEffects.Play(remotePayload), true, "unresolved remote shot rendered")
        T.equal(freeEmitterSound, "ModdedRifleShot", "remote positional emitter uses packet weapon sound")
        T.equal(lightCreated, 1, "Bandits-compatible muzzle light created")
        T.equal(lastLight.args[8], 1, "muzzle light uses one-tick lifetime")
        T.equal(lastLight.args[4], 0.78, "muzzle light uses softened red channel")
        T.equal(lastLight.args[5], 0.68, "muzzle light uses softened green channel")
        T.equal(lastLight.args[6], 0.52, "muzzle light uses softened blue channel")
        T.equal(lastLight.args[7], 9, "muzzle light uses reduced radius")
        T.equal(#PNC.ClientFirearmEffects.ActiveMuzzleFlashes, 1,
            "fallback muzzle flash queued at the weapon-forward point")
        T.equal(#PNC.ClientFirearmEffects.ActiveTracers, 3, "fallback tracers queued")
        T.near(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].x, tipScreenX, 0.0001,
            "fallback muzzle flash uses the projected barrel tip without a live body")
        T.near(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].y, tipScreenY, 0.0001,
            "fallback muzzle flash keeps barrel height without a live body")
        T.near(PNC.ClientFirearmEffects.ActiveTracers[1].x, tipScreenX, 0.0001,
            "fallback tracer uses the projected barrel tip")
        T.near(PNC.ClientFirearmEffects.ActiveTracers[1].y, tipScreenY, 0.0001,
            "fallback tracer keeps barrel height")
        PNC.ClientFirearmEffects.OnPreUIDraw()
        T.equal(rendered > 0, true, "fallback firearm effects rendered")
        T.truthy(renderLines[1], "fallback muzzle/tracer renderline submitted")
        T.truthy(renderLines[1].x1 ~= renderLines[1].x2
            or renderLines[1].y1 ~= renderLines[1].y2,
            "fallback renderline has visible trajectory")
        local cappedPayload = {}
        for key, value in pairs(remotePayload) do cappedPayload[key] = value end
        cappedPayload.shotId = "npc_modded_rifle:remote:3:1100"
        cappedPayload.projectileCount = 16
        T.equal(PNC.ClientFirearmEffects.Play(cappedPayload), true,
            "high-count fallback shot rendered")
        T.equal(#PNC.ClientFirearmEffects.ActiveTracers, 5,
            "fallback visual projectile budget caps a high-count shot")
        T.equal(lightCreated, 2,
            "fallback light budget limits world lights in a burst")
        T.truthy(auditEvents.play_start, "firearm audit recorded client entry")
        T.truthy(auditEvents.muzzle_light_complete, "firearm audit recorded muzzle light")
        T.truthy(auditEvents.tracer_screen_queue_complete, "firearm audit recorded tracer queue")
        T.truthy(auditEvents.draw_begin, "firearm audit recorded draw entry")
        T.truthy(auditEvents.draw_renderline_complete, "firearm audit recorded renderline")

        PNC.ClientFirearmEffects.Reset()
        T.equal(
            PNC.ClientFirearmEffects.SimulateShot(body, "debug_npc", 0),
            true,
            "debug firearm simulation renders without authority or weapon state"
        )
        T.equal(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].x, 1234,
            "debug simulation uses cached muzzle anchor")
        T.equal(PNC.ClientFirearmEffects.ActiveMuzzleFlashes[1].anchorSource,
            "nameplate_relative",
            "debug simulation records the nameplate anchor source")
        T.equal(PNC.ClientFirearmEffects.ActiveTracers[1].x, 1234,
            "debug simulation starts tracer at cached muzzle anchor")
        PNC.ClientFirearmEffects.Reset()
        now = 1000
        T.equal(
            PNC.ClientFirearmEffects.ToggleSimulation(body, "debug_npc", 0),
            true,
            "debug firearm simulation toggles on"
        )
        T.truthy(
            PNC.ClientFirearmEffects.IsSimulationActive(body, "debug_npc"),
            "debug firearm simulation remains active"
        )
        now = 1500
        PNC.ClientFirearmEffects.OnTick()
        T.equal(#PNC.ClientFirearmEffects.ActiveTracers, 2,
            "active firearm simulation emits a repeated tracer")
        T.equal(
            PNC.ClientFirearmEffects.ToggleSimulation(body, "debug_npc", 0),
            false,
            "debug firearm simulation toggles off"
        )
        T.falsy(
            PNC.ClientFirearmEffects.IsSimulationActive(body, "debug_npc"),
            "debug firearm simulation stops emitting"
        )
    end)

    T.test("firearm_runtime", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Firearms.lua")

        local realismEnabled = true
        local mirroredAmmo
        local reloadAction
        local weapon = {
            getFullType = function() return "Base.TestPistol" end,
            getAmmoType = function() return "Base.Bullets9mm" end,
            getMaxAmmo = function() return 3 end,
            getAmmoPerShoot = function() return 1 end,
            getSwingSound = function() return "TestPistolShot" end,
            getSoundRadius = function() return 72 end,
            getSoundVolume = function() return 40 end,
            getProjectileCount = function() return 1 end,
            getProjectileSpread = function() return 0.25 end,
            setCurrentAmmoCount = function(_, value) mirroredAmmo = value end,
        }
        local scriptItem = {
            getClipSize = function() return 3 end,
            getAmmoType = function() return "Base.Bullets9mm" end,
            getReloadTime = function() return 10 end,
            getDisplayCategory = function() return "Firearm" end,
        }

        getScriptManager = function()
            return {
                getItem = function(_, fullType)
                    T.equal(fullType, "Base.TestPistol", "script firearm type")
                    return scriptItem
                end,
            }
        end

        local function applyOps(record, ops)
            local inv = record.inventory
            local i
            local op
            local item
            for i = 1, #ops do
                op = ops[i]
                if op.op == "update" then
                    item = inv.items[op.itemID]
                    if not item then return false end
                    if op.stack ~= nil then item.stack = op.stack end
                    if op.ammoCount ~= nil then item.ammoCount = op.ammoCount end
                elseif op.op == "remove" then
                    inv.items[op.itemID] = nil
                end
            end
            return true
        end

        PNC = {
            Sandbox = {
                CompanionAmmoRealismEnabled = function() return realismEnabled end,
            },
            Skills = {
                GetLevel = function() return 0 end,
                AddXP = function() end,
            },
            Inventory = {
                EnsureRecordInventory = function(record) return record.inventory end,
                ApplyDelta = function(record, ops) return applyOps(record, ops) end,
            },
            Animation = {
                PlayBump = function(_, _, anim)
                    T.equal(anim, "LoadPistol", "pistol reload animation")
                end,
            },
            Combat = {
                Internal = {
                    resolveWeaponItem = function() return weapon end,
                    buildAttackAction = function(record, target, attackKind, attackType, anim, _, _, extra)
                        reloadAction = extra
                        reloadAction.target = target
                        reloadAction.attackKind = attackKind
                        reloadAction.attackType = attackType
                        reloadAction.anim = anim
                        record.runtime.attackAction = reloadAction
                        return reloadAction
                    end,
                },
            },
        }

        T.load(FILE)

        local record = {
            id = "companion_firearm",
            recruited = true,
            equipment = { primaryFullType = "Base.TestPistol" },
            runtime = {},
            inventory = {
                equipped = { primary = "gun" },
                items = {
                    gun = {
                        id = "gun",
                        type = "Base.TestPistol",
                        equipSlot = "primary",
                    },
                    rounds = {
                        id = "rounds",
                        type = "Base.Bullets9mm",
                        stack = 4,
                    },
                },
            },
        }

        local fired
        local reason
        local magazine
        local descriptor = PNC.Firearms.Describe(record, weapon)
        T.equal(descriptor.ammoType, "Base.Bullets9mm", "weapon ammo type")
        T.equal(descriptor.ammoPerShot, 1, "weapon ammo per shot")
        T.equal(descriptor.shotSound, "TestPistolShot", "weapon shot sound")
        T.equal(descriptor.soundRadius, 72, "weapon noise radius")
        T.equal(descriptor.projectileCount, 1, "weapon projectile count")
        T.equal(descriptor.projectileSpread, 0.25, "weapon projectile spread")
        fired, reason, magazine = PNC.Firearms.PrepareShot(record, weapon)
        T.equal(fired, true, "first companion shot")
        T.equal(reason, "round_consumed", "first companion shot reason")
        T.equal(record.inventory.items.gun.ammoCount, 2, "weapon-derived magazine decremented")
        T.equal(magazine.capacity, 3, "weapon script clip capacity")
        T.equal(mirroredAmmo, 2, "live firearm magazine mirror")

        PNC.Firearms.PrepareShot(record, weapon)
        PNC.Firearms.PrepareShot(record, weapon)
        T.equal(record.inventory.items.gun.ammoCount, 0, "magazine exhausted")

        fired, reason = PNC.Firearms.PrepareShot(record, weapon)
        T.equal(fired, false, "empty companion firearm rejected")
        T.equal(reason, "reload_required", "inventory rounds request reload")

        local started
        started, reason = PNC.Firearms.StartReload(record, {}, { kind = "zombie" }, weapon)
        T.equal(started, true, "reload action started")
        T.equal(reason, "reload_started", "reload action reason")
        T.equal(reloadAction.attackType, "reload", "reload action type")
        T.equal(reloadAction.magazineCapacity, 3, "reload action capacity")
        T.equal(reloadAction.durationMs, 1000, "weapon reload time")

        local completed
        completed, reason = PNC.Firearms.CompleteReload(record, {}, reloadAction)
        T.equal(completed, true, "reload completed")
        T.equal(reason, "reload_complete", "full reload reason")
        T.equal(record.inventory.items.gun.ammoCount, 3, "magazine refilled to capacity")
        T.equal(record.inventory.items.rounds.stack, 1, "matching loose rounds consumed")

        local autonomous = {
            id = "hostile_firearm",
            recruited = false,
            tacticalClass = "hostile",
            equipment = { primaryFullType = "Base.TestPistol" },
            runtime = {},
            inventory = {
                equipped = { primary = "gun" },
                items = {
                    gun = {
                        id = "gun",
                        type = "Base.TestPistol",
                        equipSlot = "primary",
                        ammoCount = 0,
                    },
                },
            },
        }
        fired, reason = PNC.Firearms.PrepareShot(autonomous, weapon)
        T.equal(fired, false, "empty autonomous magazine does not fire")
        T.equal(reason, "reload_required", "autonomous infinite reserve still reloads")
        started, reason = PNC.Firearms.StartReload(autonomous, {}, { kind = "zombie" }, weapon)
        T.equal(started, true, "autonomous reload action started")
        completed, reason = PNC.Firearms.CompleteReload(autonomous, {}, reloadAction)
        T.equal(completed, true, "autonomous reload completed")
        T.equal(reason, "reload_complete_unlimited_reserve", "autonomous reserve reason")
        T.equal(autonomous.inventory.items.gun.ammoCount, 3, "autonomous magazine refilled")
        T.equal(autonomous.inventory.items.rounds, nil, "autonomous reload did not require inventory rounds")

        realismEnabled = false
        record.runtime.attackAction = nil
        record.inventory.items.gun.ammoCount = 0
        record.inventory.items.rounds = nil
        fired, reason = PNC.Firearms.PrepareShot(record, weapon)
        T.equal(fired, false, "disabled realism still honors magazine")
        T.equal(reason, "reload_required", "disabled realism uses infinite reserve reload")
        started = PNC.Firearms.StartReload(record, {}, { kind = "zombie" }, weapon)
        T.equal(started, true, "disabled-realism companion reload started")
        completed, reason = PNC.Firearms.CompleteReload(record, {}, reloadAction)
        T.equal(completed, true, "disabled-realism companion reload completed")
        T.equal(reason, "reload_complete_unlimited_reserve", "disabled realism reserve reason")
        T.equal(record.inventory.items.gun.ammoCount, 3, "disabled-realism magazine refilled")

        local debugState = PNC.Firearms.BuildDebugState(record)
        T.equal(debugState.count, 3, "debug magazine count")
        T.equal(debugState.capacity, 3, "debug magazine capacity")
        T.equal(debugState.unlimitedReserve, true, "debug infinite reserve")

        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Core = { Now = function() return 0 end }
        local NameplateDebug = T.load(
            T.path("ProjectHoomans", "client", "PNC/UI/Nameplates/PNC_NameplateDebug.lua")
        )
        local overlay = NameplateDebug.BuildText({
            presenceState = "live",
            firearmState = debugState,
            debugState = {
                weaponStatus = "ranged_ready",
                combatModeResolved = "ranged",
            },
        }, true, {})
        T.contains(overlay, "Mag: 3/3", "debug overlay magazine")
        T.contains(overlay, "Reserve: infinite", "debug overlay reserve")
    end)

    T.test("human_npc_threat_shared", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local THREAT_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_HumanNPCThreatSafeguards.lua"
        )

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
                contains = function(_, value)
                    for _, entry in ipairs(values) do
                        if entry == value then return true end
                    end
                    return false
                end,
                add = function(_, value)
                    values[#values + 1] = value
                    return true
                end,
            }
        end

        local panic = 2
        local visible = 0
        local close = 0
        local spotted = {}
        local lastSpotted = {}
        local nativeCorpseDragFlag = false
        local managedData = { PNC_NPC = true }

        local managedBody = {
            getModData = function() return managedData end,
            isZombie = function() return true end,
            isAlive = function() return true end,
            isDead = function() return false end,
            getX = function() return 2 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
            isReanimatedForGrappleOnly = function() return nativeCorpseDragFlag end,
            setReanimatedForGrappleOnly = function(_, value) nativeCorpseDragFlag = value end,
        }

        local player = {
            getPlayerNum = function() return 0 end,
            getStats = function()
                return {
                    get = function() return panic end,
                    set = function(_, _, value) panic = value end,
                    getNumVisibleZombies = function() return visible end,
                    getNumChasingZombies = function() return 0 end,
                    getNumVeryCloseZombies = function() return close end,
                }
            end,
            getMoodles = function() return { Update = function() end } end,
            getSpottedList = function() return makeList(spotted) end,
            getLastSpotted = function() return makeList(lastSpotted) end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getCell = function()
                return {
                    getZombieList = function()
                        return makeList({ managedBody })
                    end,
                }
            end,
            updateLOS = function()
                visible = 0
                close = 0
                for _, body in ipairs(spotted) do
                    if body.isZombie and body:isZombie()
                        and (not body.isReanimatedForGrappleOnly
                            or not body:isReanimatedForGrappleOnly())
                    then
                        visible = visible + 1
                        close = close + 1
                    end
                end
            end,
        }

        local ordinaryZombie = {
            getModData = function() return {} end,
            isZombie = function() return true end,
            isAlive = function() return true end,
            isDead = function() return false end,
            getX = function() return 2 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return body == managedBody
                end,
            },
        }
        CharacterStat = { PANIC = "panic" }
        instanceof = function(body, className)
            return className == "IsoZombie" and body and body.isZombie and body:isZombie()
        end
        Events = {
            OnPlayerUpdate = { Add = function() end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }
        getNumActivePlayers = function() return 1 end
        getSpecificPlayer = function() return player end
        isClient = function() return false end
        isServer = function() return true end

        T.load(THREAT_FILE)
        local safeguards = PNC.HumanNPCThreatSafeguards
        safeguards.CapturePanicBaseline(player, true)
        spotted[1] = managedBody

        safeguards.OnPlayerUpdate(player)
        player:updateLOS()
        safeguards.OnTick()
        T.equal(visible, 0, "authority LOS excludes managed human bodies")
        T.equal(close, 0, "authority close counter excludes managed human bodies")
        T.equal(panic, 2, "authority panic does not increase for managed human bodies")
        T.falsy(nativeCorpseDragFlag,
            "authority LOS lease releases the native corpse-drag flag")

        spotted[2] = ordinaryZombie
        panic = 3
        safeguards.OnPlayerUpdate(player)
        player:updateLOS()
        safeguards.OnTick()
        T.equal(visible, 1, "authority LOS keeps ordinary zombies")
        T.equal(close, 1, "authority close counter keeps ordinary zombies")
        T.equal(panic, 3, "authority panic remains available for ordinary zombies")
        T.falsy(nativeCorpseDragFlag,
            "authority LOS lease does not leak with ordinary zombies")
    end)

    T.test("immediate_npc_threat", function()
        -- uses shared kernel T
        local now = 1000
        local enemy = true
        local interruptions = 0
        local engagements = 0
        local areaFallbacks = 0

        local function body(x, y)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                isAlive = function() return true end,
            }
        end

        local victimBody = body(10, 10)
        local attackerBody = body(18, 10)
        local victim
        local attacker = {
            id = "attacker",
            alive = true,
            x = 18,
            y = 10,
            z = 0,
            runtime = {
                target = { kind = "npc", id = "victim" },
            },
        }

        victim = {
            id = "victim",
            alive = true,
            attackType = "auto",
            x = 10,
            y = 10,
            z = 0,
            hostility = { attackNPCs = false },
            runtime = {
                animationScene = {
                    id = "facility.living.sleep",
                    blocking = true,
                },
            },
            orderSpec = {
                kind = "camp",
                x = 10,
                y = 10,
                z = 0,
                radius = 3,
            },
        }

        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
                ORDER_PATROL = "patrol",
                ORDER_ROAM = "roam",
                ORDER_LUMBER = "lumber",
                ORDER_FISHING = "fishing",
                ORDER_SCAVENGE = "scavenge",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_NONE = "none",
                CAMP_ENGAGE_RADIUS = 3,
                CAMP_RADIUS = 3,
                GUARD_ENGAGE_RADIUS = 4,
                GUARD_RADIUS = 4,
                TARGET_IMMEDIATE_THREAT_RADIUS = 6,
                RANGED_RANGE = 8.5,
                TARGET_RECENT_ATTACKER_MS = 5000,
                TARGET_VISUAL_MEMORY_MS = 2200,
                TARGET_REASSESS_MS = 350,
                TARGET_SWITCH_DISTANCE_RATIO = 0.72,
                ZOMBIE_TARGET_RADIUS = 12,
                ROAM_TARGET_RADIUS = 12,
                THREAT_GUARD_SCAN_MS = 350,
                THREAT_GUARD_VALIDATE_MS = 250,
                THREAT_GUARD_RELEASE_GRACE_MS = 900,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    return { attacker }
                end,
            },
            Registry = {
                Get = function(id)
                    if id == "victim" then return victim end
                    if id == "attacker" then return attacker end
                    return nil
                end,
                GetLiveZombie = function(id)
                    if id == "victim" then return victimBody end
                    if id == "attacker" then return attackerBody end
                    return nil
                end,
            },
            Relationships = {
                AreNPCsEnemies = function(source, target, options)
                    return enemy
                        and source == victim
                        and target == attacker
                        and options
                        and options.ignoreAttackNPCPolicy == true
                end,
            },
            Stealth = {},
            Perception = {},
            AnimationScenes = {
                Interrupt = function(record, _, reason)
                    T.equal(reason, "combat", "NPC threat interrupts the passive scene")
                    interruptions = interruptions + 1
                    record.runtime.animationScene = nil
                    return true
                end,
            },
            BehaviorCompanion = {
                Internal = {
                    ResolveThreatTarget = function()
                        areaFallbacks = areaFallbacks + 1
                        return nil
                    end,
                    EngageResolvedTarget = function(record, _, target)
                        engagements = engagements + 1
                        record.runtime.target = target
                        return true
                    end,
                },
            },
            BehaviorCommon = {
                SetCombatTarget = function(record, target)
                    record.runtime.target = target
                    return true
                end,
                ClearCombatTarget = function(record)
                    record.runtime.target = nil
                end,
            },
            PerformanceScalingDiagnostics = {
                SeatingAuditEnabled = false,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Perception/PNC_Perception.lua"
        )
        PNC.Perception.CanSeeWorldObject = function()
            return true, "clear"
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Targeting.lua"
        )

        T.truthy(PNC.Perception.IsTargetThreatening(victim, {
            kind = "npc",
            id = "attacker",
        }), "active NPC target metadata identifies the victim")
        T.truthy(PNC.Relationships.AreNPCsEnemies(victim, attacker, {
            ignoreAttackNPCPolicy = true,
        }), "direct aggression relationship bypasses initiation policy")
        local visible = PNC.Perception.CanSeeWorldObject(victim, attackerBody)
        T.equal(visible, true, "active NPC body is visible")
        local direct = PNC.Perception.FindImmediateNPCThreat(victim)
        T.truthy(direct and direct.kind == "npc" and direct.id == "attacker",
            "actively attacking NPC was found as an immediate threat")
        T.equal(direct.immediateSelfDefense, true,
            "direct NPC aggression is marked as self-defense")

        local resolved = PNC.BehaviorTargeting.ResolveImmediateNPCThreat(victim)
        T.truthy(resolved and resolved.kind == "npc",
            "immediate NPC target resolver returned the active attacker")
        T.equal(resolved.immediateSelfDefense, true,
            "direct NPC aggression is marked as self-defense")

        T.truthy(
            PNC.Perception.RememberAttacker(victim, {
                attackerKind = "npc",
                attackerID = "attacker",
            }, now),
            "NPC damage is remembered for direct self-defense")
        resolved = PNC.BehaviorTargeting.ResolveImmediateNPCThreat(victim)
        T.equal(resolved.kind, "npc",
            "recent NPC damage resolves even when attackNPCs is disabled")

        enemy = false
        T.falsy(PNC.Perception.FindImmediateNPCThreat(victim),
            "friendly NPC does not become an immediate threat")
        enemy = true
        victim.runtime.recentThreat = nil
        attacker.runtime.target = nil
        T.falsy(PNC.Perception.FindImmediateNPCThreat(victim),
            "nearby enemy NPC that is not attacking is ignored")
        attacker.runtime.target = { kind = "npc", id = "victim" }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard.lua"
        )
        local ThreatGuard = PNC.BehaviorThreatGuard

        T.truthy(ThreatGuard.Tick(victim, {}, now),
            "passive camp owner enters threat guard for an attacking NPC")
        T.equal(victim.activeBehavior, "CombatGuard:engaged",
            "NPC self-defense owns the behavior tick")
        T.equal(victim.runtime.target.kind, "npc",
            "threat guard stores the hostile NPC target")
        T.equal(engagements, 1,
            "NPC self-defense enters the shared combat handoff")
        T.equal(interruptions, 1,
            "sleeping presentation is interrupted for NPC self-defense")
        T.equal(areaFallbacks, 0,
            "direct NPC aggression preempts ordinary area defense")
    end)

    T.test("live_travel_threat", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local now = 1000
        local nearbyZombieCount = 1
        local recentAttacker
        local moveCalls = {}
        local combatCalls = 0
        local clearAggroCalls = 0
        local advanceCalls = 0
        local tickLiveCalls = 0
        local liveState = "en_route"

        PNC = {
            Const = {
                ORDER_TRAVEL = "travel",
                PRESENCE_LIVE = "live",
                LIVE_TRAVEL_STEALTH_NEAR_RADIUS = 7,
                LIVE_TRAVEL_STEALTH_HORDE_RADIUS = 12,
                LIVE_TRAVEL_STEALTH_HORDE_COUNT = 3,
                LIVE_TRAVEL_STEALTH_SCAN_MS = 350,
                LIVE_TRAVEL_STEALTH_CLEAR_DELAY_MS = 2500,
            },
            Core = {
                Now = function() return now end,
                DistanceSq = function(ax, ay, bx, by)
                    return ((ax - bx) ^ 2) + ((ay - by) ^ 2)
                end,
                LogRecordDebug = function() end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Perception = {
                CountZombiesInFrame = function()
                    return nearbyZombieCount
                end,
                ResolveRecentAttacker = function()
                    return recentAttacker
                end,
            },
            ZombieAggro = {
                ClearForNPCBody = function()
                    clearAggroCalls = clearAggroCalls + 1
                end,
            },
            BehaviorCommon = {
                SetCombatTarget = function(record, target)
                    record.runtime = record.runtime or {}
                    record.runtime.target = target
                    return true
                end,
                ClearCombatTarget = function(record)
                    record.runtime = record.runtime or {}
                    record.runtime.target = nil
                end,
                MoveRecord = function(_, _, x, y, z, mode)
                    moveCalls[#moveCalls + 1] = {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                    }
                end,
                HaltMovement = function() end,
            },
            BehaviorCombat = {
                TickEngage = function(_, _, target)
                    combatCalls = combatCalls + 1
                    T.truthy(target == recentAttacker, "travel combat changed attacker")
                end,
            },
            Animation = {
                Apply = function() end,
            },
            NavigationRouter = {
                Clear = function() end,
            },
        }

        PNC.Travel = {
            Service = {
                Get = function(record)
                    return record.travel
                end,
                WorldHour = function()
                    return 10
                end,
                Advance = function()
                    advanceCalls = advanceCalls + 1
                end,
                TickLive = function()
                    tickLiveCalls = tickLiveCalls + 1
                    return {
                        x = 20,
                        y = 30,
                        z = 0,
                        mode = "walk",
                        stopDistance = 0.5,
                    }, liveState
                end,
            },
        }

        T.load(ROOT .. "Stealth/PNC_Stealth.lua")
        T.load(ROOT .. "Behaviors/PNC_Behavior_Travel.lua")

        local zombie = {
            zombiesDontAttack = false,
            setZombiesDontAttack = function(self, value)
                self.zombiesDontAttack = value == true
            end,
        }
        local record = {
            id = "traveler",
            x = 10,
            y = 10,
            z = 0,
            presenceState = "live",
            runtime = {},
            travel = {
                journeyId = "journey-1",
                state = "en_route",
            },
        }

        T.truthy(PNC.BehaviorTravel.Tick(record, zombie), "live travel was not handled")
        T.truthy(#moveCalls == 1 and moveCalls[1].mode == "sneak", "nearby zombie did not switch live travel to sneak")
        T.truthy(zombie.zombiesDontAttack == true, "travel stealth did not protect the live body")
        T.truthy(clearAggroCalls == 1, "travel stealth did not clear existing zombie aggro")

        now = 1100
        recentAttacker = {
            kind = "zombie",
            zombieId = "zed-1",
            x = 11,
            y = 10,
            z = 0,
            distSq = 1,
            visible = true,
        }
        local movesBeforeCombat = #moveCalls
        local travelTicksBeforeCombat = tickLiveCalls
        T.truthy(PNC.BehaviorTravel.Tick(record, zombie), "travel combat was not handled")
        T.truthy(combatCalls == 1, "recent attacker did not preempt live travel")
        T.truthy(#moveCalls == movesBeforeCombat, "journey movement continued during combat")
        T.truthy(tickLiveCalls == travelTicksBeforeCombat, "journey advanced during combat")
        T.truthy(record.runtime.target == recentAttacker, "recent attacker was not bound as combat target")
        T.truthy(zombie.zombiesDontAttack == false, "combat did not restore zombie attack eligibility")

        now = 7000
        nearbyZombieCount = 0
        recentAttacker = nil
        T.truthy(PNC.BehaviorTravel.Tick(record, zombie), "travel did not resume")
        T.truthy(#moveCalls == movesBeforeCombat + 1, "journey movement did not resume after combat")
        T.truthy(moveCalls[#moveCalls].mode == "walk", "cleared threat left travel stuck in sneak")
        T.truthy(record.runtime.target == nil, "combat target survived travel resume")

        nearbyZombieCount = 1
        now = 8000
        T.truthy(PNC.BehaviorTravel.Tick(record, zombie), "second stealth travel tick failed")
        T.truthy(zombie.zombiesDontAttack == true, "travel stealth was not re-entered")
        liveState = "arrived"
        now = 8400
        T.truthy(PNC.BehaviorTravel.Tick(record, zombie), "arrival tick failed")
        T.truthy(zombie.zombiesDontAttack == false, "arrival left temporary zombie protection enabled")

        record.presenceState = "abstract"
        now = 9000
        local combatBeforeAbstract = combatCalls
        local scansBeforeAbstract = clearAggroCalls
        T.truthy(PNC.BehaviorTravel.Tick(record, zombie), "abstract travel was not handled")
        T.truthy(advanceCalls == 1, "abstract travel did not use the abstract service")
        T.truthy(combatCalls == combatBeforeAbstract, "abstract travel entered live combat")
        T.truthy(clearAggroCalls == scansBeforeAbstract, "abstract travel ran live stealth logic")
    end)

    T.test("melee_approach_arbitration", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")

        local move
        local tryReason = "cooldown_active"

        PNC = {
            Core = {
                Now = function() return 1000 end,
                LogRecordDebug = function() end,
            },
            Const = {
                MELEE_RANGE = 1.3,
                MELEE_COMMIT_RANGE = 1.15,
                MELEE_APPROACH_STOP_DISTANCE = 0.92,
                COMBAT_BLOCK_LOG_REPEAT_MS = 5000,
            },
            Combat = {
                Internal = {
                    refreshTargetDistance = function(_, _, target)
                        return math.sqrt(target.distSq)
                    end,
                },
                PumpAttackAction = function() return false, "no_attack" end,
                TryMelee = function()
                    return false, tryReason
                end,
            },
            Equipment = {
                Describe = function()
                    return {
                        combatModeResolved = "melee",
                        weaponStatus = "melee_ready",
                        hasWeapon = true,
                    }
                end,
                ApplyCombatState = function() end,
            },
            CombatTactics = {
                PreAttackDecision = function(record)
                    record.runtime.combatTactical =
                        record.runtime.combatTactical or {}
                    record.runtime.combatTactical.decision =
                        "melee_commit_window"
                    return false, nil, nil
                end,
                ResolveMeleeApproach = function()
                    return true, 0.92, "run"
                end,
                GetMeleeApproachPoint = function(_, target)
                    return target.x, target.y, false
                end,
                TryReposition = function() return false end,
                ClearRetreatState = function() end,
            },
            CombatDefense = {
                Refresh = function() end,
            },
            BehaviorCommon = {
                HaltMovement = function() end,
                SetCombatDebug = function(record, _, reason)
                    record.runtime.combatBlockReason = reason
                end,
                ResolveCombatApproachMode = function(_, preferred)
                    return preferred
                end,
                MoveRecord = function(_, _, x, y, z, mode, stopDistance, reason)
                    move = {
                        x = x,
                        y = y,
                        z = z,
                        mode = mode,
                        stopDistance = stopDistance,
                        reason = reason,
                    }
                    return true, "move_intent"
                end,
            },
            PathService = {
                IsTraversalActive = function() return false end,
            },
        }

        T.load(FILE)

        local record = {
            id = "proactive_fighter",
            runtime = {},
        }
        local target = {
            kind = "zombie",
            zombieId = "z1",
            x = 1.91,
            y = 0,
            z = 0,
            distSq = 1.91 * 1.91,
            visible = true,
        }

        T.equal(
            PNC.CombatEngagement.Tick(record, {}, target),
            true,
            "engagement did not own melee tick"
        )
        T.equal(move and move.reason, "closing_to_melee",
            "cooldown blocked proactive melee approach")
        T.equal(move and move.stopDistance, 0.92,
            "melee approach used the wrong strike stop distance")
        T.equal(
            record.runtime.combatTactical.decision,
            "closing_to_melee",
            "overlay concealed the active melee approach"
        )
        T.equal(
            record.runtime.combatTactical.approachAccepted,
            true,
            "accepted approach was not exposed to diagnostics"
        )

        move = nil
        target.distSq = 1.1 * 1.1
        tryReason = "cooldown_active"
        PNC.CombatEngagement.Tick(record, {}, target)
        T.equal(move, nil,
            "formation-slot distance remained outside the melee commit window")
    end)

    T.test("melee_attack_outcome", function()
        -- uses shared kernel T
        local damages = 0
        local wears = 0
        local stamina = 0

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Const = { MELEE_RANGE = 1.3 },
            Skills = { AddXP = function() end },
            Stamina = {
                SpendAttack = function() stamina = stamina + 1 end,
            },
            Perception = {},
            CombatUnarmed = {},
            Combat = { Internal = { AttackExecution = {} } },
            CombatResolution = {},
        }

        local Resolution = PNC.CombatResolution
        local Internal = PNC.Combat.Internal
        local AttackExecution = Internal.AttackExecution
        Resolution.ApplyTargetDamage = function()
            damages = damages + 1
            return true, "hit_player"
        end
        Internal.resolveWeaponItem = function() return nil end
        AttackExecution.applyWeaponWear = function() wears = wears + 1 end

        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome.lua")
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/AttackExecution/PNC_AttackExecution_HitResolution.lua")

        local record = { id = "melee_outcome_test", runtime = {} }
        local target = { kind = "player", player = {} }
        local missAction = {
            attackType = "melee",
            attackKind = "melee",
            skillID = "Axe",
            meleeStrikeProfile = { hitChance = 0.05 },
        }
        local hitAction = {
            attackType = "melee",
            attackKind = "melee",
            skillID = "Axe",
            meleeStrikeProfile = { hitChance = 0.95 },
        }

        ZombRandFloat = function() return 1 end
        local missed, missReason = Internal.applyAttackActionHit(
            record, {}, missAction, target)
        T.falsy(missed, "an inaccurate melee strike does not apply damage")
        T.equal(missReason, "melee_miss", "melee misses are reported explicitly")
        T.equal(damages, 0, "a melee miss never reaches target damage")
        T.equal(wears, 1, "a committed weapon swing wears on a miss")
        T.equal(stamina, 1, "a committed melee swing spends stamina on a miss")

        Internal.applyAttackActionHit(record, {}, missAction, target)
        T.equal(wears, 1, "a melee outcome is rolled and committed only once")
        T.equal(stamina, 1, "melee miss resources are committed only once")

        ZombRandFloat = function() return 0 end
        local hit, hitReason = Internal.applyAttackActionHit(
            record, {}, hitAction, target)
        T.truthy(hit, "an accurate melee strike applies damage")
        T.equal(hitReason, "hit_player", "successful melee damage keeps its reason")
        T.equal(damages, 1, "a successful melee strike reaches target damage")

        local groundAction = {
            attackType = "melee",
            attackKind = "ground",
            skillID = "Strength",
            damage = 10,
        }
        ZombRandFloat = function() return 1 end
        local groundHit, groundReason = Internal.applyAttackActionHit(
            record, {}, groundAction, target)
        T.truthy(groundHit, "ground finishers remain outside normal strike accuracy")
        T.equal(groundReason, "hit_player", "ground finisher damage is applied")
        T.equal(damages, 2, "ground finishers bypass ordinary melee accuracy")
    end)

    T.test("melee_live_commit", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")

        local now = 1000
        local animation
        local animationTarget
        local heldReason
        local action
        local actionState = "pathfind"
        local liveTargetX = 1.35
        local modData = {}
        local variables = {}
        local handoffEvents = {}
        local weapon = {
            IsWeapon = function() return true end,
            getSwingSound = function() return nil end,
        }
        local liveTarget = {
            isDead = function() return false end,
            getX = function() return liveTargetX end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local forward = {
            set = function() end,
        }
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return forward end,
            getPrimaryHandItem = function() return weapon end,
            faceThisObject = function() end,
            getActionStateName = function() return actionState end,
            getModData = function() return modData end,
            setVariable = function(_, key, value)
                variables[key] = value
            end,
            setWalkType = function() end,
            setSpeedMod = function() end,
            setAnimatingBackwards = function() end,
            setMoving = function() end,
            setSneaking = function() end,
            setCrawler = function() end,
            setUseless = function() end,
            setRunning = function() end,
            setBumpDone = function() end,
            setBumpFall = function() end,
            setBumpType = function(_, bumpType)
                animation = bumpType
            end,
            getEmitter = function()
                return { playSound = function() end }
            end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
            },
            Const = {
                PRESENCE_LIVE = "LIVE",
                MELEE_RANGE = 1.3,
                MELEE_HIT_TOLERANCE = 0.12,
                MELEE_COMMIT_RANGE = 1.0,
                UNARMED_COOLDOWN_MS = 900,
                UNARMED_DAMAGE = 5,
                UNARMED_GROUND_DAMAGE = 8,
                DEBUG_COMBAT_HOLD_MS = 2500,
            },
            Registry = {
                GetLiveZombie = function() return nil end,
            },
            Animation = {},
            Equipment = {
                Describe = function()
                    return {
                        primaryType = "onehanded",
                        hasWeapon = true,
                    }
                end,
            },
            Perception = {
                FindZombieByID = function() return liveTarget end,
            },
            Skills = {
                ResolveWeaponSkill = function() return "Axe" end,
                GetLevel = function() return 4 end,
            },
            Stamina = {
                CanSpendAttack = function() return true end,
            },
            PathService = {
                IsTraversalActive = function() return false end,
                Reset = function()
                    handoffEvents[#handoffEvents + 1] = "path_reset"
                end,
            },
            Stealth = {
                SuspendForCombat = function(record)
                    handoffEvents[#handoffEvents + 1] =
                        "stealth_suspended"
                    record.runtime.stealthActive = false
                    return true
                end,
            },
            CombatResolution = {
                IsWeaponDamageEnabled = function() return false end,
            },
            CombatUnarmed = {
                IsGroundTarget = function() return false end,
            },
            CombatTactics = {},
            BehaviorMoveIntent = {
                Hold = function(_, reason)
                    heldReason = reason
                    return true
                end,
            },
        }

        ZombRand = function() return 0 end
        T.load(ROOT .. "Visuals/PNC_Animation.lua")
        T.load(ROOT .. "Combat/PNC_Combat.lua")

        PNC.Combat.HasActiveAttack = function() return false end
        PNC.Combat.Internal.buildAttackAction = function(
            _,
            _,
            attackKind,
            attackType,
            anim
        )
            handoffEvents[#handoffEvents + 1] = "action_built"
            action = {
                attackKind = attackKind,
                attackType = attackType,
                anim = anim,
            }
        end

        T.load(ROOT .. "Combat/PNC_Combat_Melee.lua")

        local record = {
            x = 0,
            y = 0,
            z = 0,
            runtime = {},
            equipment = {
                primaryFullType = "Base.Axe",
            },
            combatProfile = {
                meleeDamage = 10,
                meleeCooldownMs = 900,
            },
        }
        local target = {
            kind = "zombie",
            zombieId = "zed",
            x = 10,
            y = 0,
            z = 0,
            distSq = 100,
        }

        record.runtime.lastAttackAt = now
        local started, reason = PNC.Combat.TryMelee(
            record,
            body,
            target
        )
        T.equal(started, false, "outer hit radius started melee windup")
        T.equal(reason, "target_out_of_range", "outer hit radius reason")
        T.equal(action, nil, "outer hit radius committed an attack")

        record.runtime.lastAttackAt = 0
        record.runtime.stealthActive = true
        liveTargetX = 0.95
        target.distSq = 100
        started, reason = PNC.Combat.TryMelee(
            record,
            body,
            target
        )
        T.equal(started, true, "live distance opens melee commit")
        T.equal(reason, "melee_attack_started", "melee commit reason")
        T.truthy(
            math.abs(target.distSq - (0.95 * 0.95)) < 0.0001,
            "stale target distance was not refreshed from live body"
        )
        T.equal(heldReason, "melee_windup", "movement held before attack")
        T.equal(handoffEvents[1], "path_reset",
            "native movement was not released before melee")
        T.equal(handoffEvents[2], "stealth_suspended",
            "follow stealth was not released before melee")
        T.equal(handoffEvents[3], "action_built",
            "attack action was published before movement released")
        T.equal(record.runtime.stealthActive, false,
            "melee retained the sneak locomotion branch")
        T.equal(animation, nil, "server directly rendered the melee bump")
        T.equal(
            variables.BumpDone,
            nil,
            "server wrote client-owned BumpDone variable"
        )
        T.equal(variables.BumpFall, nil, "server wrote client-owned BumpFall")
        T.equal(
            variables.BumpFallType,
            nil,
            "server wrote client-owned BumpFallType"
        )
        T.equal(actionState, "pathfind", "state is not forced from Lua")
        T.equal(
            record.runtime.lastAnimationTrigger,
            nil,
            "server recorded a client-owned animation trigger"
        )
        T.equal(
            animationTarget,
            nil,
            "setter-driven bump does not bind BumpedChr"
        )
        T.equal(action.attackKind, "melee", "melee action committed")
        T.equal(
            action.anim,
            "PNC_Attack1H1",
            "selected animation was not snapshotted"
        )

        record.runtime.lastAttackAt = now + 60000
        T.equal(
            PNC.Combat.Internal.canAttack(record, now, 900),
            true,
            "future session timestamp suppressed melee"
        )
        T.equal(
            record.runtime.lastAttackAt,
            0,
            "future session timestamp was not normalized"
        )
    end)
end)

return T.finish("combat_zombies.combat_zombies_bravo")
