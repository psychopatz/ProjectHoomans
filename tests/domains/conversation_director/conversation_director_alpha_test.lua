-- Consolidated ProjectHoomans domain test suite: conversation_director/conversation_director_alpha (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("conversation_director.conversation_director_alpha", function()
    T.test("beats_audit_and_alarm", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 30000
        local logs = {}
        local worldSoundHandlers = {}
        local ambientSoundHandlers = {}
        local elecChangedHandlers = {}
        local deviceTextHandlers = {}
        local delivered = {}
        local registeredSettings = {}
        local enabledSettings = {}
        local canSeePlayer = true
        local queriedNPCs = {}
        local lastResolvedContext = nil
        local isRainingNow = false
        local rainIntensityNow = 0

        isClient = function() return false end
        isServer = function() return true end
        getTimestampMs = function() return nowMs end
        getTimeInMillis = function() return nowMs end
        getText = function(k) return k end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 5.5 end,
                getWorldAgeHours = function() return 5.5 * 24 end,
                getTimeOfDay = function() return 14 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return isRainingNow end,
                getRainIntensity = function() return rainIntensityNow end,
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
            }
        end
        -- Simulate real PZ Build 42 Single Player: zombie.iso.Alarm is NOT in
        -- LuaManager.exposer.typeMap, so instanceof(source, "Alarm") returns false,
        -- while typeof(source) / getClassSimpleName(source) return "Alarm".
        instanceof = function() return false end
        typeof = function(obj)
            if type(obj) == "table" and obj._javaSimpleName then
                return obj._javaSimpleName
            end
            return type(obj)
        end
        getClassSimpleName = function(obj)
            if type(obj) == "table" and obj._javaSimpleName then
                return obj._javaSimpleName
            end
            return nil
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
            DebugSettings = {
                Register = function(spec)
                    registeredSettings[spec.id] = spec
                    enabledSettings[spec.id] = spec.defaultEnabled == true
                end,
                IsEnabled = function(id)
                    return enabledSettings[id] == true
                end,
                Set = function(id, value)
                    enabledSettings[id] = value == true
                    local spec = registeredSettings[id]
                    if spec and type(spec.apply) == "function" then
                        spec.apply(enabledSettings[id])
                    end
                end,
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

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(cb) cb(playerObj) end,
                LogInfo = function(msg) logs[#logs + 1] = tostring(msg) end,
            },
            SpatialIndex = {
                QueryNPCs = function() return queriedNPCs end,
            },
            Perception = {
                GetTeamKey = function() return "team:1" end,
                AreWarningAllies = function() return true end,
                GetActiveSkirmish = function() return nil end,
                CanSeeWorldObject = function() return canSeePlayer end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcId, reason, ctx)
                    delivered[#delivered + 1] = { npcId = npcId, reason = reason, text = ctx and ctx.ambientFlavor and ctx.ambientFlavor.text }
                    return true
                end,
            },
            ConvoEngine = {
                SocialReactions = {
                    Resolve = function(spec)
                        lastResolvedContext = spec.context
                        return {
                            realizationID = "test.alarm",
                            fallback = "Alarm going off!",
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

        T.load("ProjectHoomans", "shared", "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics_AuditChannels.lua")
        local Beats = T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticDialogueBeats.lua")

        -- 1. Setting registration defaults to disabled and emits zero audit logs when off.
        local setting = registeredSettings["ProjectHoomans.BeatsAudit"]
        T.truthy(setting, "ProjectHoomans.BeatsAudit should be registered")
        T.equal(setting.defaultEnabled, false, "BeatsAudit must default to false")
        T.equal(setting.runtimeMutable, true, "BeatsAudit must be runtimeMutable")
        T.equal(PNC.PerformanceScalingDiagnostics.IsBeatsAuditEnabled(), false, "BeatsAudit starts disabled")

        local alarmUserdata = { _javaSimpleName = "Alarm" }
        local npcA = { id = "npc_1", name = "Alex", alive = true, presenceState = "live", x = 102, y = 100, z = 0, runtime = {} }

        -- 2. When no calm speaker is near on first pulse, retry cooldown applies (NOT 65s lockout).
        queriedNPCs = {}
        T.equal(#worldSoundHandlers, 1, "HouseAlarm must hook OnWorldSound")
        worldSoundHandlers[1](105, 100, 0, 600, 600, alarmUserdata)
        T.equal(#delivered, 0, "No speaker in range means no delivery yet")
        T.equal(#logs, 0, "Disabled BeatsAudit must emit zero logs")

        -- 3. Enable BeatsAudit -> immediately dumps snapshot + possible_beats + env_state + alarm_state.
        PsychopatzCore.DebugSettings.Set("ProjectHoomans.BeatsAudit", true)
        T.equal(PNC.PerformanceScalingDiagnostics.IsBeatsAuditEnabled(), true, "BeatsAudit enabled")
        local joined = table.concat(logs, "\n")
        T.contains(joined, "beats_audit event=snapshot", "snapshot logged on enable")
        T.contains(joined, "beats_audit event=possible_beats", "possible_beats logged on enable")
        T.contains(joined, "environment.house_alarm", "house alarm hook listed in possible_beats")
        T.contains(joined, "beats_audit event=env_state", "env_state logged on enable")
        T.contains(joined, "beats_audit event=alarm_state", "alarm_state logged on enable")
        T.contains(joined, "beats_audit event=world_object_state", "world_object_state logged on enable")

        -- 4. After 3.5s, NPC enters range; SP unexposed Alarm userdata triggers beat via typeof()!
        logs = {}
        nowMs = nowMs + 3500
        queriedNPCs = { npcA }
        canSeePlayer = true
        worldSoundHandlers[1](105, 100, 0, 600, 600, alarmUserdata)
        T.equal(#delivered, 1, "SP Alarm detected via typeof() after retry window should deliver beat")
        joined = table.concat(logs, "\n")
        T.contains(joined, "beats_audit event=house_alarm_engine_signal", "engine signal logged")
        T.contains(joined, "origin=OnWorldSound", "world sound origin logged")
        T.contains(joined, "sourceClass=Alarm", "sourceClass=Alarm logged")
        T.contains(joined, "beats_audit event=speaker_search", "speaker_search logged")
        T.contains(joined, "beats_audit event=emit_selected", "emit_selected logged")
        T.contains(joined, "beats_audit event=turn_delivered", "turn_delivered logged")

        -- 5. Verify transport_drop logs exact acoustic CanHear failure details (out-of-range / floor).
        logs = {}
        Beats.ResetRuntime()
        nowMs = nowMs + 70000
        local origZ = npcA.z
        npcA.z = 2
        worldSoundHandlers[1](105, 100, 0, 600, 600, alarmUserdata)
        npcA.z = origZ
        T.equal(#delivered, 1, "No delivery when NPC is two floors away (acoustic Z gate)")
        joined = table.concat(logs, "\n")
        T.contains(joined, "beats_audit event=transport_drop", "transport_drop logged")
        T.contains(joined, "reason=can_hear_false", "can_hear_false reason logged")
        T.contains(joined, "dropCode=CAN_HEAR_Z", "CAN_HEAR_Z dropCode logged")

        -- 6. Meta ambient gunshot (200 tiles away) triggers ambient.world_event.react
        --    and populates context.topic = "meta_gunshot" for ConvoDSL variant matching.
        canSeePlayer = true
        nowMs = nowMs + 60000
        lastResolvedContext = nil
        local beforeCount = #delivered
        for i = 1, #ambientSoundHandlers do
            ambientSoundHandlers[i]("MetaAssaultRifle1", 300, 100)
        end
        T.equal(#delivered, beforeCount + 1, "Meta gunshot 200 tiles away should trigger beat for nearby calm NPC")
        T.equal(lastResolvedContext and lastResolvedContext.topic, "meta_gunshot", "ResolveLine must populate context.topic")

        -- 7. Rain transition triggers for a SOLO calm NPC (via EveryTenMinutes / WEATHER_PERIOD).
        nowMs = nowMs + 60000
        isRainingNow = false
        rainIntensityNow = 0
        Beats.OnEveryTenMinutes(nowMs)
        nowMs = nowMs + 15000
        isRainingNow = true
        rainIntensityNow = 0.6
        beforeCount = #delivered
        Beats.OnEveryTenMinutes(nowMs)
        T.equal(#delivered, beforeCount + 1, "Solo calm NPC should react when rain starts")
    end)

    T.test("choreography_beats_tab_modules", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        for _, moduleName in ipairs({
            "ISUI/ISPanel",
            "PsychopatzCore/UI/PsychopatzUI",
        }) do
            package.loaded[moduleName] = true
        end

        local function widget()
            local value = {
                children = {},
                width = 720,
                height = 480,
            }
            function value:initialise() end
            function value:instantiate() end
            function value:setScrollHeight(height) self.scrollHeight = height end
            function value:setTitle(title) self.title = title end
            function value:getWidth() return self.width end
            function value:getHeight() return self.height end
            function value:addChild(child) self.children[#self.children + 1] = child end
            return value
        end

        ISPanel = {
            derive = function(base, name)
                local class = { Type = name }
                class.__index = class
                setmetatable(class, { __index = base })
                return class
            end,
            initialise = function() end,
            createChildren = function() end,
            noBackground = function() end,
        }

        ISScrollingListBox = {
            mouseDownCount = 0,
            onMouseDown = function(list)
                ISScrollingListBox.mouseDownCount = ISScrollingListBox.mouseDownCount + 1
                return list
            end,
        }

        local function createTextEntry(parent)
            local entry = widget()
            entry.text = ""
            function entry:getText() return self.text end
            function entry:setText(text) self.text = tostring(text or "") end
            parent:addChild(entry)
            return entry
        end

        local function createList(parent, options)
            local list = widget()
            list.items = {}
            list.selected = 0
            list.itemheight = options.itemHeight
            list.doDrawItem = options.doDrawItem
            function list:clear() self.items = {}; self.selected = 0 end
            function list:addItem(label, item)
                self.items[#self.items + 1] = {
                    text = label,
                    item = item,
                    index = #self.items + 1,
                    height = self.itemheight,
                }
            end
            function list:getItem() return self.items[self.selected] end
            function list:drawRect() end
            function list:drawText() end
            function list:drawTextRight() end
            parent:addChild(list)
            return list
        end

        local function createDetails(parent)
            local details = widget()
            details.items = {}
            function details:clear() self.items = {} end
            parent:addChild(details)
            return details
        end

        local function createButton(parent, options)
            local button = widget()
            button.internal = options.id
            button.title = options.title
            button.onclick = options.onclick
            parent:addChild(button)
            return button
        end

        PsychopatzCore = {
            UI = {
                Layout = {
                    Pixels = function(value) return value end,
                    Ellipsize = function(value) return value end,
                    SetBounds = function(widgetValue, x, y, width, height)
                        if widgetValue then
                            widgetValue.x = x
                            widgetValue.y = y
                            widgetValue.width = width
                            widgetValue.height = height
                        end
                    end,
                },
                AddKeyValue = function(list, label, value, warning)
                    list.items[#list.items + 1] = {
                        label = label,
                        value = value,
                        warning = warning,
                    }
                end,
                ButtonCallback = function(callback) return callback end,
                CreateTextEntry = createTextEntry,
                CreateList = createList,
                CreateKeyValueList = createDetails,
                CreateButton = createButton,
            },
        }

        UIFont = { Small = "small" }
        PNC = {
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }

        local selectedIndex = 1
        local actionCalls = {}
        local model
        model = {
            schemaOK = true,
            runtimeReason = nil,
            beats = {
                { id = "opening", durationMs = 1000 },
                { id = "reply", durationMs = 1200 },
            },
            GetSelectedBeatIndex = function() return selectedIndex end,
            GetBeatRows = function()
                return {
                    { id = "opening", summary = "Actor 1: arrive", item = model.beats[1] },
                    { id = "reply", summary = "Actor 1: reply", item = model.beats[2] },
                }
            end,
            GetSelectedBeat = function() return model.beats[selectedIndex] end,
            SelectBeat = function(index) selectedIndex = index end,
            GetActorRows = function()
                return {{
                    id = "actor_1",
                    label = "Actor 1",
                    liveName = "Alice",
                    liveID = "npc-1",
                    supported = true,
                }}
            end,
            GetSelectionSummary = function() return "opening / arrive" end,
            GetValidation = function() return model.schemaOK, model.runtimeReason end,
            AddBeat = function()
                actionCalls[#actionCalls + 1] = "AddBeat"
                return true
            end,
            RemoveBeat = function()
                actionCalls[#actionCalls + 1] = "RemoveBeat"
                return false, "at_least_one_beat_required"
            end,
            MoveBeat = function(offset)
                actionCalls[#actionCalls + 1] = "MoveBeat:" .. tostring(offset)
                return true
            end,
            SetBeatDuration = function(value)
                actionCalls[#actionCalls + 1] = "SetBeatDuration:" .. tostring(value)
                if tostring(value) == "99" then
                    return false, "duration_must_be_100_to_10000_ms"
                end
                return true
            end,
        }

        local BeatsTab = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyBeatsTab.lua"
        )

        T.equal(BeatsTab, ISPNCChoreographyBeatsTab,
            "beats tab hub did not preserve its public class identity")
        T.truthy(PNC.ChoreographyBeatsTabInternal,
            "beats tab spokes did not receive a shared private contract table")
        for _, method in ipairs({
            "initialise",
            "createChildren",
            "setContext",
            "onBeatListMouseDown",
            "refresh",
            "onAction",
            "onResponsiveLayout",
        }) do
            T.truthy(type(BeatsTab[method]) == "function",
                "beats tab public method was not installed: " .. method)
        end

        local statuses = {}
        local refreshCount = 0
        local owner = {
            model = model,
            uiScale = 1,
            setEditorStatus = function(_, reason, failed)
                statuses[#statuses + 1] = { reason = reason, failed = failed }
            end,
            refreshViews = function() refreshCount = refreshCount + 1 end,
        }

        local instance = setmetatable({
            width = 720,
            height = 480,
            getWidth = function(self) return self.width end,
            getHeight = function(self) return self.height end,
            addChild = function(self, child)
                self.children = self.children or {}
                self.children[#self.children + 1] = child
            end,
        }, { __index = BeatsTab })
        instance:initialise()
        instance:createChildren()
        instance:setContext(owner)

        T.equal(#instance.beatList.items, 2,
            "refresh spoke did not project beat rows")
        T.equal(instance.beatList.selected, 1,
            "refresh spoke did not retain the selected beat")
        T.equal(instance.durationEntry:getText(), "1000",
            "refresh spoke did not project the selected duration")
        T.truthy(#instance.details.items >= 5,
            "refresh spoke did not project beat and actor details")
        T.equal(instance.beatList.doDrawItem(instance.beatList, 0,
            instance.beatList.items[1], false), 50,
            "presentation spoke did not render a beat row")

        instance.beatList.selected = 2
        T.truthy(instance.beatList.onMouseDown(instance.beatList, 0, 0),
            "interaction spoke did not accept a valid selection")
        T.equal(selectedIndex, 2, "interaction spoke did not route selection to model")
        T.equal(ISScrollingListBox.mouseDownCount, 1,
            "interaction spoke did not preserve list base input handling")
        T.truthy(refreshCount > 0,
            "interaction spoke did not refresh the owner window")

        selectedIndex = 0
        instance:refresh()
        T.equal(instance.durationEntry:getText(), "",
            "empty selection did not clear the duration input")
        T.equal(instance.details.items[1].label, "Selection",
            "empty selection did not show its safe detail state")

        selectedIndex = 1
        instance:refresh()
        T.truthy(instance:onAction(instance.addButton),
            "add action did not complete")
        T.equal(actionCalls[#actionCalls], "AddBeat",
            "add action did not route to the model")
        T.truthy(instance:onAction(instance.upButton),
            "move action did not complete")
        T.equal(actionCalls[#actionCalls], "MoveBeat:-1",
            "move action did not preserve its direction")
        T.falsy(instance:onAction(instance.removeButton),
            "rejected remove action was reported as accepted")
        T.equal(statuses[#statuses].reason, "at_least_one_beat_required",
            "rejected model action did not expose its reason")

        instance.durationEntry:setText("99")
        T.falsy(instance:onAction(instance.applyDurationButton),
            "invalid duration was reported as accepted")
        T.equal(statuses[#statuses].reason, "duration_must_be_100_to_10000_ms",
            "invalid duration did not preserve the model reason")
        instance.durationEntry:setText("1500")
        T.truthy(instance:onAction(instance.applyDurationButton),
            "valid duration was not accepted")
        T.equal(statuses[#statuses].reason, "beat_updated",
            "accepted action did not report beat_updated")

        model.schemaOK = false
        instance:refresh()
        T.equal(instance.details.items[#instance.details.items].label, "MP policy",
            "validation projection did not include MP policy")
        T.equal(instance.details.items[#instance.details.items].warning, true,
            "invalid model validation was not marked as a warning")

        instance.width = 720
        instance.height = 480
        instance:onResponsiveLayout()
        T.truthy(instance.beatList.width > 0 and instance.details.width > 0,
            "responsive spoke did not lay out the primary columns")
        T.truthy(instance.addButton.width > 0,
            "responsive spoke did not lay out action buttons")

        instance.model = {}
        instance:refresh()
        T.falsy(instance:onAction(instance.addButton),
            "missing model dependency was reported as accepted")
        T.equal(statuses[#statuses].reason, "beat_model_unavailable",
            "missing model dependency did not expose a stable reason")
    end)

    T.test("choreography_owner_heartbeat", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local renewals = {}
        local failID
        local taskLease = {
            leaseId = "task-1", reservationId = "task-reservation",
        }

        PNC = {
            Core = {
                Now = function() return now end,
            },
            FacilityReservations = {
                Start = function(id, ttl)
                    local key = tostring(id)
                    renewals[key] = (renewals[key] or 0) + 1
                    if key == failID then return false, "RESERVATION_NOT_FOUND" end
                    T.equal(ttl, 30000, "Puppet reservation heartbeat TTL")
                    return true
                end,
            },
            TaskLeaseService = {
                Get = function(id)
                    if tostring(id or "") == "task-1" then
                        return taskLease
                    end
                    return nil
                end,
                ForNPC = function() return taskLease end,
            },
            Tasking = {
                Commands = {
                    MarkChoreographyResumed = function(lease, at)
                        lease.choreographyResumeAt = at
                    end,
                },
            },
        }

        local ActorControl = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/ActorControl/PNC_ActorControl.lua"
        )
        PNC.ActorControl = ActorControl
        local Override = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Choreography/PNC_Choreography_OverrideAdapter.lua"
        )

        local record = {
            id = "heartbeat-npc",
            runtime = {
                choreographyOverride = { sessionId = "session-1" },
                reservationId = "camp-reservation",
                taskLeaseId = "task-1",
                facilityActivity = {
                    reservationId = "facility-reservation",
                    taskLeaseId = "task-1",
                },
                roamAmbient = { reservationId = "ambient-reservation" },
                roamingSeat = { reservationId = "seat-reservation" },
            },
        }
        local session = { sessionId = "session-1" }
        local actor = { record = record }

        T.truthy(Override.Maintain(session, actor, now),
            "owner heartbeat did not renew existing provider reservations")
        T.equal(renewals["camp-reservation"], 1,
            "camp reservation was not renewed")
        T.equal(renewals["facility-reservation"], 1,
            "facility reservation was not renewed")
        T.equal(renewals["ambient-reservation"], 1,
            "ambient reservation was not renewed")
        T.equal(renewals["seat-reservation"], 1,
            "seat reservation was not renewed")
        T.equal(renewals["task-reservation"], 1,
            "task lease reservation was not renewed")

        T.truthy(Override.Maintain(session, actor, now + 5000),
            "heartbeat throttling rejected a healthy owner")
        T.equal(renewals["camp-reservation"], 1,
            "heartbeat renewed before its bounded interval")

        now = now + 10000
        T.truthy(Override.Maintain(session, actor, now),
            "owner heartbeat failed after its renewal interval")
        T.equal(renewals["camp-reservation"], 2,
            "heartbeat did not renew at the next interval")

        failID = "seat-reservation"
        now = now + 10000
        local maintained, reason = Override.Maintain(session, actor, now)
        T.falsy(maintained, "lost provider reservation was not surfaced")
        T.contains(reason, "choreography_reservation_lost",
            "reservation loss did not produce a Puppet ownership reason")
        T.truthy(record.runtime.choreographyOverride.reservationLost,
            "reservation loss was not recorded on the owner state")

        local released, releaseReason = Override.Release(session, actor)
        T.truthy(released == true, releaseReason or "owner release failed")
        T.equal(taskLease.choreographyResumeAt, now,
            "owner release did not hand the task watchdog a resume baseline")
    end)

    T.test("combat_assist_and_identity_beats", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 30000
        local currentHour = 22
        local delivered = {}
        local relStore = {}
        local profileBuildCalls = 0

        isClient = function() return false end
        isServer = function() return true end
        getTimeInMillis = function() return nowMs end
        getTimestampMs = function() return nowMs end
        getCurrentSaveName = function() return "combat-assist-beats-smoke" end
        getText = function(k) return k end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 10 end,
                getWorldAgeHours = function() return 240 end,
                getTimeOfDay = function() return currentHour end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 16 end,
            }
        end
        getCell = function()
            return {
                getGridSquare = function()
                    return { getRoom = function() return nil end }
                end,
            }
        end
        instanceof = function(obj, cls)
            return type(obj) == "table" and obj._class == cls
        end
        Events = {
            OnWorldSound = { Add = function() end },
            OnAmbientSound = { Add = function() end },
            OnElectricityChanged = { Add = function() end },
            OnDeviceText = { Add = function() end },
            OnTick = { Add = function() end },
            OnResetLua = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local playerObj = {
            _class = "IsoPlayer",
            isPlayer = true,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 1 end,
            getUsername = function() return "Pat" end,
            getDisplayName = function() return "Patrick Patz" end,
            getDescriptor = function()
                return {
                    getForename = function() return "Patrick" end,
                    getSurname = function() return "Patz" end,
                }
            end,
            getStats = function()
                return {
                    getFatigue = function() return 0.25 end,
                    getPanic = function() return 10 end,
                    getStress = function() return 0.1 end,
                    getPain = function() return 0 end,
                }
            end,
            getBodyDamage = function()
                return {
                    getOverallBodyHealth = function() return 95 end,
                    getNumPartsBleeding = function() return 0 end,
                }
            end,
        }

        local registryRecords = {}

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return nowMs end,
                ForEachPlayer = function(cb) cb(playerObj) end,
            },
            EntityRef = {
                IsNPC = function(key) return string.sub(tostring(key or ""), 1, 4) == "npc:" end,
                ForNPC = function(id) return "npc:" .. tostring(id) end,
                ForPlayer = function() return "player:Pat" end,
            },
            SocialEventHooks = {
                ResolvePlayerKey = function() return "player:Pat" end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
            },
            Registry = {
                Get = function(id) return registryRecords[tostring(id)] end,
            },
            Relationships = {
                Get = function(npcID, targetKey)
                    return relStore[tostring(npcID) .. "->" .. tostring(targetKey)]
                end,
                GetOrCreate = function(npcID, targetKey)
                    local k = tostring(npcID) .. "->" .. tostring(targetKey)
                    relStore[k] = relStore[k] or { state = "stranger", trust = 0, approval = 0, identityTrust = "unknown" }
                    return relStore[k]
                end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_, npcID, evType, payload)
                    delivered[#delivered + 1] = { npcID = npcID, eventType = evType, payload = payload }
                    return true
                end,
            },
            Semantics = {
                CombatReactionProfile = {
                    Build = function(rec)
                        profileBuildCalls = profileBuildCalls + 1
                        local p = (rec.social and rec.social.personality) or {}
                        return {
                            allyWarnStyle = rec._testStyle or "supportive",
                            styleProfile = rec._testStyle or "supportive",
                            combatReactionStyle = rec._testStyle or "supportive",
                            effectiveDisposition = {
                                sociability = p.sociability or 65,
                                compassion = p.compassion or 65,
                                bravery = p.bravery or 60,
                                aggression = p.aggression or 30,
                            },
                            bravery = (p.bravery or 60) / 100,
                            aggression = (p.aggression or 30) / 100,
                            compassion = (p.compassion or 65) / 100,
                            panic = rec.conditionStats and rec.conditionStats.panic or 0,
                            stress = 0,
                            fatigue = rec.conditionStats and rec.conditionStats.fatigue or 0,
                            pain = 0,
                            bleeding = rec.health and rec.health.bleeding == true,
                            healthState = rec.health and rec.health.state or "okay",
                            hpRatio = 1,
                            isCowardly = false,
                            isBrave = (p.bravery or 60) >= 68,
                            isExhausted = (rec.conditionStats and rec.conditionStats.fatigue or 0) >= 0.75,
                        }
                    end,
                },
            },
            ConvoEngine = {
                ResponseCatalog = {
                    _pools = {},
                    Register = function(poolID, def)
                        PNC.ConvoEngine.ResponseCatalog._pools[poolID] = def
                    end,
                },
                SocialReactions = {
                    Resolve = function(req)
                        local pool = PNC.ConvoEngine.ResponseCatalog._pools[req.poolID]
                        if not pool or type(pool.variants) ~= "table" then return nil end
                        local best, bestPri = nil, -1
                        for _, item in ipairs(pool.variants) do
                            local match = true
                            for k, expected in pairs(item.when or {}) do
                                if (req.context and req.context[k]) ~= expected then
                                    match = false
                                    break
                                end
                            end
                            if match and (item.priority or 0) > bestPri then
                                best, bestPri = item, item.priority or 0
                            end
                        end
                        if not best then return nil end
                        return {
                            realizationID = best.id,
                            templateID = best.templateID,
                            fallback = best.fallback,
                            presentationClass = "BARK",
                        }
                    end,
                },
            },
        }

        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        ConvoDSL.EnsureActiveLanguage()
        ConvoDSL.FlushStream()
        local Beats = require "PNC/Semantics/PNC_SemanticDialogueBeats"
        local BC = PNC.Semantics.BeatContext
        local IdentityBeat = PNC.Semantics.CombatAssistIdentity

        local stranger = {
            id = "npc_stranger_1",
            name = "Elena Brooks",
            alive = true,
            presenceState = "live",
            x = 12, y = 10, z = 0,
            _testStyle = "supportive",
            social = { personality = { sociability = 70, compassion = 75, bravery = 55, aggression = 25 } },
        }
        local colonistOpen = {
            id = "npc_colonist_open",
            name = "Myrna Patz",
            alive = true,
            presenceState = "live",
            isCompanion = true,
            x = 11, y = 11, z = 0,
            _testStyle = "supportive",
            social = { personality = { sociability = 80, compassion = 75, bravery = 65, aggression = 20 } },
        }
        local colonistWary = {
            id = "npc_colonist_wary",
            name = "Randolph Patz",
            alive = true,
            presenceState = "live",
            isCompanion = true,
            x = 11, y = 12, z = 0,
            _testStyle = "cold",
            social = { personality = { sociability = 20, compassion = 15, bravery = 70, aggression = 80 } },
        }
        registryRecords[stranger.id] = stranger
        registryRecords[colonistOpen.id] = colonistOpen
        registryRecords[colonistWary.id] = colonistWary

        -- 1. Dual-actor BeatContext + short-TTL actor memoization
        local ctx1 = BC.Build(stranger, playerObj, { now = nowMs, partnerKey = "player:Pat", addresseeIsPlayer = true, earnedDelta = 1 })
        T.equal(ctx1.actor.style, "supportive", "speaker style resolved")
        T.equal(ctx1.partner.isPlayer, true, "player partner resolved")
        T.equal(ctx1.relationship.tier, "stranger", "stranger tier resolved")
        T.equal(ctx1.relationship.knowsName, false, "stranger does not know player name")
        T.equal(ctx1.env.timeOfDay, "night", "night timeOfDay resolved")
        local callsAfterFirst = profileBuildCalls
        local _ = BC.Build(stranger, playerObj, { now = nowMs + 500, partnerKey = "player:Pat", addresseeIsPlayer = true })
        T.equal(profileBuildCalls, callsAfterFirst, "actor stats memoized within TTL")

        -- 2. Single-zombie protection triggers gratitude beat + proactive "what's your name?" SOCIAL_PROMPT
        local okProt, tid = Beats.OnCombatAssistProtected({
            encounterID = "enc_1",
            actorKey = "player:Pat",
            targetKey = "npc:npc_stranger_1",
            earnedDelta = 1,
            now = nowMs,
        })
        T.truthy(okProt == true and tid ~= nil, "OnCombatAssistProtected starts beat thread")
        T.equal(#delivered, 1, "opening gratitude delivered immediately")
        T.truthy(string.find(delivered[1].payload.ambientFlavor.text, "cutting it close", 1, true) ~= nil
            and not string.find(delivered[1].payload.ambientFlavor.text, "{", 1, true),
            "night-time compositional gratitude line expanded cleanly")

        -- Pump forward to fire delayed proactive ask-name turn
        nowMs = nowMs + 1600
        local fired = Beats.Pump(nowMs)
        T.equal(fired, 1, "delayed proactive ask-name turn fired")
        T.equal(#delivered, 2, "ask-name prompt delivered")
        local askPayload = delivered[2].payload
        T.equal(askPayload.ambientFlavor.presentationClass, "SOCIAL_PROMPT", "proactive ask-name uses SOCIAL_PROMPT")
        T.equal(askPayload.ambientFlavor.observerOnly, false, "proactive ask-name is interactive for player")
        T.equal(#askPayload.offerIDs, 3, "proactive ask-name carries 3 identity choice offerIDs")
        T.equal(askPayload.offerIDs[1], "identity.choice.real_name", "real_name offer present")
        T.equal(askPayload.offerIDs[2], "identity.choice.refuse_name", "refuse_name offer present")
        T.equal(askPayload.offerIDs[3], "identity.choice.lie_name", "lie_name offer present")

        -- Encounter dedupe prevents spam for same encounterID
        local okDup, dupReason = Beats.OnCombatAssistProtected({
            encounterID = "enc_1",
            actorKey = "player:Pat",
            targetKey = "npc:npc_stranger_1",
            now = nowMs,
        })
        T.equal(okDup, false, "duplicate encounter assist suppressed")
        T.equal(dupReason, "encounter_already_celebrated", "encounter dedupe reason")

        -- 3. Cross-group companion <-> external NPC cleared encounter + autonomous colonist name exchange
        Beats.ResetRuntime()
        delivered = {}
        relStore = {}
        nowMs = 90000
        currentHour = 14 -- daytime

        local okCleared = Beats.OnCombatEncounterCleared({
            encounterID = "enc_companion_1",
            actorKey = "npc:npc_colonist_open",
            targetKey = "npc:npc_stranger_1",
            hordeAttack = true,
            threatCount = 5,
            earnedDelta = 2,
            now = nowMs,
        })
        T.truthy(okCleared == true, "cross-group companion exchange starts")
        T.equal(#delivered, 1, "external NPC opens horde companion exchange")
        T.equal(delivered[1].npcID, "npc_stranger_1", "external NPC selected as opener")

        -- Pump through companion reply + ask name + colonist real_name answer + asker ack
        nowMs = nowMs + 1200; Beats.Pump(nowMs) -- companion reply
        nowMs = nowMs + 1200; Beats.Pump(nowMs) -- ask name
        nowMs = nowMs + 1300; Beats.Pump(nowMs) -- colonist answers with real name
        nowMs = nowMs + 1300; Beats.Pump(nowMs) -- asker reacts
        T.equal(#delivered, 5, "all 5 turns of cross-group exchange + autonomous identity exchange delivered")
        local relAfterOpen = relStore["npc_stranger_1->npc:npc_colonist_open"]
        T.truthy(relAfterOpen and relAfterOpen.identityTrust == "trusted" and relAfterOpen.knownName == "Myrna Patz",
            "open colonist truthfully introduced and persisted on relationship")

        -- 4. Wary/deceptive colonist chooses to lie with generated alias
        relStore["npc_stranger_1->npc:npc_colonist_wary"] = { state = "wary", trust = -12, approval = -10, identityTrust = "unknown" }
        local waryCtx = BC.Build(stranger, colonistWary, { now = nowMs, partnerKey = "npc:npc_colonist_wary" })
        local waryChoice, waryAlias = IdentityBeat.DecideAutonomousChoice(colonistWary, stranger, waryCtx)
        T.equal(waryChoice, "lie_name", "wary deceptive colonist chooses to lie")
        T.truthy(type(waryAlias) == "string" and waryAlias ~= "" and waryAlias ~= "Randolph Patz",
            "wary colonist generates a non-canonical alias")

        -- 5. Client CombatResponseSurface accepts SOCIAL_PROMPT and surfaces the 3 StaticProvider_Identity buttons
        local shownActive = nil
        local Surface = require "PNC/ConvoEngine/CombatResponseSurface"
        Surface.ResetRuntime()
        Surface.SetClock(function() return nowMs end)
        Surface.SetConversationProbe(function() return false end)
        Surface.SetUIAdapter({
            Show = function(active) shownActive = active; return true end,
            Hide = function() end,
        })
        PNC.ConvoEngine.DialogueInput = {
            Internal = {
                RouterFor = function() return { state = { sequence = 1 } } end,
                ShallowContext = function(view) return view.spec.context end,
            },
            SubmitSemanticFrame = function() return true, "submitted" end,
        }
        local origBuild = PNC.ConvoEngine.DialogueSuggestions.Build
        PNC.ConvoEngine.DialogueSuggestions.Build = function(_, projCtx)
            T.truthy(type(projCtx.pendingIdentityExchange) == "table", "pendingIdentityExchange propagated to Suggestions.Build")
            return {
                candidates = {
                    { id = "identity.choice.real_name", rank = 10, display = { label = "Say your real name" }, frame = { intent = "INFORM", subject = "IDENTITY" } },
                    { id = "identity.choice.refuse_name", rank = 20, display = { label = "Don't tell your name" }, frame = { intent = "REFUSE", subject = "IDENTITY" } },
                    { id = "identity.choice.lie_name", rank = 30, display = { label = "Lie about your name" }, frame = { intent = "INFORM", subject = "IDENTITY" } },
                },
            }
        end

        local surfOk, surfReason = Surface.ObserveReceive({
            npcID = "npc_stranger_1",
            eventID = "assist:enc_1:ask_name",
            eventType = "social_identity_prompt",
            context = {
                presentationClass = "SOCIAL_PROMPT",
                eventRef = "assist:enc_1:ask_name",
                pendingIdentityExchange = { kind = "PLAYER_NAME", initiator = "npc" },
            },
            ambientFlavor = {
                presentationClass = "SOCIAL_PROMPT",
                eventRef = "assist:enc_1:ask_name",
                flowID = "social.identity.ask_name_proactive",
                responsePlanID = "semantic.social.identity.ask_name_proactive",
                realizationID = "social.identity.ask_name.after_assist.warm",
                offerIDs = { "identity.choice.real_name", "identity.choice.refuse_name", "identity.choice.lie_name" },
                factRefs = { "assist:enc_1:ask_name" },
                ttlMs = 15000,
            },
        })
        PNC.ConvoEngine.DialogueSuggestions.Build = origBuild
        T.equal(surfOk, true, "CombatResponseSurface accepts SOCIAL_PROMPT")
        T.equal(surfReason, "combat_surface_shown", "CombatResponseSurface displays prompt")
        T.truthy(shownActive ~= nil and #shownActive.rows == 3, "3 identity buttons shown on floating bar")
        T.equal(shownActive.rows[1].label, "Say your real name", "button 1 label")
        T.equal(shownActive.rows[2].label, "Don't tell your name", "button 2 label")
        T.equal(shownActive.rows[3].label, "Lie about your name", "button 3 label")

        -- 6. Dynamic threat-count gratitude scaling in SocialProfileMath
        require "PNC/Core/Relationships/PNC_SocialProfileConstants"
        require "PNC/Core/Relationships/PNC_SocialProfileGenerator"
        require "PNC/Core/Relationships/PNC_SocialProfileTypes"
        local ProfileMath = require "PNC/Core/Relationships/PNC_SocialProfileMath"
        local baseMem = {
            approvalEffect = 8,
            respectEffect = 14,
            moraleEffect = 5,
            familiarityGain = 4,
        }
        local neutralProfile = {
            bravery = 0.5, loyalty = 0.5, compassion = 0.5, forgiveness = 0.5,
            sociability = 0.5, materialism = 0.5, aggression = 0.5,
        }
        local oneKillEffects = ProfileMath.ModifySocialEvent(
            neutralProfile,
            { id = "protected_from_attacker" },
            { type = "protected_from_attacker", context = { threatCount = 1 } },
            baseMem
        )
        local fiveKillEffects, fiveBreakdown = ProfileMath.ModifySocialEvent(
            neutralProfile,
            { id = "protected_from_attacker" },
            { type = "protected_from_attacker", context = { threatCount = 5 } },
            baseMem
        )
        local twentyKillEffects, twentyBreakdown = ProfileMath.ModifySocialEvent(
            neutralProfile,
            { id = "protected_from_attacker" },
            { type = "protected_from_attacker", context = { threatCount = 20 } },
            baseMem
        )
        T.truthy(fiveKillEffects.approvalEffect > oneKillEffects.approvalEffect, "clearing 5 zombies scales approval gratitude up")
        T.truthy(fiveKillEffects.respectEffect > oneKillEffects.respectEffect, "clearing 5 zombies scales respect gratitude up")
        T.equal(fiveBreakdown.threatScale, 1.5, "5 zombies gives 1.5x scale")
        T.equal(twentyBreakdown.threatScale, 2.25, "20 zombies caps cleanly at 2.25x")
        T.truthy(twentyKillEffects.approvalEffect >= fiveKillEffects.approvalEffect, "20 zombies >= 5 zombies")

        print("pnc_combat_assist_and_identity_beats_smoke: ok")
    end)

    T.test("combat_callout_audience_isolation", function()
        -- Regression test: combat callout audience isolation & solo fallback.
        -- Ensures hostile and non-allied NPCs NEVER address the player (e.g. never
        -- yelling "Cover me, Psycho!" while reloading), only address actual squadmates
        -- on their own team, and emit NO addressee name when alone.
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {
            Const = {
                TACTICAL_CLASS_HOSTILE = "hostile",
                PRESENCE_LIVE = "live",
                ORDER_FOLLOW = "follow",
            },
        }

        local playerObj = {
            isDead = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getUsername = function() return "Psycho" end,
            getDisplayName = function() return "Psycho" end,
            getDescriptor = function()
                return { getForename = function() return "Psycho" end }
            end,
        }

        PNC.Core = {
            Now = function() return 10000 end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = (x2 - x1), (y2 - y1)
                return dx * dx + dy * dy
            end,
            ForEachPlayer = function(fn) fn(playerObj) end,
        }

        local TokenFormatter = T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/TokenFormatter.lua")
        local Audience = T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticAudienceContext.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatEligibility.lua")
        T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticCombatTargetCallouts_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticCombatTargetCallouts_Situations.lua")

        local S = PNC.Semantics.CombatTargetCallouts
        local I = PNC.Semantics.CombatTargetCalloutsInternal

        -- Stub delivery and semantic line resolver to capture exact tokens & rendered text.
        local capturedCalls = {}
        S.ResolveSemanticLine = function(speaker, eventType, act, tCls, ref, _, toks, opts)
            local raw = "Reloading! Cover me, {listener.name}!"
            local rendered = TokenFormatter.Format(raw, toks or {})
            capturedCalls[#capturedCalls + 1] = {
                speakerId = speaker.id,
                role = opts and opts.replyRole,
                addresseeToken = toks and toks["listener.name"],
                rendered = rendered,
            }
            return rendered, { realizationID = "test.reload", presentationClass = "BARK" }
        end
        S.DeliverBark = function() return 1 end

        local hostileSolo = {
            id = "raider_1",
            name = "Dante",
            alive = true,
            isHostile = true,
            tacticalClass = "hostile",
            activeBehavior = "hostile",
            x = 12, y = 10, z = 0,
            runtime = {},
        }
        local hostileMate = {
            id = "raider_2",
            name = "Vance",
            alive = true,
            isHostile = true,
            tacticalClass = "hostile",
            activeBehavior = "hostile",
            x = 14, y = 10, z = 0,
            runtime = {},
        }
        local neutralStranger = {
            id = "stranger_1",
            name = "Jordan",
            alive = true,
            isHostile = false,
            x = 12, y = 11, z = 0,
            runtime = {},
        }
        local companionAlly = {
            id = "comp_1",
            name = "Mara",
            alive = true,
            recruited = true,
            ownerUsername = "Psycho",
            x = 12, y = 12, z = 0,
            runtime = {},
        }

        -- 1) Solo hostile NPC near player "Psycho": no squadmates in registry.
        PNC.Registry = { Data = { raider_1 = hostileSolo } }
        PNC.SpatialIndex = { QueryNPCs = function() return { hostileSolo } end }

        T.equal(I.FindLeastThreatenedHelper(hostileSolo, 16, 10000), nil,
            "solo hostile NPC must NOT pick nearby player as helper")
        T.equal(I.FindNearbyPlayerAddressee(hostileSolo, 16), nil,
            "solo hostile NPC must NOT pick nearby player as addressee")
        local idleHelper = I.FindIdleBystanderHelper(hostileSolo, 16, 10000)
        T.equal(idleHelper, nil,
            "solo hostile NPC must NOT pick nearby player as idle bystander")

        capturedCalls = {}
        local spokeSolo = S.TryEmitReloadCallout(hostileSolo, { kind = "player", x = 10, y = 10, z = 0 }, 10000, "test:solo")
        T.equal(spokeSolo, true, "solo hostile reload callout still emits")
        T.equal(#capturedCalls, 1, "one callout captured")
        T.equal(capturedCalls[1].addresseeToken, "",
            "solo hostile reload callout passes empty addressee.name (no 'Psycho', 'everyone', or 'friend')")
        T.equal(capturedCalls[1].rendered, "Reloading! Cover me!",
            "solo hostile reload callout collapses cleanly with NO name at all")
        T.falsy(string.find(capturedCalls[1].rendered, "Psycho", 1, true),
            "solo hostile reload callout never leaks player name")

        -- 2) Hostile NPC with a fellow hostile squadmate ("Vance") near player "Psycho":
        PNC.Registry = { Data = { raider_1 = hostileSolo, raider_2 = hostileMate } }
        PNC.SpatialIndex = { QueryNPCs = function() return { hostileSolo, hostileMate } end }

        local hostileHelper = I.FindLeastThreatenedHelper(hostileSolo, 16, 20000)
        T.truthy(hostileHelper ~= nil and hostileHelper.isPlayer == false,
            "hostile NPC with squadmate picks squadmate, not player")
        T.equal(hostileHelper.id, "raider_2", "hostile NPC picks fellow hostile squadmate Vance")

        capturedCalls = {}
        local spokeSquad = S.TryEmitReloadCallout(hostileSolo, { kind = "player", x = 10, y = 10, z = 0 }, 20000, "test:squad")
        T.equal(spokeSquad, true, "squad hostile reload callout emits")
        T.equal(capturedCalls[1].addresseeToken, "Vance",
            "hostile NPC addresses fellow hostile squadmate Vance")
        T.equal(capturedCalls[1].rendered, "Reloading! Cover me, Vance!",
            "hostile NPC asks squadmate Vance to cover, never player Psycho")

        -- 3) Neutral unrelated stranger near player "Psycho":
        PNC.Registry = { Data = { stranger_1 = neutralStranger } }
        PNC.SpatialIndex = { QueryNPCs = function() return { neutralStranger } end }
        T.equal(I.FindLeastThreatenedHelper(neutralStranger, 16, 30000), nil,
            "unrelated neutral stranger must NOT ask player Psycho for combat cover")

        -- 4) Recruited companion near player "Psycho":
        PNC.Registry = { Data = { comp_1 = companionAlly } }
        PNC.SpatialIndex = { QueryNPCs = function() return { companionAlly } end }
        local compHelper = I.FindLeastThreatenedHelper(companionAlly, 16, 40000)
        T.truthy(compHelper ~= nil and compHelper.isPlayer == true,
            "recruited companion DOES pick allied player Psycho as helper")
        T.equal(compHelper.name, "Psycho", "companion resolves player name Psycho")

        capturedCalls = {}
        local spokeComp = S.TryEmitReloadCallout(companionAlly, { kind = "zombie", x = 15, y = 12, z = 0 }, 40000, "test:comp")
        T.equal(spokeComp, true, "companion reload callout emits")
        T.equal(capturedCalls[1].rendered, "Reloading! Cover me, Psycho!",
            "companion legitimately asks allied player Psycho to cover")

        -- 5) AudienceContext hostility matrix: all hostility variants exclude the player.
        local hostileVariants = {
            { id = "h1", isHostile = true },
            { id = "h2", tacticalClass = "hostile" },
            { id = "h3", activeBehavior = "hostile" },
            { id = "h4", hostility = { mode = "hostile" } },
            { id = "h5", hostility = { attackPlayers = true } },
            { id = "h6", runtime = { hostileToPlayer = true } },
            { id = "h7", runtime = { target = { kind = "player" } } },
        }
        for _, npc in ipairs(hostileVariants) do
            T.equal(Audience.IsHostileToPlayer(npc, playerObj), true,
                "IsHostileToPlayer detects hostility for " .. npc.id)
            T.equal(Audience.CanAddressPlayerAsAlly(npc, playerObj, { requireAlly = true }), false,
                "CanAddressPlayerAsAlly rejects hostile " .. npc.id)
            local aud = Audience.Resolve(npc, { { id = "player", name = "Psycho", isPlayer = true, player = playerObj } }, {
                includeNearbyPlayer = true,
                requireAlly = true,
            })
            T.equal(aud.includesPlayer, false, "Audience.Resolve excludes player for hostile " .. npc.id)
            T.equal(aud.label, "", "Audience.Resolve returns empty label when hostile has no allies")
        end
    end)

    T.test("combat_wound_callouts_and_branching", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        isClient = function() return false end
        isServer = function() return true end

        local worldHours = 50.0
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
                getWorldAgeDaysSinceBegin = function() return worldHours / 24 end,
            }
        end

        SandboxVars = {
            ZombieLore = { Transmission = 1 },
            ProjectHoomans = { NPCZombieInfectionChance = 100, NPCInfectionMortalityHours = 48 },
        }

        local nowMs = 10000
        local deliveredBarks = {}
        local painBarks = {}
        local dirtyMarks = {}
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
                INCAPACITATED_HP = 15,
                INCAPACITATED_GRACE_MS = 3000,
            },
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                IsClientOnly = function() return false end,
                Clamp = function(v, lo, hi)
                    v = tonumber(v) or lo
                    if v < lo then return lo end
                    if v > hi then return hi end
                    return v
                end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
                    return dx * dx + dy * dy
                end,
                ForEachPlayer = function(cb) cb(playerObj) end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, item in pairs(v) do out[k] = item end
                    return out
                end,
            },
            Registry = {
                Data = npcStore,
                Get = function(id) return npcStore[tostring(id)] end,
                GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
                MarkDirty = function(rec, reason)
                    dirtyMarks[#dirtyMarks + 1] = { id = rec and rec.id, reason = reason }
                end,
            },
            SpatialIndex = {
                QueryNPCs = function(rx, ry, radius)
                    local rSq = (tonumber(radius) or 16) ^ 2
                    local out = {}
                    for _, rec in pairs(npcStore) do
                        local dx, dy = (tonumber(rec.x) or 0) - rx, (tonumber(rec.y) or 0) - ry
                        if (dx * dx + dy * dy) <= rSq then out[#out + 1] = rec end
                    end
                    return out
                end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(_player, npcId, eventType, payload)
                    if tostring(eventType) == "combat_injury_pain_reaction" then
                        painBarks[#painBarks + 1] = { npcId = tostring(npcId), text = payload and payload.ambientFlavor and payload.ambientFlavor.text, ambientFlavor = payload and payload.ambientFlavor }
                        return true
                    end
                    deliveredBarks[#deliveredBarks + 1] = {
                        npcId = tostring(npcId),
                        eventType = tostring(eventType),
                        text = payload and payload.ambientFlavor and payload.ambientFlavor.text or nil,
                        ambientFlavor = payload and payload.ambientFlavor or nil,
                        offerIDs = payload and (payload.offerIDs or (payload.ambientFlavor and payload.ambientFlavor.offerIDs)) or nil,
                        semanticEventFacts = payload and payload.semanticEventFacts or nil,
                        lightweightBark = payload and payload.lightweightBark or nil,
                        at = nowMs,
                    }
                    return true
                end,
            },
            Factions = {
                GetFactionID = function(rec) return rec and rec.factionID or nil end,
                AreAllied = function(f1, f2) return f1 ~= nil and f1 == f2 end,
            },
            Relationships = {
                Get = function(observerId, targetKey)
                    local rec = npcStore[tostring(observerId)]
                    local rels = rec and rec.social and rec.social.relationships or nil
                    return type(rels) == "table" and rels[targetKey] or nil
                end,
            },
            SecondaryChannel = {
                RequestBark = function() end,
                SetAlertLevel = function() end,
                RequestGaze = function() end,
            },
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
                    return true, "applied"
                end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
                GetTeamKey = function(rec) return rec and rec.factionID and ("faction:" .. rec.factionID) or "solo" end,
                AreWarningAllies = function(a, b)
                    return a and b and a.factionID ~= nil and a.factionID == b.factionID, "same_faction"
                end,
            },
            Semantics = {},
            ConvoEngine = {},
        }

        T.load("PsychopatzCore", "common", "PsychopatzCore/Spatial/PsychopatzSpatialRelation.lua")
        T.load("PsychopatzCore", "common", "PsychopatzCore/ConvoEngine/S11PolicyEvaluator.lua")
        local Predicate = require "PsychopatzCore/Semantics/PsychopatzSemanticPredicate"
        T.load("ProjectHoomans", "common_lua", "PNC/ConvoEngine/Registry.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/SpeechRealization.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Social/Reaction.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Sandbox.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_WholeBody.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Infection.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Mutation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Treatment.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Snapshot.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_ZombieAttack_Common.lua")

        local Wounds = PNC.NPCWounds
        local Callouts = T.load("ProjectHoomans", "server", "PNC/Semantics/PNC_SemanticCombatTargetCallouts.lua")

        local function assertCleanText(txt, label)
            T.truthy(type(txt) == "string" and txt ~= "", label .. " must produce text")
            T.falsy(string.find(txt, "{", 1, true), label .. " must not leave raw {tokens}: " .. tostring(txt))
            T.falsy(string.find(txt, "}", 1, true), label .. " must not leave raw }tokens}: " .. tostring(txt))
            T.falsy(string.find(txt, "\226\128\148", 1, true), label .. " must not contain em-dash")
            T.falsy(string.find(txt, "--", 1, true), label .. " must not contain double hyphen")
        end

        local function makeNPC(id, name, opts)
            opts = opts or {}
            local rec = {
                id = id,
                name = name,
                alive = true,
                presenceState = "live",
                x = opts.x or 10,
                y = opts.y or 10,
                z = opts.z or 0,
                factionID = opts.factionID or "survivors",
                attackType = opts.attackType or "auto",
                psychopath = opts.psychopath == true,
                traits = opts.traits or {},
                social = opts.social or { relationships = {}, personality = {} },
                runtime = {},
                health = { current = 100, max = 100, state = "normal" },
            }
            npcStore[id] = rec
            liveBodies[id] = { isDead = function() return false end, getX = function() return rec.x end, getY = function() return rec.y end, getZ = function() return rec.z end }
            return rec
        end

        -- 1. All base-game BodyPart wound tiers (worst -> least) + Sandbox saliva transmission toggle.
        do
            local tierOrder = { "scratch", "laceration", "burn", "fracture", "deep_wound", "deep_wound_glass", "bullet", "bite" }
            local prevPri = 0
            for _, wt in ipairs(tierOrder) do
                local st = Wounds.GetWoundStats(wt)
                T.truthy(st, "WoundStats supports base-game type " .. wt)
                T.truthy(st.priority >= prevPri, wt .. " maintains worst-to-least priority order")
                prevPri = st.priority
            end
            T.equal(Wounds.NormalizeWoundType("glass"), "deep_wound_glass", "glass alias normalizes to deep_wound_glass")

            local adrienne = makeNPC("adri", "Adrienne")
            local sammie = makeNPC("sam", "Sammie", { x = 11, social = { relationships = { ["npc:adri"] = { state = "friend", approval = 80 } }, personality = { compassion = 0.85 } } })

            -- Scratch then laceration then bullet then bite preempting cooldown!
            nowMs = 20000
            local okScr = Wounds.ApplyCombatDamage(adrienne, liveBodies.adri, { amount = 4, partId = "ForeArm_L", woundType = "scratch", attackerKind = "zombie" })
            T.truthy(okScr, "scratch damage applies")
            T.equal(#painBarks, 1, "scratch emits immediate pain reaction Beat first")
            T.equal(painBarks[1].ambientFlavor.context.combatReactionRole, "scratch_minor", "scratch pain variant")
            assertCleanText(painBarks[1].text, "scratch pain beat")
            T.equal(deliveredBarks[1].eventType, "combat_wound_received_beat", "scratch emits wound_received_beat")
            assertCleanText(deliveredBarks[1].text, "scratch beat")
            T.contains(string.lower(deliveredBarks[1].text), "left forearm", "scratch names damaged body part")

            -- Higher tier (deep_wound_glass) 200ms later preempts scratch cooldown!
            nowMs = nowMs + 200
            deliveredBarks = {}
            local okGlass = Wounds.ApplyCombatDamage(adrienne, liveBodies.adri, { amount = 11, partId = "UpperLeg_R", woundType = "glass", attackerKind = "npc" })
            T.truthy(okGlass, "glass wound applies")
            T.equal(#deliveredBarks, 1, "higher-tier wound preempts scratch cooldown")
            T.equal(deliveredBarks[1].ambientFlavor.context.combatWoundType, "deep_wound_glass", "carries deep_wound_glass tier")
            assertCleanText(deliveredBarks[1].text, "deep_wound_glass beat")

            -- Burn, fracture, and bullet beats
            for _, spec in ipairs({
                { wt = "burn", part = "Hand_R" },
                { wt = "fracture", part = "LowerLeg_L" },
                { wt = "bullet", part = "Torso_Upper" },
            }) do
                nowMs = nowMs + 5000
                deliveredBarks = {}
                Wounds.ApplyCombatDamage(adrienne, liveBodies.adri, { amount = 10, partId = spec.part, woundType = spec.wt, attackerKind = "npc" })
                T.equal(#deliveredBarks, 1, spec.wt .. " emits beat")
                T.equal(deliveredBarks[1].ambientFlavor.context.combatWoundType, spec.wt, spec.wt .. " variant selected")
                assertCleanText(deliveredBarks[1].text, spec.wt .. " beat")
            end

            -- Lethal saliva bite (Transmission = 1) vs non-transmissible saliva bite (Transmission = 4)
            nowMs = nowMs + 200
            deliveredBarks = {}
            Callouts.ResetRuntime()
            SandboxVars.ZombieLore.Transmission = 1
            local biteTarget = makeNPC("bitten-1", "Raymond")
            local okBiteLethal = Wounds.ApplyCombatDamage(biteTarget, liveBodies["bitten-1"], { amount = 12, partId = "Neck", woundType = "bite", attackerKind = "zombie" })
            T.truthy(okBiteLethal, "lethal bite applies")
            T.truthy(Wounds.HasActiveInfection and (biteTarget.health.body.infection and biteTarget.health.body.infection.active == true), "saliva transmissible bite infects NPC")
            T.equal(deliveredBarks[1].ambientFlavor.context.combatWoundType, "bite_possible_exposure", "fresh bite uses bite_possible_exposure rather than premature bite_lethal")
            T.truthy(#(deliveredBarks[1].offerIDs or {}) >= 3, "bite callout exposes interactive player reply offers")
            assertCleanText(deliveredBarks[1].text, "bite_possible_exposure beat")

            -- Sandbox Transmission = 4 (None / not transmissible via saliva)
            nowMs = nowMs + 6000
            deliveredBarks = {}
            Callouts.ResetRuntime()
            SandboxVars.ZombieLore.Transmission = 4
            local safeBiteNpc = makeNPC("bitten-safe", "Francis")
            local okBiteSafe = Wounds.ApplyCombatDamage(safeBiteNpc, liveBodies["bitten-safe"], { amount = 12, partId = "ForeArm_R", woundType = "bite", attackerKind = "zombie" })
            T.truthy(okBiteSafe, "non-transmissible bite applies")
            T.falsy(safeBiteNpc.health.body.infection, "Transmission=4 does not trigger lethal zombie virus infection")
            T.equal(deliveredBarks[1].ambientFlavor.context.combatWoundType, "bite_non_transmissible", "uses bite_non_transmissible variant")
            assertCleanText(deliveredBarks[1].text, "bite_non_transmissible beat")
            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "ally responds to non-transmissible bite")
            T.equal(deliveredBarks[2].ambientFlavor.speechEventID, "semantic.combat.wound.ally_reaction.bite_non_transmissible_relief",
                "ally reassures non-transmissible saliva rule while urging bleeding control")
            assertCleanText(deliveredBarks[2].text, "bite_non_transmissible ally reply")
        end

        -- 2. Fighting-while-injured callouts: with_wounds & patched_up across body regions and severities.
        do
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            Callouts.ResetRuntime()
            SandboxVars.ZombieLore.Transmission = 1
            local partner = makeNPC("partner", "Sammie", { x = 11 })

            local matrix = {
                { part = "Head", wt = "laceration", patch = false, expect = "with_wounds_head_neck_critical" },
                { part = "Neck", wt = "laceration", patch = true, expect = "patched_up_head_neck_severe" },
                { part = "Torso_Upper", wt = "deep_wound", patch = false, expect = "with_wounds_torso_critical" },
                { part = "Torso_Lower", wt = "laceration", patch = true, expect = "patched_up_torso" },
                { part = "UpperArm_L", wt = "deep_wound", patch = false, expect = "with_wounds_upper_limb_severe" },
                { part = "Hand_R", wt = "laceration", patch = true, expect = "patched_up_upper_limb" },
                { part = "LowerLeg_L", wt = "fracture", patch = false, expect = "with_wounds_lower_limb_severe" },
                { part = "Foot_R", wt = "laceration", patch = true, expect = "patched_up_lower_limb" },
                { part = "ForeArm_L", wt = "scratch", patch = false, expect = "with_wounds_minor" },
                { part = "UpperLeg_L", wt = "scratch", patch = true, expect = "patched_up_minor" },
            }
            for i, c in ipairs(matrix) do
                local f = makeNPC("f-" .. tostring(i), "Adrienne")
                local partHp = c.expect:find("critical") and 30 or (c.expect:find("severe") and 50 or 85)
                f.health.body = { wounds = { [c.part] = { partId = c.part, type = c.wt, bandaged = c.patch, bleedingRate = c.patch and 0 or (c.wt == "scratch" and 0.015 or 0.055) } }, parts = { [c.part] = { current = partHp, max = 100 } } }
                if c.wt == "fracture" and c.patch then f.health.body.wounds[c.part].splinted = true end
                local prof = Callouts.ClassifyActorWoundProfile(f)
                T.truthy(prof, "classifies injury profile for " .. c.expect)
                local variant = Callouts.ResolveFightingInjuredVariant(prof)
                T.equal(variant, c.expect, "variant matches " .. c.expect)
                nowMs = nowMs + 10000
                deliveredBarks = {}
                local ok, usedVar = Callouts.OnFightingWhileInjured(f, { enemyType = "zombie" }, nowMs, { ignoreCooldown = true })
                T.truthy(ok, "OnFightingWhileInjured emits for " .. c.expect)
                T.equal(usedVar, c.expect, "emitted variant equals " .. c.expect)
                assertCleanText(deliveredBarks[1].text, "fighting injured " .. c.expect)
            end
        end

        -- 3. Dynamic participant counts (solo/duo/squad) + Psychopath / Close Bond reactions to lethal bite.
        do
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            Callouts.ResetRuntime()
            SandboxVars.ZombieLore.Transmission = 1

            -- 3a. Solo injured NPC far from allies -> speaks directly to nearby player, 0 NPC replies; silent if player far.
            local solo = makeNPC("solo-npc", "Faustino", { x = 500, y = 500, factionID = "solo_fac" })
            solo.health.body = { wounds = { Torso_Upper = { partId = "Torso_Upper", type = "laceration", bandaged = false, bleedingRate = 0.055 } }, parts = {} }
            playerObj._x, playerObj._y = 503, 500
            nowMs = 150000
            local okSolo = Callouts.OnFightingWhileInjured(solo, nil, nowMs)
            T.truthy(okSolo, "solo injured fighter speaks to nearby player")
            T.equal(deliveredBarks[1].ambientFlavor.context.participantBand, "solo", "records solo participant band")
            T.contains(deliveredBarks[1].text, "Alex", "solo callout addresses player")
            T.equal(Callouts.PendingReplyCount, 0, "solo queues zero NPC replies")

            playerObj._x, playerObj._y = 12, 10
            nowMs = nowMs + 15000
            local okFar = Callouts.OnFightingWhileInjured(solo, nil, nowMs)
            T.falsy(okFar, "solo NPC without allies or player nearby stays silent")

            -- 3b. Squad lethal bite with Close Friend + Psychopath!
            deliveredBarks = {}
            Callouts.ResetRuntime()
            local victim = makeNPC("vic", "Clay", { x = 10, y = 10, factionID = "alpha" })
            local friendAlly = makeNPC("friend-1", "Sammie", {
                x = 11, y = 10, factionID = "alpha",
                social = {
                    relationships = { ["npc:vic"] = { state = "friend", approval = 85 } },
                    personality = { compassion = 0.90, loyalty = 0.85 },
                },
            })
            local psychoAlly = makeNPC("psycho-1", "Vane", {
                x = 12, y = 10, factionID = "alpha",
                psychopath = true,
                social = {
                    relationships = { ["npc:vic"] = { state = "neutral", approval = -10 } },
                    personality = { compassion = 0.05, aggression = 0.95 },
                },
            })
            playerObj._x, playerObj._y = 11, 11
            nowMs = 200000
            local okSquadBite = Wounds.ApplyCombatDamage(victim, liveBodies.vic, { amount = 12, partId = "UpperArm_R", woundType = "bite", attackerKind = "zombie" })
            T.truthy(okSquadBite, "squad victim bite applies")
            T.equal(deliveredBarks[1].ambientFlavor.context.participantBand, "squad", "squad participant band detected")
            T.equal(deliveredBarks[1].ambientFlavor.context.participantCount, 3, "participantCount includes all 3 squad members")
            T.equal(Callouts.PendingReplyCount, 2, "squad queues 2 staggered reactions (psycho threat + close friend)")

            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "first squad reactor fires")
            nowMs = nowMs + 700
            T.equal(Callouts.PumpPendingReplies(nowMs), 1, "second squad reactor fires")
            local sawPsycho, sawFriend = false, false
            for _, b in ipairs(deliveredBarks) do
                assertCleanText(b.text, "squad bite bark")
                if b.npcId == "psycho-1" and b.ambientFlavor.speechEventID == "semantic.combat.wound.ally_reaction.psychopath_bite_execution_threat" then
                    sawPsycho = true
                elseif b.npcId == "friend-1" and b.ambientFlavor.speechEventID == "semantic.combat.wound.ally_reaction.close_bond_bite_lethal" then
                    sawFriend = true
                end
            end
            T.truthy(sawPsycho, "psychopath squadmate delivers cold bite execution threat")
            T.truthy(sawFriend, "close friend squadmate delivers emotional refusal to abandon bitten ally")
            T.truthy(victim.runtime.biteConflictFacts and victim.runtime.biteConflictFacts.challengerStance == "hostile_suspect",
                "exposes pure semantic biteConflictFacts without embedded action command")
            T.equal(victim.runtime.biteConflictFacts.recommendedAction, nil,
                "dialogue callouts do not embed recommendedAction commands")
            local conflictPolicy = Wounds.EvaluateBiteConflictPolicy(psychoAlly, victim)
            T.equal(conflictPolicy.stance, "threaten",
                "EvaluateBiteConflictPolicy resolves threaten stance while exposure is possible")
        end

        -- 4. Interactive ConvoEngine flow + player branching + multi-NPC policy scoring on combat.injury.triage_exchange.
        do
            local FlowRegistry = require "PsychopatzCore/ConvoEngine/FlowRegistry"
            local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
            ConvoDSL.EnsureActiveLanguage()
            ConvoDSL.FlushStream()
            local flow = FlowRegistry.Get("combat.injury.triage_exchange")
            T.truthy(flow and flow.id == "combat.injury.triage_exchange", "triage_exchange flow exported")
            local okVal, valRes = FlowRegistry.Validate(flow)
            T.truthy(okVal, "combat.injury.triage_exchange passes FlowRegistry.Validate: " .. tostring(valRes))

            local startNode = flow.nodes[flow.initial]
            T.truthy(startNode and type(startNode.branchOffers) == "table" and #startNode.branchOffers >= 4,
                "triage_exchange initial node exposes player branchOffers")

            -- Check ChoicePolicy scores psychopath THREATEN vs friend MEDIATE appropriately.
            local ChoicePolicy = require "PNC/ConvoEngine/Social/ChoicePolicy"
            local candidates = {
                { id = "gen.threaten", strategy = "THREATEN", stance = "NEGATIVE", eligibility = { allowed = true } },
                { id = "gen.mediate", strategy = "MEDIATE", stance = "POSITIVE", eligibility = { allowed = true } },
            }
            local psychoPick = ChoicePolicy.Select(candidates, {
                motive = "DISPUTE",
                responderProjection = {
                    actor = { capabilities = { speech = true }, disposition = { aggression = 90, confidence = 80, compassion = 5, forgiveness = 10 } },
                    relationship = { approval = -30, respect = -20 },
                },
            })
            T.equal(psychoPick.selected.strategy, "THREATEN", "psychopath/low-rel chooses THREATEN interjection over MEDIATE")
            local friendPick = ChoicePolicy.Select(candidates, {
                motive = "MEDIATE",
                responderProjection = {
                    actor = { capabilities = { speech = true }, disposition = { aggression = 20, confidence = 65, compassion = 90, forgiveness = 85 } },
                    relationship = { approval = 75, respect = 60 },
                },
            })
            T.equal(friendPick.selected.strategy, "MEDIATE", "compassionate ally chooses MEDIATE over THREATEN")
        end

        -- 5. Stitch/Splint patched tracking, zombie wound beat emission, and multi-NPC TurnPolicy + Conversation execution.
        do
            npcStore, liveBodies, deliveredBarks = {}, {}, {}
            Callouts.ResetRuntime()
            SandboxVars.ZombieLore.Transmission = 1

            -- 5a. Stitch & Splint produce patched_up state and remove glass.
            local patient = makeNPC("patient-1", "Francis", { x = 20, y = 20, factionID = "alpha" })
            patient.presenceState = "live"
            local mate = makeNPC("mate-5", "Adrienne", { x = 21, y = 20, factionID = "alpha" })
            playerObj._x, playerObj._y = 20, 22
            nowMs = 250000
            Wounds.ApplyCombatDamage(patient, liveBodies["patient-1"], { amount = 10, partId = "ForeArm_L", woundType = "glass", attackerKind = "human" })
            Wounds.ApplyCombatDamage(patient, liveBodies["patient-1"], { amount = 8, partId = "LowerLeg_L", woundType = "fracture", attackerKind = "human" })
            local okStitch = Wounds.Stitch(patient, "ForeArm_L", nowMs)
            local okSplint = Wounds.Splint(patient, "LowerLeg_L", nowMs)
            T.truthy(okStitch and okSplint, "Stitch and Splint succeed on deep_wound_glass and fracture")
            local summary = Wounds.BuildStatusSummary(patient)
            T.equal(summary.openWoundCount, 0, "stitched + splinted leaves zero open wounds")
            T.equal(summary.patchedWoundCount, 2, "stitched + splinted tracks 2 patched wounds")
            T.equal(summary.patchState, "patched_up", "status summary reports patched_up after stitch + splint")
            T.falsy(patient.health.body.wounds.ForeArm_L.haveGlass, "Stitch removes glass flag by default")
            local patProf = Callouts.ClassifyActorWoundProfile(patient)
            T.equal(patProf.patchState, "patched_up", "ClassifyActorWoundProfile detects stitched+splinted as patched_up")

            -- 5b. Internal.ApplyZombieWoundDamage emits zombie laceration wound beat when surviving.
            deliveredBarks = {}
            local zVic = makeNPC("zvic-1", "Raymond", { x = 20, y = 20, factionID = "alpha" })
            zVic.presenceState = "live"
            nowMs = 260000
            local zPart = Wounds.Parts.Head
            local zWound, zErr = Wounds.Internal.ApplyZombieWoundDamage(zVic, liveBodies["zvic-1"], {
                getX = function() return 20 end, getY = function() return 20 end, getZ = function() return 0 end,
            }, "zombie-55", zPart, "laceration", 8, { outcome = "rejected" })
            T.truthy(zWound and not zErr, "Internal.ApplyZombieWoundDamage applies surviving zombie laceration")
            T.truthy(#deliveredBarks >= 1, "surviving zombie wound emits wound beat callout")
            T.equal(deliveredBarks[1].ambientFlavor.speechEventID, "semantic.combat.wound.received_beat.laceration",
                "zombie wound beat matches laceration tier")

            -- 5c. Multi-NPC TurnPolicy + Conversation controller handles combat.injury.triage_exchange witness interjection.
            local FlowRegistry = require "PsychopatzCore/ConvoEngine/FlowRegistry"
            local TurnPolicy = require "PNC/ConvoEngine/Social/TurnPolicy"
            local Conversation = require "PNC/ConvoEngine/Social/Conversation"
            local Scene = require "PNC/ConvoEngine/Interaction/Scene"
            local Providers = require "PNC/ConvoEngine/Interaction/Providers"
            local flow = FlowRegistry.Get("combat.injury.triage_exchange")
            local biteNode = flow.nodes[flow.initial]
            local controller = Conversation.New()
            T.truthy(controller and Scene and Providers and FlowRegistry, "Scene/Conversation/TurnPolicy stack loads cleanly")

            local psychoChoice = require("PNC/ConvoEngine/Social/ChoicePolicy").Select({
                { id = "bite.threaten", strategy = "THREATEN", stance = "NEGATIVE", eligibility = { allowed = true } },
                { id = "bite.ask", strategy = "ASK_FOLLOWUP", stance = "NEUTRAL", eligibility = { allowed = true } },
            }, {
                motive = "DISPUTE",
                responderProjection = {
                    actor = { capabilities = { speech = true }, disposition = { aggression = 95, compassion = 5 } },
                    relationship = { approval = -30 },
                },
            })
            local friendChoice = require("PNC/ConvoEngine/Social/ChoicePolicy").Select({
                { id = "bite.mediate", strategy = "MEDIATE", stance = "POSITIVE", eligibility = { allowed = true } },
                { id = "bite.corroborate", strategy = "CORROBORATE", stance = "POSITIVE", eligibility = { allowed = true } },
            }, {
                motive = "MEDIATE",
                responderProjection = {
                    actor = { capabilities = { speech = true }, disposition = { aggression = 15, compassion = 90 } },
                    relationship = { approval = 80 },
                },
            })
            local turn = TurnPolicy.Select({
                participants = {
                    { id = "bitten_npc", kind = "npc" },
                    { id = "player_1", kind = "player", isPlayer = true },
                    { id = "psycho_ally", kind = "npc" },
                    { id = "friend_ally", kind = "npc" },
                },
                currentSpeakerID = "bitten_npc",
                currentRecipientID = "player_1",
                allowInterjectionOverPlayerWait = true,
                choicesByActor = {
                    psycho_ally = psychoChoice,
                    friend_ally = friendChoice,
                },
                interjections = {
                    psycho_ally = { allowed = true, priority = 0.55, motive = "DISPUTE", role = "witness", outcome = "bite_execution_threat" },
                    friend_ally = { allowed = true, priority = 0.15, motive = "MEDIATE", role = "mediator", outcome = "mediator_deescalates" },
                },
            })
            T.equal(turn.mode, "emit", "multi-NPC turn arbitration fires witness interjection on triage exchange")
            T.equal(turn.actorID, "psycho_ally", "higher-priority hostile interjection surfaces first")
            T.truthy(biteNode and controller:History("combat.injury.triage_exchange") ~= nil,
                "Conversation controller history initializes cleanly for triage_exchange")
        end
    end)

    T.test("conversation_architecture_contract", function()
        -- Durable Conversation architecture contract.
        --
        -- This replaces the phase-by-phase migration absence tests.  It protects the
        -- steady-state boundaries and keeps the useful semantic/runtime
        -- characterization in one place; Git history remains the migration archive.
        -- uses shared kernel T
        T.addPackagePaths()

        local function exists(path)
            local handle = io.open(path, "rb")
            if handle then handle:close() return true end
            return false
        end

        local function absent(scope, relative)
            T.falsy(
                exists(T.path("ProjectHoomans", scope, relative)),
                "retired Conversation surface remains: " .. relative
            )
        end

        -- First-party migration registries are archive-only.  The two compatibility
        -- adapters below intentionally keep their provider-owned transport surfaces,
        -- but no longer advertise them as Hoomans Flavor authorities.
        local deleted = {
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Core.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_GroupA.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_GroupB.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_GroupC.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Call.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Call_Ally.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Call_Hostile.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Call_Other.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Repeat.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Repeat_Lines.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Repeat_Lines_Ally.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Repeat_Lines_Hostile.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Repeat_Lines_Wider.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Shared.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_Incapacitated_Update.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_LeaderDeath.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_LeaderDeath_Close.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorDefinitions_LeaderDeath_Wider.lua" },
            { "client", "PNC/Compatibility/Mods/Bandits/PNC_Bandits_HoomansFlavorDefinitions.lua" },
            { "client", "PNC/Compatibility/Mods/Necroa/PNC_Necroa_HoomansFlavorDefinitions.lua" },
            { "client", "PNC/Compatibility/Mods/ProjectALife/PNC_ProjectALife_FlavorDefinitions.lua" },
            { "shared", "PNC/Conversation/PNC_ConversationToolReplyCatalog.lua" },
            { "shared", "PNC/Core/Commands/PNC_CompanionCommandFlavor.lua" },
            { "shared", "PNC/Core/Commands/PNC_CompanionCommandFlavorDefinitions.lua" },
            { "shared", "PNC/Core/Commands/PNC_CompanionCommandFlavorDefinitions_Core.lua" },
            { "shared", "PNC/Core/Commands/PNC_CompanionCommandFlavorDefinitions_Base.lua" },
            { "shared", "PNC/Core/Commands/PNC_CompanionCommandFlavorDefinitions_TypedA.lua" },
            { "shared", "PNC/Core/Commands/PNC_CompanionCommandFlavorDefinitions_TypedB.lua" },
            { "shared", "PNC/Core/Social/PNC_FlavorTextResolver.lua" },
            { "shared", "PNC/Core/Social/PNC_FlavorTextResolver_Constants.lua" },
            { "shared", "PNC/Core/Identity/PNC_FlavorAddress.lua" },
            { "client", "PNC/Conversation/PNC_SocialFlavorPresentation.lua" },
            { "shared", "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_Flavor.lua" },
            { "client", "PNC/Compatibility/Mods/Necroa/PNC_Necroa_ZombieFlavor.lua" },
        }
        for _, entry in ipairs(deleted) do absent(entry[1], entry[2]) end

        T.truthy(exists(T.path("ProjectHoomans", "shared",
            "PNC/Core/Compatibility/Mods/Bandits/PNC_Bandits_SpeechBridge.lua")),
            "Bandits transport bridge has a neutral ownership name")
        T.truthy(exists(T.path("ProjectHoomans", "client",
            "PNC/Compatibility/Mods/Necroa/PNC_Necroa_ZombieCaptionAdapter.lua")),
            "Necroa provider caption adapter has a neutral ownership name")

        local workerSource = T.repository
            .. "/tools/providers/pnc/lua/worker/ProductionModules_ConversationSemantic.lua"
        local workerHandle = assert(io.open(workerSource, "rb"))
        local workerText = workerHandle:read("*a")
        workerHandle:close()
        T.falsy(workerText:find("PNC_ConversationToolReplyCatalog", 1, true),
            "worker does not load the deleted wording registry")
        T.falsy(workerText:find("PNC_SocialFlavorDefinitions", 1, true),
            "worker does not load deleted prose definitions")

        local composition = T.read(
            "ProjectHoomans", "client", "PNC/Composition/PNC_ClientComposition.lua"
        )
        T.falsy(composition:find("PNC_Necroa_ZombieFlavor", 1, true),
            "client composition does not load the old Flavor-named adapter")
        T.truthy(composition:find("PNC_Necroa_ZombieCaptionAdapter", 1, true),
            "client composition loads the provider caption adapter")

        local coreRepository = assert(os.getenv("PZ_TEST_CORE_REPOSITORY"),
            "PZ_TEST_CORE_REPOSITORY is required")
        local convoBlocksRoot = coreRepository
            .. "/Contents/mods/PsychopatzCore/common/media/translation/EN/ConvoBlocks"
        local legacyCodebuilderCheck = io.popen(
            "find '" .. (coreRepository .. "/tools/semantic_harness/codebuilder"):gsub("'", "'\\''")
                .. "' -type f 2>/dev/null || true",
            "r"
        )
        local legacyCheck = legacyCodebuilderCheck and legacyCodebuilderCheck:read("*a") or ""
        if legacyCodebuilderCheck then legacyCodebuilderCheck:close() end
        T.equal(legacyCheck, "", "legacy Core codebuilder pipeline is retired")
        local contentFiles = {}
        local quotedRoot = "'" .. convoBlocksRoot:gsub("'", "'\\''") .. "'"
        local finder = assert(io.popen(
            "find " .. quotedRoot .. " -type f -name '*.convo' -print | sort",
            "r"
        ))
        for fileName in finder:lines() do
            table.insert(contentFiles, fileName)
        end
        finder:close()
        T.truthy(#contentFiles >= 1, "Core-owned ConvoDSL (.convo) packs are discoverable")
        for _, fileName in ipairs(contentFiles) do
            local sourceHandle = assert(io.open(fileName, "rb"))
            local contentSource = sourceHandle:read("*a")
            sourceHandle:close()
            for _, marker in ipairs({
                ".migrated.", "MIGRATED_", "legacySource", "migrated_events",
                "semanticAuthority", "generatedCompatibility",
            }) do
                T.falsy(contentSource:find(marker, 1, true),
                    fileName .. " retains migration marker: " .. marker)
            end
        end

        -- Current metadata contains the real authority boundary, never the phase
        -- vocabulary that described how the repository got here.
        PNC = { Semantics = {} }
        require "PsychopatzCore/Semantics/PsychopatzSemantic"
        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
        local Reactions = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/Reaction.lua")
        local Ownership = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CategoryOwnership.lua")

        for _, categoryID in ipairs({
            "projecthoomans:wellbeing",
            "projecthoomans:small_talk",
            "projecthoomans:ask_about",
        }) do
            local metadata = Ownership.Get(categoryID)
            T.truthy(metadata, categoryID .. " has semantic ownership metadata")
            T.equal(metadata.authority, "semantic_response_flow",
                categoryID .. " selects meaning through semantics")
            T.equal(metadata.registryRole, "eligibility_gates_effects_projection",
                categoryID .. " retains registry data authority only")
            T.equal(metadata.registryOwner, "conversation_registry_data",
                categoryID .. " names the registry data owner")
            T.equal(metadata.legacyRegistry, nil,
                categoryID .. " has no legacy registry field")
            T.equal(metadata.migrationPhase, nil,
                categoryID .. " has no migration phase field")
        end

        local function eventFacts(eventID)
            return {
                [eventID] = {
                    eventRef = eventID,
                    summary = "an authoritative event occurred",
                    happened = "an authoritative event occurred",
                    authoritative = true,
                    disclosure = "player",
                },
            }
        end

        for index, eventType in ipairs({
            "conversation_safety", "zombie_kill_witnessed",
            "follower_abandoned_zombie", "zombie_horde_detected",
            "incapacitated_call", "incapacitated_update", "incapacitated_repeat",
            "witnessed_leader_death", "bandit_attack", "necroa_mask_removed",
            "projectalife_meta", "companion_dog_feed",
        }) do
            local eventID = "event:conversation-contract:" .. tostring(index)
            local result = Reactions.Resolve({
                eventType = eventType,
                eventID = eventID,
                npcID = "npc-conversation-contract",
                act = "REACT",
                context = {
                    eventType = eventType,
                    eventRef = eventID,
                    socialRole = "neutral",
                    factRefs = { eventID },
                    semanticEventFacts = eventFacts(eventID),
                    projectALifeKind = "gunfire",
                    companionDogSex = "male",
                },
            })
            T.truthy(result and result.responsePlan,
                eventType .. " retains one semantic response plan")
            T.truthy(result and result.realizationID,
                eventType .. " retains a selected realization")
            T.truthy(result and result.fallback and result.fallback ~= "",
                eventType .. " retains selected content wording")
        end

        local SocialContext = require "PNC/Core/Social/PNC_SemanticSocialContext"
        local AddressResolver = require "PNC/Semantics/PNC_SemanticAddressResolver"
        T.equal(PNC.FlavorText, nil, "FlavorText compatibility namespace is absent")
        T.equal(PNC.FlavorAddress, nil, "FlavorAddress compatibility namespace is absent")
        T.equal(PNC.Semantics.SocialContext, SocialContext,
            "social facts use the semantic context provider")
        T.equal(PNC.Semantics.AddressResolver, AddressResolver,
            "identity terms use the semantic address resolver")
        local address = AddressResolver.Resolve({
            relationshipKind = "companion", persona = "casual", gender = "male",
        })
        T.equal(address.id, "bro", "semantic addressing preserves the friendly term")
    end)

    T.test("conversation_audience", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { Conversation = {} }

        local Audience = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationAudience.lua"
        )

        local function resolve(entry, relationshipID)
            return Audience.Resolve(entry, relationshipID)
        end

        local colonist = {
            snapshot = {
                tacticalClass = "colonist",
            },
        }

        local firstMeet = resolve(colonist, "FirstMeet")
        T.equal(firstMeet.audience, "neutral", "first meet audience")
        T.equal(firstMeet.reason, "first_meet_relationship", "first meet reason")
        T.equal(firstMeet.tacticalClass, "colonist", "tactical class is preserved")
        T.falsy(firstMeet.playerHostile, "first meet is not hostile")
        T.falsy(firstMeet.audiences.member, "first meet is not a member")

        local acquaintance = resolve(colonist, "Acquaintance")
        T.equal(acquaintance.audience, "neutral", "acquaintance audience")
        T.equal(acquaintance.reason, "acquaintance_relationship",
            "acquaintance reason")

        local member = resolve(colonist, "Member")
        T.equal(member.audience, "member", "member audience")
        T.equal(member.reason, "member_relationship", "member reason")
        T.truthy(member.audiences.member, "member audience flag")
        T.falsy(member.audiences.neutral, "member is not neutral")

        local lover = resolve(colonist, "Lover")
        T.equal(lover.audience, "special", "lover audience")
        T.equal(lover.reason, "lover_relationship", "lover reason")
        T.truthy(lover.audiences.special, "special audience flag")

        local hostile = resolve({
            snapshot = {
                tacticalClass = "colonist",
                hostility = { attackPlayers = true },
            },
        }, "Member")
        T.equal(hostile.audience, "hostile", "player-hostile audience wins")
        T.equal(hostile.reason, "player_hostile", "player-hostile reason")
        T.truthy(hostile.playerHostile, "player hostility is explicit")
        T.truthy(hostile.audiences.hostile, "hostile audience flag")
        T.falsy(hostile.audiences.member, "hostile is not a member audience")

        local tacticalHostileOnly = resolve({
            snapshot = {
                tacticalClass = "hostile",
                hostility = { attackPlayers = false },
            },
        }, "FirstMeet")
        T.equal(tacticalHostileOnly.audience, "neutral",
            "tactical hostility alone does not open hostile parley")
        T.falsy(tacticalHostileOnly.playerHostile,
            "missing player hostility fails closed")

        local profile = Audience.BuildProfile(
            colonist,
            nil,
            "Member",
            false
        )
        T.equal(profile.audience, "member", "profile audience")
        T.equal(profile.baseEstablished, false, "profile base state")
        T.equal(profile.tacticalClass, "colonist", "profile tactical class")
    end)

    T.test("conversation_authority", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local SERVER = T.path("ProjectHoomans", "server", "")
        local COMMON = T.path("ProjectHoomans", "common_lua", "")
        T.addPackagePaths()

        local globalData = {}
        local sent = {}
        local relationshipEffects = 0
        local recruitmentCalls = 0
        local worldHours = 100
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }
        GlobalModData = { save = function() end }
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHours end }
        end
        getWorld = function() return "authority-world" end
        getModFileReader = function(modID, path)
            local candidates = {
                T.path(tostring(modID), "common_mod", path),
                T.path(tostring(modID), "mod", path),
            }
            local file
            for _, candidate in ipairs(candidates) do
                file = io.open(candidate, "r")
                if file then break end
            end
            if not file then return nil end
            return {
                readLine = function() return file:read("*l") end,
                close = function() file:close() end,
            }
        end

        local player = {
            getUsername = function() return "Tester" end,
            getOnlineID = function() return 7 end,
        }
        local record = {
            id = "npc-authority",
            tacticalClass = "neutral",
            hostility = { attackPlayers = false },
            runtime = {
                conversationLease = {
                    token = "lease-token",
                    maximumDistance = 6,
                    dangerRadius = 8,
                },
            },
            social = { morale = 5 },
        }

        PNC = {
            Network = {
                SendToPlayer = function(_, command, payload)
                    sent[#sent + 1] = { command = command, payload = payload }
                    return true
                end,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
                GetLiveZombie = function() return {} end,
            },
            PlayerCharacters = {
                GetEntityKey = function() return "player:account:character-1" end,
            },
            EntityRef = {
                Parse = function()
                    return { kind = "player", characterUUID = "character-1" }
                end,
            },
            Relationships = {
                Get = function()
                    return {
                        exists = true,
                        approval = 25,
                        respect = 20,
                        familiarity = 20,
                        state = "admire",
                    }
                end,
                ApplyConversationEffect = function(_, _, effect)
                    relationshipEffects = relationshipEffects + 1
                    return true, "applied", effect
                end,
            },
            ConversationScene = {
                ValidateConversationLease = function()
                    return true
                end,
                Begin = function(_, _, _, token)
                    if token ~= "lease-token" then return false, "invalid_lease" end
                    return true, record.runtime.conversationLease
                end,
            },
        }

        T.load(SHARED .. "PNC/Core/Base/PNC_Constants.lua")
        T.load("PsychopatzCore", "common",
            "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry.lua")
        T.load(SHARED .. "PNC/Conversation/Blocks/PNC_ConversationRules.lua")
        T.load(SHARED .. "PNC/Conversation/Blocks/PNC_ConversationSelector.lua")
        T.load(SHARED .. "PNC/Conversation/Memory/PNC_ConversationMemory.lua")
        T.load(COMMON .. "PNC/Conversation/Composition/PNC_ConversationAdopterDefinitions.lua")
        T.load(SHARED .. "PNC/Core/Persistence/PNC_Storage.lua")
        T.load(SERVER .. "PNC/Conversation/PNC_ConversationHistory.lua")
        T.load(SERVER .. "PNC/Conversation/PNC_ConversationAuthority.lua")

        local Registry = PsychopatzCore.Conversation.Registry
        local History = PNC.Conversation.History
        local Authority = PNC.Conversation.Authority

        History.Load()
        local pairContext = {
            characterUUID = "character-1",
            npcID = "npc-1",
            worldAgeHours = 10,
        }
        History.Commit("subject", { scope = "pair" }, pairContext, "outcome-a")
        local pair = History.Get("subject", { scope = "pair" }, pairContext)
        T.equal(pair.useCount, 1, "pair use count")
        T.equal(pair.lastOutcomeID, "outcome-a", "pair outcome")
        T.equal(History.Check("subject", {
            scope = "pair", cooldownHours = 5,
        }, { characterUUID = "character-1", npcID = "npc-1", worldAgeHours = 12 }),
            false, "cooldown blocks early reuse")
        T.truthy(History.Check("subject", {
            scope = "pair", cooldownHours = 5,
        }, { characterUUID = "character-1", npcID = "npc-1", worldAgeHours = 15 }),
            "cooldown expires")
        local scopes = {
            pair = History.BuildKey("pair", "c", "n", "s"),
            character = History.BuildKey("character", "c", "n", "s"),
            npc = History.BuildKey("npc", "c", "n", "s"),
            world = History.BuildKey("world", "c", "n", "s"),
        }
        T.truthy(scopes.pair ~= scopes.character and scopes.character ~= scopes.npc
            and scopes.npc ~= scopes.world, "history scopes have distinct keys")
        T.truthy(History.Save(false), "history persists through ModStorage")
        T.equal(PNC.Storage.Read(History.MODDATA_KEY).version, 1, "history schema version")

        local fingerprint = Registry.GetFingerprint()
        T.truthy(Authority.HandleCategory(player, {
            requestID = "category-1",
            npcID = record.id,
            token = "lease-token",
            categoryID = "projecthoomans:wellbeing",
            registryFingerprint = fingerprint,
        }), "authoritative category accepted")
        local categoryResult = sent[#sent]
        T.equal(categoryResult.command, PNC.Const.CMD_CONVERSATION_BLOCK,
            "block response command")
        T.equal(categoryResult.payload.success, true, "block response success")
        T.equal(categoryResult.payload.blockID,
            "projecthoomans:wellbeing_neutral",
            "eligible neutral wellbeing block selected")

        T.truthy(Authority.HandleChoice(player, {
            requestID = "choice-1",
            npcID = record.id,
            token = "lease-token",
            blockID = categoryResult.payload.blockID,
            nodeID = "opening",
            choiceID = "condition",
            registryFingerprint = fingerprint,
        }), "authoritative choice accepted")
        local outcome = sent[#sent]
        T.equal(outcome.command, PNC.Const.CMD_CONVERSATION_OUTCOME,
            "outcome response command")
        T.equal(outcome.payload.success, true, "outcome success")
        T.equal(outcome.payload.outcomeID, "reply",
            "wellbeing choice resolves its authored outcome")
        T.equal(outcome.payload.nextNodeID, "$root",
            "simple wellbeing choice returns to the conversation root")
        T.equal(outcome.payload.close, false,
            "built-in subtopic does not close the conversation")
        T.equal(outcome.payload.closeReason, nil,
            "non-terminal outcome has no close reason")
        T.equal(relationshipEffects, 1, "effect applied exactly once")
        local categoryHistory = History.Get(
            "category:projecthoomans:wellbeing",
            { scope = "pair" },
            Authority.BuildContext(player, record, "lease-token")
        )
        T.equal(categoryHistory.useCount, 1, "category use slot advances after commit")

        PNC.Recruitment = {
            TryConversation = function(_, _, relationship)
                recruitmentCalls = recruitmentCalls + 1
                T.equal(relationship.approval, 25,
                    "recruitment receives current approval")
                return false, "relationship_threshold", {
                    eligible = false,
                    score = 35,
                    threshold = 70,
                }
            end,
        }
        local recruitFingerprint = Registry.GetFingerprint()
        local recruitAccepted, recruitReason = Authority.HandleRecruit(player, {
            requestID = "recruit-1",
            npcID = record.id,
            token = "lease-token",
            registryFingerprint = recruitFingerprint,
        })
        T.equal(recruitAccepted, false, "insufficient recruit relationship rejected")
        T.equal(recruitReason, "relationship_threshold",
            "recruitment reports relationship threshold")
        T.equal(recruitmentCalls, 1, "first recruit attempt reaches evaluator")
        T.equal(relationshipEffects, 2,
            "rejected recruitment applies its relationship penalty")
        T.equal(sent[#sent].payload.relationshipDelta.approval, -2,
            "rejected recruitment lowers approval")
        T.equal(sent[#sent].payload.relationshipDelta.respect, -1,
            "rejected recruitment lowers respect")
        T.equal(sent[#sent].payload.npcReaction, "declined",
            "genuine recruitment refusal carries an NPC decline reaction")
        T.truthy(sent[#sent].payload.responseKey,
            "genuine recruitment refusal carries authored dialogue")
        local repeatedRecruit, repeatedRecruitReason = Authority.HandleRecruit(player, {
            requestID = "recruit-2",
            npcID = record.id,
            token = "lease-token",
            registryFingerprint = recruitFingerprint,
        })
        T.equal(repeatedRecruit, false,
            "repeated insufficient recruit relationship remains rejected")
        T.equal(repeatedRecruitReason, "relationship_threshold",
            "repeated recruitment is evaluated instead of cooldown-gated")
        T.equal(recruitmentCalls, 2,
            "repeated recruitment reaches evaluator without a time gate")
        T.equal(relationshipEffects, 3,
            "each rejected recruitment attempt applies its annoyance penalty")
        T.equal(sent[#sent].payload.relationshipDelta.approval, -2,
            "repeated rejection still lowers approval")
        T.equal(sent[#sent].payload.relationshipDelta.respect, -1,
            "repeated rejection still lowers respect")
        T.equal(sent[#sent].payload.npcReaction, "declined",
            "repeated genuine refusal carries an NPC decline reaction")

        local invalidRecruit, invalidRecruitReason = Authority.HandleRecruit(player, {
            requestID = "recruit-invalid-lease",
            npcID = record.id,
            token = "wrong-token",
            registryFingerprint = recruitFingerprint,
        })
        T.equal(invalidRecruit, false, "invalid recruit lease rejected")
        T.equal(invalidRecruitReason, "invalid_lease",
            "invalid recruit lease reports its transport failure")
        T.equal(sent[#sent].payload.npcReaction, nil,
            "invalid recruit lease has no NPC decline reaction")
        T.equal(sent[#sent].payload.responseKey, nil,
            "invalid recruit lease has no authored NPC refusal")

        local replayed, replayReason = Authority.HandleChoice(player, {
            requestID = "choice-1",
            npcID = record.id,
            token = "lease-token",
            blockID = categoryResult.payload.blockID,
            nodeID = "opening",
            choiceID = "condition",
            registryFingerprint = fingerprint,
        })
        T.equal(replayed, false, "replay rejected")
        T.equal(replayReason, "replayed_request", "replay rejection reason")
        T.equal(relationshipEffects, 3, "replay does not duplicate effect")
        T.equal(sent[#sent].payload.success, false, "replay response rejected")

        T.truthy(History.Save(false), "conversation history saves")
        History.Load()

        local accepted, reason = Authority.HandleCategory(player, {
            requestID = "category-forged",
            npcID = record.id,
            token = "wrong-token",
            categoryID = "projecthoomans:wellbeing",
            registryFingerprint = fingerprint,
        })
        T.equal(accepted, false, "forged lease rejected")
        T.equal(reason, "invalid_lease", "forged lease reason")
        T.equal(sent[#sent].payload.npcID, record.id,
            "rejection identifies the conversation for client recovery")

        accepted, reason = Authority.HandleCategory(player, {
            requestID = "category-mismatch",
            npcID = record.id,
            token = "lease-token",
            categoryID = "projecthoomans:wellbeing",
            registryFingerprint = "wrong",
        })
        T.equal(accepted, false, "registry mismatch rejected")
        T.equal(reason, "registry_mismatch", "registry mismatch reason")
        T.equal(sent[#sent].payload.npcID, record.id,
            "registry rejection identifies the active conversation")

        record.runtime.conversationLease.conversationState = nil
        local missingState, missingStateReason = Authority.HandleChoice(player, {
            requestID = "choice-missing-state",
            npcID = record.id,
            token = "lease-token",
            blockID = categoryResult.payload.blockID,
            nodeID = "opening",
            choiceID = "condition",
            registryFingerprint = fingerprint,
        })
        T.equal(missingState, false,
            "choice without server conversation state was not rejected")
        T.equal(missingStateReason, "conversation_state_missing",
            "missing conversation state reported the wrong reason")
        T.equal(sent[#sent].payload.success, false,
            "missing conversation state did not return a client outcome")

        local admissionCalls = 0
        record.affiliation = { factionID = "mobile-faction" }
        PNC.Factions = {
            GetPlayerFaction = function() return { id = "player-faction" } end,
        }
        PNC.MobileSettlementVisitService = {
            GetNPCVisit = function() return {
                active = true,
                kind = "settlement_admission",
                visitID = "visit-authority",
                expiresAt = worldHours + 12,
            } end,
            AdmitPlayer = function(_, npcID, visitID)
                admissionCalls = admissionCalls + 1
                T.equal(npcID, record.id, "admission carries the selected NPC")
                T.equal(visitID, "visit-authority",
                    "admission carries the authoritative visit id")
                return true, "settlement_member_admitted", {
                    npcID = record.id,
                    communityID = "player-community",
                    factionID = "player-faction",
                }
            end,
        }
        local admissionAccepted, admissionReason =
            Authority.HandleSettlementAdmission(player, {
                requestID = "settlement-admission-1",
                npcID = record.id,
                token = "lease-token",
                visitID = "visit-authority",
                registryFingerprint = fingerprint,
            })
        T.truthy(admissionAccepted, admissionReason)
        T.equal(admissionCalls, 1,
            "settlement admission reaches the server service exactly once")
        T.equal(sent[#sent].command,
            PNC.Const.CMD_CONVERSATION_SETTLEMENT_ADMISSION_RESULT,
            "settlement admission response uses its dedicated command")
        T.equal(sent[#sent].payload.success, true,
            "settlement admission response succeeds")
        T.equal(sent[#sent].payload.responseKey,
            "response.settlement_admission.accepted.1",
            "settlement admission response carries its dedicated dialogue key")
        local admissionReplay, admissionReplayReason =
            Authority.HandleSettlementAdmission(player, {
                requestID = "settlement-admission-1",
                npcID = record.id,
                token = "lease-token",
                visitID = "visit-authority",
                registryFingerprint = fingerprint,
            })
        T.falsy(admissionReplay, "settlement admission replay is rejected")
        T.equal(admissionReplayReason, "replayed_request",
            "settlement admission replay reports the correct reason")
        T.equal(admissionCalls, 1,
            "settlement admission replay does not duplicate the transfer")

        local ambientVisitCalls = 0
        record.runtime.conversationLease = {
            token = "lease-token",
            maximumDistance = 6,
            dangerRadius = 8,
        }
        PNC.AmbientVisitService = {
            Invite = function(invitedRecord, invitedPlayer, relationship, options)
                ambientVisitCalls = ambientVisitCalls + 1
                T.equal(invitedRecord, record,
                    "ambient visit carries the selected NPC")
                T.equal(invitedPlayer, player,
                    "ambient visit carries the requesting player")
                T.equal(relationship.state, "admire",
                    "ambient visit carries the server relationship")
                T.equal(options.authorized, true,
                    "ambient visit authority marker is server-set")
                return true, "ambient_visit_started", {
                    siteLabel = "living room",
                }
            end,
        }
        local ambientAccepted, ambientReason =
            Authority.HandleAmbientVisit(player, {
                requestID = "ambient-visit-1",
                npcID = record.id,
                token = "lease-token",
                registryFingerprint = fingerprint,
            })
        T.truthy(ambientAccepted, ambientReason)
        T.equal(ambientVisitCalls, 1,
            "ambient visit reaches the temporary lease exactly once")
        T.equal(sent[#sent].command,
            PNC.Const.CMD_CONVERSATION_AMBIENT_VISIT_RESULT,
            "ambient visit response uses its dedicated command")
        T.equal(sent[#sent].payload.success, true,
            "ambient visit response succeeds")
        T.equal(sent[#sent].payload.responseKey,
            "response.ambient_visit.accepted.1",
            "ambient visit response carries its dedicated dialogue key")
        T.equal(sent[#sent].payload.visit.siteLabel, "living room",
            "ambient visit response carries the resolved site label")
        local ambientReplay, ambientReplayReason =
            Authority.HandleAmbientVisit(player, {
                requestID = "ambient-visit-1",
                npcID = record.id,
                token = "lease-token",
                registryFingerprint = fingerprint,
            })
        T.falsy(ambientReplay, "ambient visit replay is rejected")
        T.equal(ambientReplayReason, "replayed_request",
            "ambient visit replay reports the correct reason")
        T.equal(ambientVisitCalls, 1,
            "ambient visit replay does not duplicate the lease")

        -- Departure must remain a server-authoritative warning/confirmation bridge.
        -- The gameplay mutation itself stays in the production ColonistDeparture
        -- service; this authority test verifies that the conversation path invokes it
        -- once and forwards its real result/close contract.
        record.recruited = true
        record.affiliation = { factionID = "player-faction" }
        local departureCalls = 0
        local departureEnded = 0
        PNC.ColonistDeparture = {
            CanPlayerManage = function(_, managedRecord, playerKey)
                T.equal(managedRecord, record,
                    "departure authority validates the current colonist record")
                T.equal(playerKey, "player:account:character-1",
                    "departure authority passes the authoritative player key")
                return true, nil, playerKey
            end,
            GetPreview = function()
                return { eligible = true, approvalThreshold = -60 }
            end,
            Depart = function(_, cause, options)
                departureCalls = departureCalls + 1
                T.equal(cause, "manual",
                    "confirmed departure uses the existing manual executor cause")
                T.equal(options.ownerKey, "player:account:character-1",
                    "confirmed departure uses the validated owner key")
                return true, "colonist_departed", {
                    sourceFactionID = "player-faction",
                    factionID = "mobile-departed",
                    penalty = {
                        before = { approval = 25, respect = 20 },
                        after = { approval = -25, respect = -30 },
                        delta = { approval = -50, respect = -50 },
                    },
                }
            end,
        }
        PNC.ConversationScene.End = function()
            departureEnded = departureEnded + 1
        end
        local departureFingerprint = Registry.GetFingerprint()
        local warningAccepted, warningReason = Authority.HandleDeparture(player, {
            requestID = "departure-warning-1",
            npcID = record.id,
            token = "lease-token",
            confirm = false,
            registryFingerprint = departureFingerprint,
        })
        T.falsy(warningAccepted, "departure first presents a confirmation warning")
        T.equal(warningReason, "departure_confirmation_required",
            "departure warning has the stable confirmation reason")
        T.equal(sent[#sent].payload.warning, true,
            "departure warning is delivered by the authoritative result")
        T.equal(departureCalls, 0,
            "departure warning does not mutate faction or relationship state")
        local confirmAccepted, confirmReason = Authority.HandleDeparture(player, {
            requestID = "departure-confirm-1",
            npcID = record.id,
            token = "lease-token",
            confirm = true,
            registryFingerprint = departureFingerprint,
        })
        T.truthy(confirmAccepted, confirmReason)
        T.equal(confirmReason, "colonist_departed",
            "confirmed departure returns the authoritative executor result")
        T.equal(departureCalls, 1,
            "confirmed departure invokes the existing executor exactly once")
        T.equal(departureEnded, 1,
            "successful departure ends the server conversation lease once")
        T.equal(sent[#sent].payload.success, true,
            "confirmed departure returns success")
        T.equal(sent[#sent].payload.closeReason, "colonist_departed",
            "confirmed departure carries the native close reason")
        T.equal(sent[#sent].payload.relationshipDelta.approval, -50,
            "confirmed departure forwards the relationship penalty")
    end)

    T.test("conversation_category_eligibility", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        PNC = {}
        T.load("PsychopatzCore", "common",
            "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry.lua")
        T.load(SHARED .. "PNC/Conversation/Blocks/PNC_ConversationRules.lua")
        T.load(SHARED .. "PNC/Conversation/Blocks/PNC_ConversationSelector.lua")

        local Registry = PsychopatzCore.Conversation.Registry
        local Selector = PNC.Conversation.Selector

        local categoryID = "test:caravan"
        local providerID = "test:caravan_roles"
        local textSource = {
            modID = "ProjectHoomans",
                pathPattern = "media/translation/{language}/Conversation/Text/test/category.json",
            domain = "test.conversation.basic",
        }

        T.truthy(Registry.RegisterCategory(categoryID, {
            ownerModID = "ProjectHoomans",
            labelKey = "category.test_caravan",
            order = 1,
            textSource = textSource,
        }), "category registration")
        T.truthy(Registry.RegisterCategoryEligibilityProvider(providerID, {
            evaluate = function(category, context)
                if category.id ~= categoryID then return true end
                return context and context.role == "merchant",
                    "test_requires_merchant"
            end,
        }), "category provider registration")

        local eligible, reason = Selector.IsCategoryEligible(categoryID, {
            role = "merchant",
            worldAgeHours = 10,
        })
        T.truthy(eligible, "merchant category is eligible")
        T.equal(reason, nil, "eligible category has no rejection reason")

        eligible, reason = Selector.IsCategoryEligible(categoryID, {
            role = "guard",
            worldAgeHours = 10,
        })
        T.falsy(eligible, "guard category is rejected")
        T.equal(reason, "test_requires_merchant",
            "category provider reason reaches selection")

        T.truthy(Registry.UnregisterCategoryEligibilityProvider(providerID),
            "category provider unregisters")
        eligible = Selector.IsCategoryEligible(categoryID, {
            role = "guard",
            worldAgeHours = 10,
        })
        T.truthy(eligible, "unregistered provider no longer gates category")

        T.truthy(Registry.RegisterCategoryEligibilityProvider(providerID, {
            evaluate = function()
                error("bounded provider failure")
            end,
        }), "failing provider registration")
        eligible, reason = Selector.IsCategoryEligible(categoryID, {
            role = "merchant",
            worldAgeHours = 10,
        })
        T.falsy(eligible, "provider failure fails closed")
        T.equal(reason, "category_eligibility_error",
            "provider failure is normalized")
    end)

    T.test("conversation_debug_window_modules", function()
        -- uses shared kernel T
        local WINDOW = T.path("ProjectHoomans", "client", "")
            .. "PNC/Conversation/Debug/PNC_ConversationDebugWindow.lua"

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationText"] =
            function() return true end
        package.preload[
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
        ] =
            function() return true end

        local function button(definition)
            return {
                internal = definition.id,
                title = definition.title,
                setTitle = function(self, title) self.title = title end,
            }
        end

        local function list()
            local value = { items = {}, selected = 0, itemheight = 44 }
            function value:clear() self.items = {} end
            function value:addItem(label, item)
                self.items[#self.items + 1] = {
                    label = label, item = item, index = #self.items + 1,
                }
            end
            function value:getItem() return self.items[self.selected] end
            function value:getWidth() return 500 end
            function value:drawText() end
            return value
        end

        local function details()
            local value = { items = {} }
            function value:clear() self.items = {} end
            function value:addItem(key, item)
                self.items[#self.items + 1] = { key = key, item = item }
            end
            return value
        end

        local colors = {
            text = { r = 1, g = 1, b = 1, a = 1 },
            textMuted = { r = 0.5, g = 0.5, b = 0.5, a = 1 },
            danger = { r = 1, g = 0, b = 0, a = 1 },
        }
        local UI = {
            Theme = { colors = colors },
            Layout = {
                Ellipsize = function(value) return value end,
                Flow = function(_, rect) return { bottom = rect.y + 30 } end,
                SetBounds = function() end,
            },
            CreateButton = function(_, definition) return button(definition) end,
            CreateSearchEntry = function()
                return { getText = function() return "" end }
            end,
            CreateList = function() return list() end,
            CreateKeyValueList = function() return details() end,
            AddKeyValue = function(target, key, value)
                target:addItem(key, value)
            end,
            DrawListSelection = function() end,
        }

        local item = {
            id = "debug:block",
            valid = true,
            block = {
                ownerModID = "ProjectHoomans",
                category = "greeting",
                textSource = { pathPattern = "conversation.json" },
                audiences = { "neutral" },
                nodes = {},
            },
            translationValid = true,
            translationFallback = false,
            eligible = true,
            errors = {},
            translationErrors = {},
        }
        local model = {
            DefaultContext = function()
                return {
                    audiences = { neutral = true, member = false,
                        special = false, hostile = false },
                    relationship = { approval = 0, respect = 0, familiarity = 0 },
                    relationshipState = "Acquaintance",
                    playerSkills = { Aiming = 1 }, npcSkills = { Aiming = 1 },
                    playerPersonality = { bravery = 0 }, npcPersonality = { bravery = 0 },
                    hour = 12, worldAgeHours = 12,
                }
            end,
            NormalizeContext = function(context) return context end,
            List = function() return { item } end,
            Inspect = function() return { eligible = true, nodes = {} } end,
            OpenSandbox = function() return { outcomeID = "debug:outcome" } end,
        }
        package.preload["PNC/Conversation/Debug/PNC_ConversationDebugModel"] =
            function()
                PNC.ConversationDebugModel = model
                return model
            end

        PsychopatzCore = {
            UI = UI,
            Conversation = {
                Text = { Resolve = function(spec) return spec.key end },
            },
        }
        UIFont = { Small = 1 }
        PNC = {
            Conversation = {
            },
            Client = { CanUseDebug = function() return true end },
        }

        local BaseWindow = {}
        BaseWindow.__index = BaseWindow
        function BaseWindow:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function BaseWindow:initialise() end
        function BaseWindow:createChildren() end
        function BaseWindow:instantiate() self:createChildren() end
        function BaseWindow:prerender() end
        function BaseWindow:new()
            return setmetatable({
                uiScale = 1,
                requestResponsiveLayout = function() end,
                getContentRect = function()
                    return { x = 0, y = 0, width = 900, height = 600 }
                end,
                setVisible = function(self, visible) self.visible = visible end,
                getIsVisible = function(self) return self.visible == true end,
                removeFromUIManager = function() end,
                addToUIManager = function() end,
                bringToTop = function() end,
            }, self)
        end
        PsychopatzWindow = BaseWindow

        T.load(WINDOW)

        T.equal(PNC.ConversationDebugUI.Internal.Model, model,
            "debug window retained model ownership")
        T.truthy(type(PNC.ConversationDebugUI.Open) == "function",
            "debug window Open API was not preserved")
        T.truthy(type(PNC.ConversationDebugUI.Toggle) == "function",
            "debug window Toggle API was not preserved")
        for _, method in ipairs({
            "initialise", "createChildren", "onResponsiveLayout", "refreshBlocks",
            "refreshDetails", "adjustGateValue", "onAction", "prerender", "close",
        }) do
            T.truthy(type(ISPNCConversationDebugWindow[method]) == "function",
                "debug window method was not installed: " .. method)
        end

        local window = ISPNCConversationDebugWindow:new(0, 0, 900, 600, {})
        window:createChildren()
        T.equal(#window.controls, 13, "debug window controls changed during split")
        T.equal(#window.blocks.items, 1, "debug window block projection changed")
        T.equal(window.blocks.items[1].item.id, "debug:block",
            "debug window selected item changed")
        T.equal(PNC.ConversationDebugUI.Text(
            "UI_PsychopatzConversation_Debugger_Title"
        ), "UI_PsychopatzConversation_Debugger_Title",
            "debugger UI resolves through the Core translation key namespace")
    end)

    T.test("conversation_diary_hydration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")

        local player = {
            getUsername = function() return "player-one" end,
        }

        PNC = {
            Core = { Now = function() return 500 end },
            Network = {
                ClientState = {
                    snapshots = {
                        ["npc-one"] = { id = "npc-one", name = "Mara" },
                    },
                },
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
        }
        getSpecificPlayer = function() return player end

        T.load(CLIENT .. "PNC/Conversation/PNC_ConversationDiary.lua")

        local Diary = PNC.Conversation.Diary
        local state = PNC.Network.ClientState

        T.truthy(Diary.Hydrate("npc-one", {
            {
                eventID = "conversation:vanilla_emote:one",
                kind = "player_emote",
                playerText = "Hello there.",
                npcText = "Good to see you.",
                interactionType = "player_emote_wavehi",
                delta = { approval = 2, respect = 0, familiarity = 1 },
            },
        }, 4), "persisted diary hydrates")
        T.equal(#Diary.Get("npc-one"), 1,
            "hydration restores the persisted interaction row")
        T.truthy(Diary.Get("npc-one")[1].playerText,
            "hydration preserves persisted selected player wording")
        T.truthy(Diary.Get("npc-one")[1].npcText,
            "hydration preserves persisted selected NPC wording")
        T.equal(state.conversationDiaryRevisions["npc-one"], 4,
            "hydration records the authoritative interaction revision")

        local previous = Diary.Get("npc-one")[1].playerText
        T.falsy(Diary.Hydrate("npc-one", {}, 3),
            "stale diary hydration is rejected")
        T.equal(Diary.Get("npc-one")[1].playerText, previous,
            "stale hydration cannot erase newer interaction history")
    end)

    T.test("conversation_director", function()
        -- Unified Conversation Director smoke test:
        -- 1) Sandbox ChatterDensity (Quiet / Cinematic / Lively) pacing
        -- 2) VoiceProfile chattiness differentiation (talkative vs withdrawn)
        -- 3) TopicSaturation escalation-only wound suppression
        -- 4) StoryRecall continuity weaving (post_chopper / post_alarm)
        -- 5) Actor-agnostic NPC suggestion picker (positive, friction, 3rd-party defuse)
        -- 6) Autonomous NPC-to-NPC relationship delta + hourly pair cap
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        _G.SandboxVars = { ProjectHoomans = { ChatterDensity = 2 } }
        local simNow = 100000
        local simWorldHours = 12.0
        _G.getGameTime = function()
            return { getWorldAgeHours = function() return simWorldHours end }
        end

        _G.PNC = _G.PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Core = {
            Now = function() return simNow end,
            ForEachPlayer = function(fn)
                fn({
                    getX = function() return 100 end,
                    getY = function() return 100 end,
                    getZ = function() return 0 end,
                    getDescriptor = function() return { getForename = function() return "Rick" end } end,
                })
            end,
        }

        require "PNC/Core/Base/PNC_Sandbox"
        require "PNC/Semantics/PNC_SemanticDialogueBeats"

        local sandbox = PNC.Sandbox
        local Dir = PNC.Semantics.ConversationDirector
        local Beats = PNC.Semantics.DialogueBeats

        T.truthy(type(Dir) == "table", "ConversationDirector module loaded")

        -- 1) Sandbox ChatterDensity profiles
        SandboxVars.ProjectHoomans.ChatterDensity = 1
        T.equal(sandbox.ChatterDensityProfile(), "quiet", "density 1 is quiet")
        local qProf = Dir.GetDensityProfile()
        T.truthy(qProf.cooldownScale > 1.2 and qProf.thresholdScale > 1.1, "quiet scales up cooldown & threshold")

        SandboxVars.ProjectHoomans.ChatterDensity = 2
        T.equal(sandbox.ChatterDensityProfile(), "cinematic", "density 2 is cinematic")
        local cProf = Dir.GetDensityProfile()
        T.equal(cProf.cooldownScale, 1.0, "cinematic cooldownScale is 1.0")

        SandboxVars.ProjectHoomans.ChatterDensity = 3
        T.equal(sandbox.ChatterDensityProfile(), "lively", "density 3 is lively")
        local lProf = Dir.GetDensityProfile()
        T.truthy(lProf.cooldownScale < 0.85 and lProf.thresholdScale < 0.9, "lively lowers cooldown & threshold")

        -- Reset to cinematic for remaining tests
        SandboxVars.ProjectHoomans.ChatterDensity = 2
        Dir.ResetRuntime()

        -- 2) VoiceProfile chattiness differentiation
        local talkative = {
            id = "npc_talk",
            name = "Maya",
            alive = true,
            presenceState = "live",
            x = 101, y = 100, z = 0,
            social = { personality = { socialStyle = "warm", sociability = 0.95 } },
        }
        local withdrawn = {
            id = "npc_quiet",
            name = "Cole",
            alive = true,
            presenceState = "live",
            x = 102, y = 100, z = 0,
            social = { personality = { socialStyle = "withdrawn", sociability = 0.10 } },
        }

        local vTalk = Dir.ResolveVoiceProfile(talkative, simNow)
        local vQuiet = Dir.ResolveVoiceProfile(withdrawn, simNow)
        T.truthy(vTalk.chattiness > vQuiet.chattiness * 1.6, "talkative NPC has substantially higher chattiness than withdrawn NPC")

        local okTalk = Dir.EvaluateCandidate({
            speaker = talkative,
            scopeKey = "voice_test_talk",
            topic = "ambient_idle",
            salience = 48,
            silenceThreshold = 46,
            deterministic = true,
            now = simNow,
        })
        local okQuiet = Dir.EvaluateCandidate({
            speaker = withdrawn,
            scopeKey = "voice_test_quiet",
            topic = "ambient_idle",
            salience = 48,
            silenceThreshold = 46,
            deterministic = true,
            now = simNow,
        })
        T.equal(okTalk, true, "talkative NPC admits moderate salience candidate")
        T.equal(okQuiet, false, "withdrawn NPC stays silent on moderate salience candidate")

        -- 3) TopicSaturation escalation-only wound suppression
        Dir.ResetRuntime()
        local okW1 = Dir.EvaluateCandidate({
            speaker = talkative,
            scopeKey = "wound:npc_talk",
            topic = "combat_wound",
            tier = 1,
            urgency = 55,
            salience = 65,
            saturationWindowMs = 35000,
            silenceThreshold = 40,
            deterministic = true,
            now = simNow,
        })
        T.equal(okW1, true, "first minor wound admitted")

        local okW2, infoW2 = Dir.EvaluateCandidate({
            speaker = talkative,
            scopeKey = "wound:npc_talk",
            topic = "combat_wound",
            tier = 1,
            urgency = 55,
            salience = 65,
            saturationWindowMs = 35000,
            silenceThreshold = 40,
            deterministic = true,
            now = simNow + 5000,
        })
        T.equal(okW2, false, "repeated minor wound within saturation window suppressed")
        T.equal(infoW2.reason, "saturated", "suppression reason is saturated")

        local okW3 = Dir.EvaluateCandidate({
            speaker = talkative,
            scopeKey = "wound:npc_talk",
            topic = "combat_wound",
            tier = 3,
            urgency = 86,
            salience = 85,
            saturationWindowMs = 35000,
            silenceThreshold = 40,
            deterministic = true,
            now = simNow + 6000,
        })
        T.equal(okW3, true, "escalated severe wound breaks saturation and is admitted")

        -- 4) StoryRecall continuity weaving in GroupBanter
        Dir.ResetRuntime()
        Beats.ResetRuntime()
        local delivered = {}
        PNC.Semantics.SpeechTransport.ResolveLine = function(speaker, poolID, act, domain, ref, addressee, tokens, opts)
            local topic = opts and opts.topic or "unknown"
            local role = opts and opts.replyRole or "open"
            return tostring(topic) .. "|" .. tostring(role), { poolID = poolID }
        end
        PNC.Semantics.SpeechTransport.Deliver = function(speaker, now, opts)
            delivered[#delivered + 1] = {
                speaker = speaker and speaker.id or nil,
                text = opts and opts.text or nil,
                topic = opts and opts.topic or nil,
                role = opts and opts.replyRole or nil,
            }
            return true
        end
        PNC.SpatialIndex = {
            QueryNPCs = function() return { talkative, withdrawn } end,
        }
        PNC.Perception = {
            GetTeamKey = function() return "team_alpha" end,
            GetActiveSkirmish = function() return nil end,
        }
        PNC.Registry = {
            Get = function(id)
                if id == talkative.id then return talkative end
                if id == withdrawn.id then return withdrawn end
                return nil
            end,
        }

        Dir.RecordStoryMoment("team_alpha", {
            kind = "chopper_ended",
            topic = "post_chopper",
            actorId = talkative.id,
            salience = 84,
            valence = -1,
            ttlMs = 360000,
        }, simNow)

        local recall = Dir.GatherStoryRecall("team_alpha", { talkative, withdrawn }, nil, simNow + 5000)
        T.truthy(#recall >= 1 and recall[1].topic == "post_chopper", "GatherStoryRecall surfaces recent post_chopper story moment")

        -- Unified CoPresenceService routes ambient bubble conversations through SocialScene
        local CoPresence = require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
        local submittedSpec = nil
        local okAmb, ambReason = CoPresence.TryTriggerAmbientBubble(simNow + 10000, {
            player = { id = "p1", x = 10, y = 10, z = 0 },
            candidates = { talkative, withdrawn },
            forceProbe = true,
            submitSocial = function(spec)
                submittedSpec = spec
                return true, "social_scene_admitted", { accepted = true, sceneID = spec.id }
            end,
        })
        T.equal(okAmb, true, "CoPresenceService.TryTriggerAmbientBubble submits unified social scene: " .. tostring(ambReason))
        T.truthy(type(submittedSpec) == "table" and submittedSpec.speakerID ~= nil and submittedSpec.recipientID ~= nil,
            "submitted social spec carries valid speakerID and recipientID")
        T.truthy(type(submittedSpec.participants) == "table" and #submittedSpec.participants >= 2 and type(submittedSpec.participants[1]) == "table",
            "submitted social spec carries structured participant tables")

        -- 5) Actor-agnostic NPC suggestion picker (positive, negative friction, 3rd-party defuse)
        local relState = {}
        PNC.Relationships = {
            Get = function(obsId, targetKey)
                return relState[tostring(obsId) .. "->" .. tostring(targetKey)]
            end,
            ApplyConversationEffect = function(obsId, targetKey, effect)
                local k = tostring(obsId) .. "->" .. tostring(targetKey)
                relState[k] = relState[k] or { approval = 0, respect = 0, familiarity = 0 }
                relState[k].approval = relState[k].approval + (tonumber(effect.approval) or 0)
                relState[k].respect = relState[k].respect + (tonumber(effect.respect) or 0)
                relState[k].familiarity = relState[k].familiarity + (tonumber(effect.familiarity) or 0)
                return true
            end,
        }

        local hostile = {
            id = "npc_grumpy",
            name = "Daryl",
            alive = true,
            social = { personality = { socialStyle = "hostile", sociability = 0.4 } },
            conditionStats = { stress = 0.85, panic = 65 },
        }
        local mediator = {
            id = "npc_med",
            name = "Glenn",
            alive = true,
            social = { personality = { socialStyle = "protective", sociability = 0.7 } },
        }
        relState["npc_talk->npc:npc_grumpy"] = { approval = 40, respect = 30 }
        relState["npc_grumpy->npc:npc_talk"] = { approval = -45, respect = -25 }

        local frontier = {
            { id = "f_agree", speechAct = "AGREE", priority = 10 },
            { id = "f_praise", speechAct = "PRAISE", priority = 10 },
            { id = "f_crit", speechAct = "CRITICIZE", priority = 10 },
            { id = "f_ant", speechAct = "ANTAGONIZE", priority = 10 },
        }

        local warmPick = Dir.SelectSuggestionForNPC(talkative, hostile, frontier, { deterministic = true, now = simNow })
        T.truthy(warmPick and (warmPick.speechAct == "AGREE" or warmPick.speechAct == "PRAISE"),
            "warm high-approval NPC picks positive suggestion")

        local hostilePick = Dir.SelectSuggestionForNPC(hostile, talkative, frontier, { deterministic = true, sceneTension = 35, now = simNow })
        T.truthy(hostilePick and (hostilePick.speechAct == "CRITICIZE" or hostilePick.speechAct == "ANTAGONIZE"),
            "hostile low-composure low-approval NPC picks negative friction suggestion")

        local medFrontier = {
            { id = "m_defuse", speechAct = "DEFUSE", priority = 10 },
            { id = "m_crit", speechAct = "CRITICIZE", priority = 10 },
            { id = "m_agree", speechAct = "AGREE", priority = 10 },
        }
        local medPick = Dir.SelectSuggestionForNPC(mediator, hostile, medFrontier, { deterministic = true, sceneTension = 35, now = simNow })
        T.equal(medPick and medPick.speechAct, "DEFUSE", "protective 3rd NPC picks DEFUSE when scene tension is elevated")

        -- 6) Autonomous NPC-to-NPC relationship evolution + hourly pair cap
        Dir.ResetRuntime()
        relState = {}
        local appliedCount = 0
        for i = 1, 6 do
            local okDelta = Dir.ApplyAutonomousRelationshipDelta(talkative, hostile, "PRAISE", simNow + i * 1000)
            if okDelta then appliedCount = appliedCount + 1 end
        end
        local finalRel = relState["npc_talk->npc:npc_grumpy"]
        T.truthy(finalRel ~= nil, "autonomous relationship delta persisted via RelationshipService.ApplyConversationEffect")
        T.truthy(finalRel.approval <= 6 and finalRel.approval > 0, "positive approval delta capped at +6 per pair per in-game hour")
        T.truthy(finalRel.respect <= 4 and finalRel.respect > 0, "positive respect delta capped at +4 per pair per in-game hour")
        T.truthy(appliedCount < 6, "hourly cap stops repeated mutations within the same in-game hour")

        -- 7) BeatsAudit & Director debug state snapshots (gated when disabled, detailed when enabled)
        local auditEvents = {}
        PNC.PerformanceScalingDiagnostics = {
            BeatsAuditEnabled = false,
            LogBeatsAudit = function(ev, fields)
                auditEvents[#auditEvents + 1] = { event = ev, fields = fields }
                return true
            end,
        }
        T.equal(Beats.LogAuditSnapshot("disabled_check", simNow), false, "LogAuditSnapshot is a no-op when BeatsAuditEnabled is false")
        T.equal(#auditEvents, 0, "no audit logs emitted when BeatsAuditEnabled is false")

        PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled = true
        Dir.RecordStoryMoment("team_alpha", { kind = "house_alarm_ended", topic = "post_alarm", salience = 75 }, simNow)
        Dir.SelectSuggestionForNPC(talkative, hostile, frontier, { deterministic = true, now = simNow })
        local auditState = Dir.GetAuditState(simNow)
        T.equal(auditState.densityName, "cinematic", "Director.GetAuditState reports densityName")
        T.truthy(auditState.storyMomentCount >= 1, "Director.GetAuditState counts active story moments")
        T.truthy(auditState.relationshipDeltaCount >= 1, "Director.GetAuditState tracks relationship deltas")

        T.equal(Beats.LogAuditSnapshot("manual_check", simNow), true, "LogAuditSnapshot succeeds when enabled")
        local sawDirectorState, sawBanterState, sawStoryMoment, sawSuggestion = false, false, false, false
        for i = 1, #auditEvents do
            local ev = auditEvents[i].event
            if ev == "director_state" then sawDirectorState = true end
            if ev == "social_ambient_state" then sawBanterState = true end
            if ev == "director_story_moment" then sawStoryMoment = true end
            if ev == "director_suggestion" then sawSuggestion = true end
        end
        T.truthy(sawDirectorState, "BeatsAudit snapshot includes director_state")
        T.truthy(sawBanterState, "BeatsAudit snapshot includes social_ambient_state")
        T.truthy(sawStoryMoment, "BeatsAudit logs director_story_moment")
        T.truthy(sawSuggestion, "BeatsAudit logs director_suggestion")

        -- 8) Modular extension registries (RegisterTopicPolicy, RegisterStoryRecallProvider, RegisterSocialActProfile, GateEmitter)
        Dir.ResetRuntime()
        T.equal(Dir.RegisterTopicPolicy("custom_quest_chatter", {
            tier = 1, urgency = 35, salience = 62, saturationWindowMs = 20000, silenceThreshold = 44,
        }), true, "RegisterTopicPolicy registers custom topic")
        local okGate1 = Dir.GateEmitter("custom_quest_chatter", talkative, { deterministic = true, now = simNow })
        local okGate2, infoGate2 = Dir.GateEmitter("custom_quest_chatter", talkative, { deterministic = true, now = simNow + 3000 })
        T.equal(okGate1, true, "GateEmitter admits first custom topic emission")
        T.equal(okGate2, false, "GateEmitter suppresses repeat within registered saturation window")
        T.equal(infoGate2 and infoGate2.reason, "saturated", "GateEmitter suppression reason is saturated")

        T.equal(Dir.RegisterStoryRecallProvider("test_quest_provider", function(gKey)
            if gKey == "team_alpha" then
                return { { kind = "quest_completed", topic = "post_fight", salience = 90 } }
            end
            return {}
        end), true, "RegisterStoryRecallProvider registers custom recall provider")
        local extRecall = Dir.GatherStoryRecall("team_alpha", { talkative }, nil, simNow)
        T.truthy(#extRecall >= 1 and extRecall[1].source == "test_quest_provider", "GatherStoryRecall invokes registered providers")
        T.equal(Dir.UnregisterStoryRecallProvider("test_quest_provider"), true, "UnregisterStoryRecallProvider cleans up provider")

        T.equal(Dir.RegisterSocialActProfile("TEASE", {
            valence = 1, styleBias = { warm = 20 }, approval = 1, respect = 0, familiarity = 2, socialType = "social.tease",
        }), true, "RegisterSocialActProfile registers custom social act")
        local teasePick = Dir.SelectSuggestionForNPC(talkative, hostile, {
            { id = "f_tease", speechAct = "TEASE", priority = 10 },
            { id = "f_crit", speechAct = "CRITICIZE", priority = 10 },
        }, { deterministic = true, now = simNow })
        T.equal(teasePick and teasePick.speechAct, "TEASE", "SelectSuggestionForNPC uses registered custom social act")

        -- 9) Organic Stance Alignment & Witness Ripple (5 RPG mechanics)
        Dir.ResetRuntime()
        relState = {}
        local player = { isPlayer = true, username = "Rick" }
        local maya = { id = "sa_maya", name = "Maya", alive = true, social = { personality = { socialStyle = "warm", sociability = 0.8 } } }
        local daryl = { id = "sa_daryl", name = "Daryl", alive = true, social = { personality = { socialStyle = "hostile", sociability = 0.4 } } }
        local braveCole = { id = "sa_cole", name = "Cole", alive = true, social = { personality = { socialStyle = "protective", sociability = 0.6 } } }

        -- Player calls pastor broadcast bullshit in front of Maya (direct, warm) & Daryl (bystander, hostile):
        -- Maya clashes (-approval), while Daryl ALIGNS (+approval, +respect) as an overhearing bystander!
        local impacts = Dir.EvaluateStanceImpact(player, maya, { daryl }, "pastor_radio", "stance_negative", {
            now = simNow,
            topicInstanceKey = "pastor:ep1",
        })
        T.equal(#impacts, 2, "EvaluateStanceImpact evaluates direct addressee + overhearing witness")
        T.truthy(relState["sa_maya->player:Rick"].approval < 0, "warm Maya dislikes player calling pastor bullshit")
        T.truthy(relState["sa_daryl->player:Rick"].approval > 0, "hostile Daryl likes player calling pastor bullshit (witness alignment)")
        T.truthy(relState["sa_daryl->player:Rick"].respect > 0, "hostile Daryl gains respect for player on aligned cynical stance")

        -- Anti-farming diminishing returns & topic dedupe (3rd repeat on same topicInstanceKey skipped)
        Dir.EvaluateStanceImpact(player, maya, nil, "pastor_radio", "stance_negative", { now = simNow + 1000, topicInstanceKey = "pastor:ep1" })
        local imp3 = Dir.EvaluateStanceImpact(player, maya, nil, "pastor_radio", "stance_negative", { now = simNow + 2000, topicInstanceKey = "pastor:ep1" })
        T.equal(imp3[1] and imp3[1].skipped, "topic_diminished", "3rd repeat on same topic instance is skipped (anti-farming)")

        -- Relationship inertia: close ally (approval=60) softens clash to -1
        Dir.ResetRuntime()
        relState = { ["sa_maya->player:Rick"] = { approval = 60, respect = 40, familiarity = 50 } }
        local allyImp = Dir.EvaluateStanceImpact(player, maya, nil, "pastor_radio", "stance_negative", { now = simNow, topicInstanceKey = "pastor:ep2" })
        T.equal(allyImp[1] and allyImp[1].approval, -1, "trusted ally softens stance clash to -1 via relationship inertia")

        -- NPC-to-NPC autonomous stance impact (Daryl pushes back on Maya -> Maya loses approval toward Daryl)
        Dir.ResetRuntime()
        relState = {}
        local npcImp = Dir.EvaluateStanceImpact(daryl, maya, { braveCole }, "open_band_refugee", "stance_negative", { now = simNow, topicInstanceKey = "ref:1" })
        T.equal(#npcImp, 2, "NPC-to-NPC stance impact evaluates both addressee and bystander")
        T.truthy(relState["sa_maya->npc:sa_daryl"].approval < 0, "Maya loses approval toward Daryl after clashing over refugees")
        T.truthy(relState["sa_cole->npc:sa_daryl"].approval < 0, "protective Cole bystander also reacts negatively to Daryl's dismissal")

        print("pnc_conversation_director_smoke: OK")
    end)

    T.test("conversation_external_opener", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            ContextHub = {
                RegisterProvider = function(provider)
                    PNC.ContextHub.provider = provider
                    return true
                end,
            },
            Conversation = {
                Open = function()
                    return { fallback = true }
                end,
            },
            Semantics = {
                SemanticDialogueRuntime = {
                    IsEnabled = function() return true end,
                },
            },
        }
        PsychopatzCore = {
            Conversation = {
                Text = {
                    Resolve = function(value) return value.key or "Talk" end,
                },
            },
        }

        local Openers = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationOpeners.lua"
        )
        local opened
        Openers.Register({
            id = "DT.trader",
            priority = 100,
            canOpen = function(entry) return entry.id == "trader-npc" end,
            open = function(entry, player)
                opened = { entry = entry, player = player }
                return true, "access_requested"
            end,
        })

        local captured
        local menu = {
            addOption = function(_, title, target, callback)
                captured = { title = title, target = target, callback = callback }
                return captured
            end,
        }
        local Provider = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Context/Providers/PNC_ContextProvider_Conversation.lua"
        )
        local entry = { id = "trader-npc" }
        local player = {}
        Provider.addOptions(menu, entry, player)
        T.truthy(captured and type(captured.callback) == "function",
            "Talk option was not created")
        local result, reason = captured.callback()
        T.truthy(result, reason)
        T.truthy(opened, "Talk did not try the registered trader opener")
        T.equal(opened.entry, entry, "external opener lost the selected NPC")
        T.equal(opened.player, player, "external opener lost the player")
    end)

    T.test("conversation_faction_emblem", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "client", "")

        local emblemDraw
        local originalRenderCount = 0
        local drawnRects = {}

        PNC = {
            FactionEmblemRenderer = {
                Draw = function(target, emblem, x, y, size, options)
                    emblemDraw = {
                        target = target,
                        emblem = emblem,
                        x = x,
                        y = y,
                        size = size,
                        alpha = options and options.alpha,
                    }
                    return true
                end,
            },
        }
        PsychopatzCore = {
            Conversation = {
                Theme = {
                    Brighten = function(color)
                        return color
                    end,
                },
            },
        }
        UIFont = {
            Small = "small",
        }
        PsychopatzConversationPortrait = {
            render = function()
                originalRenderCount = originalRenderCount + 1
            end,
        }

        package.loaded["PNC/UI/Factions/PNC_FactionEmblemRenderer"] = nil
        package.preload["PNC/UI/Factions/PNC_FactionEmblemRenderer"] =
            function()
                return PNC.FactionEmblemRenderer
            end

        package.loaded["PNC/UI/Factions/PNC_FactionPresentation"] = nil
        package.preload["PNC/UI/Factions/PNC_FactionPresentation"] =
            function()
                return PNC.FactionPresentation
            end

        T.load(
            ROOT
                .. "PNC/UI/Factions/PNC_FactionPresentation.lua"
        )
        T.load(
            ROOT
                .. "PNC/Conversation/PNC_ConversationFactionEmblem.lua"
        )

        local drawnTexts = {}
        local portrait = {
            reveal = 1,
            width = 460,
            height = 360,
            owner = {
                spec = {
                    context = {
                        identityState = "known",
                        npcName = "Darrel Driscoll",
                        factionName = "The Cold Crows",
                        factionRole = "Scavenger",
                        factionEmblem = {
                            backgroundColorID = "black",
                            layers = {},
                        },
                    },
                },
            },
            getContentOpacity = function()
                return 1
            end,
            getAccentColor = function()
                return { r = 1, g = 0.25, b = 0.18 }
            end,
            drawRect = function(_, x, y, width, height, alpha)
                table.insert(drawnRects, {
                    x = x,
                    y = y,
                    width = width,
                    height = height,
                    alpha = alpha,
                })
            end,
            drawText = function(_, text, x, y)
                table.insert(drawnTexts, {
                    text = text,
                    x = x,
                    y = y,
                })
            end,
        }
        setmetatable(
            portrait,
            {
                __index = PsychopatzConversationPortrait,
            }
        )

        portrait:render()
        T.equal(originalRenderCount, 1, "core portrait render preserved")
        T.equal(drawnRects[1].alpha, 1, "faction plate uses content alpha")
        T.equal(emblemDraw.target, portrait, "emblem target")
        T.equal(emblemDraw.size, 36, "conversation emblem size is larger (36)")
        T.equal(emblemDraw.x, 10, "emblem x position on far left")
        T.equal(#drawnTexts, 2, "two text elements drawn (name and faction)")
        T.equal(drawnTexts[1].text, "DARREL DRISCOLL", "npc name rendered")
        T.equal(drawnTexts[1].x, 56, "npc name offset to right of emblem")
        T.equal(
            drawnTexts[2].text,
            "THE COLD CROWS  /  SCAVENGER",
            "faction subtitle rendered"
        )
        T.equal(drawnTexts[2].x, 56, "faction subtitle aligned under name")

        PNC.ConversationFactionEmblem.Install()
        portrait:render()
        T.equal(
            originalRenderCount,
            2,
            "idempotent install does not wrap portrait twice"
        )

        emblemDraw = nil
        drawnTexts = {}
        drawnRects = {}
        portrait.owner.spec.context.identityState = "unknown"
        portrait:render()
        T.equal(emblemDraw, nil, "unknown name suppresses emblem rendering")

        emblemDraw = nil
        drawnTexts = {}
        drawnRects = {}
        portrait.owner.spec.context.identityState = "known"
        portrait.owner.spec.context.factionEmblem = nil
        portrait:render()
        T.equal(emblemDraw, nil, "missing emblem suppresses faction rendering")

        emblemDraw = nil
        drawnTexts = {}
        drawnRects = {}
        portrait.owner.spec.context.factionEmblem = {
            backgroundColorID = "black",
            layers = {},
        }
        portrait.getContentOpacity = function() return 0 end
        portrait:render()
        T.equal(emblemDraw, nil, "zero content suppresses faction emblem rendering")
        T.equal(#drawnRects, 0, "zero content suppresses faction plate overdraw")
    end)

    T.test("conversation_farewell", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 1000
        local spoken = {}
        local tickHandlers = {}
        local messages = {}

        getTimeInMillis = function() return now end
        getText = function(key) return key end
        getSpecificPlayer = function()
            return {
                getUsername = function() return "player-one" end,
                getDisplayName = function() return "Alex Survivor" end,
                Say = function(_, text) spoken[#spoken + 1] = text end,
            }
        end
        Events = {
            OnTick = {
                Add = function(handler) tickHandlers[#tickHandlers + 1] = handler end,
            },
        }

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Core = { Now = function() return now end },
            Conversation = {},
            Network = {
                ClientState = {
                    playerContext = { characterUUID = "player-uuid" },
                    conversationRelationships = {},
                },
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
            },
        }

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        local Farewell = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationFarewell.lua"
        )
        local InteractionRegistry = require
            "PNC/Conversation/PNC_SemanticInteractionPresentationRegistry"

        EventBus.subscribe(Message.EVENT_TYPE, function(message)
            messages[#messages + 1] = message
        end, Farewell)

        local function spec(id, entry)
            return {
                npcID = id,
                context = {
                    player = getSpecificPlayer(0),
                    npcName = "Mara Stone",
                    entry = entry,
                    conversationRelationshipID = "Acquaintance",
                    tacticalClass = "neutral",
                },
            }
        end

        local familySpec = spec("npc-family", {
            id = "npc-family",
            snapshot = { name = "Mara Stone" },
            record = { generation = { relationshipKind = "sister" } },
        })
        local familyState = { npcID = "npc-family", token = "family-token" }

        Client.Reset()
        Farewell.Reset()
        Farewell.RollChance = function() return true end
        T.equal(Farewell.ResolveSocialRole(familySpec), "family",
            "family relationship resolves before farewell text selection")
        local accepted, reason = Farewell.Schedule(
            familySpec,
            familyState,
            "close_button"
        )
        T.truthy(accepted, "ordinary close schedules a farewell exchange")
        T.equal(reason, "scheduled", "farewell schedule reason")
        T.equal(#spoken, 1, "player speaks immediately on the client")
        T.truthy(spoken[1] ~= "", "family relationship produces player flavor")
        T.equal(#Client.GetQueueSnapshot(), 0,
            "NPC line waits for the local farewell delay")

        now = now + Farewell.NPC_DELAY_MS
        Farewell.Pump(now)
        T.equal(#Client.GetQueueSnapshot(), 1,
            "NPC line is queued after the local delay")
        Client.Pump(now)
        T.equal(#messages, 1, "NPC farewell publishes one canonical local message")
        T.equal(messages[1].speakerID, "npc-family", "NPC farewell speaker identity")
        T.equal(messages[1].presentationState.nameplate, true,
            "NPC farewell targets the nameplate")
        T.equal(messages[1].presentationState.conversationUI, false,
            "NPC farewell stays out of the conversation UI")
        T.equal(messages[1].source.eventType, "conversation_farewell",
            "farewell remains an ambient client event")
        local farewellInteraction = InteractionRegistry.Peek(
            messages[1].source.eventID
        )
        T.truthy(farewellInteraction,
            "farewell carries a semantic lifecycle envelope")
        T.equal(farewellInteraction.act, "FAREWELL",
            "farewell envelope retains its canonical act")
        T.equal(farewellInteraction.source, "conversation_lifecycle",
            "farewell envelope retains its lifecycle source")

        local hostile = spec("npc-hostile", {
            id = "npc-hostile",
            hostility = { attackPlayers = true },
        })
        T.equal(Farewell.ResolveSocialRole(hostile), "hostile",
            "hostility takes precedence over friendly presentation")

        local lover = spec("npc-lover", {})
        PNC.Network.ClientState.conversationRelationships["npc-lover"] = {
            state = "Lover",
        }
        T.equal(Farewell.ResolveSocialRole(lover), "lover",
            "server relationship summary selects lover presentation locally")

        Farewell.Reset()
        Client.Reset()
        spoken = {}
        Farewell.RollChance = function() return false end
        T.falsy(Farewell.Schedule(
            familySpec,
            { npcID = "npc-family", token = "no-farewell" },
            "escape"
        ), "chance roll can suppress the exchange")
        T.equal(#spoken, 0, "suppressed chance produces no player line")
        T.equal(#Client.GetQueueSnapshot(), 0,
            "suppressed chance produces no NPC line")

        Farewell.Reset()
        Farewell.RollChance = function() return true end
        local activeState = { npcID = "npc-family", token = "reopened" }
        T.truthy(Farewell.Schedule(familySpec, activeState, "escape"),
            "reopened conversation initially schedules farewell")
        PsychopatzCore.Conversation.instance = { spec = { npcID = "npc-family" } }
        Farewell.Pump(now + Farewell.NPC_DELAY_MS)
        T.equal(#Client.GetQueueSnapshot(), 0,
            "reopening the same NPC cancels the delayed farewell")

        T.truthy(#tickHandlers > 0, "farewell installs a client tick pump")

        -- Verify distinct player vs NPC farewell wording, 7 social roles, player dedup, and new exclusions.
        Farewell.Reset()
        Client.Reset()
        Farewell.RollChance = function() return true end
        spoken = {}
        messages = {}

        local hostileSpec = spec("npc-hostile-2", {
            id = "npc-hostile-2",
            hostility = { attackPlayers = true },
        })
        local okHostile = Farewell.Schedule(hostileSpec, { npcID = "npc-hostile-2", token = "h-tok" }, "close_button")
        T.truthy(okHostile, "hostile close still schedules cold farewell")
        now = now + Farewell.NPC_DELAY_MS + 100
        Farewell.Pump(now)
        Client.Pump(now)
        T.equal(#spoken, 1, "player speaks once for hostile close")
        T.truthy(spoken[1] ~= messages[#messages].text, "player and hostile NPC use distinct farewell lines")
        T.equal(messages[#messages].source.socialRole, "hostile", "hostile role propagated")

        local warySpec = spec("npc-wary", { id = "npc-wary", snapshot = { relationshipCategory = "Rival" } })
        T.equal(Farewell.ResolveSocialRole(warySpec), "wary", "rival resolves wary role")
        local friendSpec = spec("npc-friend", { id = "npc-friend", snapshot = { relationshipCategory = "Friend" } })
        T.equal(Farewell.ResolveSocialRole(friendSpec), "friend", "friend resolves friend role")
        local colSpec = spec("npc-col", { id = "npc-col", snapshot = { relationshipCategory = "Colonist" } })
        T.equal(Farewell.ResolveSocialRole(colSpec), "colonist", "colonist resolves colonist role")

        -- Player farewell dedup cooldown prevents 4x stacked lines when closing multiple hosts on the same tick.
        now = now + Farewell.PLAYER_COOLDOWN_MS
        local beforeSpoken = #spoken
        Farewell.Schedule(warySpec, { npcID = "npc-wary", token = "w1" }, "close_button")
        Farewell.Schedule(friendSpec, { npcID = "npc-friend", token = "f1" }, "close_button")
        T.equal(#spoken, beforeSpoken + 1, "rapid second close does not stack duplicate player farewell lines")

        for _, excluded in ipairs({ "semantic_farewell", "inline_silent_close", "inline_group_silent_close" }) do
            local okEx, rEx = Farewell.Schedule(colSpec, { npcID = "npc-col", token = excluded }, excluded)
            T.falsy(okEx, "excluded close reason " .. excluded .. " does not schedule farewell")
            T.equal(rEx, "ineligible_close", excluded .. " returns ineligible_close")
        end
    end)

    T.test("conversation_lifecycle_refresh", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local beginCalls = 0
        local beginResult = true
        local beginReason

        local Safety = {
            Check = function() return nil end,
            ResolveActors = function(spec)
                return spec.player, spec.zombie, spec.record, spec.npcID
            end,
            GetMaximumDistance = function() return 12 end,
            GetDangerRadius = function() return 20 end,
            GuardsThreats = function() return true end,
            DescribeAvailability = function()
                return {
                    npcID = "npc-refresh",
                    liveBodyPresent = true,
                    liveBodyAlive = true,
                    registryBodyPresent = true,
                    presenceBodyPresent = true,
                    presenceBodyAlive = true,
                    cachedBodyPresent = true,
                    snapshotPresent = true,
                    snapshotAlive = true,
                    snapshotPosition = true,
                    snapshotConversation = true,
                    networkClient = false,
                    presenceState = "present",
                    recordAlive = true,
                    bodyLease = true,
                    presenceRevision = 1,
                }
            end,
        }

        package.preload["PNC/Conversation/PNC_ConversationSafety"] =
            function()
                PNC.Conversation.Safety = Safety
                return Safety
            end
        package.preload["PNC/Conversation/PNC_ConversationFarewell"] =
            function()
                PNC.Conversation.Farewell = {}
                return PNC.Conversation.Farewell
            end

        isClient = function() return false end
        PNC = {
            Core = { Now = function() return now end },
            Conversation = {},
            ConversationScene = {
                CMD_BEGIN = "conversationBegin",
                ID = "social.conversation",
                Begin = function()
                    beginCalls = beginCalls + 1
                    if beginResult then return true, { token = "lease" } end
                    return false, beginReason or "invalid_lease"
                end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Lifecycle = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationLifecycle.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationLifecycle_Create_Update.lua"
        )

        local state = {
            npcID = "npc-refresh",
            token = "conversation-token",
            started = true,
            lastHeartbeatAt = 0,
            nextSafetyCheckAt = 999999,
        }
        local spec = {
            npcID = "npc-refresh",
            player = {},
            zombie = {},
            record = { alive = true },
            context = {},
        }
        local view = { spec = spec }

        local refreshed, refreshReason = Lifecycle.Internal.RefreshNow(
            view, spec, state
        )
        T.truthy(refreshed, "active native conversation renews its lease on demand")
        T.equal(refreshReason, nil, "successful lease renewal has no rejection reason")
        T.equal(beginCalls, 1, "request-time renewal reaches the authoritative scene once")
        T.equal(state.lastHeartbeatAt, now,
            "successful request-time renewal advances the heartbeat timestamp")

        beginResult = false
        beginReason = "invalid_lease"
        now = now + 1000
        state.lastHeartbeatAt = 1000
        local renewed, renewedReason = Lifecycle.Internal.RefreshNow(
            view, spec, state
        )
        T.falsy(renewed,
            "failed renewal interrupts the native update instead of masking expiry")
        T.equal(renewedReason, "invalid_lease",
            "failed renewal preserves the authoritative rejection reason")
        T.equal(state.lastHeartbeatAt, 1000,
            "failed renewal does not claim a fresh heartbeat")
        local updateReason = Lifecycle.Internal.CreateUpdate(view, spec, state)
        T.equal(updateReason, "invalid_lease",
            "native lifecycle update surfaces the failed renewal")

        -- Closing is a public operation independent of start/heartbeat support.
        local closeOrder = {}
        local ended
        PNC.ConversationScene.End = function(record, zombie, token, reason, options)
            closeOrder[#closeOrder + 1] = "scene"
            ended = { record, zombie, token, reason, options }
        end
        PNC.Conversation.Farewell.Schedule = function()
            closeOrder[#closeOrder + 1] = "farewell"
        end
        PNC.Conversation.Memory = { Events = {
            GetConversationTopicMask = function(session, limit)
                T.equal(limit, 64, "close topic classification stays bounded")
                return 7
            end,
        } }
        package.preload["PNC/Conversation/Definitions/Memory/ConversationTopics/00_PNC_ConversationMemoryTopics"] = function() return true end
        PsychopatzCore = { Conversation = { History = { Clear = function()
            closeOrder[#closeOrder + 1] = "clear"
        end } } }
        local resetCount = 0
        local session = {
            namespace = "ProjectHoomans", npcID = spec.npcID,
            semanticDialogueContext = { Reset = function()
                T.equal(closeOrder[#closeOrder], "clear", "history is cleared before semantic reset")
                resetCount = resetCount + 1
            end },
            semanticDialoguePending = {}, semanticDialogueRouter = {},
            semanticActorConversationService = {}, semanticDialogueState = {},
            queue = { "pending" }, busy = true, llmPending = true,
        }
        view.session = session
        view.lastSemanticDialogueResult = {}
        view.lastSemanticActionResult = {}
        view.historyPart = {
            messages = { { source = { eventType = "conversation_safety" } }, { text = "old" } },
            setMessages = function(self, messages)
                T.equal(view.session.semanticDialogueContext, nil,
                    "semantic state is cleared before history presentation")
                T.equal(PNC.ConvoEngine.DialogueInput.ActiveView, view,
                    "active semantic view remains until presentation cleanup finishes")
                self.messages = messages
            end,
            setTyping = function(self, speaker) self.typingSpeaker = speaker end,
        }
        PNC.ConvoEngine = { DialogueInput = { ActiveView = view } }
        Lifecycle.Create().finish(view, spec, state, "closed")
        T.equal(table.concat(closeOrder, ","), "farewell,scene,clear",
            "close schedules outcome, ends authority, then clears working state")
        T.equal(ended[1], spec.record, "SP closes the canonical record")
        T.equal(ended[3], state.token, "SP preserves scene lease token")
        T.equal(ended[4], "conversation_closed", "SP preserves close reason")
        T.equal(ended[5].memoryTopicMask, 7, "SP forwards bounded topic mask")
        T.equal(resetCount, 1, "close resets semantic working context exactly once")
        T.truthy(session.closed and session.conversationMemoryClosed, "session is closed")
        T.equal(session.semanticDialogueRouter, nil, "router is released")
        T.equal(session.semanticActorConversationService, nil, "actor context is released")
        T.equal(#session.queue, 0, "queued work is cleared")
        T.falsy(session.busy or session.llmPending, "pending flags clear")
        T.equal(PNC.ConvoEngine.DialogueInput.ActiveView, nil, "active view is released")
        T.equal(view.lastSemanticActionResult, nil, "action presentation is released")
        T.equal(#view.historyPart.messages, 0, "ordinary close clears visible history")

        local sent
        isClient = function() return true end
        sendClientCommand = function(module, command, payload) sent = { module, command, payload } end
        PNC.ConversationScene.CMD_END = "conversationEnd"
        PNC.SemanticSpeechPresentation = { EnqueueConversationSafety = function() return true end }
        PNC.ConvoEngine.DialogueInput.ActiveView = view
        view.historyPart.messages = {
            { source = { eventType = "conversation_safety" } }, { text = "old" },
        }
        ended = nil
        Lifecycle.Finish(view, spec, state, "danger")
        T.equal(ended, nil, "MP client never closes authoritative state locally")
        T.equal(sent[2], "conversationEnd", "MP requests scene close")
        T.equal(sent[3].token, state.token, "MP preserves authority token")
        T.equal(sent[3].memoryTopicMask, 7, "MP forwards same bounded memory facts")
        T.falsy(sent[3].enforceDistance, "active scene close keeps opening-only distance rule")
        T.equal(#view.historyPart.messages, 1, "danger close preserves only safety feedback")
        T.equal(view.historyPart.messages[1].source.eventType, "conversation_safety",
            "retained line is safety presentation")
    end)

    T.test("conversation_live_animation", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        local FILE = T.path(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationLiveAnimation.lua"
        )

        local subscribed
        local sent = {}
        local requested = {}
        local definition = {
            id = "greeting.wavehi",
        }
        local messageModule = {
            EVENT_TYPE = "Conversation.Message",
        }
        local eventBus = {
            clearOwner = function() end,
            subscribe = function(_, callback, owner)
                subscribed = { callback = callback, owner = owner }
            end,
        }

        local originalRequire = require
        require = function(name)
            if name == "PsychopatzCore/Conversation/PsychopatzConversationMessage" then
                return messageModule
            end
            if name == "PsychopatzCore/Events/PC_EventBus" then
                return eventBus
            end
            return originalRequire(name)
        end

        local body = {}
        local record = { id = "npc-1", presenceState = "live" }

        PsychopatzCore = {
            Conversation = {},
            Events = eventBus,
        }
        PsychopatzCore.Conversation.Message = messageModule

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_NPC_PRESENTATION_ANIMATION = "NPCPresentationAnimation",
            },
            Core = {
                Now = function() return 1000 end,
                IsClientOnly = function() return false end,
            },
            PresentationAnimations = {
                Get = function(animationID)
                    if animationID == "greeting.wavehi" then return definition end
                    return nil
                end,
                Request = function(targetRecord, targetBody, animationID, options)
                    requested[#requested + 1] = {
                        record = targetRecord,
                        body = targetBody,
                        animationID = animationID,
                        options = options,
                    }
                    return true, "started"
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
        }

        local Bridge = T.load(FILE)
        require = originalRequire
        T.truthy(subscribed, "conversation bridge did not subscribe to messages")

        local accepted, reason = Bridge.HandleMessage({
            speakerKind = "npc",
            speakerID = "npc-1",
            messageID = "message-1",
            portraitAnimation = "greeting.wavehi",
        })
        T.truthy(accepted, "NPC conversation message did not reach live presentation")
        T.equal(reason, "started", "live presentation returned the wrong result")
        T.equal(#requested, 1, "NPC conversation message was not presented once")
        T.equal(requested[1].options.eventID, "message-1",
            "conversation message identity was not forwarded")

        local duplicate, duplicateReason = Bridge.HandleMessage({
            speakerKind = "npc",
            speakerID = "npc-1",
            messageID = "message-1",
            portraitAnimation = "greeting.wavehi",
        })
        T.falsy(duplicate, "conversation message was delivered twice")
        T.equal(duplicateReason, "duplicate_event",
            "conversation duplicate did not report its reason")
        T.equal(#requested, 1, "duplicate conversation message reached live presentation")

        local ignored, ignoredReason = Bridge.HandleMessage({
            speakerKind = "player",
            speakerID = "npc-1",
            messageID = "player-message",
            portraitAnimation = "greeting.wavehi",
        })
        T.falsy(ignored, "player conversation message was treated as an NPC reaction")
        T.equal(ignoredReason, "not_npc_message",
            "non-NPC conversation message reported the wrong reason")

        PNC.Core.IsClientOnly = function() return true end
        PsychopatzCore.Conversation.instance = {
            spec = {
                npcID = "npc-1",
                context = {
                    conversationLifecycleState = { token = "lease-1" },
                },
            },
        }
        sendClientCommand = function(module, command, payload)
            sent[#sent + 1] = {
                module = module,
                command = command,
                payload = payload,
            }
        end

        local queued, queuedReason = Bridge.HandleMessage({
            speakerKind = "npc",
            speakerID = "npc-1",
            messageID = "message-2",
            presentationState = { liveAnimation = "greeting.wavehi" },
        })
        T.truthy(queued, "client-only conversation message was not queued")
        T.equal(queuedReason, "network_queued",
            "client-only conversation message returned the wrong result")
        T.equal(#sent, 1, "client-only conversation message was not sent")
        T.equal(sent[1].payload.token, "lease-1",
            "conversation lease token was not forwarded")

        PsychopatzCore.Conversation.instance = nil
        local headlessQueued, headlessReason = Bridge.HandleMessage({
            speakerKind = "npc",
            speakerID = "npc-1",
            messageID = "message-3",
            source = { conversationToken = "headless-lease" },
            portraitAnimation = "greeting.wavehi",
        })
        T.truthy(headlessQueued, "headless LLM animation was not queued")
        T.equal(headlessReason, "network_queued",
            "headless LLM animation returned the wrong result")
        T.equal(#sent, 2, "headless LLM animation was not sent")
        T.equal(sent[2].payload.token, "headless-lease",
            "headless LLM conversation token was not forwarded")
    end)
end)

return T.finish("conversation_director.conversation_director_alpha")
