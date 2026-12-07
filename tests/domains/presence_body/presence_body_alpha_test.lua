-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_alpha", function()
    T.test("activity_status", function()
        -- uses shared kernel T
        local now = 1000
        PNC = {
            Core = { Now = function() return now end },
            FacilityJobDefinitions = { Get = function(capability)
                if capability == "sleep" then
                    return {
                        activityLabelKey = "UI_PNC_Activity_Sleeping",
                        activityText = "Sleeping",
                    }
                end
                if capability == "survival.eat.inventory" then
                    return {
                        activityLabelKey = "UI_PNC_Activity_Eating",
                        activityText = "Eating",
                    }
                end
                if capability == "survival.drink.world" then
                    return {
                        activityLabelKey = "UI_PNC_Activity_Drinking",
                        activityText = "Drinking",
                    }
                end
                if capability == "farm.work" then
                    return {
                        activityLabelKey = "UI_PNC_Activity_Farming",
                        activityText = "Farming",
                    }
                end
            end },
            SettlementRepository = { GetFacility = function(id)
                return id == "barracks:1"
                    and { definitionId = "barracks" } or nil
            end },
            WorkService = { BuildActionInformation = function(record)
                if record.runtime and record.runtime.workOrderId then
                    return { kind = "work_order", operation = "CONSTRUCT" }
                end
                if record.orderSpec and record.orderSpec.kind == "colony_home" then
                    return { kind = "at_home" }
                end
            end },
            WorkItemService = {
                Check = function(_, operation)
                    if operation ~= "FISHING" then return nil end
                    return {
                        operation = "FISHING", ok = false,
                        state = "WAITING_FOR_WORK_ITEM",
                        reason = "no_valid_candidate",
                        role = "primary_tool",
                        requirements = {
                            {
                                role = "primary_tool", labelKey = "Fishing tool",
                                candidates = { "Base.FishingRod" },
                                selected = nil,
                            },
                        },
                    }
                end,
                Status = function() return nil end,
            },
        }

        local Status = T.load("ProjectHoomans", "shared",
            "PNC/Core/Activities/PNC_ActivityStatus.lua")

        local sleep = Status.Build({
            alive = true,
            activeJob = "Sleep",
            runtime = { facilityActivity = {
                capability = "sleep",
                facilityId = "barracks:1",
                phase = "SLEEPING",
            } },
        })
        T.equal(sleep.kind, "activity", "facility emits canonical activity payload")
        T.equal(sleep.fallback, "Sleeping", "sleep has a displayable status")
        T.equal(sleep.facilityDefinitionId, "barracks",
            "facility context survives the activity pipeline")
        T.equal(sleep.providerId, "facility_activity",
            "specific facility provider owns sleep status")

        local legacyFacilityActivity = Status.Build({
            alive = true,
            activeJob = "FacilityActivity",
            orderSpec = {
                kind = "facility_activity", capability = "sleep",
                facilityId = "barracks:1", phase = "SLEEPING",
            },
            runtime = {},
        })
        T.equal(legacyFacilityActivity, nil,
            "orphaned FacilityActivity records are not presented as active")

        local eating = Status.Build({
            alive = true,
            runtime = {
                facilityActivity = {
                    capability = "survival.eat.inventory",
                    phase = "STARTING",
                    activityItemID = "food-1",
                    activityConsumptionMode = "dual",
                },
                supply = {
                    byKind = {
                        FOOD = { lastUsedItem = { fullType = "Base.Apple" } },
                    },
                },
            },
        })
        T.equal(eating.activityItemFullType, "Base.Apple",
            "food activity exposes the selected item type")
        T.equal(eating.activityItemID, "food-1",
            "food activity preserves the exact selected item")
        T.equal(eating.activityItemLabelKey, "UI_PNC_Action_FoodTarget",
            "food activity exposes its item fallback")
        T.equal(eating.activityConsumptionMode, "dual",
            "activity preserves dual-purpose consumable metadata")

        local eatingCandidate = Status.Build({
            alive = true,
            runtime = {
                facilityActivity = {
                    capability = "food.dine", phase = "STARTING",
                    activityItemFullType = "Base.Bread",
                },
            },
        })
        T.equal(eatingCandidate.activityItemFullType, "Base.Bread",
            "food activity keeps the selected item before consumption starts")

        local staleEating = Status.Build({
            alive = true,
            activeJob = "FacilityActivity",
            orderSpec = {
                kind = "facility_activity",
                capability = "survival.eat.inventory",
                activityItemFullType = "Base.Chips",
            },
            runtime = {
                facilityActivity = {
                    capability = "survival.eat.inventory",
                    resourceKind = "personal_food",
                    activityItemID = "food-1",
                    activityItemFullType = "Base.Chips",
                },
                supply = {
                    byKind = {
                        FOOD = {
                            lastUsedItem = { fullType = "Base.Chips" },
                            personalCandidates = {
                                { fullType = "Base.Apple" },
                            },
                        },
                    },
                },
            },
            inventory = { items = {
                ["food-2"] = { type = "Base.Apple" },
            } },
        })
        T.equal(staleEating.activityItemFullType, "Base.Apple",
            "missing selected food does not remain displayed as stale chips")

        local drinking = Status.Build({
            alive = true,
            runtime = { facilityActivity = {
                capability = "survival.drink.world", phase = "STARTING",
            } },
        })
        T.equal(drinking.activityItemLabelKey, "UI_PNC_Action_WaterTarget",
            "drinking activity exposes its water fallback")

        local farming = Status.Build({
            alive = true,
            runtime = { facilityActivity = {
                capability = "farm.work", phase = "WORKING",
                activityItemFullType = "Base.WateringCan",
            } },
        })
        T.equal(farming.activityItemFullType, "Base.WateringCan",
            "farming activity exposes the selected material")

        local fishing = Status.Build({
            alive = true,
            activeJob = "Fishing",
            activeBehavior = "Fishing:WORKING",
            orderSpec = { kind = "fishing" },
            runtime = { fishing = {
                phase = "WORKING",
                activityItemFullType = "Base.CraftedFishingRod",
                lastCatchItemType = "Base.SmallmouthBass",
                lastCatchAt = 1100,
                lastCatchAttemptIndex = 4,
            } },
        })
        T.equal(fishing.activityItemFullType, "Base.CraftedFishingRod",
            "fishing activity exposes the equipped rod")
        T.equal(fishing.lastCatchItemType, "Base.SmallmouthBass",
            "fishing activity exposes the last committed catch")
        T.equal(fishing.lastCatchAttemptIndex, 4,
            "fishing activity exposes the catch attempt index")
        T.equal(fishing.workItemDiagnostic.state, "WAITING_FOR_WORK_ITEM",
            "fishing activity does not expose its work-item diagnostic")
        T.equal(fishing.workItemDiagnostic.missingCandidates[1],
            "Base.FishingRod", "fishing diagnostic omits missing candidates")

        PNC.Const = { ORDER_SCAVENGE = "scavenge" }
        local scavenging = Status.Build({
            id = "bob",
            alive = true,
            activeJob = "Scavenge",
            activeBehavior = "ScavengeItem",
            runtime = {
                worldItem = {
                    action = "grab",
                    phase = "INTERACTING",
                    itemFullType = "Base.CannedBeans",
                },
            },
        })
        T.equal(scavenging.activityItemFullType, "Base.CannedBeans",
            "world-item scavenging activity exposes the exact target item")
        T.equal(scavenging.phase, "INTERACTING",
            "world-item scavenging activity exposes the worker phase")

        local searching = Status.Build({
            id = "bob", alive = true, activeJob = "Scavenge",
            activeBehavior = "ScavengeItem",
            runtime = {},
        })
        T.falsy(searching.activityItemFullType,
            "world-item status never guesses an item before target metadata exists")

        local combat = Status.Build({
            alive = true,
            activeJob = "GuardAnchor",
            runtime = { target = { kind = "zombie" } },
        })
        T.equal(combat.activityId, "engaging",
            "target acquisition is not presented as an active attack")
        T.equal(combat.fallback, "Engaging",
            "target acquisition has a truthful non-attack label")
        T.equal(combat.labelKey, nil,
            "target acquisition does not reuse the Fighting localization key")

        local reacquiring = Status.Build({
            alive = true,
            activeJob = "AtCamp",
            runtime = { threatGuard = {
                active = true,
                phase = "reacquiring",
            } },
        })
        T.falsy(reacquiring.activityId == "combat",
            "threat-guard reacquisition does not claim that an attack is running")
        T.falsy(reacquiring.labelKey == "UI_PNC_Activity_Fighting",
            "threat-guard reacquisition does not reuse the Fighting label")

        local combatLeaseOnly = Status.Build({
            alive = true,
            runtime = { inCombatUntil = now + 2500 },
        })
        T.equal(combatLeaseOnly, nil,
            "a recent combat lease does not claim that an attack is running")

        local activeAttack = Status.Build({
            alive = true,
            runtime = {
                attackAction = { finishAt = now + 500 },
            },
        })
        T.equal(activeAttack.activityId, "combat",
            "an active attack action is presented as Fighting")
        T.equal(activeAttack.fallback, "Fighting",
            "an active attack action retains the Fighting label")

        local expiredAttack = Status.Build({
            alive = true,
            runtime = {
                attackAction = { finishAt = now - 1 },
            },
        })
        T.equal(expiredAttack, nil,
            "an expired attack action does not remain presented as Fighting")

        PNC.BehaviorTreatment = {
            BuildSnapshot = function(record)
                return record.runtime and record.runtime.selfTreatment
            end,
        }
        local bandaging = Status.Build({
            alive = true,
            runtime = {
                selfTreatment = { phase = "bandaging", partId = "Hand_L" },
                inCombatUntil = now + 2500,
            },
        })
        T.equal(bandaging.kind, "treatment",
            "active bandaging owns activity presentation")
        T.equal(bandaging.phase, "bandaging",
            "stale combat lease cannot hide bandaging phase")

        local work = Status.Build({
            alive = true,
            runtime = { workOrderId = "work:1" },
        })
        T.equal(work.kind, "work_order",
            "existing work-order payload remains in the generalized pipeline")

        local generic = Status.Build({
            alive = true,
            activeJob = "GuardAnchor",
            activeBehavior = "GuardAnchor",
            runtime = {},
        })
        T.equal(generic.kind, "behavior",
            "generic behavior is not exposed as a player-facing activity")
        T.equal(generic.behaviorId, "GuardAnchor",
            "generic behavior keeps its machine-readable identity")
        T.equal(generic.fallback, "Guard Anchor",
            "unknown behaviors retain a readable compatibility fallback")

        local followOwner = Status.Build({
            alive = true,
            activeJob = "FollowOwner",
            activeBehavior = "FollowOwner:idle",
            runtime = {},
        })
        T.equal(followOwner.kind, "behavior",
            "FollowOwner idle is classified as debug behavior")
        T.equal(followOwner.behaviorId, "FollowOwner:idle",
            "FollowOwner idle keeps its diagnostic behavior identity")

        Status.Register("mod_activity", 95, function(record)
            if record.runtime and record.runtime.modActivity then
                return {
                    kind = "activity",
                    activityId = "mod:custom",
                    fallback = "Custom Activity",
                }
            end
        end)
        local custom = Status.Build({
            alive = true,
            activeJob = "GuardAnchor",
            runtime = { modActivity = true },
        })
        T.equal(custom.providerId, "mod_activity",
            "external systems can register higher-priority activity providers")
        T.truthy(Status.Unregister("mod_activity"),
            "activity providers can be removed without touching nameplates")
    end)

    T.test("actor_ownership", function()
        -- uses shared kernel T
        local FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/PNC_ActorOwnership.lua"
        )
        local BANDITS_FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Compatibility/Mods/PNC_Compatibility_Bandits.lua"
        )

        local managed = {}

        PNC = {
            Core = {
                IsManagedNPCBody = function(body)
                    return managed[body] == true
                end,
            },
        }

        local function body(modData, bandit)
            return {
                getModData = function() return modData end,
                getVariableBoolean = function(_, name)
                    return name == "Bandit" and bandit == true
                end,
            }
        end

        local human = body({ PNC_NPC = true }, false)
        local foreign = body({}, true)
        local marked = body({}, false)
        local normal = body({}, false)
        managed[human] = true

        local Ownership = T.load(FILE)
        T.load(BANDITS_FILE)

        T.truthy(Ownership.IsHoomansOwned(human),
            "managed Hoomans body was not recognized")
        T.falsy(Ownership.IsBanditOwned(human),
            "Hoomans ownership did not win over a foreign marker")
        T.truthy(Ownership.IsBanditOwned(foreign),
            "Bandits variable was not recognized")
        T.equal(Ownership.GetAdapter("Bandits").version, "Bandits2-B42.20",
            "Bandits adapter version was not registered")
        T.truthy(Ownership.IsForeignOwned(foreign),
            "Bandits body was not classified as foreign-owned")
        T.falsy(Ownership.ShouldHoomansIgnore(normal),
            "ordinary zombie was classified as owned")

        T.truthy(Ownership.MarkHoomansOwned(marked),
            "Hoomans ownership marker was not written")
        T.equal(marked:getModData().PNC_Owner, "ProjectHoomans",
            "Hoomans ownership marker has the wrong owner")
        T.truthy(Ownership.IsHoomansOwned(marked),
            "fresh Hoomans ownership marker was not recognized")

        T.truthy(Ownership.RegisterForeignOwner("TestOwner", function(candidate)
            return candidate == normal
        end), "custom foreign owner was not registered")
        T.equal(Ownership.GetForeignOwner(normal), "TestOwner",
            "custom foreign owner was not detected")
    end)

    T.test("alarm_chopper_shelter_and_banter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 50000
        local worldSoundHandlers = {}
        local ambientSoundHandlers = {}
        local elecChangedHandlers = {}
        local deviceTextHandlers = {}
        local delivered = {}
        local heliActive = false
        local heliAction = nil
        local queriedNPCs = {}

        isClient = function() return false end
        isServer = function() return true end
        getTimestampMs = function() return nowMs end
        getTimeInMillis = function() return nowMs end
        getText = function(k) return k end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 4.5 end,
                getWorldAgeHours = function() return 4.5 * 24 end,
                getTimeOfDay = function() return 14 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 20 end,
            }
        end
        getSandboxOptions = function()
            return {
                doesPowerGridExist = function() return true end,
                getElecShutModifier = function() return 14 end,
                getWaterShutModifier = function() return 14 end,
            }
        end
        getWorld = function()
            return {
                isHydroPowerOn = function() return true end,
                getHelicopter = function()
                    return { isActive = function() return heliActive end }
                end,
            }
        end
        instanceof = function() return false end
        typeof = function(obj)
            return type(obj) == "table" and obj._javaSimpleName or type(obj)
        end
        getClassSimpleName = function(obj)
            return type(obj) == "table" and obj._javaSimpleName or nil
        end

        Events = {
            OnWorldSound = { Add = function(fn) worldSoundHandlers[#worldSoundHandlers + 1] = fn end },
            OnAmbientSound = { Add = function(fn) ambientSoundHandlers[#ambientSoundHandlers + 1] = fn end },
            OnElectricityChanged = { Add = function(fn) elecChangedHandlers[#elecChangedHandlers + 1] = fn end },
            OnDeviceText = { Add = function(fn) deviceTextHandlers[#deviceTextHandlers + 1] = fn end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
            VanillaEventObserver = {
                GetHelicopterState = function() return { active = heliActive } end,
            },
        }

        local playerObj = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 1 end,
            getUsername = function() return "Pat" end,
            getDisplayName = function() return "Pat" end,
            getDescriptor = function() return { getForename = function() return "Pat" end } end,
        }

        local npcMap = {}
        local function makeNPC(id, name, team, x, y, orderKind)
            local rec = {
                id = id,
                name = name,
                team = team,
                factionID = team,
                alive = true,
                presenceState = "live",
                x = x,
                y = y,
                z = 0,
                orderSpec = orderKind and { kind = orderKind } or nil,
                runtime = {},
            }
            npcMap[id] = rec
            return rec
        end

        local g1a = makeNPC("g1_a", "Alex", "team:1", 101, 100, "camp")
        local g1b = makeNPC("g1_b", "Sam", "team:1", 102, 100, "camp")
        local g1c = makeNPC("g1_c", "Morgan", "team:1", 103, 100, "camp")
        local g2a = makeNPC("g2_a", "Riley", "team:2", 105, 100, nil)
        local g2b = makeNPC("g2_b", "Casey", "team:2", 106, 100, nil)
        queriedNPCs = { g1a, g1b, g1c, g2a, g2b }

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return nowMs end,
                NowWorldAgeHours = function() return 108 end,
                ForEachPlayer = function(cb) cb(playerObj) end,
                LogInfo = function() end,
            },
            Registry = {
                Get = function(id) return npcMap[tostring(id)] end,
            },
            SpatialIndex = {
                QueryNPCs = function() return queriedNPCs end,
            },
            Perception = {
                GetTeamKey = function(rec) return rec and rec.team or nil end,
                AreWarningAllies = function(a, b) return a.team == b.team end,
                GetActiveSkirmish = function() return nil end,
                CanSeeWorldObject = function() return true end,
            },
            WorldKnowledge = {
                ObserveHelicopterEpisode = function()
                    if not heliAction then return nil end
                    local act = heliAction
                    heliAction = nil
                    return { action = act, x = 100, y = 100, factID = "fact:heli:1" }
                end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcId, reason, ctx)
                    local af = ctx and ctx.ambientFlavor or {}
                    delivered[#delivered + 1] = {
                        npcId = npcId,
                        reason = reason,
                        poolID = af.poolID,
                        topic = af.topic,
                        role = af.context and af.context.beatRole or nil,
                        text = af.text,
                    }
                    return true
                end,
            },
            ConvoEngine = {
                SocialReactions = {
                    Resolve = function(spec)
                        return {
                            realizationID = tostring(spec.poolID) .. ":" .. tostring(spec.context and spec.context.beatRole or "x"),
                            fallback = "[" .. tostring(spec.poolID) .. "|" .. tostring(spec.context and spec.context.topic or "") .. "|" .. tostring(spec.context and spec.context.beatRole or "") .. "]",
                            presentationClass = "BARK",
                            poolID = spec.poolID,
                        }
                    end,
                },
                TokenFormatter = {
                    FirstTokenName = function(s) return tostring(s or "friend") end,
                    CleanName = function(s) return tostring(s or "") end,
                    CleanLocation = function(s) return tostring(s or "") end,
                    Format = function(text) return text end,
                },
                Lexicon = {
                    Expand = function(raw) return raw end,
                },
            },
        }

        local Beats = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticDialogueBeats.lua")

        -- 1. House alarm start fires across BOTH groups (3 speakers in G1, 2 in G2 staggered).
        worldSoundHandlers[1](104, 100, 0, 600, 600, { _javaSimpleName = "Alarm" })
        for step = 1, 9 do
            nowMs = nowMs + 900
            Beats.Pump(nowMs)
        end
        local alarmOpenCount, alarmChimeCount, g2Reacted = 0, 0, false
        for i = 1, #delivered do
            local d = delivered[i]
            if d.poolID == "semantic.world.alarm.react" then
                if string.find(d.text, "house_alarm_open", 1, true) then alarmOpenCount = alarmOpenCount + 1 end
                if string.find(d.text, "house_alarm_chime", 1, true) then alarmChimeCount = alarmChimeCount + 1 end
                if d.npcId == "g2_a" then g2Reacted = true end
            end
        end
        T.equal(alarmOpenCount, 2, "Both nearby groups should open on house alarm")
        T.equal(alarmChimeCount, 1, "3-member group should include a 3rd-speaker chime")
        T.truthy(g2Reacted, "Second group must also react to house alarm")

        -- 2. House alarm ended fires after silence (>7s without pulses).
        delivered = {}
        nowMs = nowMs + 12000
        Beats.CheckHouseAlarmEnded(nowMs)
        for step = 1, 14 do
            nowMs = nowMs + 900
            Beats.Pump(nowMs)
        end
        local endedOpen = 0
        for i = 1, #delivered do
            if string.find(delivered[i].text, "house_alarm_ended_open", 1, true) then
                endedOpen = endedOpen + 1
            end
        end
        T.equal(endedOpen, 2, "Both nearby groups should react when house alarm finishes")

        -- 3. Helicopter start + ended lifecycle beats (driven by Events.EveryTenMinutes).
        delivered = {}
        heliActive = true
        heliAction = "started"
        nowMs = nowMs + 15000
        Beats.OnEveryTenMinutes(nowMs)
        for step = 1, 14 do
            nowMs = nowMs + 900
            Beats.Pump(nowMs)
        end
        local heliStartCount = 0
        for i = 1, #delivered do
            if string.find(delivered[i].text, "chopper_start_open", 1, true) then
                heliStartCount = heliStartCount + 1
            end
        end
        T.equal(heliStartCount, 2, "Both groups should react to helicopter start")

        delivered = {}
        heliActive = false
        heliAction = "ended"
        nowMs = nowMs + 15000
        Beats.OnEveryTenMinutes(nowMs)
        for step = 1, 14 do
            nowMs = nowMs + 900
            Beats.Pump(nowMs)
        end
        local heliEndCount = 0
        for i = 1, #delivered do
            if string.find(delivered[i].text, "chopper_ended_open", 1, true) then
                heliEndCount = heliEndCount + 1
            end
        end
        T.equal(heliEndCount, 2, "Both groups should react when helicopter ends")

        -- 4. Multi-NPC ambient social submission via unified CoPresenceService.
        delivered = {}
        nowMs = nowMs + 60000
        local CoPresence = require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
        CoPresence.Reset()
        if PNC.ConvoEngine.ConversationDirector then PNC.ConvoEngine.ConversationDirector.ResetRuntime() end
        local submittedSpec = nil
        local ambOk, ambReason = CoPresence.TryTriggerAmbientBubble(nowMs, {
            player = { x = g1a.x or 100, y = g1a.y or 100, z = g1a.z or 0 },
            candidates = { g1a, g1b, g1c },
            forceProbe = true,
            submitSocial = function(spec)
                submittedSpec = spec
                return true, "social_scene_admitted", { accepted = true, sceneID = spec.id }
            end,
        })
        T.truthy(ambOk and type(submittedSpec) == "table",
            "CoPresenceService.TryTriggerAmbientBubble should submit multi-NPC social scene: " .. tostring(ambReason))
        T.truthy(type(submittedSpec.participants) == "table" and #submittedSpec.participants >= 2,
            "Multi-NPC social scene must include nearby group members")

        -- 5. Verify IsHelicopterShelterActive helper in MobileGroupDirector_Ambient_Objective.
        PNC.MobileGroupDirectorInternal = {
            Internal = {
                AmbientTargets = {
                    finite = function(v, fb) return tonumber(v) or fb end,
                },
                memberRecords = function() return {} end,
                updateMobile = function(f) return f end,
            },
        }
        PNC.FactionConstants = {
            MOBILE_AMBIENT_DAY = "day",
            MOBILE_AMBIENT_NIGHT = "night",
            MOBILE_AMBIENT_DAY_START_HOUR = 6,
            MOBILE_AMBIENT_NIGHT_START_HOUR = 20,
        }
        PNC.Factions = {}
        PNC.DirectorConfig = {}
        local AmbObj = T.load("ProjectHoomans", "server", "PNC/Director/MobileGroupDirector/PNC_MobileGroupDirector_Ambient_Objective.lua")
        heliActive = false
        T.equal(AmbObj.IsHelicopterShelterActive({}), false, "Helicopter shelter false when chopper inactive")
        heliActive = true
        T.equal(AmbObj.IsHelicopterShelterActive({}), true, "Helicopter shelter true when chopper active")
    end)

    T.test("ambient_immersion", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        function isClient() return false end
        function isServer() return true end

        -- 1. Doorway/hazard O(1) anchor nudge in AmbientVisitService_MobileSites
        local squares = {
            ["10:10:0"] = {
                getIsoDoor = function() return { id = "door_1" } end,
                getDoor = function(_, north) return north and { id = "door_1" } or nil end,
                isOutside = function() return false end,
            },
            ["11:10:0"] = {
                isOnFire = function() return true end,
                isOutside = function() return false end,
            },
            ["9:10:0"] = {
                getDeadBody = function() return { id = "corpse_1" } end,
                isOutside = function() return false end,
            },
            ["10:11:0"] = {
                isOutside = function() return false end,
                isSolidTrans = function() return false end,
            },
        }
        function getCell()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end

        PNC = {
            Core = { Now = function() return 100000 end },
            Const = { PRESENCE_LIVE = "live" },
            AmbientVisitService = {
                MAX_MOBILE_SITE_CACHE = 32,
                MOBILE_SHELTER_RETRY_HOURS = 0.5,
                Runtime = { mobileSites = {} },
                Internal = {
                    MobileSites = {},
                    number = function(v, fb) return tonumber(v) or fb end,
                    primitiveCopy = function(v) return v end,
                    recordID = function(r) return r and r.id end,
                    mobileShelterKey = function() return "k1" end,
                    boundsOverlap = function() return true end,
                },
            },
        }

        T.load(SERVER .. "World/PNC_AmbientVisitService_MobileSites.lua")
        local MobileSites = PNC.AmbientVisitService.Internal.MobileSites
        local shelterSite = {
            x = 10, y = 10, z = 0,
            movementX = 10, movementY = 10, movementZ = 0,
            roomBounds = { minX = 8, maxX = 12, minY = 8, maxY = 12 },
        }
        MobileSites.adjustAnchorAwayFromHazards(shelterSite)
        T.equal(shelterSite.movementX, 10, "nudges away from doorway, fire, and corpse tiles (x)")
        T.equal(shelterSite.movementY, 11, "nudges onto clean indoor tile (y)")

        -- 2. Event-driven world-event reaction (faceLocation + WorldKnowledge.Acquire + ConvoDSL beat)
        local emitted = {}
        local registeredHooks = {}
        PNC.ConvoEngine = {
            DialogueBeats = {
                RegisterHook = function(name, def) registeredHooks[name] = def end,
                Emit = function(eventType, payload, now)
                    emitted[#emitted + 1] = { eventType = eventType, payload = payload, now = now }
                    return true
                end,
            },
        }

        local faced = {}
        local npcA = {
            id = "neutral_a",
            actorID = "actor:neutral_a",
            alive = true,
            tacticalClass = "neutral",
            x = 20, y = 20, z = 0,
            zombie = {
                faceLocation = function(_, x, y)
                    faced[#faced + 1] = { id = "neutral_a", x = x, y = y }
                end,
            },
            social = { relationships = {} },
        }
        local npcB = {
            id = "neutral_b",
            actorID = "actor:neutral_b",
            alive = true,
            tacticalClass = "neutral",
            x = 22, y = 20, z = 0,
            zombie = {
                faceLocation = function(_, x, y)
                    faced[#faced + 1] = { id = "neutral_b", x = x, y = y }
                end,
            },
        }
        PNC.SpatialIndex = {
            QueryNPCs = function() return { npcA, npcB } end,
        }

        local acquired = {}
        PsychopatzCore = {
            WorldKnowledge = {
                Acquire = function(actorID, factID)
                    acquired[#acquired + 1] = { actorID = actorID, factID = factID }
                    return true
                end,
            },
        }

        T.load(SERVER .. "ConvoEngine/PNC_SemanticDialogueBeats_Environment.lua")
        T.truthy(registeredHooks["ambient.rain_shelter.enter"], "registers rain_shelter.enter hook")
        T.truthy(registeredHooks["ambient.rain_shelter.clear"], "registers rain_shelter.clear hook")
        T.truthy(registeredHooks["ambient.world_event.react"], "registers world_event.react hook")
        T.truthy(registeredHooks["ambient.player_sight"], "registers player_sight hook")

        local okReact = PNC.ConvoEngine.DialogueBeats.OnWorldEventNearNPCs({
            x = 35, y = 25, topic = "meta_gunshot", factID = "fact:gunshot_1",
        }, 100000)
        T.truthy(okReact, "nearby neutral pair reacts to gunshot")
        T.equal(#faced, 2, "both nearby neutrals physically face gunshot location")
        T.equal(faced[1].x, 35, "faces exact event x")
        T.equal(#acquired, 2, "both acquire the WorldKnowledge fact so they remember it in dialogue")
        T.equal(emitted[1].eventType, "ambient.world_event.react", "emits compiled ConvoDSL world_event.react beat")
        T.equal(emitted[1].payload.topic, "meta_gunshot", "passes meta_gunshot topic")

        -- 3. Player-proximity first-sight awareness (armed vs reunion vs cooldown)
        T.load(SERVER .. "Tasking/Autonomy/PNC_CoPresenceService.lua")
        local CoPresence = PNC.CoPresenceService
        CoPresence.Reset()

        local armedPlayer = {
            id = "player_1",
            getUsername = function() return "Alex" end,
            getX = function() return 24 end,
            getY = function() return 20 end,
            isAiming = function() return true end,
        }
        local okSight1, topic1 = CoPresence.EvaluatePlayerSight(npcA, armedPlayer, 100000)
        T.truthy(okSight1, "neutral stranger reacts on first sight of aiming player")
        T.equal(topic1, "armed", "aiming stranger triggers armed warning beat")

        local okSightCd, reasonCd = CoPresence.EvaluatePlayerSight(npcA, armedPlayer, 110000)
        T.falsy(okSightCd, "player-sight cooldown prevents spam")
        T.equal(reasonCd, "cooldown", "reports cooldown")

        -- Known friend triggers reunion beat after cooldown
        npcA.social.relationships["Alex"] = { familiarity = 60, bond = { class = "friend" } }
        local okSight2, topic2 = CoPresence.EvaluatePlayerSight(npcA, armedPlayer, 200000)
        T.truthy(okSight2, "reacts again after cooldown expires")
        T.equal(topic2, "reunion", "known friend triggers warm reunion beat")
    end)

    T.test("audience_floor_and_banter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 80000
        local playerHealth = 100
        local delivered = {}
        local queriedNPCs = {}

        isClient = function() return false end
        isServer = function() return true end
        getTimestampMs = function() return nowMs end
        getTimeInMillis = function() return nowMs end
        getText = function(k) return k end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 3.5 end,
                getWorldAgeHours = function() return 3.5 * 24 end,
                getTimeOfDay = function() return 14 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 20 end,
            }
        end
        getSandboxOptions = function()
            return {
                doesPowerGridExist = function() return true end,
                getElecShutModifier = function() return 14 end,
                getWaterShutModifier = function() return 14 end,
            }
        end
        getWorld = function()
            return { isHydroPowerOn = function() return true end }
        end
        Events = {
            OnWorldSound = { Add = function() end },
            OnAmbientSound = { Add = function() end },
            OnElectricityChanged = { Add = function() end },
            OnDeviceText = { Add = function() end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local playerObj = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 1 end,
            getUsername = function() return "Pat" end,
            getDisplayName = function() return "Pat" end,
            getDescriptor = function() return { getForename = function() return "Pat" end } end,
            getBodyDamage = function()
                return { getOverallBodyHealth = function() return playerHealth end }
            end,
        }

        local alex = { id = "npc_alex", name = "Alex", team = "team:1", alive = true, presenceState = "live", x = 101, y = 100, z = 0, runtime = {} }
        local sam = { id = "npc_sam", name = "Sam", team = "team:1", alive = true, presenceState = "live", x = 102, y = 100, z = 0, runtime = {} }
        local morgan = { id = "npc_morgan", name = "Morgan", team = "team:1", alive = true, presenceState = "live", x = 103, y = 100, z = 0, runtime = {} }
        queriedNPCs = { alex }

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(cb) cb(playerObj) end,
                LogInfo = function() end,
            },
            SpatialIndex = { QueryNPCs = function() return queriedNPCs end },
            Perception = {
                GetTeamKey = function(r) return r and r.team or nil end,
                AreWarningAllies = function(a, b) return a.team == b.team end,
                GetActiveSkirmish = function() return nil end,
                CanSeeWorldObject = function() return true end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcId, _, ctx)
                    local af = ctx and ctx.ambientFlavor or {}
                    delivered[#delivered + 1] = {
                        at = nowMs,
                        npcId = npcId,
                        topic = af.topic,
                        text = af.text,
                    }
                    return true
                end,
            },
            ConvoEngine = {
                SocialReactions = {
                    Resolve = function(spec)
                        return {
                            realizationID = "test:" .. tostring(spec.poolID),
                            fallback = "[" .. tostring(spec.context and spec.context.topic or "") .. "|{listener.name}]",
                            presentationClass = "BARK",
                            poolID = spec.poolID,
                        }
                    end,
                },
                TokenFormatter = {
                    FirstTokenName = function(s) return tostring(s or "friend") end,
                    CleanName = function(s) return tostring(s or "") end,
                    CleanLocation = function(s) return tostring(s or "") end,
                    Format = function(text, toks)
                        return (string.gsub(text, "{([^}]+)}", function(k) return tostring(toks and toks[k] or k) end))
                    end,
                },
                Lexicon = {
                    Expand = function(raw, _, toks)
                        return (string.gsub(raw, "{([^}]+)}", function(k) return tostring(toks and toks[k] or k) end))
                    end,
                },
            },
        }

        local Beats = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticDialogueBeats.lua")
        local Aud = PNC.ConvoEngine.AudienceContext

        -- 1. AudienceContext: solo player, pair (NPC + player), 3+ group, never self-addresses.
        local a1 = Aud.Resolve(alex, { alex }, { includeNearbyPlayer = true, targetCount = 1 })
        T.equal(a1.count, 1, "Self must be excluded; only nearby player counted")
        T.equal(a1.label, "Pat", "Solo player addressee uses forename")
        T.equal(a1.isPlural, false, "Single listener is singular")
        T.equal(a1.tokens["target.him_her"], "it", "Single target pronoun is 'it'")

        local a2 = Aud.Resolve(alex, { sam }, { includeNearbyPlayer = true, targetCount = 3 })
        T.equal(a2.count, 2, "NPC + nearby player = 2 listeners")
        T.equal(a2.isPlural, true, "2 listeners is plural")
        T.equal(a2.includesPlayer, true, "Player included alongside squadmate")
        T.equal(a2.tokens["target.him_her"], "them", "Plural target pronoun is 'them'")
        T.equal(a2.tokens["target.verb_be"], "are", "Plural target verb is 'are'")

        local a3 = Aud.Resolve(alex, { sam, morgan }, { includeNearbyPlayer = true })
        T.equal(a3.count, 3, "2 NPCs + nearby player = 3 listeners")
        T.truthy(a3.label == "everyone" or a3.label == "everybody" or a3.label == "guys", "3+ listeners use group label")

        -- 2. Speech floor pacer prevents simultaneous overlapping turns.
        Beats.ResetRuntime()
        delivered = {}
        local p1 = Beats.BuildWorldThread(alex, nil, {
            refPrefix = "floor:1", family = "test_floor_1", poolID = "test.pool",
            eventType = "test_beat", openRole = "open", priority = 30,
        })
        local p2 = Beats.BuildWorldThread(sam, nil, {
            refPrefix = "floor:2", family = "test_floor_2", poolID = "test.pool",
            eventType = "test_beat", openRole = "open", priority = 30,
        })
        Beats.StartThread(p1, nowMs, {})
        Beats.StartThread(p2, nowMs, {})
        T.equal(#delivered, 1, "Second concurrent non-urgent beat must be deferred by speech floor")
        nowMs = nowMs + 2000
        Beats.Pump(nowMs)
        T.equal(#delivered, 2, "Deferred second beat fires cleanly after floor gap")
        T.truthy((delivered[2].at - delivered[1].at) >= Beats.FLOOR_GAP_MS, "Turns spaced by at least FLOOR_GAP_MS")

        -- 3. Unified CoPresenceService requires at least 2 calm NPCs for NPC-to-NPC social scene.
        Beats.ResetRuntime()
        local CoPresence = require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
        CoPresence.Reset()
        local soloOk, soloReason = CoPresence.TryTriggerAmbientBubble(nowMs + 70000, {
            player = { x = 100, y = 100, z = 0 },
            candidates = { alex },
            forceProbe = true,
            submitSocial = function() return true, "ok" end,
        })
        T.equal(soloOk, false, "Solo NPC without peer should not open NPC-to-NPC social scene")
        T.equal(soloReason, "INSUFFICIENT_CALM_NPCS", "Solo NPC returns INSUFFICIENT_CALM_NPCS")
    end)

    T.test("audit_cleanup_regression", function()
        -- uses shared kernel T
        T.addPackagePaths()
        isClient = function() return false end
        isServer = function() return true end

        local nowMs, worldHour, nextID = 1000, 10, 0
        getGameTime = function() return { getWorldAgeHours = function() return worldHour end } end
        getTimestampMs = function() return nowMs end

        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"
        local CG = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
        local Coord = require "PsychopatzCore/Travel/PsychopatzGroupCorridorCoordinator"

        -- 1. Build 42 IsoMetaChunk hazard calibration + Tier 3 Water exclusion
        local mockInt, hasUnadj = 6.03, true
        getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getChunkDataFromTile = function()
                            return {
                                getZombieIntensity = function() return mockInt end,
                                getUnadjustedZombieIntensity = hasUnadj and function() return 128 end or nil,
                            }
                        end,
                        getZonesIntersecting = function(_, minX, minY)
                            if minX == 0 and minY == 0 then
                                return {
                                    size = function() return 1 end,
                                    get = function()
                                        return {
                                            getType = function() return "Water" end,
                                            getX = function() return 0 end, getY = function() return 0 end,
                                            getWidth = function() return 256 end, getHeight = function() return 256 end,
                                        }
                                    end,
                                }
                            end
                            return { size = function() return 0 end }
                        end,
                        getCellData = function() return nil end,
                    }
                end,
            }
        end

        T.near(CG.EvaluateZombieHazardMultiplier(10, 10), 1.65, 0.02, "B42 6.03 -> ~1.65x")
        mockInt = 0.06
        T.near(CG.EvaluateZombieHazardMultiplier(10, 10), 1.00, 0.01, "B42 0.06 -> 1.0x")
        hasUnadj, mockInt = false, 128
        T.near(CG.EvaluateZombieHazardMultiplier(10, 10), 1.65, 0.01, "legacy 128 -> 1.65x")

        CG.Reset()
        local waterSec = CG.EnsureSector(0, 0)
        local wildInWater = 0
        for i = 1, #waterSec.nodes do if waterSec.nodes[i].kind == "wilderness" then wildInWater = wildInWater + 1 end end
        T.equal(wildInWater, 0, "Tier 3 excludes full-water sector")

        -- 2. Empty group eviction in Coordinator
        Coord.Reset()
        local eg = Coord.GetOrCreate("evict:1", { points = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 } } })
        Coord.RegisterMember(eg, "a1", 0, 0, 0, "active", nowMs)
        T.truthy(Coord.Get("evict:1"), "group present while populated")
        Coord.RemoveMember(eg, "a1")
        T.equal(Coord.Get("evict:1"), nil, "empty group evicted")

        -- Shared PNC fixture
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local stamps, records = {}, {}
        CG.StampBlockedArea = function(x, y, r) stamps[#stamps + 1] = { x = x, y = y, r = r } end
        PsychopatzCore = { SurvivorWorld = { CorridorGraph = CG }, Travel = { GroupCorridorCoordinator = Coord } }
        local function dc(v) if type(v) ~= "table" then return v end; local o = {}; for k, x in pairs(v) do o[k] = dc(x) end; return o end
        PNC = {
            Core = { Now = function() return nowMs end, IsAuthority = function() return true end, DeepCopy = dc, GenerateID = function(p) nextID = nextID + 1; return tostring(p or "id") .. ":" .. tostring(nextID) end },
            Registry = { Get = function(id) return records[tostring(id)] end, GetLiveZombie = function() return nil end, MarkDirty = function() end },
            OrderSystem = { Normalizers = { travel = true }, SetOrder = function(r, o) r.orderSpec = o end },
            NavigationRouter = { ActivateFallback = function() return false end },
            PathService = {}, Network = { QueueRosterDelta = function() end, BroadcastRecord = function() end },
            SpatialIndex = { UpdateNPC = function() end }, Scheduler = { SLOT_MS = 50, Schedule = function() end }, SimulationClock = { Wake = function() end },
        }
        T.load(SHARED .. "Base/PNC_Constants.lua")
        PNC.Const.TRAVEL_LIVE_PROGRESS_TIMEOUT_MS, PNC.Const.TRAVEL_LIVE_RECOVERY_COOLDOWN_MS = 1000, 1000
        T.load(SHARED .. "Pathing/PNC_GroupNavigationService.lua")
        T.load(SHARED .. "Pathing/PNC_LoadedPortalProjector.lua")
        T.load(SHARED .. "Pathing/PNC_EnginePathPlanner.lua")
        T.load(SHARED .. "Travel/PNC_Travel.lua")

        local GroupNav, Projector, Planner, Service = PNC.GroupNavigationService, PNC.LoadedPortalProjector, PNC.EnginePathPlanner, PNC.Travel.Service
        Planner.Internal.EnsureNavigation = function(r) r.runtime = r.runtime or {}; r.runtime.localNavigation = r.runtime.localNavigation or {}; return r.runtime.localNavigation end
        Planner.CanUseNativePath = function() return true end
        Planner.Internal.BeginRequest = function() end
        Planner.Internal.RouteNeed = function() return true, "need" end

        -- 3. Stagger resets on planRevision change
        GroupNav.Reset()
        local recA = { id = "gA", factionID = "fZ", x = 0, y = 0, z = 0, runtime = {}, orderSpec = { kind = "travel" } }
        local recB = { id = "gB", factionID = "fZ", x = 1, y = 0, z = 0, runtime = {}, orderSpec = { kind = "travel" } }
        local g1 = GroupNav.SyncMember(recA, nil, { x = 200, y = 0, z = 0 }, nowMs)
        GroupNav.SyncMember(recB, nil, { x = 200, y = 0, z = 0 }, nowMs)
        T.equal(GroupNav.CanSubmitNativePath(recB, nowMs), false, "waits rev 1")
        T.equal(GroupNav.CanSubmitNativePath(recB, nowMs + 120), true, "allowed rev 1")
        g1.planRevision = g1.planRevision + 1
        T.equal(GroupNav.CanSubmitNativePath(recB, nowMs + 120), false, "stagger resets")
        T.equal(GroupNav.CanSubmitNativePath(recB, nowMs + 240), true, "allowed after reset")

        -- 4. StampBlockedArea + indoor_entry_* + groupRejoinRoute
        T.equal(Projector.ShouldBlockWallGrindFallback(recA, nil, { activeSubGoalKind = "indoor_entry_door" }, nil), true, "blocks indoor_entry_door")
        T.equal(Projector.ShouldBlockWallGrindFallback(recA, nil, { activeSubGoalKind = "indoor_entry_window" }, nil), true, "blocks indoor_entry_window")
        for i = 1, #Projector.Internal.PROBE_RADIANS do Projector.MarkPortalFailed(recA, 50, 60, 0, nowMs + i) end
        T.equal(#stamps, 1, "MarkPortalFailed stamps after full probe sweep")

        getCell = function() return { getGridSquare = function(_, gx, gy) return (gx >= 0 and gx <= 60 and gy >= -30 and gy <= 30) and {} or nil end } end
        local rBody = { getX = function() return 10 end, getY = function() return 0 end, getZ = function() return 0 end }
        local rRec = { id = "rj1", x = 10, y = 0, z = 0, runtime = { groupRejoinRoute = { points = { { x = 10, y = 0, z = 0 }, { x = 40, y = 20, z = 0 }, { x = 100, y = 20, z = 0 } } } } }
        local portal = Projector.Resolve(rRec, rBody, { x = 100, y = 20, z = 0 }, nowMs)
        T.truthy(portal and portal.y > 5, "LoadedPortalProjector follows groupRejoinRoute")

        -- 5. queuedPassageHold clears native request, steers, & releases on grant
        local cleared, grantedNext = 0, false
        local holdRec = { id = "qh1", runtime = { pathing = { phase = "active" }, localNavigation = { upcomingPassage = { toX = 12, toY = 10, toZ = 0 } } } }
        local holdBody = { getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end }
        Planner.Internal.StageUpcomingPathPassage = function() return true end
        Planner.Internal.ClearEngineRequest = function() cleared = cleared + 1 end
        GroupNav.IsCollectiveAllowed = function() return true end
        GroupNav.AcquirePassageSlot = function() if grantedNext then return true, nil end; return false, { x = 10.5, y = 10, z = 0 } end
        local okQ, rQ = Planner.Internal.HandoffUpcomingPassage(holdRec, holdBody, holdRec.runtime.localNavigation)
        T.equal(okQ, true, "queued yields")
        T.equal(rQ, "passage_queued", "passage_queued")
        T.equal(cleared, 1, "cleared request")
        local steer = Planner.GetSteeringTarget(holdRec, holdBody, { x = 20, y = 10, z = 0 }, nil)
        T.near(steer.x, 10.5, 0.01, "steers to holdTarget")
        grantedNext, nowMs = true, nowMs + 300
        Planner.Internal.RouteNeed = function() return false, "arrived" end
        Planner.GetSteeringTarget(holdRec, holdBody, { x = 20, y = 10, z = 0 }, nil)
        T.equal(holdRec.runtime.pathing.queuedPassageHold, nil, "releases hold on grant")

        -- 6. recoverLiveStall triggers GroupNavigationService.ReportLocalStall
        recB.presenceState = "live"
        records[recB.id] = recB
        assert(Service.Start(recB, { x = 200, y = 0, z = 0 }, { directRoute = true }))
        local bBody = { getX = function() return 1 end, getY = function() return 0 end, getZ = function() return 0 end }
        Service.CheckLiveProgress(recB, bBody, nowMs)
        nowMs = nowMs + 2000
        Service.CheckLiveProgress(recB, bBody, nowMs)
        nowMs = nowMs + 2000
        Service.CheckLiveProgress(recB, bBody, nowMs)
        T.truthy(GroupNav.GetStats().stallsSplit >= 1, "recoverLiveStall splits via ReportLocalStall")
    end)

    T.test("base_facilities_search_split", function()
        -- uses shared kernel T
        T.addPackagePaths()

        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return {}
        end

        PNC = PNC or {}

        local data = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingData.lua")

        local function searchField(value)
            return { getText = function() return value end }
        end

        local options = {
            { id = "housing_bed", name = "Wooden Bed", category = "housing" },
            { id = "research_lab", name = "Research Lab", category = "technology" },
            { id = "forge", name = "Simple Forge", category = "blacksmithing" },
        }

        local window = {
            baseBuildingOptions = options,
            baseBuildingCategory = "housing",
            baseBuildingSearch = searchField("research"),
            lastReceiveRevision = 1,
        }

        local globalResults = data.FilteredOptions(window)
        T.equal(#globalResults, 1,
            "facilities search did not search outside the selected category")
        T.equal(globalResults[1].id, "research_lab",
            "facilities search returned the wrong cross-category result")
        T.truthy(data.IsSearchActive(window),
            "facilities search did not enter global-search mode")

        window.baseBuildingSearch = searchField("")
        local categoryResults = data.FilteredOptions(window)
        T.equal(#categoryResults, 1,
            "clearing facilities search did not restore category filtering")
        T.equal(categoryResults[1].id, "housing_bed",
            "clearing facilities search did not restore the selected category")
        T.falsy(data.IsSearchActive(window),
            "empty facilities search is still marked active")

        local layoutSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingLayout_Panes.lua")
        local viewSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingView.lua")
        local paneSource = T.read("ProjectHoomans", "client",
            "PNC/UI/Shared/PNC_ColonyUIComponents.lua")
        T.contains(viewSource, "UI.CreateResizableDivider",
            "Base facilities did not create a shared Core resize divider")
        T.contains(viewSource, "facilityLowerSplitRatio",
            "Base facilities splitter has no per-window saved setting")
        T.contains(viewSource, "ProjectHoomans_BaseBuildingUI.txt",
            "Base facilities splitter is not stored with the Base UI settings")
        T.contains(layoutSource, "Layout.HorizontalSplit",
            "Base facilities lower panes do not use the shared split layout")
        T.contains(paneSource, "Layout.SetBounds(self.content, 0, headerHeight",
            "colony pane content is not offset below its sticky header")
        T.contains(paneSource, "UI.DrawSectionTitle(self, self.headerTitle",
            "colony pane does not render its header outside the scrolling content")

        local function control()
            local value = { bounds = nil }
            function value:getIsVisible() return false end
            function value:layoutContent() self.contentLaidOut = true end
            return value
        end

        local function divider()
            local value = { bounds = nil }
            function value:setRange(minimum, maximum)
                self.minimum, self.maximum = minimum, maximum
            end
            function value:setValue(nextValue)
                self.value = nextValue
            end
            function value:bringToTop() self.broughtToTop = true end
            return value
        end

        local Layout = {
            Pixels = function(value) return value end,
            SetBounds = function(element, x, y, width, height)
                element.bounds = { x = x, y = y, width = width, height = height }
            end,
            HorizontalSplit = function(rect, splitOptions)
                local available = rect.width - splitOptions.gap
                local firstWidth = math.floor(available
                    * (splitOptions.firstRatio or 0.4) + 0.5)
                local minimumFirst = splitOptions.minFirst
                local minimumSecond = splitOptions.minSecond
                firstWidth = math.max(minimumFirst,
                    math.min(available - minimumSecond, firstWidth))
                return {
                    gap = splitOptions.gap,
                    available = available,
                    first = { x = rect.x, width = firstWidth },
                    second = {
                        x = rect.x + firstWidth + splitOptions.gap,
                        width = available - firstWidth,
                    },
                    minimumFirst = minimumFirst,
                    maximumFirst = available - minimumSecond,
                }
            end,
        }

        local function buildLayoutWindow(ratio)
            local value = {
                uiScale = 1,
                baseBuildingLowerSplitRatio = ratio,
                baseBuildingCards = {},
                baseBuildingDetails = control(),
                baseBuildingMaterialPane = control(),
                baseBuildingNativeQueuePane = control(),
                baseBuildingLowerSplitDivider = divider(),
            }
            function value:layoutPane(pane, x, y, width, height)
                Layout.SetBounds(pane, x, y, width, height)
                pane:layoutContent()
            end
            return value
        end

        local panes = T.load("ProjectHoomans", "client",
            "PNC/UI/Base/PNC_BaseBuildingLayout_Panes.lua")
        local firstWindow = buildLayoutWindow(0.66)
        panes.Apply(firstWindow, { x = 0, y = 0, width = 1000, height = 800 },
            Layout, {
                gap = 8, width = 1000, cardsY = 0, detailsHeight = 100,
                lowerHeight = 300, cardsHeight = 100,
            })
        T.truthy(firstWindow.baseBuildingMaterialPane.bounds.width
                > firstWindow.baseBuildingNativeQueuePane.bounds.width,
            "default facilities split did not give Requirements more room")
        T.truthy(firstWindow.baseBuildingLowerSplitDivider.broughtToTop,
            "facilities splitter was not raised above the lower panes")
        T.equal(firstWindow.baseBuildingLowerSplitDivider.minimum, 320,
            "facilities splitter did not apply the material minimum width")
        T.equal(firstWindow.baseBuildingLowerSplitDivider.maximum, 772,
            "facilities splitter did not apply the queue minimum width")

        local secondWindow = buildLayoutWindow(0.4)
        panes.Apply(secondWindow, { x = 0, y = 0, width = 1000, height = 800 },
            Layout, {
                gap = 8, width = 1000, cardsY = 0, detailsHeight = 100,
                lowerHeight = 300, cardsHeight = 100,
            })
        T.truthy(secondWindow.baseBuildingMaterialPane.bounds.width
                < firstWindow.baseBuildingMaterialPane.bounds.width,
            "changing the saved ratio did not resize Requirements")
        T.truthy(secondWindow.baseBuildingNativeQueuePane.bounds.width
                > firstWindow.baseBuildingNativeQueuePane.bounds.width,
            "changing the saved ratio did not resize Blueprint Queue")
    end)

    T.test("behavior_script_compiler", function()
        -- End-to-end Behavior Script Compiler + ClauseSplitter + Unified PickupProvider smoke test.
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path

        -- uses shared kernel T

        _G.PNC = {
            Types = {
                IsColonist = function(rec) return rec and rec.tacticalClass == "colonist" end,
            },
        }

        local Registry = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
        Registry.Reset()

        local Compiler = require "PNC/ConvoEngine/BehaviorScriptCompiler"
        local PickupProvider = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider"

        local colonist = { id = "npc_meghan", name = "Meghan patz", alive = true, tacticalClass = "colonist", x = 10, y = 10, z = 0 }
        local stranger = { id = "npc_stranger", name = "Bob", alive = true, tacticalClass = "neutral", x = 10, y = 10, z = 0 }
        local player = { getOnlineID = function() return 1 end, getUsername = function() return "Rick" end }
        local participants = {
            { id = "npc_meghan", name = "Meghan patz", firstName = "Meghan" },
            { id = "npc_rory", name = "Rory patz", firstName = "Rory" },
        }

        -- 1) Strict colonist-only gate
        local deniedPlan, deniedReason = Compiler.CompileFromText("pick up that food", stranger, player, { groupParticipants = participants })
        T.equal(deniedPlan, nil, "non-colonist cannot execute behavior script")
        T.equal(deniedReason, "colonist_control_required", "returns colonist_control_required")

        -- 2) "pick up that food" -> unified PICKUP(filter="food", includeGround=true)
        local p1, e1 = Compiler.CompileFromText("pick up that food", colonist, player, { groupParticipants = participants })
        T.truthy(p1 ~= nil, "pick up that food compiles: " .. tostring(e1))
        T.equal(p1.stepCount, 1, "1 primitive step")
        T.equal(p1.steps[1].kind, "PICKUP", "step 1 is unified PICKUP")
        T.equal(p1.steps[1].filter, "food", "filter normalized to food")

        -- 3) "pick up all food in this kitchen" -> room-scoped unified PICKUP (ground + room containers!)
        local p2 = Compiler.CompileFromText("pick up all food in this kitchen", colonist, player, { groupParticipants = participants })
        T.truthy(p2 ~= nil, "kitchen-scoped pickup compiles")
        T.equal(p2.steps[1].kind, "PICKUP", "step 1 is unified PICKUP")
        T.equal(p2.steps[1].includeContainers, true, "room-scoped PICKUP also checks room containers")
        T.truthy(p2.steps[1].areaScope ~= nil and p2.steps[1].areaScope.room == "kitchen", "captures kitchen room scope")

        -- 4) "loot all items at nearby pantry" -> MOVE_TO(pantry) + unified PICKUP(pantry, all)
        local p3 = Compiler.CompileFromText("loot all items at nearby pantry", colonist, player, { groupParticipants = participants })
        T.truthy(p3 ~= nil, "loot all items at nearby pantry compiles via unified PICKUP")
        T.equal(p3.stepCount, 2, "2 primitive steps")
        T.equal(p3.steps[1].kind, "MOVE_TO", "step 1 MOVE_TO")
        T.equal(p3.steps[1].target.text, "pantry", "step 1 target pantry")
        T.equal(p3.steps[2].kind, "PICKUP", "step 2 is unified PICKUP (LOOT retired)")
        T.equal(p3.steps[2].filter, "all", "step 2 filter all")

        -- 5) Chained script with anaphora ("it" -> "food") + dance emote
        local p4 = Compiler.CompileFromText(
            "Meghan, loot all food from the pantry, put it in the fridge, then dance",
            colonist, player, { groupParticipants = participants }
        )
        T.truthy(p4 ~= nil, "chained 3-clause script compiles")
        T.equal(p4.isChained, true, "marked as chained script")
        T.equal(p4.audienceScope.scope, "INDIVIDUAL", "INDIVIDUAL scope")
        T.equal(p4.audienceScope.targetIDs[1], "npc_meghan", "targets Meghan")
        T.equal(p4.stepCount, 5, "5 primitive steps in exact order")
        T.equal(p4.steps[1].kind, "MOVE_TO", "step 1 MOVE_TO pantry")
        T.equal(p4.steps[2].kind, "PICKUP", "step 2 unified PICKUP pantry")
        T.equal(p4.steps[2].filter, "food", "step 2 filter food")
        T.equal(p4.steps[3].kind, "MOVE_TO", "step 3 MOVE_TO fridge")
        T.equal(p4.steps[4].kind, "STORE", "step 4 STORE fridge")
        T.equal(p4.steps[4].filter, "food", "anaphora 'it' resolved to food")
        T.equal(p4.steps[5].kind, "EMOTE", "step 5 EMOTE")
        T.equal(p4.steps[5].emote, "dance", "step 5 emote is dance")

        -- 6) Execute unified PICKUP in kitchen (grabs food from BOTH floor AND kitchen pantry, skips hammer & hallway!)
        local function makeItem(name, cat, isFood)
            return {
                getDisplayName = function() return name end,
                getName = function() return name end,
                getCategory = function() return cat end,
                getFullType = function() return "Base." .. name end,
                IsFood = function() return isFood == true end,
            }
        end

        local kitchenRoom = { getName = function() return "kitchen" end }
        local hallRoom = { getName = function() return "hallway" end }
        local beans = makeItem("CannedBeans", "Food", true)
        local apple = makeItem("Apple", "Food", true)
        local soup = makeItem("Soup", "Food", true)
        local hammer = makeItem("Hammer", "Tool", false)
        local hallChips = makeItem("Chips", "Food", true)

        local pantryItems = { soup }
        local pantryContainer = {
            getItems = function() return pantryItems end,
            Remove = function(_, it)
                for i = #pantryItems, 1, -1 do if pantryItems[i] == it then table.remove(pantryItems, i) end end
            end,
        }
        local kitchenTileObjs = { { getContainer = function() return pantryContainer end } }
        local kitchenFloorObjs = {
            { getItem = function() return beans end },
            { getItem = function() return hammer end },
            { getItem = function() return apple end },
        }
        local hallFloorObjs = { { getItem = function() return hallChips end } }

        local function makeSquare(room, floorObjs, tileObjs)
            return {
                getRoom = function() return room end,
                getWorldObjects = function() return floorObjs end,
                getObjects = function() return tileObjs or {} end,
                removeWorldObject = function(_, target)
                    for i = #floorObjs, 1, -1 do
                        if floorObjs[i] == target then table.remove(floorObjs, i) end
                    end
                end,
            }
        end
        local kitchenSq = makeSquare(kitchenRoom, kitchenFloorObjs, kitchenTileObjs)
        local hallSq = makeSquare(hallRoom, hallFloorObjs, {})
        local mockCell = {
            getGridSquare = function(_, x, y)
                if x == 10 and y == 10 then return kitchenSq end
                if x == 11 and y == 10 then return hallSq end
                return nil
            end,
        }

        local npcBag = {}
        local npcBody = {
            getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end,
            getInventory = function()
                return {
                    getItems = function() return npcBag end,
                    AddItem = function(_, it) npcBag[#npcBag + 1] = it end,
                    Remove = function(_, it)
                        for i = #npcBag, 1, -1 do if npcBag[i] == it then table.remove(npcBag, i) end end
                    end,
                }
            end,
        }

        local okPick, reasonPick, countPick = PickupProvider.ExecutePickup(
            colonist, npcBody, p2.steps[1], { player = player, cell = mockCell }
        )
        T.equal(okPick, true, "unified kitchen PICKUP succeeded: " .. tostring(reasonPick))
        T.equal(countPick, 3, "picked up 2 floor foods + 1 pantry soup in kitchen")
        T.equal(#npcBag, 3, "NPC bag has 3 food items")
        T.equal(#pantryItems, 0, "kitchen pantry soup taken")
        T.equal(#kitchenFloorObjs, 1, "hammer left on kitchen floor")
        T.equal(#hallFloorObjs, 1, "hallway chips untouched")

        -- Store all 3 foods into fridge
        local fridgeItems = {}
        local fridgeContainer = {
            getItems = function() return fridgeItems end,
            AddItem = function(_, it) fridgeItems[#fridgeItems + 1] = it end,
            Remove = function(_, it)
                for i = #fridgeItems, 1, -1 do if fridgeItems[i] == it then table.remove(fridgeItems, i) end end
            end,
        }
        local okStore, _, countStore = PickupProvider.ExecuteStore(
            colonist, npcBody, p4.steps[4], { player = player, container = fridgeContainer }
        )
        T.equal(okStore, true, "stored food in fridge")
        T.equal(countStore, 3, "stored all 3 food items")
        T.equal(#npcBag, 0, "NPC bag emptied")

        -- Non-colonist blocked at execution layer
        local okDeny, rDeny = PickupProvider.ExecutePickup(stranger, npcBody, p3.steps[2], { player = player, container = fridgeContainer })
        T.equal(okDeny, false, "non-colonist blocked at PickupProvider")
        T.equal(rDeny, "colonist_control_required", "returns colonist_control_required")

        -- 7) Full 12-Primitive ISA multi-step chains
        local ActionsProvider = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanWorldInteractProvider"

        -- Chain A: "close the curtains in this room, turn off the tv, then sit down"
        local pA = Compiler.CompileFromText(
            "close the curtains in this room, turn off the tv, then sit down",
            colonist, player, { groupParticipants = participants }
        )
        T.truthy(pA ~= nil, "Chain A compiles")
        T.equal(pA.steps[1].kind, "INTERACT", "Chain A step 1 INTERACT curtains")
        T.equal(pA.steps[1].op, "close", "Chain A step 1 op=close")
        T.equal(pA.steps[2].kind, "MOVE_TO", "Chain A step 2 MOVE_TO tv")
        T.equal(pA.steps[3].kind, "INTERACT", "Chain A step 3 INTERACT tv")
        T.equal(pA.steps[3].op, "turn_off", "Chain A step 3 op=turn_off")
        T.equal(pA.steps[4].kind, "POSTURE", "Chain A step 4 POSTURE")
        T.equal(pA.steps[4].pose, "sit", "Chain A step 4 pose=sit")

        -- Execute INTERACT on curtain & TV
        local curtainOpen = true
        local mockCurtain = {
            getObjectName = function() return "Curtain" end,
            IsOpen = function() return curtainOpen end,
            ToggleDoor = function() curtainOpen = not curtainOpen end,
        }
        local okCurt = ActionsProvider.ExecuteInteract(colonist, npcBody, pA.steps[1], { player = player, targetObject = mockCurtain })
        T.equal(okCurt, true, "ExecuteInteract closes curtain")
        T.equal(curtainOpen, false, "curtain is now closed")

        local tvOn = true
        local mockTV = {
            getObjectName = function() return "Television" end,
            getDeviceData = function()
                return {
                    getIsTurnedOn = function() return tvOn end,
                    setIsTurnedOn = function(_, v) tvOn = v end,
                }
            end,
        }
        local okTV = ActionsProvider.ExecuteInteract(colonist, npcBody, pA.steps[3], { player = player, targetObject = mockTV })
        T.equal(okTV, true, "ExecuteInteract turns off TV")
        T.equal(tvOn, false, "TV is now off")

        -- Chain B: "grab a bandage from the bathroom, heal Rory, then follow me"
        local pB = Compiler.CompileFromText(
            "grab a bandage from the bathroom, heal Rory, then follow me",
            colonist, player, { groupParticipants = participants }
        )
        T.truthy(pB ~= nil, "Chain B compiles")
        T.equal(pB.steps[1].kind, "MOVE_TO", "Chain B step 1 MOVE_TO bathroom")
        T.equal(pB.steps[2].kind, "PICKUP", "Chain B step 2 PICKUP bandage")
        T.equal(pB.steps[3].kind, "MOVE_TO", "Chain B step 3 MOVE_TO Rory")
        T.equal(pB.steps[4].kind, "USE_ITEM", "Chain B step 4 USE_ITEM medical")
        T.equal(pB.steps[4].filter, "medical", "Chain B step 4 filter=medical")
        T.equal(pB.steps[5].kind, "FOLLOW", "Chain B step 5 FOLLOW")

        -- Chain C: "equip your rifle, guard the door, and hold fire"
        local pC = Compiler.CompileFromText(
            "equip your rifle, guard the door, and hold fire",
            colonist, player, { groupParticipants = participants }
        )
        T.truthy(pC ~= nil, "Chain C compiles")
        T.equal(pC.steps[1].kind, "EQUIP", "Chain C step 1 EQUIP rifle")
        T.equal(pC.steps[1].filter, "rifle", "Chain C step 1 filter=rifle")
        T.equal(pC.steps[2].kind, "MOVE_TO", "Chain C step 2 MOVE_TO door")
        T.equal(pC.steps[3].kind, "GUARD", "Chain C step 3 GUARD door")
        T.equal(pC.steps[4].kind, "ENGAGE", "Chain C step 4 ENGAGE")
        T.equal(pC.steps[4].mode, "hold_fire", "Chain C step 4 mode=hold_fire")

        -- Execute EQUIP + ENGAGE + POSTURE + EMOTE
        local equippedItem = nil
        local rifle = makeItem("AssaultRifle", "Weapon", false)
        npcBag[#npcBag + 1] = rifle
        npcBody.setPrimaryHandItem = function(_, it) equippedItem = it end
        local okEq = ActionsProvider.ExecuteEquip(colonist, npcBody, pC.steps[1], { player = player })
        T.equal(okEq, true, "ExecuteEquip equips rifle")
        T.equal(equippedItem, rifle, "primary hand item set to rifle")

        local okHF = ActionsProvider.ExecuteEngage(colonist, npcBody, pC.steps[4], { player = player })
        T.equal(okHF, true, "ExecuteEngage hold_fire succeeds")
        T.equal(colonist.runtime.holdFire, true, "holdFire runtime flag set")

        local okDance = ActionsProvider.ExecuteEmote(colonist, npcBody, p4.steps[5], { player = player })
        T.equal(okDance, true, "ExecuteEmote dance succeeds")
        T.equal(colonist.runtime.scriptEmote.name, "dance", "scriptEmote recorded as dance")

        -- 8) Player-room context + Spoken Plan Affirmation + Stop Words + Follow Override + Restart Safety
        local spokenLog = {}
        _G.PNC.Core = { Now = function() return 10000 end }
        _G.PNC.ConvoEngine = {
            SpeechTransport = {
                ResolveLine = function(rec, opts)
                    local summary = opts.tokens and opts.tokens["slot.plan.summary"] or ""
                    return tostring(opts.role) .. ":" .. tostring(summary), {
                        poolID = opts.poolID,
                        realizationID = "test." .. tostring(opts.role),
                        presentationClass = "BARK",
                    }
                end,
                Deliver = function(rec, now, payload)
                    spokenLog[#spokenLog + 1] = payload
                    return 1
                end,
            },
        }

        local playerInKitchen = {
            getOnlineID = function() return 1 end,
            getUsername = function() return "Rick" end,
            getCurrentSquare = function()
                return {
                    getRoom = function() return kitchenRoom end,
                    getX = function() return 10 end,
                    getY = function() return 10 end,
                    getZ = function() return 0 end,
                }
            end,
        }

        local Runner = require "PNC/ConvoEngine/ActionPlanProviders/PNC_BehaviorScriptRunner"

        -- 8a) "lets scavenge this room" resolves player's room (kitchen) + pure primitive coords + natural summary
        local pRoom, eRoom = Compiler.CompileFromText("lets scavenge this room", colonist, playerInKitchen, { groupParticipants = participants })
        T.truthy(pRoom ~= nil, "lets scavenge this room compiles: " .. tostring(eRoom))
        T.equal(pRoom.steps[1].kind, "PICKUP", "scavenge this room compiles to PICKUP")
        T.equal(pRoom.steps[1].areaScope.room, "kitchen", "player current room (kitchen) injected into areaScope")
        T.equal(pRoom.steps[1].areaScope.roomX, 10, "roomX stored as primitive")
        T.equal(pRoom.steps[1].areaScope.roomY, 10, "roomY stored as primitive")
        T.equal(pRoom.steps[1].areaScope.roomZ, 0, "roomZ stored as primitive")
        T.equal(pRoom.summary, "search the kitchen for supplies", "grounded plan summary describes the player's room")

        -- 8b) Runner.Start suspends follow, stores ephemeral script, and speaks ack_script_plan with summary
        colonist.runtime = colonist.runtime or {}
        colonist.runtime.followOrderActive = true
        spokenLog = {}
        local started, startReason = Runner.Start(colonist, npcBody, pRoom, playerInKitchen, 10000)
        T.equal(started, true, "Runner.Start succeeds: " .. tostring(startReason))
        T.equal(colonist.runtime.followOrderActive, false, "follow temporarily suspended while executing script")
        T.truthy(Runner.IsActive(colonist, 10000), "behaviorScript is active on colonist.runtime")
        T.equal(#spokenLog, 1, "colonist speaks plan verification line")
        T.equal(spokenLog[1].context.beatRole, "ack_script_plan", "uses ack_script_plan beat role")
        T.equal(spokenLog[1].text, "ack_script_plan:search the kitchen for supplies", "summary passed into ConvoDSL token")

        -- 8c) Stop word ("okay that's enough") cancels active script cleanly and speaks ack_script_cancelled
        local pCancel = Compiler.CompileFromText("okay that's enough", colonist, playerInKitchen, { groupParticipants = participants })
        T.truthy(pCancel ~= nil and pCancel.isCancel == true, "stop phrase compiles to cancel plan")
        spokenLog = {}
        local okCancel, cancelReason = Runner.Start(colonist, npcBody, pCancel, playerInKitchen, 11000)
        T.equal(okCancel, true, "stop phrase cancels active script")
        T.equal(cancelReason, "script_cancelled", "script_cancelled reason returned")
        T.equal(Runner.IsActive(colonist, 11000), false, "behaviorScript cleared after stop phrase")
        T.equal(#spokenLog, 1, "colonist speaks cancellation acknowledgment")
        T.equal(spokenLog[1].context.beatRole, "ack_script_cancelled", "uses ack_script_cancelled beat role")

        -- 8d) "follow me" while script is active cancels script and restores followOrderActive = true
        Runner.Start(colonist, npcBody, pRoom, playerInKitchen, 12000)
        T.equal(Runner.IsActive(colonist, 12000), true, "script restarted before follow override")
        T.equal(colonist.runtime.followOrderActive, false, "follow suspended again")
        local pFollow = Compiler.CompileFromText("follow me", colonist, playerInKitchen, { groupParticipants = participants })
        spokenLog = {}
        local okFol, folReason = Runner.Start(colonist, npcBody, pFollow, playerInKitchen, 13000)
        T.equal(okFol, true, "follow override succeeds")
        T.equal(folReason, "follow_resumed", "returns follow_resumed reason")
        T.equal(Runner.IsActive(colonist, 13000), false, "active script cleared by follow override")
        T.equal(colonist.runtime.followOrderActive, true, "followOrderActive restored to true")
        T.equal(spokenLog[1].context.beatRole, "ack_follow", "speaks ack_follow on follow override")

        -- 8e) Restart safety: stale sessionEpoch cleared immediately on Reconcile
        Runner.Start(colonist, npcBody, pRoom, playerInKitchen, 14000)
        colonist.runtime.behaviorScript.sessionEpoch = "previous_boot_epoch"
        local recRestart, whyRestart = Runner.Reconcile(colonist, npcBody, 14500)
        T.equal(recRestart, false, "Reconcile clears stale post-restart script")
        T.equal(whyRestart, "restart_reconcile", "reason is restart_reconcile")
        T.equal(Runner.IsActive(colonist, 14500), false, "behaviorScript nil after restart reconcile")

        -- 8f) Combat interruption safety: runtime.target clears script cleanly on Reconcile
        Runner.Start(colonist, npcBody, pRoom, playerInKitchen, 15000)
        colonist.runtime.target = { id = "zombie_1" }
        local recCombat, whyCombat = Runner.Reconcile(colonist, npcBody, 15500)
        T.equal(recCombat, false, "Reconcile yields immediately to combat")
        T.equal(whyCombat, "interrupted", "reason is interrupted")
        T.equal(Runner.IsActive(colonist, 15500), false, "behaviorScript nil after combat interrupt")
        colonist.runtime.target = nil

        -- 9) Open-ended "wait here" grounded to player-relative nearby seat (reusing shared NearbyResourceLocator)
        local ellise = { id = "npc_ellise", name = "Ellise patz", alive = true, tacticalClass = "colonist", x = 10, y = 10, z = 0 }
        local groupWithEllise = {
            { id = "npc_meghan", name = "Meghan patz", firstName = "Meghan" },
            { id = "npc_ellise", name = "Ellise patz", firstName = "Ellise" },
        }
        local mockSeatResult = nil
        _G.PNC.ConvoEngine.WorldTargetResolver = {
            FindNearbySeat = function() return mockSeatResult end,
        }

        -- 9a) "Ellise wait here" near a wooden chair -> MOVE_TO(chair) + POSTURE(sit) + WAIT + grounded speech
        mockSeatResult = { kind = "seat", seatType = "wooden chair", label = "wooden chair", x = 11, y = 10, z = 0, resourceKey = "seat:11:10:0" }
        local pWaitChair, eWaitChair = Compiler.CompileFromText("Ellise wait here", ellise, playerInKitchen, { groupParticipants = groupWithEllise })
        T.truthy(pWaitChair ~= nil, "Ellise wait here compiles: " .. tostring(eWaitChair))
        T.equal(pWaitChair.audienceScope.scope, "INDIVIDUAL", "targets individual colonist Ellise")
        T.equal(pWaitChair.audienceScope.targetIDs[1], "npc_ellise", "targets npc_ellise")
        T.equal(pWaitChair.stepCount, 3, "expands open-ended wait near chair into 3 steps")
        T.equal(pWaitChair.steps[1].kind, "MOVE_TO", "step 1 MOVE_TO chair")
        T.equal(pWaitChair.steps[1].target.text, "wooden chair", "step 1 target is wooden chair")
        T.equal(pWaitChair.steps[2].kind, "POSTURE", "step 2 POSTURE sit")
        T.equal(pWaitChair.steps[2].pose, "sit", "step 2 pose is sit")
        T.equal(pWaitChair.steps[3].kind, "WAIT", "step 3 WAIT anchored at chair")
        T.equal(pWaitChair.summary, "just sit on the wooden chair and wait here", "spoken verification mentions the wooden chair")

        spokenLog = {}
        local okWaitStart = Runner.Start(ellise, npcBody, pWaitChair, playerInKitchen, 16000)
        T.equal(okWaitStart, true, "Runner.Start succeeds for seat-aware wait")
        T.equal(spokenLog[1].text, "ack_script_plan:just sit on the wooden chair and wait here", "Ellise speaks seat-aware plan verification")

        -- 9b) "Ellise, wait here" near an armchair -> uses "in the armchair"
        mockSeatResult = { kind = "seat", seatType = "armchair", label = "armchair", x = 12, y = 10, z = 0, resourceKey = "seat:12:10:0" }
        local pWaitArmchair = Compiler.CompileFromText("Ellise, wait here", ellise, playerInKitchen, { groupParticipants = groupWithEllise })
        T.truthy(pWaitArmchair ~= nil, "Ellise, wait here near armchair compiles")
        T.equal(pWaitArmchair.summary, "just sit in the armchair and wait here", "armchair uses natural 'in the armchair' phrasing")

        -- 9c) "Ellise wait here" with NO nearby seat -> anchors WAIT to player's relative spot
        mockSeatResult = nil
        local pWaitSpot = Compiler.CompileFromText("Ellise wait here", ellise, playerInKitchen, { groupParticipants = groupWithEllise })
        T.truthy(pWaitSpot ~= nil, "Ellise wait here without seat compiles")
        T.equal(pWaitSpot.stepCount, 1, "stays single WAIT step when no seat nearby")
        T.equal(pWaitSpot.steps[1].kind, "WAIT", "step 1 is WAIT")
        T.equal(pWaitSpot.steps[1].anchor.x, 10, "anchored to player X")
        T.equal(pWaitSpot.steps[1].anchor.y, 10, "anchored to player Y")
        T.equal(pWaitSpot.summary, "wait right here", "fallback summary says wait right here")

        -- 10) "lets loot this place" + Smart non-invasive conversation hold yield
        local stoppedScenes = {}
        _G.PNC.AnimationScenes = {
            Stop = function(rec, _, reason)
                stoppedScenes[#stoppedScenes + 1] = reason
                if rec and rec.runtime then rec.runtime.animationScene = nil end
            end,
        }
        local ConvScene = require "PNC/Conversation/PNC_ConversationScene/PNC_ConversationScene_Lease_Core"
        _G.PNC.ConversationScene.ID = "social.conversation"

        local pLootPlace, eLootPlace = Compiler.CompileFromText("lets loot this place", colonist, playerInKitchen, { groupParticipants = participants })
        T.truthy(pLootPlace ~= nil, "lets loot this place compiles: " .. tostring(eLootPlace))
        T.equal(pLootPlace.steps[1].kind, "PICKUP", "lets loot this place compiles to PICKUP")
        T.equal(pLootPlace.steps[1].areaScope.kind, "building", "this place grounds to whole building when indoors")
        T.equal(pLootPlace.steps[1].includeContainers, true, "includes room containers")
        T.equal(pLootPlace.summary, "search this place for supplies", "grounded plan summary for lets loot this place")

        colonist.orderSpec = { kind = "follow" }
        colonist.runtime.animationScene = { id = "social.conversation", blocking = true }
        colonist.runtime.conversationLease = { token = "tok_live", expiresAt = 99999 }
        stoppedScenes = {}
        local okLootStart = Runner.Start(colonist, npcBody, pLootPlace, playerInKitchen, 17000)
        T.equal(okLootStart, true, "Runner.Start succeeds for lets loot this place")
        T.equal(colonist.orderSpec.kind, "behavior_script", "switched into dedicated behavior_script orderSpec (out of follow)")
        T.equal(colonist.runtime.animationScene, nil, "blocking social.conversation scene yielded immediately")
        T.truthy(colonist.runtime.conversationLease ~= nil and colonist.runtime.conversationLease.token == "tok_live", "conversationLease preserved so player can still send stop/follow")
        T.equal(#stoppedScenes, 1, "AnimationScenes.Stop called once to yield conversation hold")

        -- Update mock SpeechTransport ResolveLine to expose slot.item.name as well
        _G.PNC.ConvoEngine.SpeechTransport.ResolveLine = function(rec, opts)
            local tok = (opts.tokens and (opts.tokens["slot.plan.summary"] or opts.tokens["slot.item"])) or ""
            return tostring(opts.role) .. ":" .. tostring(tok), {
                poolID = opts.poolID,
                realizationID = "test." .. tostring(opts.role),
                presentationClass = "BARK",
            }
        end

        -- Put a fresh CannedSoup in kitchen pantry and verify "lets loot here" walks/grabs & emits loot_grab_item beat
        local freshSoup = makeItem("CannedSoup", "Food", true)
        pantryItems[#pantryItems + 1] = freshSoup
        local pLootHere = Compiler.CompileFromText("lets loot here", colonist, playerInKitchen, { groupParticipants = participants })
        T.truthy(pLootHere ~= nil, "lets loot here compiles")
        T.equal(pLootHere.steps[1].areaScope.kind, "building", "lets loot here resolves to whole building when indoors")
        T.equal(pLootHere.steps[1].includeContainers, true, "lets loot here includes containers")

        spokenLog = {}
        Runner.Start(colonist, npcBody, pLootHere, playerInKitchen, 17000)
        colonist.runtime.behaviorScript.cell = mockCell
        local tick1 = Runner.Tick(colonist, npcBody, 17100)
        T.equal(tick1, true, "Tick 1 grabs loot and stays active to check for more spots")
        T.equal(#pantryItems, 0, "pantry CannedSoup was actually looted on Tick 1")
        local sawLootBeat = false
        for idx = 1, #spokenLog do
            if spokenLog[idx].eventType == "behavior_script_loot_grab"
                and spokenLog[idx].familyCooldownMs == 4500
            then
                sawLootBeat = true
            end
        end
        T.equal(sawLootBeat, true, "emitted throttled behavior_script_loot_grab beat naming grabbed item")

        -- Next tick sees no more matching spots and completes cleanly
        local tick2 = Runner.Tick(colonist, npcBody, 18000)
        T.equal(tick2, false, "Tick 2 completes cleanly when room is cleared")
        T.equal(Runner.IsActive(colonist, 18000), false, "behaviorScript cleared after completion")

        -- 11) Direct-object container looting ("loot the fridge") -> MOVE_TO(fridge) + PICKUP(target=fridge, filter=all)
        local pFridge, eFridge = Compiler.CompileFromText("loot the fridge", colonist, playerInKitchen, { groupParticipants = participants })
        T.truthy(pFridge ~= nil, "loot the fridge compiles: " .. tostring(eFridge))
        T.equal(pFridge.stepCount, 2, "loot the fridge compiles to MOVE_TO + PICKUP")
        T.equal(pFridge.steps[1].kind, "MOVE_TO", "step 1 MOVE_TO fridge")
        T.equal(pFridge.steps[1].target.text, "fridge", "step 1 target is fridge")
        T.equal(pFridge.steps[2].kind, "PICKUP", "step 2 PICKUP from fridge")
        T.equal(pFridge.steps[2].target.text, "fridge", "step 2 target is fridge")
        T.equal(pFridge.steps[2].filter, "all", "step 2 filter is all supplies (not an item named fridge)")
        T.equal(pFridge.summary, "grab supplies from the fridge", "grounded summary says grab supplies from the fridge")

        -- 12) Semantic loot-summary formatting (counting, 'and', and category compression for >6 items)
        local GrammarJoin = require "PNC/ConvoEngine/GrammarJoin"
        T.equal(
            GrammarJoin.FormatLootSummary({
                { name = "Bandage", category = "medical" },
                { name = "Bandage", category = "medical" },
                { name = "Canned Beans", category = "food" },
                { name = "Hammer", category = "tool" },
            }),
            "2 Bandage, Canned Beans, and Hammer",
            "small haul formats with counts and Oxford 'and'"
        )
        T.equal(
            GrammarJoin.FormatLootSummary({
                { name = "Apple", category = "food" },
                { name = "Bandage", category = "medical" },
                { name = "Beans", category = "food" },
                { name = "Hammer", category = "tool" },
                { name = "Soap", category = "junk" },
            }),
            "Apple, Bandage, Beans, and 2 more items",
            "medium haul caps named items and appends 'and N more items'"
        )
        local bigHaul = {}
        for idx = 1, 5 do bigHaul[#bigHaul + 1] = { name = "Food" .. idx, category = "food" } end
        for idx = 1, 3 do bigHaul[#bigHaul + 1] = { name = "Med" .. idx, category = "medical" } end
        for idx = 1, 2 do bigHaul[#bigHaul + 1] = { name = "Tool" .. idx, category = "tool" } end
        T.equal(
            GrammarJoin.FormatLootSummary(bigHaul),
            "5 food items, 3 medical supplies, and 2 tools",
            "large haul (>6 items, >3 distinct) compresses by category with natural 'and'"
        )

        -- 13) Scavenge loot animation plays BEFORE item transfer, then ack_script_done_loot reports items
        local animRequests = {}
        _G.PNC.AnimationScenes.Request = function(rec, body, sceneId)
            animRequests[#animRequests + 1] = sceneId
            return true
        end
        _G.PNC.ConvoEngine.SpeechTransport.ResolveLine = function(rec, opts)
            local tok = (opts.tokens and (opts.tokens["slot.loot.summary"] or opts.tokens["slot.plan.summary"] or opts.tokens["slot.item"])) or ""
            return tostring(opts.role) .. ":" .. tostring(tok), {
                poolID = opts.poolID,
                realizationID = "test." .. tostring(opts.role),
                presentationClass = "BARK",
            }
        end

        local animBeans = makeItem("CannedBeans", "Food", true)
        pantryItems[#pantryItems + 1] = animBeans
        spokenLog = {}
        animRequests = {}
        Runner.Start(colonist, npcBody, pLootHere, playerInKitchen, 20000)
        colonist.runtime.behaviorScript.cell = mockCell

        -- Tick 1 plays scavenge.loot_high animation first (does NOT magically grab yet)
        local aTick1 = Runner.Tick(colonist, npcBody, 20100)
        T.equal(aTick1, true, "Tick 1 waits for loot animation")
        T.equal(colonist.activeBehavior, "BehaviorScript:PICKUP_GRAB:CannedBeans", "nametag phase carries item name for Looting CannedBeans")
        T.equal(#animRequests, 1, "requested 1 scavenge animation")
        T.equal(animRequests[1], "scavenge.loot_high", "container uses scavenge.loot_high animation")
        T.equal(#pantryItems, 1, "item not magically transferred before animation completes")

        -- Tick 2 transfers the item after 650ms animation
        local aTick2 = Runner.Tick(colonist, npcBody, 20800)
        T.equal(aTick2, true, "Tick 2 transfers item after animation")
        T.equal(#pantryItems, 0, "item transferred after animation finished")

        -- Tick 3 completes and emits ack_script_done_loot with formatted summary
        local aTick3 = Runner.Tick(colonist, npcBody, 21700)
        T.equal(aTick3, false, "Tick 3 completes cleanly")
        local sawDoneLoot = false
        for idx = 1, #spokenLog do
            if spokenLog[idx].text == "ack_script_done_loot:CannedBeans" then
                sawDoneLoot = true
            end
        end
        T.equal(sawDoneLoot, true, "emitted ack_script_done_loot reporting collected items")
        T.equal(colonist.orderSpec.kind, "follow", "restored previous orderSpec cleanly on completion")

        -- 14) Restart safety for orphaned persisted orderSpec.kind == "behavior_script"
        colonist.orderSpec = { kind = "behavior_script", planId = "orphaned" }
        colonist.runtime.behaviorScript = nil
        Runner.Reconcile(colonist, npcBody, 22000)
        T.equal(colonist.orderSpec, nil, "orphaned behavior_script orderSpec cleared on restart reconcile")

        -- 15) Multi-NPC agnostic tile claiming (2 colonists pick distinct loot spots without colliding)
        PickupProvider.ReleaseClaimsFor("npc_meghan")
        PickupProvider.ReleaseClaimsFor("npc_rory")
        PickupProvider.ClaimTile(10, 10, 0, "npc_meghan", 23000)
        T.equal(PickupProvider.IsTileClaimedByOther(10, 10, 0, "npc_rory", 23100), true, "Rory sees tile claimed by Meghan")
        T.equal(PickupProvider.IsTileClaimedByOther(10, 10, 0, "npc_meghan", 23100), false, "Meghan can still use her own claimed tile")
        PickupProvider.ReleaseClaimsFor("npc_meghan")
        T.equal(PickupProvider.IsTileClaimedByOther(10, 10, 0, "npc_rory", 23100), false, "tile claim released cleanly")

        -- 16) MarketSense catalog matching + O(1) memoization + rich category summaries
        local MSAdapter = require "PNC/ConvoEngine/PNC_SemanticMarketSenseAdapter"
        MSAdapter.ResetProfileCache()
        local msCallCount = 0
        local mockMSCatalog = {
            ["Base.TinnedBeans"] = { primary = "Food", tags = { "CannedFood", "Food" }, priceHeuristic = { role = "sealed_food" } },
            ["Base.WalkieTalkie2"] = { primary = "Electronics", tags = { "Electronics", "Radio" } },
            ["Base.CarBattery1"] = { primary = "Mechanics", tags = { "Mechanics", "Automotive" } },
            ["Base.TentKit"] = { primary = "Camping", tags = { "Camping", "Survival" } },
        }
        _G.MarketSense = {
            GetPriceDetails = function(fullType)
                msCallCount = msCallCount + 1
                return mockMSCatalog[fullType]
            end,
        }

        local radioItem = makeItem("Walkie Talkie", "Item", false)
        radioItem.getFullType = function() return "Base.WalkieTalkie2" end
        local carBat = makeItem("Car Battery", "Item", false)
        carBat.getFullType = function() return "Base.CarBattery1" end
        local cannedItem = makeItem("Tinned Beans", "Food", true)
        cannedItem.getFullType = function() return "Base.TinnedBeans" end

        T.equal(PickupProvider.ItemMatchesFilter(radioItem, "electronics"), true, "MarketSense matches WalkieTalkie as electronics")
        T.equal(PickupProvider.ItemMatchesFilter(carBat, "auto"), true, "MarketSense alias matches CarBattery as auto/mechanics")
        T.equal(PickupProvider.ItemMatchesFilter(cannedItem, "canned"), true, "MarketSense matches TinnedBeans as canned")
        T.equal(MSAdapter.GetSummaryCategory(cannedItem), "canned_food", "summary category is canned_food")
        T.equal(MSAdapter.GetSummaryCategory(carBat), "mechanics", "summary category is mechanics")
        T.equal(MSAdapter.GetSummaryCategory(radioItem), "electronics", "summary category is electronics")
        -- Repeated queries hit O(1) cache without re-calling MarketSense.GetPriceDetails
        local callsAfterFirstPass = msCallCount
        T.equal(callsAfterFirstPass, 3, "only 3 MarketSense.GetPriceDetails calls for 3 distinct fullTypes")
        for _ = 1, 20 do
            MSAdapter.MatchesCategory(radioItem, "electronics")
            MSAdapter.GetSummaryCategory(cannedItem)
        end
        T.equal(msCallCount, 3, "20 repeated lookups caused 0 additional MarketSense calls (O(1) cache)")

        local richHaul = {}
        for idx = 1, 4 do richHaul[#richHaul + 1] = { name = "Can" .. idx, category = "canned_food" } end
        for idx = 1, 3 do richHaul[#richHaul + 1] = { name = "Part" .. idx, category = "mechanics" } end
        for idx = 1, 2 do richHaul[#richHaul + 1] = { name = "Elec" .. idx, category = "electronics" } end
        T.equal(
            GrammarJoin.FormatLootSummary(richHaul),
            "4 canned foods, 3 auto parts, and 2 electronics",
            "rich MarketSense categories format naturally in compressed loot summary"
        )
        _G.MarketSense = nil

        -- 17) Persistence contract: PickupProvider calls AddItems, MaterializeItem, and Registry.MarkDirty(record, "inventory")
        local persistedSpecs, materializedIds, dirtyCalls = {}, {}, {}
        _G.PNC.Inventory = {
            CanAccept = function() return true end,
            AddItems = function(rec, specs)
                persistedSpecs[#persistedSpecs + 1] = specs[1]
                return true, "added", { "inv_item_" .. tostring(#persistedSpecs) }
            end,
            MaterializeItem = function(rec, body, id)
                materializedIds[#materializedIds + 1] = id
            end,
        }
        _G.PNC.Registry = {
            MarkDirty = function(rec, field)
                dirtyCalls[#dirtyCalls + 1] = tostring(rec.id) .. ":" .. tostring(field)
            end,
        }
        local persistItem = makeItem("Hammer", "Tool", false)
        pantryItems[#pantryItems + 1] = persistItem
        local okPersist, _, cntPersist = PickupProvider.ExecutePickup(
            colonist, npcBody, { kind = "PICKUP", filter = "all", includeContainers = true }, { player = player, container = pantryContainer }
        )
        T.equal(okPersist, true, "persisted pickup succeeds")
        T.equal(cntPersist, 1, "picked up 1 item via PNC.Inventory")
        T.equal(#persistedSpecs, 1, "PNC.Inventory.AddItems called")
        T.equal(persistedSpecs[1].type, "Base.Hammer", "persisted fullType is Base.Hammer")
        T.equal(#materializedIds, 1, "PNC.Inventory.MaterializeItem called for live body sync")
        T.equal(dirtyCalls[1], "npc_meghan:inventory", "PNC.Registry.MarkDirty(record, 'inventory') called so items survive restart")
        _G.PNC.Inventory = nil
        _G.PNC.Registry = nil

        print("pnc_behavior_script_compiler_smoke: OK")
    end)

    T.test("body_lifecycle", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        local CORE_SHARED_ROOT =
            T.path("PsychopatzCore", "shared", "")
        local CORE_COMMON_ROOT =
            T.path("PsychopatzCore", "common", "")

        T.addPackagePaths()

        local function makeList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local now = 1000
        local record = {
            id = "npc_lifecycle",
            name = "Lifecycle Test",
            alive = true,
            presenceState = "live",
            presenceRevision = 0,
            runtime = {},
        }
        local records = { [record.id] = record }
        local safetyRepairs = 0

        PNC = {
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix) return prefix .. "_1" end,
                IsAuthority = function() return true end,
                DeepCopy = function(value) return value end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                BODY_TAG_VERSION = 1,
                BODY_AUDIT_INTERVAL_MS = 250,
                CORPSE_AUDIT_INTERVAL_MS = 1000,
                CORPSE_AUDIT_BATCH_SIZE = 12,
                CORPSE_REANIMATE_RETRY_MAX = 3,
            },
            LiveBodyControl = {
                EnforceManagedSafety = function()
                    safetyRepairs = safetyRepairs + 1
                    return true
                end,
            },
        }

        local bodies = {}
        local function makeBody(outfitID, onlineID)
            local modData = {}
            local body = {
                removedFromWorld = false,
                removedFromSquare = false,
                getModData = function() return modData end,
                getPersistentOutfitID = function() return outfitID end,
                getOnlineID = function() return onlineID end,
                getActionStateName = function() return "idle" end,
                removeFromWorld = function(self) self.removedFromWorld = true end,
                removeFromSquare = function(self) self.removedFromSquare = true end,
            }
            bodies[#bodies + 1] = body
            return body
        end

        PNC.Registry = {
            LiveByID = {},
            EnsureLoaded = function() end,
            Get = function(id) return records[tostring(id)] end,
            GetLiveZombie = function(id) return PNC.Registry.LiveByID[tostring(id)] end,
            ForEach = function(callback)
                local _, candidate
                for _, candidate in pairs(records) do callback(candidate) end
            end,
        }

        getCell = function()
            return {
                getZombieList = function() return makeList(bodies) end,
                getGridSquare = function() return nil end,
            }
        end

        T.load(ROOT .. "Presence/PNC_BodyLifecycle.lua")
        T.equal(PNC.BodyLifecycle.MatchesRecordBody, PNC.BodyLifecycle.Internal.matchesRecordBody,
            "public body identity proof must preserve the exact lease predicate")
        T.equal(PNC.BodyLifecycle.Corpses.ForEach, PNC.BodyLifecycle.Internal.forEachCorpse,
            "public corpse ForEach must preserve owner function identity")
        T.equal(PNC.BodyLifecycle.Corpses.Move, PNC.BodyLifecycle.Internal.moveCorpse,
            "public corpse Move must preserve owner function identity")
        T.equal(PNC.BodyLifecycle.Corpses.Follow, PNC.BodyLifecycle.Internal.followCorpse,
            "public corpse Follow must preserve owner function identity")
        T.equal(PNC.BodyLifecycle.Corpses.Remove, PNC.BodyLifecycle.Internal.removeCorpse,
            "public corpse Remove must preserve owner function identity")
        T.equal(PNC.BodyLifecycle.Corpses.Stamp, PNC.BodyLifecycle.Internal.stampCorpse,
            "public corpse Stamp must preserve owner function identity")
        T.equal(PNC.BodyLifecycle.Corpses.Transmit, PNC.BodyLifecycle.Internal.transmitCorpseState,
            "public corpse Transmit must preserve owner function identity")


        local first = makeBody(101, 11)
        T.equal(PNC.BodyLifecycle.StampLiveBody(record, first), "body_1", "generated body lease")
        T.equal(first:getModData().PNC_UUID, record.id, "stamped NPC id")
        T.equal(first:getModData().PNC_BodyKind, "live", "stamped body kind")
        PNC.Registry.LiveByID[record.id] = first

        local second = makeBody(202, 22)
        record.runtime.bodyLease = "body_1"
        second:getModData().PNC_NPC = true
        second:getModData().PNC_UUID = record.id
        second:getModData().PNC_BodyKind = "live"
        second:getModData().PNC_BodyLease = "body_1"
        second:getModData().PNC_TagVersion = 1

        local audit = PNC.BodyLifecycle.AuditLoadedBodies(now, true)
        T.equal(audit.scanned, 2, "audited body count")
        T.equal(audit.duplicates, 1, "duplicate body count")
        T.equal(audit.removed, 1, "removed duplicate count")
        T.equal(audit.rebound, 1, "rebound body count")
        T.equal(safetyRepairs, 2, "audit neutralizes bodies before lease decision")
        T.equal(PNC.Registry.LiveByID[record.id], second, "accepted live body")
        T.equal(first.removedFromWorld, true, "duplicate removed from world")

        local diagnostics = PNC.BodyLifecycle.BuildDiagnostics(record)
        T.equal(diagnostics.bodyState, "bound", "diagnostic body state")
        T.equal(diagnostics.liveBodyOnlineID, 22, "diagnostic online ID")
        T.equal(diagnostics.bodyActionState, "idle", "diagnostic action state")
        T.equal(diagnostics.debugRecording, false, "diagnostic recording defaults off")
        record.runtime.debug = true
        diagnostics = PNC.BodyLifecycle.BuildDiagnostics(record)
        T.equal(diagnostics.debugRecording, true, "diagnostic recording state")

        PNC.BodyLifecycle.RemoveLiveBody(record, second, "test_abstract")
        T.equal(record.presenceState, "abstract", "detached presence state")
        T.equal(record.runtime.bodyLease, nil, "cleared body lease")
        T.equal(PNC.Registry.LiveByID[record.id], nil, "cleared live registry")
        T.equal(second.removedFromWorld, true, "live body removed from world")
    end)

    T.test("client_body_cleanup", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local now = 100
        local scans = 0
        local removed = 0
        local md = {}
        local body = { getModData = function() return md end,
            getOnlineID = function() return 50 end,
            removeFromWorld = function() removed = removed + 1 end }
        PNC = {
            Core = { Now = function() return now end, IsClientOnly = function() return true end },
            Const = { PRESENCE_LIVE = "live" },
            Network = { ClientState = { snapshots = {} } },
            Client = { Internal = {} },
            ClientPresenceSync = { Internal = { CanRequestRemoteSync = function() return true end },
                BodyByID = {}, BodyByLease = {}, BodyByOnlineID = {}, BodyByInstanceID = {},
                NativePathStateByBody = {} },
        }
        getCell = function() scans = scans + 1; error("MP reconciliation must not census zombies") end
        local R = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Runtime"
        T.load("ProjectHoomans", "client", "PNC/Networking/PNC_ClientRosterCommands_Snapshots.lua")
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientPresenceBodies.lua")
        local s = { id = "npc_a", alive = true, presenceState = "live", liveBodyLease = "l1",
            liveBodyOnlineID = 50, replicaSequence = 1,
            bodyBinding = {protocol=1, session="s", revision=1, npcId="npc_a",
                operation="bind", incarnation="l1", onlineId=50} }
        R.Observe(body)
        T.equal(md.PNC_UUID, nil, "vanilla replica cannot invent PNC identity")
        PNC.Client.Internal.StoreSnapshot(s)
        T.equal(md.PNC_UUID, "npc_a", "accepted binding stamps post-bind cache")
        T.equal(PNC.ClientPresenceSync.ResolveBodyForNPC("npc_a"), body,
            "consumer resolves exclusively through canonical binding")
        T.equal(PNC.ClientPresenceSync.ResolveBodyForNPC("different", s), nil)
        local stale = {id="npc_a", presenceState="live", liveBodyLease="stale",
            liveBodyOnlineID=50, replicaSequence=0}
        PNC.Client.Internal.StoreSnapshot(stale)
        T.equal(PNC.ClientPresenceSync.ResolveBodyForNPC("npc_a"), body,
            "stale snapshot cannot replace binding")
        local spoof = {id="npc_a", presenceState="live", liveBodyLease="l1",
            liveBodyOnlineID=50}
        T.equal(R.Resolve(spoof), nil, "UUID/online ID/lease hints alone cannot admit presentation")
        PNC.ClientPresenceSync.Internal.RefreshBodyMap(now)
        T.equal(scans, 0, "MP refresh performs no zombie census")
        T.equal(PNC.ClientPresenceSync.RemoveBodyInstance({id="npc_a",bodyOnlineID=50}), 0)
        T.equal(PNC.ClientPresenceSync.RemoveBodyInstance({id="ordinary",bodyOnlineID=50}), 0)
        T.equal(removed, 0, "legacy removal hints cannot delete ordinary/recycled zombies")
        T.equal(PNC.ClientPresenceSync.Internal.PruneSnapshotDuplicates(s, body), 0)
        local state = { snapshot = s }
        PNC.ClientPresenceSync.NativePathStateByBody[body] = state
        R.Reset()
        T.equal(md.PNC_UUID, nil, "connection reset clears only owned cache")
        T.equal(PNC.ClientPresenceSync.BodyByID.npc_a, nil)
        T.truthy(state.releasePending, "unbind retires stale movement control")
        T.equal(R.Resolve(s), nil, "reset requires new authoritative binding")
        -- Reconstruct from fresh server proof; exact tuple removal retires only it.
        now = 200
        R.Observe(body)
        s.bodyBinding.revision = 5
        T.truthy(R.AcceptSnapshot(s))
        local wrong = {id="npc_a",bodyBinding={protocol=1,session="s",revision=6,
            npcId="npc_a",operation="remove",incarnation="old_lease",onlineId=50}}
        T.equal(PNC.ClientPresenceSync.RemoveBodyInstance(wrong), 0)
        T.equal(removed, 0, "old incarnation cannot remove current body even with later publication")
        local exact = {id="npc_a",bodyBinding={protocol=1,session="s",revision=7,
            npcId="npc_a",operation="remove",incarnation="l1",onlineId=50}}
        T.equal(PNC.ClientPresenceSync.RemoveBodyInstance(exact), 1)
        T.equal(removed, 1, "exact current tuple is removed once")
        T.equal(PNC.ClientPresenceSync.RemoveBodyInstance(exact), 0)
        T.equal(removed, 1, "duplicate removal is idempotent")
        T.equal(R.Resolve(s), nil)
        T.equal(R.AcceptSnapshot(s), false, "old live binding cannot revive removed incarnation")
        s.bodyBinding.revision = 8
        T.truthy(R.AcceptSnapshot(s))
        T.equal(md.PNC_UUID, "npc_a")
        local beforeExit = removed
        PNC.Client.Internal.StoreSnapshot({id="npc_a", alive=true, presenceState="live",
            interestDetailed=false, replicaSequence=2}, true)
        T.equal(md.PNC_UUID, nil, "interest exit releases local cache immediately")
        T.equal(removed, beforeExit, "interest exit cannot delete a server-live shell")
        T.equal(R.Resolve(s), nil)
        T.falsy(R.AcceptSnapshot(s), "same old proof cannot bind after interest exit")
        s.bodyBinding.revision = 9
        s.replicaSequence = 3
        s.interestDetailed = true
        PNC.Client.Internal.StoreSnapshot(s)
        T.equal(PNC.ClientPresenceSync.ResolveBodyForNPC("npc_a"), body,
            "fresh interest-enter proof reconstructs client identity")
        PNC.Client.Internal.StoreSnapshot({ id = "npc_a", alive = true, presenceState = "live",
            interestDetailed = false, replicaSequence = 4 }, false, true, "roster_delta")
        T.equal(PNC.Network.ClientState.snapshots.npc_a.interestDetailed, true,
            "roster_delta merge preserves active interestDetailed=true snapshot")
        PNC.Core.IsClientOnly = function() return false end
        T.equal(R.AcceptSnapshot(s), false, "SP cannot enter MP admission")
    end)

    T.test("client_bootstrap_tick", function()
        -- uses shared kernel T
        local ready = false
        local flushes = 0
        local calls = {}

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Client = {
                IsWorldReady = function()
                    return ready
                end,
                EnsurePlayerBootstrap = function(now, forceKnowledge)
                    calls[#calls + 1] = {
                        name = "player",
                        now = now,
                        force = forceKnowledge,
                    }
                    return true, "sent"
                end,
                EnsureWorldDiscovery = function(now, force)
                    calls[#calls + 1] = {
                        name = "world",
                        now = now,
                        force = force,
                    }
                    return true, "sent"
                end,
            },
            KnowledgeInterest = {
                ConsumeFlush = function(now)
                    flushes = flushes + 1
                    T.equal(now, 1200, "knowledge flush used a different tick time")
                    return true
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_InitialStateTick.lua"
        )

        local pump = PNC.Client.PumpInitialStateRequests
        local pumped, reason = pump(1100)
        T.falsy(pumped, "initial-state requests ran before the world was ready")
        T.equal(reason, "world_not_ready", "not-ready result was not explicit")
        T.equal(flushes, 0, "not-ready tick consumed a pending knowledge flush")
        T.equal(#calls, 0, "not-ready tick sent an initial-state request")

        ready = true
        pumped = pump(1200)
        T.truthy(pumped, "ready tick did not pump initial-state requests")
        T.equal(flushes, 1, "ready tick did not consume the pending knowledge flush")
        T.equal(#calls, 2, "ready tick did not pump both initial-state services")
        T.equal(calls[1].name, "player", "player bootstrap was not pumped first")
        T.equal(calls[1].now, 1200, "player bootstrap used the wrong tick time")
        T.truthy(calls[1].force, "knowledge flush did not force the player bootstrap")
        T.equal(calls[2].name, "world", "world discovery was not pumped second")
        T.equal(calls[2].now, 1200, "world discovery used the wrong tick time")
        T.falsy(calls[2].force, "world discovery unexpectedly bypassed its retry gate")
        T.equal(PNC.Client.Internal.InitialStateRequestDiagnostics.updatedAt, 1200,
            "request diagnostics did not record the shared tick timestamp")
        T.equal(PNC.Client.Internal.InitialStateRequestDiagnostics.playerBootstrapReason,
            "sent", "request diagnostics lost the bootstrap result")
        T.equal(PNC.Client.Internal.InitialStateRequestDiagnostics.worldDiscoveryReason,
            "sent", "request diagnostics lost the world-discovery result")
        T.equal(PNC.Client.Internal.InitialStateRequestDiagnostics.playerBootstrapForcedByKnowledge,
            true, "request diagnostics lost the knowledge-flush cause")
    end)

    T.test("client_initial_state_retry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local sent = {}
        local warnings = {}

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_PLAYER_BOOTSTRAP_REQUEST = "PlayerBootstrapRequest",
                CMD_WORLD_DISCOVERY_REQUEST = "WorldDiscoveryRequest",
                CMD_WORLD_DISCOVERY_ACTION = "WorldDiscoveryAction",
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
                IsClientOnly = function() return true end,
                LogWarn = function(message)
                    warnings[#warnings + 1] = message
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
            Network = {
                ClientState = { snapshots = {} },
            },
            Client = {
                Internal = {},
                IsWorldReady = function() return true end,
            },
        }

        getSpecificPlayer = function()
            return { id = "player-1" }
        end
        sendClientCommand = nil

        T.load("ProjectHoomans", "client", "PNC/Knowledge/PNC_KnowledgeInterest.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_Internal.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_Bootstrap.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_World.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_InitialStateTick.lua")

        local Client = PNC.Client
        local ClientState = PNC.Network.ClientState
        local Interest = PNC.KnowledgeInterest
        local pump = Client.PumpInitialStateRequests

        T.truthy(Interest.Require("npc_retry", "retry_smoke"),
            "test knowledge interest was not queued")

        -- A ready world may still lack its network transport during startup. The
        -- failed request must leave the NPC ID pending so the bounded retry can send it.
        now = 1200
        T.truthy(pump(now), "ready tick stopped because transport was unavailable")
        T.equal(#sent, 0, "missing transport unexpectedly sent a request")
        T.equal(ClientState.bootstrapRetryAttempt, 1,
            "failed bootstrap attempt was not recorded for backoff")
        T.equal(ClientState.lastWorldDiscoveryRequestAt, now,
            "failed world request did not retain its retry timestamp")
        T.equal(Interest.Pending.npc_retry, "retry_smoke",
            "failed bootstrap cleared pending NPC knowledge")
        T.falsy(Interest.FlushQueued,
            "tick did not consume the debounced interest flush")
        local diagnostics = Client.Internal.InitialStateRequestDiagnostics
        T.equal(diagnostics.updatedAt, now,
            "failed request diagnostics lost the shared tick timestamp")
        T.equal(diagnostics.playerBootstrapResult, "deferred",
            "failed bootstrap was not recorded as deferred")
        T.equal(diagnostics.playerBootstrapReason, "player_unavailable",
            "failed bootstrap lost its transport failure reason")
        T.equal(diagnostics.playerBootstrapRequestID,
            ClientState.activeBootstrapRequestID,
            "failed bootstrap diagnostics lost its correlation ID")
        T.equal(diagnostics.worldDiscoveryReason, "player_unavailable",
            "failed world-discovery lost its transport failure reason")
        T.equal(diagnostics.playerBootstrapForcedByKnowledge, true,
            "diagnostics lost the knowledge-flush retry cause")
        T.equal(#warnings, 2,
            "initial transport failures were not reported once per service")
        T.truthy(string.find(warnings[1],
            "service=playerBootstrap result=deferred reason=player_unavailable",
            1, true), "bootstrap warning lost the safe failure reason")
        T.truthy(string.find(warnings[1], "requestID=bootstrap:", 1, true),
            "bootstrap warning lost its correlation ID")
        T.truthy(string.find(warnings[1], "forcedByKnowledge=true", 1, true),
            "bootstrap warning lost the flush trigger")

        now = 1300
        T.truthy(pump(now), "ready tick stopped during bootstrap backoff")
        T.equal(#sent, 0, "request retry ignored the backoff window")
        T.equal(ClientState.bootstrapRetryAttempt, 1,
            "throttled retry advanced the bootstrap attempt")
        T.equal(#warnings, 2,
            "retry backoff repeated the same warning on every tick")

        sendClientCommand = function(player, module, command, args)
            sent[#sent + 1] = {
                player = player,
                module = module,
                command = command,
                args = args,
            }
        end
        now = 5200
        T.truthy(pump(now), "ready tick stopped when transport recovered")
        T.equal(#sent, 2, "recovered transport did not retry both requests")
        T.equal(sent[1].command, "PlayerBootstrapRequest",
            "bootstrap retry used the wrong command")
        T.equal(sent[1].args.npcIDs[1], "npc_retry",
            "bootstrap retry lost the pending NPC interest")
        T.equal(sent[2].command, "WorldDiscoveryRequest",
            "world-discovery retry used the wrong command")
        T.equal(ClientState.bootstrapRetryAttempt, 2,
            "successful bootstrap retry was not recorded")
        T.equal(diagnostics.playerBootstrapResult, "accepted",
            "recovered bootstrap was not recorded as accepted")
        T.equal(diagnostics.playerBootstrapReason, "sent",
            "recovered bootstrap diagnostics lost its transport result")
        T.equal(diagnostics.playerBootstrapRequestID,
            ClientState.activeBootstrapRequestID,
            "recovered bootstrap diagnostics lost its correlation ID")
        T.equal(diagnostics.worldDiscoveryReason, "sent",
            "recovered world-discovery diagnostics lost its transport result")
        T.falsy(diagnostics.playerBootstrapForcedByKnowledge,
            "diagnostics reported a stale knowledge-flush force")
        T.equal(#warnings, 2,
            "successful retries emitted a failure warning")
        T.equal(diagnostics.playerBootstrapLastWarningReason, nil,
            "successful bootstrap did not clear its warning dedupe state")
        T.equal(diagnostics.worldDiscoveryLastWarningReason, nil,
            "successful discovery did not clear its warning dedupe state")
    end)

    T.test("client_native_fence_passage", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        IsoDirections = {
            N = "N",
            S = "S",
            E = "E",
            W = "W",
        }

        local fence = {}
        local window = {}
        local passageKind = "fence"
        local fenceTall = false
        local fromSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local toSquare = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local position = { x = 0.5, y = 0.23, z = 0 }
        local actionState = "pathfind"
        local bumpType
        local bumpOptions
        local climbDirection
        local leases = 0
        local holdRequests = 0
        local pathClears = 0
        local movementResetCalls = 0
        local zombieStateSuppressions = 0
        local localController = true
        local approachReady = true
        local landingReady = true

        PNC = {
            TraversalQuery = {
                FindPassageToward = function()
                    if passageKind == "window" then
                        return {
                            object = window,
                            fromSquare = fromSquare,
                            toSquare = toSquare,
                        }
                    end
                    return {
                        object = fence,
                        fromSquare = fromSquare,
                        toSquare = toSquare,
                        dirX = 1,
                        dirY = 0,
                    }
                end,
                IsFence = function(object)
                    return object == fence, fenceTall
                end,
                IsWindow = function(object)
                    return object == window
                end,
                IsFenceApproachReady = function() return approachReady end,
                CanTraverseAt = function() return landingReady end,
            },
            PathService = { Internal = {} },
            Animation = {
                PlayBump = function(_, _, value, options)
                    bumpType = value
                    bumpOptions = options
                    return true
                end,
                FinishBump = function() return true end,
            },
            LiveBodyControl = {
                ResetNativeMovementState = function()
                    movementResetCalls = movementResetCalls + 1
                end,
                SuppressZombieState = function()
                    zombieStateSuppressions = zombieStateSuppressions + 1
                end,
                SetManagedBodyUseless = function(_, requestedUseless)
                    if requestedUseless == true then
                        holdRequests = holdRequests + 1
                    end
                    return false
                end,
                SetAuthoritativePosition = function(_, x, y, z)
                    position.x, position.y, position.z = x, y, z
                    return true
                end,
            },
            ClientPresenceSync = { Internal = {
                IsLocalZombieController = function() return localController end,
                NativePathController = {
                    ClearOwnedPath = function()
                        pathClears = pathClears + 1
                        return true
                    end,
                    BeginMovementLease = function()
                        leases = leases + 1
                        return true
                    end,
                    LogState = function() end,
                    DescribeBody = function() return "body" end,
                    STALL_TIMEOUT_MS = 2200,
                    RETRY_BASE_MS = 180,
                    WINDOW_SMASH_IMPACT_MS = 350,
                    WINDOW_SMASH_FINISH_MS = 900,
                },
            } },
        }

        local body = {
            getX = function() return position.x end,
            getY = function() return position.y end,
            getZ = function() return position.z end,
            getSquare = function()
                return math.floor(position.x) == 0
                    and fromSquare or toSquare
            end,
            getActionStateName = function() return actionState end,
            climbOverFence = function(_, direction)
                climbDirection = direction
                actionState = "climbfence"
            end,
            setLx = function() end,
            setLy = function() end,
            faceThisObject = function() end,
            changeState = function()
                error("managed window traversal entered a vanilla state")
            end,
        }

        window.IsOpen = function() return true end
        window.canClimbThrough = function() return true end
        window.getSquare = function() return fromSquare end
        window.getOppositeSquare = function() return toSquare end

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Internal.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/TraversalQuery/PNC_TraversalQuery_Fences.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Pathing/PNC_TraversalAction.lua")
        T.load("ProjectHoomans", "client",
            "PNC/PresenceSync/ClientNativePathController/"
                .. "PNC_ClientNativePathController_Passage.lua")

        PNC.TraversalQuery.IsFenceApproachReady = function()
            return approachReady
        end
        PNC.TraversalQuery.CanTraverseAt = function()
            return landingReady
        end

        local Controller = PNC.ClientPresenceSync.Internal.NativePathController
        T.equal(
            Controller.UpdatePassageAction,
            Controller.UpdateWindowSmash,
            "legacy passage update entry lost its compatibility alias"
        )
        local verticalFrom = {
            getX = function() return 4 end,
            getY = function() return 7 end,
            getZ = function() return 0 end,
        }
        local verticalTo = {
            getX = function() return 4 end,
            getY = function() return 8 end,
            getZ = function() return 0 end,
        }
        local verticalX, verticalY = PNC.TraversalQuery.GetFenceTransferPoint(
            verticalFrom, verticalTo, 4.27, 7.41
        )
        T.equal(verticalX, 4.27, "vertical fence transfer changed its lane")
        T.equal(verticalY, 8.41, "vertical fence transfer did not cross one tile")

        -- Preflight failures through the passage router must not take path or
        -- movement ownership or start an animation.
        local rejectedState = { marker = "untouched" }
        approachReady = false
        local rejected, rejectReason = Controller.TryNativePassage(
            { id = "fence-approach-not-ready" }, body, rejectedState,
            { x = 3.5, y = 0.5, z = 0 }, 900)
        T.falsy(rejected, "fence approach failure was reported as handled")
        T.equal(rejectReason, "native_fence_not_ready",
            "fence approach failure reason changed")
        T.equal(rejectedState.passageAction, nil,
            "fence approach failure created a passage action")
        T.equal(rejectedState.marker, "untouched",
            "fence approach failure changed unrelated state")
        T.equal(pathClears, 0, "fence approach failure cleared the path")
        T.equal(movementResetCalls, 0,
            "fence approach failure reset native movement")
        T.equal(zombieStateSuppressions, 0,
            "fence approach failure suppressed zombie state")
        T.equal(bumpType, nil, "fence approach failure started an animation")
        T.equal(holdRequests, 0, "fence approach failure held the body")

        approachReady = true
        landingReady = false
        rejectedState = { marker = "untouched" }
        rejected, rejectReason = Controller.TryNativePassage(
            { id = "fence-landing-blocked" }, body, rejectedState,
            { x = 3.5, y = 0.5, z = 0 }, 950)
        T.falsy(rejected, "blocked fence landing was reported as handled")
        T.equal(rejectReason, "native_fence_landing_blocked",
            "blocked fence landing reason changed")
        T.equal(rejectedState.passageAction, nil,
            "blocked fence landing created a passage action")
        T.equal(rejectedState.marker, "untouched",
            "blocked fence landing changed unrelated state")
        T.equal(pathClears, 0, "blocked fence landing cleared the path")
        T.equal(movementResetCalls, 0,
            "blocked fence landing reset native movement")
        T.equal(zombieStateSuppressions, 0,
            "blocked fence landing suppressed zombie state")
        T.equal(bumpType, nil, "blocked fence landing started an animation")
        T.equal(holdRequests, 0, "blocked fence landing held the body")
        landingReady = true

        -- Both fence types use the same transfer-point traversal. Low fences retain
        -- their existing two-phase raise/cross animation sequence.
        local state = {}
        local handled, reason = Controller.TryNativePassage(
            { id = "small-fence-npc" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 1000)
        T.truthy(handled, "small fence was not intercepted")
        T.equal(reason, "native_fence_climb", "small fence traversal reason")
        T.equal(pathClears, 1, "small fence did not clear its owned path")
        T.equal(movementResetCalls, 1,
            "small fence did not reset native movement")
        T.equal(zombieStateSuppressions, 1,
            "small fence did not suppress a stale zombie state")
        T.equal(bumpType, "PNC_LegacyClimbFenceStart",
            "small fence did not select the raise clip")
        T.equal(state.passageAction.kind, "fence_climb",
            "small fence did not create a transfer action")
        T.equal(state.passageAction.phase, "up",
            "small fence did not start in the raise phase")
        T.equal(state.passageAction.toX, 1.5,
            "small fence did not cross exactly one tile")
        T.equal(state.passageAction.toY, 0.23,
            "small fence transfer changed its lateral coordinate")
        T.equal(state.passageAction.transitionSettleMs, 0,
            "small fence added an artificial transition pause")

        handled, reason = Controller.UpdateWindowSmash(body, state, 1200)
        T.truthy(handled, "small fence was not held during the raise phase")
        T.equal(reason, "native_fence_climb", "small fence midpoint reason")
        T.equal(position.x, 0.5, "small fence moved before the crossing phase")

        handled, reason = Controller.UpdateWindowSmash(body, state, 1850)
        T.truthy(handled, "small fence crossing phase did not become pending")
        handled, reason = Controller.UpdateWindowSmash(body, state, 1910)
        T.truthy(handled, "small fence crossing phase did not start")
        handled, reason = Controller.UpdateWindowSmash(body, state, 2150)
        T.truthy(handled, "small fence crossing phase did not remain active")
        T.truthy(position.x > 0.5 and position.x < 1.5,
            "small fence did not interpolate toward its landing point")

        handled, reason = Controller.UpdateWindowSmash(body, state, 2751)
        T.truthy(handled, "small fence landing was not completed")
        T.equal(reason, "native_fence_crossed", "small fence landing reason")
        T.equal(state.passageAction, nil, "small fence action did not clear")
        T.equal(position.x, 1.5, "small fence did not reach the landing point")
        T.truthy(holdRequests >= 2,
            "small fence manual movement ownership was not refreshed")

        handled, reason = Controller.TryNativePassage(
            { id = "small-fence-npc" }, body, state,
            { x = -3.5, y = 0.5, z = 0 }, 1400)
        T.truthy(handled, "small fence cooldown was not honored")
        T.equal(reason, "native_fence_cooldown", "small fence cooldown reason")

        -- Tall fences retain the same lane-preserving transfer point with their
        -- single-phase animation.
        fenceTall = true
        position.x, position.y, position.z = 0.5, 0.23, 0
        actionState = "pathfind"
        state = {}
        bumpType = nil
        bumpOptions = nil
        handled, reason = Controller.TryNativePassage(
            { id = "tall-fence-npc" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 3000)
        T.truthy(handled, "tall fence was not intercepted")
        T.equal(reason, "native_fence_climb", "tall fence reason")
        T.equal(bumpType, "PNC_ClimbFenceTall", "tall fence scene changed")
        T.equal(state.passageAction.phase, "single",
            "tall fence stopped using its scripted crossing")
        T.equal(state.passageAction.toX, 1.5,
            "tall fence did not cross one tile")
        T.equal(state.passageAction.toY, 0.23,
            "tall fence transfer changed its lane")

        handled, reason = Controller.UpdateWindowSmash(body, state, 3901)
        T.truthy(handled, "tall fence did not complete")
        T.equal(reason, "native_fence_crossed", "tall fence completion reason")
        T.equal(state.passageAction, nil, "tall fence action did not clear")
        T.equal(position.x, 1.5, "tall fence did not reach the landing point")

        -- Open-window traversal must use the PNC-owned action/position contract. The
        -- vanilla ClimbThroughWindowState assumes player BodyDamage and is invalid for
        -- an IsoZombie carrier.
        passageKind = "window"
        position.x, position.y, position.z = 0.5, 0.23, 0
        actionState = "pathfind"
        state = {}
        bumpType = nil
        handled, reason = Controller.TryNativePassage(
            { id = "window-npc" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 5000)
        T.truthy(handled, "open window was not intercepted")
        T.equal(reason, "native_window_climb", "window traversal reason")
        T.equal(bumpType, "PNC_ClimbWindow", "window did not select the PNC clip")
        T.equal(
            bumpOptions.keepManagedUseless,
            false,
            "native window climb incorrectly selected fake-body usefulness"
        )
        T.equal(state.passageAction.kind, "window_climb",
            "window traversal did not create a PNC action")
        T.equal(state.passageAction.toX, 1.5,
            "window traversal did not target the opposite square")

        handled, reason = Controller.UpdateWindowSmash(body, state, 5750)
        T.truthy(handled, "window climb released before its animation tail")
        T.equal(reason, "native_window_climb", "window climb midpoint reason")
        T.equal(position.x, 1.5, "window climb did not reach its landing point")

        handled, reason = Controller.UpdateWindowSmash(body, state, 6101)
        T.truthy(handled, "window climb did not complete")
        T.equal(reason, "native_window_crossed", "window climb completion reason")
        T.equal(state.passageAction, nil, "window climb action did not clear")
        handled, reason = Controller.TryNativePassage(
            { id = "window-npc" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 6200)
        T.truthy(handled, "window repeat was not suppressed")
        T.equal(reason, "native_window_cooldown",
            "window repeat cooldown reason")

        -- A nearest-client ownership change must release the active passage before
        -- the local replica applies another native movement step.
        position.x, position.y, position.z = 0.5, 0.23, 0
        actionState = "pathfind"
        state = {}
        handled, reason = Controller.TryNativePassage(
            { id = "owner-change-window" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 6300)
        T.truthy(handled, "owner-change window was not started")
        localController = false
        handled, reason = Controller.UpdatePassageAction(body, state, 6400)
        T.falsy(handled, "non-owner client continued the passage action")
        T.equal(reason, "native_passage_owner_changed",
            "ownership transfer reason changed")
        T.equal(state.passageAction, nil,
            "ownership transfer did not clear the active passage")
        localController = true

        -- A landing may be known to be occupied before the climb, but it can also
        -- become blocked during the animation. Keep the latter completion-path
        -- repair assertion below.
        PNC.TraversalQuery.CanTraverseAt = function() return true end
        position.x, position.y, position.z = 0.5, 0.23, 0
        state = {}
        handled, reason = Controller.TryNativePassage(
            { id = "blocked-window-npc" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 7000)
        T.truthy(handled, "blocked window was not attempted")
        PNC.TraversalQuery.CanTraverseAt = function() return false end
        handled, reason = Controller.UpdateWindowSmash(body, state, 8050)
        T.truthy(handled, "blocked window was not repaired")
        T.equal(reason, "native_window_landing_repaired",
            "blocked window did not report a repaired landing")
        T.equal(state.passageAction, nil,
            "blocked window repair did not clear the passage action")
        T.equal(state.windowRetryObject, window,
            "blocked window repair did not defer the same edge")
        handled, reason = Controller.TryNativePassage(
            { id = "blocked-window-npc" }, body, state,
            { x = 3.5, y = 0.5, z = 0 }, 8100)
        T.falsy(handled, "blocked window was retried during its repair backoff")
        PNC.TraversalQuery.CanTraverseAt = function() return true end
    end)

    T.test("client_requests_modules", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local sent = {}
        local now = 100

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_PLAYER_BOOTSTRAP_REQUEST = "PlayerBootstrapRequest",
                CMD_FULL_SYNC_REQUEST = "FullSyncRequest",
                CMD_NPC_PRESENTATION_REQUEST = "NPCPresentationRequest",
                CMD_KNOWLEDGE_DISCLOSURE_REQUEST = "KnowledgeDisclosureRequest",
                CMD_SEMANTIC_IDENTITY_REQUEST = "SemanticIdentityRequest",
                CMD_SEMANTIC_COGNITION_REQUEST = "SemanticCognitionRequest",
                CMD_COLONY_MANAGEMENT_ACTION = "ColonyManagementAction",
                CMD_WORLD_DISCOVERY_REQUEST = "WorldDiscoveryRequest",
                CMD_WORLD_DISCOVERY_ACTION = "WorldDiscoveryAction",
                CMD_REQUEST_CHARACTER = "RequestCharacterPayload",
                CMD_WORLD_KNOWLEDGE_DEBUG_REQUEST = "RequestWorldKnowledgeDebug",
            },
            Core = {
                Now = function() return now end,
                IsClientOnly = function() return true end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, entry in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(entry)
                    end
                    return output
                end,
            },
            Network = { ClientState = {} },
            Client = { Internal = {} },
            KnowledgeInterest = {
                CollectNPCIDs = function() return { "npc_interest" } end,
            },
            ConvoEngine = {},
        }

        PsychopatzCore = {
            Debug = { CanUse = function() return true end },
        }

        getSpecificPlayer = function() return { id = "player-1" } end
        sendClientCommand = function(player, module, command, args)
            sent[#sent + 1] = {
                player = player,
                module = module,
                command = command,
                args = args,
            }
        end

        T.load("ProjectHoomans", "client",
            "PNC/Networking/PNC_ClientRequests.lua")

        local Client = PNC.Client
        local required = {
            "RequestPlayerBootstrap", "EnsurePlayerBootstrap", "RequestFullSync",
            "RequestWorldDiscovery", "EnsureWorldDiscovery",
            "RequestNPCKnowledge", "RequestKnownNPCKnowledge",
            "RequestNPCKnowledgeTopic",
            "SubmitSemanticIdentity", "RequestSemanticCognition",
            "RequestSemanticTask", "RequestSemanticInventoryQuery",
            "RequestColonyManagement", "RequestColonyJournal", "RequestColonyAction",
            "RequestBaseBootstrap", "RequestCreateBase", "TransferPlayerStorage",
            "DepositPlayerItemsToColony", "RenameColony", "SetFactionEmblem",
            "RequestCharacterPayload",
            "CanUseDebug", "RequestDebugRoster", "RequestRelationshipDebug",
            "RequestConversationRelationship", "RequestKnowledgeDebug",
            "RequestFactionDebug", "RequestFactionMembers", "RequestNeedsDebug",
            "RequestDirectorDebug", "RequestWorldEffectDebug",
            "RequestWorldKnowledgeDebug",
        }
        for _, name in ipairs(required) do
            T.truthy(type(Client[name]) == "function",
                "request composition did not expose " .. name)
        end
        T.truthy(type(Client.Internal.RequestID) == "function",
            "request spokes do not share the internal request-id contract")
        T.truthy(type(Client.Internal.DispatchIdentity) == "function",
            "request spokes do not share the identity transport contract")

        T.truthy(Client.RequestPlayerBootstrap(),
            "bootstrap spoke did not send through the hub composition")
        T.equal(sent[#sent].command, "PlayerBootstrapRequest",
            "bootstrap spoke changed its network command")
        T.equal(sent[#sent].args.npcIDs[1], "npc_interest",
            "bootstrap spoke changed its interest scope payload")

        T.truthy(Client.RequestWorldKnowledgeDebug("alice", "fact-1", {
            factLimit = 999,
        }), "world knowledge debug spoke was not callable")
        T.equal(sent[#sent].command, "RequestWorldKnowledgeDebug",
            "world knowledge debug used the wrong transport")
        T.equal(sent[#sent].args.actorID, "alice",
            "world knowledge debug lost actor ID")
        T.equal(sent[#sent].args.factID, "fact-1",
            "world knowledge debug lost fact ID")
        T.equal(sent[#sent].args.factLimit, 999,
            "world knowledge debug lost requested limit")

        T.truthy(Client.RequestSemanticCognition("npc-1", {
            subject = "identity.name",
            conversationToken = "conversation-1",
        }), "semantic cognition spoke was not callable")
        T.equal(sent[#sent].command, "SemanticCognitionRequest",
            "semantic cognition used the wrong transport")
        T.equal(sent[#sent].args.conversationToken, "conversation-1",
            "semantic cognition lost its conversation token")

        PNC.Core.IsClientOnly = function() return false end
        PNC.ConvoEngine.CognitionService = {
            HandleRequest = function(_, args)
                return args.npcID == "npc-local", "accepted"
            end,
        }
        local localAccepted, localReason = Client.RequestSemanticCognition(
            "npc-local", {
                subject = "identity.name",
                conversationToken = "conversation-local",
            })
        T.truthy(localAccepted, "semantic cognition lost its single-player route")
        T.equal(localReason, "accepted",
            "single-player semantic cognition changed its service reason")
        PNC.Core.IsClientOnly = function() return true end

        T.truthy(Client.SubmitSemanticIdentity("npc-1", {
            kind = "identity_claim",
            claimedName = "Patrick",
        }), "identity spoke was not callable")
        T.equal(sent[#sent].command, "SemanticIdentityRequest",
            "identity exchange used the wrong transport")
        T.equal(sent[#sent].args.claimedName, "Patrick",
            "identity exchange lost the claimed name")

        T.truthy(Client.RequestColonyAction("building_queue", {
            recipeID = "bed",
        }), "colony spoke was not callable")
        T.equal(sent[#sent].command, "ColonyManagementAction",
            "colony spoke used the wrong transport")
        T.equal(sent[#sent].args.snapshotScope, "base",
            "colony spoke lost the base snapshot scope")
        T.truthy(sent[#sent].args.requestId,
            "colony spoke lost the request correlation id")

        T.truthy(Client.RequestWorldDiscovery("snapshot"),
            "world spoke was not callable")
        T.equal(sent[#sent].command, "WorldDiscoveryRequest",
            "world spoke used the wrong transport")

        T.truthy(Client.RequestCharacterPayload("npc-1", true),
            "character spoke was not callable")
        T.equal(sent[#sent].command, "RequestCharacterPayload",
            "character spoke used the wrong transport")
        T.equal(sent[#sent].args.forceFull, true,
            "character spoke lost forceFull")
    end)

    T.test("colonist_activities", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        getText = function(key) return key end
        getItemNameFromFullType = function(fullType)
            return fullType == "Base.Apple" and "Apple" or nil
        end

        local variants = {}
        local commands = {}
        local diagnostics = {}
        local requestedSnapshot
        local gridCalls = 0
        local UI = {
            Layout = {},
            SetButtonVariant = function(button, variant)
                variants[button.internal] = variant
            end,
            ButtonCallback = function(callback) return callback end,
            DrawSectionTitle = function() end,
            CreatePanel = function()
                local panel = { visible = true, width = 640, children = {} }
                function panel:setVisible(value) self.visible = value end
                function panel:getWidth() return self.width end
                function panel:addChild(child) self.children[#self.children + 1] = child end
                return panel
            end,
            CreateButton = function(_, definition)
                local button = {
                    internal = definition.id,
                    title = definition.title,
                    visible = true,
                    enabled = true,
                    setTitle = function(self, value) self.title = value end,
                    setEnable = function(self, value) self.enabled = value end,
                    setVisible = function(self, value) self.visible = value end,
                    getTitle = function(self) return self.title end,
                }
                return button
            end,
        }

        function UI.Layout.Scale() return 1 end
        function UI.Layout.Pixels(value) return value end
        function UI.Layout.Grid() gridCalls = gridCalls + 1 return { height = 34 } end
        function UI.Layout.SetBounds(control, x, y, width, height)
            control.x, control.y, control.width, control.height = x, y, width, height
        end

        PsychopatzCore = { UI = UI }
        ISPanel = {
            render = function() end,
            derive = function(self)
                local child = {}
                child.__index = child
                return setmetatable(child, { __index = self })
            end,
        }
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return UI
        end
        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISComboBox"] = function()
            ISComboBox = ISComboBox or {}
            ISComboBox.new = function(_, x, y, width, height, target, onChange)
                local combo = {
                    x = x, y = y, width = width, height = height,
                    target = target, onChange = onChange, selected = 1,
                }
                function combo:initialise() end
                function combo:instantiate() end
                function combo:setVisible(value) self.visible = value end
                function combo:addOptionWithData() end
                function combo:clear() end
                function combo:getOptionData() return nil end
                return combo
            end
            return ISComboBox
        end
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_ProvisionDiagnosticsModal"
        ] = function()
            return { Open = function() end }
        end

        PNC = {
            Client = {
                ExecuteCompanionCommand = function(commandID, npcID, _, context)
                    commands[#commands + 1] = {
                        commandID = commandID, npcID = npcID, context = context,
                    }
                    return true
                end,
                RecordManualActivityDiagnostic = function(npcID, commandID, accepted,
                        reason, requestID)
                    diagnostics[#diagnostics + 1] = {
                        npcID = npcID, commandID = commandID, accepted = accepted,
                        reason = reason, requestID = requestID,
                    }
                end,
            },
        }

        local Activities = T.load(
            "ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistActivities.lua"
        )

        local person = {
            id = "npc_alex", name = "Alex", alive = true, activity = "Eating",
            presenceState = "live",
            journal = {
                { "projecthoomans.npc.skill.levelUp", 150, "Axe", 3 },
                { "projecthoomans.npc.needs.foodConsumed", 120,
                    "Base.Apple", 0.2 },
            },
            actionInformation = {
                kind = "activity", fallback = "Eating",
                labelKey = "UI_PNC_Task_Eat",
                capability = "survival.eat.inventory", phase = "PLAYING",
                activityItemFullType = "Base.Apple",
            },
        }
        local window = {
            people = { getItem = function()
                return { item = { value = person } }
            end },
            onColonistControl = function() end,
            requestSnapshot = function(_, source) requestedSnapshot = source end,
        }

        local activities = Activities.Create(window, UI)
        Activities.Apply(window, true, UI.Layout, activities)
        T.equal(gridCalls, 1, "activities did not use the responsive command grid")
        T.truthy(activities.pane,
            "activities tab does not own its command pane")
        T.truthy(activities.controls.manual_refill,
            "activities tab does not expose manual water refilling")
        T.equal(activities.controls.manual_refill.title,
            "REFILL WATER",
            "manual water refill uses the wrong activity label")

        -- Access Inventory is laid out outside the command grid so it can be full width
        -- and taller, and it opens a client view instead of dispatching an order.
        local inventoryButton = activities.controls.manual_inventory
        T.truthy(inventoryButton, "activities tab does not expose inventory access")
        T.equal(inventoryButton.title, "ACCESS INVENTORY",
            "inventory access uses the wrong label")
        local inGrid = false
        for _, control in ipairs(activities.controlList) do
            if control == inventoryButton then inGrid = true end
        end
        T.equal(inGrid, false, "inventory access must sit outside the command grid")
        T.equal(#activities.separateList, 1,
            "inventory access is not the only standalone control")

        local rows = Activities.BuildRows({ selectedPerson = person, window = window })
        T.equal(rows[1].detail, "Eating - Apple (PLAYING)",
            "activities tab does not use canonical activity data")
        T.equal(rows[2].detail, "AUTOMATIC",
            "activities tab does not show the activity mode")
        T.equal(rows[4].label, "COLONIST JOURNAL",
            "activities tab does not include the colonist journal section")
        T.equal(rows[4].detail, "2 entries",
            "activities tab does not summarize journal history")
        T.equal(rows[5].label, "Reached Axe level 3",
            "activities tab does not render journal history")
        T.equal(rows[6].label, "Ate Apple (+20% hunger)",
            "activities tab does not preserve canonical journal formatting")
        person.actionInformation.activityConsumptionMode = "dual"
        local dualRows = Activities.BuildRows({ selectedPerson = person, window = window })
        T.equal(dualRows[1].detail, "CONSUMING - Apple (PLAYING)",
            "activities tab uses a neutral label for dual-purpose consumption")
        person.actionInformation.activityConsumptionMode = nil
        local JournalPresentation = require
            "PNC/UI/Communities/PNC_ColonistJournalPresentation"
        local dualFoodRow = JournalPresentation.Row({
            "projecthoomans.npc.needs.foodConsumed", 120,
            "Base.Apple", 0.16, 0.10,
        })
        T.equal(dualFoodRow.message,
            "Consumed Apple (+16% hunger, +10% thirst relief)",
            "colonist journal exposes both effects of a dual-purpose food")
        local dualDrinkRow = JournalPresentation.Row({
            "projecthoomans.npc.needs.drinkConsumed", 120,
            "Base.Apple", 0.10, 0.16,
        })
        T.equal(dualDrinkRow.message,
            "Consumed Apple (+16% hunger, +10% thirst relief)",
            "colonist journal exposes both effects through the hydration lane")
        local refillRow = JournalPresentation.Row({
            "projecthoomans.npc.needs.waterRefilled", 120,
            "Base.WaterBottle", 0.75, "sink:10:10:0",
        })
        T.equal(refillRow.message, "Filled WaterBottle (+0.75 L)",
            "activities journal does not render water refill entries")
        local refillDrinkRow = JournalPresentation.Row({
            "projecthoomans.npc.needs.waterRefillDrank", 120,
            "Base.WaterBottle", 0.30, 0.75, "sink:10:10:0",
        })
        T.equal(refillDrinkRow.message,
            "Drank from filled WaterBottle (thirst cleared)",
            "activities journal does not render combined refill-drink entries")

        T.truthy(Activities.OnControl(window, {
            internal = "manual_eat",
            activityCommandID = "manual_eat",
        }), "activities tab did not dispatch the selected activity")
        T.equal(commands[1].commandID, "manual_eat",
            "activities tab dispatched the wrong command")
        T.equal(commands[1].npcID, person.id,
            "activities tab dispatched to the wrong colonist")
        T.equal(commands[1].context.source, "colonist_activities",
            "activities tab omitted its command source")
        T.equal(requestedSnapshot, "colonist_activity_manual_eat",
            "activities tab did not request a post-action snapshot")

        T.truthy(Activities.OnControl(window, {
            internal = "manual_refill",
            activityCommandID = "manual_refill",
        }), "activities tab did not dispatch manual water refilling")
        T.equal(commands[2].commandID, "manual_refill",
            "activities tab dispatched the wrong refill command")
        T.equal(commands[2].npcID, person.id,
            "activities tab dispatched refill to the wrong colonist")
        T.equal(commands[2].context.source, "colonist_activities",
            "activities tab omitted the refill command source")
        T.truthy(commands[2].context.requestID,
            "activities tab did not correlate the refill command")
        T.equal(diagnostics[2].commandID, "manual_refill",
            "activities tab did not record the refill diagnostic")

        -- The server's precise rejection reason is rendered in the same Activities
        -- diagnostic row that is used by the local command path.
        person.manualActivityDiagnostic = {
            commandID = "manual_refill", result = false,
            reason = "WATER_CONTAINER_FULL",
        }
        local diagnosticRows = Activities.BuildRows({
            selectedPerson = person, window = window,
        })
        local diagnosticRow
        for _, row in ipairs(diagnosticRows) do
            if row.label == "LAST ACTIVITY COMMAND" then
                diagnosticRow = row
                break
            end
        end
        T.truthy(diagnosticRow,
            "activities tab does not display the last manual activity diagnostic")
        T.equal(diagnosticRow.detail, "manual_refill = WATER_CONTAINER_FULL",
            "activities tab hides the precise refill rejection reason")

        -- Go Home is base-anchored: the colonist bar must mirror the authority's
        -- "no base, no home point" rule instead of offering an order that the server
        -- would reject. Follow Me keeps working without a base.
        local baseUpdate = { snapshot = { settlement = { id = "base_1" } } }
        PNC.ColonyManagementClient = {
            ReadBaseSnapshot = function() return baseUpdate end,
        }
        PNC.CommandRelayGate = {
            DIRECT = "direct",
            RELAY = "radio_relay",
            Evaluate = function() return true, "direct" end,
            Reason = function() return nil end,
        }
        local toggle = activities.controls.radio_follow_toggle
        T.truthy(toggle, "colonist bar does not expose the follow/home toggle")

        person.followingCurrentPlayer = true
        baseUpdate.snapshot.settlement = nil
        Activities.Apply(window, true, UI.Layout, activities)
        T.falsy(toggle.enabled, "go home is enabled without a base territory")
        T.equal(variants[toggle.internal], "quiet",
            "disabled go home does not read as unavailable")

        local dispatched = Activities.OnControl(window, {
            internal = "radio_follow_toggle",
            activityCommandID = "radio_follow_toggle",
        })
        T.falsy(dispatched, "go home dispatched without a base territory")
        T.equal(diagnostics[#diagnostics].commandID, "return_home",
            "disabled go home is diagnosed against the wrong command")
        T.equal(diagnostics[#diagnostics].reason, "base_required",
            "go home does not report the missing base territory")

        baseUpdate.snapshot.settlement = { id = "base_1" }
        Activities.Apply(window, true, UI.Layout, activities)
        T.truthy(toggle.enabled, "go home stays disabled after the base is claimed")

        person.followingCurrentPlayer = nil
        Activities.Apply(window, true, UI.Layout, activities)
        T.truthy(toggle.enabled, "follow me is gated by the base territory")

        -- Abstract followers must still be callable from the colonist panel. The
        -- command remains radio-gated, but once both radios are active it is sent
        -- while the NPC is still abstract.
        person.presenceState = "abstract"
        PNC.CommandRelayGate.Evaluate = function()
            return false, "relay_unavailable"
        end
        Activities.Apply(window, true, UI.Layout, activities)
        T.falsy(toggle.enabled, "abstract follower bypassed the radio relay gate")
        T.equal(Activities.Internal.Toggle.presentation(person, Activities.Internal.Toggle).reason,
            "relay_unavailable", "abstract follow panel used the wrong rejection reason")
        getSpecificPlayer = function() return {} end
        PsychopatzCore = {
            UI = UI,
            RadioDeviceState = {
                FindActivePlayerDevice = function() return {} end,
            },
        }
        person.radioGear = { equipped = true }
        PNC.CommandRelayGate.Evaluate = function(facts)
            if facts.playerRadio == true and facts.npcRadio == true then
                return true, "radio_relay"
            end
            return false, "npc_radio_missing"
        end
        Activities.Apply(window, true, UI.Layout, activities)
        T.truthy(toggle.enabled, "radio-equipped abstract follower was not enabled")
        T.truthy(Activities.OnControl(window, {
            internal = "radio_follow_toggle",
            activityCommandID = "radio_follow_toggle",
        }), "abstract follower panel did not dispatch Follow Me")
        T.equal(commands[3].commandID, "follow",
            "abstract follower panel dispatched the wrong command")
        T.equal(commands[3].npcID, person.id,
            "abstract follower panel dispatched to the wrong colonist")
        person.presenceState = "live"

        local Registry = T.load(
            "ProjectHoomans", "client", "PNC/UI/Colonist/PNC_ColonistRegistry.lua")
        T.load("ProjectHoomans", "client", "PNC/UI/Colonist/PNC_ColonistTabs.lua")
        T.truthy(Registry.Get("activities"),
            "activities is not a first-class reusable colonist tab")
        T.truthy(Registry.Get("activities").create,
            "activities tab does not expose the tab component lifecycle")
        T.truthy(Registry.Get("activities").onControl,
            "activities tab does not expose control dispatch")
        local debugTab = Registry.Get("debug")
        T.truthy(debugTab, "debug is not a first-class reusable colonist tab")
        T.truthy(debugTab.available, "debug tab does not expose its availability gate")
        PNC.Client.CanUseDebug = function() return false end
        T.falsy(debugTab.available(), "debug tab is visible without authorization")
        PNC.Client.CanUseDebug = function() return true end
        T.truthy(debugTab.available(), "debug tab is hidden for an authorized user")

        local Debug = T.load(
            "ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistDebug.lua"
        )
        local debug = Debug.Create(window, UI)
        T.truthy(debug.pane, "debug tab does not own its command pane")
        T.falsy(debug.pane == activities.pane,
            "colonist tabs still share a controls pane")
        Debug.Apply(window, false, UI.Layout, debug)
        T.equal(activities.pane.visible, true,
            "inactive debug tab hides the Activities controls pane")

        -- ---------------------------------------------------------------------------
        -- Access Inventory: live-only client view.
        -- ---------------------------------------------------------------------------
        local openedInventory
        PNC.InventoryWindow = {
            Open = function(npcID) openedInventory = npcID end,
        }

        person.presenceState = "live"
        Activities.Apply(window, true, UI.Layout, activities)
        T.equal(inventoryButton.enabled, true,
            "live colonist should expose inventory access")
        T.equal(inventoryButton.height, 48,
            "inventory access is not taller than a command cell")
        T.truthy(inventoryButton.y > 33 + 34,
            "inventory access is not placed below the command grid")

        local commandCount = #commands
        T.truthy(Activities.OnControl(window, {
            internal = "manual_inventory",
            activityCommandID = "manual_inventory",
        }), "inventory access did not open the window")
        T.equal(openedInventory, person.id,
            "inventory access opened the wrong colonist")
        T.equal(#commands, commandCount,
            "inventory access must not dispatch a companion command")

        -- An abstracted colonist has no loaded body to read an inventory from.
        person.presenceState = "abstract"
        openedInventory = nil
        Activities.Apply(window, true, UI.Layout, activities)
        T.equal(inventoryButton.enabled, false,
            "abstracted colonist should not expose inventory access")
        T.falsy(Activities.OnControl(window, {
            internal = "manual_inventory",
            activityCommandID = "manual_inventory",
        }), "disabled inventory access still opened the window")
        T.equal(openedInventory, nil,
            "abstracted colonist inventory must not open")

        person.presenceState = "live"
        Activities.Apply(window, true, UI.Layout, activities)
    end)

    T.test("colonist_departure_conversion", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Config = { Relationships = {} },
            Core = {
                IsAuthority = function() return true end,
                LogInfo = function() end,
            },
            Const = {},
            FactionConstants = {
                NAME_MAX_LENGTH = 96,
                MOBILE_PATH_RANDOM = "random",
                MOBILE_CONTROL_AMBIENT = "ambient",
                MOBILE_ACTIVITY_STREET_ROAMING = "street_roaming",
                MOBILE_AMBIENT_DAY = "day",
                MOBILE_AMBIENT_ROAD = "road",
            },
            EntityRef = {
                IsPlayer = function(value)
                    return string.sub(tostring(value or ""), 1, 7) == "player:"
                end,
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_ColonistDeparturePolicy.lua"
        )

        local source = {
            id = "faction_player",
            ownerPlayerKey = "player:one:character",
            memberIDs = { npc_manual = true },
        }
        local destination
        local record = {
            id = "npc_manual",
            name = "Dudley",
            alive = true,
            recruited = true,
            ownerUsername = "one",
            ownerOnlineID = 1,
            tacticalClass = "colonist",
            x = 100,
            y = 100,
            z = 0,
            affiliation = { factionID = source.id },
        }
        local nextID = 0
        local imported = 0
        local broadcasted = 0
        local dirty = 0

        PNC.Registry = {
            Data = { [record.id] = record },
            MarkDirty = function() dirty = dirty + 1 end,
            GetLiveZombie = function() return nil end,
        }
        PNC.Communities = {
            BuildSiteID = function() return "community_site_departure" end,
        }
        PNC.Factions = {
            Get = function(id)
                if id == source.id then return source end
                if destination and id == destination.id then return destination end
                return nil
            end,
            IsMobileGroup = function(value)
                return value and value.mobile and value.mobile.active == true
            end,
            Create = function(spec)
                nextID = nextID + 1
                destination = {
                    id = "faction_departed_" .. tostring(nextID),
                    status = "active",
                    archetypeID = spec.archetypeID,
                    tags = spec.tags,
                    memberIDs = {},
                    leaderNPCID = nil,
                }
                return true, "created", destination
            end,
            TransferNPC = function(npcID, destinationID, options)
                T.equal(npcID, record.id, "conversion transfers the requested NPC")
                T.equal(options.leaveReason, "colonist_expelled",
                    "manual conversion records the dedicated faction leave reason")
                source.memberIDs[npcID] = nil
                destination.memberIDs[npcID] = true
                record.affiliation = { factionID = destinationID }
                return true, "transferred"
            end,
            SetLeader = function(factionID, npcID)
                T.equal(factionID, destination.id,
                    "converted NPC becomes the mobile faction leader")
                destination.leaderNPCID = npcID
                return true, "leader_set"
            end,
            SetMobileGroup = function(factionID, state)
                destination.mobile = state
                return true, "mobile_group_updated", state
            end,
            UpdateMobileGroup = function(factionID, patch)
                for key, value in pairs(patch) do destination.mobile[key] = value end
                return true, "mobile_group_updated", destination.mobile
            end,
        }
        PNC.Relationships = {
            Get = function()
                return { approval = 0, respect = 0 }
            end,
            ApplyConversationEffect = function()
                return true, "applied", {
                    relationship = { approval = -50, respect = -50 },
                }
            end,
        }
        PNC.RelationshipGraph = {
            ResolveNPCPersonality = function() return {} end,
        }
        PNC.AbstractGroups = {
            ImportMobileFaction = function()
                imported = imported + 1
                return { id = "agroup_departed" }, "created"
            end,
        }
        PNC.Network = {
            BroadcastRecord = function() broadcasted = broadcasted + 1 end,
        }

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Colonists/PNC_ColonistDepartureService.lua"
        )
        local Service = PNC.ColonistDeparture
        local ok, reason, result = Service.Depart(record, "manual", {
            ownerKey = source.ownerPlayerKey,
            worldAgeHours = 12,
        })
        T.truthy(ok, reason)
        T.equal(reason, "colonist_departed", "manual conversion completes")
        T.falsy(record.recruited, "departed NPC is no longer recruited")
        T.equal(record.ownerUsername, nil, "departure clears username ownership")
        T.equal(record.ownerOnlineID, nil, "departure clears online ownership")
        T.equal(record.tacticalClass, "neutral",
            "departure returns the NPC to neutral tactical behavior")
        T.equal(source.memberIDs[record.id], nil,
            "departed NPC is removed from the player faction")
        T.equal(destination.memberIDs[record.id], true,
            "departed NPC belongs to exactly the new mobile faction")
        T.equal(destination.leaderNPCID, record.id,
            "departed NPC leads the mobile refugee faction")
        T.truthy(destination.mobile and destination.mobile.active,
            "departure creates mobile state")
        T.equal(imported, 1, "departure imports the mobile faction into abstract groups")
        T.equal(broadcasted, 1, "departure broadcasts the ownership transition")
        T.truthy(result.penalty and result.penalty.delta,
            "manual departure returns the reputation penalty audit")
        T.truthy(record.colonistDeparture
            and record.colonistDeparture.state == "completed",
            "departure persists a compact completion marker")
        T.truthy(dirty > 0, "conversion marks both faction and NPC state dirty")

        print("pnc_colonist_departure_conversion_smoke: ok")
    end)

    T.test("colonist_departure", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Config = { Relationships = {} },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_ColonistDeparturePolicy.lua"
        )

        local Policy = PNC.ColonistDeparturePolicy
        local baseline = Policy.Evaluate(-60, -60, {
            loyalty = 0,
            bravery = 0,
        })
        T.truthy(baseline.eligible,
            "baseline departure requires both relationship axes to cross")
        T.equal(baseline.approvalThreshold, -60,
            "baseline approval threshold is deliberately severe")
        T.equal(baseline.respectThreshold, -60,
            "baseline respect threshold is deliberately severe")
        T.falsy(Policy.Evaluate(-80, -20, {}).eligible,
            "one bad axis alone does not disband a colonist")

        local loyal = Policy.Evaluate(-70, -55, {
            loyalty = 1,
            bravery = 0,
        })
        T.equal(loyal.approvalThreshold, -75,
            "loyal personality tolerates a lower approval floor")
        T.falsy(loyal.eligible,
            "loyalty does not remove the respect requirement")

        local brave = Policy.Evaluate(-60, -52, {
            loyalty = 0,
            bravery = 1,
        })
        T.equal(brave.respectThreshold, -52,
            "bravery makes disrespect slightly less tolerable")
        T.truthy(brave.eligible,
            "personality-modified departure line remains visible and deterministic")
        T.truthy(brave.recoverable == false,
            "relationship remains in the departure hysteresis band")

        PNC.Core = {
            IsAuthority = function() return true end,
            LogInfo = function() end,
        }
        PNC.Const = {}
        PNC.FactionConstants = {
            NAME_MAX_LENGTH = 96,
            MOBILE_PATH_RANDOM = "random",
            MOBILE_CONTROL_AMBIENT = "ambient",
            MOBILE_ACTIVITY_STREET_ROAMING = "street_roaming",
            MOBILE_AMBIENT_DAY = "day",
            MOBILE_AMBIENT_ROAD = "road",
        }
        PNC.EntityRef = {
            IsPlayer = function(value)
                return string.sub(tostring(value or ""), 1, 7) == "player:"
            end,
        }
        local record = {
            id = "npc_departure",
            alive = true,
            recruited = true,
            x = 100,
            y = 100,
            z = 0,
            affiliation = { factionID = "faction_player" },
        }
        local faction = {
            id = "faction_player",
            ownerPlayerKey = "player:one:character",
            mobile = nil,
        }
        local dirty = 0
        PNC.Registry = {
            Data = { [record.id] = record },
            EnsureLoaded = function() end,
            MarkDirty = function() dirty = dirty + 1 end,
        }
        PNC.Factions = {
            Registry = { byID = { [faction.id] = faction } },
            Get = function(id) return id == faction.id and faction or nil end,
            IsMobileGroup = function(value)
                return value and value.mobile and value.mobile.active == true
            end,
        }
        PNC.Relationships = {
            Get = function()
                return { approval = -70, respect = -70 }
            end,
        }
        PNC.RelationshipGraph = {
            ResolveNPCPersonality = function() return {} end,
        }
        PNC.PlayerCharacters = {}
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Colonists/PNC_ColonistDepartureService.lua"
        )

        local Service = PNC.ColonistDeparture
        local departureCalls = 0
        Service.Depart = function(_, cause, options)
            departureCalls = departureCalls + 1
            T.equal(cause, "automatic", "automatic pump uses the automatic cause")
            T.equal(options.ownerKey, faction.ownerPlayerKey,
                "automatic pump attributes the faction owner")
            return true, "stubbed"
        end

        T.equal(Service.Pump(48, 1), 0,
            "first severe relationship evaluation is held by the confirmation edge")
        T.equal(record.colonistDeparture.belowThresholdChecks, 1,
            "first severe evaluation persists a compact pending marker")
        T.equal(Service.Pump(48.5, 1), 0,
            "one-hour debounce prevents duplicate checks")
        T.equal(Service.Pump(49, 1), 1,
            "second severe evaluation commits automatic departure")
        T.equal(departureCalls, 1,
            "automatic departure is idempotently budgeted")
        T.truthy(dirty > 0, "pending departure state is marked dirty")

        record.colonistDeparture = {
            state = "pending",
            eventID = "colonist_departure:npc_departure",
            belowThresholdChecks = 1,
            firstDetectedAt = 49,
            lastEvaluatedAt = 49,
        }
        PNC.Relationships.Get = function()
            return { approval = -20, respect = -20 }
        end
        T.equal(Service.Pump(50, 1), 0,
            "recovered relationships do not depart")
        T.equal(record.colonistDeparture, nil,
            "pending departure marker clears after recovery")

        print("pnc_colonist_departure_smoke: ok")
    end)

    T.test("colonist_selector_activity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        getItemNameFromFullType = function(fullType)
            return fullType == "Base.SmallmouthBass" and "Smallmouth Bass" or nil
        end

        local Presentation = T.load("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistActivityPresentation.lua")

        local work = Presentation.Current({
            name = "Worker", activity = "working",
            actionInformation = {
                kind = "work_order", operation = "CORPSE_HAUL",
                phase = "TRAVEL_TO_STATION",
            },
        })
        local idle = Presentation.Current({
            name = "Idle", activity = "working",
            actionInformation = {
                kind = "activity", activityId = "job:GuardAnchor",
                fallback = "Guard Anchor",
            },
        })
        local treatment = Presentation.Current({
            name = "Doctor", activity = "working",
            actionInformation = { kind = "treatment", phase = "bandaging" },
        })
        local dual = Presentation.Current({
            name = "Thirsty Alex", activity = "working",
            actionInformation = {
                kind = "activity", activityId = "facility:survival.drink.inventory",
                fallback = "Drinking", activityConsumptionMode = "dual",
            },
        })
        local fishing = Presentation.Current({
            name = "Fisher", activity = "working",
            actionInformation = {
                kind = "behavior", behaviorId = "Fishing:WORKING",
                orderKind = "fishing", phase = "WORKING", attemptIndex = 4,
                catches = 2, lastSuccess = true,
                lastCatchItemType = "Base.SmallmouthBass",
            },
        })

        T.contains(work, "CORPSE HAUL",
            "roster exposes the actual work operation")
        T.contains(work, "TRAVEL_TO_STATION",
            "roster exposes the actual work phase")
        T.contains(idle, "Idle (Guard Anchor)",
            "roster does not call a generic guard job working")
        T.contains(treatment, "MEDICAL CARE (bandaging)",
            "roster does not expose canonical treatment activity")
        T.equal(dual, "CONSUMING",
            "roster uses a neutral label for dual-purpose consumption")
        T.contains(fishing, "LAST CATCH: Smallmouth Bass x2",
            "roster exposes the latest remote fishing catch")
    end)
end)

return T.finish("presence_body.presence_body_alpha")
