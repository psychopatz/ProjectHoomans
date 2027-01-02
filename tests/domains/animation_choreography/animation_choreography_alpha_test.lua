-- Consolidated ProjectHoomans domain test suite: animation_choreography/animation_choreography_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("animation_choreography.animation_choreography_alpha", function()
    T.test("action_props", function()
        -- uses shared kernel T
        local actionPropsFile = T.path(
            "ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_ActionProps.lua")
        local clientActionPropsFile = T.path(
            "ProjectHoomans", "client", "PNC/ActionProps/PNC_ClientActionProps.lua")
        local bodyPresentationFile = T.path(
            "ProjectHoomans", "client",
            "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_BodyPresentation.lua")

        local created = {}
        local primary = { fullType = "Base.Knife" }
        local secondary = { fullType = "Base.Bandage" }
        local current = nil
        local resetCount = 0

        PNC = {
            Equipment = {
                CreateItem = function(fullType)
                    if fullType == "Base.Invalid" then
                        return nil, "invalid_full_type"
                    end
                    local item = {
                        fullType = fullType,
                        requiresBoth = fullType == "Base.HandAxe",
                    }
                    function item:getFullType() return self.fullType end
                    function item:getEatType()
                        if self.fullType == "Base.Apple" then return "Food" end
                        if self.fullType == "Base.Pot" then return "Pot" end
                        return nil
                    end
                    function item:isRequiresEquippedBothHands()
                        return self.requiresBoth
                    end
                    created[#created + 1] = item
                    return item, "test_item"
                end,
                Internal = {},
            },
        }
        Events = nil
        require = nil

        T.load(actionPropsFile)

        local function newJavaAction(owner)
            local action = {
                owner = owner,
                primary = nil,
                secondary = nil,
                overrideHandModels = false,
            }
            function action:setCustomRemoteTimedActionSync(value)
                self.customRemote = value
            end
            function action:setOverrideHandModelsObject(primaryItem, secondaryItem)
                self.primary = primaryItem
                self.secondary = secondaryItem
                self.overrideHandModels = true
                if owner.character.resetEquippedHandsModels then
                    owner.character:resetEquippedHandsModels()
                end
            end
            function action:getPrimaryHandItem() return self.primary end
            function action:getSecondaryHandItem() return self.secondary end
            function action:getMetaType() return "PNCActionPropHostAction" end
            function action:stopTimedActionAnim()
                self.stopTimedActionAnimCalled = true
                self.overrideHandModels = false
            end
            function action:forceStop() self.forceStopped = true end
            return action
        end

        ISBaseTimedAction = {
            derive = function(base, name)
                local class = { Type = name }
                setmetatable(class, { __index = base })
                return class
            end,
            new = function(self, character)
                local object = { character = character, maxTime = -1 }
                setmetatable(object, self)
                self.__index = self
                return object
            end,
            create = function(self)
                self.action = newJavaAction(self)
            end,
        }

        T.load(clientActionPropsFile)

        local body = {
            variables = {},
            modData = {},
        }
        function body:getCharacterActions()
            return {
                isEmpty = function() return current == nil end,
                get = function(_, index) return index == 0 and current or nil end,
                removeElement = function(_, action)
                    if current == action then current = nil end
                end,
            }
        end
        function body:StartAction(action) current = action end
        function body:resetEquippedHandsModels() resetCount = resetCount + 1 end
        function body:getPrimaryHandItem() return primary end
        function body:getSecondaryHandItem() return secondary end
        function body:setPrimaryHandItem(item) primary = item end
        function body:setSecondaryHandItem(item) secondary = item end

        local food = PNC.ActionProps.Resolve({
            actionInformation = {
                capability = "food.dine",
                activityItemID = "food-1",
                activityItemFullType = "Base.Apple",
            },
            visualState = {
                sceneId = "survival.eat.inventory",
                sceneStartedAt = 10,
            },
        })
        T.equal(food.source, "food", "food action-prop source")
        T.equal(food.primaryFullType, nil, "food does not force primary")
        T.equal(food.secondaryFullType, "Base.Apple",
            "food follows vanilla secondary action hand")
        T.equal(food.secondaryItemID, "food-1", "food item identity is retained")

        local ok, reason, state = PNC.ClientActionProps.Attach(body, food)
        T.truthy(ok, reason)
        T.equal(primary.fullType, "Base.Knife",
            "action prop does not mutate persistent primary")
        T.equal(secondary.fullType, "Base.Bandage",
            "action prop does not mutate persistent secondary")
        T.equal(state.hand, "secondary", "food host reports secondary hand")
        T.equal(state.javaAction:getPrimaryHandItem(), nil,
            "food host primary override is empty")
        T.equal(state.javaAction:getSecondaryHandItem().fullType, "Base.Apple",
            "food host secondary override contains the food")
        T.truthy(state.javaAction.overrideHandModels,
            "engine action override is enabled")
        T.truthy(state.javaAction.customRemote,
            "host action is excluded from remote timed-action sync")

        local createdCount = #created
        ok, reason, state = PNC.ClientActionProps.Attach(body, food)
        T.truthy(ok, reason)
        T.equal(#created, createdCount, "unchanged descriptor is latched")

        local drink = PNC.ActionProps.Resolve({
            actionInformation = {
                capability = "survival.drink.inventory",
                activityItemFullType = "Base.WaterBottle",
            },
            visualState = { sceneId = "survival.drink.inventory" },
        })
        T.equal(drink.secondaryFullType, "Base.WaterBottle",
            "drink uses the secondary action hand")

        ok, reason = PNC.ClientActionProps.Attach(body, drink)
        T.truthy(ok, reason)
        T.equal(primary.fullType, "Base.Knife",
            "changing action props still preserves persistent primary")
        T.equal(current:getSecondaryHandItem().fullType, "Base.WaterBottle",
            "drink replaces only the owned action override")

        local pot = PNC.ActionProps.Resolve({
            actionInformation = {
                capability = "food.dine",
                activityItemFullType = "Base.Pot",
            },
            visualState = { sceneId = "survival.eat.inventory" },
        })
        ok, reason, state = PNC.ClientActionProps.Attach(body, pot)
        T.truthy(ok, reason)
        T.equal(state.hand, "primary", "pot hand is resolved from the item rule")
        T.equal(state.javaAction:getPrimaryHandItem().fullType, "Base.Pot",
            "pot follows vanilla primary-hand special case")
        T.equal(state.javaAction:getSecondaryHandItem(), nil,
            "pot clears the secondary action hand")

        local lumber = PNC.ActionProps.Resolve({
            actionInformation = {
                operation = "LUMBER",
                activityItemFullType = "Base.HandAxe",
            },
            visualState = { sceneId = "lumber.chop", sceneStartedAt = 20 },
        })
        T.equal(lumber.primaryFullType, "Base.HandAxe",
            "lumber tool uses the primary action hand")
        T.equal(lumber.secondaryFullType, nil,
            "single-handed lumber tool does not invent a second item")
        ok, reason, state = PNC.ClientActionProps.Attach(body, lumber)
        T.truthy(ok, reason)
        T.equal(state.javaAction:getPrimaryHandItem().fullType, "Base.HandAxe",
            "lumber tool reaches the action primary hand")
        T.equal(state.javaAction:getSecondaryHandItem().fullType, "Base.HandAxe",
            "two-handed item metadata fills the secondary action hand")

        local fishing = PNC.ActionProps.Resolve({
            actionInformation = {
                job = "Fishing",
                orderKind = "fishing",
            },
            workPresentation = {
                held = true,
                itemID = "rod-1",
                fullType = "Base.FishingRod",
            },
            visualState = { sceneId = "fishing.cast", sceneStartedAt = 30 },
        })
        T.equal(fishing.primaryFullType, "Base.FishingRod",
            "fishing action prop uses the shared work lease tool")
        T.equal(fishing.primaryItemID, "rod-1",
            "fishing action prop preserves the leased tool identity")

        local workInput = PNC.ActionProps.Resolve({
            actionInformation = {
                operation = "CRAFT",
                capability = "farm.work",
                activityItemFullType = "Base.Plank",
            },
            visualState = { sceneId = "production.craft" },
        })
        T.equal(workInput, nil,
            "unverified work inputs are not mistaken for held action props")

        local medical = PNC.ActionProps.Resolve({
            actionInformation = { kind = "treatment", phase = "bandaging",
                activityItemFullType = "Base.Bandage" },
            treatmentState = { phase = "bandaging" },
        })
        T.equal(medical, nil, "bandaging keeps vanilla empty action hands")

        local detachedJavaAction = current
        ok, reason = PNC.ClientActionProps.Detach(body)
        T.truthy(ok, reason)
        T.equal(primary.fullType, "Base.Knife",
            "detaching action props leaves native equipment untouched")
        T.equal(secondary.fullType, "Base.Bandage",
            "detaching action props restores the underlying secondary")
        T.equal(current, nil, "owned host action is removed")
        T.truthy(resetCount > 0, "detaching refreshes hand models")
        T.truthy(detachedJavaAction.stopTimedActionAnimCalled,
            "detaching uses NPC-safe action animation teardown")

        current = {}
        ok, reason = PNC.ClientActionProps.Attach(body, food)
        T.falsy(ok, "an unrelated action is not replaced")
        T.equal(reason, "npc_busy_action", "busy action is reported")
        T.equal(current.owner, nil, "unrelated action remains current")
        current = nil

        PNC.ClientPresenceSync = { Internal = {} }
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Animation = {}
        PNC.Visuals = {}
        PNC.AnimationTrace = {}
        PNC.NPCVoice = {}
        T.load(bodyPresentationFile)
        local resolve = PNC.ClientPresenceSync.Internal.ResolveActionProps
        local resolved = resolve({
            actionInformation = {
                capability = "survival.drink.inventory",
                activityItemID = "bottle-1",
                activityItemFullType = "Base.WaterBottle",
            },
            visualState = { sceneId = "survival.drink.inventory" },
        })
        T.equal(resolved.secondaryFullType, "Base.WaterBottle",
            "body presentation uses the shared action-prop resolver")
    end)

    T.test("animation_debug_catalog", function()
        -- uses shared kernel T
        local CATALOG_FILE =
            T.path("ProjectHoomans", "client", "PNC/Debug/")
                .. "PNC_AnimationDebugCatalog.lua"

        PNC = {}
        T.load(CATALOG_FILE)

        local catalog = PNC.AnimationDebugCatalog
        T.truthy(catalog.generatedCount == 800, "catalog must include every valid zombie XML node")
        T.truthy(#catalog.entries == 800, "catalog entry count mismatch")
        T.truthy(catalog.stateCounts.hitreaction == 41, "nested hitreaction nodes missing")
        T.truthy(catalog.stateCounts.bumped == 216, "bumped node inventory mismatch")

        local attack
        local inheritedStagger
        local fenceStart
        local fenceEnd
        local sitChair
        local sitGround
        local sitGroundAction
        local sitGroundMaking
        local sitGroundRubHands
        local keys = {}
        for _, entry in ipairs(catalog.entries) do
            local key = entry.folder .. "/" .. entry.file
            T.truthy(not keys[key], "duplicate catalog entry: " .. key)
            keys[key] = true
            if entry.state == "bumped"
                and entry.file == "PNC_Anim_Attack2H2.xml"
            then
                attack = entry
            elseif entry.state == "staggerback"
                and entry.file == "PNC_Anim_small.xml"
            then
                inheritedStagger = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_ClimbFenceStart.xml"
            then
                fenceStart = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_ClimbFenceEnd.xml"
            then
                fenceEnd = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_SitChair.xml"
            then
                sitChair = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_Sit.xml"
            then
                sitGround = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_SitAction.xml"
            then
                sitGroundAction = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_SitMaking.xml"
            then
                sitGroundMaking = entry
            elseif entry.state == "bumped"
                and entry.file == "PNC_Anim_SitRubHands.xml"
            then
                sitGroundRubHands = entry
            end
        end

        T.truthy(attack, "Attack2H2 XML node missing")
        T.truthy(attack.node == "PNC_Anim_Attack2H2", "Attack2H2 node name mismatch")
        T.truthy(attack.anim == "Bob_AttackBat01_HitB", "Attack2H2 clip mismatch")
        T.truthy(attack.playable == true, "Attack2H2 must be playable")
        T.truthy(attack.conditions[2].name == "BumpType", "Attack2H2 selector missing")
        T.truthy(
            attack.conditions[2].value == "PNC_Legacy_Attack2H2",
            "Attack2H2 selector is not isolated from the canonical PNC graph"
        )

        T.truthy(inheritedStagger, "derived stagger node missing")
        T.truthy(
            inheritedStagger.conditions[2].name == "hitforce",
            "x_extends condition name was not inherited by array index"
        )
        T.truthy(
            inheritedStagger.conditions[2].kind == "LESS",
            "derived condition type did not override its parent"
        )
        T.truthy(
            inheritedStagger.conditions[2].value == "0.0",
            "x_extends numeric condition value was not inherited"
        )
        T.truthy(fenceStart and fenceEnd, "split fence animation nodes missing")
        T.truthy(
            fenceStart.anim == "Bob_VaultOver_Start",
            "fence raise clip mismatch"
        )
        T.truthy(
            fenceStart.events[1].parameter == "PNCTraversalPhase=transfer",
            "fence raise does not hand off to crossing phase"
        )
        T.truthy(
            fenceEnd.anim == "Bob_VaultOver_End",
            "fence landing clip mismatch"
        )
        T.truthy(sitChair, "chair seating animation node missing")
        T.truthy(sitChair.anim == "Bob_SatChair",
            "chair seating must use the vanilla chair pose")
        T.truthy(sitChair.looped == true,
            "chair seating pose must remain looped")

        for _, entry in ipairs({
            sitGround,
            sitGroundAction,
            sitGroundMaking,
            sitGroundRubHands,
        }) do
            T.truthy(entry, "ground seating animation node missing")
            T.equal(entry.transitionCount, 3,
                "ground seating variants need seated handoff transitions")
            T.equal(#entry.events, 0,
                "ground seating loops must not finish the bump at clip end")
        end

        local suicideExpected = {
            ["bumped/PNC_Anim_SuicideHandgun.xml"] = "Bob_Suicide_Handgun",
            ["bumped/PNC_Anim_SuicideHandgun02.xml"] = "Bob_Suicide_Handgun02",
            ["bumped/PNC_Anim_SuicideHandgun03.xml"] = "Bob_Suicide_Handgun03",
            ["bumped/PNC_Anim_SuicideRifle.xml"] = "Bob_Suicide_Rifle",
        }
        for key, expectedAnim in pairs(suicideExpected) do
            local found
            for _, entry in ipairs(catalog.entries) do
                if (entry.folder .. "/" .. entry.file) == key then
                    found = entry
                    break
                end
            end
            T.truthy(found, "suicide NPC catalog entry missing: " .. key)
            T.equal(found.anim, expectedAnim, "suicide NPC clip mismatch: " .. key)
            T.truthy(found.playable == true, "suicide NPC entry must be playable: " .. key)
        end
    end)

    T.test("animation_debug_player", function()
        -- uses shared kernel T
        local PLAYER_ROOT = T.path("ProjectHoomans", "client", "PNC/Debug/")
        local PLAYER_FILE = PLAYER_ROOT .. "PNC_AnimationDebugPlayer.lua"
        local CONDITIONS_FILE =
            PLAYER_ROOT .. "PNC_AnimationDebugPlayer_Conditions.lua"
        local TRACK_FILE =
            PLAYER_ROOT .. "PNC_AnimationDebugPlayer_Track.lua"
        local EQUIPMENT_FILE =
            PLAYER_ROOT .. "PNC_AnimationDebugPlayer_Equipment.lua"
        local PLAYBACK_FILE =
            PLAYER_ROOT .. "PNC_AnimationDebugPlayer_Playback.lua"
        local RUNTIME_FILE =
            PLAYER_ROOT .. "PNC_AnimationDebugPlayer_Runtime.lua"

        local now = 1000
        local pipelineCalls = {}
        local finishCalls = 0
        local traceEvents = {}
        local state = {
            variables = {
                PNCActor = true,
                BumpType = "before",
            },
            useless = true,
            raw = nil,
            advancedState = "idle",
            targetSeenTime = 3.0,
            hitForce = 0,
            modData = { PNC_UUID = "npc-1" },
        }

        PNC = {
            Core = {
                Now = function() return now end,
            },
            AnimationDebugCatalog = {
                entries = {},
                stateCounts = {},
            },
            Animation = {
                PlayBump = function(_, _, bumpType, options)
                    pipelineCalls[#pipelineCalls + 1] = {
                        bumpType = bumpType,
                        keepManagedUseless = options
                            and options.keepManagedUseless
                            or nil,
                        nonCombat = options and options.nonCombat or nil,
                        sceneId = options and options.sceneId or nil,
                    }
                    return true, "bump_type_setter"
                end,
                FinishBump = function()
                    finishCalls = finishCalls + 1
                end,
                PumpBumpRelease = function() return false end,
            },
            AnimationTrace = {
                Sample = function(_, event)
                    traceEvents[#traceEvents + 1] = event
                end,
                DumpBody = function() end,
            },
        }

        local strictJavaAnimator = setmetatable({}, {
            __index = function(_, key)
                error("attempted index: " .. tostring(key)
                    .. " of non-table: AdvancedAnimator")
            end,
        })

        local body = {
            getModData = function() return state.modData end,
            isDead = function() return false end,
            isUseless = function() return state.useless end,
            setUseless = function(_, value) state.useless = value end,
            getVariableString = function(_, name)
                return tostring(state.variables[name] or "")
            end,
            getVariableBoolean = function(_, name)
                return state.variables[name] == true
            end,
            getVariableFloat = function(_, name)
                return tonumber(state.variables[name]) or 0
            end,
            setVariable = function(_, name, value)
                T.truthy(
                    name ~= "targetSeenTime" and name ~= "hitforce",
                    "callback-backed selector was written through setVariable"
                )
                state.variables[name] = value
            end,
            SetVariable = function(_, name, value)
                state.variables[name] = value
            end,
            clearVariable = function(_, name)
                state.variables[name] = nil
            end,
            getAdvancedAnimator = function() return strictJavaAnimator end,
            getTargetSeenTime = function() return state.targetSeenTime end,
            setTargetSeenTime = function(_, value)
                state.targetSeenTime = value
            end,
            getHitForce = function() return state.hitForce end,
            setHitForce = function(_, value) state.hitForce = value end,
            PlayAnimUnlooped = function(_, clip)
                state.raw = clip
            end,
            reportEvent = function(_, event)
                state.reported = event
            end,
            getCurrentActionContextStateName = function() return "idle" end,
            getPreviousActionContextStateName = function() return "walktoward" end,
            getAnimationStateName = function() return state.advancedState end,
            getBumpType = function()
                return tostring(state.variables.BumpType or "")
            end,
            dbgGetAnimTrackName = function() return "Bob_TestTrack" end,
            dbgGetAnimTrackTime = function() return 0.25 end,
            dbgGetAnimTrackWeight = function() return 1.0 end,
        }

        local originalRequire = require
        require = function(name)
            if name == "PNC/Debug/PNC_AnimationDebugPlayer_Conditions" then
                T.load(CONDITIONS_FILE)
            elseif name == "PNC/Debug/PNC_AnimationDebugPlayer_Track" then
                T.load(TRACK_FILE)
            elseif name == "PNC/Debug/PNC_AnimationDebugPlayer_Equipment" then
                T.load(EQUIPMENT_FILE)
            elseif name == "PNC/Debug/PNC_AnimationDebugPlayer_Playback" then
                T.load(PLAYBACK_FILE)
            elseif name == "PNC/Debug/PNC_AnimationDebugPlayer_Runtime" then
                T.load(RUNTIME_FILE)
            elseif name == "PsychopatzCore/Runtime/PC_RuntimeRole" then
                return T.load("PsychopatzCore", "shared", "PsychopatzCore/Runtime/PC_RuntimeRole.lua")
            end
            return true
        end
        T.load(PLAYER_FILE)
        require = originalRequire

        local player = PNC.AnimationDebugPlayer
        local xmlEntry = {
            state = "idle",
            folder = "idle",
            file = "PNC_DebugIdle.xml",
            node = "PNC_DebugIdle",
            anim = "Bob_Idle",
            speed = 1.0,
            looped = false,
            playable = true,
            conditions = {
                { name = "PNCActor", kind = "BOOL", value = "true" },
                { name = "DebugSelector", kind = "STRING", value = "chosen" },
                { name = "hitforce", kind = "GTR", value = "1.0" },
                { name = "targetSeenTime", kind = "LESS", value = "0.5" },
                { name = "bHasTarget", kind = "BOOL", value = "true" },
            },
        }
        local entry = {
            state = "bumped",
            folder = "bumped",
            file = "PNC_Anim_Attack2H2.xml",
            node = "PNC_Anim_Attack2H2",
            anim = "Bob_AttackBat01_HitB",
            speed = 0.9,
            looped = false,
            playable = true,
            conditions = {
                { name = "PNCActor", kind = "BOOL", value = "true" },
                {
                    name = "BumpType",
                    kind = "STRING",
                    value = "PNC_Legacy_Attack2H2",
                },
                { name = "hitforce", kind = "GTR", value = "1.0" },
            },
        }

        local ok, reason = player.PlayXML(xmlEntry, "npc-1", body)
        T.truthy(
            ok and reason == "xml_selectors_clip_started",
            "XML preview did not start"
        )
        T.truthy(state.raw == "Bob_Idle", "XML clip was not started")
        T.truthy(state.variables.DebugSelector == "chosen", "XML selector was not applied")
        T.truthy(state.hitForce == 1.01, "GTR selector value was not satisfied")
        T.truthy(
            state.targetSeenTime == 0.49,
            "targetSeenTime adapter did not satisfy LESS selector"
        )
        T.truthy(
            state.variables.bHasTarget == nil,
            "read-only derived selector was written"
        )
        T.truthy(
            player.active.skippedSelectors[1] == "bHasTarget",
            "read-only selector was not reported"
        )
        T.truthy(state.useless == false, "preview body must be engine-active")
        T.truthy(player.IsPreviewing(body), "preview body ownership missing")
        T.truthy(traceEvents[#traceEvents] == "debug_xml_play", "XML trace stage missing")

        player.Stop("test_xml_stop")
        T.truthy(state.variables.DebugSelector == "", "selector was not restored")
        T.truthy(state.hitForce == 0, "numeric selector was not restored")
        T.truthy(state.targetSeenTime == 3.0, "callback selector was not restored")
        T.truthy(state.useless == true, "managed useless state was not restored")
        T.truthy(not player.IsPreviewing(body), "preview ownership survived stop")

        ok, reason = player.PlayPipeline(entry, "npc-1", body)
        T.truthy(ok and reason == "bump_type_setter", "pipeline preview failed")
        T.truthy(#pipelineCalls == 1, "PNC bump pipeline was not called")
        T.truthy(
            pipelineCalls[1].bumpType == "PNC_Legacy_Attack2H2",
            "wrong pipeline BumpType"
        )
        T.truthy(
            pipelineCalls[1].keepManagedUseless == nil,
            "debug pipeline must preserve the SP/MP body-mode contract"
        )
        ok, reason = player.PlayPipeline(entry, "npc-1", body, nil, {
            sceneId = "ChoreographyPreview:npc-1",
            nonCombat = true,
        })
        T.truthy(ok and reason == "bump_type_setter",
            "debug pipeline did not accept Puppet Opera preview options")
        T.equal(pipelineCalls[2].sceneId, "ChoreographyPreview:npc-1",
            "Puppet Opera preview scene identity was not forwarded")
        T.truthy(pipelineCalls[2].nonCombat == true,
            "Puppet Opera preview did not mark the bump non-combat")
        player.Finish()
        T.truthy(finishCalls == 2, "pipeline finish was not signalled")
        player.Stop("test_pipeline_stop")
        T.truthy(finishCalls == 3, "stop did not finish active pipeline")

        ok, reason = player.PlayRaw(entry, "npc-1", body)
        T.truthy(ok and reason == "raw_clip_started", "raw preview failed")
        T.truthy(state.raw == entry.anim, "wrong raw animation clip")
        T.truthy(
            state.variables.BumpType == "before",
            "raw clip mode unexpectedly applied XML selectors"
        )
        local runtime = player.Runtime()
        T.truthy(runtime.track == "Bob_TestTrack", "runtime track inspection failed")
        T.truthy(runtime.trackTime == 0.25, "runtime track time inspection failed")
        T.truthy(
            runtime.advancedState == "not Lua-exposed",
            "runtime must not index strict AdvancedAnimator userdata"
        )
        player.Stop("done")

        -- Build 42 model playback uses AnimationPlayer tracks. Verify the debugger
        -- owns a native track and freezes its final frame instead of relying on the
        -- legacy PlayAnim* stubs.
        local nativeTrack = {
            time = 0,
            duration = 1.25,
            isPlaying = true,
        }
        function nativeTrack:getDuration() return self.duration end
        function nativeTrack:getCurrentTimeValue() return self.time end
        function nativeTrack:setCurrentTimeValue(value) self.time = value end
        function nativeTrack:setPreviousTimeValue(value) self.previous = value end
        function nativeTrack:isFinished() return self.time >= self.duration end
        function nativeTrack:setBlendWeight(value) self.blendWeight = value end
        function nativeTrack:setSpeedDelta(value) self.speed = value end
        function nativeTrack:reset() self.currentClip = nil end
        local nativeMultiTrack = {}
        function nativeMultiTrack:removeTrack(track)
            self.removed = track
        end
        local nativePlayer = {}
        function nativePlayer:play(clip, looped)
            self.clip = clip
            self.looped = looped
            return nativeTrack
        end
        function nativePlayer:getMultiTrack() return nativeMultiTrack end
        local nativeBody = {}
        for key, value in pairs(body) do nativeBody[key] = value end
        nativeBody.getModData = function() return { PNC_UUID = "npc-1" } end
        nativeBody.getAnimationPlayer = function() return nativePlayer end

        player.SetHoldPose(true)
        ok, reason = player.PlayRaw(entry, "npc-1", nativeBody)
        T.truthy(ok and reason == "raw_clip_started", "native raw preview failed")
        T.equal(nativePlayer.clip, entry.anim, "native track received selected clip")
        T.equal(nativeTrack.blendWeight, 1.0, "native track was given visible blend weight")
        T.equal(nativeTrack.speed, entry.speed, "native track received clip speed")
        nativeTrack.time = nativeTrack.duration
        player.Maintain(nativeBody, now)
        T.equal(nativeTrack.time, nativeTrack.duration, "held track moved to final frame")
        T.equal(nativeTrack.isPlaying, false, "held track stopped advancing")
        T.truthy(player.active.poseHeld, "native pose hold state was not recorded")
        runtime = player.Runtime()
        T.equal(runtime.trackSource, "AnimationPlayer.play", "native track source missing")
        T.equal(runtime.trackDuration, nativeTrack.duration, "native track duration missing")
        player.Stop("native_done")
        T.equal(nativeMultiTrack.removed, nativeTrack, "owned native track was removed")

        local originalPrimary = { id = "original_primary" }
        local originalSecondary = { id = "original_secondary" }
        local heldPrimary = originalPrimary
        local heldSecondary = originalSecondary
        local rangedItem = { fullType = "Base.Pistol" }
        function rangedItem:getFullType() return self.fullType end
        function rangedItem:isRanged() return true end
        function nativeBody:getPrimaryHandItem() return heldPrimary end
        function nativeBody:getSecondaryHandItem() return heldSecondary end
        function nativeBody:setPrimaryHandItem(item) heldPrimary = item end
        function nativeBody:setSecondaryHandItem(item) heldSecondary = item end
        function nativeBody:getInventory()
            return {
                getItems = function()
                    return {
                        size = function() return 1 end,
                        get = function(_, index) return index == 0 and rangedItem or nil end,
                    }
                end,
            }
        end
        state.variables.PNCPrimary = "original.primary"
        state.variables.PNCSecondary = "original.secondary"
        state.variables.PNCPrimaryType = "onehanded"
        ok, reason = player.PlayRaw(entry, "npc-1", nativeBody)
        T.truthy(ok, "native preview did not restart for equipment test")
        ok, reason = player.ToggleRangedWeapon()
        T.truthy(ok and reason == "temporary_inventory_item", "temporary ranged equip failed")
        T.equal(heldPrimary, rangedItem, "temporary ranged weapon was equipped")
        T.equal(state.variables.PNCPrimaryType, "handgun", "ranged selector type was applied")
        T.truthy(player.IsRangedOverrideActive(), "ranged override was not recorded")
        ok, reason = player.PlayRaw(entry, "npc-1", nativeBody)
        T.truthy(ok, "native preview did not replay with ranged override")
        T.equal(heldPrimary, rangedItem,
            "ranged override was not preserved while replacing the clip")
        T.truthy(player.IsRangedOverrideActive(),
            "ranged override was lost while replacing the clip")
        player.Stop("equipment_done")
        T.equal(heldPrimary, originalPrimary, "temporary primary hand was restored")
        T.equal(heldSecondary, originalSecondary, "temporary secondary hand was restored")
        T.equal(state.variables.PNCPrimary, "original.primary", "primary selector was restored")
        T.equal(state.variables.PNCPrimaryType, "onehanded", "primary type selector was restored")
    end)

    T.test("animation_driver_unification", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local playedBumps = {}
        local finishedCount = 0
        local bumpActive = true

        PNC = {
            Core = { Now = function() return 1000 end },
            Animation = {
                PlayBump = function(body, _, bump)
                    playedBumps[#playedBumps + 1] = bump
                    body:getModData().PNC_BumpRequestedType = bump
                    return true
                end,
                ResolveBumpType = function(bump) return bump end,
                IsBumpActionActive = function() return bumpActive end,
                FinishBump = function() finishedCount = finishedCount + 1 end,
            },
            Choreography = {
                Telemetry = {},
            },
        }

        local Driver = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationDriver.lua")
        local Scenes = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes.lua")
        local Packs = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationPacks.lua")
        local OperaAnim = T.load("ProjectHoomans", "server",
            "PNC/Choreography/PNC_Choreography_NPCAnimationAdapter.lua")

        local modData = {}
        local body = {
            getModData = function() return modData end,
            getVariableBoolean = function() return not bumpActive end,
        }
        local record = { id = "npc-1", runtime = {} }

        -- 1. Ownership isolation between two callers on the same body.
        local ok1 = Driver.Start(body, record, {
            ownerToken = "scene:sit",
            bump = "Sit_Clip",
        })
        T.equal(ok1, true, "first owner starts bump via AnimationDriver")
        T.equal(Driver.IsOwnedBy(body, "scene:sit"), true, "body owned by scene:sit")

        local ok2, err2 = Driver.Start(body, record, {
            ownerToken = "opera:sess1",
            bump = "Opera_Wave",
        })
        T.equal(ok2, false, "second owner rejected without forceTakeover")
        T.equal(err2, "anim_driver_owned_by_other", "ownership conflict reported")

        -- 2. Observe playing -> finished, then Stop releases ownership cleanly.
        local obs1, state1 = Driver.Observe(body, "scene:sit", {
            startedAt = 1000, durationMs = 500, now = 1100,
        })
        T.equal(obs1, true, "observe succeeds while owned")
        T.equal(state1, "playing", "active bump reports playing")

        bumpActive = false
        local obs2, state2 = Driver.Observe(body, "scene:sit", {
            startedAt = 1000, durationMs = 500, now = 1600,
        })
        T.equal(obs2, true, "observe succeeds on completion")
        T.equal(state2, "finished", "finished bump reports finished")

        T.equal(Driver.Stop(body, record, "scene:sit"), true, "owner stops cleanly")
        T.equal(Driver.GetOwner(body), nil, "ownership marker cleared on stop")
        T.equal(finishedCount, 1, "FinishBump invoked on stop")

        -- 3. Choreography beat referencing a sceneId inherits AnimationPacks overrides!
        Scenes.Register("ambient.roam.eat", { bump = "Base_Eat", durationMs = 1500 })
        Packs.RegisterPack("apple_pack", {
            priority = 100,
            scenes = {
                ["ambient.roam.eat"] = {
                    mode = "replace",
                    bumpType = "Pack_EatApple",
                    props = { primary = "Base.Apple" },
                },
            },
        })

        local session = { sessionId = "sess-42", revision = 1, beatStartedAt = 1000 }
        local actor = { body = body, record = record }
        local beat = { durationMs = 1500, npc = { sceneId = "ambient.roam.eat" } }

        local okOpera, operaReason = OperaAnim.Start(session, actor, beat)
        T.equal(okOpera, true, "Choreography starts beat referencing registered sceneId")
        T.equal(operaReason, "npc_animation_started", "opera start reason preserved")
        T.equal(playedBumps[#playedBumps], "Pack_EatApple",
            "Choreography plays the modder AnimationPack's overridden bump")
        T.equal(Driver.IsOwnedBy(body, "opera:sess-42"), true,
            "AnimationDriver tracks Choreography ownership token")

        -- 4. Primitive anim_vars animations can be registered and played directly on
        --    AnimationScenes too (with hand props)!
        local okPrim, primDef = Scenes.Register("primitive.drink_apple", {
            route = "anim_vars",
            animVars = { action = "Drink", anim = "DrinkBottle" },
            durationMs = 1200,
            props = { primary = "Base.Apple" },
        })
        T.equal(okPrim, true, "primitive anim_vars scene registers on AnimationScenes")
        T.equal(primDef.steps[1].route, "anim_vars",
            "step preserves route='anim_vars' without requiring a bump")
        T.equal(primDef.steps[1].props.primary, "Base.Apple",
            "primitive anim_vars scene preserves hand props")

        local okStartPrim, primReason = Driver.Start(body, record, {
            ownerToken = "scene:primitive.drink_apple",
            forceTakeover = true,
            route = primDef.steps[1].route,
            track = primDef.steps[1].animVars,
        })
        T.equal(okStartPrim, true, "AnimationDriver starts primitive anim_vars scene")
        T.equal(primReason, "anim_vars_started", "anim_vars route executed cleanly")
    end)

    T.test("animation_native_ownership", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local movingWrites = 0
        local variables = {}

        PNC = {
            Core = { Now = function() return 1000 end },
            Animation = {
                Internal = {
                    applyBumpLeaseBodyMode = function() end,
                    resolveProfile = function()
                        return {
                            moveAnim = "Walk",
                            walkType = "",
                            engineWalkType = "",
                            animSpeed = 1.0,
                            isRunning = false,
                            isCrawling = false,
                        }
                    end,
                    setPNCStateVars = function() end,
                    setLocomotionVars = function(_, _, moving)
                        movingWrites = movingWrites + 1
                        variables.PNCMoving = moving
                    end,
                    applyWalkType = function() end,
                    getActionStateName = function() return "idle" end,
                    setManagedUseless = function() end,
                },
                IsBumpActionActive = function() return false end,
            },
            LiveBodyControl = {
                SyncLocomotionState = function() end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_Animation/PNC_Animation_NativeLocomotion.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_Animation/PNC_Animation_LiveSetup.lua")

        local body = {
            setVariable = function(_, name, value) variables[name] = value end,
            isMoving = function() return false end,
            setMoving = function(_, value)
                movingWrites = movingWrites + 1
                variables.isMoving = value
            end,
            setRunning = function() end,
        }
        local navigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        local record = { runtime = { localNavigation = navigation } }

        T.truthy(PNC.Animation.IsNativeLocomotionOwner(record),
            "engine path reports native locomotion ownership")
        T.falsy(PNC.Animation.Apply(body, record, "Walk", nil, true),
            "generic animation yields to native locomotion")
        T.equal(movingWrites, 0,
            "generic animation does not write moving state during native pathing")
        T.falsy(variables.PNCMoving,
            "native style keeps PNC movement false without physical progress")

        navigation.nativeActive = false
        T.truthy(PNC.Animation.Apply(body, record, "Walk", nil, true),
            "generic animation resumes after native ownership ends")
        T.truthy(movingWrites > 0,
            "scripted locomotion writes movement after native ownership ends")
        T.truthy(variables.PNCMoving,
            "scripted locomotion publishes movement after native ownership ends")
    end)

    T.test("animation_packs_and_props", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        PNC = {
            Core = { Now = function() return 1000 end },
            Animation = {},
        }

        local Scenes = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes.lua")
        local ActionProps = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_ActionProps.lua")
        local Packs = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationPacks.lua")

        -- Register a base ProjectHoomans scene.
        local okBase = Scenes.Register("ambient.roam.eat", {
            bump = "Base_Eat",
            durationMs = 2000,
        })
        T.equal(okBase, true, "base scene registers")

        -- 1. Modder Pack A replaces ambient.roam.eat with custom bump + dual-hand props
        --    and adds a conditional rifle walk stance + a pool variation.
        local okPackA = Packs.RegisterPack("pack_tactical", {
            priority = 100,
            locomotion = {
                walk = {
                    {
                        when = { weaponClass = "rifle" },
                        vars = { walkType = "TacticalWalk", animSpeed = 1.05 },
                    },
                },
            },
            scenes = {
                ["ambient.roam.eat"] = {
                    mode = "replace",
                    steps = {
                        {
                            id = "bite",
                            bumpType = "Tactical_EatApple",
                            durationMs = 2500,
                            props = {
                                primaryFrom = "action_item",
                                fallbackPrimary = "Base.Apple",
                                secondary = "Base.Knife",
                                equipmentMode = "holster_weapon",
                            },
                        },
                    },
                },
                ["combat.melee.slash_alt"] = {
                    mode = "add_to_pool",
                    pool = "combat.melee.onehand",
                    weight = 30,
                    bumpType = "Tactical_Slash02",
                },
            },
        })
        T.equal(okPackA, true, "modder pack A registers cleanly")
        T.equal(Scenes.Get("ambient.roam.eat").bump, "Tactical_EatApple",
            "pack A replaces base scene bump")
        T.truthy(Scenes.Pools["combat.melee.onehand"]
            and #Scenes.Pools["combat.melee.onehand"] == 1,
            "add_to_pool adds variation to weighted pool")

        -- 2. Data-driven ActionProps resolves fallback apple + secondary knife,
        --    and prefers actual action item (banana) when present.
        local propFallback = ActionProps.Resolve({
            visualState = {
                sceneId = "ambient.roam.eat",
                sceneStepId = "bite",
                sceneRevision = 10,
            },
            actionInformation = {},
        })
        T.truthy(propFallback, "ActionProps resolves declared step props")
        T.equal(propFallback.primaryFullType, "Base.Apple",
            "fallbackPrimary supplies Base.Apple when no action item is set")
        T.equal(propFallback.secondaryFullType, "Base.Knife",
            "secondary hand prop supplies Base.Knife")
        T.equal(propFallback.hand, "both", "dual-hand descriptor sets hand='both'")
        T.equal(propFallback.equipmentMode, "holster_weapon",
            "equipmentMode is preserved on prop descriptor")

        local propDynamic = ActionProps.Resolve({
            visualState = {
                sceneId = "ambient.roam.eat",
                sceneStepId = "bite",
                sceneRevision = 11,
            },
            actionInformation = {
                activityItemFullType = "Base.Banana",
                activityItemID = 99,
            },
        })
        T.equal(propDynamic.primaryFullType, "Base.Banana",
            "primaryFrom='action_item' uses actual NPC inventory food item")
        T.equal(propDynamic.primaryItemID, 99, "action item ID is preserved")

        -- 3. Higher-priority Pack B overrides Pack A; unregistering rolls back cleanly.
        Packs.RegisterPack("pack_override", {
            priority = 200,
            scenes = {
                ["ambient.roam.eat"] = {
                    mode = "replace",
                    bumpType = "Override_Eat",
                },
            },
        })
        T.equal(Scenes.Get("ambient.roam.eat").bump, "Override_Eat",
            "higher priority pack wins")
        Packs.UnregisterPack("pack_override")
        T.equal(Scenes.Get("ambient.roam.eat").bump, "Tactical_EatApple",
            "unregistering pack B restores pack A")
        Packs.UnregisterPack("pack_tactical")
        T.equal(Scenes.Get("ambient.roam.eat").bump, "Base_Eat",
            "unregistering pack A restores original base ProjectHoomans scene")
        T.equal(Scenes.Get("combat.melee.slash_alt"), nil,
            "pack-only pool variation is removed on unregister")

        -- 4. Conditional locomotion profile resolution.
        Packs.RegisterPack("pack_loco", {
            priority = 100,
            locomotion = {
                walk = {
                    {
                        when = { weaponClass = "rifle" },
                        vars = { walkType = "TacticalWalk", animSpeed = 1.05 },
                    },
                },
            },
        })
        local rifleWalk = Packs.ResolveLocomotion("walk", { weaponClass = "rifle" })
        T.truthy(rifleWalk, "conditional rifle walk matches rifle context")
        T.equal(rifleWalk.walkType, "TacticalWalk", "tactical walkType applied")
        T.equal(Packs.ResolveLocomotion("walk", { weaponClass = "pistol" }), nil,
            "non-matching weaponClass falls back to base locomotion")

        -- 5. Direct visualState prop override (for Choreography beats).
        local operaProp = ActionProps.Resolve({
            visualState = {
                propPrimary = "Base.Apple",
                propSecondary = "Base.WaterBottleFull",
                sceneRevision = 42,
            },
        })
        T.truthy(operaProp, "Choreography visual prop override resolves directly")
        T.equal(operaProp.primaryFullType, "Base.Apple", "opera primary prop set")
        T.equal(operaProp.secondaryFullType, "Base.WaterBottleFull",
            "opera secondary prop set")
    end)

    T.test("animation_scene_debug", function()
        -- uses shared kernel T
        local SHARED_ROOT =
            T.path("ProjectHoomans", "shared", "")
        local CLIENT_ROOT =
            T.path("ProjectHoomans", "client", "")
        local SCENES = SHARED_ROOT
            .. "PNC/Core/Visuals/PNC_AnimationScenes.lua"
        local DEFINITIONS = SHARED_ROOT
            .. "PNC/Core/Visuals/PNC_AnimationSceneDefinitions.lua"
        local DEBUG_CONTROLLER = SHARED_ROOT
            .. "PNC/Core/Debug/PNC_AnimationSceneDebug.lua"
        local DEBUG_MODEL = CLIENT_ROOT
            .. "PNC/Debug/PNC_AnimationSceneDebugModel.lua"

        local now = 1000
        local played = {}
        local finished = 0

        ZombRand = function()
            return 0
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ANIMATION_IDLE_SCENE_MIN_MS = 8000,
                ANIMATION_IDLE_SCENE_JITTER_MS = 12000,
            },
            Core = {
                Now = function() return now end,
            },
            Animation = {
                PlayBump = function(_, _, bump, options)
                    played[#played + 1] = {
                        bump = bump,
                        options = options,
                    }
                end,
                MaintainBump = function() end,
                FinishBump = function()
                    finished = finished + 1
                end,
            },
            BehaviorMoveIntent = {
                Hold = function() end,
            },
            Network = {
                ClientState = {
                    snapshots = {},
                },
            },
        }

        T.load(SCENES)
        T.load(DEFINITIONS)
        T.load(DEBUG_CONTROLLER)
        T.load(DEBUG_MODEL)

        local body = {
            getModData = function()
                return {}
            end,
        }
        local record = {
            id = "scene_debug_npc",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = {},
        }

        local started, state =
            PNC.AnimationSceneDebug.StartPoolCycle(
                record,
                body,
                "idle",
                {
                    now = now,
                    gapMs = 500,
                }
            )
        T.truthy(started == true, "idle debug cycle did not start")
        T.truthy(state.pool == "idle", "debug cycle lost pool")
        T.truthy(record.runtime.animationScene
                and record.runtime.animationScene.id
                    == "idle.ambient",
            "debug cycle did not immediately play the composite idle scene")
        local idleSequence = record.runtime.animationScene
        local firstPlaybackRevision = idleSequence.playbackRevision
        now = idleSequence.finishAt
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(record.runtime.animationScene == idleSequence
                and idleSequence.bump == nil,
            "scene lab cycle did not preserve the sequence during its gap")
        now = idleSequence.nextStepAt
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(idleSequence.playbackRevision
                == firstPlaybackRevision + 1,
            "scene lab cycle did not advance the primitive queue")

        local snapshot =
            PNC.AnimationSceneDebug.BuildSnapshot(record)
        T.truthy(snapshot.active == true
                and snapshot.completedCount == 0,
            "debug controller snapshot omitted live cycle state")

        local stopped = PNC.AnimationSceneDebug.Stop(
            record,
            body,
            "smoke_stop"
        )
        T.truthy(stopped == true, "debug cycle did not stop")
        T.truthy(record.runtime.animationSceneDebug == nil,
            "debug cycle state survived stop")
        T.truthy(record.runtime.animationScene == nil,
            "debug scene survived stop")
        T.truthy(finished >= 2,
            "debug stop did not release active animation")

        started = PNC.AnimationSceneDebug.Play(
            record,
            body,
            "social.surrender",
            { now = now }
        )
        T.truthy(started == true, "manual surrender test did not start")
        T.truthy(record.runtime.animationScene.id
                == "social.surrender",
            "manual scene debug selected wrong scene")

        PNC.AnimationScenes.Register("addon.wave", {
            label = "Addon Wave",
            description = "Registered after the debug UI loaded.",
            category = "social",
            pool = "greeting",
            weight = 4,
            bump = "WaveHi",
            durationMs = 1200,
        })

        local groups =
            PNC.AnimationSceneDebugModel.GetGroups()
        local greetingPool = false
        for _, group in ipairs(groups) do
            if group.key == "pool:greeting" then
                greetingPool = true
            end
        end
        T.truthy(greetingPool,
            "debug model did not discover a newly registered pool")

        local addonScenes =
            PNC.AnimationSceneDebugModel.GetScenes(
                "addon wave",
                {
                    kind = "pool",
                    value = "greeting",
                }
            )
        T.truthy(#addonScenes == 1
                and addonScenes[1].id == "addon.wave",
            "registry-driven scene filtering failed")

        PNC.Network.ClientState.snapshots.scene_debug_npc = {
            visualState = {
                sceneActive = true,
                sceneId = "social.surrender",
                sceneBump = "Surrender",
                sceneRevision = 7,
                sceneRepeatMode = "loop",
                sceneDebug = {
                    active = true,
                    pool = "idle",
                    completedCount = 3,
                },
            },
        }
        local clientRuntime =
            PNC.AnimationSceneDebugModel.GetRuntime(
                "scene_debug_npc"
            )
        T.truthy(clientRuntime.sceneId == "social.surrender"
                and clientRuntime.sceneRevision == 7,
            "scene lab did not prefer replicated authority state")
        T.truthy(clientRuntime.sceneRepeatMode == "loop",
            "scene lab omitted replicated repeat policy")
        T.truthy(clientRuntime.cycleActive == true
                and clientRuntime.cycleCompletedCount == 3,
            "scene lab omitted replicated cycle diagnostics")

        local nestedActionContextRead = false
        local bodyRuntime =
            PNC.AnimationSceneDebugModel.GetBodyRuntime({
                getActionContext = function()
                    nestedActionContextRead = true
                    error("nested ActionContext must not be inspected")
                end,
                getCurrentActionContextStateName = function()
                    return "bumped"
                end,
                getPreviousActionContextStateName = function()
                    return "idle"
                end,
                getAnimationStateName = function()
                    return "bumped"
                end,
                getBumpType = function()
                    return "PNC_Surrender"
                end,
                dbgGetAnimTrackName = function()
                    return "Bob_EmoteSurrender"
                end,
                dbgGetAnimTrackTime = function()
                    return 0.5
                end,
            })
        T.truthy(nestedActionContextRead == false,
            "scene lab touched unsupported ActionContext userdata")
        T.truthy(bodyRuntime.actionState == "bumped"
                and bodyRuntime.animationState == "bumped",
            "scene lab did not use exposed body state methods")
        T.truthy(bodyRuntime.bumpType == "PNC_Surrender"
                and bodyRuntime.trackFrame == 15,
            "scene lab body diagnostics were incomplete")
    end)

    T.test("animation_scene_id_integrity", function()
        -- Static Scene-ID Integrity Smoke + Lease-Bound Animation Ownership + WorkDefinitions Scene Metadata.
        -- 1. Loads every AnimationScene definition file and scans all Lua files under
        --    Contents/mods/ProjectHoomans/42.23/media/lua/ to ensure every literal sceneId
        --    passed to AnimationScenes.Request / grabSceneId / depositSceneId / SCENE_BY_OPERATION
        --    is actually registered in PNC.AnimationScenes.
        -- 2. Verifies ownerLeaseId auto-stops a looping scene the instant its Tasking lease ends.
        -- 3. Verifies WorkDefinitions.SceneForOperation / GrabSceneForOperation / DepositSceneForOperation.
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({ { "ProjectHoomans", "common_lua" }, { "ProjectHoomans", "shared" } })

        local now = 5000
        local activeLeases = {}
        local finishBumps = 0

        ZombRand = function() return 0 end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ANIMATION_IDLE_SCENE_MIN_MS = 8000,
                ANIMATION_IDLE_SCENE_JITTER_MS = 12000,
            },
            Core = {
                Now = function() return now end,
                LogWarn = function() end,
            },
            Translation = {
                GetKey = function(k) return tostring(k) end,
            },
            Animation = {
                PlayBump = function() return true end,
                MaintainBump = function() return true end,
                FinishBump = function() finishBumps = finishBumps + 1 end,
                Apply = function() end,
            },
            LiveBodyControl = {
                IsTraversalBumpType = function() return false end,
            },
            TaskLeaseService = {
                Get = function(id) return activeLeases[tostring(id or "")] end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function() end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationSceneDefinitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkSequence.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Lumber/PNC_LumberAnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Fishing/PNC_FishingAnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Scavenge/PNC_ScavengeAnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")

        -- Verify Colony.lua workDefs scene metadata flows into WorkDefinitions
        local colonyData = T.load("ProjectHoomans", "common_lua", "PNC/WorkScenario/Defs/Colony.lua")
        T.truthy(type(colonyData) == "table" and type(colonyData.workDefs) == "table",
            "WorkScenario/Defs/Colony.lua loads workDefs")
        PNC.WorkDefinitions.RegisterWorkDefs(colonyData.workDefs)
        T.equal(PNC.WorkDefinitions.SceneForOperation("LUMBER"), "lumber.chop",
            "LUMBER workSceneId driven by Colony workDefs")
        T.equal(PNC.WorkDefinitions.GrabSceneForOperation("LUMBER"), "work.grab",
            "LUMBER grabSceneId unified onto work.grab via Colony workDefs")
        T.equal(PNC.WorkDefinitions.DepositSceneForOperation("LUMBER"), "work.deposit",
            "LUMBER depositSceneId unified onto work.deposit via Colony workDefs")
        T.equal(PNC.WorkDefinitions.SceneForOperation("FISHING"), "fishing.cast",
            "FISHING workSceneId driven by Colony workDefs")
        T.equal(PNC.WorkDefinitions.StrikeSceneForOperation("FISHING"), "fishing.strike",
            "FISHING strikeSceneId driven by Colony workDefs")
        T.equal(PNC.WorkDefinitions.SceneForOperation("FARMING"), "facility.farm.work",
            "FARMING workSceneId driven by Colony workDefs")
        T.truthy(PNC.AnimationScenes.Get("lumber.grab") ~= nil
            and PNC.AnimationScenes.Get("lumber.deposit") ~= nil,
            "backward-compatible lumber.grab / lumber.deposit aliases remain registered")

        -- ---------------------------------------------------------------------------
        -- 1. Verify WorkDefinitions scene metadata resolves to registered scenes
        -- ---------------------------------------------------------------------------
        local workOps = {
            "RESEARCH", "CRAFT", "DISASSEMBLE", "CONSTRUCT", "RECONSTRUCT",
            "DECONSTRUCT", "BUILD_OBJECT", "LUMBER", "FISHING", "FARMING", "CORPSE_HAUL",
        }
        for _, op in ipairs(workOps) do
            local ws = PNC.WorkDefinitions.SceneForOperation(op)
            if ws then
                T.truthy(PNC.AnimationScenes.Get(ws) ~= nil,
                    "WorkDefinitions.SceneForOperation(" .. op .. ")='" .. ws .. "' must be registered")
            end
            local gs = PNC.WorkDefinitions.GrabSceneForOperation(op)
            T.truthy(PNC.AnimationScenes.Get(gs) ~= nil,
                "WorkDefinitions.GrabSceneForOperation(" .. op .. ")='" .. gs .. "' must be registered")
            local ds = PNC.WorkDefinitions.DepositSceneForOperation(op)
            T.truthy(PNC.AnimationScenes.Get(ds) ~= nil,
                "WorkDefinitions.DepositSceneForOperation(" .. op .. ")='" .. ds .. "' must be registered")
        end

        -- ---------------------------------------------------------------------------
        -- 2. Static scan of all mod Lua files: every referenced literal scene ID must be registered
        -- ---------------------------------------------------------------------------
        local modRoot = T.repository("ProjectHoomans") .. "/Contents/mods/ProjectHoomans"
        local pipe = assert(io.popen(
            'grep -rlE "(AnimationScenes\\.Request|[Ss]cene[Ii][Dd]|OneShot|oneShotFarmAnimation|ACTION_SCENE)" "'
                .. modRoot .. '/' .. T.runtime("ProjectHoomans") .. '/media/lua" "' .. modRoot .. '/common/media/lua" --include="*.lua" | sort',
            "r"
        ))
        local missing = {}
        local checkedCount = 0
        local knownPrefixes = {
            ["production."] = true,
            ["work."] = true,
            ["lumber."] = true,
            ["fishing."] = true,
            ["scavenge."] = true,
            ["facility."] = true,
            ["ambient."] = true,
            ["survival."] = true,
            ["social."] = true,
            ["idle."] = true,
            ["suicide."] = true,
        }
        -- Direct Animation.PlayBump diagnostic labels (not AnimationScenes.Request IDs).
        local directBumpDiagnosticTags = {
            ["facility.sleep.wake"] = true,
        }

        local function checkLiteral(filePath, sceneId)
            if type(sceneId) ~= "string" or sceneId == "" then return end
            if sceneId:sub(-1) == "." then return end -- prefix concatenation like "facility.sleep." .. variant
            if directBumpDiagnosticTags[sceneId] then return end
            local dot = sceneId:find(".", 1, true)
            if not dot then return end
            local prefix = sceneId:sub(1, dot)
            if not knownPrefixes[prefix] then return end
            checkedCount = checkedCount + 1
            if not PNC.AnimationScenes.Get(sceneId) then
                missing[#missing + 1] = filePath .. " -> '" .. sceneId .. "'"
            end
        end

        for filePath in pipe:lines() do
            local fh = io.open(filePath, "r")
            if fh then
                local src = fh:read("*a")
                fh:close()
                -- Check AnimationScenes.Request(record, body, "scene.id", ...)
                for sid in src:gmatch('AnimationScenes%.Request%s*%([^,]+,[^,]+,%s*["\']([%w_%.-]+)["\']') do
                    checkLiteral(filePath, sid)
                end
                -- Check sceneId / grabSceneId / depositSceneId / workSceneId / strikeSceneId assignments (including ["key"] = "val")
                for sid in src:gmatch('[%w_]*[Ss]cene[Ii][Dd]["\']?%]?%s*=%s*["\']([%w_%.-]+)["\']') do
                    checkLiteral(filePath, sid)
                end
                -- Check ACTION_SCENE style { id = "scavenge.rip", ... }
                for sid in src:gmatch('id%s*=%s*["\']([%w_%.-]+)["\']') do
                    checkLiteral(filePath, sid)
                end
                -- Check oneShotFarmAnimation / OneShotAnimation / RunOneShot literal scene IDs
                for sid in src:gmatch('OneShot[%w_]*%s*%([^,]+,[^,]+,[^,]+,%s*["\']([%w_%.-]+)["\']') do
                    checkLiteral(filePath, sid)
                end
                for sid in src:gmatch('oneShotFarmAnimation%s*%([^,]+,[^,]+,[^,]+,%s*["\']([%w_%.-]+)["\']') do
                    checkLiteral(filePath, sid)
                end
            end
        end
        pipe:close()

        T.truthy(checkedCount >= 10, "static scan verified >= 10 literal scene references (" .. checkedCount .. ")")
        T.equal(#missing, 0,
            "all literal animation scene IDs in mod Lua must be registered; missing: "
                .. table.concat(missing, ", "))

        -- ---------------------------------------------------------------------------
        -- 3. Lease-bound animation ownership (ownerLeaseId auto-stops when lease ends)
        -- ---------------------------------------------------------------------------
        local body = { getModData = function() return {} end }
        local record = {
            id = "npc-lease-anim",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = { taskLeaseId = "lease:work:42" },
        }
        activeLeases["lease:work:42"] = { leaseId = "lease:work:42", npcId = record.id }

        local started, scene = PNC.AnimationScenes.Request(record, body, "production.construct", {
            now = now,
            ownerLeaseId = "lease:work:42",
        })
        T.truthy(started and scene ~= nil, "lease-bound scene started")
        T.equal(scene.ownerLeaseId, "lease:work:42", "scene stores ownerLeaseId")

        -- While lease is active, scene keeps running
        T.truthy(PNC.AnimationScenes.Tick(record, body, now + 100) ~= nil,
            "lease-bound scene continues while lease exists")
        T.truthy(record.runtime.animationScene ~= nil, "scene still active while lease held")

        -- The instant the Tasking lease ends, AnimationScenes.Tick auto-stops the scene!
        activeLeases["lease:work:42"] = nil
        local bumpsBefore = finishBumps
        PNC.AnimationScenes.Tick(record, body, now + 200)
        T.equal(record.runtime.animationScene, nil,
            "lease-bound scene auto-stops when TaskLeaseService lease ends")
        T.equal(record.runtime.lastAnimationScene.reason, "owner_lease_ended",
            "stop reason recorded as owner_lease_ended")
        T.equal(finishBumps, bumpsBefore + 1, "FinishBump called on owner lease expiry")

        -- ---------------------------------------------------------------------------
        -- 4. WorkSequence delegates through WorkAnimation.RunOneShot with ownerLeaseId
        -- ---------------------------------------------------------------------------
        local seqRec = {
            id = "npc-seq-1",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = { taskLeaseId = "lease:corpse:9" },
        }
        activeLeases["lease:corpse:9"] = { leaseId = "lease:corpse:9", npcId = seqRec.id }
        local seqOrder = { operation = "CORPSE_HAUL", phase = "GRAB_PENDING", x = 10, y = 10, z = 0 }
        PNC.WorkSequence.Tick(seqRec, body, seqOrder)
        T.equal(PNC.WorkSequence.Status(seqRec, seqOrder), "running",
            "WorkSequence enters running via WorkAnimation.RunOneShot")
        T.equal(seqRec.runtime.animationScene.id, "production.corpse_grab",
            "WorkSequence starts registered production.corpse_grab scene")
        T.equal(seqRec.runtime.animationScene.ownerLeaseId, "lease:corpse:9",
            "WorkSequence forwards ownerLeaseId via WorkAnimation.RunOneShot")
        -- Finish scene and re-tick -> completed!
        local rev = seqRec.runtime.animationScene.revision
        seqRec.runtime.animationScene = nil
        seqRec.runtime.lastAnimationScene = {
            id = "production.corpse_grab", revision = rev, reason = "completed",
        }
        PNC.WorkSequence.Tick(seqRec, body, seqOrder)
        T.equal(PNC.WorkSequence.Status(seqRec, seqOrder), "completed",
            "WorkSequence completes cleanly via WorkAnimation.RunOneShot")
    end)

    T.test("animation_scenes", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Visuals/PNC_AnimationScenes.lua"
        local DEFINITIONS =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Visuals/PNC_AnimationSceneDefinitions.lua"
        local WORK_SCENES =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Production/PNC_WorkAnimationScenes.lua"

        local now = 1000
        local played = {}
        local callbackStartPlayedCount
        local maintained = 0
        local finished = 0
        local held = 0
        local pathResets = 0
        local pathResetReasons = {}
        local bodyModData = {}

        ZombRand = function()
            return 0
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ANIMATION_IDLE_SCENE_MIN_MS = 8000,
                ANIMATION_IDLE_SCENE_JITTER_MS = 12000,
            },
            Core = {
                Now = function() return now end,
            },
            LiveBodyControl = {
                IsTraversalBumpType = function(value)
                    value = string.lower(tostring(value or ""))
                    return string.find(value, "climbwindow", 1, true) ~= nil
                        or string.find(value, "climbfence", 1, true) ~= nil
                end,
            },
            Animation = {
                PlayBump = function(_, _, bump, options)
                    played[#played + 1] = {
                        bump = bump,
                        options = options,
                    }
                end,
                MaintainBump = function(_, _, bump, leaseUntil, options)
                    maintained = maintained + 1
                    if bump == "Surrender" then
                        T.truthy(leaseUntil > now,
                            "persistent scene lease was not extended")
                        T.truthy(options and options.sceneId == "social.surrender",
                            "scene ownership token was lost")
                    elseif bump == "SitChair"
                        or bump == "Sit"
                        or bump == "SitAction"
                        or bump == "SitMaking"
                        or bump == "SitRubHands"
                    then
                        T.equal(options.keepManagedUseless, true,
                            "seat loop maintenance lost body isolation policy")
                    elseif bump == "Sleep" or bump == "SleepBed" then
                        T.equal(options.keepManagedUseless, true,
                            "sleep loop maintenance lost body isolation policy")
                    else
                        error("unexpected persistent scene bump: " .. tostring(bump))
                    end
                end,
                FinishBump = function()
                    finished = finished + 1
                end,
            },
            BehaviorMoveIntent = {
                Hold = function()
                    held = held + 1
                end,
            },
            PathService = {
                Commands = {
                    Reset = function(pathRecord, _, reason)
                        pathResets = pathResets + 1
                        pathResetReasons[#pathResetReasons + 1] = reason
                        pathRecord.runtime.pathing = nil
                        pathRecord.runtime.localNavigation = nil
                    end,
                },
            },
        }

        T.load(FILE)
        T.load(DEFINITIONS)
        T.load(WORK_SCENES)

        local body = {
            getModData = function()
                return bodyModData
            end,
        }
        local record = {
            id = "scene_npc",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = {},
        }

        T.truthy(PNC.AnimationScenes.Get("idle.shift_weight").bump
                == "ShiftWeight",
            "default idle scene missing")
        T.truthy(PNC.AnimationScenes.Get("social.surrender").blocking == true,
            "surrender scene is not blocking")
        T.truthy(PNC.AnimationScenes.Get("social.reaction.wavehi").bump == "WaveHi",
            "conversation wave scene is not registered")
        T.truthy(PNC.AnimationScenes.Get("idle.ambient").repeatMode == "loop",
            "idle scene repeat policy is not explicit")
        T.truthy(PNC.AnimationScenes.Get("facility.sleep.floor").steps[1].loop == true,
            "floor sleep must remain in one persistent XML playback")
        T.equal(PNC.AnimationScenes.Get("facility.sleep.floor").keepManagedUseless,
            true,
            "floor sleep must retain managed-body isolation")
        T.truthy(PNC.AnimationScenes.Get("facility.sleep.bed").steps[1].loop == true,
            "bed sleep must remain in one persistent XML playback")
        T.equal(PNC.AnimationScenes.Get("facility.sleep.bed").keepManagedUseless,
            true,
            "bed sleep must retain managed-body isolation")
        T.truthy(PNC.AnimationScenes.Get("facility.sleep.bed").steps[1].durationMs == 0,
            "bed sleep must not be force-finished on a timer")
        T.truthy(PNC.AnimationScenes.Get("facility.sleep.sofa").bump == "SleepBed",
            "sofa sleep must use an explicit sleep scene")
        T.equal(PNC.AnimationScenes.Get("facility.sleep.sofa").keepManagedUseless,
            true,
            "sofa sleep must retain managed-body isolation")
        local livingScene = PNC.AnimationScenes.Get("facility.living.sit")
        T.truthy(livingScene and livingScene.repeatMode == "loop"
                and #livingScene.steps == 4,
            "living-room sitting scene must compose all supplied sit primitives")
        T.truthy(livingScene.steps[1].bump == "Sit"
                and livingScene.steps[4].bump == "SitRubHands",
            "living-room scene uses the supplied sitting bumps")
        T.equal(livingScene.keepManagedUseless, true,
            "ground sitting scene must retain managed-body isolation")
        T.equal(livingScene.retainBump, true,
            "ground sitting scene must retain its active bump between variants")
        T.truthy(livingScene.steps[1].loop == true
                and livingScene.steps[2].loop == true
                and livingScene.steps[3].loop == true
                and livingScene.steps[4].loop == true,
            "ground sitting variants must remain looped while selected")
        local roamingSceneTicked = false
        local roamingSceneStopped = false
        PNC.AutonomyExecutors = {
            RoamingSeat = {
                OnSceneTick = function()
                    roamingSceneTicked = true
                    return true
                end,
                OnSceneStopped = function()
                    roamingSceneStopped = true
                end,
            },
        }
        local roamingSceneRecord = { runtime = { roamingSeat = { seating = true } } }
        T.truthy(livingScene.onTick(
            roamingSceneRecord, body, { id = "facility.living.sit" }, now
        ), "ground scene did not route roaming ticks to its owner")
        livingScene.onStop(
            roamingSceneRecord, body, { id = "facility.living.sit" }, "combat"
        )
        T.truthy(roamingSceneTicked and roamingSceneStopped,
            "ground scene did not route roaming stop cleanup to its owner")
        PNC.AutonomyExecutors = nil
        local furnitureScene = PNC.AnimationScenes.Get("facility.living.sitFurniture")
        T.truthy(furnitureScene and furnitureScene.repeatMode == "loop"
                and #furnitureScene.steps == 1
                and furnitureScene.steps[1].bump == "SitChair"
                and furnitureScene.steps[1].loop == true
                and furnitureScene.steps[1].durationMs == 0,
            "furniture seating scene must hold the dedicated chair pose")
        T.equal(furnitureScene.keepManagedUseless, true,
            "furniture seating scene must retain managed-body isolation")
        local drinkScene = PNC.AnimationScenes.Get("survival.drink.world")
        T.truthy(drinkScene and drinkScene.bump == "Drink"
                and drinkScene.repeatMode == "once",
            "world drinking scene must be a one-shot drink")
        bodyModData.PNC_BumpActionLease = true
        bodyModData.PNC_BumpActionLeaseUntil = now + 10000
        bodyModData.PNC_BumpRequestedType = "PNC_ClimbWindow"
        local deferredDrink, deferredReason = PNC.AnimationScenes.Request(
            record,
            body,
            "survival.drink.world",
            { now = now }
        )
        T.equal(deferredDrink, false,
            "drink scene replaced a live traversal owner")
        T.equal(deferredReason, "traversal_active",
            "drink deferral reason was not traversal ownership")
        bodyModData.PNC_BumpActionLease = nil
        bodyModData.PNC_BumpActionLeaseUntil = nil
        bodyModData.PNC_BumpRequestedType = nil
        T.truthy(PNC.AnimationScenes.Get("production.craft").blocking == false,
            "production animation must not block work progress ticks")
        local researchDefinition =
            PNC.AnimationScenes.Get("production.research")
        T.truthy(researchDefinition.repeatMode == "loop"
                and researchDefinition.blocking == false
                and #researchDefinition.steps == 5,
            "research must repeat its nonblocking animation scene")
        T.truthy(researchDefinition.steps[1].bump == "ReadBook"
                and researchDefinition.steps[2].bump == "WipeBrow"
                and researchDefinition.steps[4].bump == "WipeHead"
                and researchDefinition.steps[5].bump == "Yes",
            "research scene does not use the supplied XML nodes")
        local constructionDefinition =
            PNC.AnimationScenes.Get("production.construct")
        T.truthy(constructionDefinition.repeatMode == "loop"
                and #constructionDefinition.steps == 2,
            "construction must repeat its two-step animation scene")
        T.truthy(constructionDefinition.steps[1].bump == "Hammer"
                and constructionDefinition.steps[2].bump == "HammerLow",
            "construction scene does not use the hammer XML nodes")

        local registered, custom = PNC.AnimationScenes.Register(
            "example.wave",
            {
                bump = "WaveHi",
                durationMs = 2400,
                priority = 20,
                pool = "greeting",
                weight = 3,
            }
        )
        T.truthy(registered and custom.bump == "WaveHi",
            "custom scene registration failed")
        T.truthy(custom.repeatMode == "once",
            "one-off scene did not default to once")

        local started, active = PNC.AnimationScenes.Request(
            record,
            body,
            "idle.shift_weight",
            { now = now }
        )
        T.truthy(started and active.id == "idle.shift_weight",
            "idle scene did not start")
        T.truthy(played[#played].bump == "ShiftWeight",
            "idle scene did not select its registered bump")
        T.truthy(played[#played].options.sceneId == "idle.shift_weight",
            "scene playback did not carry an ownership token")
        T.equal(played[#played].options.keepManagedUseless, nil,
            "non-seat scene changed the default body-ownership policy")
        T.truthy(bodyModData.PNC_ClientAnimationSceneKey
                == "idle.shift_weight:1:1",
            "local scene snapshot dedupe key missing")
        T.truthy(PNC.AnimationScenes.Tick(record, body, now + 100) == false,
            "nonblocking idle scene consumed behavior")

        T.truthy(PNC.AnimationScenes.Interrupt(
            record,
            body,
            "movement"
        ), "movement did not interrupt an idle scene")
        T.truthy(record.runtime.animationScene == nil,
            "interrupted idle scene remained active")
        T.truthy(finished == 1,
            "idle scene interruption did not release the bump")

        now = 2000
        record.runtime.pathing = { phase = "active" }
        record.runtime.localNavigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        record.runtime.followState = { ownerMoving = true }
        started, active = PNC.AnimationScenes.StartSurrender(
            record,
            body,
            { now = now }
        )
        T.truthy(started and active.id == "social.surrender",
            "surrender scene did not start")
        T.truthy(PNC.AnimationScenes.Tick(record, body, now + 100) == true,
            "surrender scene did not block behavior")
        T.truthy(maintained == 1,
            "surrender loop was not maintained")
        T.truthy(held >= 2,
            "surrender did not hold movement")
        T.equal(pathResets, 1,
            "blocking scene did not synchronously reset movement")
        T.equal(pathResetReasons[1], "animation_scene:social.surrender",
            "blocking scene reset used the wrong ownership reason")
        T.falsy(record.runtime.pathing,
            "blocking scene retained the previous movement lane")
        T.falsy(record.runtime.localNavigation,
            "blocking scene retained native navigation")
        T.falsy(record.runtime.followState.ownerMoving,
            "blocking scene retained stale follow movement")
        T.truthy(PNC.AnimationScenes.Interrupt(
            record,
            body,
            "movement"
        ) == false, "movement incorrectly interrupted surrender")

        local lowerStarted, lowerReason =
            PNC.AnimationScenes.Request(
                record,
                body,
                "idle.sneeze",
                { now = now + 200 }
            )
        T.truthy(lowerStarted == false and lowerReason == "lower_priority",
            "lower-priority idle replaced surrender")

        T.truthy(PNC.AnimationScenes.OnExternalBump(
            record,
            body,
            "Attack1H1"
        ), "external combat bump did not cancel surrender")
        T.truthy(record.runtime.animationScene == nil,
            "cancelled surrender remained active")
        T.truthy(finished == 1,
            "external bump inserted a conflicting finish event")

        record.runtime.nextIdleAnimationSceneAt = now
        T.truthy(PNC.AnimationScenes.Tick(record, body, now) == false,
            "injected idle scene blocked behavior")
        T.truthy(record.runtime.animationScene
                and record.runtime.animationScene.id
                    == "idle.ambient",
            "idle pool did not inject the composite scene")
        local idleSequence = record.runtime.animationScene
        T.truthy(idleSequence.sequenceLength == 4
                and idleSequence.playbackRevision == 1,
            "composite idle did not expose its primitive queue")
        local firstBump = idleSequence.bump
        local firstFinish = idleSequence.finishAt
        now = firstFinish
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(record.runtime.animationScene == idleSequence
                and idleSequence.bump == nil
                and idleSequence.nextStepAt > now,
            "composite idle did not enter its inter-step gap")
        now = idleSequence.nextStepAt
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(idleSequence.bump ~= nil
                and idleSequence.bump ~= firstBump
                and idleSequence.playbackRevision == 2,
            "composite idle did not advance to another primitive")
        T.truthy(PNC.AnimationScenes.Interrupt(
            record,
            body,
            "combat"
        ), "combat did not short-circuit the idle queue")

        started = PNC.AnimationScenes.Request(
            record,
            body,
            "idle.ambient",
            { now = now }
        )
        record.runtime.followState = { ownerMoving = true }
        T.truthy(started
                and PNC.AnimationScenes.InterruptForSafety(
                    record,
                    body,
                    now
                )
                and record.runtime.animationScene == nil,
            "moving owner did not snap a follower out of its idle queue")
        record.runtime.followState = nil

        started = PNC.AnimationScenes.Request(
            record,
            body,
            "idle.ambient",
            { now = now }
        )
        record.runtime.moveIntent = {
            kind = "move",
            updatedAt = now - 5000,
        }
        T.truthy(started
                and PNC.AnimationScenes.InterruptForSafety(
                    record,
                    body,
                    now
                ) == false
                and record.runtime.animationScene ~= nil,
            "stale movement intent cancelled an otherwise idle scene")
        record.runtime.pathing = { phase = "active" }
        T.truthy(PNC.AnimationScenes.InterruptForSafety(
            record,
            body,
            now
        ), "active movement path did not cancel an idle scene")
        record.runtime.pathing = nil
        record.runtime.moveIntent = nil

        record.runtime.nextIdleAnimationSceneAt = now
        record.runtime.target = { id = "zombie" }
        T.truthy(PNC.AnimationScenes.Tick(record, body, now) == false
                and record.runtime.animationScene == nil,
            "combat state allowed a fresh idle queue")
        record.runtime.target = nil

        local callbackTicks = 0
        local callbackStopReason
        PNC.AnimationScenes.Register("test.lifecycle", {
            bump = "Sneeze",
            durationMs = 1000,
            blocking = true,
            onTick = function()
                callbackTicks = callbackTicks + 1
                return false
            end,
            onStart = function()
                callbackStartPlayedCount = #played
            end,
            onStop = function(_, _, _, reason)
                callbackStopReason = reason
            end,
        })
        started = PNC.AnimationScenes.Request(record, body, "test.lifecycle", {
            now = now,
        })
        T.truthy(started and PNC.AnimationScenes.Tick(record, body, now + 1) == false,
            "scene lifecycle callback did not complete the scene")
        T.truthy(callbackTicks == 1 and callbackStopReason == "callback_complete",
            "scene lifecycle callbacks were not dispatched")
        T.equal(callbackStartPlayedCount + 1, #played,
            "scene start callback runs before bump playback")
        T.truthy(record.runtime.animationScene == nil,
            "callback-completed scene remained active")

        local constructionStarted, constructionScene =
            PNC.AnimationScenes.Request(record, body, "production.construct", {
                now = now,
            })
        T.truthy(constructionStarted and played[#played].bump == "Hammer",
            "construction did not start with the hammer animation")
        now = constructionScene.finishAt
        PNC.AnimationScenes.Tick(record, body, now)
        now = constructionScene.nextStepAt
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(played[#played].bump == "HammerLow"
                and constructionScene.repeatMode == "loop",
            "construction did not advance to the low hammer animation")
        T.truthy(PNC.AnimationScenes.Interrupt(record, body, "combat"),
            "construction scene did not release for combat")

        local seatStarted, seatScene = PNC.AnimationScenes.Request(
            record,
            body,
            "facility.living.sitFurniture",
            { now = now }
        )
        T.truthy(seatStarted and seatScene ~= nil,
            "furniture seating scene did not start")
        T.equal(played[#played].options.keepManagedUseless, true,
            "furniture seating playback did not retain managed-body isolation")
        T.truthy(PNC.AnimationScenes.Tick(record, body, now + 1),
            "furniture seating scene did not maintain its loop")
        T.truthy(PNC.AnimationScenes.Interrupt(record, body, "movement"),
            "furniture seating scene did not release for movement")

        local sleepStarted, sleepScene = PNC.AnimationScenes.Request(
            record,
            body,
            "facility.sleep.floor",
            { now = now }
        )
        T.truthy(sleepStarted and sleepScene ~= nil,
            "floor sleep scene did not start")
        T.equal(played[#played].options.keepManagedUseless, true,
            "floor sleep playback did not retain managed-body isolation")
        T.truthy(PNC.AnimationScenes.Tick(record, body, now + 1),
            "floor sleep scene did not maintain its loop")
        T.truthy(PNC.AnimationScenes.Interrupt(record, body, "combat"),
            "floor sleep scene did not release for combat")

        record.runtime.pathing = { phase = "active" }
        record.runtime.localNavigation = {
            provider = "engine_path",
            nativeActive = true,
        }
        record.runtime.followState = { ownerMoving = true }
        local eatStarted = PNC.AnimationScenes.Request(
            record,
            body,
            "survival.eat.inventory",
            { now = now }
        )
        T.truthy(eatStarted,
            "eating scene did not start")
        T.falsy(record.runtime.pathing,
            "eating scene retained the previous movement lane")
        T.falsy(record.runtime.localNavigation,
            "eating scene retained native navigation")
        T.falsy(record.runtime.followState.ownerMoving,
            "eating scene retained stale follow movement")
        T.truthy(PNC.AnimationScenes.Tick(record, body, now + 1),
            "eating scene was interrupted by pre-scene movement state")

        local holdAnimationCalls = 0
        local holdMotionClears = 0
        PNC.Animation.Apply = function()
            holdAnimationCalls = holdAnimationCalls + 1
        end
        PNC.MotionHints = { Clear = function()
            holdMotionClears = holdMotionClears + 1
        end }
        PNC.PathService = {}
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/PNC_PathService_Context.lua")
        record.runtime.animationScene = { id = "production.construct", bump = "Hammer" }
        PNC.PathService.Internal.applyHoldAnimation(body, record, {
            visualMovingUntil = now + 1000,
        })
        T.truthy(holdAnimationCalls == 0,
            "path hold overwrote the active construction scene with Idle")
        T.truthy(holdMotionClears == 1,
            "path hold did not clear stale movement presentation for work")

        -- A multi-step ground scene must switch its selector in-place. The scene
        -- remains active, there is no nil-bump gap, and FinishBump is reserved for
        -- the actual release/interruption boundary.
        local groundBodyModData = {}
        local groundBody = {
            getModData = function()
                return groundBodyModData
            end,
        }
        local groundRecord = {
            id = "ground_scene_npc",
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = {},
        }
        local groundStarted, groundActive = PNC.AnimationScenes.Request(
            groundRecord,
            groundBody,
            "facility.living.sit",
            { now = now }
        )
        T.truthy(groundStarted and groundActive ~= nil,
            "ground sitting scene did not start for retained playback")
        local groundFinishedBeforeStep = finished
        local groundRevisionBeforeStep = groundActive.playbackRevision
        now = groundActive.finishAt
        T.truthy(PNC.AnimationScenes.Tick(
            groundRecord,
            groundBody,
            now
        ), "ground sitting scene stopped during a retained variant switch")
        T.truthy(groundRecord.runtime.animationScene == groundActive
                and groundActive.bump ~= nil
                and groundActive.nextStepAt == nil
                and groundActive.playbackRevision == groundRevisionBeforeStep + 1,
            "ground sitting scene released its pose between variants")
        T.equal(finished, groundFinishedBeforeStep,
            "ground sitting variant switch must not finish the active bump")
        T.truthy(PNC.AnimationScenes.Interrupt(
            groundRecord,
            groundBody,
            "combat"
        ), "ground sitting scene did not release for combat")
        T.equal(finished, groundFinishedBeforeStep + 1,
            "ground sitting release must finish the bump once")
    end)

    T.test("animation_studio", function()
        -- Smoke test for the unified 3-tab Animation Studio debug UI.
        -- Verifies single context-menu entry, 3-tab shell loading, Kahlua-safe
        -- structure, and lazy catalog loading.
        -- uses shared kernel T
        -- Verify Debug Context Provider exposes ONE Animation Studio entry instead of
        -- the 4 legacy fragmented animation entries.
        local ctxSource = assert(io.open(
            T.path("ProjectHoomans", "client", "PNC/UI/Context/Providers/PNC_ContextProvider_Debug.lua"),
            "r"
        )):read("*a")
        T.truthy(ctxSource:find("UI_PNC_Debug_AnimationStudio", 1, true),
            "Context menu must expose Animation Studio")
        T.falsy(ctxSource:find("UI_PNC_Debug_NPCPresentationLab", 1, true),
            "Legacy NPCPresentationLab menu entry should be retired")
        T.falsy(ctxSource:find("UI_PNC_Debug_PlayerAnimationLab", 1, true),
            "Legacy PlayerAnimationLab menu entry should be retired")
        T.falsy(ctxSource:find("UI_PNC_Debug_AnimationSceneLab", 1, true),
            "Legacy AnimationSceneLab menu entry should be retired")
        T.falsy(ctxSource:find("UI_PNC_Debug_Choreography", 1, true),
            "Legacy Choreography menu entry should be retired")

        -- Verify PsychopatzCore Debug Hub exposes ONE Animation Studio tool.
        local hubSource = assert(io.open(
            T.path("ProjectHoomans", "client", "PNC/Integrations/PNC_PsychopatzCoreDebug.lua"),
            "r"
        )):read("*a")
        T.truthy(hubSource:find("pnc.animationStudio", 1, true),
            "Debug Hub must register pnc.animationStudio")
        T.falsy(hubSource:find("pnc.playerAnimation", 1, true),
            "Legacy pnc.playerAnimation hub entry should be retired")
        T.falsy(hubSource:find("pnc.choreography", 1, true),
            "Legacy pnc.choreography hub entry should be retired")

        -- Verify all 4 Animation Studio files exist and parse cleanly under Lua 5.1.
        for _, path in ipairs({
            T.path("ProjectHoomans", "client", "PNC/UI/AnimationStudio/PNC_AnimationStudio.lua"),
            T.path("ProjectHoomans", "client", "PNC/UI/AnimationStudio/PNC_AnimationStudio_ClipsTab.lua"),
            T.path("ProjectHoomans", "client", "PNC/UI/AnimationStudio/PNC_AnimationStudio_ScenesTab.lua"),
            T.path("ProjectHoomans", "client", "PNC/UI/AnimationStudio/PNC_AnimationStudio_PropsTab.lua"),
        }) do
            local fn, err = loadfile(path)
            assert(fn ~= nil, "Failed to parse " .. path .. ": " .. tostring(err))
        end

        -- Verify ScenesTab includes Base.Cigarettes and firearm presets.
        local scenesSource = assert(io.open(
            T.path("ProjectHoomans", "client", "PNC/UI/AnimationStudio/PNC_AnimationStudio_ScenesTab.lua"),
            "r"
        )):read("*a")
        T.truthy(scenesSource:find("Base.Cigarettes", 1, true),
            "Single-NPC scenes tab should include Base.Cigarettes prop preset")
        T.truthy(scenesSource:find("Base.Pistol", 1, true),
            "Single-NPC scenes tab should include Base.Pistol prop preset")
        T.truthy(scenesSource:find("Base.HuntingRifle", 1, true),
            "Single-NPC scenes tab should include Base.HuntingRifle prop preset")
        T.truthy(scenesSource:find("removeView", 1, true),
            "Multi-Actor scenes scope should remove duplicate clip browser tabs")

        -- Verify Immersive Suicide scenes are registered in base scene definitions.
        local baseScenesSource = assert(io.open(
            T.path("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationSceneDefinitions_Base.lua"),
            "r"
        )):read("*a")
        for _, sceneId in ipairs({
            "suicide.handgun",
            "suicide.handgun_02",
            "suicide.handgun_03",
            "suicide.rifle",
        }) do
            T.truthy(baseScenesSource:find(sceneId, 1, true),
                "Base animation scene definitions must register " .. sceneId)
        end

        print("PASS: Animation Studio Phase 1 smoke test")
    end)

    T.test("animation_trace", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/")
            .. "Core/Visuals/PNC_AnimationTrace.lua"

        local now = 1000
        local logs = {}

        PNC = {
            Core = {
                Now = function() return now end,
                Log = function(_, message)
                    logs[#logs + 1] = message
                end,
            },
            ClientPresenceSync = { Internal = {
                LogClientMotionDebug = function() end,
            } },
        }

        T.load(FILE)
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local playBumpCalls = 0
        PNC.Animation = {
            ResolveBumpType = function(animation)
                return tostring(animation or "")
            end,
            PlayBump = function(candidate, _, animation)
                playBumpCalls = playBumpCalls + 1
                PNC.AnimationTrace.Sample(
                    candidate,
                    "setter_before",
                    now,
                    true
                )
                candidate:setBumpType(animation)
                PNC.AnimationTrace.Sample(
                    candidate,
                    "setter_after",
                    now,
                    true
                )
            end,
        }
        T.load("ProjectHoomans", "client",
            "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Attack.lua")

        local function makeBody()
            local state = {
                bump = "",
                bumpVariable = "",
                action = "idle",
                previousAction = "",
                javaState = "ZombieIdleState",
                animationState = "idle",
                staggered = false,
                modData = {},
            }
            local body = {
                getModData = function() return state.modData end,
                getBumpType = function() return state.bump end,
                setBumpType = function(_, value)
                    state.bump = tostring(value or "")
                    state.bumpVariable = state.bump
                    state.staggered = state.bump ~= ""
                end,
                isBumped = function() return state.bump ~= "" end,
                isBumpStaggered = function()
                    return state.staggered
                end,
                isBumpDone = function() return false end,
                getVariableString = function(_, name)
                    if name == "BumpType" then
                        return state.bumpVariable
                    end
                    return ""
                end,
                getVariableBoolean = function(_, name)
                    return name == "PNCActor"
                end,
                getActionStateName = function()
                    return state.action
                end,
                getCurrentActionContextStateName = function()
                    return state.action
                end,
                getPreviousActionContextStateName = function()
                    return state.previousAction
                end,
                getCurrentStateName = function()
                    return state.javaState
                end,
                getAnimationStateName = function()
                    return state.animationState
                end,
                isMoving = function() return false end,
                isSneaking = function() return false end,
                isUseless = function() return true end,
                isLocal = function() return true end,
                getPath2 = function() return nil end,
                getPrimaryHandItem = function() return nil end,
            }
            return body, state
        end

        local body, state = makeBody()
        T.equal(PNC.AnimationTrace.Begin(body, {
            npcId = "disabled",
            requested = "Attack1H1",
            resolved = "Attack1H1",
            debugEnabled = false,
        }, now), nil, "animation trace stays disabled by default")
        T.equal(PNC.AnimationTrace.Get(body), nil,
            "disabled trace does not retain a body")
        local trace = PNC.AnimationTrace.Begin(body, {
            npcId = "accepted",
            attackKey = "Attack1H1:1800",
            requested = "PNC_Attack1H1",
            resolved = "Attack1H1",
            debugEnabled = true,
        }, now)
        PNC.AnimationTrace.Sample(
            body,
            "setter_before",
            now,
            true
        )
        state.bump = "Attack1H1"
        state.bumpVariable = "Attack1H1"
        state.staggered = true
        PNC.AnimationTrace.Sample(
            body,
            "setter_after",
            now,
            true
        )
        now = 1100
        state.previousAction = "idle"
        state.action = "bumped"
        state.animationState = "bumped"
        PNC.AnimationTrace.Sample(
            body,
            "client_pre_maintain",
            now
        )
        T.equal(trace.failure, nil, "valid action handoff")
        T.equal(
            trace.acceptedEvent,
            "setter_after",
            "setter acceptance retained"
        )

        body, state = makeBody()
        now = 2000
        trace = PNC.AnimationTrace.Begin(body, {
            npcId = "cleared",
            attackKey = "Attack2H2:2800",
            requested = "PNC_Attack2H2",
            resolved = "Attack2H2",
            debugEnabled = true,
        }, now)
        state.bump = "Attack2H2"
        state.bumpVariable = "Attack2H2"
        state.staggered = true
        PNC.AnimationTrace.Sample(
            body,
            "setter_after",
            now,
            true
        )
        now = 2030
        state.bump = ""
        state.bumpVariable = ""
        state.staggered = false
        PNC.AnimationTrace.Sample(
            body,
            "humanize_after",
            now
        )
        T.equal(
            trace.failure,
            "bump_cleared_after_set",
            "cleared bump classified"
        )
        T.equal(
            trace.failureEvent,
            "humanize_after",
            "first clearing stage retained"
        )
        T.equal(
            #logs > 0,
            true,
            "debug failure auto-dumped once"
        )

        body, state = makeBody()
        now = 3000
        PNC.AnimationTrace.SetEnabled(true)
        trace = PNC.AnimationTrace.Begin(body, {
            npcId = "stuck",
            attackKey = "Attack1H2:3800",
            requested = "PNC_Attack1H2",
            resolved = "Attack1H2",
            debugEnabled = false,
        }, now)
        state.bump = "Attack1H2"
        state.bumpVariable = "Attack1H2"
        state.staggered = true
        PNC.AnimationTrace.Sample(
            body,
            "setter_after",
            now,
            true
        )
        now = 3200
        PNC.AnimationTrace.Sample(
            body,
            "client_attack_observe",
            now
        )
        T.equal(
            trace.failure,
            "action_handoff_missing",
            "unchanged action handoff classified"
        )
        local overlay = PNC.AnimationTrace.GetOverlayLine(body)
        T.contains(
            overlay,
            "fail=action_handoff_missing@client_attack_observe",
            "overlay failure stage"
        )
        local dump = PNC.AnimationTrace.DumpNPC("stuck")
        T.contains(
            dump[1],
            "npc=stuck",
            "manual NPC dump"
        )
        T.contains(
            dump[#dump],
            "event=client_attack_observe",
            "manual transition timeline"
        )

        body, state = makeBody()
        now = 3300
        state.action = "walktoward"
        trace = PNC.AnimationTrace.Begin(body, {
            npcId = "rearm-trace",
            attackKey = "Attack1H1:3450",
            requested = "Attack1H1",
            resolved = "Attack1H1",
            debugEnabled = true,
        }, now)
        state.bump = "Attack1H1"
        state.bumpVariable = "Attack1H1"
        state.staggered = true
        PNC.AnimationTrace.Sample(body, "setter_after", now, true)
        local rearmModData = body.getModData()
        rearmModData.PNC_ClientAttackLocalStartedAt = now - 150
        rearmModData.PNC_ClientAttackRetries = 0
        local rearmed = PNC.ClientPresenceSync.Internal.RearmDroppedClientAttackBump(
            { id = "rearm-trace", visualState = { attackFinishAt = now + 500 } },
            body,
            {},
            rearmModData,
            "Attack1H1:3450",
            "Attack1H1",
            now
        )
        T.truthy(rearmed, "dropped attack bump was not rearmed")
        T.equal(playBumpCalls, 1, "attack bump rearm did not request the selector")
        T.equal(state.bump, "Attack1H1", "attack bump rearm lost its selector")
        T.equal(trace.failure, nil,
            "expected selector reset was classified as a bump failure")
        local expectedResetSample
        for i = 1, #trace.samples do
            if trace.samples[i].expectedRearmSelectorClear then
                expectedResetSample = trace.samples[i]
            end
        end
        T.truthy(expectedResetSample,
            "trace did not label the expected rearm selector reset")
        local rearmDump = PNC.AnimationTrace.DumpNPC("rearm-trace")
        T.contains(
            rearmDump[4],
            "expectedRearmSelectorClear=true",
            "diagnostic dump labels the intentional selector reset"
        )
        now = now + 200
        state.bump = ""
        state.bumpVariable = ""
        state.staggered = false
        PNC.AnimationTrace.Sample(body, "client_attack_observe", now, true)
        T.equal(trace.failure, "bump_cleared_after_set",
            "later unexpected bump clear was not classified")

        local retainedLimit = PNC.AnimationTrace.Internal.MAX_RETAINED_TRACES
        local firstRetainedBody
        local lastRetainedBody
        local lastRetainedTrace
        local retainedCount = 0
        PNC.AnimationTrace.Reset()
        for i = 1, retainedLimit + 5 do
            body = makeBody()
            now = now + 1
            trace = PNC.AnimationTrace.Begin(body, {
                npcId = "bounded-" .. tostring(i),
                requested = "Attack1H1",
                resolved = "Attack1H1",
                debugEnabled = false,
            }, now)
            PNC.AnimationTrace.End(body, "bounded_end", now)
            if i == 1 then firstRetainedBody = body end
            if i == retainedLimit + 5 then
                lastRetainedBody = body
                lastRetainedTrace = trace
            end
        end
        for _ in pairs(PNC.AnimationTrace.Internal.byNPC) do
            retainedCount = retainedCount + 1
        end
        T.equal(retainedCount, retainedLimit,
            "completed trace retention cap")
        T.equal(PNC.AnimationTrace.Get(firstRetainedBody), nil,
            "evicted trace body lookup cleared")
        T.equal(PNC.AnimationTrace.Get(lastRetainedBody), lastRetainedTrace,
            "newest trace body lookup retained")

        local autoDumpLimit = PNC.AnimationTrace.Internal.MAX_AUTO_DUMP_KEYS
        local firstFailureID
        local lastFailureID
        local dumpedFailureCount = 0
        PNC.AnimationTrace.Reset()
        for i = 1, autoDumpLimit + 5 do
            local failureID = "bounded-failure-" .. tostring(i)
            body = makeBody()
            now = now + 1
            PNC.AnimationTrace.Begin(body, {
                npcId = failureID,
                requested = "Attack1H1",
                resolved = "Attack1H1",
                debugEnabled = false,
            }, now)
            PNC.AnimationTrace.Sample(body, "setter_after", now, true)
            if i == 1 then firstFailureID = failureID end
            if i == autoDumpLimit + 5 then lastFailureID = failureID end
        end
        for _ in pairs(PNC.AnimationTrace.Internal.autoDumped) do
            dumpedFailureCount = dumpedFailureCount + 1
        end
        T.equal(dumpedFailureCount, autoDumpLimit,
            "automatic dump dedupe cap")
        T.equal(PNC.AnimationTrace.Internal.autoDumped[
            firstFailureID .. "|setter_rejected"], nil,
            "old dedupe key evicted")
        T.truthy(PNC.AnimationTrace.Internal.autoDumped[
            lastFailureID .. "|setter_rejected"],
            "new dedupe key retained")
    end)

    T.test("client_animation_authority", function()
        -- uses shared kernel T
        local LUA_ROOT =
            T.path("ProjectHoomans", "client", "")
        local FILE = LUA_ROOT .. "PNC/PresenceSync/PresenceVisuals/"
            .. "PNC_ClientPresenceVisuals.lua"

        T.addPackagePaths()

        local calls = {
            apply = 0,
            clear = 0,
            finish = 0,
            maintain = 0,
            nativeStyle = 0,
            play = 0,
            pump = 0,
            sync = 0,
            lastPlayOptions = nil,
            lastMaintainOptions = nil,
        }
        local now = 1000
        local engineMovementActive
        local pumpReturnsActive = false

        PNC = {
            Const = {
                BODY_SHELL_VERSION = 1,
                BODY_TAG_VERSION = 1,
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            LiveBodyControl = {
                MaintainHumanizedBody = function(_, _, active)
                    engineMovementActive = active
                end,
            },
            Animation = {
                Apply = function() calls.apply = calls.apply + 1 end,
                ClearDowned = function() calls.clear = calls.clear + 1 end,
                FinishBump = function(zombie)
                    calls.finish = calls.finish + 1
                    zombie:getModData().PNC_BumpReleasePending = true
                end,
                PlayBump = function(zombie, _, anim, options)
                    calls.play = calls.play + 1
                    calls.lastPlayOptions = options
                    if zombie and zombie.setBumpType then
                        zombie:setBumpType(anim)
                    end
                end,
                MaintainBump = function(zombie, _record, anim, _leaseUntil, options)
                    calls.maintain = calls.maintain + 1
                    calls.lastMaintainOptions = options
                    if zombie and zombie.setBumpType then
                        zombie:setBumpType(anim)
                    end
                end,
                PumpBumpRelease = function()
                    calls.pump = calls.pump + 1
                    return pumpReturnsActive
                end,
                SyncNativeLocomotionStyle = function()
                    calls.nativeStyle = calls.nativeStyle + 1
                end,
                SyncLocomotion = function() calls.sync = calls.sync + 1 end,
            },
            ClientPresenceSync = {
                Internal = {
                    LogClientMotionDebug = function() end,
                },
            },
            BehaviorTreatment = {
                ResolveBandageAnimation = function(partId)
                    return partId == "Hand_L"
                        and "BandageLeftArm"
                        or "BandageUpperBody"
                end,
            },
        }

        T.load(FILE)

        local function body()
            local modData = {}
            return {
                getModData = function() return modData end,
                isDead = function() return false end,
                setFemaleEtc = function() end,
                setVariable = function() end,
            }
        end

        local attackSnapshot = {
            id = "authority",
            alive = true,
            attackMode = true,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "PNC_Attack1H1",
                attackActive = true,
                attackAnim = "PNC_Attack1H1",
                attackFinishAt = 1700,
                moving = false,
            },
        }

        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            body(),
            false
        )
        T.truthy(calls.play == 1, "single-player client did not render its attack snapshot")
        T.truthy(calls.pump == 0, "fresh local attack pumped before entering bump state")

        local sustainedLocalBody = body()
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            sustainedLocalBody,
            false
        )
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            sustainedLocalBody,
            false
        )
        T.truthy(calls.play == 2, "local attack snapshot replayed more than once")
        T.truthy(calls.pump == 1, "local client did not maintain its attack bump")

        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            body(),
            true
        )
        T.truthy(calls.play == 3, "remote replica did not replay the attack snapshot")
        T.truthy(calls.pump == 2, "remote replica did not maintain bump release")
        T.truthy(engineMovementActive == true,
            "remote attack did not retain its action-context update lease")

        local traversalAttackSnapshot = {
            id = "traversal_attack_authority",
            alive = true,
            attackMode = true,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "PNC_Attack1H1",
                attackActive = true,
                attackAnim = "PNC_Attack1H1",
                attackFinishAt = 1700,
                nativeTraversalActive = true,
                nativeTraversalState = "ClimbWindow",
                moving = false,
            },
        }
        local playsBeforeTraversal = calls.play
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            traversalAttackSnapshot,
            body(),
            true
        )
        T.truthy(calls.play == playsBeforeTraversal,
            "remote attack overwrote native traversal")

        local retryModData = {}
        local retryBumpType = ""
        local clearedBeforeRetry = false
        local retryBody = {
            getModData = function() return retryModData end,
            isDead = function() return false end,
            setFemaleEtc = function() end,
            setVariable = function() end,
            getActionStateName = function() return "idle" end,
            getBumpType = function() return retryBumpType end,
            setBumpType = function(_, value)
                if value == "" then
                    clearedBeforeRetry = true
                end
                retryBumpType = value
            end,
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            retryBody,
            true
        )
        now = now + 100
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            retryBody,
            true
        )
        T.truthy(calls.play == 5,
            "dropped MP attack bump was not re-armed once")
        T.truthy(clearedBeforeRetry,
            "idle MP selector did not receive a fresh transition edge")
        T.truthy(retryModData.PNC_ClientAttackRetries == 1,
            "MP attack bump re-arm was not bounded")
        now = now + 100
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            attackSnapshot,
            retryBody,
            true
        )
        T.truthy(calls.play == 5,
            "dropped MP attack bump re-armed more than once")

        local finishedLocalSnapshot = {
            id = attackSnapshot.id,
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 2,
            presenceState = "live",
            visualState = {
                anim = "Idle",
                attackActive = false,
                moving = false,
            },
        }
        local pumpsBeforeFinish = calls.pump
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            finishedLocalSnapshot,
            sustainedLocalBody,
            false
        )
        T.truthy(calls.finish == 1, "single-player client did not finish its attack bump")
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            finishedLocalSnapshot,
            sustainedLocalBody,
            false
        )
        T.truthy(calls.pump == pumpsBeforeFinish + 2,
            "single-player client did not pump pending bump release")

        local movingSnapshot = {
            id = "moving_authority",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "Walk",
                moveAnim = "Walk",
                moving = true,
                mode = "walk",
            },
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            movingSnapshot,
            body(),
            false
        )
        T.truthy(calls.apply == 0, "local authority gained a second locomotion owner")
        T.truthy(calls.sync == 0, "local authority resynchronized locomotion twice")

        local nativeReplica = body()
        local nativeSnapshot = {
            id = "native_replica",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "Run",
                moveAnim = "Run",
                moving = true,
                mode = "run",
                nativeMoveActive = true,
                nativeMoveRevision = 3,
            },
        }
        local appliesBeforeNative = calls.apply
        local syncsBeforeNative = calls.sync
        local clearsBeforeNative = calls.clear
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            nativeSnapshot,
            nativeReplica,
            true
        )
        T.truthy(engineMovementActive == true,
            "native MP movement did not retain engine body mode")
        T.truthy(calls.nativeStyle == 1,
            "native MP route did not receive presentation-only locomotion style")
        T.truthy(calls.apply == appliesBeforeNative and calls.sync == syncsBeforeNative,
            "native MP route invoked fake locomotion")
        T.truthy(calls.clear == clearsBeforeNative,
            "healthy native MP route was reset through ClearDowned")

        local releaseBody = body()
        releaseBody:getModData().PNC_BumpReleasePending = true
        local nativeStylesBeforeRelease = calls.nativeStyle
        pumpReturnsActive = true
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            nativeSnapshot,
            releaseBody,
            true
        )
        pumpReturnsActive = false
        T.truthy(calls.nativeStyle == nativeStylesBeforeRelease,
            "new MP locomotion snapshot overwrote the pending bump exit")

        local specialBody = body()
        local finishesBeforeSpecial = calls.finish
        local specialSnapshot = {
            id = "special_authority",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "PNC_ClimbFence",
                moving = false,
                specialActive = true,
                specialAnim = "PNC_ClimbFence",
                specialFinishAt = 1600,
            },
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            specialSnapshot,
            specialBody,
            false
        )
        specialSnapshot.visualState = {
            anim = "Idle",
            moving = false,
            specialActive = false,
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            specialSnapshot,
            specialBody,
            false
        )
        T.truthy(
            calls.finish == finishesBeforeSpecial,
            "local authority finished its server-owned special bump"
        )

        local treatmentBody = body()
        local treatmentSnapshot = {
            id = "treatment_replica",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            treatmentState = {
                phase = "bandaging",
                partId = "Hand_L",
                startedAt = 2000,
                finishAt = 7000,
            },
            visualState = {
                anim = "Idle",
                moving = false,
            },
        }
        local playsBeforeTreatment = calls.play
        local finishesBeforeTreatment = calls.finish
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            treatmentSnapshot,
            treatmentBody,
            true
        )
        T.truthy(calls.play == playsBeforeTreatment + 1,
            "MP treatment snapshot did not start its bandage animation")
        T.truthy(treatmentBody:getModData().PNC_ClientTreatmentAnimKey
                == "Hand_L:2000",
            "MP treatment animation key was not retained")
        T.truthy(engineMovementActive == true,
            "MP treatment animation did not retain engine action updates")

        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            treatmentSnapshot,
            treatmentBody,
            true
        )
        T.truthy(calls.play == playsBeforeTreatment + 1,
            "MP treatment animation was restarted on an unchanged snapshot")
        T.truthy(calls.maintain == 1,
            "MP treatment animation lease was not maintained")

        treatmentSnapshot.treatmentState = {
            phase = "idle",
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            treatmentSnapshot,
            treatmentBody,
            true
        )
        T.truthy(calls.finish == finishesBeforeTreatment + 1,
            "MP treatment completion did not release its bandage animation")

        local sceneBody = body()
        local sceneSnapshot = {
            id = "scene_replica",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "Surrender",
                moving = false,
                sceneActive = true,
                sceneId = "social.surrender",
                sceneBump = "Surrender",
                sceneRevision = 4,
                scenePlaybackRevision = 1,
                sceneStartedAt = 3000,
                sceneFinishAt = 0,
                sceneLoop = true,
                sceneBlocking = true,
            },
        }
        local playsBeforeScene = calls.play
        local maintainsBeforeScene = calls.maintain
        local finishesBeforeScene = calls.finish
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            sceneSnapshot,
            sceneBody,
            true
        )
        T.truthy(calls.play == playsBeforeScene + 1,
            "MP animation scene did not start its registered bump")
        T.truthy(sceneBody:getModData().PNC_ClientAnimationSceneKey
                == "social.surrender:4:1",
            "MP animation scene key was not retained")
        T.truthy(engineMovementActive == true,
            "MP animation scene did not retain engine action updates")

        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            sceneSnapshot,
            sceneBody,
            true
        )
        T.truthy(calls.play == playsBeforeScene + 1,
            "unchanged MP animation scene restarted")
        T.truthy(calls.maintain == maintainsBeforeScene + 1,
            "looping MP animation scene was not maintained")

        sceneSnapshot.visualState.sceneBump = "Sneeze"
        sceneSnapshot.visualState.scenePlaybackRevision = 2
        sceneSnapshot.visualState.sceneLoop = false
        sceneSnapshot.visualState.sceneFinishAt = 5000
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            sceneSnapshot,
            sceneBody,
            true
        )
        T.truthy(calls.play == playsBeforeScene + 2,
            "next primitive in an unchanged scene did not replay")
        T.truthy(sceneBody:getModData().PNC_ClientAnimationSceneKey
                == "social.surrender:4:2",
            "primitive playback revision was not retained")

        sceneSnapshot.visualState = {
            anim = "Idle",
            moving = false,
            sceneActive = false,
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            sceneSnapshot,
            sceneBody,
            true
        )
        T.truthy(calls.finish == finishesBeforeScene + 1,
            "MP animation scene did not release on stop")

        local sleepSceneBody = body()
        local sleepSceneSnapshot = {
            id = "sleep_scene_replica",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "Sleep",
                moving = false,
                sceneActive = true,
                sceneId = "facility.sleep.floor",
                sceneBump = "Sleep",
                sceneRevision = 6,
                scenePlaybackRevision = 1,
                sceneStartedAt = 3500,
                sceneFinishAt = 0,
                sceneLoop = true,
                sceneBlocking = true,
            },
        }
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            sleepSceneSnapshot,
            sleepSceneBody,
            true
        )
        T.equal(calls.lastPlayOptions.keepManagedUseless, true,
            "MP sleep scene did not retain managed-body isolation")
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            sleepSceneSnapshot,
            sleepSceneBody,
            true
        )
        T.equal(calls.lastMaintainOptions.keepManagedUseless, true,
            "MP sleep scene lease was not maintained with body isolation")

        -- A remote drink snapshot must remain retryable when a native passage still
        -- owns the body-local bump channel. Latching the scene key on a rejected
        -- PlayBump made the drink disappear from the animation path permanently.
        local deferredSceneBody = body()
        local originalPlayBump = PNC.Animation.PlayBump
        local deferredSceneSnapshot = {
            id = "deferred_drink_replica",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "Drink",
                moving = false,
                sceneActive = true,
                sceneId = "survival.drink.world",
                sceneBump = "Drink",
                sceneRevision = 1,
                scenePlaybackRevision = 1,
                sceneFinishAt = 5000,
                sceneLoop = false,
            },
        }
        PNC.Animation.PlayBump = function(zombie, recordView, anim, options)
            if anim == "Drink" then
                return false, "traversal_owner"
            end
            return originalPlayBump(zombie, recordView, anim, options)
        end
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            deferredSceneSnapshot,
            deferredSceneBody,
            true
        )
        T.equal(deferredSceneBody:getModData().PNC_ClientAnimationSceneKey,
            nil,
            "rejected drink scene was incorrectly latched as started")
        PNC.Animation.PlayBump = originalPlayBump
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            deferredSceneSnapshot,
            deferredSceneBody,
            true
        )
        T.truthy(deferredSceneBody:getModData().PNC_ClientAnimationSceneKey
                == "survival.drink.world:1:1",
            "deferred drink scene did not retry after traversal ownership ended")
    end)

    T.test("injury_observation_scene", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isServer = function() return true end
        isClient = function() return false end

        local helper = { id = "medic", alive = true, runtime = {} }
        local injured = { id = "injured", alive = true }
        local px = 1
        local player = { getX = function() return px end, getY = function() return 0 end, getZ = function() return 0 end }
        local observerBody = { getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end }
        local clock = 1000
        local closed, opened, mutations, memories = 0, 0, 0, 0
        local scene, activeBeat, handler
        local available = true
        local lastRole

        PNC = {
            Core = { IsAuthority = function() return true end, Now = function() return clock end },
            Const = { CMD_SEMANTIC_INTERACTION_LIFECYCLE = "semantic_interaction_lifecycle" },
            ServerCommandRouter = { Register = function(_, value) handler = value end },
            Registry = { GetLiveZombie = function() return observerBody end, Get = function(id) if id == injured.id then return injured end if id == helper.id then return helper end end },
            Relationships = { ApplyConversationEffect = function(observer, target, effect)
                T.equal(observer, injured.id)
                T.equal(target, "npc:" .. helper.id)
                T.equal(effect.memoryType, "injury_aid_received")
                memories = memories + 1
            end },
            PlayerCharacters = { GetEntityKey = function(value) if value == player then return "player:local" end end },
            Conversation = {
                Authority = { Internal = { ValidateLease = function(_, _, token) return token == "approved" end } },
                InteractionLifecyclePersistence = { Project = function() return { thread = { activeBeat = activeBeat } } end },
            },
            ConvoEngine = { CombatTargetCallouts = {
                _activeTriageScenes = {},
                HandoffInjuryBeatToScene = function(record, _, spec)
                    T.equal(record, helper)
                    T.equal(spec.participants[1], injured, "injured NPC joins the Scene")
                    opened = opened + 1
                    scene = { id = "triage-scene", closed = false, expiresAt = clock + 12000 }
                    PNC.ConvoEngine.CombatTargetCallouts._activeTriageScenes["triage-scene"] = scene
                    return scene
                end,
                ResolveSemanticLine = function(_, _, _, _, _, _, _, opts)
                    lastRole = opts.replyRole
                    return opts.replyRole
                end,
                DeliverBark = function(_, _, opts)
                    T.truthy(opts.audienceFilter(player))
                    T.falsy(opts.audienceFilter({}), "reply is private to the responding player")
                    activeBeat = { eventRef = opts.eventRef, responsePlanID = opts.responsePlanID, offerIDs = opts.offerIDs, flowID = opts.flowID }
                    return 1
                end,
            } },
        }

        package.loaded["PNC/ConvoEngine/Interaction/SceneRuntime"] = {
            Get = function() return scene end,
            Close = function() scene = nil; closed = closed + 1 end,
        }
        package.loaded["PNC/ConvoEngine/PNC_SemanticInjuryAid"] = {
            Offer = function(_, _, opts)
                T.equal(opts.action, "transfer_bandage")
                if available then return { action = "bandage_transfer", partID = "UpperLeg_R" } end
                return nil, "missing_bandage", { reason = "missing_bandage" }
            end,
            Execute = function(a, b, offer)
                T.equal(a, helper)
                T.equal(b, injured)
                T.equal(offer.action, "bandage_transfer")
                mutations = mutations + 1
                return true
            end,
        }

        local Offers = require "PNC/ConvoEngine/Dialogue/InjuryTriageOffers"
        local Observation = require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_ObservationScene"
        require "PNC/Networking/Handlers/PNC_ServerSemanticInteractionLifecycleCommandHandler"

        local function start()
            Observation.Bind(helper, injured, "visible-injury:" .. tostring(clock), "UpperLeg_R", clock)
            activeBeat = {
                eventRef = helper.runtime.activeInjuryObservation.ref, flowID = Offers.FLOW_ID,
                responsePlanID = Offers.PlanID(Offers.INITIAL_NODE), offerIDs = Offers.IDs(Offers.INITIAL_NODE),
            }
        end

        local function choose(action, token, eventRef)
            return handler(player, {
                requestID = "a-turn-" .. tostring(clock), npcID = helper.id, token = token or "approved",
                interaction = { act = "INFORM", topic = "combat_injury", offerID = "combat.injury." .. action,
                    offerEventRef = eventRef or (activeBeat and activeBeat.eventRef) },
            })
        end

        start()
        T.equal(#activeBeat.offerIDs, 5, "initial observation uses five authored reply offers")
        T.equal(choose("observation_accept_aid").accepted, false, "accept must belong to active response plan")
        T.equal(choose("observation_no_dressing", "forged").accepted, false, "server lease checked before admission")
        T.equal(choose("observation_no_dressing").accepted, true)
        T.equal(lastRole, "aid_supply_offer")
        T.equal(opened, 1)
        T.equal(mutations, 0, "offer has no gameplay effect")
        T.equal(#activeBeat.offerIDs, 3, "confirmation and two declines come from the second authored node")
        clock = 1200
        T.equal(choose("observation_accept_aid").accepted, true)
        T.equal(lastRole, "aid_taken")
        T.equal(mutations, 1)
        T.equal(PNC.ConvoEngine.CombatTargetCallouts._activeTriageScenes["triage-scene"] == nil, false, "completed aid opens bounded follow-up replies")
        T.equal(memories, 1, "committed aid records one directed relationship consequence")
        T.equal(#activeBeat.offerIDs, 3)
        T.equal(choose("observation_accept_aid").accepted, false, "consumed offer cannot replay")
        T.equal(choose("observation_thanks").accepted, true)
        T.equal(lastRole, "aid_gratitude")
        T.equal(PNC.ConvoEngine.CombatTargetCallouts._activeTriageScenes["triage-scene"], nil)
        T.equal(memories, 1, "gratitude does not create a second gameplay memory")

        clock, available = 1500, false
        start()
        T.equal(choose("observation_no_dressing").accepted, true)
        T.equal(lastRole, "aid_no_supply")
        T.equal(mutations, 1, "missing inventory never dispatches a transfer")
        T.equal(PNC.ConvoEngine.CombatTargetCallouts._activeTriageScenes["triage-scene"], nil)
        T.equal(memories, 1, "ordinary no-supply response has no durable memory")

        clock, px = 1600, 13
        start()
        T.equal(choose("observation_known", "").accepted, false, "ambient replies validate current player distance")
        px = 1
        T.equal(choose("observation_known", "", "other-beat").accepted, false, "ambient reply must name its own current Beat")
        T.equal(choose("observation_known", "").accepted, true, "a nearby player can answer the server-admitted ambient Beat")
    end)

    T.test("player_animation_catalog", function()
        -- uses shared kernel T
        local CATALOG_FILE =
            T.path("ProjectHoomans", "client", "PNC/Debug/")
                .. "PNC_PlayerAnimationDebugCatalog.lua"

        PNC = {}
        T.load(CATALOG_FILE)

        local catalog = PNC.PlayerAnimationDebugCatalog
        T.truthy(catalog.generatedCount == #catalog.entries,
            "player catalog count mismatch")
        T.truthy(catalog.generatedCount > 0,
            "player catalog is empty")
        T.equal(catalog.sourceCounts.player_native, 443,
            "native player catalog count changed unexpectedly")
        T.equal(catalog.sourceCounts.player_mod, 244,
            "mod player catalog count mismatch")
        T.equal(catalog.sourceCounts.zombie, 436,
            "zombie catalog count mismatch")
        T.truthy(catalog.bridgeCount > 0, "player bridge catalog is empty")

        local lootHigh
        local bandageUpper
        local clap
        local zombieChop
        local zombieAttack
        local zombiePathfind
        local zombieUnsupported
        local zombieSleepBed
        local zombieSit
        local zombieAwakeBed
        local nativeSatChair
        local nativeSatChairIn
        for _, entry in ipairs(catalog.entries) do
            if entry.file == "LootHigh.xml" then lootHigh = entry end
            if entry.file == "BandageUpperBody.xml" then bandageUpper = entry end
            if entry.file == "clap.xml" then clap = entry end
            if entry.source == "zombie" and entry.node == "PNC_Anim_ChopTree"
            then
                zombieChop = entry
            end
            if entry.source == "zombie" and entry.node == "PNC_Anim_Attack2H4"
            then
                zombieAttack = entry
            end
            if entry.source == "zombie" and entry.sourceState == "zombie/pathfind"
                and entry.node == "PNC_Anim_Walk2handed"
            then
                zombiePathfind = entry
            end
            if entry.source == "zombie" and entry.playable ~= true
            then
                zombieUnsupported = entry
            end
            if entry.source == "zombie" and entry.node == "PNC_Anim_SleepBed"
            then
                zombieSleepBed = entry
            end
            if entry.source == "zombie" and entry.node == "PNC_Anim_Sit"
            then
                zombieSit = entry
            end
            if entry.source == "zombie" and entry.node == "PNC_Anim_AwakeBed"
            then
                zombieAwakeBed = entry
            end
            if entry.source == "player_native" and entry.file == "SatChair.xml"
            then
                nativeSatChair = entry
            end
            if entry.source == "player_native" and entry.file == "SatChairIn.xml"
            then
                nativeSatChairIn = entry
            end
        end

        T.truthy(lootHigh, "LootHigh player action is missing")
        T.equal(lootHigh.action, "Loot", "LootHigh action context mismatch")
        T.equal(lootHigh.sourceState, "player/actions",
            "native action source state mismatch")
        T.equal(lootHigh.anim, "Bob_IdleLooting_High", "LootHigh clip mismatch")
        T.equal(lootHigh.variables[1].name, "LootPosition",
            "LootHigh selector name mismatch")
        T.equal(lootHigh.variables[1].value, "High",
            "LootHigh selector value mismatch")
        T.truthy(bandageUpper, "BandageUpperBody player action is missing")
        T.equal(bandageUpper.action, "Bandage",
            "BandageUpperBody action context mismatch")
        T.equal(bandageUpper.variables[1].name, "BandageType",
            "BandageUpperBody selector name mismatch")
        T.equal(bandageUpper.variables[1].value, "UpperBody",
            "BandageUpperBody selector value mismatch")
        T.truthy(clap, "clap player emote is missing")
        T.equal(clap.mode, "emote", "clap emote mode mismatch")
        T.equal(clap.emote, "clap", "clap emote key mismatch")
        T.equal(clap.anim, "Bob_EmoteClap", "clap emote clip mismatch")
        T.truthy(clap.looped, "clap inherited engine loop default mismatch")

        T.falsy(zombieChop,
            "zombie chop-tree duplicate was redundantly re-added to player catalog")

        T.truthy(zombieAttack, "zombie attack animation is missing")
        T.equal(zombieAttack.route, "player_bridge",
            "zombie attack did not receive player bridge route")
        T.truthy(zombieAttack.playable,
            "zombie attack bridge is not playable")

        T.truthy(zombiePathfind, "zombie pathfind animation is missing")
        T.equal(zombiePathfind.route, "player_bridge",
            "zombie pathfind did not receive player bridge route")
        T.truthy(zombiePathfind.playable,
            "zombie pathfind bridge is not playable")

        T.truthy(zombieUnsupported,
            "catalog has no explicit no-clip zombie audit row")
        T.equal(catalog.dedupe.zombieRowsRemoved, 361,
            "resolved player/zombie duplicate row count changed unexpectedly")
        T.equal(catalog.dedupe.zombieClipsRemoved, 108,
            "resolved player/zombie duplicate clip count changed unexpectedly")
        T.equal(catalog.bridgeCount, 673,
            "non-duplicate resolved player/zombie clips should have bridges")
        T.equal(catalog.fullBodyBridgeCount, 29,
            "full-body zombie bridge count changed unexpectedly")

        T.truthy(nativeSatChair, "native chair-sit animation is missing")
        T.equal(nativeSatChair.mode, "emote",
            "chair-sit preview did not use the full-body emote bridge")
        T.equal(nativeSatChair.route, "player_emote_bridge",
            "chair-sit preview did not use the full-body bridge route")
        T.truthy(nativeSatChair.fullBody,
            "chair-sit preview was not marked full-body")
        T.falsy(nativeSatChair.action,
            "chair-sit preview incorrectly used the action selector")
        T.contains(nativeSatChair.bridgePath, "player/emote/",
            "chair-sit bridge was not emitted into the player emote graph")

        T.truthy(nativeSatChairIn, "native chair-sit-in animation is missing")
        T.equal(nativeSatChairIn.mode, "emote",
            "chair-sit-in preview did not use the full-body emote bridge")
        T.falsy(nativeSatChairIn.looped,
            "chair-sit-in source unexpectedly became looped")

        T.truthy(zombieSleepBed, "zombie sleep-bed animation is missing")
        T.equal(zombieSleepBed.mode, "emote",
            "sleep-bed preview did not use the player emote state")
        T.equal(zombieSleepBed.route, "player_emote_bridge",
            "sleep-bed preview did not use the full-body bridge route")
        T.truthy(zombieSleepBed.fullBody,
            "sleep-bed preview was not marked full-body")
        T.falsy(zombieSleepBed.action,
            "sleep-bed preview incorrectly used an action selector")
        T.contains(zombieSleepBed.bridgePath, "player/emote/",
            "sleep-bed bridge was not emitted into the player emote graph")

        T.truthy(zombieSit, "zombie ground-sit animation is missing")
        T.equal(zombieSit.mode, "emote",
            "ground-sit preview did not use the player emote state")
        T.truthy(zombieSit.fullBody,
            "ground-sit preview was not marked full-body")

        T.truthy(zombieAwakeBed, "zombie awake-bed animation is missing")
        T.falsy(zombieAwakeBed.looped,
            "awake-bed source unexpectedly became looped")

        local bridgeSource = T.read("ProjectHoomans", "common",
            "AnimSets/player/actions/" .. zombieAttack.bridgeFile)
        T.contains(bridgeSource, "<m_Name>" .. zombieAttack.action .. "</m_Name>",
            "bridge node name mismatch")
        T.contains(bridgeSource, "<m_AnimName>" .. zombieAttack.anim .. "</m_AnimName>",
            "bridge clip mismatch")
        T.contains(bridgeSource, "<m_Name>PerformingAction</m_Name>",
            "bridge does not use the player action selector")
        T.contains(bridgeSource, "<m_Value>" .. zombieAttack.action .. "</m_Value>",
            "bridge action selector value mismatch")
        T.contains(zombieAttack.action, "PNC_PH_",
            "bridge action does not use the compact PNC namespace")
        T.falsy(string.find(bridgeSource, "BumpType", 1, true),
            "bridge leaked the zombie BumpType condition")
        T.falsy(string.find(bridgeSource, "PNCActor", 1, true),
            "bridge leaked the zombie actor condition")
        T.falsy(string.find(bridgeSource, "BumpAnimFinished", 1, true),
            "bridge leaked the zombie completion event")

        local fullBodyBridgeSource = T.read("ProjectHoomans", "common",
            "AnimSets/player/emote/" .. zombieSleepBed.bridgeFile)
        T.contains(fullBodyBridgeSource,
            "<m_Name>" .. zombieSleepBed.emote .. "</m_Name>",
            "full-body bridge node name mismatch")
        T.contains(fullBodyBridgeSource, "<m_Name>emote</m_Name>",
            "full-body bridge does not use the player emote selector")
        T.contains(fullBodyBridgeSource, "<boneName>Bip01</boneName>",
            "full-body bridge does not mask from the skeleton root")
        T.contains(fullBodyBridgeSource, "<includeDescendants>true</includeDescendants>",
            "full-body bridge does not include skeleton descendants")
        T.falsy(string.find(fullBodyBridgeSource, "PerformingAction", 1, true),
            "full-body bridge fell back to the action selector")

        local oneShotBridgeSource = T.read("ProjectHoomans", "common",
            "AnimSets/player/emote/" .. zombieAwakeBed.bridgeFile)
        T.contains(oneShotBridgeSource, "<m_EventName>EmoteFinishing</m_EventName>",
            "one-shot full-body bridge cannot leave PlayerEmoteState")

        local chairBridgeSource = T.read("ProjectHoomans", "common",
            "AnimSets/player/emote/" .. nativeSatChair.bridgeFile)
        T.contains(chairBridgeSource, "<m_Name>emote</m_Name>",
            "chair-sit bridge does not use the player emote selector")
        T.contains(chairBridgeSource, "<m_AnimName>Bob_SatChair</m_AnimName>",
            "chair-sit bridge clip mismatch")
        T.falsy(string.find(chairBridgeSource, "SatChairStarted", 1, true),
            "chair-sit bridge leaked the furniture-state condition")

        for nodeName, expectedAnim in pairs({
            PNC_Anim_SuicideHandgun = "Bob_Suicide_Handgun",
            PNC_Anim_SuicideHandgun02 = "Bob_Suicide_Handgun02",
            PNC_Anim_SuicideHandgun03 = "Bob_Suicide_Handgun03",
            PNC_Anim_SuicideRifle = "Bob_Suicide_Rifle",
        }) do
            local entry
            for _, candidate in ipairs(catalog.entries) do
                if candidate.source == "zombie" and candidate.node == nodeName then
                    entry = candidate
                    break
                end
            end
            T.truthy(entry, "suicide player catalog entry missing: " .. nodeName)
            T.equal(entry.anim, expectedAnim, "suicide player clip mismatch: " .. nodeName)
            T.equal(entry.route, "player_emote_bridge",
                "suicide player preview should use full-body emote bridge: " .. nodeName)
            T.truthy(entry.playable == true, "suicide player entry must be playable: " .. nodeName)
        end
    end)

    T.test("player_animation_debug", function()
        -- uses shared kernel T
        local PLAYER_FILE =
            T.path("ProjectHoomans", "client", "PNC/Debug/")
                .. "PNC_PlayerAnimationDebug.lua"

        local now = 1000
        local seated = false
        local dead = false
        local localPlayer = true
        local state = {
            variables = {},
            reportedEvent = nil,
            actionName = nil,
            emote = nil,
            emotePlaying = false,
            cancelPressed = false,
            cleared = {},
        }

        local queue = { queue = {}, current = nil }
        local player

        local function newClass(parent)
            local class = {}
            setmetatable(class, { __index = parent })
            class.__index = class
            function class:derive()
                return newClass(self)
            end
            return class
        end

        ISBaseTimedAction = newClass({})

        function ISBaseTimedAction.new(self, character)
            local action = setmetatable({ character = character, maxTime = -1 }, self)
            return action
        end

        function ISBaseTimedAction:forceStop()
            self.action.forceStop = true
        end

        function ISBaseTimedAction:setActionAnim(name)
            self.action:setActionAnim(name)
        end

        function ISBaseTimedAction:setAnimVariable(name, value)
            self.action:setAnimVariable(name, value)
        end

        function ISBaseTimedAction:setOverrideHandModels(primary, secondary)
            self.action:setOverrideHandModels(primary, secondary)
        end

        function ISBaseTimedAction:getDuration()
            return self.maxTime
        end

        function ISBaseTimedAction:beginAddingActions()
            self._isAddingActions = true
            self._numAddedActions = 0
        end

        function ISBaseTimedAction:endAddingActions()
            self._isAddingActions = nil
            self._numAddedActions = nil
        end

        function ISBaseTimedAction:begin()
            local owner = self
            self.action = {
                forceStop = false,
                getCurrentTime = function() return 0 end,
                setActionAnim = function(_, name)
                    state.actionName = name
                    state.variables.PerformingAction = name
                    owner.animVariables = owner.animVariables or {}
                    owner.animVariables[#owner.animVariables + 1] = "PerformingAction"
                end,
                setAnimVariable = function(_, name, value)
                    state.variables[name] = value
                    owner.animVariables = owner.animVariables or {}
                    owner.animVariables[#owner.animVariables + 1] = name
                end,
                setOverrideHandModels = function() end,
                stop = function() owner:stop() end,
            }
            self:start()
        end

        function ISBaseTimedAction:stop()
            for _, name in ipairs(self.animVariables or {}) do
                state.variables[name] = nil
                state.cleared[name] = true
            end
            state.variables.IsPerformingAnAction = false
            queue.queue = {}
            queue.current = nil
        end

        function ISBaseTimedAction:perform()
            table.remove(queue.queue, 1)
            queue.current = queue.queue[1]
            if queue.current then queue.current:begin() end
        end

        ISTimedActionQueue = {
            getTimedActionQueue = function() return queue end,
            add = function(action)
                local current = queue.queue[1]
                if current and current._isAddingActions then
                    table.insert(queue.queue, 2 + (current._numAddedActions or 0),
                        action)
                    current._numAddedActions = (current._numAddedActions or 0) + 1
                else
                    queue.queue[#queue.queue + 1] = action
                    if not queue.current then
                        queue.current = action
                        action:begin()
                    end
                end
                return queue
            end,
        }

        function getSpecificPlayer(index)
            return index == 0 and player or nil
        end

        player = {
            isLocalPlayer = function() return localPlayer end,
            isDead = function() return dead end,
            isSeatedInVehicle = function() return seated end,
            getUsername = function() return "TestPlayer" end,
            reportEvent = function(_, event) state.reportedEvent = event end,
            playEmote = function(_, emote)
                state.emote = emote
                state.emotePlaying = true
            end,
            setVariable = function(_, name, value)
                state.variables[name] = value
                if name == "EmotePlaying" then state.emotePlaying = value end
            end,
            getVariableString = function(_, name)
                return name == "emote" and state.emote or ""
            end,
            getVariableBoolean = function(_, name)
                return name == "EmotePlaying" and state.emotePlaying or false
            end,
            pressedCancelAction = function() return state.cancelPressed end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
            },
            PlayerAnimationDebugCatalog = {
                entries = {},
                stateCounts = {},
            },
        }

        PsychopatzCore = {}
        Events = nil
        function require() return true end
        T.load("PsychopatzCore", "root",
            "client/PsychopatzCore/Animation/PsychopatzPlayerAnimationController.lua")
        T.load(PLAYER_FILE)

        local source = T.read(PLAYER_FILE)
        T.falsy(string.find(source, "pcall", 1, true),
            "player debugger must not use pcall")
        T.falsy(string.find(source, "AnimationPlayer", 1, true),
            "player debugger must not use raw AnimationPlayer access")

        local playerDebug = PNC.PlayerAnimationDebug
        local initialRuntime = playerDebug.Runtime()
        T.truthy(initialRuntime.playerAvailable,
            "runtime incorrectly reported no local player before preview")
        T.truthy(initialRuntime.playerReady,
            "runtime incorrectly reported local player as not ready before preview")
        T.equal(initialRuntime.playerName, "TestPlayer",
            "runtime did not report the resolved local player before preview")

        local entry = {
            state = "Loot",
            folder = "actions",
            file = "LootHigh.xml",
            node = "LootHigh",
            anim = "Bob_IdleLooting_High",
            action = "Loot",
            speed = 0.8,
            looped = false,
            playable = true,
            variables = {
                { name = "LootPosition", kind = "STRING", value = "High" },
            },
        }

        local ok, reason = playerDebug.Play(entry)
        T.truthy(ok and reason == "player_action_started",
            "player action did not start")
        T.equal(state.actionName, "Loot", "wrong PerformingAction was selected")
        T.equal(state.variables.LootPosition, "High",
            "player action selector was not applied")
        T.equal(state.reportedEvent, "EventLootItem",
            "Loot action event was not reported")
        T.equal(playerDebug.Runtime().mode, "player_action_context",
            "player action context mode was not reported")
        T.equal(playerDebug.Runtime().requestedClip, entry.anim,
            "selected player clip was not reported")

        ok, reason = playerDebug.SetLoopEnabled(true)
        T.truthy(ok and reason == "loop_enabled", "loop mode did not enable")
        T.truthy(playerDebug.Runtime().loopRequested,
            "active player action did not receive loop mode")
        T.truthy(playerDebug.active.action.loopRequested,
            "timed action did not receive loop mode")
        local previousAction = playerDebug.active.action
        previousAction:perform()
        T.truthy(playerDebug.active and playerDebug.active.action ~= previousAction,
            "looped player action was not requeued")
        T.equal(playerDebug.Runtime().loopCount, 1,
            "looped player action repeat was not counted")
        playerDebug.SetLoopEnabled(false)
        T.falsy(playerDebug.Runtime().loopRequested,
            "active player action loop mode did not disable")

        ok, reason = playerDebug.Play(entry)
        T.falsy(ok, "busy player action was replaced unexpectedly")
        T.equal(reason, "player_action_busy", "wrong busy-player refusal")

        playerDebug.Stop("test_stop")
        T.falsy(playerDebug.active, "player action survived stop")
        T.equal(state.variables.LootPosition, nil,
            "debug selector was not cleared by action cleanup")
        T.equal(state.variables.PerformingAction, nil,
            "PerformingAction was not cleared by action cleanup")
        T.truthy(state.cleared.LootPosition,
            "debug action did not register its selector for cleanup")

        local emoteEntry = {
            state = "Emote",
            mode = "emote",
            folder = "emote",
            file = "clap.xml",
            node = "clap",
            emote = "clap",
            anim = "Bob_EmoteClap",
            speed = 1.0,
            looped = true,
            playable = true,
        }

        ok, reason = playerDebug.Play(emoteEntry)
        T.truthy(ok and reason == "player_emote_started",
            "player emote did not start")
        T.equal(state.emote, "clap", "wrong player emote was selected")
        T.truthy(state.emotePlaying, "player emote was not marked as playing")
        T.equal(playerDebug.Runtime().mode, "player_emote_state",
            "player emote state mode was not reported")
        T.equal(playerDebug.Runtime().requestedEmote, "clap",
            "selected emote key was not reported")

        playerDebug.SetLoopEnabled(true)
        T.truthy(playerDebug.Runtime().loopRequested,
            "active player emote did not receive loop mode")
        state.emotePlaying = false
        playerDebug.Maintain()
        T.truthy(state.emotePlaying, "looped player emote was not replayed")
        T.equal(playerDebug.Runtime().loopCount, 1,
            "looped player emote repeat was not counted")

        state.cancelPressed = true
        state.emotePlaying = false
        playerDebug.Maintain()
        T.falsy(playerDebug.active,
            "player emote loop ignored the native cancel action")
        T.equal(playerDebug.Runtime().result.reason, "player_emote_cancelled",
            "wrong player emote cancellation result")
        state.cancelPressed = false

        playerDebug.Stop("test_emote_stop")
        T.falsy(state.emotePlaying, "player emote survived stop")
        T.falsy(playerDebug.active, "player emote survived stop")
        playerDebug.SetLoopEnabled(false)

        ok, reason = playerDebug.Replay()
        T.falsy(ok, "replay started without an active preview")
        T.equal(reason, "nothing_playing", "wrong no-preview replay result")

        seated = true
        ok, reason = playerDebug.Play(entry)
        T.falsy(ok, "seated player was allowed to start a preview")
        T.equal(reason, "player_seated_in_vehicle", "wrong seated-player refusal")
        seated = false

        dead = true
        ok, reason = playerDebug.Play(entry)
        T.falsy(ok, "dead player was allowed to start a preview")
        T.equal(reason, "player_is_dead", "wrong dead-player refusal")
        dead = false

        localPlayer = false
        ok, reason = playerDebug.Play(entry)
        T.falsy(ok, "non-local player was allowed to start a preview")
        T.equal(reason, "player_is_not_local", "wrong non-local-player refusal")
        localPlayer = true
    end)

    T.test("presentation_animation", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local FILE = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_PresentationAnimations.lua"
        )

        local now = 1000
        local requests = {}

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = { Now = function() return now end },
            AnimationScenes = {
                Request = function(record, body, sceneID, options)
                    requests[#requests + 1] = {
                        record = record,
                        body = body,
                        sceneID = sceneID,
                        options = options,
                    }
                    return true, { id = sceneID }
                end,
            },
            LiveBodyControl = {
                GetActionStateName = function(body)
                    return body.actionState or ""
                end,
                IsPresentationCombatActive = function(record)
                    return record.combat == true
                end,
                IsSeated = function(record)
                    return record.seated == true
                end,
                IsSleeping = function(record)
                    return record.sleeping == true
                end,
            },
        }

        local Presentation = T.load(FILE)
        local body = {
            getModData = function()
                return {}
            end,
            isDead = function()
                return false
            end,
        }

        local function record(extra)
            local value = {
                id = "npc-1",
                alive = true,
                presenceState = "live",
                health = { state = "normal" },
                runtime = {},
            }
            for key, item in pairs(extra or {}) do value[key] = item end
            return value
        end

        local idle = record()
        local started, result = Presentation.Request(
            idle,
            body,
            "greeting.wavehi",
            { now = now, eventID = "message-1" }
        )
        T.truthy(started, "idle NPC did not accept the presentation reaction")
        T.equal(result.id, "social.reaction.wavehi",
            "presentation reaction selected the wrong scene")
        T.equal(requests[1].options.durationMs, 2200,
            "presentation reaction did not carry its bounded duration")

        local duplicate, duplicateReason = Presentation.Request(
            idle,
            body,
            "greeting.wavehi",
            { now = now, eventID = "message-1" }
        )
        T.falsy(duplicate, "the same delivered message was presented twice")
        T.equal(duplicateReason, "duplicate_event",
            "duplicate presentation did not report its reason")
        T.equal(#requests, 1, "duplicate presentation reached the scene arbiter")

        local rejected = {
            { record({ runtime = { pathing = { phase = "active" } } }), "movement",
              "moving NPC was not protected" },
            { record({ combat = true }), "combat", "combat NPC was not protected" },
            { record({ seated = true }), "seated", "seated NPC was not protected" },
            { record({ sleeping = true }), "sleeping", "sleeping NPC was not protected" },
            { record({ runtime = { facilityActivity = { kind = "craft" } } }),
              "facility_activity", "facility activity was not protected" },
        }
        for index = 1, #rejected do
            local item = rejected[index]
            local accepted, reason = Presentation.Request(
                item[1],
                body,
                "greeting.wavehi",
                { now = now, eventID = "rejected-" .. tostring(index) }
            )
            T.falsy(accepted, item[3])
            T.equal(reason, item[2], item[3] .. " reported the wrong reason")
        end

        body.actionState = "attack"
        local attacking, attackReason = Presentation.Request(
            record(),
            body,
            "greeting.wavehi",
            { now = now, eventID = "attack-1" }
        )
        T.falsy(attacking, "attacking NPC was not protected")
        T.equal(attackReason, "action_state",
            "attacking NPC reported the wrong protection reason")
    end)

    T.test("server_presentation_animation", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local FILE = T.path(
            "ProjectHoomans",
            "server",
            "PNC/Networking/Handlers/PNC_ServerPresentationAnimationCommandHandler.lua"
        )

        local registered
        local requests = {}
        local body = {}
        local record = { id = "npc-1", presenceState = "live" }

        PNC = {
            Const = {
                CMD_NPC_PRESENTATION_ANIMATION = "NPCPresentationAnimation",
            },
            ServerCommandRouter = {
                Register = function(command, handler)
                    registered = { command = command, handler = handler }
                end,
            },
            Registry = {
                Get = function(npcID)
                    if npcID == "npc-1" then return record end
                    return nil
                end,
                GetLiveZombie = function(npcID)
                    if npcID == "npc-1" then return body end
                    return nil
                end,
            },
            PresentationAnimations = {
                Get = function(animationID)
                    if animationID == "greeting.wavehi" then
                        return { id = animationID }
                    end
                    return nil
                end,
                Request = function(targetRecord, targetBody, animationID, options)
                    requests[#requests + 1] = {
                        record = targetRecord,
                        body = targetBody,
                        animationID = animationID,
                        options = options,
                    }
                    return true, "started"
                end,
            },
            Conversation = {
                Authority = {
                    Internal = {
                        ValidateLease = function(player, targetRecord, token)
                            if token ~= "lease-1" then return false, "invalid_lease" end
                            return true, nil
                        end,
                    },
                },
            },
        }

        local handle = T.load(FILE)
        T.truthy(registered, "server handler did not register")
        T.equal(registered.command, "NPCPresentationAnimation",
            "server handler registered the wrong command")
        T.equal(handle, registered.handler, "server handler did not return itself")

        local denied, deniedReason = registered.handler("player-1", {
            id = "npc-1",
            animationID = "greeting.wavehi",
            eventID = "message-1",
            token = "wrong-token",
        })
        T.falsy(denied, "unleased client request reached live presentation")
        T.equal(deniedReason, "invalid_lease",
            "unleased request reported the wrong reason")
        T.equal(#requests, 0, "unleased request reached the animation arbiter")

        local accepted, acceptedReason = registered.handler("player-1", {
            npcID = "npc-1",
            animation = "greeting.wavehi",
            eventID = "message-1",
            token = "lease-1",
        })
        T.truthy(accepted, "leased client request was rejected")
        T.equal(acceptedReason, "started", "leased request returned the wrong result")
        T.equal(#requests, 1, "leased request did not reach the animation arbiter")
        T.equal(requests[1].options.eventID, "message-1",
            "server handler did not forward the message identity")

        local unknown, unknownReason = registered.handler("player-1", {
            id = "npc-1",
            animationID = "unregistered.animation",
            eventID = "message-2",
            token = "lease-1",
        })
        T.falsy(unknown, "unregistered animation was accepted")
        T.equal(unknownReason, "animation_not_registered",
            "unregistered animation reported the wrong reason")
    end)

    T.test("survival_animation_sequences", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local scenes = {}
        PNC = {
            AnimationScenes = {
                Register = function(id, definition)
                    scenes[id] = definition
                    return true, definition
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationSceneDefinitions.lua")

        local eat = scenes["survival.eat.inventory"]
        T.equal(#eat.steps, 5, "eating scene has five ordered steps")
        T.equal(eat.steps[1].bump, "Eat", "eating starts with Eat")
        T.equal(eat.steps[2].bump, "Eat", "eating repeats Eat twice")
        T.equal(eat.steps[3].bump, "Eat", "eating repeats Eat three times")
        T.equal(eat.steps[4].bump, "WipeBrow", "eating then wipes brow")
        T.equal(eat.steps[5].bump, "WipeHead", "eating finishes by wiping head")

        local inventoryDrink = scenes["survival.drink.inventory"]
        local worldDrink = scenes["survival.drink.world"]
        for _, drink in ipairs({ inventoryDrink, worldDrink }) do
            T.equal(#drink.steps, 3, "drinking scene has three ordered steps")
            T.equal(drink.steps[1].bump, "Drink", "drinking starts with Drink")
            T.equal(drink.steps[2].bump, "WipeBrow", "drinking then wipes brow")
            T.equal(drink.steps[3].bump, "WipeHead", "drinking finishes by wiping head")
        end

        PNC.OrderSystem = {
            RegisterNormalizer = function() end,
            SetOrder = function() end,
        }
        PNC.JobSystem = { RegisterOrder = function() end }
        PNC.BehaviorRegistry = { Register = function() end }
        PNC.Core = { Distance = function() return 0 end }
        PNC.NeedsUtils = { WorldAgeHours = function() return 1 end }
        PNC.NeedFacilityEffects = {
            Tick = function() return true, true, "NEED_COMPLETE" end,
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/PNC_FacilityJobs_Definitions.lua")
        T.autoLoadDir("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Api.lua")

        local foodDefinition = PNC.FacilityJobDefinitions.Get("food.dine")
        T.equal(foodDefinition.sceneId, "survival.eat.inventory",
            "home dining uses the eating sequence")
        T.truthy(foodDefinition.completeWithScene,
            "home dining waits for its complete animation scene")
        T.truthy(PNC.FacilityJobDefinitions.Get(
            "survival.eat.inventory").completeWithScene,
            "follower eating waits for its complete animation scene")
        T.truthy(PNC.FacilityJobDefinitions.Get(
            "survival.drink.inventory").completeWithScene,
            "inventory drinking waits for its complete animation scene")
        T.truthy(PNC.FacilityJobDefinitions.Get(
            "survival.drink.world").completeWithScene,
            "world drinking waits for its complete animation scene")
        T.equal(PNC.FacilityJobDefinitions.Get(
            "survival.drink.inventory").primitiveNeed, "thirst",
            "inventory drinking consumes through the hydration supply path")
        T.equal(PNC.FacilityJobDefinitions.Get(
            "survival.drink.world").needEffect, "world_water",
            "world drinking commits against the live source")

        local record = {
            id = "npc:sequence",
            runtime = { facilityActivity = {
                capability = "survival.eat.inventory",
                sceneId = "survival.eat.inventory",
                reservationId = "",
                taskLeaseId = "lease:eat",
            } },
        }
        local keepPlaying = PNC.FacilityJobs.OnSceneTick(record, {}, {
            id = "survival.eat.inventory",
        }, 1000)
        T.truthy(keepPlaying,
            "completed food effect keeps the visual sequence playing")
        T.truthy(record.runtime.facilityActivity.completionRequested,
            "food task records completion while wipe steps continue")

        -- A failed delayed effect must stop the scene without advertising completion;
        -- otherwise task reevaluation can keep the failed lease alive.
        local originalNeedEffectTick = PNC.NeedFacilityEffects.Tick
        PNC.NeedFacilityEffects.Tick = function()
            return false, false, "WATER_CONTAINER_FULL"
        end
        record.runtime.facilityActivity = {
            capability = "survival.fill.water",
            sceneId = "survival.fill.water",
            reservationId = "", taskLeaseId = "lease:failed-effect",
            resourceKind = "water_refill",
        }
        local failedSceneResult = PNC.FacilityJobs.OnSceneTick(record, {}, {
            id = "survival.fill.water",
        }, 1500)
        T.falsy(failedSceneResult, "failed refill effect stops the scene")
        T.equal(record.runtime.facilityActivity.failedReason,
            "WATER_CONTAINER_FULL",
            "failed refill effect preserves its transaction reason")
        T.falsy(record.runtime.facilityActivity.completionRequested,
            "failed refill effect is not mislabeled as completed")
        PNC.NeedFacilityEffects.Tick = originalNeedEffectTick

        record.runtime.facilityActivity = {
            capability = "sleep", sceneId = "facility.sleep.floor",
            reservationId = "", taskLeaseId = "",
        }
        T.falsy(PNC.FacilityJobs.OnSceneTick(record, {}, {
            id = "facility.sleep.floor",
        }, 2000), "non-sequenced needs retain immediate completion")

        local movedTo
        PNC.Core.Distance = function(ax, ay, bx, by)
            local dx, dy = ax - bx, ay - by
            return math.sqrt(dx * dx + dy * dy)
        end
        PNC.PathService = {
            Reset = function() end,
            Commands = {
                Reset = function(pathRecord)
                    pathRecord.runtime.pathing = nil
                end,
            },
        }
        PNC.BehaviorCommon = {
            ClearCombatTarget = function() end,
            MoveRecord = function(_, _, x, y, z)
                movedTo = { x = x, y = y, z = z }
            end,
        }
        record.orderSpec = {
            kind = "facility_activity", capability = "survival.drink.world",
            x = 10.5, y = 10.5, z = 0, sceneId = "",
        }
        record.x, record.y, record.z = 1, 1, 0
        record.runtime.facilityActivity = {
            capability = "survival.drink.world", sceneId = "survival.drink.world",
            reservationId = "", taskLeaseId = "", resourceKind = "world_water",
            resource = {}, approachIndex = 1, failedApproaches = {},
            approachCandidates = {
                { x = 10.5, y = 10.5, z = 0, approachKey = "10:10:0" },
                { x = 11.5, y = 10.5, z = 0, approachKey = "11:10:0",
                    interactionFacing = "W" },
            },
        }
        record.runtime.pathing = { phase = "blocked", ownerMode = "blocked" }
        T.truthy(PNC.FacilityJobs.Tick(record, {}),
            "blocked water travel remains owned by the facility behavior")
        T.equal(record.orderSpec.x, 11.5,
            "blocked sink path rotates to the next approach square")
        T.equal(record.orderSpec.interactionFacing, "W",
            "retry keeps the correct sink-facing direction")
        T.equal(movedTo.x, 11.5, "the replacement trajectory is issued immediately")

        -- A traversal timeout can leave the lane active while the passage repair is
        -- handed back to the engine. The water activity must still rotate its
        -- approach candidate on the next facility tick.
        record.orderSpec.x, record.orderSpec.y = 10.5, 10.5
        record.runtime.facilityActivity.approachIndex = 1
        record.runtime.facilityActivity.failedApproaches = {}
        record.runtime.facilityActivity.worldWaterApproachRetry = true
        record.runtime.pathing = { phase = "active", ownerMode = "engine_path_waiting" }
        T.truthy(PNC.FacilityJobs.Tick(record, {}),
            "water behavior handles a path timeout left in engine waiting state")
        T.equal(record.orderSpec.x, 11.5,
            "water path timeout rotates to the next approach square")
        T.falsy(record.runtime.facilityActivity.worldWaterApproachRetry,
            "water path retry marker is consumed once")

        local requestedOptions, faced
        PNC.BehaviorCommon.HaltMovement = function() end
        PNC.AnimationScenes.Request = function(_, _, _, options)
            requestedOptions = options
            return true
        end
        IsoDirections = { W = "west" }
        local live = {
            getX = function() return 11.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
            setForwardIsoDirection = function(_, direction) faced = direction end,
        }
        record.x, record.y, record.z = 11.5, 10.5, 0
        record.runtime.pathing = nil
        record.runtime.facilityActivity.facingApplied = nil
        record.runtime.facilityActivity.arrivalSettled = nil
        record.orderSpec.interactionFacing = "W"
        T.truthy(PNC.FacilityJobs.Tick(record, live),
            "water behavior starts after reaching the adjacent square")
        T.equal(requestedOptions.repeatMode, "once",
            "drink sequences cannot be overridden into an endless loop")
        T.equal(faced, "west", "the NPC faces the sink from the adjacent square")

        -- Do not play a refill scene when the selected bottle is already full by the
        -- time the NPC reaches the source. This is the last-mile guard for a stale
        -- assignment made while the bottle was still empty.
        PNC.Core.Now = function() return 1000 end
        local originalInventory = PNC.Inventory
        local refillSceneRequests = 0
        PNC.Inventory = {
            EnsureRecordInventory = function()
                return { items = {
                    ["full-bottle"] = { id = "full-bottle", type = "Base.WaterBottle" },
                } }
            end,
            DescribeLiquidContainer = function()
                return { amount = 1, capacity = 1, freeCapacity = 0,
                    canFill = false, canDrink = true }
            end,
        }
        PNC.AnimationScenes.Request = function()
            refillSceneRequests = refillSceneRequests + 1
            return true
        end
        local staleRefill = {
            id = "npc:stale-refill",
            orderSpec = {
                kind = "facility_activity", capability = "survival.fill.water",
                x = 11.5, y = 10.5, z = 0, sceneId = "survival.fill.water",
            },
            runtime = { facilityActivity = {
                capability = "survival.fill.water",
                sceneId = "survival.fill.water",
                resourceKind = "water_refill",
                activityItemID = "full-bottle",
                taskLeaseId = "",
                previousOrder = { kind = "follow" },
            } },
            x = 11.5, y = 10.5, z = 0,
        }
        T.truthy(PNC.FacilityJobs.Tick(staleRefill, live),
            "stale refill assignment is handled before scene start")
        T.equal(refillSceneRequests, 0,
            "full bottle does not start another refill animation")
        T.equal(staleRefill.runtime.waterRefillRetryAt, 6000,
            "last-mile full-bottle rejection installs a bounded retry cooldown")
        T.equal(staleRefill.runtime.facilityActivity, nil,
            "last-mile full-bottle rejection cleans up the activity")
        PNC.Inventory = originalInventory

        -- Failed one-shot scenes must not leave a WORKING task lease stranded after
        -- the activity has already been cleaned up.
        local originalTasking = PNC.Tasking
        local originalTaskLeaseService = PNC.TaskLeaseService
        local leasePhase
        local cancelledLease
        PNC.TaskLeaseService = {
            Get = function() return { phase = "WORKING" } end,
            SetPhase = function(_, phase) leasePhase = phase; return true end,
        }
        PNC.Tasking = {
            Commands = {
                CancelForNPC = function(_, reason)
                    cancelledLease = reason
                    return true
                end,
            },
        }
        local failedRefill = {
            id = "npc:failed-refill",
            orderSpec = { kind = "facility_activity" },
            runtime = { facilityActivity = {
                capability = "survival.fill.water",
                resourceKind = "water_refill",
                taskLeaseId = "lease:failed-refill",
                failedReason = "WATER_CONTAINER_FULL",
                previousOrder = { kind = "follow" },
            } },
        }
        PNC.FacilityJobs.OnSceneStopped(failedRefill, nil, {
            id = "survival.fill.water",
        }, "callback_complete")
        T.equal(leasePhase, "WAITING",
            "failed refill moves a working lease to a cancellable phase")
        T.equal(cancelledLease, "WATER_CONTAINER_FULL",
            "failed refill cancellation preserves the transaction reason")
        PNC.Tasking = originalTasking
        PNC.TaskLeaseService = originalTaskLeaseService

        PNC.AnimationScenes.Request = function()
            return false, "scene_missing"
        end
        record.runtime.animationScene = nil
        record.runtime.facilityActivity.phase = nil
        T.truthy(PNC.FacilityJobs.Tick(record, live),
            "facility behavior did not handle a failed scene request")
        T.equal(record.runtime.facilityActivity.phase, "INTERRUPTED",
            "failed scene request left the activity in STARTING")
        T.equal(record.runtime.facilityActivity.interruptReason, "scene_missing",
            "failed scene request did not expose its reason")

        -- If playback ends before the delayed food effect runs, the activity must be
        -- finished and backed off. Leaving it in INTERRUPTED makes the behavior tick
        -- request the same eating scene forever without consuming food.
        PNC.Core.Now = function() return 1000 end
        local interruptedFood = {
            id = "npc:food-interrupted",
            orderSpec = { kind = "facility_activity" },
            runtime = {
                facilityActivity = {
                    capability = "survival.eat.inventory",
                    resourceKind = "personal_food",
                    reservationId = "", taskLeaseId = "",
                    previousOrder = { kind = "follow" },
                },
            },
        }
        PNC.FacilityJobs.OnSceneStopped(interruptedFood, nil, {
            id = "survival.eat.inventory",
        }, "completed")
        T.falsy(interruptedFood.runtime.facilityActivity,
            "unfinished food scene does not leave an immortal activity behind")
        T.equal(interruptedFood.runtime.personalFoodRetryAt, 6000,
            "unfinished food scene installs a bounded retry cooldown")

        local interruptedRefill = {
            id = "npc:refill-interrupted",
            orderSpec = { kind = "facility_activity" },
            runtime = {
                facilityActivity = {
                    capability = "survival.fill.water",
                    resourceKind = "water_refill",
                    reservationId = "", taskLeaseId = "",
                    previousOrder = { kind = "follow" },
                },
            },
        }
        PNC.FacilityJobs.OnSceneStopped(interruptedRefill, nil, {
            id = "survival.fill.water",
        }, "completed")
        T.falsy(interruptedRefill.runtime.facilityActivity,
            "unfinished refill scene does not leave an immortal activity behind")
        T.equal(interruptedRefill.runtime.waterRefillRetryAt, 6000,
            "unfinished refill scene installs a bounded retry cooldown")
    end)
end)

return T.finish("animation_choreography.animation_choreography_alpha")
