-- Consolidated ProjectHoomans domain test suite: health_medical/health_medical_charlie (15 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.health_medical_charlie", function()
    T.test("needs_foundation", function()
        -- uses shared kernel T
        -- Focused Phase 1 Needs contract smoke test. Run with: lua tests/pnc_needs_foundation_smoke.lua

        PNC = {
            Core = {
                DeepCopy = function(value)
                    local output = {}; for key, entry in pairs(value or {}) do output[key] = type(entry) == "table" and PNC.Core.DeepCopy(entry) or entry end; return output
                end,
                Now = function() return 0 end,
            },
            Identity = { MixSeed = function(seed) return #tostring(seed) * 17 end },
            Registry = { Data = {}, MarkDirty = function() end },
        }
        local emitted = {}
        package.preload["PsychopatzCore/Events/PC_EventBus"] = function()
            return { emit = function(...) emitted[#emitted + 1] = { ... } end }
        end
        ModData = { values = {}, getOrCreate = function(key)
            ModData.values[key] = ModData.values[key] or {}; return ModData.values[key]
        end }
        SandboxVars = { ProjectHoomans = {} }
        local age = 10
        getGameTime = function() return { getWorldAgeHours = function() return age end } end
        isClient = function() return false end
        isServer = function() return true end
        local levelEvents = {}

        local root = T.path("ProjectHoomans", "root", "")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(root .. "shared/PNC/Core/Events/PNC_EventDefinitions.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsStateCodec.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsUtils.lua")
        T.load(root .. "shared/PNC/Core/Base/PNC_Sandbox.lua")
        T.load(root .. "server/PNC/Needs/PNC_NeedsRepository.lua")

        local factions = {}
        PNC.Factions = {
            Get = function(id) return factions[id] end,
            IsMobileGroup = function(faction) return faction and faction.mobile and faction.mobile.active == true end,
            SetNeeds = function(id, state) factions[id].needs = PNC.Core.DeepCopy(state); return true end,
            List = function() local output = {}; for _, faction in pairs(factions) do output[#output + 1] = faction end; return output end,
        }
        T.load(root .. "server/PNC/Needs/PNC_IndividualNeeds.lua")
        T.load(root .. "server/PNC/Needs/PNC_GroupNeeds.lua")
        T.load(root .. "server/PNC/Needs/PNC_NeedHealthConsequences.lua")
        T.load(root .. "server/PNC/Needs/PNC_NeedsScheduler.lua")
        PNC.CompanionCommands = { IsOwnedByPlayer = function(record) return record.recruited == true end }
        PNC.Factions.GetPlayerFaction = function() return nil end
        T.load(root .. "server/PNC/Colony/PNC_ColonyManagement.lua")
        PNC.GroupNeeds.RegisterListener("level_changed", function(...) levelEvents[#levelEvents + 1] = { values = { ... } } end)

        factions.small = { id = "small", name = "Small", mobile = { active = true }, memberIDs = { a = true, b = true } }
        factions.large = { id = "large", name = "Large", mobile = { active = true }, memberIDs = { a = true, b = true, c = true, d = true, e = true, f = true, g = true, h = true, i = true, j = true } }
        local small = PNC.GroupNeeds.Ensure("small")
        T.truthy(small.hunger >= 0 and small.hunger <= 0.20,
            "group initialization range")
        PNC.GroupNeeds.Set("small", "hunger", 0.20, "test")
        PNC.GroupNeeds.Update("small", 6, "test")
        T.truthy(PNC.GroupNeeds.Get("small", "hunger") > 0.20,
            "passive hunger increase")
        local smallRate = PNC.GroupNeeds.GetRates("small").hunger
        local largeRate = PNC.GroupNeeds.GetRates("large").hunger
        T.truthy(largeRate > smallRate, "group size rate modifier")
        PNC.GroupNeeds.SetDebugActivity("small", "resting")
        T.truthy(PNC.GroupNeeds.GetRates("small").fatigue
            < PNC.NeedsDefinitions.GROUP_RATES_PER_HOUR.fatigue
                * PNC.NeedsUtils.GroupSizeModifier(2),
            "resting slows awake fatigue gain")
        PNC.GroupNeeds.Set("small", "thirst", -10, "test")
        T.equal(PNC.GroupNeeds.Get("small", "thirst"), 0, "lower clamp")
        PNC.GroupNeeds.Set("small", "thirst", 200, "test")
        T.equal(PNC.GroupNeeds.Get("small", "thirst"), 1, "upper clamp")
        T.equal(PNC.NeedsDefinitions.GetLevel("hunger", 0.44), "MODERATE",
            "vanilla hunger moodle level")
        T.equal(PNC.NeedsDefinitions.GetLevel("hunger", 0.15), "MINOR",
            "vanilla hunger threshold boundary")
        PNC.GroupNeeds.Set("small", "thirst", 0.24, "test")
        PNC.GroupNeeds.Set("small", "thirst", 0.26, "test")
        T.equal(levelEvents[#levelEvents].values[2], "thirst", "threshold listener")
        local scavenged = PNC.GroupNeeds.DebugAbstractScavenge("small")
        T.truthy(scavenged.hunger >= 0.20 and scavenged.thirst >= 0.20,
            "abstract scavenging restoration")

        local npc = { id = "npc", recruited = true, vanillaTraits = {},
            vanillaTraitsAuthored = true }
        local needs = PNC.IndividualNeeds.Ensure(npc)
        T.equal(needs.hunger, 0, "player-compatible individual initialization")
        PNC.IndividualNeeds.Set(npc, "hunger", 0.20, "test")
        PNC.IndividualNeeds.Update(npc, 1, "test")
        T.truthy(PNC.IndividualNeeds.Get(npc, "hunger") > 0.20,
            "individual elapsed update")
        local highThirst = { id = "high_thirst", recruited = true,
            vanillaTraits = { highthirst = true } }
        local normal = { id = "normal", recruited = true, vanillaTraits = {},
            vanillaTraitsAuthored = true }
        PNC.IndividualNeeds.Ensure(highThirst)
        PNC.IndividualNeeds.Ensure(normal)
        T.near(PNC.IndividualNeeds.GetRates(normal).hunger, 0.0216, 0.000001, "owned hunger uses colony pacing")
        T.near(PNC.IndividualNeeds.GetRates(normal).thirst, 0.01728, 0.000001, "owned thirst uses colony pacing")
        T.near(PNC.IndividualNeeds.GetRates(normal).fatigue, 0.0268272, 0.000001, "owned fatigue uses colony pacing")
        T.truthy(0.25 / PNC.IndividualNeeds.GetRates(normal).hunger > 11.5,
            "idle food threshold is not reached within a few game hours")

        local sleepProbe = { id = "sleep_probe", recruited = true,
            vanillaTraits = {}, vanillaTraitsAuthored = true,
            activeJob = "Sleep", runtime = { facilityActivity = {
                capability = "sleep", sleepSceneActive = false,
            }}}
        PNC.IndividualNeeds.Ensure(sleepProbe, { fatigue = 0.50 })
        T.equal(PNC.IndividualNeeds.GetActivity(sleepProbe), "idle",
            "sleep travel does not claim the sleeping activity")
        T.truthy(PNC.IndividualNeeds.GetRates(sleepProbe).fatigue > 0,
            "sleep travel does not receive passive sleep recovery")
        sleepProbe.runtime.facilityActivity.sleepSceneActive = true
        T.equal(PNC.IndividualNeeds.GetActivity(sleepProbe), "sleeping",
            "only the active sleep scene claims the sleeping activity")
        T.equal(PNC.IndividualNeeds.GetRates(sleepProbe).fatigue, 0,
            "facility sleep owns fatigue recovery without passive duplication")

        T.equal(PNC.IndividualNeeds.GetRates(highThirst).thirst,
            PNC.IndividualNeeds.GetRates(normal).thirst * 2,
            "High Thirst vanilla multiplier")
        local lowThirst = { id = "low_thirst", recruited = true,
            vanillaTraits = { "Base.LowThirst" } }
        PNC.IndividualNeeds.Ensure(lowThirst)
        T.equal(PNC.IndividualNeeds.GetRates(lowThirst).thirst,
            PNC.IndividualNeeds.GetRates(normal).thirst * 0.5,
            "Low Thirst vanilla multiplier and namespaced trait normalization")
        local hearty = { id = "hearty", recruited = true,
            vanillaTraits = { heartyappetite = true } }
        PNC.IndividualNeeds.Ensure(hearty)
        T.equal(PNC.IndividualNeeds.GetRates(hearty).hunger,
            PNC.IndividualNeeds.GetRates(normal).hunger * 1.5,
            "Hearty Appetite vanilla multiplier")
        local lightEater = { id = "light_eater", recruited = true,
            vanillaTraits = { lighteater = true } }
        PNC.IndividualNeeds.Ensure(lightEater)
        T.equal(PNC.IndividualNeeds.GetRates(lightEater).hunger,
            PNC.IndividualNeeds.GetRates(normal).hunger * 0.75,
            "Light Eater vanilla multiplier")
        local wakeful = { id = "wakeful", recruited = true,
            vanillaTraits = { needslesssleep = true } }
        PNC.IndividualNeeds.Ensure(wakeful)
        T.equal(PNC.IndividualNeeds.GetRates(wakeful).fatigue,
            PNC.IndividualNeeds.GetRates(normal).fatigue * 0.7,
            "Wakeful vanilla multiplier")
        local overweight = { id = "overweight", recruited = true,
            vanillaTraits = { overweight = true } }
        PNC.IndividualNeeds.Ensure(overweight)
        T.equal(PNC.IndividualNeeds.GetRates(overweight).hunger,
            PNC.IndividualNeeds.GetRates(normal).hunger,
            "Overweight does not alter vanilla hunger stat")
        local starving = { id = "starving", recruited = true, alive = true,
            vanillaTraits = {}, vanillaTraitsAuthored = true,
            health = { current = 100, max = 100, state = "normal" } }
        PNC.Health = {
            ApplyDamage = function(record, _, event)
                record.health.current = record.health.current - event.amount
                return true
            end,
        }
        PNC.IndividualNeeds.Ensure(starving, {
            hunger = 1, thirst = 1, fatigue = 1,
        })
        PNC.IndividualNeeds.Update(starving, 5, "test_starvation_build")
        T.equal(starving.health.current, 100,
            "whole-body ailment buildup does not damage early")
        T.near(starving.health.body.wholeBodyAilments.starvation.severity,
            0.5, 0.000001, "starvation buildup is persistent")
        T.near(starving.health.body.wholeBodyAilments.dehydration.severity,
            0.5, 0.000001, "dehydration buildup is persistent")
        PNC.IndividualNeeds.Update(starving, 5, "test_starvation_onset")
        T.equal(starving.health.current, 100,
            "damage starts after the whole-body ailment reaches 100%")
        T.near(starving.health.body.wholeBodyAilments.starvation.severity,
            1, 0.000001, "starvation ailment reaches full severity")
        T.near(starving.health.body.wholeBodyAilments.dehydration.severity,
            1, 0.000001, "dehydration ailment reaches full severity")
        PNC.IndividualNeeds.Update(starving, 1, "test_emergency_damage")
        local expectedDamage = PNC.NeedHealthConsequences.DAMAGE_PER_WORLD_HOUR.hunger
            + PNC.NeedHealthConsequences.DAMAGE_PER_WORLD_HOUR.thirst
        T.near(starving.health.current, 100 - expectedDamage, 0.000001, "vanilla emergency hunger and thirst health damage")
        PNC.IndividualNeeds.Set(starving, "hunger", 0, "test_starvation_cured")
        PNC.IndividualNeeds.Set(starving, "thirst", 0, "test_dehydration_cured")
        PNC.IndividualNeeds.Update(starving, 5, "test_whole_body_recovery")
        T.equal(starving.health.body.wholeBodyAilments.starvation, nil,
            "resolved hunger removes starvation from the body")
        T.equal(starving.health.body.wholeBodyAilments.dehydration, nil,
            "resolved thirst removes dehydration from the body")
        local exhausted = { id = "exhausted", recruited = true, alive = true,
            vanillaTraits = {}, vanillaTraitsAuthored = true,
            health = { current = 100, max = 100, state = "normal" } }
        PNC.IndividualNeeds.Ensure(exhausted, {
            hunger = 0, thirst = 0, fatigue = 1,
        })
        PNC.IndividualNeeds.Update(exhausted, 1, "test_fatigue_no_damage")
        T.equal(exhausted.health.current, 100,
            "vanilla fatigue does not directly damage health")
        local canonical = PNC.NeedsUtils.NormalizeState({
            version = 1, hunger = 0.25, thirst = 0.80, fatigue = 1,
        }, age)
        T.equal(canonical.hunger, 0.25, "canonical pressure is not migrated")
        T.equal(canonical.thirst, 0.80, "canonical thirst pressure")
        PNC.Registry.Data[npc.id] = npc
        PNC.Registry.Get = function(id) return PNC.Registry.Data[id] end
        PNC.Factions.GetPlayerFaction = function() return { id = "faction_test" } end
        PNC.Communities = {
            GetForFaction = function()
                return { { id = "colony_test", status = "active", memberIDs = { [npc.id] = true } } }
            end,
        }
        local colonySnapshot = PNC.ColonyManagement.BuildSnapshot({})
        T.equal(#colonySnapshot.people, 1, "colony companion summary")
        T.truthy(colonySnapshot.levels.hunger ~= nil, "colony need-level summary")
    end)

    T.test("needs_registry_morale", function()
        -- uses shared kernel T
        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        PsychopatzCore = { RuntimeRole = { AllowsServerCode = function() return true end } }
        PNC = { Core = { DeepCopy = copy }, NeedsUtils = {
            WorldAgeHours = function() return 240 end,
        } }
        local Definitions = T.load("ProjectHoomans", "shared",
            "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        local Modifiers = T.load("ProjectHoomans", "shared",
            "PNC/Core/Needs/PNC_MoraleModifierDefinitions.lua")
        local Codec = T.load("ProjectHoomans", "shared",
            "PNC/Core/Needs/PNC_NeedsStateCodec.lua")

        T.equal(#Definitions.List(), 3, "physiological needs are registry-driven")
        T.equal(Definitions.Get("thirst").task.kind, "DRINK",
            "need definition exposes self-care metadata")
        T.truthy(Modifiers.Get("housing"), "quality-of-life modifier is registered")

        local records = {}
        PNC.NeedsRepository = {
            Get = function(record)
                records[record.id] = records[record.id] or {
                    needs = { hunger = 0, thirst = 0, fatigue = 0 },
                    nutrition = { calories = 0, weight = 80 },
                    morale = { conditions = {}, lastDay = 9 },
                }
                return records[record.id]
            end,
            MarkDirty = function() end,
        }
        PNC.IndividualNeeds = { Get = function(_, id)
            return id == "thirst" and 0.8 or 0.1
        end }
        local Evaluator = T.load("ProjectHoomans", "server",
            "PNC/Needs/PNC_NeedsEvaluator.lua")
        local record = { id = "npc", runtime = { homeBaseId = "base" },
            allowedJobs = { Farmer = true }, health = { state = "healthy" } }
        T.truthy(Evaluator.Commands.SetCondition(record, "recreation", -0.2,
            "NO_RECREATION"), "domain condition command mutates compact state")
        T.truthy(Evaluator.Commands.Reconcile(record, 240),
            "command refreshes known conditions and daily progression")
        local view = Evaluator.Queries.BuildView(record)
        T.truthy(view.score >= 0 and view.score <= 100, "morale aggregate is derived")
        T.truthy(#view.modifiers >= 3, "view model derives registered modifier rows")
        local needsView = Evaluator.Queries.BuildNeedsView(record)
        T.equal(needsView[2].severity, "SEVERE",
            "generic needs view derives severity from the registry")

        local packed = Codec.Encode(records, 240)
        local decoded = Codec.Decode(packed)
        T.near(decoded.npc.morale.conditions.recreation.value, -0.2, 0.001,
            "compact codec persists modifier value")
        T.equal(decoded.npc.morale.conditions.recreation.days, 1,
            "unresolved time-based modifier advances by day")
    end)

    T.test("needs_scheduler_slicing", function()
        -- uses shared kernel T
        -- Verifies that individual need work is sliced across ticks instead of
        -- processing the whole registry in one scheduler pump.

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local clock = 0
        local updates = {}
        local records = {}
        for index = 1, 5 do
            local id = "npc:" .. tostring(index)
            records[id] = { id = id, alive = true }
        end

        PNC = {
            Core = { Now = function() return clock end },
            Registry = { Data = records, MarkDirty = function() end },
            Factions = { List = function() return {} end },
            GroupNeeds = {},
            IndividualNeeds = {
                IsEligible = function(record) return record.alive ~= false end,
                UpdateToNow = function(record)
                    updates[#updates + 1] = record.id
                    clock = clock + 1
                end,
                GetActivity = function() return "idle" end,
            },
            ConditionStats = {
                Ensure = function() return { lastUpdateWorldAge = 0 } end,
                Update = function() end,
            },
            NeedsUtils = { WorldAgeHours = function() return 1 end },
        }

        local root = T.path("ProjectHoomans", "root", "")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(root .. "server/PNC/Needs/PNC_NeedsScheduler.lua")

        local Scheduler = PNC.NeedsScheduler
        local first = Scheduler.Pump(0)
        T.equal(first, 2, "first slice processes only its time budget")
        T.equal(#updates, 2, "first slice does not process the whole registry")

        local second = Scheduler.Pump(clock)
        T.equal(second, 2, "second slice resumes from the existing cursor")
        T.equal(#updates, 4, "second slice continues without restarting")

        local third = Scheduler.Pump(clock)
        T.equal(third, 1, "final slice completes the cycle")
        T.equal(#updates, 5, "all records are eventually processed")

        local waiting = Scheduler.Pump(clock)
        T.equal(waiting, 0, "completed cycle waits for the scheduler interval")

        clock = 30000
        local nextCycle = Scheduler.Pump(clock)
        T.equal(nextCycle, 2, "next cycle starts on the configured cadence")
        T.equal(#updates, 7, "next cycle resumes incremental processing")
    end)

    T.test("npc_bleeding_blood_drops", function()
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

        local serverMode = false
        local bloodDecalsOption = 10
        local splats = {}

        isServer = function() return serverMode end
        isClient = function() return false end
        ZombRand = function(bound) return math.floor((bound or 1) / 2) end
        getCore = function()
            return {
                getOptionBloodDecals = function() return bloodDecalsOption end,
            }
        end

        local chunk = {
            addBloodSplat = function(_, x, y, z, splatType)
                splats[#splats + 1] = { x = x, y = y, z = z, splatType = splatType }
            end,
        }

        local square = {
            _solid = true,
            isSolidFloor = function(self) return self._solid end,
            getChunk = function() return chunk end,
            getX = function() return 10 end,
            getY = function() return 20 end,
        }

        local body = {
            getX = function() return 10.5 end,
            getY = function() return 20.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return square end,
        }

        PNC = { Core = { Now = function() return 10000 end } }
        local Wounds = require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BloodDrops"

        local record = { id = "npc_bleed_1", alive = true, x = 10.5, y = 20.5, z = 0, runtime = {} }
        local health = { state = "normal" }

        -- 1) Non-bleeding NPC drops no blood.
        assertEq(Wounds.TryDropBleedingBlood(record, body, { bleedingRate = 0 }, health, 10000), false, "Non-bleeding NPC should not drop blood")
        assertEq(#splats, 0, "No splats should be created when bleedingRate is 0")

        -- 2) Respects player's Blood Decals = 0 (None) setting in singleplayer.
        bloodDecalsOption = 0
        assertEq(Wounds.TryDropBleedingBlood(record, body, { bleedingRate = 0.06 }, health, 10000), false, "Blood option 0 should suppress blood drops")
        assertEq(#splats, 0, "No splats should be created when blood option is 0")

        -- 3) Full Blood Decals = 10 drops blood within current tile and sets cooldown.
        bloodDecalsOption = 10
        assertEq(Wounds.TryDropBleedingBlood(record, body, { bleedingRate = 0.06 }, health, 10000), true, "Bleeding NPC should drop blood when option > 0")
        assertEq(#splats, 1, "Exactly 1 blood splat should be added")
        assertTruthy(splats[1].x >= 10.05 and splats[1].x <= 10.95, "Splat X should stay inside current tile")
        assertTruthy(splats[1].y >= 20.05 and splats[1].y <= 20.95, "Splat Y should stay inside current tile")
        assertTruthy(splats[1].splatType >= 0 and splats[1].splatType <= 7, "Moderate bleeding should emit indexed small droplet (0..7)")

        -- Cooldown prevents spamming on immediate next tick.
        assertEq(Wounds.TryDropBleedingBlood(record, body, { bleedingRate = 0.06 }, health, 11000), false, "Cooldown should throttle blood drops")
        local nextAtFull = record.runtime.nextBloodDropAt

        -- 4) Lower blood option (5 = 50%) doubles the interval compared to 10 (100%).
        bloodDecalsOption = 5
        record.runtime.nextBloodDropAt = 0
        assertEq(Wounds.TryDropBleedingBlood(record, body, { bleedingRate = 0.06 }, health, 20000), true, "50% blood option should still drop blood")
        local intervalFull = nextAtFull - 10000
        local intervalHalf = record.runtime.nextBloodDropAt - 20000
        assertTruthy(intervalHalf > intervalFull * 1.5, "50% blood setting should lengthen drop interval")

        -- 5) Dedicated MP server emits native chunk:addBloodSplat regardless of local client getCore() option.
        serverMode = true
        bloodDecalsOption = 0
        record.runtime.nextBloodDropAt = 0
        assertEq(Wounds.TryDropBleedingBlood(record, body, { bleedingRate = 0.06 }, { state = "incapacitated" }, 30000), true, "MP server should emit native AddBlood even for incapacitated bleeding NPC")
        assertEq(#splats, 3, "MP server should have emitted 3rd splat")

        print("PASS: pnc_npc_bleeding_blood_drops_smoke")
    end)

    T.test("npc_monitor_death_marker", function()
        -- uses shared kernel T
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")

        local marker = {
            id = "dead_npc",
            name = "Dead NPC",
            x = 11,
            y = 21,
            z = 0,
            corpseToken = "corpse_token",
            createdWorldHour = 50,
            infected = false,
        }
        local markerRuntime = {
            corpseState = "inert_loaded",
            missingSinceAt = 0,
            reanimateAt = 0,
        }
        local liveRecord = {
            id = "living_npc",
            name = "Living NPC",
            tacticalClass = "neutral",
            presenceState = "abstract",
            alive = true,
            x = 1,
            y = 2,
            z = 0,
            runtime = {},
            health = { current = 100, max = 100, state = "normal" },
        }

        PNC = {
            Const = { PRESENCE_CORPSE = "corpse" },
            Core = {
                DeepCopy = function(value) return value end,
            },
            Registry = {
                ForEach = function(callback) callback(liveRecord) end,
                ForEachDeathMarker = function(callback) callback(marker) end,
                GetLiveZombie = function() return nil end,
                GetDeathMarkerRuntime = function() return markerRuntime end,
            },
            BodyLifecycle = {
                Internal = {
                    registry = function() return PNC.Registry end,
                    ensureRuntime = function()
                        return {
                            phase = "abstract",
                            bodyState = "missing",
                            corpseState = "none",
                        }
                    end,
                },
            },
        }

        T.load(SHARED_ROOT
            .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Diagnostics.lua")

        local roster = PNC.BodyLifecycle.BuildDebugRoster()
        T.equal(#roster, 2, "live and death-marker diagnostics share roster")
        local dead = roster[1]
        T.equal(dead.id, marker.id, "death marker roster identity")
        T.equal(dead.deathMarker, true, "death marker diagnostic flag")
        T.equal(dead.presenceState, "corpse", "death marker corpse filter state")
        T.equal(dead.corpseToken, marker.corpseToken, "death marker token exposed")
        T.equal(dead.createdWorldHour, 50, "death marker creation hour exposed")
        T.equal(dead.corpseState, "inert_loaded", "death marker runtime exposed")

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function() return true end
        PsychopatzCore = { UI = {} }
        getText = function(key) return key end
        T.load(CLIENT_ROOT .. "PNC/UI/NPCMonitor/PNC_NPCMonitorSupport.lua")

        T.equal(PNC.NPCMonitorSupport.MatchesFilter(dead, "Corpse"), true,
            "death marker visible in corpse filter")
        T.equal(PNC.NPCMonitorSupport.NormalizePresenceState({ alive = true }),
            "abstract", "monitor repaired missing presence state")
        T.equal(PNC.NPCMonitorSupport.MatchesFilter({ alive = true }, "Abstract"),
            true, "monitor missing presence state did not enter abstract filter")
        local details = { items = {} }
        function details:clear() self.items = {} end
        function details:addItem(label, value)
            self.items[#self.items + 1] = { label = label, item = value }
        end
        PNC.NPCMonitorSupport.PopulateDetails(details, dead, true, {})
        local values = {}
        for _, entry in ipairs(details.items) do
            values[entry.item.label] = entry.item.value
        end
        T.equal(values.Metadata, "Lightweight death marker",
            "monitor identifies compact metadata")
        T.equal(values["Corpse token"], marker.corpseToken,
            "monitor displays corpse token")
        T.equal(values.Infected, "No", "monitor displays infection state")
    end)

    T.test("npc_wounds", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local body = {
            bleedingRate = 0,
            openWoundCount = 0,
            bandagedWoundCount = 1,
        }
        PNC = {
            Core = {},
            NPCWounds = {
                Recalculate = function() return body end,
            },
        }

        local Wounds = T.load("ProjectHoomans", "shared",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Snapshot.lua")
        local status = Wounds.BuildStatusSummary({})
        T.falsy(status.bleeding, "bandaged wound is not active bleeding")
        T.equal(status.openWoundCount, 0, "status preserves open wound count")
        T.equal(status.bandagedWoundCount, 1,
            "status preserves bandaged wound count")

        body = {
            bleedingRate = 0.05,
            openWoundCount = 1,
            bandagedWoundCount = 1,
        }
        status = Wounds.BuildStatusSummary({})
        T.truthy(status.bleeding, "open wound reports active bleeding")
        T.equal(status.openWoundCount, 1, "status preserves active wound count")
        T.equal(status.bandagedWoundCount, 1,
            "status preserves treated wound count")
    end)

    T.test("organic_health_physiology_and_injury_scene", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        isClient = function() return false end
        isServer = function() return true end

        local worldHours = 100.0
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
                getWorldAgeDaysSinceBegin = function() return worldHours / 24 end,
            }
        end

        local climateTempC = 20.0
        local rainIntensity = 0.0
        local windIntensity = 0.0
        getClimateManager = function()
            return {
                getTemperature = function() return climateTempC end,
                getRainIntensity = function() return rainIntensity end,
                getWindIntensity = function() return windIntensity end,
            }
        end

        SandboxVars = {
            ZombieLore = { Transmission = 1, Mortality = 5 },
            ProjectHoomans = { NPCZombieInfectionChance = 100, NPCInfectionMortalityHours = 48 },
        }

        local nowMs = 50000
        local deliveredBarks = {}
        local emittedEvents = {}
        local npcStore = {}
        local liveBodies = {}

        local playerObj = {
            _x = 12, _y = 10, _z = 0, _dead = false,
            getX = function(self) return self._x end,
            getY = function(self) return self._y end,
            getZ = function(self) return self._z end,
            isDead = function(self) return self._dead end,
            getOnlineID = function() return 77 end,
            getUsername = function() return "OwnerPlayer" end,
            getDescriptor = function() return { getForename = function() return "Alex" end } end,
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        PNC = {
            Const = {
                MODULE = "PNC",
                ZOMBIE_TARGET_RADIUS = 16,
                ALLY_WARNING_RADIUS = 16,
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                INCAPACITATED_HP = 15,
                INCAPACITATED_GRACE_MS = 3000,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                IsClientOnly = function() return false end,
                Clamp = function(v, lo, hi)
                    v = tonumber(v) or lo
                    if v < lo then return lo elseif v > hi then return hi else return v end
                end,
                DeepCopy = function(val)
                    local function cp(x)
                        if type(x) ~= "table" then return x end
                        local o = {}
                        for k, v in pairs(x) do o[k] = cp(v) end
                        return o
                    end
                    return cp(val)
                end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return dx * dx + dy * dy
                end,
                ForEachPlayer = function(cb) cb(playerObj) end,
            },
            Events = {
                Emit = function(name, payload)
                    emittedEvents[#emittedEvents + 1] = { name = name, payload = payload }
                end,
            },
            Registry = {
                Data = npcStore,
                Get = function(id) return npcStore[tostring(id)] end,
                MarkDirty = function() end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    local out = {}
                    for _, rec in pairs(npcStore) do out[#out + 1] = rec end
                    return out
                end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
                CanAllyEngageThreat = function(_, desc) return true, desc end,
                AreWarningAllies = function(a, b)
                    return type(a) == "table" and type(b) == "table" and a.id ~= b.id and a.factionID == b.factionID
                end,
                GetTeamKey = function(rec) return tostring(rec and rec.factionID or "alpha") end,
                GetActiveSkirmish = function() return { initialCount = 4, lastBeatAt = 0 } end,
                MarkSkirmishBeat = function() end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcId, ev, payload)
                    deliveredBarks[#deliveredBarks + 1] = {
                        npcId = npcId, eventType = ev, payload = payload,
                        ambientFlavor = payload and payload.ambientFlavor,
                        text = payload and payload.ambientFlavor and payload.ambientFlavor.text,
                    }
                    return true
                end,
            },
            SecondaryChannel = { RequestBark = function() end, SetAlertLevel = function() end, RequestGaze = function() end },
            Health = {
                Ensure = function(rec)
                    rec.health = type(rec.health) == "table" and rec.health or { current = 100, max = 100, state = "normal" }
                    rec.health.max = tonumber(rec.health.max) or 100
                    rec.health.current = tonumber(rec.health.current) or rec.health.max
                    rec.health.state = rec.health.state or "normal"
                    return rec.health
                end,
                ApplyDamage = function(rec, _body, dmg)
                    local h = PNC.Health.Ensure(rec)
                    local amt = tonumber(dmg and dmg.amount) or 0
                    h.current = math.max(10, h.current - amt)
                    if PNC.NPCWounds and PNC.NPCWounds.ApplyBodyDamage then
                        PNC.NPCWounds.ApplyBodyDamage(rec, amt, dmg and dmg.partId)
                    end
                    return true, h.current
                end,
            },
        }

        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        require "PNC/Core/Base/PNC_Sandbox"
        require "PNC/Core/Events/PNC_EventDefinitions"
        local Wounds = require "PNC/Core/Health/PNC_NPCWounds"
        require "PNC/Core/Needs/PNC_NeedsCatalog"
        require "PNC/Core/Needs/PNC_NeedsDefinitions"
        require "PNC/ConvoEngine/Dialogue/Situation"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require "PNC/ConvoEngine/SpeechRealization"
        require "PNC/ConvoEngine/Social/Reaction"
        require("tests.dialogue_test_loader").loadAll()
        local Suggestions = require "PNC/ConvoEngine/Dialogue/Suggestions"
        -- FlowKernel retired; Policy uses DialogueStories.
        require "PNC/ConvoEngine/Dialogue/LocalResponse"
        local Policy = require "PNC/ConvoEngine/Dialogue/Policy"
        local Callouts = require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts"
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Wounds"

        local function makeNPC(id, name, opts)
            opts = opts or {}
            local rec = {
                id = id, name = name, fullName = name, alive = true,
                presenceState = opts.presenceState or "live",
                x = opts.x or 10, y = opts.y or 10, z = opts.z or 0,
                factionID = opts.factionID or "alpha",
                attackType = opts.attackType or "auto",
                psychopath = opts.psychopath == true,
                traits = opts.traits or {},
                skills = opts.skills or {},
                social = opts.social or { relationships = {}, personality = {} },
                health = { current = 100, max = 100, state = "normal", bleeding = false },
                needs = { values = {}, ailments = {} },
                runtime = {},
            }
            Wounds.Ensure(rec)
            npcStore[tostring(id)] = rec
            liveBodies[tostring(id)] = {
                getX = function() return rec.x end,
                getY = function() return rec.y end,
                getZ = function() return rec.z end,
                setHealth = function(_, v) rec.liveHealth = v end,
            }
            return rec
        end

        -- 1. Build 42 Groin -> pelvis_groin topology, surgical treatments, and physical vs Knox separation.
        do
            local rec = makeNPC("groin-1", "Clay")
            T.equal(Wounds.ClassifyBodyRegion("Groin"), "pelvis_groin", "Groin maps to pelvis_groin functional region")
            Wounds.ApplyCombatDamage(rec, liveBodies["groin-1"], {
                amount = 18, partId = "Groin", woundType = "bullet", attackerKind = "human",
            })
            local proj = Wounds.GetOrBuildProjection(rec)
            T.equal(proj.bodyRegion, "pelvis_groin", "projection resolves pelvis_groin region")
            T.equal(proj.hasBullet, true, "bullet wound sets hasBullet flag")
            T.equal(proj.knoxExposure, "impossible", "human gunshot wound has impossible Knox exposure despite high physical severity")
            local imp = Wounds.GetFunctionalImpairment(rec)
            T.truthy(imp.pelvicImpaired == true and imp.kind == "pelvic_mobility", "pelvic trauma sets pelvicImpaired and pelvic_mobility functional state")

            -- RemoveBullet, Disinfect, Cauterize
            T.truthy(Wounds.RemoveBullet(rec, "Groin", nowMs), "RemoveBullet lodges out bullet")
            T.truthy(Wounds.Disinfect(rec, "Groin", 4.0, nowMs), "Disinfect applies alcohol level")
            T.truthy(Wounds.Cauterize(rec, "Groin", nowMs), "Cauterize stops bleeding and marks cauterized")
            local postProj = Wounds.GetOrBuildProjection(rec)
            T.equal(postProj.hasBullet, false, "projection invalidated and updated after RemoveBullet")
            T.equal(postProj.treatmentState, "cauterized", "cauterized wound resolves cauterized treatmentState")
        end

        -- 2. Build 42 Transmission modes (1..4), zombie-only Knox gate, and Mortality == 7 non-lethal fever recovery.
        do
            -- Mode 1 (Blood+Saliva): scratch 7%, laceration 25%, bite 100%
            SandboxVars.ZombieLore.Transmission = 1
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("bite"), 100, "Mode 1 bite chance is 100%")
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("laceration"), 25, "Mode 1 laceration chance is 25%")
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("scratch"), 7, "Mode 1 scratch chance is 7%")

            -- Mode 2 (Saliva Only): bite 100%, laceration 0%, scratch 0%
            SandboxVars.ZombieLore.Transmission = 2
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("bite"), 100, "Mode 2 bite chance is 100%")
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("laceration"), 0, "Mode 2 laceration chance is 0%")
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("scratch"), 0, "Mode 2 scratch chance is 0%")

            -- Mode 4 (None): all 0%
            SandboxVars.ZombieLore.Transmission = 4
            T.equal(PNC.Sandbox.GetZombieWoundKnoxChance("bite"), 0, "Mode 4 bite chance is 0%")

            -- Restore Mode 1 and test Mortality == 7 (non-lethal fake infection fever recovery)
            SandboxVars.ZombieLore.Transmission = 1
            SandboxVars.ZombieLore.Mortality = 7
            local survivor = makeNPC("mort7-1", "Faustino")
            local started = Wounds.ForceInfection(survivor, "Hand_L", "bite")
            T.truthy(started, "ForceInfection starts under Mortality 7")
            T.equal(survivor.health.body.infection.nonLethalFever, true, "Mortality 7 marks infection nonLethalFever=true")
            worldHours = worldHours + 30.0
            Wounds.Update(survivor, liveBodies["mort7-1"], 3600)
            worldHours = worldHours + 30.0
            Wounds.Update(survivor, liveBodies["mort7-1"], 3600)
            T.equal(survivor.alive, true, "Mortality 7 non-lethal fever never kills the NPC")
            T.equal(Wounds.HasActiveInfection(survivor), false, "Mortality 7 infection recovers cleanly after peak")
            SandboxVars.ZombieLore.Mortality = 5
        end

        -- 3. Ordinary wound infection (0..10) and Live + Abstract physiology parity.
        do
            local liveRec = makeNPC("phys-live", "Raymond", { presenceState = "live" })
            local absRec = makeNPC("phys-abs", "Francis", { presenceState = "abstract" })
            Wounds.ApplyCombatDamage(liveRec, liveBodies["phys-live"], {
                amount = 10, partId = "ForeArm_R", woundType = "laceration", attackerKind = "zombie",
            })
            local w = liveRec.health.body.wounds.ForeArm_R
            w.infectedWound = true
            w.bandageDirty = true
            Wounds.Update(liveRec, liveBodies["phys-live"], 60)
            climateTempC = -8.0
            rainIntensity = 0.95
            windIntensity = 0.85
            worldHours = worldHours + 4.0
            Wounds.Update(liveRec, liveBodies["phys-live"], 7200)
            Wounds.UpdatePhysiology(absRec, 4.0, { ambientTempC = -8.0, rainIntensity = 0.95, windIntensity = 0.85, indoors = false })
            T.truthy((tonumber(w.woundInfectionLevel) or 0) > 0, "ordinary woundInfectionLevel grows on dirty infected wound")
            T.truthy((tonumber(liveRec.health.body.physiology.wetness) or 0) > 20, "Live NPC accumulates wetness in rain")
            T.truthy((tonumber(absRec.health.body.physiology.wetness) or 0) > 20, "Abstract NPC accumulates wetness in rain (Live/Abstract parity)")
            T.truthy((tonumber(liveRec.health.body.physiology.coreTempC) or 37) < 36.8, "freezing rain drops core temperature")
            climateTempC, rainIntensity, windIntensity = 20.0, 0.0, 0.0
        end

        -- 4. Beat -> Suggestions constraint filtering -> FlowKernel/Policy -> LocalResponse -> Scene handoff & BiteConflictPolicy.
        do
            deliveredBarks = {}
            Callouts.ResetRuntime()
            local injured = makeNPC("triage-vic", "Adrienne", { x = 10, y = 10, factionID = "alpha" })
            local psycho = makeNPC("triage-psy", "Vane", {
                x = 11, y = 10, factionID = "alpha", psychopath = true,
                social = { personality = { aggression = 0.95, compassion = 0.05 }, relationships = { ["npc:triage-vic"] = { state = "neutral", approval = -15 } } },
            })
            nowMs = 400000
            Wounds.ApplyCombatDamage(injured, liveBodies["triage-vic"], {
                amount = 14, partId = "UpperArm_L", woundType = "bite", attackerKind = "zombie",
            })
            T.truthy(#deliveredBarks >= 2, "bite pain and received beats delivered")
            T.equal(deliveredBarks[1].eventType, "combat_injury_pain_reaction", "immediate pain Beat precedes received Beat")
            local beatFlavor = nil
            for _, b in ipairs(deliveredBarks) do
                if b.eventType == "combat_wound_received_beat" then beatFlavor = b.ambientFlavor break end
            end
            T.truthy(beatFlavor ~= nil, "bite received beat delivered")
            T.equal(beatFlavor.observerOnly, false, "injury Beat sets observerOnly=false for player interaction")
            T.equal(beatFlavor.recipientKind, "player", "injury Beat sets recipientKind=player")
            T.truthy(type(beatFlavor.responsePlanID) == "string" and beatFlavor.responsePlanID ~= "", "injury Beat carries responsePlanID")

            local ctx = {
                npcID = "triage-vic",
                npcRecord = injured,
                interactionLifecycle = {
                    activeBeat = {
                        id = "beat_triage_1",
                        eventRef = beatFlavor.eventRef,
                        threadID = beatFlavor.threadID,
                        responsePlanID = beatFlavor.responsePlanID,
                        realizationID = beatFlavor.realizationID,
                        offerIDs = beatFlavor.offerIDs,
                        factRefs = beatFlavor.factRefs,
                    },
                },
            }
            local built = Suggestions.Build({}, ctx, {})
            local checkBite = nil
            for _, c in ipairs(built.candidates or {}) do
                if c.id == "combat.injury.check_bite_exposure" then checkBite = c end
            end
            T.truthy(checkBite ~= nil, "combat.injury.check_bite_exposure offer surfaced for bitten NPC")

            local view = { spec = { npcID = "triage-vic", context = ctx }, semanticSuggestions = built }
            local ir = Suggestions.FrameToIR(checkBite.frame, view)
            T.truthy(ir ~= nil, "FrameToIR constructs valid click IR")
            local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories
            local opened = Stories and Stories.Open("combat.injury.triage_exchange", ctx)
            T.truthy(opened and opened.storyID == "combat.injury.triage_exchange" and #(opened.choices or {}) > 0,
                "triage story opens with deterministic choices")
            local resolvedChoice = Stories.ResolveChoice("combat.injury.triage_exchange", opened.choices[1], ctx)
            T.truthy(resolvedChoice and type(resolvedChoice.reply) == "string" and resolvedChoice.reply ~= "",
                "triage story choice resolves deterministic NPC reply")
            Callouts.HandoffInjuryBeatToScene(injured, beatFlavor.threadID, {
                context = ctx, flow = { flowId = "combat.injury.triage_exchange" }, ir = ir, stateValue = "bite_psychopath_threatened", nodeId = "triage_resolution",
            })
            T.equal(Callouts.PendingReplyCount, 0, "pending transient Beat replies cancelled on Scene promotion")
            T.truthy(injured.runtime.activeInjuryTriageState ~= nil, "activeInjuryTriageState stored on injured NPC")

            local policyEval = Wounds.EvaluateBiteConflictPolicy(psycho, injured)
            T.equal(policyEval.suppressedByPlayerOrder, true, "player protection order suppresses psychopath execution impulse")
            T.equal(policyEval.stance, "monitor", "suppressed stance downgrades to monitor")
        end

        -- 5. MP Client Non-Authority Rejection & 200-NPC Scale Benchmark.
        do
            -- Non-authoritative client check
            local origAuth = PNC.Core.IsAuthority
            PNC.Core.IsAuthority = function() return false end
            local clientNpc = makeNPC("mp-client-npc", "ClientShadow")
            local resClient, errClient = Wounds.ApplyCombatDamage(clientNpc, nil, { amount = 20, partId = "Head", woundType = "bullet" })
            -- Restore authority
            PNC.Core.IsAuthority = origAuth

            -- 200-NPC Scale Benchmark: O(1) cached projection hits + physiology ticks
            local cohort = {}
            for i = 1, 200 do
                local npc = makeNPC("scale-" .. tostring(i), "Survivor" .. tostring(i), {
                    presenceState = (i % 2 == 0) and "live" or "abstract",
                    x = 100 + (i % 20), y = 100 + math.floor(i / 20),
                })
                if i % 4 == 0 then
                    npc.health.body.openWoundCount = 1
                    npc.health.body.wounds.ForeArm_L = { id = "sw" .. tostring(i), type = "laceration", partId = "ForeArm_L", severity = 25, bleedingRate = 0.02 }
                    Wounds.InvalidateProjection(npc, "benchmark_seed")
                end
                cohort[i] = npc
            end

            local t0 = os.clock()
            for i = 1, 200 do
                local p1 = Wounds.GetOrBuildProjection(cohort[i])
                local p2 = Wounds.GetOrBuildProjection(cohort[i])
                T.equal(p1, p2, "clean projection returns cached table reference in O(1)")
                Wounds.UpdatePhysiology(cohort[i], 60, { worldHour = worldHours })
            end
            local elapsedMs = (os.clock() - t0) * 1000
            T.truthy(elapsedMs < 250, "200-NPC projection + physiology tick completes well under 250ms budget (actual=" .. string.format("%.2fms", elapsedMs) .. ")")
        end

        do
            local Dressing = require "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Dressing"
            local Codec = require "PNC/Core/Health/Repository/PNC_HealthWoundCodec"
            T.equal(Dressing.Profile("Base.RippedSheets").power, Dressing.Profile("Base.AlcoholRippedSheets").power)
            T.equal(Dressing.Profile("Base.Bandage").power, Dressing.Profile("Base.AlcoholBandage").power)
            T.truthy(Dressing.Profile("Base.Bandage").power > Dressing.Profile("Base.RippedSheets").power)
            T.equal(Dressing.Profile("Base.Bandaid").power, 1.5)
            T.equal(Dressing.Profile("Base.AlcoholBandage").spentType, "Base.BandageDirty")
            T.equal(Dressing.Profile("Base.DenimStrips").spentType, "Base.DenimStripsDirty")
            T.equal(Dressing.Profile("Base.LeatherStrips").spentType, "Base.LeatherStripsDirty")
            T.equal(Dressing.Life(Dressing.Profile("Base.RippedSheetsDirty"), 10), 0)
            local treated = makeNPC("dressing-item-regression")
            Wounds.Ensure(treated).wounds.Hand_L = { type = "laceration", damage = 20, severity = 20, bleedingRate = 0.02 }
            T.truthy(Wounds.Bandage(treated, "Hand_L", nowMs, {
                bandageType = "Base.AlcoholRippedSheets", dirtyAfterWorldHours = 0.1,
            }))
            local wound = treated.health.body.wounds.Hand_L
            T.equal(wound.bandageType, "Base.AlcoholRippedSheets")
            T.truthy(wound.sterileDressing)
            T.equal(Wounds.GetBandageReturnType(wound), "Base.AlcoholRippedSheets")
            worldHours = worldHours + 0.2
            Wounds.Update(treated, nil, nowMs)
            T.truthy(wound.bandageDirty)
            local restored = Codec.sanitizeWound("Hand_L", Codec.compactWound(Codec.sanitizeWound("Hand_L", wound)))
            T.equal(Wounds.GetBandageReturnType(restored), "Base.RippedSheetsDirty")
            local changed, _, previous = Wounds.Bandage(treated, "Hand_L", nowMs, { bandageType = "Base.Bandage" })
            T.truthy(changed)
            T.equal(previous, "Base.RippedSheetsDirty")
            local removed, _, recovered = Wounds.RemoveBandage(treated, "Hand_L")
            T.truthy(removed)
            T.equal(recovered, "Base.Bandage")
            T.falsy(Wounds.RemoveBandage(treated, "Hand_L"), "a removed dressing cannot be collected twice")
            Wounds.Ensure(treated).wounds.ForeArm_L = { type = "fracture", damage = 25, severity = 25 }
            T.truthy(Wounds.Splint(treated, "ForeArm_L", nowMs, { firstAidLevel = 3, splintItem = "Base.WoodenStick2" }))
            local splint = treated.health.body.wounds.ForeArm_L
            T.equal(splint.splintFactor, 2)
            T.equal(Codec.sanitizeWound("ForeArm_L", splint).splintItem, "Base.WoodenStick2")
            worldHours = worldHours + 1
            Wounds.Update(treated, nil, nowMs)
            T.truthy(splint.damage < 25, "splint advances fracture recovery without a bandage")
            local unsplinted = makeNPC("unsplinted-fracture")
            local untreatedFracture = { type = "fracture", damage = 25, severity = 25, lastFractureHealHour = worldHours - 1 }
            Wounds.Ensure(unsplinted).wounds.ForeArm_L = untreatedFracture
            Wounds.Update(unsplinted, nil, nowMs)
            T.truthy(splint.damage < untreatedFracture.damage, "splint recovers a fracture faster")
            local splintRemoved, _, support, fabric = Wounds.RemoveSplint(treated, "ForeArm_L")
            T.truthy(splintRemoved)
            T.equal(support, "Base.WoodenStick2")
            T.equal(fabric, "Base.RippedSheets")
            T.falsy(Wounds.RemoveSplint(treated, "ForeArm_L"), "splint materials cannot be collected twice")
            T.truthy(Wounds.Splint(unsplinted, "ForeArm_L", nowMs, { splintItem = "Base.Splint" }))
            local _, _, crafted, extraFabric = Wounds.RemoveSplint(unsplinted, "ForeArm_L")
            T.equal(crafted, "Base.Splint")
            T.equal(extraFabric, nil)

            local recoveredNPC = makeNPC("healed-but-wearing-dressing")
            Wounds.Ensure(recoveredNPC).wounds.Hand_R = { type = "scratch", damage = 0.1, severity = 0.1 }
            T.truthy(Wounds.Bandage(recoveredNPC, "Hand_R", nowMs, {
                bandageType = "Base.RippedSheets", dirtyAfterWorldHours = 5,
            }))
            worldHours = worldHours + 1
            Wounds.Update(recoveredNPC, nil, nowMs)
            local healed = recoveredNPC.health.body.wounds.Hand_R
            T.truthy(healed.dressingHealed, "a healed wound still carries its physical dressing")
            T.equal(Wounds.GetFunctionalImpairment(recoveredNPC).kind, "none")
            local projection = Wounds.GetOrBuildProjection(recoveredNPC, { preferredPartId = "Hand_R" })
            T.equal(projection.totalWoundCount, 0, "the retained dressing is outside injury projection")
            local persisted = Codec.sanitizeWound("Hand_R", Codec.compactWound(Codec.sanitizeWound("Hand_R", healed)))
            T.truthy(persisted.dressingHealed)
            T.equal(Wounds.GetBandageReturnType(persisted), "Base.RippedSheets")
            local _, _, cleanRag = Wounds.RemoveBandage(recoveredNPC, "Hand_R")
            T.equal(cleanRag, "Base.RippedSheets")
            T.equal(recoveredNPC.health.body.wounds.Hand_R, nil)

        end
    end)

    T.test("organic_wounds_scale", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        local nowMs = 50000
        local worldHour = 100
        local woundEvents = 0
        local eventCounts = {}
        local spatialQueryCount = 0
        local nearbyRowCount = 0
        local npcCount = 0
        local deliveryCount = 0
        local replyQueueCount = 0
        local liveBodies = {}
        local npcRoster = {}

        local function ensureHealth(record)
            record.health = type(record.health) == "table" and record.health or {
                current = 100, max = 100, state = "normal", body = { parts = {}, wounds = {} },
            }
            record.health.body = type(record.health.body) == "table" and record.health.body or { parts = {}, wounds = {} }
            record.health.current = tonumber(record.health.current) or 100
            record.health.max = tonumber(record.health.max) or 100
            record.health.state = record.health.state or "normal"
            return record.health
        end

        PNC = {
            Const = {
                DEFAULT_HP_MAX = 100,
                LIMP_HEALTH_RATIO = 0.40,
                LIMP_WALK_SPEED = 0.44,
                WOUND_BLEED_UPDATE_MS = 1000,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                IsClientOnly = function() return false end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return dx * dx + dy * dy
                end,
                ForEachPlayer = function() end,
                Clamp = function(value, minimum, maximum)
                    value = tonumber(value) or minimum
                    return math.max(minimum, math.min(maximum, value))
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local copy = {}
                    for key, child in pairs(value) do copy[key] = PNC.Core.DeepCopy(child) end
                    return copy
                end,
            },
            Sandbox = {
                CanZombieWoundTransmitKnox = function() return false end,
                IsZombieSalivaTransmissible = function() return false end,
            },
            Registry = {
                Data = npcRoster,
                MarkDirty = function() end,
                Get = function(id) return npcRoster[tostring(id)] end,
                GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    spatialQueryCount = spatialQueryCount + 1
                    nearbyRowCount = npcCount
                    local rows = {}
                    for _, record in pairs(npcRoster) do rows[#rows + 1] = record end
                    return rows
                end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
                AreWarningAllies = function(observer, other)
                    return observer ~= other and observer.factionID == other.factionID
                end,
                GetTeamKey = function(record) return tostring(record.factionID or "scale") end,
            },
            Health = {
                Ensure = ensureHealth,
                ApplyDamage = function(record, _, damage)
                    local health = ensureHealth(record)
                    local amount = tonumber(damage and damage.amount) or 0
                    health.current = math.max(1, health.current - amount)
                    if PNC.NPCWounds and PNC.NPCWounds.ApplyBodyDamage then
                        PNC.NPCWounds.ApplyBodyDamage(record, amount, damage and damage.partId)
                    end
                    return true, health.current
                end,
            },
        }

        local Wounds = T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds.lua")
        Wounds.Internal.Events = {
            emit = function(eventType)
                woundEvents = woundEvents + 1
                eventCounts[tostring(eventType)] = (eventCounts[tostring(eventType)] or 0) + 1
            end,
        }
        Wounds.Internal.EventTypes = {
            NPC_WOUNDED = "NPC_WOUNDED",
            NPC_WOUND_STATE_CHANGED = "NPC_WOUND_STATE_CHANGED",
            NPC_PHYSIOLOGY_BAND_CHANGED = "NPC_PHYSIOLOGY_BAND_CHANGED",
        }
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHour end,
                getWorldAgeDaysSinceBegin = function() return worldHour / 24 end,
            }
        end

        local function makeNPC(id)
            local record = {
                id = id,
                name = "Scale Survivor " .. tostring(id),
                alive = true,
                presenceState = id % 2 == 0 and "live" or "abstract",
                x = ((id % 7) - 3) * 0.5,
                y = ((math.floor(id / 7) % 7) - 3) * 0.5,
                z = 0,
                factionID = "scale",
                social = { relationships = {}, personality = {} },
                runtime = {},
            }
            ensureHealth(record)
            Wounds.Ensure(record)
            npcRoster[tostring(id)] = record
            npcCount = npcCount + 1
            liveBodies[tostring(id)] = {
                getX = function() return record.x end,
                getY = function() return record.y end,
                getZ = function() return record.z end,
            }
            return record
        end

        -- H9-compatible cached-read workload: 200 records, 50 lightly wounded,
        -- two clean projection reads and one physiology update per record.
        local cohort = {}
        for i = 1, 200 do
            local record = makeNPC(i)
            if i % 4 == 0 then
                record.health.body.openWoundCount = 1
                record.health.body.wounds.ForeArm_L = {
                    id = "h9-" .. tostring(i), type = "laceration", partId = "ForeArm_L",
                    severity = 25, bleedingRate = 0.02,
                }
                Wounds.InvalidateProjection(record, "h9_baseline_seed")
            end
            cohort[i] = record
        end

        local cleanStarted = os.clock()
        local cleanCacheValid = true
        for i = 1, #cohort do
            local first = Wounds.GetOrBuildProjection(cohort[i])
            local second = Wounds.GetOrBuildProjection(cohort[i])
            if first ~= second then cleanCacheValid = false end
            Wounds.UpdatePhysiology(cohort[i], 60, { worldHour = 100 })
        end
        local cleanMs = (os.clock() - cleanStarted) * 1000
        T.truthy(cleanCacheValid, "clean projection reads reuse the cached table")
        T.truthy(cleanMs < 250,
            "H9-compatible 200-NPC projection and physiology workload stays under 250ms (actual=" .. string.format("%.2fms", cleanMs) .. ")")

        -- Event-heavy workload: 8 distinct injuries per NPC (1,600 real mutations).
        -- Read the selected/aggregate projection after every event to exercise dirty
        -- invalidation plus rebuild; count the production wound-event emission seam.
        local woundTypes = { "scratch", "laceration", "burn", "fracture", "deep_wound", "deep_wound_glass", "bullet", "laceration" }
        local parts = Wounds.PartOrder
        local eventStarted = os.clock()
        local mutationCount = 0
        local allMutationsAccepted, allProjectionsValid = true, true
        for i = 1, #cohort do
            local record = cohort[i]
            for j = 1, #woundTypes do
                local partId = parts[((j - 1) % #parts) + 1]
                local applied = Wounds.ApplyCombatDamage(record, nil, {
                    amount = 0.25,
                    partId = partId,
                    woundType = woundTypes[j],
                    attackerKind = "human",
                    attackType = "melee",
                })
                if not applied then allMutationsAccepted = false end
                local projection = Wounds.GetOrBuildProjection(record)
                if not projection or not projection.injured then allProjectionsValid = false end
                mutationCount = mutationCount + 1
            end
        end
        local eventMs = (os.clock() - eventStarted) * 1000
        T.truthy(allMutationsAccepted, "event-heavy injury mutations are accepted")
        T.truthy(allProjectionsValid, "event-heavy mutations refresh injury projections")
        T.equal(mutationCount, 1600, "event-heavy workload applies 1,600 injuries")
        T.equal(eventCounts.NPC_WOUNDED or 0, mutationCount, "each accepted injury emits one wound event")

        local postBurstStarted = os.clock()
        local postBurstCacheValid = true
        for i = 1, #cohort do
            local first = Wounds.GetOrBuildProjection(cohort[i])
            local second = Wounds.GetOrBuildProjection(cohort[i])
            if first ~= second then postBurstCacheValid = false end
            Wounds.UpdatePhysiology(cohort[i], 60, { worldHour = 101 })
        end
        local postBurstMs = (os.clock() - postBurstStarted) * 1000
        T.truthy(postBurstCacheValid, "post-burst clean projection reads reuse the cache")

        -- The committed H9 archive lacks the later debug/witness modules below. This
        -- opt-in exit measures only the shared clean-read and event-burst segments.
        if os.getenv("PNC_ORGANIC_WOUNDS_SCALE_H9_ONLY") == "1" then
            print(string.format(
                "WOUND_H9 n=%d lightly_wounded=50 injuries=%d clean_ms=%.2f burst_ms=%.2f post_burst_ms=%.2f budget_ms=250",
                #cohort, mutationCount, cleanMs, eventMs, postBurstMs))

            return
        end

        print(string.format(
            "WOUND_SCALE n=%d injuries=%d wound_events=%d all_events=%d clean_ms=%.2f burst_ms=%.2f post_burst_ms=%.2f",
            #cohort, mutationCount, eventCounts.NPC_WOUNDED or 0, woundEvents, cleanMs, eventMs, postBurstMs))
        T.truthy(eventMs < 10000, "1,600-injury burst remains bounded below 10s (actual=" .. string.format("%.2fms", eventMs) .. ")")

        -- Debug-random workload: drive the public debug injury API with an invalid
        -- wound choice so its production random-type selection and normalized debug
        -- provenance path are exercised for every NPC.
        local debugCallouts, debugTypeCounts = 0, {}
        PNC.ConvoEngine = {
            CombatTargetCallouts = {
                OnNPCWoundReceived = function(_, hitSpec)
                    debugCallouts = debugCallouts + 1
                    if hitSpec and hitSpec.provenance == "debug" then
                        debugTypeCounts[hitSpec.woundType] = (debugTypeCounts[hitSpec.woundType] or 0) + 1
                    end
                    return true
                end,
            },
        }
        local oldZombRand = ZombRand
        local randomState = 0
        ZombRand = function(limit)
            randomState = randomState + 7
            return randomState % math.max(1, tonumber(limit) or 1)
        end
        local debugStarted = os.clock()
        local debugApplied = 0
        for i = 1, #cohort do
            nowMs = nowMs + 5
            worldHour = worldHour + 0.001
            local partId = Wounds.PartOrder[((i - 1) % #Wounds.PartOrder) + 1]
            local applied = Wounds.ApplyDebugWound(cohort[i], nil, partId, "random", 0.1)
            if applied then debugApplied = debugApplied + 1 end
        end
        local debugMs = (os.clock() - debugStarted) * 1000
        ZombRand = oldZombRand
        local randomTypeCount = 0
        for _ in pairs(debugTypeCounts) do randomTypeCount = randomTypeCount + 1 end
        T.equal(debugApplied, 200, "debug-random API accepts one wound per NPC")
        T.equal(debugCallouts, 200, "debug wounds use the normalized wound-received callback")
        T.truthy(randomTypeCount >= 3, "debug-random workload selects multiple wound types")

        -- Treatment/physiology workload: dirty a dressing, advance healing/dirtying,
        -- and apply cold/wet exposure for the full cohort through owned wound APIs.
        local treatmentStarted = os.clock()
        local bandagedCount, transitionCount, physiologyCount = 0, 0, 0
        for i = 1, #cohort do
            local record = cohort[i]
            local partId = Wounds.FindTreatableWound(record)
            if partId and Wounds.Bandage(record, partId, nowMs, { dirtyAfterWorldHours = 0.25 }) then
                bandagedCount = bandagedCount + 1
                Wounds.DebugAlmostDirty(record, partId)
            end
            local changed = Wounds.UpdatePhysiology(record, 4, {
                ambientTempC = -8,
                rainIntensity = 0.95,
                windIntensity = 0.8,
                clothingInsulation = 0.05,
                indoors = false,
            })
            if changed then physiologyCount = physiologyCount + 1 end
        end
        worldHour = worldHour + 1
        nowMs = nowMs + 3600000
        for i = 1, #cohort do
            local changed = Wounds.Update(cohort[i], nil, nowMs)
            if changed then transitionCount = transitionCount + 1 end
        end
        local treatmentMs = (os.clock() - treatmentStarted) * 1000
        T.equal(bandagedCount, 200, "all cohort wounds accept bandage treatment")
        T.truthy(physiologyCount > 0, "cold/wet exposure changes physiology bands")
        T.truthy(transitionCount > 0, "wound updates process dirty-dressing/healing transitions")
        T.truthy((eventCounts.NPC_PHYSIOLOGY_BAND_CHANGED or 0) > 0,
            "physiology band changes emit the production event")

        -- Load the production witness/arbitration/delivery/Scene entrypoints. Keep
        -- only transport and spatial visibility as measured test doubles.
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_SituationQuery"
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WoundProfile"
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WoundRoles"
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WoundDelivery"
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Wounds"
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_InjuryScene"
        local Callouts = PNC.ConvoEngine.CombatTargetCallouts
        local CalloutInternal = PNC.ConvoEngine.CombatTargetCalloutsInternal
        Callouts.ResolveSemanticLine = function(_, _, _, _, eventRef, _, _, options)
            return "A survivor is hurt.", {
                realizationID = "semantic.combat.injury.scale",
                presentationClass = "BARK",
                responsePlanID = options and options.responsePlanID,
                offerIDs = options and options.offerIDs,
                eventRef = eventRef,
            }
        end
        Callouts.DeliverBark = function()
            deliveryCount = deliveryCount + 1
            return 1
        end
        Callouts.EnqueueCustomReply = function(spec)
            replyQueueCount = replyQueueCount + 1
            if type(spec.onDelivered) == "function" then
                spec.speaker.runtime = spec.speaker.runtime or {}
                spec.onDelivered(spec.speaker, nowMs)
            end
            return true
        end
        Callouts.RecordHighSalienceInjuryMemory = function() end
        Callouts.SeverityRank = function(value)
            local ranks = { none = 0, minor = 1, moderate = 2, severe = 3, critical = 4 }
            return ranks[tostring(value or "none")] or 0
        end

        local rawFindObservers = CalloutInternal.FindNearbyInjuryObservers
        local maxNearbyObservers = 0
        CalloutInternal.FindNearbyInjuryObservers = function(...)
            local rows = rawFindObservers(...)
            maxNearbyObservers = math.max(maxNearbyObservers, #rows)
            return rows
        end
        local rawSelectResponders = CalloutInternal.SelectWoundResponders
        local maxArbitrationCandidates, maxSelectedResponders = 0, 0
        CalloutInternal.SelectWoundResponders = function(mates, ...)
            maxArbitrationCandidates = math.max(maxArbitrationCandidates, #mates)
            local selected = rawSelectResponders(mates, ...)
            maxSelectedResponders = math.max(maxSelectedResponders, #selected)
            return selected
        end

        -- Actual debug wounds now run through OnNPCWoundReceived, pain Beat policy,
        -- nearby observer selection, and bounded responder arbitration.
        local witnessedDebugStarted = os.clock()
        local witnessedDebugApplied = 0
        for i = 1, 200 do
            nowMs = nowMs + 5000
            worldHour = worldHour + 0.01
            local partId = Wounds.PartOrder[((i + 4) % #Wounds.PartOrder) + 1]
            local applied = Wounds.ApplyDebugWound(cohort[i], nil, partId, "random", 0.1)
            if applied then witnessedDebugApplied = witnessedDebugApplied + 1 end
        end
        local witnessedDebugMs = (os.clock() - witnessedDebugStarted) * 1000
        T.equal(witnessedDebugApplied, 200, "production callout path accepts each debug injury")
        T.truthy(deliveryCount > 0, "production callout path delivers pain/injury Beats")
        T.truthy(maxNearbyObservers <= 8, "production injury observer roster stays capped at eight")
        T.truthy(maxArbitrationCandidates >= 2, "production responder arbitration considers multiple candidates")
        T.truthy(maxSelectedResponders <= 2, "production responder arbitration selects at most two candidates")

        -- Encounter observation runs the production bounded spatial query against
        -- the 200-record roster, then commits at most one visible-condition Beat.
        local rawRows = CalloutInternal.FindInjuryEncounterNeighbors(cohort[1], 6)
        T.truthy(#rawRows <= 24, "production encounter neighbor list is capped at 24")
        local beforeEncounterDeliveries = deliveryCount
        local encounterStarted = os.clock()
        local encountered = Callouts.OnInjuryEncounterCellChanged({
            id = "fresh-observer", name = "New Witness", x = cohort[1].x, y = cohort[1].y, z = 0,
            alive = true, skills = {}, runtime = {}, factionID = "scale",
        }, nowMs + 1)
        local encounterMs = (os.clock() - encounterStarted) * 1000
        T.truthy(encountered, "fresh observer recognizes one nearby visible injury")
        T.equal(deliveryCount - beforeEncounterDeliveries, 1,
            "one encounter transition opens no more than one observation Beat")

        -- Ensure the two-responder path is reachable for a bonded survivor plus a
        -- medic during a severe injury, while arbitrary candidate rosters stay capped.
        local arbitrationTarget = {
            id = "scale-arbitration-target", alive = true, x = 0, y = 0,
            runtime = {}, health = { body = { openWoundCount = 1 } },
        }
        local bond = {
            id = "scale-bond", alive = true, x = 0.5, y = 0, skills = {}, runtime = {},
            social = { personality = { compassion = 0.8 }, relationships = {
                ["npc:" .. arbitrationTarget.id] = { state = "friend", approval = 40 },
            } },
        }
        local medic = {
            id = "scale-medic", alive = true, x = 1, y = 0, skills = { FirstAid = 3 }, runtime = {},
            social = { personality = { compassion = 0.5 }, relationships = {} },
        }
        local arbitrationCandidates = { bond, medic }
        for i = 3, 8 do
            arbitrationCandidates[i] = {
                id = "scale-candidate-" .. tostring(i), alive = true, x = i, y = 0,
                skills = {}, runtime = {}, social = { personality = {}, relationships = {} },
            }
        end
        local severeProfile = {
            effectiveWoundTier = "fracture",
            physicalSeverityBand = "severe",
            severityBand = "severe",
            woundTierPriority = 4,
            totalWoundCount = 1,
            selectedWound = { bodyPart = "UpperLeg_L", woundType = "fracture", physicalSeverity = "severe" },
        }
        local arbitrationStarted = os.clock()
        local selectedResponders = rawSelectResponders(arbitrationCandidates, arbitrationTarget, severeProfile, nowMs + 100)
        local arbitrationMs = (os.clock() - arbitrationStarted) * 1000
        T.equal(#selectedResponders, 2, "severe injury selects bonded and medic responders")
        T.truthy(#arbitrationCandidates > #selectedResponders, "arbitration prunes the candidate roster")

        -- Exercise the real lightweight injury triage scene handoff.
        local sceneStarted = os.clock()
        local sceneOpened, sceneClosed = 0, 0
        for i = 1, 200 do
            local helper = cohort[i]
            local injured = cohort[(i % #cohort) + 1]
            local scene = Callouts.HandoffInjuryBeatToScene(helper, "wound-scale:" .. tostring(i), {
                playerID = "player:scale",
                context = { playerID = "player:scale", player = { id = "player:scale", isPlayer = true } },
                participants = { injured },
                now = nowMs + i,
                ttlMs = 5000,
            })
            if scene then
                sceneOpened = sceneOpened + 1
                Callouts._activeTriageScenes[scene.id] = nil
                sceneClosed = sceneClosed + 1
            end
        end
        local sceneMs = (os.clock() - sceneStarted) * 1000
        T.equal(sceneOpened, 200, "production injury handoff opens 200 bounded Scenes")
        T.equal(sceneClosed, 200, "production triage scene table closes each opened Scene")

        -- Regression checks: continuous micro-healing must not spam sync/dirty/revision,
        -- witness cache stays bounded on observer runtime, and undelivered encounters back off.
        do
            local dirtyCount = 0
            local origDirty = PNC.Registry.MarkDirty
            PNC.Registry.MarkDirty = function(_, rsn)
                if rsn == "wounds" then dirtyCount = dirtyCount + 1 end
            end
            local healer = makeNPC(201)
            Wounds.ApplyCombatDamage(healer, nil, { amount = 10, partId = "UpperArm_L", woundType = "laceration", attackerKind = "npc" })
            Wounds.Bandage(healer, "UpperArm_L", nowMs, { bandageType = "Base.Bandage", dirtyAfterWorldHours = 24 })
            healer.runtime.forceSyncEvent = nil
            healer.runtime.lastWoundDirtyAt = nowMs
            local revBefore = healer.runtime.injuryRevision
            dirtyCount = 0
            for step = 1, 3 do
                nowMs = nowMs + 1000
                worldHour = worldHour + 0.05
                Wounds.Update(healer, nil, nowMs)
            end
            T.equal(healer.runtime.forceSyncEvent, nil, "partial healing ticks do not force network health sync")
            T.equal(healer.runtime.injuryRevision, revBefore, "partial healing ticks do not bump injuryRevision")
            T.equal(dirtyCount, 0, "partial healing throttles MarkDirty inside flush window")
            nowMs = nowMs + 6000
            worldHour = worldHour + 20.0
            Wounds.Update(healer, nil, nowMs)
            T.equal(healer.runtime.forceSyncEvent, "wound_healed", "completed wound healing emits forceSyncEvent")
            T.truthy((healer.runtime.injuryRevision or 0) > revBefore, "completed wound healing bumps injuryRevision")
            T.equal(dirtyCount, 1, "completed wound healing marks record dirty once")
            PNC.Registry.MarkDirty = origDirty

            local backoffObs = { id = "obs-reg", name = "Watcher", x = healer.x, y = healer.y, z = 0, alive = true, skills = {}, runtime = {} }
            local openInjured = makeNPC(202)
            openInjured.x, openInjured.y = healer.x + 1, healer.y
            Wounds.ApplyCombatDamage(openInjured, nil, { amount = 12, partId = "ForeArm_R", woundType = "laceration", attackerKind = "npc" })
            local origDeliver = Callouts.DeliverBark
            Callouts.DeliverBark = function() return 0 end
            local ok1, reason1 = Callouts.OnVisibleConditionObserved(backoffObs, openInjured, nowMs, { fromEncounter = true })
            T.equal(ok1, false, "undelivered encounter fails cleanly")
            T.equal(reason1, "observation_not_delivered", "undelivered encounter reports delivery failure")
            local ok2, reason2 = Callouts.OnVisibleConditionObserved(backoffObs, openInjured, nowMs + 1000, { fromEncounter = true })
            T.equal(ok2, false, "encounter repeats back off while undelivered")
            T.equal(reason2, "observation_backoff", "undelivered encounter enters 5s backoff")
            Callouts.DeliverBark = origDeliver
            local ok3 = Callouts.OnVisibleConditionObserved(backoffObs, openInjured, nowMs + 6000, { fromEncounter = true })
            T.truthy(ok3, "encounter observation recovers after backoff window")
            T.truthy(type(backoffObs.runtime.observedInjuries) == "table" and #(backoffObs.runtime.observedInjuries.order or {}) == 1,
                "witness observation cache lives on bounded observer runtime")
        end

        print(string.format(
            "WOUND_EVENTS debug_random_ms=%.2f random_types=%d treatment_physiology_ms=%.2f witnessed_debug_ms=%.2f raw_rows=%d neighbors=%d observer_cap=%d responder_candidates=%d max_responders=%d pair_selected=%d/8 encounter_ms=%.2f arbitration_ms=%.2f scenes=%d/%d scene_ms=%.2f deliveries=%d queued_replies=%d",
            debugMs, randomTypeCount, treatmentMs, witnessedDebugMs, nearbyRowCount, #rawRows,
            maxNearbyObservers, maxArbitrationCandidates, maxSelectedResponders,
            #selectedResponders, encounterMs, arbitrationMs, sceneOpened, sceneClosed,
            sceneMs, deliveryCount, replyQueueCount))
    end)

    T.test("revive", function()
        -- uses shared kernel T
        local root = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local sharedRoot = T.path("ProjectHoomans", "shared", "")
        local coreRoot = T.path("PsychopatzCore", "common", "")
        T.addPackagePaths()
        local now = 10000
        local records = {}
        local bodies = {}
        local broadcasts = 0
        local clearedAggro = 0
        local scheduledAt
        local currentWorldHour = 10

        getGameTime = function()
            return { getWorldAgeHours = function() return currentWorldHour end }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return (dx * dx) + (dy * dy)
                end,
            },
            Const = {
                DEFAULT_HP_MAX = 100,
                DEFAULT_ENGINE_BUFFER = 2,
                INCAPACITATED_HP = 1,
                INCAPACITATED_ENGINE_BUFFER = 1.5,
                INCAPACITATED_GRACE_MS = 1500,
                INCAPACITATED_TIMEOUT_MS = 30000,
                RECENT_DAMAGE_SHOW_MS = 4000,
                DEBUG_COMBAT_HOLD_MS = 2500,
                REVIVE_HP = 10,
                REVIVE_PROTECTION_MS = 3000,
                REVIVE_BANDAGE_TYPE = "Base.Bandage",
                REVIVE_BANDAGE_COUNT = 5,
                REVIVE_RANGE = 3,
                BANDAGE_RANGE = 3,
                BANDAGE_TYPE = "Base.Bandage",
                BANDAGE_TYPES = { "Base.Bandage", "Base.RippedSheets" },
                BANDAGE_HEAL_PER_WORLD_HOUR = 1.5,
                BANDAGE_FIRST_AID_HEAL_BONUS = 0.25,
                BANDAGE_DIRTY_AFTER_WORLD_HOURS = 8,
                INCAPACITATED_RECOVERY_HP = 5,
                WOUND_BLEED_UPDATE_MS = 1000,
                WOUND_DIRTY_FLUSH_MS = 5000,
                PRESENCE_LIVE = "live",
                PRESENCE_CORPSE = "corpse",
            },
            Registry = {
                Get = function(id) return records[id] end,
                GetLiveZombie = function(id) return bodies[id] end,
                MarkDirty = function() end,
            },
            Network = {
                BroadcastRecord = function() broadcasts = broadcasts + 1 end,
            },
            BodyLifecycle = {
                CreateVanillaCorpse = function() end,
            },
            ZombieAggro = {
                ClearForNPCBody = function() clearedAggro = clearedAggro + 1 end,
            },
            Scheduler = {
                Schedule = function(_, dueAt) scheduledAt = dueAt end,
            },
        }

        T.load(root .. "Base/PNC_Sandbox.lua")
        T.load(root .. "Health/PNC_Health.lua")
        T.load(root .. "Health/PNC_NPCWounds.lua")
        T.load(root .. "Health/PNC_Treatment.lua")
        T.load(root .. "Health/PNC_Revive.lua")

        local function makeBody(x, y, z)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                setUseless = function() end,
                setHealth = function() end,
                setZombiesDontAttack = function() end,
            }
        end

        local function makeRecord(id)
            local record = {
                id = id,
                x = 0,
                y = 0,
                z = 0,
                alive = true,
                presenceState = "live",
                runtime = {},
                health = {
                    current = 1,
                    max = 100,
                    state = "incapacitated",
                    downedAt = 0,
                    reviveUntil = now + 10000,
                },
            }
            local bodyHealth = PNC.NPCWounds.Ensure(record)
            bodyHealth.wounds.Head = {
                partId = "Head",
                type = "laceration",
                bleedingRate = 0.05,
                severity = 10,
                damage = 10,
                bandaged = false,
            }
            PNC.NPCWounds.Recalculate(record)
            return record
        end

        local function makePlayer(bandageCount, x)
            local removed = 0
            local values = {}
            local list = {}
            local inventory = {}
            local i
            function list:size() return #values end
            function list:get(index) return values[index + 1] end
            function inventory:getAllTypeRecurse() return list end
            function inventory:getItemCount() return #values - removed end
            for i = 1, bandageCount do
                local container = {}
                local item = {}
                function container:Remove()
                    removed = removed + 1
                end
                function item:getContainer() return container end
                values[#values + 1] = item
            end
            return {
                getInventory = function() return inventory end,
                getX = function() return x or 0 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                removedCount = function() return removed end,
            }
        end

        local downed = makeRecord("downed")
        records[downed.id] = downed
        bodies[downed.id] = makeBody(0, 0, 0)

        SandboxVars = nil
        T.equal(PNC.Sandbox.ZombiesTargetDownedNPC(), false, "sandbox default")
        T.equal(PNC.Sandbox.CanZombieTargetRecord(downed), false, "downed targeting default")
        T.equal(PNC.Health.ApplyDamage(downed, bodies[downed.id], {
            amount = 12,
            attackerKind = "zombie",
        }), false, "protected zombie damage")
        T.equal(downed.health.state, "incapacitated", "protected state")

        downed.health.reviveUntil = now - 1
        PNC.Health.Update(downed, bodies[downed.id], now)
        T.equal(downed.health.state, "incapacitated", "downed NPC does not bleed out")
        T.equal(PNC.Health.CanRevive(downed), true, "expired legacy timer does not block revive")

        SandboxVars = { ProjectHoomans = { ZombiesTargetDownedNPC = true } }
        T.equal(PNC.Sandbox.CanZombieTargetRecord(downed), true, "enabled downed targeting")
        local beforeVit = tonumber(downed.health.vitality) or 100
        PNC.Health.ApplyDamage(downed, bodies[downed.id], {
            amount = 12,
            attackerKind = "zombie",
        })
        T.truthy((tonumber(downed.health.vitality) or beforeVit) < beforeVit, "enabled hit drains downed vitality")
        PNC.Health.ApplyDamage(downed, bodies[downed.id], {
            amount = 1000,
            attackerKind = "zombie",
        })
        T.equal(downed.health.state, "dead", "enabled final blow depletes downed vitality")

        local reviveRecord = makeRecord("revive")
        records[reviveRecord.id] = reviveRecord
        bodies[reviveRecord.id] = makeBody(0, 0, 0)
        local shortPlayer = makePlayer(0, 0)
        local success, reason = PNC.Revive.Try(shortPlayer, reviveRecord.id)
        T.equal(success, false, "missing bandage rejected")
        T.equal(reason, "missing_bandages", "missing bandage reason")
        T.equal(shortPlayer.removedCount(), 0, "failed revive consumes nothing")

        local farPlayer = makePlayer(1, 4)
        success, reason = PNC.Revive.Try(farPlayer, reviveRecord.id)
        T.equal(success, false, "distant revive rejected")
        T.equal(reason, "too_far", "distance reason")
        T.equal(farPlayer.removedCount(), 0, "distant revive consumes nothing")

        local player = makePlayer(1, 0)
        success, reason = PNC.Revive.Try(player, reviveRecord.id)
        T.equal(success, true, "valid bulk bandage compatibility")
        T.equal(reason, "wounds_bandaged", "bulk bandage reason")
        T.equal(player.removedCount(), 1, "one material per wound")
        T.equal(reviveRecord.health.state, "incapacitated", "bandage does not instantly revive")
        T.equal(reviveRecord.health.current, 1, "bandage grants no instant health")
        T.equal(reviveRecord.health.body.bandagedWoundCount, 1, "wound was bandaged")
        T.equal(broadcasts, 1, "revive broadcast")
        T.equal(clearedAggro, 0, "bandaging does not fake recovery")

        currentWorldHour = currentWorldHour + 3
        now = now + 1000
        PNC.Health.Update(reviveRecord, bodies[reviveRecord.id], now)
        T.equal(reviveRecord.health.state, "normal", "healing threshold resumes walking")
        T.truthy(reviveRecord.health.current >= 5, "gradual healing did not reach recovery threshold")
        T.equal(clearedAggro, 1, "actual recovery clears zombie pressure")
        T.equal(PNC.Sandbox.CanZombieTargetRecord(reviveRecord), false, "recovery protection")
        local protectedHealth = reviveRecord.health.current
        T.equal(PNC.Health.ApplyDamage(reviveRecord, bodies[reviveRecord.id], {
            amount = 12,
            attackerKind = "zombie",
        }), false, "recovery protection blocks zombie damage")
        T.equal(reviveRecord.health.current, protectedHealth, "protected recovery health")

        now = now + PNC.Const.REVIVE_PROTECTION_MS + 1
        PNC.Health.Update(reviveRecord, bodies[reviveRecord.id], now)
        T.equal(PNC.Sandbox.CanZombieTargetRecord(reviveRecord), true, "recovery protection expires")

        local transitionAnimations = 0
        local transitionResets = 0
        local transitionRecord = {
            id = "transition",
            alive = true,
            presenceState = "live",
            runtime = {},
            health = {
                current = 5,
                max = 100,
                state = "normal",
                recentDamageUntil = 0,
                reviveProtectionUntil = 0,
            },
        }
        PNC.PathService = {
            Reset = function() transitionResets = transitionResets + 1 end,
        }
        PNC.Animation = {
            ApplyDowned = function() transitionAnimations = transitionAnimations + 1 end,
        }
        T.equal(PNC.Health.ApplyDamage(transitionRecord, makeBody(0, 0, 0), {
            amount = 10,
            attackerKind = "player",
            type = "transition_test",
        }), true, "damage enters incapacitation")
        T.equal(transitionRecord.health.state, "incapacitated", "transition health state")
        T.equal(transitionResets, 1, "transition resets path ownership")
        T.equal(transitionAnimations, 1, "transition applies downed state immediately")
        T.equal(scheduledAt, now + 50, "transition schedules downed reassertion")

        local halted = 0
        local downedAnimations = 0
        PNC.BehaviorCommon = {
            GetOwner = function() return nil end,
            ClearCombatTarget = function(record)
                record.runtime.target = nil
                record.runtime.targetKind = "none"
                record.runtime.combatBlockReason = "incapacitated"
            end,
            HaltMovement = function() halted = halted + 1 end,
        }
        PNC.Animation = {
            ApplyDowned = function() downedAnimations = downedAnimations + 1 end,
        }
        T.load(root .. "Behaviors/PNC_Behavior_Incapacitated.lua")
        local behaviorRecord = makeRecord("behavior")
        behaviorRecord.runtime.target = { kind = "zombie" }
        behaviorRecord.runtime.attackAction = { kind = "shove" }
        PNC.BehaviorIncapacitated.Tick(behaviorRecord, {})
        T.equal(behaviorRecord.runtime.target, nil, "incapacitated target cleared")
        T.equal(behaviorRecord.runtime.attackAction, nil, "incapacitated attack cleared")
        T.equal(behaviorRecord.runtime.combatBlockReason, "incapacitated", "incapacitated combat blocked")
        T.equal(halted, 1, "incapacitated NPC held still")
        T.equal(downedAnimations, 1, "incapacitated pose maintained")
    end)

    T.test("stale_shell_corpse_cleanup", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function square(corpses)
            local value = corpses or {}
            return {
                getDeadBodys = function() return list(value) end,
                getStaticMovingObjects = function() return list(value) end,
                transmitRemoveItemFromSquare = function() end,
            }
        end

        local squares = {}
        local function squareKey(x, y, z)
            return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        end

        local function corpse(modData, hostSquare)
            local removed = false
            local current = hostSquare
            local value = {
                getModData = function() return modData end,
                getSquare = function() return hostSquare end,
                getCurrentSquare = function() return current end,
                setSquare = function(_, nextSquare) hostSquare = nextSquare end,
                setCurrent = function(_, nextSquare) current = nextSquare end,
                removeFromWorld = function() removed = true end,
                removeFromSquare = function() removed = true end,
            }
            value.wasRemoved = function() return removed end
            return value
        end

        local now = 1000
        local records = {}
        local bodies = {}

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                BODY_TAG_VERSION = 1,
                BODY_SHELL_RESPAWN_DELAY_MS = 350,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                LogWarn = function() end,
            },
            Registry = {
                LiveByID = {},
                Get = function(id) return records[tostring(id)] end,
                EnsureLoaded = function() end,
                ForEach = function(callback)
                    for _, record in pairs(records) do callback(record) end
                end,
            },
        }

        getCell = function()
            return {
                getZombieList = function() return list(bodies) end,
                getGridSquare = function(_, x, y, z)
                    return squares[squareKey(math.floor(x), math.floor(y), math.floor(z))]
                end,
            }
        end

        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_State.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_World.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_Identity.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Startup/PNC_BodyLifecycle_Startup_RecordCleanup.lua")

        local liveRecord = {
            id = "npc-live",
            alive = true,
            presenceState = "abstract",
            x = 100,
            y = 100,
            z = 0,
            runtime = {},
        }
        records[liveRecord.id] = liveRecord

        local liveSquare = square()
        squares[squareKey(100, 100, 0)] = liveSquare
        local staleShellCorpse = corpse({
            PNC_Owner = "ProjectHoomans",
            PNC_NPC = true,
            PNC_UUID = liveRecord.id,
            PNC_BodyKind = "live",
        }, liveSquare)
        local ordinaryCorpse = corpse({}, liveSquare)
        liveSquare.getDeadBodys = function()
            return list({ staleShellCorpse, ordinaryCorpse })
        end
        liveSquare.getStaticMovingObjects = liveSquare.getDeadBodys

        T.equal(
            PNC.BodyLifecycle.CleanupRecordShells(liveRecord, now),
            1,
            "stale managed shell corpse was cleaned before materialization"
        )
        T.equal(staleShellCorpse.wasRemoved(), true,
            "stale managed shell corpse remained in the loaded square")
        T.equal(ordinaryCorpse.wasRemoved(), false,
            "ordinary corpse was removed by live-shell cleanup")

        local corpseRecord = {
            id = "npc-dead",
            alive = false,
            presenceState = "corpse",
            x = 110,
            y = 110,
            z = 0,
            runtime = {},
        }
        records[corpseRecord.id] = corpseRecord
        local corpseSquare = square()
        squares[squareKey(110, 110, 0)] = corpseSquare
        local authoritativeCorpse = corpse({
            PNC_UUID = corpseRecord.id,
            PNC_DeathMarkerID = corpseRecord.id,
            PNC_BodyKind = "corpse",
        }, corpseSquare)
        corpseSquare.getDeadBodys = function() return list({ authoritativeCorpse }) end
        corpseSquare.getStaticMovingObjects = corpseSquare.getDeadBodys
        T.equal(PNC.BodyLifecycle.CleanupRecordShells(corpseRecord, now), 0,
            "dead NPC corpse entered the live-shell cleanup lane")
        T.equal(authoritativeCorpse.wasRemoved(), false,
            "authoritative NPC corpse was removed")

        local passengerRecord = {
            id = "npc-passenger",
            alive = true,
            presenceState = "abstract",
            x = 120,
            y = 120,
            z = 0,
            runtime = { vehiclePassenger = { active = true } },
        }
        records[passengerRecord.id] = passengerRecord
        local passengerSquare = square()
        squares[squareKey(120, 120, 0)] = passengerSquare
        local passengerCorpse = corpse({
            PNC_UUID = passengerRecord.id,
            PNC_NPC = true,
            PNC_BodyKind = "live",
        }, passengerSquare)
        passengerSquare.getDeadBodys = function() return list({ passengerCorpse }) end
        passengerSquare.getStaticMovingObjects = passengerSquare.getDeadBodys
        T.equal(PNC.BodyLifecycle.CleanupRecordShells(passengerRecord, now), 0,
            "vehicle passenger entered stale corpse cleanup")
        T.equal(passengerCorpse.wasRemoved(), false,
            "vehicle passenger-associated body was removed")
    end)

    T.test("stamina_physical_movement", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Stamina/PNC_Stamina_Movement.lua"

        local now = 1000
        PNC = {
            Core = {
                Now = function()
                    return now
                end,
            },
            Const = {
                STAMINA_MOVE_DRAIN_WALK = 3,
                STAMINA_MOVE_DRAIN_RUN = 10,
                STAMINA_MOVE_DRAIN_SNEAK = 4,
                STAMINA_MOVE_DRAIN_CRAWL = 2.2,
                STAMINA_MOVE_DRAIN_RECOVERY_WALK = 1.4,
                STAMINA_MOVE_DRAIN_RECOVERY_SNEAK = 1.8,
                STAMINA_MOVE_PROGRESS_LEASE_MS = 750,
                STAMINA_MOVE_EXHAUST_PAUSE = 0.2,
                STAMINA_MOVE_EXHAUST_RESUME = 0.35,
                STAMINA_MOVE_RECOVERY_PAUSE = 0.12,
                STAMINA_MOVE_RECOVERY_RESUME = 0.25,
                STAMINA_MOVE_CRAWL_PAUSE = 0.08,
                STAMINA_MOVE_CRAWL_RESUME = 0.18,
                STAMINA_SPRINT_BREATHER_MS = 1500,
            },
            Stamina = {},
        }

        T.load(FILE)

        PNC.Stamina.GetRatio = function(recordValue)
            return recordValue.stamina.current
                / recordValue.stamina.max
        end

        local record = {
            stamina = {
                current = 100,
                max = 100,
                encumbranceDrainMultiplier = 1,
            },
            runtime = {
                pathing = {
                    phase = "active",
                    profileKey = "run",
                    staminaMode = "travel",
                    lastPhysicalMoveAt = 0,
                },
            },
        }

        local drain = PNC.Stamina.ApplyMovementDrain(record, 1)
        T.truthy(drain == 0 and record.stamina.current == 100,
            "movement intent drained stamina without physical progress")

        record.runtime.pathing.lastPhysicalMoveAt = now
        drain = PNC.Stamina.ApplyMovementDrain(record, 1)
        T.truthy(drain == 10 and record.stamina.current == 90,
            "recent physical running progress did not drain stamina")

        now = now + 751
        drain = PNC.Stamina.ApplyMovementDrain(record, 1)
        T.truthy(drain == 0 and record.stamina.current == 90,
            "stalled delegated movement continued draining stamina")

        record.stamina.current = 10
        record.runtime.moveExhausted = false
        record.runtime.sprintSlowUntil = 0
        local profile = PNC.Stamina.BuildMovementProfile(
            record,
            "run",
            {
                now = now,
                moving = true,
                staminaMode = "travel",
            }
        )
        T.truthy(profile.profileKey == "recovery_walk",
            "ordinary exhausted travel invented a crouch posture")

        record.runtime.sprintSlowUntil = 0
        profile = PNC.Stamina.BuildMovementProfile(
            record,
            "run",
            {
                now = now,
                moving = true,
                staminaMode = "sneak",
            }
        )
        T.truthy(profile.profileKey == "recovery_sneak",
            "explicit stealth recovery lost its crouch posture")
    end)

    T.test("surgical_treatment", function()
        -- uses shared kernel T
        local now = 10000
        local worldHour = 50.0

        getGameTime = function()
            return { getWorldAgeHours = function() return worldHour end }
        end
        getScriptManager = function() return nil end
        isServer = function() return false end
        isClient = function() return false end

        PNC = {
            Const = {
                BANDAGE_TYPE = "Base.Bandage",
                BANDAGE_TYPES = {
                    "Base.AlcoholBandage", "Base.Bandage", "Base.Bandaid",
                    "Base.AlcoholRippedSheets", "Base.RippedSheets",
                    "Base.BandageDirty", "Base.RippedSheetsDirty",
                },
                BANDAGE_RANGE = 3.0,
                BANDAGE_DIRTY_AFTER_WORLD_HOURS = 8,
                BANDAGE_HEAL_PER_WORLD_HOUR = 1.5,
                TACTICAL_CLASS_COLONIST = "colonist",
                TACTICAL_CLASS_NEUTRAL = "neutral",
                TACTICAL_CLASS_HOSTILE = "hostile",
                ABSTRACT_MEDICAL_TREATMENT_TYPE = "PNC.AbstractMedical",
                ABSTRACT_MEDICAL_TREATMENT_NAME = "Abstract medical treatment",
            },
            Core = {
                IsAuthority = function() return true end,
                Now = function() return now end,
                Clamp = function(v, lo, hi)
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do out[k] = PNC.Core.DeepCopy(val) end
                    return out
                end,
                DistanceSq = function(x1, y1, x2, y2) return (x1 - x2) ^ 2 + (y1 - y2) ^ 2 end,
            },
            Registry = {
                Data = {},
                Get = function(id) return PNC.Registry.Data[tostring(id)] end,
                GetLiveZombie = function() return nil end,
                MarkDirty = function() end,
            },
            Network = {
                BroadcastRecord = function() end,
            },
            Skills = {
                GetLevel = function() return 4 end,
                AddXP = function() end,
            },
            Inventory = {
                EnsureRecordInventory = function(rec)
                    rec.inventory = rec.inventory or { items = {}, revision = 1 }
                    rec.inventory.items = rec.inventory.items or {}
                    return rec.inventory
                end,
                ApplyDelta = function(rec, ops)
                    local inv = PNC.Inventory.EnsureRecordInventory(rec)
                    for _, op in ipairs(ops or {}) do
                        if op.op == "remove" then
                            inv.items[op.itemID] = nil
                        elseif op.op == "update" and inv.items[op.itemID] then
                            inv.items[op.itemID].stack = op.stack
                        end
                    end
                    inv.revision = (tonumber(inv.revision) or 0) + 1
                    return true
                end,
                AddItems = function(rec, specs)
                    local inv = PNC.Inventory.EnsureRecordInventory(rec)
                    local ids = {}
                    for i, spec in ipairs(specs or {}) do
                        local id = "item_" .. tostring(inv.revision) .. "_" .. tostring(i)
                        inv.items[id] = { id = id, type = spec.type, stack = spec.stack or 1 }
                        ids[#ids + 1] = id
                    end
                    inv.revision = (tonumber(inv.revision) or 0) + 1
                    return true, nil, ids
                end,
            },
        }

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Treatment.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Treatment.lua"))

        local Wounds = PNC.NPCWounds
        local Treatment = PNC.Treatment

        local function makeNPC(id, opts)
            opts = opts or {}
            local rec = {
                id = id,
                alive = true,
                recruited = opts.recruited == true,
                colonyOwned = opts.recruited == true,
                tacticalClass = opts.recruited and "colonist" or "neutral",
                x = 0, y = 0, z = 0,
                runtime = {},
                health = { current = 60, max = 100, state = "normal" },
                inventory = { items = opts.items or {}, revision = 1 },
            }
            Wounds.Ensure(rec)
            PNC.Registry.Data[id] = rec
            return rec
        end

        -- 1. AI-owned NPC with NO tweezers/suture/disinfectant cures lodged bullet -> disinfect -> stitch -> bandage.
        do
            local ai = makeNPC("ai_bullet", {
                recruited = false,
                items = { r1 = { id = "r1", type = "Base.RippedSheets", stack = 2 } },
            })
            ai.health.body.wounds.UpperLeg_L = {
                partId = "UpperLeg_L",
                type = "bullet",
                haveBullet = true,
                deepWounded = true,
                bleedingRate = 0.095,
                damage = 14,
                infectedWound = true,
                woundInfectionLevel = 1.2,
            }
            T.equal(Treatment.CanNPCExtractForeignBody(ai), true, "AI-owned NPC can extract lodged bullets without tweezers")

            local p1 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
            T.equal(p1 and p1.action, "remove_bullet", "Step 1: AI removes lodged bullet first")
            local ok1, r1 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p1)
            T.truthy(ok1, r1)
            T.equal(ai.health.body.wounds.UpperLeg_L.haveBullet, false, "bullet extracted")

            local p2 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
            T.equal(p2 and p2.action, "disinfect", "Step 2: AI disinfects infected wound without disinfectant item")
            local ok2, r2 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p2)
            T.truthy(ok2, r2)
            T.truthy((ai.health.body.wounds.UpperLeg_L.alcoholLevel or 0) >= 0.5, "wound disinfected")

            local p3 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
            T.equal(p3 and p3.action, "stitch", "Step 3: AI stitches deep wound without suture kit")
            local ok3, r3 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p3)
            T.truthy(ok3, r3)
            T.equal(ai.health.body.wounds.UpperLeg_L.stitched, true, "deep wound stitched")

            local p4 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
            T.equal(p4 and p4.action, "bandage", "Step 4: AI bandages after surgical care")
            local ok4, r4 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p4)
            T.truthy(ok4, r4)
            T.equal(ai.health.body.wounds.UpperLeg_L.bandaged, true, "wound bandaged")
        end

        -- 2. AI-owned NPC cures lodged glass & limb fracture without tools.
        do
            local ai = makeNPC("ai_glass_frac", { recruited = false })
            ai.health.body.wounds.Hand_R = {
                partId = "Hand_R",
                type = "deep_wound_glass",
                haveGlass = true,
                deepWounded = true,
                bleedingRate = 0.075,
                damage = 11,
            }
            ai.health.body.wounds.LowerLeg_R = {
                partId = "LowerLeg_R",
                type = "fracture",
                fractured = true,
                damage = 10,
            }
            local pg = Treatment.ResolveNextAction(ai, ai, "Hand_R")
            T.equal(pg and pg.action, "remove_glass", "AI extracts lodged glass without tweezers")
            T.truthy(Treatment.ExecuteResolvedAction(ai, ai, "Hand_R", pg))
            T.equal(ai.health.body.wounds.Hand_R.haveGlass, false, "glass extracted")

            local pf = Treatment.ResolveNextAction(ai, ai, "LowerLeg_R")
            T.equal(pf and pf.action, "splint", "AI splints limb fracture without splint item")
            T.truthy(Treatment.ExecuteResolvedAction(ai, ai, "LowerLeg_R", pf))
            T.equal(ai.health.body.wounds.LowerLeg_R.splinted, true, "fracture splinted")
        end

        -- 3. Player-owned colonist WITHOUT tweezers applies emergency bandage first, then extracts once given tweezers.
        do
            local col = makeNPC("col_bullet", {
                recruited = true,
                items = { b1 = { id = "b1", type = "Base.Bandage", stack = 2 } },
            })
            col.health.body.wounds.UpperLeg_L = {
                partId = "UpperLeg_L",
                type = "bullet",
                haveBullet = true,
                deepWounded = true,
                bleedingRate = 0.095,
                damage = 14,
            }
            T.equal(Treatment.CanNPCExtractForeignBody(col), false, "colonist without tweezers cannot extract bullet")
            local pNoTool = Treatment.ResolveNextAction(col, col, "UpperLeg_L")
            T.equal(pNoTool and pNoTool.action, "bandage", "colonist without tweezers applies emergency pressure bandage")
            T.equal(pNoTool and pNoTool.missingTool, "missing_tweezers", "reports missing_tweezers")
            T.truthy(Treatment.ExecuteResolvedAction(col, col, "UpperLeg_L", pNoTool))
            T.equal(col.health.body.wounds.UpperLeg_L.bandaged, true, "emergency bandage applied")
            T.equal(col.health.body.wounds.UpperLeg_L.haveBullet, true, "bullet still lodged")

            -- While bandaged without tweezers, FindTreatableWound does not spin.
            T.falsy(Wounds.FindTreatableWound(col, { canExtractForeign = Treatment.CanNPCExtractForeignBody(col) }),
                "no infinite retry while bandaged without tweezers")

            -- Give colonist tweezers + suture needle -> bullet becomes treatable, unwraps bandage, keeps reusable tweezers, stitches!
            col.inventory.items.tw1 = { id = "tw1", type = "Base.Tweezers", stack = 1 }
            col.inventory.items.sn1 = { id = "sn1", type = "Base.SutureNeedle", stack = 1 }
            T.equal(Treatment.CanNPCExtractForeignBody(col), true, "colonist with tweezers can extract bullet")
            local treatPart = Wounds.FindTreatableWound(col, { canExtractForeign = true })
            T.equal(treatPart, "UpperLeg_L", "lodged bullet re-queued once tweezers are present")

            local pExt = Treatment.ResolveNextAction(col, col, "UpperLeg_L")
            T.equal(pExt and pExt.action, "remove_bullet", "colonist extracts bullet with tweezers")
            T.truthy(Treatment.ExecuteResolvedAction(col, col, "UpperLeg_L", pExt))
            T.equal(col.health.body.wounds.UpperLeg_L.haveBullet, false, "colonist extracted bullet")
            T.equal(col.health.body.wounds.UpperLeg_L.bandaged, false, "temporary bandage unwrapped cleanly")
            T.truthy(col.inventory.items.tw1 ~= nil, "tweezers remain in inventory (reusable)")

            local pSut = Treatment.ResolveNextAction(col, col, "UpperLeg_L")
            T.equal(pSut and pSut.action, "stitch", "colonist stitches deep wound with SutureNeedle")
            T.truthy(Treatment.ExecuteResolvedAction(col, col, "UpperLeg_L", pSut))
            T.equal(col.health.body.wounds.UpperLeg_L.stitched, true, "colonist stitched wound")
            T.falsy(col.inventory.items.sn1, "SutureNeedle consumed on stitch")
        end

        -- 4. Player health-panel surgical action (SP/MP authoritative TryBandage route) requires tweezers unless debugFree.
        do
            local target = makeNPC("target_bullet", { recruited = true })
            target.health.body.wounds.Torso_Upper = {
                partId = "Torso_Upper",
                type = "bullet",
                haveBullet = true,
                deepWounded = true,
                bleedingRate = 0.095,
                damage = 14,
            }
            local hasTweezers = false
            local removedItems = 0
            local mockContainer = { Remove = function() removedItems = removedItems + 1 end }
            local mockItem = { getContainer = function() return mockContainer end, getFullType = function() return "Base.Tweezers" end }
            local player = {
                getX = function() return 0.5 end,
                getY = function() return 0.5 end,
                getZ = function() return 0 end,
                getInventory = function()
                    return {
                        getAllTypeRecurse = function(_, ft)
                            if hasTweezers and ft == "Base.Tweezers" then
                                return { size = function() return 1 end, get = function() return mockItem end }
                            end
                            return { size = function() return 0 end, get = function() return nil end }
                        end,
                    }
                end,
            }
            local okNoTool, errNoTool = Treatment.TryBandage(player, target.id, "Torso_Upper", {
                consumeItem = true,
                surgicalAction = "remove_bullet",
            })
            T.falsy(okNoTool, "player cannot remove bullet without tweezers")
            T.equal(errNoTool, "missing_tweezers")

            hasTweezers = true
            local okWithTool, resWithTool = Treatment.TryBandage(player, target.id, "Torso_Upper", {
                consumeItem = true,
                surgicalAction = "remove_bullet",
            })
            T.truthy(okWithTool, resWithTool)
            T.equal(target.health.body.wounds.Torso_Upper.haveBullet, false, "player removed bullet")
            T.equal(removedItems, 0, "player tweezers are reusable and not consumed")
        end
    end)

    T.test("unified_authority_medical", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- This is the negative authority proof for medical response ownership.  No first-party
        -- PNC_SocialFlavorDefinitions_* file is loaded; the medical phases must still
        -- select a bounded semantic response plan and selected wording.
        PNC = { ConvoEngine = {} }
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )
        require("tests.dialogue_test_loader").loadAll()

        T.falsy(PNC.SocialFlavorDefinitions,
            "semantic medical selection does not require first-party definitions")

        local function facts(eventRef, values)
            values = values or {}
            values.eventRef = eventRef
            values.authoritative = true
            values.disclosure = "player"
            return { [eventRef] = values }
        end

        local function resolve(eventType, eventID, context)
            context = context or {}
            context.eventType = eventType
            context.eventRef = eventID
            context.eventID = eventID
            local result = Reactions.Resolve({
                eventType = eventType,
                eventID = eventID,
                npcID = "npc-medical",
                act = "REQUEST",
                context = context,
            })
            T.truthy(result, eventType .. " selects a semantic realization")
            T.truthy(result.fallback and result.fallback ~= "",
                eventType .. " carries selected wording")
            T.truthy(result.responsePlan,
                eventType .. " carries its selected ResponsePlan")
            T.truthy(result.realizationFamily,
                eventType .. " carries realization provenance")
            return result
        end

        local call = resolve("incapacitated_call", "event:medical:call", {
            downedNeed = "bleedout",
            factRefs = { "event:medical:call" },
            semanticEventFacts = facts("event:medical:call", {
                summary = "the NPC was incapacitated",
                happened = "the NPC was incapacitated",
                need = "bleedout",
                attacker = "zombie",
            }),
        })
        T.equal(call.realizationFamily, "semantic.medical.distress.call",
            "incapacitated call uses the phase-specific semantic pool")
        T.equal(#(call.offerIDs or {}), 3,
            "call exposes only the three grounded medical follow-ups")

        local update = resolve("incapacitated_update", "event:medical:update", {
            downedNeed = "bandage",
            factRefs = { "event:medical:update" },
            semanticEventFacts = facts("event:medical:update", {
                summary = "the NPC remains incapacitated",
                need = "bandage",
            }),
        })
        T.equal(update.realizationFamily, "semantic.medical.distress.update",
            "incapacitated update uses the phase-specific semantic pool")
        T.equal(#(update.offerIDs or {}), 2,
            "update hides the attacker question when no attacker fact is known")

        local repeatLine = resolve("incapacitated_repeat", "event:medical:repeat", {
            downedNeed = "bandage",
            factRefs = { "event:medical:repeat" },
            semanticEventFacts = facts("event:medical:repeat", {
                summary = "the NPC remains incapacitated",
                need = "bandage",
            }),
        })
        T.equal(repeatLine.realizationFamily, "semantic.medical.distress.repeat",
            "incapacitated repeat uses the phase-specific semantic pool")
        T.falsy(repeatLine.fallback == update.fallback,
            "repeat wording is a separate semantic realization")

        local teammate = resolve("witnessed_teammate_hurt", "event:medical:teammate", {
            medicalBandageRequired = true,
            medicalBandageStatus = "missing",
            factRefs = { "event:medical:teammate" },
            semanticEventFacts = facts("event:medical:teammate", {
                summary = "a teammate was hurt",
                happened = "a teammate was hurt",
                attacker = "zombie",
                need = "bandage",
            }),
        })
        T.equal(teammate.realizationID,
            "hk_mdt_mis",
            "teammate medical supply wording is selected semantically")
        T.equal(#(teammate.offerIDs or {}), 3,
            "teammate hurt exposes only grounded medical follow-ups")

        local treatment = resolve("treated_wound", "event:medical:treatment", {
            downedNeed = "bandage",
            factRefs = { "event:medical:treatment" },
            semanticEventFacts = facts("event:medical:treatment", {
                summary = "the wound was treated",
                need = "bandage",
            }),
        })
        T.equal(treatment.realizationFamily, "semantic.medical.distress.treatment",
            "treatment acknowledgement uses the semantic medical pool")
        T.equal(#(treatment.offerIDs or {}), 2,
            "treatment does not invent an attacker fact")

        local unknown = resolve("incapacitated_call", "event:medical:unknown", {
            downedNeed = "help",
            factRefs = { "event:medical:unknown" },
            semanticEventFacts = {},
        })
        T.equal(#(unknown.offerIDs or {}), 0,
            "unknown medical facts expose no stale follow-up offers")
    end)

    T.test("whole_body_infection", function()
        -- uses shared kernel T
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
                Now = function() return 0 end,
            },
            Const = { DEFAULT_HP_MAX = 100 },
            Sandbox = {
                NPCZombieInfectionChance = function() return 100 end,
                NPCInfectionMortalityHours = function() return 48 end,
            },
            Registry = { MarkDirty = function() end },
            NPCWounds = {
                Internal = {},
                PartOrder = { "Head", "Torso_Upper" },
                Parts = {
                    Head = { id = "Head" },
                    Torso_Upper = { id = "Torso_Upper" },
                },
            },
        }

        local worldHour = 0
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHour end }
        end
        PNC.NPCWounds.Internal.WorldHour = function() return worldHour end

        PNC.Health = {
            Ensure = function(record)
                record.health = record.health or {
                    current = 100, max = 100, state = "normal",
                }
                return record.health
            end,
            ApplyDamage = function(record, _, event)
                PNC.NPCWounds.ApplyBodyDamage(record, event.amount)
                return true
            end,
        }

        local root = T.path("ProjectHoomans", "root", "")
        T.load(root .. "shared/PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(root .. "shared/PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua")
        T.load(root .. "shared/PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_WholeBody.lua")
        T.load(root .. "shared/PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Infection.lua")
        T.load(root .. "shared/PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Diagnostics.lua")
        T.load(root .. "shared/PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Debug.lua")

        local infectionDebugMessages = {}
        PNC.Core.IsRecordDebugEnabled = function(record)
            return record and record.runtime and record.runtime.debug == true
        end
        PNC.Core.LogRecordDebug = function(_, message)
            infectionDebugMessages[#infectionDebugMessages + 1] = message
        end

        local function makeRecord()
            return {
                id = "infection_test",
                alive = true,
                runtime = {},
                health = {
                    current = 100,
                    max = 100,
                    state = "normal",
                    body = {
                        parts = {
                            Head = { current = 100, max = 100 },
                            Torso_Upper = { current = 100, max = 100 },
                        },
                        wounds = {},
                    },
                },
            }
        end

        local unauthorized = makeRecord()
        unauthorized.runtime.debug = true
        PNC.Core.IsAuthority = nil
        local accepted, reason = PNC.NPCWounds.ForceInfection(
            unauthorized, "Head"
        )
        T.equal(accepted, false, "infection mutation fails closed without authority")
        T.equal(reason, "not_authority", "missing authority reason")
        T.contains(infectionDebugMessages[#infectionDebugMessages],
            "health.infection event=force")
        T.contains(infectionDebugMessages[#infectionDebugMessages],
            "status=rejected reason=not_authority")
        T.equal(unauthorized.health.body.infection, nil,
            "missing authority leaves infection state unchanged")
        accepted, reason = PNC.NPCWounds.ApplyDebugWound(
            unauthorized, nil, "Head", "bite"
        )
        T.equal(accepted, false, "debug wound fails closed without authority")
        T.equal(reason.outcome, "not_authority", "debug wound authority result")
        accepted, reason = PNC.NPCWounds.ApplyDebugInfection(
            unauthorized, nil, "Head", "fever"
        )
        T.equal(accepted, false, "debug infection fails closed without authority")
        T.equal(reason, "not_authority", "debug infection authority result")

        PNC.Core.IsAuthority = function() return false end
        unauthorized.health.body.infection = { active = true, progress = 0 }
        accepted, reason = PNC.NPCWounds.Internal.RefreshInfectionState(
            unauthorized, 24, true
        )
        T.equal(accepted, false, "client cannot advance infection state")
        T.equal(reason, "not_authority", "progression authority reason")
        T.equal(unauthorized.health.body.infection.progress, 0,
            "client progression leaves stored state unchanged")
        accepted, reason = PNC.NPCWounds.ClearInfection(unauthorized)
        T.equal(accepted, false, "client cannot clear infection")
        T.equal(reason, "not_authority", "clear authority reason")
        T.truthy(unauthorized.health.body.infection.active,
            "client clear leaves infection active")
        accepted, reason = PNC.NPCWounds.PrepareInfectionDeath(unauthorized)
        T.equal(accepted, false, "client cannot prepare infection death")
        T.equal(reason, "not_authority", "death preparation authority reason")
        T.truthy(unauthorized.health.body.infection.active,
            "client death preparation leaves infection active")
        accepted, reason = PNC.NPCWounds.TriggerInfectionDeath(unauthorized, nil)
        T.equal(accepted, false, "client cannot trigger infection death")
        T.equal(reason, "not_authority", "death trigger authority reason")
        T.truthy(unauthorized.health.body.infection.active,
            "client death trigger leaves infection active")

        PNC.Core.IsAuthority = function() return true end

        local record = makeRecord()
        record.runtime.debug = true
        PNC.NPCWounds.SyncOverallHealth(record)
        T.equal(record.health.body.totalPartHealth, 200,
            "whole-body hitpoints are the sum of limb hitpoints")
        T.equal(record.health.body.totalPartMax, 200,
            "whole-body maximum is the sum of limb maxima")
        T.truthy(PNC.NPCWounds.ForceInfection(record, "Head"),
            "Knox infection can be applied")
        T.contains(infectionDebugMessages[#infectionDebugMessages],
            "health.infection event=apply")
        T.contains(infectionDebugMessages[#infectionDebugMessages],
            "status=applied reason=infected")
        T.equal(PNC.NPCWounds.WholeBody.IsCurable("knox_fever"), false,
            "Knox fever is the incurable fever class")

        worldHour = 43.2
        PNC.NPCWounds.Internal.RefreshInfectionState(record, worldHour, false)
        T.near(record.health.current, 100, 0.000001,
            "fever buildup does not overwrite or damage whole-body HP early")
        T.near(record.health.body.wholeBodyAilments.knox_fever.severity,
            1, 0.000001, "Knox fever reaches full severity before damage")
        T.contains(infectionDebugMessages[#infectionDebugMessages],
            "health.infection event=stage_transition")
        T.contains(infectionDebugMessages[#infectionDebugMessages], "stage=terminal")

        worldHour = 44.2
        PNC.NPCWounds.Internal.RefreshInfectionState(record, worldHour, true)
        T.truthy(record.health.current < 100 and record.health.current > 0,
            "full Knox fever applies incremental whole-body damage")
        local healthyDamage = 100 - record.health.current

        local injured = makeRecord()
        worldHour = 0
        T.truthy(PNC.NPCWounds.ForceInfection(injured, "Head"),
            "second Knox infection can be applied")
        PNC.NPCWounds.ApplyBodyDamage(injured, 70)
        T.near(injured.health.current, 30, 0.000001,
            "pre-existing limb damage lowers aggregate body HP")
        worldHour = 43.2
        PNC.NPCWounds.Internal.RefreshInfectionState(injured, worldHour, false)
        T.near(injured.health.current, 30, 0.000001,
            "Knox fever does not reset existing injuries")
        worldHour = 44.2
        PNC.NPCWounds.Internal.RefreshInfectionState(injured, worldHour, true)
        T.near(30 - injured.health.current, healthyDamage, 0.000001,
            "Knox damage uses the same aggregate body scale for injured NPCs")
        T.truthy(injured.health.current < record.health.current,
            "an already injured NPC succumbs faster")

        local body = injured.health.body
        body.wounds.Head = {
            partId = "Head", bandaged = false, bleedingRate = 0.05,
        }
        PNC.NPCWounds.Recalculate(injured)
        T.truthy(body.wholeBodyAilments.blood_loss.active == true,
            "unbandaged bleeding adds a whole-body flavor marker")
        T.equal(body.wholeBodyAilments.blood_loss.severity, nil,
            "blood-loss flavor marker has no percentage")
        body.wounds.Head.bandaged = true
        PNC.NPCWounds.Recalculate(injured)
        T.equal(body.wholeBodyAilments.blood_loss, nil,
            "bandaging removes the derived blood-loss marker")

        T.truthy(PNC.NPCWounds.ClearInfection(injured),
            "debug/admin infection clear still works")
        T.equal(body.wholeBodyAilments.knox_fever, nil,
            "clearing Knox infection removes its Whole Body fever")
    end)

    T.test("world_hour_needs", function()
        -- Smoke test for unified World-Hour Needs + Anchor-Slope DeterministicStat engine:
        --   1. PNC.DeterministicStat (Anchor/Evaluate/Bake/Shift, HorizonNeed, food/drink conversion, weight)
        --   2. PNC.WorldHourNeeds (0-byte non-colonist pseudo-needs, mutation-only persistence, 0.88 cap,
        --      18h off-screen forage wrap, stamina & stress bake-on-transition anchors)
        --   3. PNC.NeedsStateCodec V3 (compact 9-slot encoding with fuelHours + weight, zero macro bloat)
        --   4. PNC.IndividualNeeds (actor-agnostic Get/Satisfy for non-colonists + recruitment promotion)
        --   5. StrangerEncounters micro-aid satisfaction wiring into WorldHourNeeds
        -- uses shared kernel T
        T.addPackagePaths()

        local worldAgeH = 100.0
        local nowMsVal = 10000

        getGameTime = function()
            return { getWorldAgeHours = function() return worldAgeH end }
        end

        PNC = PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Core = {
            Now = function() return nowMsVal end,
            NowWorldAgeHours = function() return worldAgeH end,
            IsAuthority = function() return true end,
        }
        PNC.NeedsUtils = {
            WorldAgeHours = function() return worldAgeH end,
        }

        local Stat = T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_DeterministicStat.lua"))
        local WorldNeeds = T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_WorldHourNeeds.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsDefinitions.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_MoraleModifierDefinitions.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsStateCodec.lua"))
        local Codec = PNC.NeedsStateCodec

        -- 1. DeterministicStat anchor-slope primitives
        local a = Stat.Anchor(1.0, 1000, -0.0001, 0, 1)
        T.truthy(math.abs(Stat.Evaluate(a, 1000, 0, 1) - 1.0) < 0.0001, "evaluate at t0 returns v0")
        T.truthy(math.abs(Stat.Evaluate(a, 6000, 0, 1) - 0.5) < 0.0001, "evaluate after 5000ms at -0.0001/ms is 0.5")

        -- Bake-on-transition: switch from drain to regen at t=6000
        local baked = Stat.Bake(a, 6000, 0.0002, 0, 1)
        T.truthy(math.abs(baked - 0.5) < 0.0001, "bake returns current evaluated value")
        T.equal(a.t, 6000, "bake stamps new timestamp")
        T.truthy(math.abs(Stat.Evaluate(a, 7500, 0, 1) - 0.8) < 0.0001, "new slope applies cleanly after bake")

        -- Discrete shift (e.g. melee swing cost)
        local shifted = Stat.Shift(a, 7500, -0.3, 0, 1)
        T.truthy(math.abs(shifted - 0.5) < 0.0001, "shift subtracts discrete delta at evaluated timestamp")

        -- HorizonNeed & NeedToHorizon round-trip
        local needAt0, surplus0 = Stat.HorizonNeed(105, 100, 24, 1)
        T.equal(needAt0, 0, "positive fuel horizon yields 0 hunger")
        T.equal(surplus0, 5, "positive fuel horizon reports surplus hours")
        local needAt12 = Stat.HorizonNeed(100, 112, 24, 1)
        T.truthy(math.abs(needAt12 - 0.5) < 0.0001, "12h past horizon over 24h burn yields 0.5 need")
        local backH = Stat.NeedToHorizon(0.5, 112, 24)
        T.truthy(math.abs(backH - 100) < 0.0001, "NeedToHorizon inverts HorizonNeed")

        -- Vanilla PZ food/drink conversion
        local fuelH = Stat.CaloriesToFuelHours(1000, -0.50)
        T.truthy(fuelH > 6 and fuelH < 14, "1000 kcal / -50 hunger meal converts to reasonable world-hours of fuel")
        local waterH = Stat.ThirstToWaterHours(-0.50)
        T.truthy(math.abs(waterH - 6.0) < 0.001, "-0.50 thirst converts to 6h hydration")

        -- Deterministic weight evolution from world-hour fuel surplus/deficit
        local wGain = Stat.EvaluateWeightFromFuelHours(80, 30, 24, false, false, 35, 200)
        local wLoss = Stat.EvaluateWeightFromFuelHours(80, -30, 24, false, false, 35, 200)
        local wFlat = Stat.EvaluateWeightFromFuelHours(80, 0, 24, false, false, 35, 200)
        T.truthy(wGain > 80.5, "sustained fuel surplus increases weight")
        T.truthy(wLoss < 79.5, "sustained fuel deficit decreases weight")
        T.equal(wFlat, 80, "neutral fuel balance keeps weight steady")

        -- 2. WorldHourNeeds: 0-byte non-colonist pseudo-needs + mutation-only persistence
        local roamer = { id = "roamer_alpha", factionID = "strangers" }
        local h1 = WorldNeeds.GetPseudoNeed(roamer, "hunger", 100)
        local h2 = WorldNeeds.GetPseudoNeed(roamer, "hunger", 100)
        T.equal(h1, h2, "untouched non-colonist pseudo-need is deterministic")
        T.equal(roamer.pseudoNeeds, nil, "reading untouched non-colonist allocates 0 bytes of ModData")
        T.truthy(h1 >= 0 and h1 <= 0.88, "non-colonist pseudo-need stays within [0, 0.88]")

        -- Feed roamer a meal descriptor -> allocates only pseudoNeeds.fedH
        local okFeed, afterFeed = WorldNeeds.SatisfyPseudoNeed(roamer, "hunger", { calories = 1200, hungerChange = -0.60 }, 100)
        T.truthy(okFeed, "SatisfyPseudoNeed succeeds for hunger")
        T.truthy(type(roamer.pseudoNeeds) == "table" and type(roamer.pseudoNeeds.fedH) == "number",
            "mutating hunger stores only fedH timestamp")
        T.equal(roamer.pseudoNeeds.drankH, nil, "mutating hunger does not allocate drankH")
        T.truthy(afterFeed < h1 or afterFeed == 0, "feeding lowers hunger need")

        -- After 24h (> 18h off-screen forage cycle), roamer wraps back to non-lethal bounded cycle
        local muchLater = WorldNeeds.GetPseudoNeed(roamer, "hunger", 200)
        T.truthy(muchLater >= 0 and muchLater <= 0.88, "off-screen forage wrap prevents lethal starvation")

        -- Stress anchor (stamina is owned solely by PNC.Stamina — no split system)
        T.equal(WorldNeeds.GetStamina, nil, "WorldNeeds must not carry a duplicate split stamina API")

        WorldNeeds.AddStress(roamer, 0.6, 100)
        T.truthy(math.abs(WorldNeeds.GetStress(roamer, 100) - 0.6) < 0.0001, "stress spike registers at t0")
        T.truthy(WorldNeeds.GetStress(roamer, 105) < 0.25, "stress decays deterministically over world hours")

        -- 3. NeedsStateCodec V3 round-trip (9 compact slots, fuelHours + weight, zero macro bloat)
        T.equal(Codec.VERSION, 3, "NeedsStateCodec version must be 3")
        local encoded = Codec.Encode({
            npc1 = {
                needs = { hunger = 0.25, thirst = 0.40, fatigue = 0.15 },
                hungerOverflow = 0.05,
                nutrition = { fuelHours = 18.5, weight = 78.4 },
                morale = { conditions = { fed = { value = 0.2, days = 2 } }, lastDay = 4 },
            },
        }, worldAgeH)
        T.equal(encoded.v, 3, "V3 payload version is 3")
        T.equal(#encoded.n.npc1, 9, "V3 packed needs tuple must have 9 slots")
        local decodedAll, decodedAt = Codec.Decode(encoded)
        T.equal(decodedAt, worldAgeH, "V3 decode preserves shared timestamp")
        local decoded = decodedAll.npc1
        T.truthy(math.abs(decoded.needs.hunger - 0.25) < 0.005, "V3 decode preserves hunger")
        T.truthy(math.abs(decoded.needs.thirst - 0.40) < 0.005, "V3 decode preserves thirst")
        T.truthy(math.abs(decoded.nutrition.fuelHours - 18.5) < 0.15, "V3 decode preserves fuelHours")
        T.truthy(math.abs(decoded.nutrition.weight - 78.4) < 0.15, "V3 decode preserves weight")
        T.equal(decoded.nutrition.carbohydrates, 0, "V3 decode zeroes legacy carbohydrates")
        T.truthy(decoded.nutrition.calories > 1400, "V3 decode derives display calories from fuelHours")

        -- 4. IndividualNeeds actor-agnostic Get/Satisfy + recruitment promotion
        package.preload["PsychopatzCore/Events/PC_EventBus"] = function()
            return { emit = function() end }
        end
        ModData = { values = {}, getOrCreate = function(key)
            ModData.values[key] = ModData.values[key] or {}
            return ModData.values[key]
        end }
        SandboxVars = { ProjectHoomans = { PlayerOwnedNPCNutritionMode = 2 } }
        PNC.Registry = PNC.Registry or { Data = {}, MarkDirty = function() end }
        PNC.Identity = PNC.Identity or { MixSeed = function() return 1 end }
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Events/PNC_EventDefinitions.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsDefinitions.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_PlayerNeedsModel.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsUtils.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Needs/PNC_NeedsRepository.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Needs/PNC_IndividualNeeds.lua"))

        local Needs = PNC.IndividualNeeds
        local strangerRec = { id = "stranger_recruit", alive = true, factionID = "nomads" } -- not player-owned
        local sHunger = Needs.Get(strangerRec, "hunger")
        T.truthy(type(sHunger) == "number" and sHunger >= 0 and sHunger <= 0.88,
            "IndividualNeeds.Get transparently evaluates non-colonist pseudo-needs")
        T.equal(strangerRec.pseudoNeeds, nil, "IndividualNeeds.Get does not allocate ModData on untouched non-colonist")

        local satOk = Needs.Satisfy(strangerRec, "hunger", 0.5, "ration")
        T.truthy(satOk, "IndividualNeeds.Satisfy works for non-colonists")
        T.truthy(type(strangerRec.pseudoNeeds) == "table" and strangerRec.pseudoNeeds.fedH ~= nil,
            "IndividualNeeds.Satisfy records pseudoNeeds.fedH for non-colonists")

        -- Promote stranger to player colonist: Needs.Ensure migrates pseudoNeeds and clears it
        strangerRec.recruited = true
        strangerRec.vanillaTraits = {}
        strangerRec.vanillaTraitsAuthored = true
        PNC.Registry.Data[strangerRec.id] = strangerRec
        local promoted = Needs.Ensure(strangerRec)
        T.truthy(type(promoted) == "table" and type(promoted.hunger) == "number",
            "Needs.Ensure initializes colonist needs table on recruitment")
        T.equal(strangerRec.pseudoNeeds, nil, "Needs.Ensure clears pseudoNeeds after promoting to colonist")

        -- 5. StrangerEncounters micro-aid satisfies WorldHourNeeds on ACCEPT
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.ConvoEngine.DialogueBeats = PNC.ConvoEngine.DialogueBeats or {}
        local Beats = PNC.ConvoEngine.DialogueBeats
        local emittedBeats = {}
        Beats.RegisterHook = function() end
        Beats.Emit = function(ev, payload)
            emittedBeats[#emittedBeats + 1] = { eventName = ev, payload = payload }
            return true, "aid_thread"
        end
        PNC.ConvoEngine.ConversationDirector = {
            EvaluateCandidate = function() return true end,
            SelectSuggestionForNPC = function() return { speechAct = "ACCEPT" } end,
            MarkSpoken = function() end,
        }
        T.load(T.path("ProjectHoomans", "shared", "PNC/ConvoEngine/PNC_ActorReference.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters.lua"))
        Beats.ResetStrangerEncountersRuntime()

        local hungryDrifter = {
            id = "drifter_aid", name = "Owen", factionID = "drifters",
            socialStyle = "warm", x = 10, y = 10, z = 0, alive = true,
        }
        local helperNpc = {
            id = "helper_aid", name = "Nora", factionID = "settlers",
            socialStyle = "warm", x = 12, y = 10, z = 0, alive = true,
        }
        -- Force hungryDrifter to be hungry (0.75) and hydrated (0.0) at worldAgeH = 100
        hungryDrifter.pseudoNeeds = { fedH = 82, drankH = 105 }
        local beforeAid = WorldNeeds.GetPseudoNeed(hungryDrifter, "hunger", 100)
        T.truthy(beforeAid >= 0.70, "drifter starts hungry before micro-aid")

        local okAid = Beats.TryCrossFactionEncounter({
            { teamKey = "drifters", members = { hungryDrifter } },
            { teamKey = "settlers", members = { helperNpc } },
        }, 50000, { cooldownScale = 1.0 }, false)
        T.truthy(okAid == true and #emittedBeats == 1, "hungry drifter emits stranger encounter")
        T.equal(emittedBeats[1].eventName, "ambient.stranger_aid", "event must be ambient.stranger_aid")
        local afterAid = WorldNeeds.GetPseudoNeed(hungryDrifter, "hunger", 100)
        T.truthy(afterAid < beforeAid, "ACCEPT on ambient.stranger_aid must satisfy stranger hunger via WorldHourNeeds")
    end)
end)

return T.finish("health_medical.health_medical_charlie")
