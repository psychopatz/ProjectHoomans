-- Consolidated ProjectHoomans domain test suite: tasking_work/tasking_work_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("tasking_work.tasking_work_bravo", function()
    T.test("choreography_play_gate", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        local status = "blocked"
        local preflight = {
            ready = false,
            reason = "npc_in_vehicle:actor_1",
            actors = {
                actor_1 = {
                    actorID = "actor_1",
                    bindingID = "npc-felix",
                    ready = false,
                    reasonDetail = "npc_in_vehicle:actor_1",
                },
            },
        }
        local startCalls = 0

        local Client = {
            GetStatus = function() return status, nil end,
            GetPreflight = function() return preflight end,
            Preflight = function() return true, "preflight_cached" end,
            Start = function()
                startCalls = startCalls + 1
                return true, "sent"
            end,
            Replay = function()
                startCalls = startCalls + 1
                return true, "sent"
            end,
        }

        local Model = {
            State = {},
            Internal = {
                State = {},
                Client = Client,
                LIVE_PLAYER_ID = "__local_player__",
            },
            SaveDraft = function() return true end,
            GetValidation = function() return true, nil, { id = "scene" } end,
            GetBlueprintID = function() return "scene" end,
            GetChangeSerial = function() return 1 end,
            GetRuntimeActorBindings = function()
                return { actor_1 = "npc-felix" }
            end,
            GetSnapshot = function() return nil end,
            GetActorRows = function()
                return {
                    {
                        id = "actor_1",
                        label = "Actor 1",
                        liveName = "Felix patz",
                    },
                }
            end,
        }

        PNC = {
            Choreography = { Client = Client },
            ChoreographyDebugModel = Model,
            ChoreographyDebugWindow = {
                Internal = {
                    Model = Model,
                    Client = Client,
                    tr = function(_, fallback) return fallback end,
                },
            },
        }
        ISPNCChoreographyDebugWindow = {}

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel_Runtime.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugWindow_Actions.lua"
        )

        local Class = ISPNCChoreographyDebugWindow
        local function newWindow()
            local instance = setmetatable({
                loopEnabled = false,
                refreshViews = function() end,
            }, { __index = Class })
            return instance
        end

        local blocked = newWindow()
        blocked:onControl({ internal = "play" })
        T.equal(startCalls, 0,
            "blocked preflight still issued a start request")
        T.contains(blocked.editorStatus, "preflight_blocked:Felix patz",
            "blocked preflight did not identify the live actor")
        T.contains(blocked.editorStatus, "npc_in_vehicle:actor_1",
            "blocked preflight did not preserve the server reason")

        status = "preflight"
        local pending = newWindow()
        pending:onControl({ internal = "play" })
        T.equal(startCalls, 0,
            "pending preflight issued a start request")
        T.equal(pending.editorStatus, "preflight_pending",
            "pending preflight did not remain visibly pending")

        status = "blocked"
        pending:syncPreflightStatus()
        T.contains(pending.editorStatus, "preflight_blocked:Felix patz",
            "preflight reply did not update the pending editor status")

        status = "ready"
        preflight = { ready = true, actors = {} }
        local ready = newWindow()
        ready:onControl({ internal = "play" })
        T.equal(startCalls, 1,
            "ready preflight did not issue the start request")
    end)

    T.test("choreography_player_carry_blueprints", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local Blueprints = T.load("ProjectHoomans", "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua")
        local AnimDriver = T.load("ProjectHoomans", "shared",
            "PNC/Core/Visuals/PNC_AnimationDriver.lua")

        local expectedStyles = {
            { id = "carry.princess", style = "carry_princess", grounded = false },
            { id = "carry.piggyback", style = "carry_piggyback", grounded = false },
            { id = "carry.shoulder", style = "carry_shoulder", grounded = false },
            { id = "carry.handhold", style = "carry_handhold", grounded = true },
            { id = "carry.drag", style = "carry_drag", grounded = false },
            { id = "carry.assist", style = "carry_assist", grounded = true },
        }

        for _, spec in ipairs(expectedStyles) do
            local bp = Blueprints.Get(spec.id)
            T.truthy(bp, spec.id .. " blueprint is registered")
            local valid, reason = Blueprints.ValidateRuntime(bp)
            T.equal(valid, true, spec.id .. " passes ValidateRuntime: " .. tostring(reason))
            T.equal(#bp.beats, 3, spec.id .. " has 3 beats (lift, carry, lower)")
            T.equal(bp.beats[1].id, "lift", spec.id .. " beat 1 is lift")
            T.equal(bp.beats[2].id, "carry", spec.id .. " beat 2 is carry")
            T.equal(bp.beats[2].mode, "locomotive", spec.id .. " carry beat is locomotive")
            T.equal(bp.beats[3].id, "lower", spec.id .. " beat 3 is lower")
            T.equal(bp.anchorFrame.allowOverlap, true, spec.id .. " allows actor overlap")
            T.equal(bp.actors.actor_2.coupling.disableCollision, true,
                spec.id .. " disables collision on tethered partner")
            T.equal(bp.actors.actor_2.coupling.groundedCheck, spec.grounded,
                spec.id .. " preserves groundedCheck=" .. tostring(spec.grounded))
            local track = Blueprints.GetTrack(bp.beats[2], "actor_1", "local_player")
            T.equal(track.style, spec.style, spec.id .. " uses native PNC_AnimStyle")
            T.equal(bp.actors.actor_2.stationary, true, spec.id .. " holds target NPC stationary")
            T.equal(bp.anchorFrame.originActor, "actor_2", spec.id .. " anchors on target actor_2")

            local npcID = string.gsub(spec.id, "^carry%.", "carry_npc.")
            local npcBp = Blueprints.Get(npcID)
            T.truthy(npcBp, npcID .. " NPC-to-NPC blueprint is registered")
            local npcValid, npcReason = Blueprints.ValidateRuntime(npcBp)
            T.equal(npcValid, true, npcID .. " passes ValidateRuntime: " .. tostring(npcReason))
            T.equal(npcBp.actors.actor_1.kind, "nearby_live_npc", npcID .. " carrier is nearby_live_npc")
            T.equal(npcBp.actors.actor_2.kind, "nearby_live_npc", npcID .. " partner is nearby_live_npc")
            T.equal(npcBp.actors.actor_2.stationary, true, npcID .. " holds target NPC stationary")
            T.equal(npcBp.anchorFrame.originActor, "actor_2", npcID .. " anchors on target actor_2")
        end

        -- Verify AnimationDriver drives canonical PNC_Anim* variables cleanly.
        local vars = {}
        local body = {
            setVariable = function(_, name, val) vars[name] = val end,
            clearVariable = function(_, name) vars[name] = nil end,
            getVariableString = function(_, name) return tostring(vars[name] or "") end,
        }

        local handhold = Blueprints.Get("carry.handhold")
        local carrierTrack = Blueprints.GetTrack(handhold.beats[2], "actor_1", "local_player")
        local okApply = AnimDriver.ApplyAnimVars(body, carrierTrack, { phase = "carry", moving = false, progress = 0 })
        T.equal(okApply, true, "AnimationDriver applies handhold carrier track")
        T.equal(vars.PNC_AnimActive, true, "PNC_AnimActive set to true")
        T.equal(vars.PNC_AnimRole, "Carrier", "PNC_AnimRole set to Carrier")
        T.equal(vars.PNC_AnimStyle, "carry_handhold", "PNC_AnimStyle set to carry_handhold")
        T.equal(vars.PNC_AnimPhase, "carry", "PNC_AnimPhase set to carry")

        AnimDriver.UpdateAnimVars(body, 0.5, true)
        T.equal(vars.PNC_AnimProgress, 0.5, "PNC_AnimProgress updated")
        T.equal(vars.PNC_AnimMoving, true, "PNC_AnimMoving updated")

        AnimDriver.ClearAnimVars(body, carrierTrack)
        T.equal(vars.PNC_AnimActive, nil, "PNC_AnimActive cleared on stop")
        T.equal(vars.PNC_AnimRole, nil, "PNC_AnimRole cleared on stop")
        T.equal(vars.PNC_AnimStyle, nil, "PNC_AnimStyle cleared on stop")
        T.equal(vars.PNC_AnimPhase, nil, "PNC_AnimPhase cleared on stop")
        T.equal(vars.PNC_AnimProgress, nil, "PNC_AnimProgress cleared on stop")

        -- Verify PlayerAnimationAdapter natively handles anim_vars (no PsychopatzCore playerAction required).
        local clockNow = 1000
        PNC.Core = PNC.Core or {}
        PNC.Core.Now = function() return clockNow end
        local playerMoving = false
        local playerBody = {
            vars = {},
            setVariable = function(self, name, val) self.vars[name] = val end,
            clearVariable = function(self, name) self.vars[name] = nil end,
            isDead = function() return false end,
            isPlayerMoving = function() return playerMoving end,
        }
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Animation = PsychopatzCore.Animation or {}
        PsychopatzCore.Animation.Player = {
            ResolveLocalPlayer = function() return playerBody end,
            Play = function() return false, "selected_entry_has_no_player_action" end,
            Stop = function() return true end,
            Runtime = function() return {} end,
        }

        local PlayerAnim = T.load("ProjectHoomans", "client",
            "PNC/Choreography/PNC_Choreography_PlayerAnimationAdapter.lua")
        local shoulder = Blueprints.Get("carry.shoulder")
        local liftTrack = Blueprints.GetTrack(shoulder.beats[1], "actor_1", "local_player")
        local okStart, startReason = PlayerAnim.Start("sess_1", shoulder.beats[1], liftTrack)
        T.equal(okStart, true, "PlayerAnimation.Start accepts anim_vars lift beat: " .. tostring(startReason))
        T.equal(playerBody.vars.PNC_AnimActive, true, "Player PNC_AnimActive set")
        T.equal(playerBody.vars.PNC_AnimStyle, "carry_shoulder", "Player PNC_AnimStyle set")
        T.equal(playerBody.vars.PNC_AnimPhase, "lift", "Player PNC_AnimPhase set")

        clockNow = 1500
        local okObs1, st1 = PlayerAnim.Observe("sess_1")
        T.equal(okObs1, true)
        T.equal(st1, "playing", "Timed lift beat stays playing before durationMs")

        clockNow = 3000
        local okObs2, st2 = PlayerAnim.Observe("sess_1")
        T.equal(okObs2, true)
        T.equal(st2, "finished", "Timed lift beat finishes after durationMs")
        PlayerAnim.Clear("sess_1")
        T.equal(playerBody.vars.PNC_AnimActive, nil, "Player PNC_AnimActive cleared on Clear")

        local carryTrack = Blueprints.GetTrack(shoulder.beats[2], "actor_1", "local_player")
        local okCarry = PlayerAnim.Start("sess_2", shoulder.beats[2], carryTrack)
        T.equal(okCarry, true, "PlayerAnimation.Start accepts locomotive carry beat")
        playerMoving = true
        clockNow = 20000
        local okObs3, st3 = PlayerAnim.Observe("sess_2")
        T.equal(okObs3, true)
        T.equal(st3, "playing", "Locomotive carry beat stays playing indefinitely past durationMs")
        T.equal(playerBody.vars.PNC_AnimMoving, true, "Player PNC_AnimMoving reflects isPlayerMoving()")
        local okStop = PlayerAnim.Stop("sess_2")
        T.equal(okStop, true, "PlayerAnimation.Stop succeeds for anim_vars")
        T.equal(playerBody.vars.PNC_AnimActive, nil, "Player PNC_AnimActive cleared on Stop")

        print("PASS pnc_choreography_player_carry_blueprints_smoke")
    end)

    T.test("choreography_refresh_cache", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        PNC = {
            Core = {
                Now = function() return 1000 end,
            },
            Choreography = {
                Client = {
                    GetNearbyNPCs = function() return {} end,
                    GetSnapshot = function() return nil end,
                    GetTrace = function() return {} end,
                    GetStatus = function() return "idle", nil end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Choreography/PNC_ChoreographyDebugModel.lua"
        )

        local Model = PNC.ChoreographyDebugModel
        local liveRows = {
            {
                id = "npc-cache-one",
                name = "NPC Cache One",
                distSq = 1,
                zombie = {},
                record = {},
            },
        }
        local discoveryCalls = 0
        PNC.Choreography.Client.GetNearbyNPCs = function()
            discoveryCalls = discoveryCalls + 1
            return liveRows
        end

        Model.BeginRefresh()
        local firstLiveRows = Model.GetLiveActorRows(12)
        local secondLiveRows = Model.GetLiveActorRows(12)
        T.equal(firstLiveRows, secondLiveRows,
            "refresh did not reuse the live actor rows")
        T.equal(discoveryCalls, 1,
            "identical live-row reads repeated external discovery")

        local firstActorRows = Model.GetActorRows(nil)
        local secondActorRows = Model.GetActorRows(nil)
        T.equal(firstActorRows, secondActorRows,
            "refresh did not reuse actor rows")
        T.equal(discoveryCalls, 1,
            "actor-row reads bypassed the live-row refresh cache")

        local targetRows = Model.GetAnimationTargetRows("npc")
        T.truthy(targetRows, "target rows could not be built from the refresh cache")
        T.equal(discoveryCalls, 1,
            "animation target generation repeated external discovery")

        Model.SelectActor("actor_2")
        Model.GetLiveActorRows(12)
        T.equal(discoveryCalls, 2,
            "editor state change did not invalidate refresh-local rows")
        Model.EndRefresh()

        liveRows = {
            {
                id = "npc-cache-two",
                name = "NPC Cache Two",
                distSq = 1,
                zombie = {},
                record = {},
            },
        }
        local nextRows = Model.GetLiveActorRows(12)
        T.equal(discoveryCalls, 3,
            "refresh cache survived outside its explicit scope")
        T.equal(nextRows[1].id, "npc-cache-two",
            "post-refresh discovery returned stale live data")
    end)

    T.test("choreography_rendezvous_and_stale_reclaim", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local Anchors = T.load("ProjectHoomans", "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua")

        local kissBlueprint = {
            id = "social.kiss_player_npc",
            actors = {
                actor_1 = { anchor = "a1" },
                actor_2 = { anchor = "a2" },
            },
            anchorFrame = {
                tolerance = 0.75,
                interactionDistance = 0.55,
                anchors = {
                    a1 = { right = 0, forward = 0, z = 0, faceTarget = "actor_2" },
                    a2 = { right = 0, forward = 1, z = 0, faceTarget = "actor_1" },
                },
            },
        }

        local function makeCell(blockedSet)
            local grid = {}
            for x = 0, 20 do
                for y = 0, 20 do
                    local key = tostring(x) .. ":" .. tostring(y)
                    local blocked = blockedSet[key] == true
                    grid[key] = {
                        getX = function() return x end,
                        getY = function() return y end,
                        getZ = function() return 0 end,
                        isInARoom = function() return true end,
                        isFree = function() return not blocked end,
                        isSolid = function() return blocked end,
                        isSolidTrans = function() return false end,
                        isBlockedTo = function() return false end,
                    }
                end
            end
            return {
                getGridSquare = function(_, x, y)
                    return grid[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))]
                end,
            }
        end

        local playerFacingSouth = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
            getForwardDirectionX = function() return 0 end,
            getForwardDirectionY = function() return 1 end,
        }

        -- 1. Forward tile (10, 11) is a counter/wall -> auto-rotates to an open side.
        local cellWallAhead = makeCell({ ["10:11"] = true })
        local rotatedPlan, rotErr = Anchors.BuildPlan(
            kissBlueprint, playerFacingSouth, { cell = cellWallAhead })
        T.equal(rotErr, nil, "rotated anchor plan succeeds")
        T.truthy(rotatedPlan, "rotated plan returned")
        T.equal(rotatedPlan.rendezvousAdjusted, "rotated",
            "blocked forward tile triggers cardinal rotation")
        T.falsy(rotatedPlan.actors.actor_2.x == 10 and rotatedPlan.actors.actor_2.y == 11,
            "actor_2 is NOT placed on the blocked forward tile (10, 11)")

        -- 2. All 4 adjacent tiles blocked (tight corner) -> shifts to nearest open pair.
        local cellCorner = makeCell({
            ["10:11"] = true, ["10:9"] = true, ["9:10"] = true, ["11:10"] = true,
        })
        local shiftedPlan, shiftErr = Anchors.BuildPlan(
            kissBlueprint, playerFacingSouth, { cell = cellCorner })
        T.equal(shiftErr, nil, "shifted rendezvous plan succeeds")
        T.truthy(shiftedPlan, "shifted plan returned")
        T.equal(shiftedPlan.rendezvousAdjusted, "shifted",
            "tight corner shifts both actors to nearest open local rendezvous")
        local a1 = shiftedPlan.actors.actor_1
        local a2 = shiftedPlan.actors.actor_2
        T.truthy(cellCorner:getGridSquare(a1.x, a1.y, 0):isFree(true),
            "shifted actor_1 target is walkable")
        T.truthy(cellCorner:getGridSquare(a2.x, a2.y, 0):isFree(true),
            "shifted actor_2 target is walkable")

        -- 3. Stale Choreography override is auto-reclaimed instead of wedging the NPC.
        local releaseCalls = 0
        PNC = {
            Choreography = {
                Authority = {
                    Sessions = { ["active-session"] = { id = "active-session" } },
                },
                Override = {
                    Internal = {
                        OverrideKey = "choreographyOverride",
                        RuntimeOf = function(r) return r.runtime end,
                        ActionStateOf = function() return "idle" end,
                        UnsafeActionStates = {},
                        ContextOf = function() return nil end,
                        PathIsActive = function() return false end,
                    },
                    Release = function() releaseCalls = releaseCalls + 1 end,
                },
            },
        }
        local Override = T.load("ProjectHoomans", "server",
            "PNC/Choreography/PNC_Choreography_Override_Readiness.lua")

        local npcBody = { isDead = function() return false end }
        local npcRec = {
            id = "wilmer",
            alive = true,
            runtime = {
                choreographyOverride = { sessionId = "dead-session-99" },
                choreographyLease = { sessionId = "dead-session-99" },
            },
        }
        local ready, readyReason = Override.GetReadiness(npcRec, npcBody, {
            sessionId = "new-session-100",
        })
        T.equal(ready, true, "stale override from ended session is auto-reclaimed")
        T.equal(releaseCalls, 1, "Override.Release invoked to clean stale override")
        T.equal(npcRec.runtime.choreographyOverride, nil, "stale override cleared")
        T.equal(npcRec.runtime.choreographyLease, nil, "stale lease cleared")

        -- Active session is still properly protected.
        npcRec.runtime.choreographyOverride = { sessionId = "active-session" }
        local busyReady, busyReason = Override.GetReadiness(npcRec, npcBody, {
            sessionId = "other-session",
        })
        T.equal(busyReady, false, "genuinely active session still blocks takeover")
        T.equal(busyReason, "npc_owned_by_other_puppet_override",
            "active session reports expected ownership error")
    end)

    T.test("choreography_scene_suspend", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local stopCalls = 0
        local finishCalls = 0
        local syncEvent

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            ActorControl = {
                CanWrite = function() return true end,
            },
            AnimationScenes = {
                Internal = {
                    ClearLocalSceneKey = function() end,
                    MarkSceneSync = function(_, eventName)
                        syncEvent = eventName
                    end,
                },
                Get = function(sceneId)
                    if sceneId == "ambient.suspend_test" then
                        return {
                            id = sceneId,
                            onStop = function()
                                stopCalls = stopCalls + 1
                            end,
                        }
                    end
                    return nil
                end,
            },
            Animation = {
                FinishBump = function()
                    finishCalls = finishCalls + 1
                end,
            },
        }

        T.load(
            T.path(
                "ProjectHoomans",
                "shared",
                "PNC/Core/Visuals/PNC_AnimationScenes/PNC_AnimationScenes_Lifecycle.lua"
            )
        )

        local record = {
            id = "suspend-test",
            presenceState = "live",
            runtime = {
                facilityActivity = {
                    capability = "living",
                    phase = "presenting",
                },
                animationScene = {
                    id = "ambient.suspend_test",
                    revision = 3,
                    playbackRevision = 2,
                    stepId = "sit",
                    stepPosition = 1,
                },
            },
        }

        local body = {
            getModData = function()
                return {}
            end,
        }

        local suspended, reason = PNC.AnimationScenes.Suspend(
            record,
            body,
            "choreography_override"
        )
        T.truthy(suspended == true, reason or "scene suspension failed")
        T.truthy(record.runtime.animationScene == nil,
            "scene pointer survived Puppet suspension")
        T.truthy(record.runtime.facilityActivity ~= nil,
            "provider runtime was destroyed during Puppet suspension")
        T.truthy(record.runtime.lastAnimationScene.preservedOwner == true,
            "suspension was not marked as provider-preserving")
        T.equal(stopCalls, 0,
            "provider cleanup callback ran during a temporary suspension")
        T.equal(finishCalls, 1,
            "suspension did not release the old visual bump lease")
        T.equal(syncEvent, "animation_scene_stop",
            "suspension did not publish the normal scene sync boundary")
    end)

    T.test("choreography", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local clock = 1000
        local sent = {}
        local player
        local npc
        local record

        PNC = {
            Core = {
                Now = function() return clock end,
            },
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CHOREOGRAPHY_REQUEST = "ChoreographyRequest",
                CMD_CHOREOGRAPHY_STATE = "ChoreographyState",
                CMD_CHOREOGRAPHY_TRACE = "ChoreographyTrace",
            },
            Registry = {},
            ServerCommandRouter = {
                CanUseDebug = function() return true end,
                Register = function() return true end,
            },
            BehaviorMoveIntent = {
                RequestMove = function(targetRecord, x, y, z, mode, stopDistance, reason)
                    targetRecord.runtime = targetRecord.runtime or {}
                    targetRecord.runtime.moveIntent = {
                        kind = "move",
                        x = x,
                        y = y,
                        z = z,
                        reason = reason,
                    }
                    return true
                end,
                Hold = function(targetRecord, reason)
                    targetRecord.runtime.moveIntent = {
                        kind = "hold",
                        reason = reason,
                    }
                    return true
                end,
            },
            Animation = {
                PlayBump = function(targetBody, _, bumpType)
                    local modData = targetBody:getModData()
                    modData.PNC_BumpRequestedType = bumpType
                    modData.PNC_BumpActionLease = true
                    targetBody.bumpFinished = true
                    return true, "started"
                end,
                ResolveBumpType = function(value) return value end,
                IsBumpActionActive = function() return false end,
                MaintainBump = function() return true, "maintained" end,
                FinishBump = function() return true end,
            },
        }

        Events = {
            OnTick = { Add = function(callback) Events.tick = callback end },
        }

        function sendServerCommand(target, module, command, payload)
            sent[#sent + 1] = {
                target = target,
                module = module,
                command = command,
                payload = payload,
            }
        end

        function triggerEvent(eventName, module, command, payload)
            if eventName == "OnServerCommand" then
                sent[#sent + 1] = {
                    target = player,
                    module = module,
                    command = command,
                    payload = payload,
                }
            end
        end

        local function actor(x, y, forwardX, forwardY)
            local value = {
                x = x,
                y = y,
                z = 0,
                forwardX = forwardX,
                forwardY = forwardY,
                modData = {},
                bumpFinished = false,
            }
            function value:getX() return self.x end
            function value:getY() return self.y end
            function value:getZ() return self.z end
            function value:getForwardDirectionX() return self.forwardX end
            function value:getForwardDirectionY() return self.forwardY end
            function value:getModData() return self.modData end
            function value:getVariableBoolean(name)
                return name == "BumpAnimFinished" and self.bumpFinished == true
            end
            function value:isDead() return false end
            function value:getVehicle() return nil end
            function value:isSeatedInVehicle() return false end
            function value:faceLocation(targetX, targetY)
                local dx = targetX - self.x
                local dy = targetY - self.y
                if math.abs(dx) >= math.abs(dy) then
                    self.forwardX = dx >= 0 and 1 or -1
                    self.forwardY = 0
                else
                    self.forwardX = 0
                    self.forwardY = dy >= 0 and 1 or -1
                end
            end
            return value
        end

        player = actor(100.5, 200.5, 0, 1)
        function player:getUsername() return "PuppetTester" end
        function player:getOnlineID() return 42 end

        npc = actor(100.5, 200.5, 0, -1)
        function npc:getActionStateName() return self.actionState or "" end
        record = { id = "npc1", runtime = {} }
        PNC.Registry.Get = function(id)
            return tostring(id) == "npc1" and record or nil
        end
        PNC.Registry.GetLiveZombie = function(id)
            return tostring(id) == "npc1" and npc or nil
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Anchors.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography_Trace.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Choreography/PNC_Choreography.lua"
        )

        local Opera = PNC.Choreography
        local playerNPCKiss = Opera.GetBlueprint("social.kiss_player_npc")
        T.truthy(playerNPCKiss, "dedicated player/NPC kiss blueprint missing")
        T.equal(playerNPCKiss.actors.actor_1.kind, "local_player",
            "player/NPC scene did not fix actor 1 to the player route")
        T.equal(playerNPCKiss.actors.actor_2.kind, "nearby_live_npc",
            "player/NPC scene did not fix actor 2 to the NPC route")
        T.equal(playerNPCKiss.beats[1].tracks.actor_1.route, "anim_vars",
            "social player beat did not use the native anim_vars route")
        T.equal(playerNPCKiss.beats[1].tracks.actor_1.style, "social_kiss",
            "social player beat did not use the social_kiss style")
        T.equal(playerNPCKiss.beats[1].tracks.actor_2.route, "anim_vars",
            "social NPC beat did not use the native anim_vars route")
        T.equal(playerNPCKiss.beats[1].tracks.actor_2.style, "social_kiss",
            "social NPC beat did not use the social_kiss style")
        T.truthy(Opera.Blueprints.ValidateRuntime(playerNPCKiss),
            "dedicated player/NPC kiss blueprint failed runtime policy")
        local npcNPCKiss = Opera.GetBlueprint("social.kiss_npc_npc")
        T.truthy(npcNPCKiss, "dedicated NPC/NPC kiss blueprint missing")
        T.equal(npcNPCKiss.actors.actor_1.kind, "nearby_live_npc",
            "NPC/NPC scene did not fix actor 1 to NPC")
        T.equal(npcNPCKiss.actors.actor_2.kind, "nearby_live_npc",
            "NPC/NPC scene did not fix actor 2 to NPC")
        T.truthy(Opera.Blueprints.ValidateRuntime(npcNPCKiss),
            "dedicated NPC/NPC kiss blueprint failed runtime policy")
        local closePlan = Opera.Anchors.BuildPlan(npcNPCKiss, player)
        T.truthy(closePlan, "dedicated kiss anchor plan failed")
        local firstClose = closePlan.actors.actor_1
        local secondClose = closePlan.actors.actor_2
        local closeDX = secondClose.worldX - firstClose.worldX
        local closeDY = secondClose.worldY - firstClose.worldY
        T.truthy(
            math.sqrt(closeDX * closeDX + closeDY * closeDY) <= 0.5501,
            "dedicated kiss actors were not pulled into close interaction distance"
        )
        T.equal(closePlan.movementStopDistance, 0.20,
            "dedicated kiss plan did not use its tight movement stop distance")
        T.equal(closePlan.arrivalTolerance, 0.20,
            "dedicated kiss plan did not use its tight arrival tolerance")
        Opera.Blueprints.Register("social.kiss_test", {
            id = "social.kiss_test",
            version = 2,
            hiddenFromPicker = true,
            actors = {
                actor_1 = { allowedKinds = { "local_player", "nearby_live_npc" }, required = true, anchor = "left", label = "Actor 1" },
                actor_2 = { allowedKinds = { "local_player", "nearby_live_npc" }, required = true, anchor = "right", label = "Actor 2" },
            },
            anchorFrame = {
                origin = "server_player_relative",
                orientation = "player_facing",
                tolerance = 0.75,
                anchors = {
                    left = { right = -1, forward = 0, z = 0, faceTarget = "actor_2" },
                    right = { right = 1, forward = 0, z = 0, faceTarget = "actor_1" },
                },
            },
            beats = {
                {
                    id = "kiss",
                    durationMs = 900,
                    disableCollision = true,
                    synchronization = "arrival_and_start_barrier",
                    tracks = {
                        actor_1 = {
                            byKind = {
                                local_player = { route = "player_action", catalog = "player", entryId = "player.player_native.RemoveBush.RemoveBush", action = "RemoveBush", animation = "Bob_Shove" },
                                nearby_live_npc = { route = "zombie_bump", catalog = "npc", entryId = "npc.bumped.PNC_Anim_WaveHi.PNC_Anim_WaveHi", bump = "PNC_WaveHi", animation = "Bob_EmoteWaveHi", nonCombat = true },
                            },
                        },
                        actor_2 = {
                            byKind = {
                                local_player = { route = "player_action", catalog = "player", entryId = "player.player_native.RemoveBush.RemoveBush", action = "RemoveBush", animation = "Bob_Shove" },
                                nearby_live_npc = { route = "zombie_bump", catalog = "npc", entryId = "npc.bumped.PNC_Anim_WaveHi.PNC_Anim_WaveHi", bump = "PNC_WaveHi", animation = "Bob_EmoteWaveHi", nonCombat = true },
                            },
                        },
                    },
                },
            },
            playback = { defaultMode = "once", allowLoop = true, gapMs = 250 },
        })
        local blueprint = Opera.GetBlueprint("social.kiss_test")
        T.truthy(blueprint, "kiss blueprint missing")
        T.falsy(blueprint.actors.actor_1.kind,
            "actor 1 should remain kind-neutral")
        T.falsy(blueprint.actors.actor_2.kind,
            "actor 2 should remain kind-neutral")
        T.equal(blueprint.beats[1].tracks.actor_1.byKind.local_player.action,
            "RemoveBush",
            "player route is not the safe native action")
        T.equal(blueprint.beats[1].tracks.actor_1.byKind.local_player.anim, "Bob_Shove",
            "player clip is not Bob_Shove")
        T.equal(blueprint.beats[1].tracks.actor_1.byKind.local_player.debugDuration, 54,
            "player beat duration was not converted to native action ticks")
        T.equal(blueprint.beats[1].tracks.actor_2.byKind.nearby_live_npc.bump,
            "PNC_WaveHi",
            "npc beat did not reuse the proven non-combat Hoomans WaveHi route")
        local shoveApproved, shoveReason = Opera.AnimationCapabilities.IsSceneApproved(
            "nearby_live_npc",
            { bump = "PNC_Shove", nonCombat = true }
        )
        T.falsy(shoveApproved,
            "combat-classified PNC_Shove was incorrectly approved for a live scene")
        T.contains(shoveReason, "not_scene_approved",
            "PNC_Shove rejection did not expose its preview-only policy")
        local runtimeOK, runtimeReason = Opera.Blueprints.ValidateRuntime(blueprint)
        T.truthy(runtimeOK, "default blueprint failed runtime policy: "
            .. tostring(runtimeReason))

        local plan = Opera.Anchors.BuildPlan(blueprint, player)
        T.truthy(plan, "relative anchor plan failed")
        T.truthy(plan.actors.actor_1.x ~= plan.actors.actor_2.x
            or plan.actors.actor_1.y ~= plan.actors.actor_2.y,
            "relative anchors overlap")
        T.truthy(plan.actors.actor_1.x ~= math.floor(player.x)
            or plan.actors.actor_1.y ~= math.floor(player.y),
            "player anchor did not move relative to origin")
        T.truthy(#Opera.Anchors.GetGridPreview(blueprint) == 2,
            "anchor preview did not expose both anchors")

        local trace = Opera.Trace.New(16)
        for index = 1, 20 do Opera.Trace.Add(trace, index, "event") end
        T.equal(#trace.events, 16, "trace ring was not bounded")
        T.equal(trace.events[#trace.events].sequence, 20,
            "trace ring lost its newest event")

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Choreography/PNC_Choreography_Authority.lua"
        )

        local Authority = Opera.Authority
        local preflightAccepted, preflightResult = Authority.HandleRequest(player, {
            action = "preflight",
            blueprintId = "social.kiss_test",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
        })
        T.truthy(preflightAccepted, "authority rejected a valid preflight request")
        T.truthy(preflightResult and preflightResult.preflight
            and preflightResult.preflight.ready,
            "valid preflight did not report the scene as ready")
        T.equal(preflightResult.preflight.actors.actor_2.reasonDetail, "ready",
            "valid preflight did not report the NPC as ready")

        -- Combat state is intentionally not an Opera admission boundary. The scene
        -- lease owns the actor for this debug action and the normal runtime state is
        -- restored when the session stops.
        record.runtime.target = {}
        record.runtime.combatTarget = {}
        record.runtime.attackAction = true
        record.runtime.inCombatUntil = clock + 5000
        npc.actionState = "attack"
        local combatPreflightAccepted, combatPreflightResult =
            Authority.HandleRequest(player, {
                action = "preflight",
                blueprintId = "social.kiss_test",
                actors = {
                    actor_1 = "__local_player__",
                    actor_2 = "npc1",
                },
            })
        T.truthy(combatPreflightAccepted,
            "combat-state preflight request was rejected")
        T.truthy(combatPreflightResult.preflight.ready,
            "combat state still blocked Puppet Opera preflight")
        T.equal(combatPreflightResult.preflight.actors.actor_2.reasonDetail,
            "ready",
            "combat-state preflight did not report the NPC as ready")
        T.falsy(combatPreflightResult.preflight.actors.actor_2.owner == "combat",
            "combat runtime fields still surfaced as a Puppet Opera combat owner")
        local combatStartAccepted, combatSession = Authority.HandleRequest(player, {
            action = "start",
            blueprintId = "social.kiss_test",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
            loop = false,
        })
        T.truthy(combatStartAccepted,
            "combat state still blocked Puppet Opera session admission")
        T.truthy(combatSession and combatSession.sessionId,
            "combat-state start did not create a session")
        T.truthy(Authority.HandleRequest(player, {
            action = "stop",
            sessionId = combatSession.sessionId,
        }), "combat-state session could not be stopped")
        record.runtime.target = nil
        record.runtime.combatTarget = nil
        record.runtime.attackAction = nil
        record.runtime.inCombatUntil = nil
        npc.actionState = nil

        local customAccepted, customResult = Authority.HandleRequest(player, {
            action = "preflight",
            blueprintId = "social.kiss_test_custom",
            definition = Opera.Blueprints.Get("social.kiss_test"),
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
        })
        T.truthy(customAccepted, "server should normalize an authorized scene-builder draft")
        T.equal(customResult.preflight.blueprintId, "social.kiss_test_custom",
            "custom draft should retain its requested id")

        npc.actionState = "climbwindow"
        preflightAccepted, preflightResult = Authority.HandleRequest(player, {
            action = "preflight",
            blueprintId = "social.kiss_test",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
        })
        T.truthy(preflightAccepted, "busy-state preflight request was rejected")
        T.falsy(preflightResult.preflight.ready,
            "busy NPC was incorrectly reported as ready")
        T.equal(preflightResult.preflight.actors.actor_2.reason,
            "npc_action_state_busy",
            "busy NPC readiness reason changed")
        T.truthy(string.find(
            preflightResult.preflight.actors.actor_2.reasonDetail,
            "state=climbwindow",
            1,
            true
        ), "busy preflight did not expose the engine action state")
        local busyAccepted, busyReason = Authority.HandleRequest(player, {
            action = "start",
            blueprintId = "social.kiss_test",
            npcID = "npc1",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
            loop = false,
        })
        T.falsy(busyAccepted, "busy NPC was incorrectly forced into a scene")
        T.truthy(string.find(tostring(busyReason), "state=climbwindow", 1, true),
            "busy start rejection did not preserve the action-state detail")
        npc.actionState = nil

        record.orderSpec = { kind = "camp" }
        record.activeJob = "AtCamp"
        record.activeBehavior = "AtCamp"
        preflightAccepted, preflightResult = Authority.HandleRequest(player, {
            action = "preflight",
            blueprintId = "social.kiss_test",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
        })
        T.truthy(preflightAccepted, "passive-owner preflight request was rejected")
        T.truthy(preflightResult.preflight.actors.actor_2.suspendable,
            "passive NPC was not marked suspendable")
        T.equal(preflightResult.preflight.actors.actor_2.overrideOwnerKind, "camp",
            "passive owner kind was not reported")
        T.equal(preflightResult.preflight.actors.actor_2.reasonDetail,
            "suspendable:camp",
            "passive preflight did not expose its resumable owner")

        local previewAccepted, previewSession = Authority.HandleRequest(player, {
            action = "preview_start",
            blueprintId = "social.kiss_test",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
        })
        T.truthy(previewAccepted, "placement preview was not accepted")
        T.truthy(previewSession and previewSession.previewOnly,
            "placement preview was not marked as preview-only")
        player.x = previewSession.actors.actor_1.target.worldX
        player.y = previewSession.actors.actor_1.target.worldY
        npc.x = previewSession.actors.actor_2.target.worldX
        npc.y = previewSession.actors.actor_2.target.worldY
        T.truthy(Authority.HandleRequest(player, {
            action = "player_arrived",
            sessionId = previewSession.sessionId,
            revision = previewSession.revision,
        }), "preview player arrival was not verified")
        Authority.PumpSession(previewSession, clock)
        T.equal(previewSession.phase, Opera.Phases.FACING,
            "placement preview did not enter the facing barrier")
        player:faceLocation(
            previewSession.actors.actor_2.target.x,
            previewSession.actors.actor_2.target.y
        )
        T.truthy(Authority.HandleRequest(player, {
            action = "player_facing",
            sessionId = previewSession.sessionId,
            revision = previewSession.revision,
        }), "preview player facing was not verified")
        Authority.PumpSession(previewSession, clock)
        T.equal(previewSession.phase, Opera.Phases.READY,
            "placement preview did not remain ready after facing")
        T.equal(previewSession.actors.actor_1.state, "preview_ready",
            "placement preview did not expose its ready state")
        T.truthy(Authority.HandleRequest(player, {
            action = "preview_stop",
            sessionId = previewSession.sessionId,
        }), "placement preview could not be stopped")
        T.falsy(record.runtime.choreographyLease,
            "placement preview did not release the NPC session lease")
        T.falsy(record.runtime.choreographyOverride,
            "placement preview did not release the NPC override")
        T.equal(record.activeJob, "AtCamp",
            "placement preview did not restore the passive NPC owner")

        local accepted, session = Authority.HandleRequest(player, {
            action = "start",
            blueprintId = "social.kiss_test",
            npcID = "npc1",
            actors = {
                actor_1 = "__local_player__",
                actor_2 = "npc1",
            },
            loop = false,
        })
        T.truthy(accepted, "authority rejected valid Puppet Opera start")
        T.equal(session.phase, Opera.Phases.MOVING, "session did not enter moving")
        T.truthy(record.runtime.choreographyLease,
            "NPC session lease was not acquired")

        player.x = session.actors.actor_1.target.worldX
        player.y = session.actors.actor_1.target.worldY
        npc.x = session.actors.actor_2.target.worldX
        npc.y = session.actors.actor_2.target.worldY

        accepted = Authority.HandleRequest(player, {
            action = "player_arrived",
            sessionId = session.sessionId,
            revision = session.revision,
        })
        T.truthy(accepted, "server did not verify player arrival")
        Authority.PumpSession(session, clock)
        T.equal(session.phase, Opera.Phases.FACING,
            "arrival barrier did not enter facing")

        player:faceLocation(session.actors.actor_2.target.x,
            session.actors.actor_2.target.y)
        accepted = Authority.HandleRequest(player, {
            action = "player_facing",
            sessionId = session.sessionId,
            revision = session.revision,
        })
        T.truthy(accepted, "server did not verify player facing")
        Authority.PumpSession(session, clock)
        T.equal(session.phase, Opera.Phases.READY,
            "facing barrier did not schedule beat")

        clock = session.beatStartAt + 1
        Authority.PumpSession(session, clock)
        T.equal(session.phase, Opera.Phases.PLAYING,
            "beat scheduler did not enter playing")
        clock = session.beatStartAt + 1
        Authority.PumpSession(session, clock)

        accepted = Authority.HandleRequest(player, {
            action = "player_beat_started",
            sessionId = session.sessionId,
            beatIndex = session.beatIndex,
            revision = session.beatRevision,
        })
        T.truthy(accepted, "server rejected player beat acknowledgement")
        accepted = Authority.HandleRequest(player, {
            action = "player_beat_finished",
            sessionId = session.sessionId,
            beatIndex = session.beatIndex,
            revision = session.beatRevision,
        })
        T.truthy(accepted, "server rejected player beat completion")
        Authority.PumpSession(session, clock)
        T.truthy(session.closed, "one-shot session did not close")
        T.equal(Authority.LastSnapshots[session.ownerId].phase,
            Opera.Phases.COMPLETED,
            "completed snapshot was not retained")
        T.falsy(record.runtime.choreographyLease,
            "session lease was not released")
        if PsychopatzCore and PsychopatzCore.Transport
            and type(PsychopatzCore.Transport.FlushLoopback) == "function"
        then
            PsychopatzCore.Transport.FlushLoopback()
        end
        T.truthy(#sent > 0, "singleplayer transport emitted no state")

        T.truthy(Authority.Internal,
            "authority did not expose its bounded spoke handoff")
        T.equal(Authority.RequestActions.START, "start",
            "authority request contract lost its start action")
        local malformedAccepted, malformedReason = Authority.HandleRequest(player)
        T.falsy(malformedAccepted,
            "malformed request was incorrectly accepted")
        T.equal(malformedReason, "session_missing",
            "malformed request did not fail through the authority boundary")

        local sourceFiles = {
            { "shared", "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua" },
            { "shared", "PNC/Core/Choreography/PNC_Choreography_Anchors.lua" },
            { "shared", "PNC/Core/Choreography/PNC_Choreography.lua" },
            { "shared", "PNC/Core/Choreography/PNC_Choreography_Trace.lua" },
            { "client", "PNC/Choreography/PNC_Choreography_Client_Discovery.lua" },
            { "client", "PNC/Choreography/PNC_Choreography_Client_Preview.lua" },
            { "client", "PNC/Choreography/PNC_Choreography_Client_Runtime.lua" },
            { "client", "PNC/Choreography/PNC_Choreography_Client_Transport.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Authority.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Authority_Admission.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Authority_Runtime.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Authority_Requests.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Authority_Acknowledgements.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_OverrideAdapter.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Override_Context.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Override_Readiness.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Override_Maintenance.lua" },
            { "server", "PNC/Choreography/PNC_Choreography_Override_Lifecycle.lua" },
        }
        local forbiddenProtectedCall = "p" .. "call"
        for _, specification in ipairs(sourceFiles) do
            T.falsy(string.find(
                T.read("ProjectHoomans", specification[1], specification[2]),
                forbiddenProtectedCall,
                1,
                true
            ), "new Puppet Opera code must not use protected calls: "
                .. specification[2])
        end
    end)

    T.test("choreography_storage", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
        })

        -- Exercise the repository cold, with an in-memory file/index mechanism.
        -- Use the real blueprint schema and JSON codec; no window or playback runtime.
        local files, entries = {}, {}
        local indexFailure = false
        local Database = { ROOT = "Hoomans", INDEX_PATH = "Hoomans/UniqueNPCIndex.txt" }
        function Database.GetDirectory(kind) return "Hoomans/Opera Definitions" end
        function Database.SafeFileName(name)
            if type(name) == "string" and name:match("^[%w%._%-]+%.txt$") then return name end
        end
        function Database.WriteFile(kind, name, content)
            T.equal(kind, "opera")
            files[name] = content
            return true
        end
        function Database.Upsert(kind, name, metadata)
            T.equal(kind, "opera")
            if indexFailure then return false, "index_write_failed" end
            entries[name] = metadata
            return true
        end
        function Database.ReadFile(kind, name)
            T.equal(kind, "opera")
            return files[name], files[name] and nil or "file_missing"
        end
        function Database.List(kind)
            T.equal(kind, "opera")
            local result = {}
            for _, entry in pairs(entries) do result[#result + 1] = entry end
            return result
        end
        PNC = { DefinitionDatabase = Database }
        package.loaded["PNC/Core/Definitions/PNC_DefinitionDatabase"] = Database
        local Storage = require "PNC/Choreography/PNC_ChoreographyStorage"
        T.equal(Storage, PNC.Choreography.Storage)
        T.falsy(PNC.ChoreographyDebugModel, "storage loaded editor state")
        T.falsy(PNC.Choreography.Client, "storage loaded playback client")
        local Blueprints = PNC.Choreography.Blueprints
        local definition = Blueprints.Get("social.kiss_player_npc")
        T.truthy(definition, "built-in schema fixture missing")
        local ok, name, normalized = Storage.Save(definition)
        T.truthy(ok, name)
        T.equal(name, "social.kiss_player_npc.txt")
        T.equal(entries[name].definitionType, "opera")
        T.equal(entries[name].definitionId, definition.id)
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local envelope = Json.Decode(files[name])
        T.equal(envelope.schemaVersion, 1)
        T.equal(envelope.kind, "ProjectHoomans.OperaDefinition")
        T.equal(Storage.LoadFile(name).id, normalized.id)
        T.equal(#Storage.List(), 1)
        T.equal(#Storage.LoadAll(), 1)
        local invalid, reason = Storage.LoadFile("../bad.txt")
        T.falsy(invalid)
        T.equal(reason, "invalid_file_name")
        local saved = files[name]
        files[name] = "{broken"
        T.equal(Storage.List()[1].error, "invalid_json")
        T.equal(#Storage.LoadAll(), 0, "corrupt definition entered playback candidates")
        files[name] = saved
        indexFailure = true
        ok, reason = Storage.Save(definition)
        T.falsy(ok)
        T.equal(reason, "index_write_failed")
        ok, reason = Storage.Save({ id = "../invalid" })
        T.falsy(ok)
        T.equal(reason, "definition_id_invalid")
        T.falsy(PNC.ChoreographyDebugModel)
        print("PASS: cold Puppet Opera definition storage and failure contracts")
    end)

    T.test("choreography_studio", function()
        -- uses shared kernel T
        -- Smoke test for Puppet Opera v3: dynamic capabilities, triggers, sub-tile
        -- anchors, locomotive tethering, stair clamping, abstract co-movement,
        -- anim_vars cleanup, and Lua/XML export round-trip.
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Choreography/")
        T.load(ROOT .. "PNC_Choreography_AnimationCapabilities.lua")
        T.load(ROOT .. "PNC_Choreography_TriggerRegistry.lua")
        T.load(ROOT .. "PNC_Choreography_Blueprints.lua")
        T.load(ROOT .. "PNC_Choreography_Blueprints_Builtins.lua")
        T.load(ROOT .. "PNC_Choreography_Anchors.lua")
        T.load(ROOT .. "PNC_Choreography_Tether.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationDriver.lua")
        T.load(ROOT .. "PNC_Choreography_Exporter.lua")

        local Capabilities = PNC.Choreography.AnimationCapabilities
        local Triggers = PNC.Choreography.TriggerRegistry
        local Blueprints = PNC.Choreography.Blueprints
        local Anchors = PNC.Choreography.Anchors
        local Tether = PNC.Choreography.Tether
        local AnimDriver = PNC.AnimationDriver
        local Exporter = PNC.Choreography.Exporter

        -- 1. Dynamic capabilities: safe non-combat bumps & anim_vars approved; combat blocked
        local okDance = Capabilities.IsSceneApproved("nearby_live_npc", {
            bump = "PNC_DanceCustom",
            nonCombat = true,
        })
        T.truthy(okDance, "non-combat PNC bump should be auto-approved")

        local okShove = Capabilities.IsSceneApproved("nearby_live_npc", {
            bump = "PNC_Shove",
            nonCombat = true,
        })
        T.falsy(okShove, "combat bump PNC_Shove must remain preview_only")

        local okAim = Capabilities.IsSceneApproved("nearby_live_npc", {
            bump = "PNC_AimPistol",
            nonCombat = true,
        })
        T.falsy(okAim, "combat bump PNC_AimPistol must remain preview_only")

        local okAnimVars = Capabilities.IsSceneApproved("nearby_live_npc", {
            route = "anim_vars",
            style = "carry_shoulder",
            role = "Carrier",
            nonCombat = true,
        })
        T.truthy(okAnimVars, "anim_vars route should be approved")

        -- 2. All 4 showcase scenes registered & trigger-indexed
        local carry = Blueprints.Get("rescue.carry_incapacitated_npc")
        T.truthy(carry, "rescue.carry_incapacitated_npc should be registered")
        T.equal(carry.beats[2].mode, "locomotive", "carry beat should be locomotive")
        T.equal(carry.beats[2].interruptPolicy, "emergency_drop", "carry beat should emergency drop")
        T.equal(carry.actors.actor_2.coupling.attachTo, "actor_1", "passenger coupled to carrier")

        local bestRescue = Triggers.PickBest("teammate_incapacitated", {
            sameFaction = true,
            hasPlayer = false,
        })
        T.truthy(bestRescue, "teammate_incapacitated trigger should resolve")
        T.equal(bestRescue.blueprintId, "rescue.carry_incapacitated_npc")

        local bestHandhold = Triggers.PickBest("escort_handhold", { affinity = 50 })
        T.truthy(bestHandhold and bestHandhold.blueprintId == "social.hold_hands",
            "escort_handhold trigger should resolve to social.hold_hands")

        local bestDance = Triggers.PickBest("camp_dance", { sameFaction = true })
        T.truthy(bestDance and bestDance.blueprintId == "social.dance_pair",
            "camp_dance trigger should resolve to social.dance_pair")

        -- 3. Pure NPC-to-NPC sub-tile overlapping anchor plan (no player!)
        local leadBody = {
            x = 100.5,
            y = 200.5,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getForwardDirectionX = function() return 0 end,
            getForwardDirectionY = function() return 1 end,
        }
        local plan, planErr = Anchors.BuildPlan(carry, nil, { leadActor = leadBody })
        T.truthy(plan, "lead_actor plan should succeed without player: " .. tostring(planErr))
        T.equal(plan.actors.actor_1.x, 100)
        T.equal(plan.actors.actor_2.x, 100)

        -- 4. Tether positioning, collision suppression, safe drop, and abstract co-movement
        local function makeBody(x, y, z)
            return {
                x = x, y = y, z = z,
                collidable = true, solid = true, moving = true,
                dirX = 0, dirY = 1, vars = {},
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                getForwardDirectionX = function(self) return self.dirX end,
                getForwardDirectionY = function(self) return self.dirY end,
                setX = function(self, v) self.x = v end,
                setY = function(self, v) self.y = v end,
                setZ = function(self, v) self.z = v end,
                setCollidable = function(self, v) self.collidable = v end,
                setSolid = function(self, v) self.solid = v end,
                setMoving = function(self, v) self.moving = v end,
                setTargetAndCurrentDirection = function(self, dx, dy) self.dirX, self.dirY = dx, dy end,
                setVariable = function(self, k, v) self.vars[k] = v end,
                clearVariable = function(self, k) self.vars[k] = nil end,
            }
        end

        local carrierBody = makeBody(10.5, 20.5, 0)
        local passengerBody = makeBody(12.0, 20.5, 0)
        local okTether = Tether.ApplyBody(passengerBody, carrierBody, carry.actors.actor_2.coupling)
        T.truthy(okTether, "Tether.ApplyBody should succeed")
        T.equal(passengerBody.x, 10.5)
        T.equal(passengerBody.y, 20.5)
        T.equal(passengerBody.collidable, false)
        T.equal(passengerBody.solid, false)

        Tether.RestoreBody(passengerBody, nil)
        T.equal(passengerBody.collidable, true)
        T.equal(passengerBody.solid, true)

        local recA = { x = 50, y = 60, z = 1 }
        local recB = { x = 10, y = 20, z = 0 }
        Tether.SyncAbstractPair(recA, recB)
        T.equal(recB.x, 50)
        T.equal(recB.y, 60)
        T.equal(recB.z, 1)

        -- 5. AnimationDriver anim_vars apply & clear
        AnimDriver.ApplyAnimVars(passengerBody, carry.beats[2].tracks.actor_2, { moving = true, progress = 0.5 })
        T.equal(passengerBody.vars.PNC_AnimActive, true)
        T.equal(passengerBody.vars.PNC_AnimStyle, "carry_shoulder")
        T.equal(passengerBody.vars.PNC_AnimProgress, 0.5)
        AnimDriver.ClearAnimVars(passengerBody, carry.beats[2].tracks.actor_2)
        T.equal(passengerBody.vars.PNC_AnimActive, nil)

        -- 6. Exporter Lua + AnimSet XML round-trip
        local luaText, norm = Exporter.FormatLua(carry)
        T.truthy(luaText and norm, "Exporter.FormatLua should emit valid Lua")
        local loader = loadstring or load
        local fn, loadErr = loader(luaText)
        T.truthy(fn, "Exported Lua must parse cleanly: " .. tostring(loadErr))
        local exportedBp = fn()
        T.truthy(exportedBp and exportedBp.id == "rescue.carry_incapacitated_npc",
            "Exported Lua round-trip should re-register cleanly")

        local xmlText, specs = Exporter.FormatAnimSetXML(carry)
        T.truthy(xmlText and #specs >= 2, "Exporter.FormatAnimSetXML should emit zombie/player templates")
        T.truthy(string.find(xmlText, "PNC_AnimProgress", 1, true) ~= nil,
            "Exported XML should include TrackTimeToVariable PNC_AnimProgress")

        print("PASS pnc_choreography_v3_studio_smoke")
    end)

    T.test("colonist_task", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
        })

        getText = function(key) return key end

        local now = 1000
        local modalOptions
        local sentAction
        local sentOptions

        PNC = {
            Core = { Now = function() return now end },
            Client = {
                RequestColonyAction = function(action, options)
                    sentAction, sentOptions = action, options
                    return true
                end,
            },
        }

        package.preload["PNC/UI/Factions/PNC_FactionMemberModal"] = function()
            return { Open = function(options) modalOptions = options end }
        end

        local Task = T.load("ProjectHoomans", "client",
            "PNC/UI/Colonist/PNC_ColonistTask.lua")

        local person = {
            id = "npc-1",
            name = "Riley",
            role = "colonist",
            taskBrain = {
                freshness = "FRESH",
                decision = "CURRENT_TASK_CONTINUES",
                lastCause = "NPC_NEEDS_CHANGED",
                eventType = "NEEDS_CHANGED",
                current = nil,
                candidates = {
                    {
                        taskId = "work:corpse-1",
                        npcId = "npc-1",
                        kind = "CORPSE_HAUL",
                        operation = "CORPSE_HAUL",
                        sourceDomain = "work",
                        sourceRef = "work:corpse-1",
                        precedence = "HIGH_WORK",
                        workPriority = 1,
                        urgency = 0.90,
                        cancelAction = "work_cancel",
                        cancelRequestId = "work:corpse-1",
                        cancellable = true,
                        cancelRevision = 4,
                    },
                    {
                        taskId = "need:eat:npc-1",
                        npcId = "npc-1",
                        kind = "EAT",
                        operation = "EAT",
                        sourceDomain = "NeedFacility",
                        sourceRef = "eat",
                        precedence = "NORMAL_NEED",
                        urgency = 0.40,
                        cancellable = false,
                    },
                },
                candidateCount = 2,
                hasMore = false,
                providerFailures = {},
                providerDiagnostics = {
                    work = {
                        totalOrders = 3, assignableOrders = 2,
                        eligibleOrders = 0,
                        statusCounts = { WAITING_FOR_WORKER = 2, COMPLETED = 1 },
                        rejectionCounts = { WORKER_NOT_AT_HOME = 2 },
                        samples = {
                            { orderId = "work:corpse-2", operation = "CORPSE_HAUL",
                                status = "WAITING_FOR_WORKER",
                                reason = "WORKER_NOT_AT_HOME" },
                        },
                    },
                },
            },
        }

        local window = {
            pendingTaskBrainCancellations = {},
            snapshot = {},
        }
        local rows = Task.BuildRows({ selectedPerson = person, window = window })
        local corpseRow
        local needRow
        for _, row in ipairs(rows) do
            if row.task and row.task.taskId == "work:corpse-1" then
                corpseRow = row
            elseif row.task and row.task.taskId == "need:eat:npc-1" then
                needRow = row
            end
        end

        T.truthy(corpseRow, "target task tab omitted the corpse-haul candidate")
        T.contains(corpseRow.label, "RANK 1",
            "target task tab did not expose the brain rank")
        T.contains(corpseRow.label, "CORPSE HAUL",
            "target task tab did not expose the task operation")
        T.contains(corpseRow.detail, "WORK PRIORITY 1",
            "target task tab did not expose work priority separately")
        T.equal(corpseRow.action, "work_cancel",
            "durable work task did not expose cancellation")
        T.truthy(needRow, "target task tab omitted the derived needs candidate")
        T.falsy(needRow.action,
            "derived needs candidate was incorrectly presented as cancellable")
        T.contains(needRow.detail, "DERIVED / NOT QUEUED",
            "derived candidate did not explain why it cannot be cancelled")

        local providerRow
        local rejectionRow
        for _, row in ipairs(rows) do
            if row.key == "task_brain_provider:work" then providerRow = row end
            if row.key == "task_brain_provider_rejection:work:WORKER_NOT_AT_HOME" then
                rejectionRow = row
            end
        end
        T.truthy(providerRow, "task tab omitted work-provider diagnostics")
        T.contains(providerRow.detail, "QUEUED/WAITING 2",
            "provider diagnostics omitted the assignable queue count")
        T.contains(providerRow.detail, "ELIGIBLE 0",
            "provider diagnostics omitted the eligible count")
        T.truthy(rejectionRow, "task tab omitted the worker gate reason")
        T.contains(rejectionRow.label, "WORKER NOT AT HOME",
            "task tab did not humanize the worker gate reason")
        local sampleRow
        for _, row in ipairs(rows) do
            if row.key == "task_brain_provider_sample:work:work:corpse-2" then
                sampleRow = row
            end
        end
        T.truthy(sampleRow, "task tab omitted the blocked order sample")
        T.contains(sampleRow.label, "CORPSE HAUL",
            "task tab did not identify the blocked operation")

        T.truthy(Task.OnRow(window, corpseRow),
            "target task tab did not open cancellation confirmation")
        modalOptions.onConfirm(modalOptions.context)
        T.equal(sentAction, "work_cancel",
            "target task tab used the wrong cancellation authority")
        T.equal(sentOptions.workOrderId, "work:corpse-1",
            "target task tab omitted the canonical work order ID")
        T.equal(sentOptions.npcID, "npc-1",
            "target task tab omitted the selected NPC identity")
        T.equal(sentOptions.taskBrainNpcID, "npc-1",
            "target task tab did not scope the post-action brain snapshot")
        T.equal(sentOptions.expectedRevision, 4,
            "target task tab omitted the source revision")

        local pendingRows = Task.BuildRows({ selectedPerson = person, window = window })
        local pendingCorpse
        for _, row in ipairs(pendingRows) do
            if row.task and row.task.taskId == "work:corpse-1" then
                pendingCorpse = row
            end
        end
        T.falsy(pendingCorpse.action,
            "target task tab offered a second cancellation while pending")
        T.equal(pendingCorpse.actionLabel, "CANCELLING...",
            "target task tab did not show the pending cancellation state")

        window.snapshot = { actionResult = {
            action = "work_cancel", requestId = "work:corpse-1",
            ok = false, reason = "TASK_STALE",
        } }
        local failedRows = Task.BuildRows({ selectedPerson = person, window = window })
        local retriedCorpse
        for _, row in ipairs(failedRows) do
            if row.task and row.task.taskId == "work:corpse-1" then
                retriedCorpse = row
            end
        end
        T.equal(retriedCorpse.action, "work_cancel",
            "failed cancellation did not restore the cancel action")
    end)

    T.test("colony_management_workshop_catalog", function()
        -- uses shared kernel T
        T.stubClientUI()

        local FILE = T.path("ProjectHoomans", "client", "PNC/")
            .. "UI/Workshop/PNC_WorkshopCatalog.lua"

        getText = function(key) return key end
        PNC = {
            InventoryUIModel = { Probe = function(fullType)
                return { name = fullType, category = "Test", texture = "icon" }
            end },
            FacilityDefinitions = {
                Get = function(id)
                    if tostring(id) == "forge" then
                        return { id = "forge", directWorkstation = true }
                    end
                end,
            },
        }
        package.preload["PNC/UI/Inventory/PNC_InventoryUI_List"] = function()
            return {}
        end
        package.preload["PNC/UI/Inventory/PNC_InventoryUI_Model"] = function()
            return PNC.InventoryUIModel
        end
        local buildStationCalls = {}
        PNC.CommandHub = { ChildController = {
            Open = function(_, _, options)
                buildStationCalls[#buildStationCalls + 1] = options.focusDefinitionId
                return true
            end,
        } }
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_FacilityActions"
        ] = function() return { BeginBuild = function() return true end } end

        local function fakeList()
            return { items = {}, clear = function(self) self.items = {} end,
                addItem = function(self, _, row) self.items[#self.items + 1] = row end,
                setVisible = function() end }
        end

        local details = {}
        local function fakeHeader()
            return {
                setContent = function(self, title, cells, columns)
                    self.title, self.cells, self.columns = title, cells, columns
                end,
                setVisible = function() end,
            }
        end
        local Workshop = T.load(FILE)
        local window = {
            tab = "workshop", workshopQuantities = {},
            snapshot = nil,
            workshopRecipeList = fakeList(), workshopSalvageList = fakeList(),
            workshopQueueList = fakeList(),
            workshopQueueHeader = fakeHeader(),
            workshopRecipeHeader = fakeHeader(),
            workshopSalvageHeader = fakeHeader(),
            workshopQueueColumns = {},
            workshopCatalogColumns = {},
            addDetail = function(_, label, detail)
                details[#details + 1] = { label = label, detail = detail }
            end,
        }
        local snapshot = {
            settlement = { facilities = {{ definitionId = "forge",
                constructionState = "BUILT", components = {
                    { role = "work.craft" }, { role = "work.disassemble" },
                } }} },
            storage = { rows = {
                { recordIndex = 1, fullType = "Base.SpearCrafted", quantity = 2 },
                { recordIndex = 2, fullType = "Base.Apple", quantity = 80 },
            } },
            workshop = { knownRecipes = {{ id = 7, status = "AVAILABLE",
                requiredStation = { id = "forge", facilityId = "forge",
                    role = "work.craft" },
                descriptor = { key = "spear", displayName = "Crafted Spear",
                    requiresSpecificWorkstation = true,
                    inputs = {{ itemTypes = { "Base.Plank" }, amount = 1 }},
                    outputs = {{ itemTypes = { "Base.SpearCrafted" }, amount = 1 }} },
                availability = { 3 } }}, disassemblyCandidates = {
                { fullType = "Base.SpearCrafted", recordIndex = 1, quantity = 2,
                    potentialYield = {{ fullType = "Base.Plank", maximum = 1 }} },
            }, orders = {
                { operation = "CONSTRUCT", status = "COMPLETED" },
            } },
        }
        window.snapshot = snapshot

        T.truthy(Workshop.Rebuild(window, snapshot,
            function(_, fallback) return fallback end) == true)
        T.truthy(#window.workshopRecipeList.items == 2,
            "workshop must show a skill header and recipe row")
        T.truthy(window.workshopRecipeList.items[1].skillHeader == true,
            "crafting items are not grouped by production skill")
        local recipe = window.workshopRecipeList.items[2]
        T.truthy(recipe.name == "Crafted Spear"
            and recipe.catalogCells.quantity == "1"
            and recipe.catalogCells.availability == "AVAILABLE",
            "recipe row is missing quantity or stock availability")
        T.truthy(#window.workshopSalvageList.items == 2
            and window.workshopSalvageList.items[2].fullType == "Base.SpearCrafted",
            "salvage list should only contain supported grouped specimens")
        T.truthy(window.workshopSalvageList.items[2].catalogCells.availability
            == "1x Base.Plank", "salvage row should expose its potential yield")
        T.truthy(Workshop.Rebuild(window, snapshot,
            function(_, fallback) return fallback end) == true)
        T.equal(#window.workshopQueueList.items, 0,
            "completed workshop order is not an active queue row")
        T.truthy(#details == 0,
            "completed construction history leaked into production queue")
        T.truthy(window.workshopLaneAvailability.craft
            and window.workshopLaneAvailability.salvage,
            "workshop subtabs did not share their assigned crafting station")

        snapshot.settlement.facilities = {}
        T.truthy(Workshop.Rebuild(window, snapshot,
            function(_, fallback) return fallback end) == true)
        local missingHeader = window.workshopRecipeList.items[2]
        local missingRecipe = window.workshopRecipeList.items[3]
        T.truthy(missingHeader.stationHeader
            and missingHeader.stationMissing
            and missingHeader.catalogCells.action == "BUILD STATION",
            "missing station header did not expose its build shortcut")
        T.equal(missingRecipe.catalogCells.action, "",
            "missing station action was repeated on the recipe row")
        Workshop.OnCatalogControl(window, missingHeader, "action", {
            command = "activate",
            enabled = true,
        })
        T.equal(buildStationCalls[1], "forge",
            "station shortcut did not focus the required direct workstation")
    end)

    T.test("corpse_haul_manual_tasking", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now, serial = 1000, 0
        local square = { corpses = {} }
        function square:isFree() return true end
        function square:addCorpse(corpse)
            self.corpses[#self.corpses + 1] = corpse
            corpse.square = self
        end

        local corpse = {
            x = 40, y = 40, z = 0,
            data = {},
        }
        function corpse:getX() return self.x end
        function corpse:getY() return self.y end
        function corpse:getZ() return self.z end
        function corpse:getModData() return self.data end
        function corpse:transmitModData() end
        square:addCorpse(corpse)

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if tonumber(z) ~= 0 then return nil end
                    if tonumber(x) == 40 and tonumber(y) == 40 then return square end
                    if tonumber(x) == 60 and tonumber(y) == 60 then
                        return { isFree = function() return true end }
                    end
                    return nil
                end,
            }
        end

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { get = function() return nil end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            local function intersects(left, right)
                for z, level in pairs(left and left.levels or {}) do
                    local rightLevel = right and right.levels and right.levels[z]
                    for y, spans in pairs(level.rows or {}) do
                        local other = rightLevel and rightLevel.rows
                            and rightLevel.rows[y] or nil
                        for index = 1, #spans, 2 do
                            for otherIndex = 1, #(other or {}), 2 do
                                if spans[index] <= other[otherIndex + 1]
                                    and other[otherIndex] <= spans[index + 1]
                                then return true end
                            end
                        end
                    end
                end
                return false
            end
            return {
                normalize = function(region) return region end,
                countTiles = function() return 1 end,
                validate = function(region) return true, nil, region end,
                isConnected = function() return true end,
                containsPoint = function() return true end,
                intersects = intersects,
            }
        end

        local record = {
            id = "npc:manual", alive = true, x = 5, y = 5, z = 0, runtime = {},
            affiliation = { factionID = "faction:one", communityID = "colony:one" },
        }
        local body = { x = 5, y = 5, z = 0 }
        function body:getX() return self.x end
        function body:getY() return self.y end
        function body:getZ() return self.z end

        PNC = {
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return tostring(prefix) .. ":" .. tostring(serial)
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local copy = {}
                    for key, item in pairs(value) do copy[key] = item end
                    return copy
                end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x1 - x2, y1 - y2
                    return math.sqrt(dx * dx + dy * dy)
                end,
                Log = function() end,
                LogWarn = function() end,
            },
            Registry = {
                Get = function(id)
                    return tostring(id) == record.id and record or nil
                end,
                ForEach = function(callback) callback(record) end,
                GetLiveZombie = function(id)
                    return tostring(id) == record.id and body or nil
                end,
            },
            HomeDutyService = {
                IsAtHome = function() return true end,
                IsReturningHome = function() return false end,
                GetBase = function() return nil end,
            },
            BaseService = {},
            BaseValidationService = { CanUse = function() return true end },
            SettlementRepository = {
                State = { bases = {} },
                MarkDirty = function() end,
                Save = function() end,
            },
            BodyLifecycle = {
                Corpses = {
                    ForEach = function(target, callback)
                        for _, item in ipairs(target and target.corpses or {}) do
                            callback(item)
                        end
                    end,
                },
            },
            OrderSystem = {
                SetOrder = function(target, order) target.orderSpec = order end,
            },
        }

        local base = {
            id = "base:one", colonyId = "colony:one", factionId = "faction:one",
        }
        base.corpseHaul = {
            sourceRegion = { levels = { [0] = { rows = { [40] = { 40, 40 } } } } },
            destinationRegion = {
                levels = { [0] = { rows = { [60] = { 60, 60 } } } },
            },
            revision = 1,
        }
        PNC.SettlementRepository.State.bases[base.id] = base
        PNC.BaseService.Get = function(id)
            return tostring(id) == base.id and base or nil
        end
        PNC.BaseService.GetForColony = function(id)
            return tostring(id) == base.colonyId and base or nil
        end

        local Definitions = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local Repository = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkRepository.lua")
        Repository.Import(nil)
        local Work = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkService.lua")

        local Priority = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskPriority.lua")
        local Intent = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskIntent.lua")
        local Leases = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskLeaseService.lua")
        package.preload["PNC/Tasking/PNC_TaskPriority"] = function() return Priority end
        package.preload["PNC/Tasking/PNC_TaskIntent"] = function() return Intent end
        package.preload["PNC/Tasking/PNC_TaskLeaseService"] = function() return Leases end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload[
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"
        ] = function() return {} end

        local Tasking = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_Tasking.lua")
        local Provider = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_WorkTaskProvider.lua")
        local CorpseService = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_CorpseHaulService.lua")

        local rejected, rejectionReason = CorpseService.SetConfiguration({}, {
            baseId = base.id,
            sourceRegion = { levels = { [0] = { rows = { [40] = { 40, 41 } } } } },
            destinationRegion = { levels = { [0] = { rows = { [40] = { 41, 42 } } } } },
        })
        T.falsy(rejected, "server accepted overlapping corpse-haul zones")
        T.equal(rejectionReason, "CORPSE_HAUL_ZONES_OVERLAP",
            "server returned the wrong overlap rejection reason")
        T.equal(base.corpseHaul.destinationRegion.levels[0].rows[60][1], 60,
            "overlap rejection mutated the saved corpse destination")

        local saved, saveReason = CorpseService.SetConfiguration({}, {
            baseId = base.id,
            sourceRegion = base.corpseHaul.sourceRegion,
            destinationRegion = base.corpseHaul.destinationRegion,
        })
        T.truthy(saved and saveReason == "CORPSE_HAUL_ZONES_SAVED",
            "manual dispatch test configures corpse zones")

        local accepted, reason, order = CorpseService.RequestManual(record)
        T.truthy(accepted, "manual corpse request is accepted")
        T.equal(reason, "CORPSE_HAUL_ORDER_FORCED",
            "manual corpse request returns its stable reason")
        T.truthy(order, "manual corpse request returns the durable order")

        local stored = Work.Queries.Get(order.id)
        T.truthy(stored and stored.workerId == record.id,
            "real tasking arbiter assigns the selected worker")
        T.equal(stored.status, Definitions.STATUS.TRAVEL_TO_STATION,
            "assigned corpse work enters the live travel state")
        T.equal(record.runtime.workOrderId, order.id,
            "work assignment is projected onto the live worker")
        T.truthy(record.orderSpec and record.orderSpec.kind == "production_work",
            "live worker receives the shared production order")
        T.truthy(Leases.ForNPC(record.id),
            "manual corpse request creates a shared task lease")
        T.truthy(Provider.GetCandidates(record.id)[1] == nil,
            "assigned corpse order is no longer offered as an unclaimed candidate")
    end)

    T.test("corpse_haul_scan_guard", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local scanCalls = 0
        local stockpileCalls = 0
        PNC = {
            Core = {
                GenerateID = function() return "corpse:test" end,
            },
            CorpseHaulService = {
                Runtime = {},
                Internal = {
                    configurationFor = function() return nil end,
                    scanBaseCorpses = function()
                        scanCalls = scanCalls + 1
                        return {}
                    end,
                    stockpileFacilities = function()
                        stockpileCalls = stockpileCalls + 1
                        return {}
                    end,
                },
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_World_Corpses.lua")
        local Service = T.load("ProjectHoomans", "server",
            "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_Dispatch_Assignment.lua")

        local corpseGetItemCalls = 0
        local humanCorpse = {
            getItem = function()
                corpseGetItemCalls = corpseGetItemCalls + 1
                error("corpse inventory must not be materialized during eligibility")
            end,
            isAnimal = function() return false end,
        }
        T.truthy(Service.IsEligibleCorpse(humanCorpse),
            "human corpse remains eligible without reading its inventory")
        T.equal(corpseGetItemCalls, 0,
            "corpse eligibility does not call the unsafe getItem API")

        local animalCorpse = {
            getItem = humanCorpse.getItem,
            isAnimal = function() return true end,
        }
        T.falsy(Service.IsEligibleCorpse(animalCorpse),
            "animal corpse remains excluded without reading its inventory")
        T.equal(corpseGetItemCalls, 0,
            "animal filtering does not call the unsafe getItem API")

        local assignment, reason = Service.Internal.findBaseAssignment({ id = "base:test" })
        T.falsy(assignment, "unconfigured bases do not create corpse assignments")
        T.equal(reason, "CORPSE_HAUL_NOT_CONFIGURED",
            "unconfigured bases return the stable configuration reason")
        T.equal(scanCalls, 0,
            "unconfigured bases do not scan their entire base zone")
        T.equal(stockpileCalls, 0,
            "unconfigured bases do not enumerate stockpile facilities")
    end)

    T.test("corpse_haul_selector", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        local opened = {}
        local Selector = {
            Open = function(options)
                opened[#opened + 1] = options
                return options
            end,
        }
        package.preload["PsychopatzCore/UI/World/PsychopatzGridRegionSelector"] =
            function() return Selector end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            local function containsPoint(region, x, y, z)
                local level = region and region.levels and region.levels[z]
                local spans = level and level.rows and level.rows[y]
                for index = 1, #(spans or {}), 2 do
                    if x >= spans[index] and x <= spans[index + 1] then
                        return true
                    end
                end
                return false
            end
            local function intersects(left, right)
                for z, level in pairs(left and left.levels or {}) do
                    for y, spans in pairs(level.rows or {}) do
                        for index = 1, #spans, 2 do
                            for x = spans[index], spans[index + 1] do
                                if containsPoint(right, x, y, z) then return true end
                            end
                        end
                    end
                end
                return false
            end
            return {
                countTiles = function(region)
                    local count = 0
                    for _, level in pairs(region and region.levels or {}) do
                        for _, spans in pairs(level.rows or {}) do
                            for index = 1, #spans, 2 do
                                count = count + spans[index + 1] - spans[index] + 1
                            end
                        end
                    end
                    return count
                end,
                isConnected = function() return true end,
                containsPoint = containsPoint,
                intersects = intersects,
            }
        end

        local request
        PNC = {
            Network = {
                ClientState = {
                    colonyManagement = {
                        settlement = { id = "base:one" },
                    },
                },
            },
            Client = {
                RequestColonyAction = function(action, args)
                    request = { action = action, args = args }
                    return true, "sent"
                end,
            },
        }

        local ownerWindow = {}
        local UI = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_CorpseHaulUI.lua")
        T.truthy(UI.Open(ownerWindow, "source"),
            "corpse haul opens its first selector")
        T.equal(#opened, 1, "opening corpse haul creates one selector first")
        T.contains(opened[1].title, "SOURCE", "first selector chooses corpse source")
        T.equal(opened[1].ownerWindow, ownerWindow,
            "corpse source selector is owned by the zone window")

        local source = { levels = { [0] = { rows = { [12] = { 12, 13 } } } } }
        opened[1].onConfirm(source)
        T.equal(#opened, 2, "source confirmation opens the destination selector")
        T.contains(opened[2].title, "DESTINATION",
            "second selector chooses corpse destination")

        local overlappingDestination = {
            levels = { [0] = { rows = { [12] = { 13, 14 } } } },
        }
        local overlapValid, overlapReason = opened[2].validate(overlappingDestination)
        T.falsy(overlapValid, "destination selector allowed collect/dump overlap")
        T.contains(overlapReason, "overlap",
            "destination selector did not explain the overlap rejection")
        local tileValid, tileReason = opened[2].tileValidator(13, 12, 0)
        T.falsy(tileValid, "destination selector did not mark overlap tiles invalid")
        T.contains(tileReason, "overlap",
            "invalid overlap tile did not provide a useful reason")

        local destination = { levels = { [0] = { rows = { [20] = { 20, 21 } } } } }
        opened[2].onConfirm(destination)
        T.equal(request.action, "corpse_haul_zones_set",
            "destination confirmation saves corpse-haul zones")
        T.equal(request.args.baseId, "base:one", "zone save targets the active base")
        T.equal(request.args.sourceRegion, source,
            "zone save preserves the selected corpse source")
        T.equal(request.args.destinationRegion, destination,
            "zone save preserves the selected destination")

        PNC.Network.ClientState.colonyManagement.settlement.corpseHaul = {
            sourceRegion = source, destinationRegion = destination,
        }
        T.truthy(UI.Open(ownerWindow, "destination"),
            "corpse dump opens directly when a source already exists")
        T.equal(#opened, 3, "direct corpse dump creates one selector")
        T.contains(opened[3].title, "DESTINATION",
            "dump button opens the destination selector")
        T.equal(opened[3].initialRegion, destination,
            "dump selector starts from the saved destination")
        T.equal(opened[3].guideLayers[1].region, source,
            "dump selector keeps the source region visible as a guide")

        PNC.CommandHub = PNC.CommandHub or {}
        PNC.CommandHub.CorpseHaulUI = UI
        package.preload[
            "PNC/UI/SettlementManagement/PNC_SettlementManagement_FishingActions"
        ] = function() return {} end
        local ZoneRegistry = T.load("ProjectHoomans", "client",
            "PNC/UI/CommandHub/PNC_CommandHub_ZoneRegistry.lua")
        local sourceSection = ZoneRegistry.Get("corpse_haul").sections[1]
        T.equal(sourceSection.summary({
            sourceRegion = source,
            sourceCorpseCount = 2,
            sourceEligibleCorpseCount = 1,
        }), "2 TILES | CORPSES: 2 | ELIGIBLE: 1",
            "corpse source summary reports total and eligible corpses")
    end)

    T.test("corpse_haul_sequence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clock = 1000
        local revision = 0
        local requests = {}
        local halted = 0
        local faced = 0

        PNC = {
            Core = { Now = function() return clock end },
            WorkDefinitions = { JOB_BY_OPERATION = {
                CORPSE_HAUL = "CorpseHaul",
            } },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function() halted = halted + 1 end,
            },
            AnimationScenes = {
                Request = function(record, _, sceneId, options)
                    revision = revision + 1
                    requests[#requests + 1] = {
                        id = sceneId, reason = options.reason,
                    }
                    record.runtime.animationScene = {
                        id = sceneId, revision = revision,
                    }
                    return true, { revision = revision }
                end,
            },
        }

        local Sequence = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/PNC_WorkSequence.lua")
        Sequence.Register("CORPSE_HAUL", {
            actions = {
                GRAB_PENDING = {
                    sceneId = "production.corpse_grab", durationMs = 900,
                    reason = "corpse_haul_grab",
                },
                DROP_PENDING = {
                    sceneId = "production.corpse_drop", durationMs = 900,
                    reason = "corpse_haul_drop",
                },
            },
        })

        local zombie = {
            faceLocationF = function() faced = faced + 1 end,
        }
        local record = { runtime = {} }
        local order = {
            operation = "CORPSE_HAUL", phase = "GRAB_PENDING", x = 40, y = 40,
        }

        T.equal(Sequence.Status(record, order), "pending",
            "a new corpse interaction starts pending")
        T.truthy(Sequence.Tick(record, zombie, order),
            "the sequence requests the grab presentation")
        T.equal(Sequence.Status(record, order), "running",
            "a requested corpse interaction remains running")
        T.equal(requests[1].id, "production.corpse_grab",
            "grab uses the reusable animation scene")
        T.equal(requests[1].reason, "corpse_haul_grab",
            "grab carries an operation-specific reason")
        T.truthy(halted > 0, "an interaction halts movement")
        T.truthy(faced > 0, "an interaction faces its target")

        local sceneRevision = record.runtime.animationScene.revision
        record.runtime.animationScene = nil
        record.runtime.lastAnimationScene = {
            id = "production.corpse_grab", revision = sceneRevision,
            reason = "completed",
        }
        clock = 1900
        T.truthy(Sequence.Tick(record, zombie, order),
            "the sequence accepts a completed grab presentation")
        T.equal(Sequence.Status(record, order), "completed",
            "completed grab presentation advances the sequence state")
        T.falsy(record.runtime.workSequence.finishAt,
            "sequence does not duplicate animation-scene timing")
        T.falsy(record.runtime.workSequence.completedAt,
            "sequence does not retain unused completion timestamps")

        order.phase = "DROP_PENDING"
        T.equal(Sequence.Status(record, order), "pending",
            "a new drop phase gets a fresh sequence state")
        T.truthy(Sequence.Tick(record, zombie, order),
            "the sequence requests the drop presentation")
        T.equal(requests[2].id, "production.corpse_drop",
            "drop uses the reusable animation scene")
    end)

    T.test("corpse_haul_toil_and_backdrag", function()
        -- End-to-end regression test for live CorpseHaul running WITH real
        -- PNC.WorkToilRunner + PNC.AnimationDriver + PNC.AnimationScenes + Back Drag
        -- animation (lift -> carry walk/idle -> lower -> clean teardown), plus
        -- non-terminal preemption token preservation (no CORPSE_NOT_FOUND cascade).
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "common" },
        })

        local now = 50000
        local worldHours = 12.0

        local function makeSquare(x, y, z)
            return {
                x = x, y = y, z = z or 0,
                corpses = {},
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                getDeadBodys = function(self)
                    return {
                        size = function() return #self.corpses end,
                        get = function(_, idx) return self.corpses[idx + 1] end,
                    }
                end,
                removeCorpse = function(self, body)
                    for i = #self.corpses, 1, -1 do
                        if self.corpses[i] == body then table.remove(self.corpses, i) end
                    end
                end,
                addCorpse = function(self, body)
                    for i = 1, #self.corpses do
                        if self.corpses[i] == body then return end
                    end
                    self.corpses[#self.corpses + 1] = body
                    body.square = self
                end,
            }
        end

        local squares = {}
        for x = 38, 62 do
            for y = 38, 62 do
                squares[x .. ":" .. y .. ":0"] = makeSquare(x, y, 0)
            end
        end

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[math.floor(x) .. ":" .. math.floor(y) .. ":" .. math.floor(z or 0)]
                end,
            }
        end
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHours end }
        end

        local bodyVars = {}
        local bodyModData = {}
        local body = {
            x = 40, y = 40, z = 0,
            moving = true,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            isMoving = function(self) return self.moving end,
            getForwardDirection = function() return { x = 1, y = 0 } end,
            getModData = function() return bodyModData end,
            setVariable = function(_, k, v) bodyVars[k] = v end,
            clearVariable = function(_, k) bodyVars[k] = nil end,
            getVariableBoolean = function(_, k) return bodyVars[k] == true end,
            getVariableString = function(_, k) return bodyVars[k] and tostring(bodyVars[k]) or "" end,
            faceLocationF = function() end,
        }

        local record = {
            id = "npc:hauler",
            alive = true,
            presenceState = "live",
            x = 40, y = 40, z = 0,
            runtime = {},
        }

        local corpse = {
            x = 40.5, y = 40.5, z = 0,
            square = squares["40:40:0"],
            data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok:drag:1" },
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getSquare = function(self) return self.square end,
            getCurrentSquare = function(self) return self.square end,
            getModData = function(self) return self.data end,
            transmitModData = function() end,
            isAnimal = function() return false end,
        }
        squares["40:40:0"]:addCorpse(corpse)

        local orders = {}
        PNC = {
            Const = { PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" },
            Core = {
                Now = function() return now end,
                Distance = function(x1, y1, x2, y2)
                    return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
                end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do out[k] = val end
                    return out
                end,
                Log = function() end,
                LogWarn = function() end,
                GenerateID = function(prefix) return tostring(prefix) .. ":gen" end,
            },
            Registry = {
                Get = function(id) return id == record.id and record or nil end,
                GetLiveZombie = function(id) return id == record.id and body or nil end,
            },
            BodyLifecycle = {
                Corpses = {
                    ForEach = function(sq, cb)
                        for i = 1, #(sq.corpses or {}) do cb(sq.corpses[i]) end
                    end,
                    Follow = function(c, nx, ny, nz)
                        local dest = squares[math.floor(nx) .. ":" .. math.floor(ny) .. ":" .. math.floor(nz or 0)]
                        if not dest then return false, "CORPSE_FOLLOW_DESTINATION_UNAVAILABLE" end
                        if c.square and c.square ~= dest then
                            c.square:removeCorpse(c)
                            dest:addCorpse(c)
                        end
                        c.x, c.y, c.z = nx, ny, nz or 0
                        return true
                    end,
                    Move = function(c, destSq, nx, ny, nz)
                        if c.square then c.square:removeCorpse(c) end
                        destSq:addCorpse(c)
                        c.x, c.y, c.z = nx, ny, nz or 0
                        return true
                    end,
                },
            },
            WorkDefinitions = {
                STATUS = {
                    WAITING_FOR_WORKER = "WAITING_FOR_WORKER",
                    TRAVEL_TO_STATION = "TRAVEL_TO_STATION",
                    WORKING = "WORKING",
                    WAITING_FOR_WORLD = "WAITING_FOR_WORLD",
                    WORLD_EFFECT_PENDING = "WORLD_EFFECT_PENDING",
                    COMPLETED = "COMPLETED",
                    CANCELLED = "CANCELLED",
                    FAILED = "FAILED",
                    CANCELLING = "CANCELLING",
                },
                JOB_BY_OPERATION = { CORPSE_HAUL = "CorpseHaul" },
                BALANCE = { maxElapsedSeconds = 10 },
                WorkRate = function() return 1 end,
            },
            WorkRepository = {
                Get = function(id) return orders[id] end,
                MarkDirty = function() end,
            },
            WorkService = {
                RegisterTargetProvider = function() end,
                RegisterExecution = function(_, fn) PNC.WorkService._exec = fn end,
                RegisterAbstractExecution = function() end,
                RegisterCompletion = function() end,
                RegisterCompletionRecovery = function() end,
                RegisterReconciler = function() end,
                Commands = {
                    SetLiveOrder = function(rec, ord, target, phase)
                        rec.orderSpec = {
                            kind = "production_work",
                            workOrderId = ord.id,
                            operation = ord.operation,
                            phase = phase,
                            x = target.x, y = target.y, z = target.z,
                            stopDistance = target.stopDistance,
                        }
                    end,
                    AddProgress = function(id, _, amount)
                        local ord = orders[id]
                        ord.progress = (ord.progress or 0) + amount
                        if ord.progress >= ord.requiredWork then
                            ord.status = "COMPLETED"
                        end
                        return true
                    end,
                    Cancel = function(id, reason)
                        local ord = orders[id]
                        ord.status = "CANCELLED"
                        ord.cancellationReason = reason
                        return true
                    end,
                },
            },
            TaskLeaseService = {
                SetPhase = function() end,
                Get = function(id) return id == "lease:1" and { leaseId = "lease:1" } or nil end,
            },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function() end,
            },
            StockpileAccessService = {
                ContainsFacilityRegionTile = function() return true end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationDriver.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationScenes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkSequence.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Production/PNC_WorkAnimationScenes.lua")
        T.load("ProjectHoomans", "server", "PNC/Production/WorkService/PNC_WorkToilRunner.lua")
        T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")

        local order = {
            id = "work:drag:1",
            operation = "CORPSE_HAUL",
            status = "TRAVEL_TO_STATION",
            phase = "SOURCE_APPROACH",
            workerId = record.id,
            baseId = "base:1",
            requiredWork = 1,
            progress = 0,
            payload = {
                haulToken = "tok:drag:1",
                facilityId = "fac:dump",
                sourceX = 40, sourceY = 40, sourceZ = 0,
                interactionX = 40, interactionY = 40, interactionZ = 0,
                dropX = 50, dropY = 40, dropZ = 0,
            },
        }
        orders[order.id] = order
        local lease = { leaseId = "lease:1", taskId = order.id, npcId = record.id, executionMode = "LIVE" }
        record.runtime.taskLeaseId = lease.leaseId

        -- 1. With real WorkToilRunner loaded, SOURCE_APPROACH advances cleanly to GRAB_PENDING (no 0% stall!)
        T.truthy(PNC.WorkService._exec(order, lease), "SOURCE_APPROACH tick succeeds via WorkToilRunner")
        T.equal(order.phase, "GRAB_PENDING", "arrived worker transitions SOURCE_APPROACH -> GRAB_PENDING")

        -- 2. WorkSequence runs production.corpse_grab via anim_vars Back Drag Lift
        T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence starts Back Drag lift")
        T.equal(bodyVars.PNC_AnimActive, true, "Back Drag lift sets PNC_AnimActive=true")
        T.equal(bodyVars.PNC_AnimStyle, "carry_drag", "Back Drag lift sets PNC_AnimStyle=carry_drag")
        T.equal(bodyVars.PNC_AnimRole, "Carrier", "Back Drag lift sets PNC_AnimRole=Carrier")
        T.equal(bodyVars.PNC_AnimPhase, "lift", "Back Drag lift sets PNC_AnimPhase=lift")

        -- Complete lift scene after 1100ms
        now = now + 1200
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence observes lift completion")
        T.equal(PNC.WorkSequence.Status(record, order), "completed", "GRAB_PENDING sequence completes cleanly")

        -- 3. Next tick transitions to CARRYING and drives Back Drag Walk/Idle
        T.truthy(PNC.WorkService._exec(order, lease), "GRAB_PENDING completes -> CARRYING")
        T.equal(order.phase, "CARRYING", "order enters CARRYING phase")
        T.equal(bodyVars.PNC_AnimActive, true, "CARRYING sets PNC_AnimActive=true")
        T.equal(bodyVars.PNC_AnimStyle, "carry_drag", "CARRYING sets PNC_AnimStyle=carry_drag")
        T.equal(bodyVars.PNC_AnimPhase, "carry", "CARRYING sets PNC_AnimPhase=carry")
        T.equal(bodyVars.PNC_AnimMoving, true, "moving carrier sets PNC_AnimMoving=true (PNC_CarryDragWalk)")

        -- Move halfway toward drop zone and verify corpse follows behind carrier
        body.x, body.y = 45, 40
        now = now + 200
        T.truthy(PNC.WorkService._exec(order, lease), "CARRYING tick advances dragged corpse")
        T.truthy(corpse.x < 45 and corpse.x > 44, "dragged corpse follows ~0.55 tiles behind carrier")

        -- Pause mid-drag -> switches to PNC_CarryDragIdle
        body.moving = false
        now = now + 200
        T.truthy(PNC.WorkService._exec(order, lease), "paused CARRYING tick stays active")
        T.equal(bodyVars.PNC_AnimMoving, false, "paused carrier sets PNC_AnimMoving=false (PNC_CarryDragIdle)")

        -- 4. Arrive near drop point -> stops carry drag & enters DROP_PENDING (PNC_CarryDragLower)
        body.moving = true
        body.x, body.y = 48.2, 40 -- within dropDist (1.75) + 0.35 envelope
        now = now + 200
        T.truthy(PNC.WorkService._exec(order, lease), "CARRYING arrival transitions to DROP_PENDING")
        T.equal(order.phase, "DROP_PENDING", "order enters DROP_PENDING")

        T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence starts Back Drag lower")
        T.equal(bodyVars.PNC_AnimStyle, "carry_drag", "drop uses carry_drag style")
        T.equal(bodyVars.PNC_AnimPhase, "lower", "drop uses lower phase (PNC_CarryDragLower)")

        now = now + 1000
        PNC.AnimationScenes.Tick(record, body, now)
        T.truthy(PNC.WorkSequence.Tick(record, body, order), "WorkSequence observes lower completion")
        T.equal(PNC.WorkSequence.Status(record, order), "completed", "DROP_PENDING sequence completes")

        -- 5. Final tick transfers corpse, completes order, and clears all PNC_Anim* vars
        T.truthy(PNC.WorkService._exec(order, lease), "DROP_PENDING commits corpse transfer")
        T.equal(order.status, "COMPLETED", "order completes cleanly")
        T.equal(corpse.square, squares["50:40:0"], "corpse moved to dump square")
        T.equal(bodyVars.PNC_AnimActive, nil, "PNC_AnimActive cleared on completion")
        T.equal(bodyVars.PNC_AnimStyle, nil, "PNC_AnimStyle cleared on completion")
        T.equal(bodyVars.PNCCorpseCarrying, false, "PNCCorpseCarrying cleared on completion")

        -- 6. Non-terminal worker release/preemption preserves corpse token (no CORPSE_NOT_FOUND cascade)
        local corpse2 = {
            x = 42.5, y = 40.5, z = 0,
            square = squares["42:40:0"],
            data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok:keep:2", PNC_CorpseHaulTaskId = "work:drag:2" },
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getSquare = function(self) return self.square end,
            getCurrentSquare = function(self) return self.square end,
            getModData = function(self) return self.data end,
            transmitModData = function() end,
            isAnimal = function() return false end,
        }
        squares["42:40:0"]:addCorpse(corpse2)
        local waitingOrder = {
            id = "work:drag:2",
            operation = "CORPSE_HAUL",
            status = "WAITING_FOR_WORKER",
            phase = "SOURCE_APPROACH",
            workerId = record.id,
            baseId = "base:1",
            requiredWork = 1,
            payload = {
                haulToken = "tok:keep:2",
                facilityId = "fac:dump",
                sourceX = 42, sourceY = 40, sourceZ = 0,
                interactionX = 42, interactionY = 40, interactionZ = 0,
                dropX = 50, dropY = 40, dropZ = 0,
            },
        }
        orders[waitingOrder.id] = waitingOrder
        PNC.CorpseHaulService.Internal.clearWorkRuntime(waitingOrder, "worker_preempted")
        T.equal(corpse2.data.PNC_CorpseHaulToken, "tok:keep:2",
            "non-terminal preemption preserves PNC_CorpseHaulToken on corpse")
        T.equal(corpse2.data.PNC_CorpseHaulTaskId, nil,
            "non-terminal preemption clears task reservation id")
    end)

    T.test("corpse_haul_work_pipeline", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local clock, sequence = 1000, 0
        local atHome = false
        local manualLogs = {}
        local actionStates = {}
        local pathResets = 0
        local sceneStops = 0
        local deepCopy
        deepCopy = function(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = deepCopy(item) end
            return output
        end

        local corpse = {
            x = 40, y = 40, z = 0,
            data = {
                PNC_DeathMarkerID = "dead:one",
                PNC_CorpseToken = "lifecycle:one",
                PNC_CorpseHaulToken = "corpse:one",
                PNC_CorpseHaulVersion = 1,
            },
        }
        local untrackedCorpse = { x = 40, y = 40, z = 0, data = {} }
        function corpse:getX() return self.x end
        function corpse:getY() return self.y end
        function corpse:getZ() return self.z end
        function corpse:setX(value) self.x = value end
        function corpse:setY(value) self.y = value end
        function corpse:setZ(value) self.z = value end
        function corpse:getModData() return self.data end
        function corpse:transmitModData() self.transmitted = true end
        function corpse:getSquare() return self.square end
        function untrackedCorpse:getX() return self.x end
        function untrackedCorpse:getY() return self.y end
        function untrackedCorpse:getZ() return self.z end
        function untrackedCorpse:getModData() return self.data end

        local squares
        local gridLookups = 0
        local body = {
            x = 5, y = 5, z = 0,
        }
        local bodyAvailable = true
        function body:getX() return self.x end
        function body:getY() return self.y end
        function body:getZ() return self.z end
        function body:getSquare()
            return squares[tostring(math.floor(self.x)) .. ":"
                .. tostring(math.floor(self.y)) .. ":0"]
        end

        squares = {
            ["40:40:0"] = { corpses = {}, canReachTo = function() return true end },
            ["60:60:0"] = { corpses = {}, canReachTo = function() return true end },
        }
        for _, square in pairs(squares) do
            function square:removeCorpse(item)
                for index = #self.corpses, 1, -1 do
                    if self.corpses[index] == item then table.remove(self.corpses, index) end
                end
                item.square = nil
            end
            function square:addCorpse(item)
                self.corpses[#self.corpses + 1] = item
                item.square = self
            end
        end
        squares["40:40:0"].corpses = { corpse, untrackedCorpse }
        corpse.square = squares["40:40:0"]
        getCell = function()
            return { getGridSquare = function(_, x, y, z)
                gridLookups = gridLookups + 1
                return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end }
        end

        package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
            return { get = function() return nil end }
        end
        package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
            local function intersects(left, right)
                for z, level in pairs(left and left.levels or {}) do
                    local rightLevel = right and right.levels and right.levels[z]
                    for y, spans in pairs(level.rows or {}) do
                        local other = rightLevel and rightLevel.rows
                            and rightLevel.rows[y] or nil
                        for index = 1, #spans, 2 do
                            for otherIndex = 1, #(other or {}), 2 do
                                if spans[index] <= other[otherIndex + 1]
                                    and other[otherIndex] <= spans[index + 1]
                                then return true end
                            end
                        end
                    end
                end
                return false
            end
            return {
                normalize = function(region) return region end,
                countTiles = function() return 1 end,
                validate = function(region) return true, nil, region end,
                isConnected = function() return true end,
                containsPoint = function() return true end,
                intersects = intersects,
            }
        end

        PNC = {
            Core = {
                Now = function() return clock end,
                Log = function(level, message)
                    manualLogs[#manualLogs + 1] = {
                        level = level, message = message,
                    }
                end,
                DeepCopy = deepCopy,
                GenerateID = function(prefix)
                    sequence = sequence + 1
                    return tostring(prefix) .. ":" .. tostring(sequence)
                end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x1 - x2, y1 - y2
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Tasking = {
                Providers = {},
                Commands = {},
                Events = { Emit = function() end },
            },
            Registry = { Data = {} },
            OrderSystem = {
                SetOrder = function(record, order) record.orderSpec = order end,
            },
            PathService = {
                Commands = {
                    Reset = function(record)
                        pathResets = pathResets + 1
                        if record and record.runtime then
                            record.runtime.pathing = nil
                            record.runtime.moveIntent = nil
                            record.runtime.localNavigation = nil
                        end
                    end,
                },
            },
            AnimationScenes = {
                Stop = function(record)
                    sceneStops = sceneStops + 1
                    if record and record.runtime then
                        record.runtime.animationScene = nil
                    end
                    return true
                end,
            },
            HomeDutyService = {
                IsAtHome = function() return atHome end,
                IsReturningHome = function() return false end,
                GetBase = function() return nil end,
            },
            BodyLifecycle = {
                Corpses = {
                    ForEach = function(square, callback)
                        for _, item in ipairs(square and square.corpses or {}) do
                            callback(item)
                        end
                    end,
                    Stamp = function() return true end,
                    Move = function(item, destination, x, y, z)
                        local source = item.square
                        source:removeCorpse(item, false)
                        item.x, item.y, item.z = x + 0.5, y + 0.5, z
                        destination:addCorpse(item, false)
                        return true
                    end,
                    Follow = function(item, x, y, z)
                        local source = item.square
                        local destination = squares[tostring(math.floor(x)) .. ":"
                            .. tostring(math.floor(y)) .. ":"
                            .. tostring(math.floor(z))]
                        if not source or not destination then
                            return false, "CORPSE_FOLLOW_DESTINATION_UNAVAILABLE"
                        end
                        if source ~= destination then
                            source:removeCorpse(item, false)
                            destination:addCorpse(item, false)
                        end
                        item.x, item.y, item.z = x, y, z
                        return true
                    end,
                },
            },
            SettlementRepository = {
                State = { bases = {
                    ["base:one"] = {
                        id = "base:one", colonyId = "colony:one",
                        factionId = "faction:one", corpseHaul = {
                            sourceRegion = { levels = { [0] = { rows = {
                                [40] = { 40, 40 },
                            } } } },
                            destinationRegion = { levels = { [0] = { rows = {
                                [60] = { 60, 60 },
                            } } } },
                            revision = 1,
                        },
                    },
                } },
                Load = function() end,
                MarkDirty = function() end,
                Save = function() end,
            },
        }
        PNC.WorkSequence = {
            Status = function(_, order)
                return actionStates[order.phase] or "pending"
            end,
            GetState = function() return nil end,
            Reset = function() end,
        }

        PNC.BaseService = {
            Get = function(id)
                return tostring(id) == "base:one"
                    and PNC.SettlementRepository.State.bases["base:one"] or nil
            end,
            GetForColony = function(id)
                return tostring(id) == "colony:one"
                    and PNC.SettlementRepository.State.bases["base:one"] or nil
            end,
        }
        PNC.BaseValidationService = { CanUse = function() return true end }

        PNC.Registry.Get = function(id) return PNC.Registry.Data[tostring(id)] end
        PNC.Registry.ForEach = function(callback)
            for _, record in pairs(PNC.Registry.Data) do callback(record) end
        end
        PNC.Registry.GetLiveZombie = function(id)
            return bodyAvailable and tostring(id) == "npc:one" and body or nil
        end

        local record = {
            id = "npc:one", alive = true, x = 5, y = 5, z = 0, runtime = {},
            affiliation = { factionID = "faction:one", communityID = "colony:one",
                communityRole = "resident" },
        }
        PNC.Registry.Data[record.id] = record

        local Definitions = T.load("ProjectHoomans", "shared",
            "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
        local Repository = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkRepository.lua")
        Repository.Import(nil)
        local Work = T.load("ProjectHoomans", "server",
            "PNC/Production/PNC_WorkService.lua")

        PNC.Tasking.Commands.RegisterProvider = function(domain, provider)
            PNC.Tasking.Providers[domain] = provider
            return true
        end
        local Leases = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskLeaseService.lua")
        local Provider = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_WorkTaskProvider.lua")
        local CorpseService = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_CorpseHaulService.lua")
        -- Keep the pipeline deterministic while still exercising the visible-carry
        -- phase; the low-level world-transfer smoke covers cross-tile membership.
        CorpseService.CORPSE_CARRY_OFFSET = 0

        local lifecycleOnlyCorpse = {
            data = { PNC_CorpseToken = "lifecycle:only" },
        }
        function lifecycleOnlyCorpse:getModData() return self.data end
        T.falsy(CorpseService.GetCorpseToken(lifecycleOnlyCorpse, false),
            "persistent lifecycle identity is not treated as a haul reservation")
        local generatedHaulToken = CorpseService.GetCorpseToken(
            lifecycleOnlyCorpse, true)
        T.truthy(generatedHaulToken,
            "a haul reservation gets its own token when needed")
        T.equal(lifecycleOnlyCorpse.data.PNC_CorpseHaulToken, generatedHaulToken,
            "haul reservation is stored in the haul-specific field")

        local saved, saveReason = CorpseService.SetConfiguration({}, {
            baseId = "base:one",
            sourceRegion = { levels = { [0] = { rows = {
                [40] = { 40, 40 },
            } } } },
            destinationRegion = { levels = { [0] = { rows = {
                [60] = { 60, 60 },
            } } } },
        })
        T.truthy(saved, "corpse source and destination regions can be configured")
        T.equal(saveReason, "CORPSE_HAUL_ZONES_SAVED",
            "corpse region configuration returns a stable result")
        local totalCorpses, eligibleCorpses = CorpseService.CountCorpsesInRegion(
            PNC.SettlementRepository.State.bases["base:one"].corpseHaul.sourceRegion)
        T.equal(totalCorpses, 2, "source zone reports every corpse object")
        T.equal(eligibleCorpses, 2,
            "ordinary human corpses are eligible without a Hoomans death marker")
        T.falsy(untrackedCorpse.data.PNC_CorpseHaulToken,
            "corpse counting does not stamp haul tokens")
        local cachedTotal, cachedEligible = CorpseService.GetSourceCorpseCounts(
            PNC.SettlementRepository.State.bases["base:one"])
        local lookupsAfterCount = gridLookups
        local cachedTotalAgain, cachedEligibleAgain = CorpseService.GetSourceCorpseCounts(
            PNC.SettlementRepository.State.bases["base:one"])
        T.equal(cachedTotal, 2, "source count cache reports physical corpses")
        T.equal(cachedEligible, 2, "source count cache reports eligible corpses")
        T.equal(cachedTotalAgain, cachedTotal,
            "source count cache returns the same physical count")
        T.equal(cachedEligibleAgain, cachedEligible,
            "source count cache returns the same eligible count")
        T.equal(gridLookups, lookupsAfterCount,
            "source count cache avoids a second world scan")

        CorpseService.Pump(1000)
        local order = T.truthy(Work.Queries.List()[1],
            "corpse scan creates a durable work order")
        T.equal(order.operation, "CORPSE_HAUL",
            "scanner queues the corpse operation in WorkService")
        T.equal(order.payload.sourceX, 40, "queued source remains outside the home base")
        T.equal(order.payload.dropX, 60, "queued destination remains outside the home base")
        T.falsy(untrackedCorpse.data.PNC_CorpseHaulToken,
            "corpse discovery does not stamp unselected corpses")
        CorpseService.Pump(3000)
        local pendingCorpseOrders = 0
        for _, queuedOrder in ipairs(Work.Queries.List()) do
            if queuedOrder.operation == "CORPSE_HAUL"
                and queuedOrder.status ~= Definitions.STATUS.COMPLETED
                and queuedOrder.status ~= Definitions.STATUS.CANCELLED
            then
                pendingCorpseOrders = pendingCorpseOrders + 1
            end
        end
        T.equal(pendingCorpseOrders, 1,
            "automatic corpse hauling keeps one pending order per base")

        local candidates = Provider.GetCandidates(record.id)
        T.equal(#candidates, 0, "away resident cannot receive home-only corpse work")
        local awayManual, awayManualReason = CorpseService.RequestManual(record)
        T.falsy(awayManual, "away resident cannot manually start corpse work")
        T.equal(awayManualReason, "NPC_NOT_AT_HOME",
            "home authorization remains separate from corpse eligibility")
        T.truthy(record.runtime.corpseHaulManualDiagnostic,
            "manual corpse rejection stores a diagnostic record")
        T.equal(record.runtime.corpseHaulManualDiagnostic.reason,
            "NPC_NOT_AT_HOME", "manual rejection diagnostic preserves its reason")
        T.equal(record.runtime.corpseHaulManualDiagnostic.details.atHome, false,
            "manual rejection diagnostic records the home authorization result")

        atHome = true
        record.allowedJobs = { CorpseHaul = false }
        local forced, forcedReason = CorpseService.RequestManual(record)
        T.truthy(forced, "manual corpse command promotes the queued work order")
        T.equal(forcedReason, "CORPSE_HAUL_ORDER_FORCED",
            "manual corpse command returns a stable result")
        T.truthy(#manualLogs > 0 and string.find(
            manualLogs[#manualLogs].message,
            "reason=CORPSE_HAUL_ORDER_FORCED",
            1,
            true
        ), "manual corpse command logs its result reason")
        T.equal(record.runtime.corpseHaulManualDiagnostic.details.stage,
            "dispatch", "manual success diagnostic records its dispatch stage")
        T.equal(Work.Queries.Get(order.id).priority, 100,
            "manual corpse order uses forced priority")
        T.equal(Work.Queries.Get(order.id).requiredWorkerId, record.id,
            "manual corpse order binds to the selected worker")
        T.equal(Work.Queries.Get(order.id).manual, true,
            "manual corpse order is marked as manual")
        candidates = Provider.GetCandidates(record.id)
        T.equal(#candidates, 1, "home resident receives generic work candidate")
        T.equal(candidates[1].precedence, "FORCED_ORDER",
            "manual corpse order uses the forced task precedence")
        T.equal(candidates[1].sourceDomain, "work",
            "corpse candidate uses the shared work provider")
        T.equal(candidates[1].sourceRef, order.id,
            "candidate references the durable work order")
        T.truthy(Provider.Validate(candidates[1]), "generic candidate validates")

        local assignment = T.truthy(Provider.Assign(candidates[1]),
            "generic provider claims a corpse world-object target")
        local claimed = Work.Queries.Get(order.id)
        T.equal(claimed.workerId, record.id, "work order owns the NPC claim")
        T.equal(claimed.stationId, "corpse:corpse:one",
            "world-object claim has a durable collision key")
        T.equal(claimed.phase, "SOURCE_APPROACH",
            "corpse operation starts with its source phase")
        local elapsedBeforeManualGuard = claimed.progress
        local elapsedAccepted, elapsedReason = Work.Commands.AddElapsed(
            order.id, record.id, 10)
        T.falsy(elapsedAccepted,
            "generic elapsed progress cannot advance corpse hauling")
        T.equal(elapsedReason, "MANUAL_PROGRESS_OPERATION",
            "manual corpse progress exposes its ownership boundary")
        T.equal(Work.Queries.Get(order.id).progress, elapsedBeforeManualGuard,
            "manual progress guard leaves corpse progress unchanged")
        T.truthy(record.orderSpec and record.orderSpec.kind == "production_work",
            "NPC receives the shared production order kind")
        T.equal(record.orderSpec.operation, "CORPSE_HAUL",
            "shared order carries the corpse operation")

        local lease = T.truthy(Leases.Create(candidates[1], assignment),
            "shared task lease is created")
        PNC.Tasking.Commands.Complete = function() return true end
        PNC.Tasking.Commands.CancelLease = function() return true end
        T.truthy(Provider.Tick(lease), "shared work provider ticks corpse operation")
        T.equal(CorpseService.GetTask(order.id).haulToken, "corpse:one",
            "operation handler creates runtime corpse state under work id")
        T.equal(record.runtime.corpseHaulTaskId, order.id,
            "lifecycle marker follows the durable work order")
        T.equal(corpse.data.PNC_CorpseHaulTaskId, order.id,
            "corpse marker follows the durable work order")

        body.x, body.y = 40, 40
        T.equal(lease.taskId, order.id, "lease points at the durable corpse task")
        T.truthy(CorpseService.GetTask(lease.taskId),
            "durable corpse task is available to the sequence boundary")
        body.x, body.y = 40, 40
        T.truthy(Provider.Tick(lease), "source approach is dispatched by work")
        T.equal(Work.Queries.Get(order.id).phase, "GRAB_PENDING",
            "grab animation remains an operation phase on the durable order")
        actionStates.GRAB_PENDING = "completed"
        T.truthy(Provider.Tick(lease), "grab animation completion is dispatched by work")
        T.equal(Work.Queries.Get(order.id).phase, "CARRYING",
            "completed grab advances to visible corpse carry")
        -- A carried corpse can be one interaction envelope away from the selected
        -- tile when a fence or furniture edge prevents exact standing placement.
        -- The operation must commit instead of remaining in CARRYING forever.
        body.x, body.y = 60.9, 60.9
        T.truthy(Provider.Tick(lease), "visible corpse carry is dispatched by work")
        T.equal(Work.Queries.Get(order.id).phase, "DROP_PENDING",
            "drop animation remains an operation phase on the durable order")
        T.equal(record.orderSpec.stopDistance,
            CorpseService.CORPSE_CARRY_DROP_DISTANCE,
            "carried corpse publishes its wider interaction envelope")
        actionStates.DROP_PENDING = "completed"
        local destinationSquare = squares["60:60:0"]
        squares["60:60:0"] = nil
        T.truthy(Provider.Tick(lease),
            "drop waits instead of cancelling while the destination chunk is unloaded")
        T.equal(Work.Queries.Get(order.id).blockedReason,
            "DESTINATION_CHUNK_LOADING",
            "unloaded destination records a retryable world reason")
        T.equal(Work.Queries.Get(order.id).lastDiagnosticReason,
            "DESTINATION_CHUNK_LOADING",
            "world waits retain the last corpse-haul diagnostic reason")
        squares["60:60:0"] = destinationSquare
        T.truthy(Provider.Tick(lease), "drop animation completion moves the corpse")
        T.equal(Work.Queries.Get(order.id).status, Definitions.STATUS.COMPLETED,
            "corpse completion uses the shared WorkService completion path")
        T.equal(corpse.square, squares["60:60:0"],
            "completed corpse hauling moves the same world corpse to the dump zone")
        T.equal(corpse.x, 60.5, "corpse transfer preserves the destination position")
        T.equal(corpse.data.PNC_CorpseToken, "lifecycle:one",
            "corpse hauling preserves the lifecycle identity token")
        T.falsy(corpse.data.PNC_CorpseHaulToken,
            "completed corpse hauling clears its temporary haul token")
        T.falsy(record.runtime.workOrderId, "completed work releases the shared worker claim")
        T.truthy(pathResets > 0,
            "completed corpse hauling resets the live movement lane")
        T.falsy(record.runtime.followState,
            "completed corpse hauling clears stale follow ownership state")
        Leases.Release(lease.leaseId, "test_complete")

        -- Cancellation also goes through the durable operation cleanup hook, including
        -- the corpse marker that protects lifecycle processing during the sequence.
        record.allowedJobs = nil
        corpse.x, corpse.y = 40, 40
        squares["40:40:0"].corpses = { corpse }
        squares["60:60:0"].corpses = {}
        corpse.square = squares["40:40:0"]
        CorpseService.Pump(5000)
        T.falsy(Work.Queries.Get(order.id),
            "terminal corpse orders are pruned from the durable work repository")
        local orderTwo
        for _, candidate in ipairs(Work.Queries.List()) do
            if candidate.status == Definitions.STATUS.QUEUED then
                orderTwo = candidate
                break
            end
        end
        T.truthy(orderTwo, "a later corpse scan queues a replacement work order")
        local candidatesTwo = Provider.GetCandidates(record.id)
        local assignmentTwo = T.truthy(Provider.Assign(candidatesTwo[1]),
            "replacement corpse uses the generic work provider")
        local leaseTwo = T.truthy(Leases.Create(candidatesTwo[1], assignmentTwo),
            "replacement corpse receives a shared lease")
        body.x, body.y = 5, 5
        T.truthy(Provider.Tick(leaseTwo), "replacement work records its physical state")
        record.runtime.animationScene = { id = "production.corpse_grab" }
        record.runtime.workSequence = { sceneId = "production.corpse_grab" }
        record.runtime.pathing = { phase = "active" }
        record.runtime.moveIntent = { kind = "move" }
        record.runtime.followState = { ownerMoving = true }
        local resetsBeforeCancel = pathResets
        local scenesBeforeCancel = sceneStops
        T.truthy(Work.Commands.Cancel(orderTwo.id, "test_cancel"),
            "corpse cancellation uses WorkService")
        T.equal(Work.Queries.Get(orderTwo.id).status, Definitions.STATUS.CANCELLED,
            "cancelled corpse order is terminal in WorkService")
        T.falsy(record.runtime.workOrderId, "cancellation releases the shared worker claim")
        T.falsy(corpse.data.PNC_CorpseHaulTaskId,
            "cancellation clears the corpse lifecycle marker")
        T.truthy(pathResets > resetsBeforeCancel,
            "cancellation resets the live movement lane")
        T.truthy(sceneStops > scenesBeforeCancel,
            "cancellation stops the active corpse interaction scene")
        T.falsy(record.runtime.followState,
            "cancellation clears stale follow ownership state")
        Leases.Release(leaseTwo.leaseId, "test_cancel")

        -- A manual request must also be able to create the durable order directly
        -- when the automatic scanner has not queued it yet.
        corpse.x, corpse.y = 40, 40
        squares["40:40:0"].corpses = { corpse }
        squares["60:60:0"].corpses = {}
        local created, createdReason, createdOrder = CorpseService.RequestManual(record)
        T.truthy(created, "manual corpse command creates an order when none is queued")
        T.equal(createdReason, "CORPSE_HAUL_ORDER_FORCED",
            "direct manual corpse order returns a stable result")
        T.equal(createdOrder.priority, 100,
            "direct manual corpse order uses forced priority")
        T.equal(createdOrder.requiredWorkerId, record.id,
            "direct manual corpse order binds to the selected worker")
        T.equal(createdOrder.payload.sourceX, 40,
            "direct manual corpse order preserves the external source zone")

        local createdCandidates = Provider.GetCandidates(record.id)
        local createdAssignment = T.truthy(Provider.Assign(createdCandidates[1]),
            "manual corpse order can claim a worker before pause")
        local createdLease = T.truthy(Leases.Create(
            createdCandidates[1],
            createdAssignment
        ), "paused corpse order receives a live lease")
        body.x, body.y = 40, 40
        T.truthy(Provider.Tick(createdLease),
            "paused-order setup records the active corpse operation")
        actionStates.GRAB_PENDING = "completed"
        T.truthy(Provider.Tick(createdLease),
            "paused-order setup enters visible corpse carry")
        T.equal(Work.Queries.Get(createdOrder.id).phase, "CARRYING",
            "paused-order setup records the carry phase")
        T.truthy(Provider.Tick(createdLease),
            "paused-order setup attaches the corpse to the worker projection")
        record.runtime.animationScene = { id = "production.corpse_drop" }
        record.runtime.workSequence = { sceneId = "production.corpse_drop" }
        record.runtime.pathing = { phase = "active" }
        record.runtime.moveIntent = { kind = "move" }
        local resetsBeforePause = pathResets
        local scenesBeforePause = sceneStops
        T.truthy(Work.Commands.Pause(createdOrder.id, true),
            "pausing corpse work uses the operation cleanup boundary")
        T.equal(Work.Queries.Get(createdOrder.id).status, Definitions.STATUS.PAUSED,
            "paused corpse order remains durable")
        T.truthy(pathResets > resetsBeforePause,
            "pausing corpse work resets the live movement lane")
        T.truthy(sceneStops > scenesBeforePause,
            "pausing corpse work stops the active interaction scene")
        T.falsy(record.runtime.followState,
            "pausing corpse work clears stale follow ownership state")
        T.equal(corpse.data.PNC_CorpseHaulToken,
            createdOrder.payload.haulToken,
            "pausing visible carry preserves the corpse reservation for reassignment")
        T.equal(corpse.data.PNC_CorpseHaulTaskId,
            createdOrder.id,
            "pausing visible carry preserves the lifecycle protection marker")
        Leases.Release(createdLease.leaseId, "test_pause")

        -- When the worker is abstract, corpse hauling must use elapsed simulation and
        -- the durable world-effect boundary instead of entering the live animation
        -- sequence. The same corpse object is applied immediately here because both
        -- endpoint squares are loaded.
        bodyAvailable = false
        local resumed, resumedReason = Work.Commands.Resume(createdOrder.id)
        T.truthy(resumed, "paused corpse work can resume into abstract execution: "
            .. tostring(resumedReason))
        clock = 2000
        local abstractCandidate
        for _, candidate in ipairs(Provider.GetCandidates(record.id)) do
            if candidate.sourceRef == createdOrder.id then
                abstractCandidate = candidate
                break
            end
        end
        T.truthy(abstractCandidate,
            "resumed corpse work remains claimable without a live body")
        local abstractAssignment = T.truthy(Provider.Assign(abstractCandidate),
            "abstract corpse work claims its world target without loading the source")
        T.equal(abstractAssignment.executionMode, "ABSTRACT",
            "corpse hauling selects abstract execution without a live body")
        local abstractLease = T.truthy(Leases.Create(
            abstractCandidate, abstractAssignment
        ), "abstract corpse work receives a shared lease")
        for _ = 1, 20 do
            clock = clock + 10000
            T.truthy(Provider.Tick(abstractLease),
                "abstract corpse work advances through its elapsed-time handler")
            if Work.Queries.Get(createdOrder.id).status
                == Definitions.STATUS.COMPLETED
            then break end
        end
        T.equal(Work.Queries.Get(createdOrder.id).status, Definitions.STATUS.COMPLETED,
            "abstract corpse work completes after its deferred world effect applies")
        T.equal(corpse.square, squares["60:60:0"],
            "abstract corpse work transfers the same corpse object")
        T.falsy(record.runtime.workOrderId,
            "abstract corpse completion releases the shared worker claim")
        Leases.Release(abstractLease.leaseId, "test_abstract_complete")

        -- If the destination is not loaded when abstract progress reaches 100%, the
        -- transfer remains durable and is applied by the next service pump after the
        -- square becomes available.
        squares["60:60:0"].corpses = {}
        corpse.square = squares["40:40:0"]
        corpse.x, corpse.y, corpse.z = 40, 40, 0
        squares["40:40:0"].corpses = { corpse }
        squares["60:60:0"] = nil
        local deferredToken = CorpseService.GetCorpseToken(corpse, true)
        local deferredOrder, deferredCreateReason = Work.Commands.Queue({
            operation = "CORPSE_HAUL", colonyId = "colony:one",
            factionId = "faction:one", baseId = "base:one",
            requiredWorkerId = record.id, manual = true, priority = 100,
            requiredWork = 1,
            payload = {
                haulToken = deferredToken, deathMarkerId = "dead:one",
                sourceX = 40, sourceY = 40, sourceZ = 0,
                interactionX = 40, interactionY = 40, interactionZ = 0,
                dropX = 60, dropY = 60, dropZ = 0,
                destinationRegion = PNC.SettlementRepository.State.bases[
                    "base:one"].corpseHaul.destinationRegion,
            },
        })
        T.truthy(deferredOrder, "abstract test can queue a second corpse transfer: "
            .. tostring(deferredCreateReason))
        local deferredCandidate
        for _, candidate in ipairs(Provider.GetCandidates(record.id)) do
            if candidate.sourceRef == deferredOrder.id then
                deferredCandidate = candidate
                break
            end
        end
        local deferredAssignment = T.truthy(Provider.Assign(deferredCandidate),
            "abstract deferred transfer claims its worker")
        local deferredLease = T.truthy(Leases.Create(
            deferredCandidate, deferredAssignment
        ), "abstract deferred transfer receives a lease")
        for _ = 1, 20 do
            clock = clock + 10000
            T.truthy(Provider.Tick(deferredLease),
                "abstract deferred transfer advances while destination is absent")
            if Work.Queries.Get(deferredOrder.id).status
                == Definitions.STATUS.WORLD_EFFECT_PENDING
            then break end
        end
        T.equal(Work.Queries.Get(deferredOrder.id).status,
            Definitions.STATUS.WORLD_EFFECT_PENDING,
            "unloaded destination leaves a durable world effect pending")
        T.equal(Work.Queries.Get(deferredOrder.id).blockedReason,
            "DESTINATION_CHUNK_LOADING",
            "deferred transfer exposes the unloaded destination reason")
        T.falsy(record.runtime.workOrderId,
            "deferred transfer releases the abstract worker claim")
        squares["60:60:0"] = destinationSquare
        CorpseService.Internal.reconcilePendingWorldEffects(clock, nil, 8)
        T.equal(Work.Queries.Get(deferredOrder.id).status,
            Definitions.STATUS.COMPLETED,
            "loaded-square retry completes the durable deferred transfer")
        T.equal(corpse.square, destinationSquare,
            "loaded-square retry applies the same corpse object at the destination")
        bodyAvailable = true

        -- Legacy live orders can have reached 100% before the corpse was moved. The
        -- completion recovery boundary must release the durable claim and make the
        -- physical corpse eligible for a fresh reconciliation pass.
        corpse.x, corpse.y, corpse.z = 40, 40, 0
        squares["40:40:0"].corpses = { corpse }
        squares["60:60:0"].corpses = {}
        local legacyToken = CorpseService.GetCorpseToken(corpse, true)
        local legacyOrder = T.truthy(Work.Commands.Queue({
            operation = "CORPSE_HAUL", colonyId = "colony:one",
            factionId = "faction:one", baseId = "base:one",
            requiredWork = 1, requiredWorkerId = record.id, manual = true,
            priority = 100,
            payload = {
                haulToken = legacyToken, deathMarkerId = "dead:one",
                sourceX = 40, sourceY = 40, sourceZ = 0,
                interactionX = 40, interactionY = 40, interactionZ = 0,
                dropX = 60, dropY = 60, dropZ = 0,
                destinationRegion = PNC.SettlementRepository.State.bases[
                    "base:one"].corpseHaul.destinationRegion,
            },
        }), "legacy completion test queues a corpse order")
        local legacyCandidate
        for _, candidate in ipairs(Provider.GetCandidates(record.id)) do
            if candidate.sourceRef == legacyOrder.id then
                legacyCandidate = candidate
                break
            end
        end
        T.truthy(legacyCandidate, "legacy completion test finds its worker candidate")
        T.truthy(Provider.Assign(legacyCandidate),
            "legacy completion test claims its worker")
        local legacyCompleted, legacyReason = Work.Commands.AddProgress(
            legacyOrder.id, record.id, legacyOrder.requiredWork)
        T.falsy(legacyCompleted,
            "premature corpse completion is converted into a retry")
        T.equal(legacyReason, "CORPSE_HAUL_COMPLETION_RETRY",
            "premature corpse completion exposes the retry reason")
        local recoveredLegacy = Work.Queries.Get(legacyOrder.id)
        T.equal(recoveredLegacy.status, Definitions.STATUS.WAITING_FOR_WORKER,
            "premature corpse completion releases the worker claim")
        T.equal(recoveredLegacy.progress, 0,
            "premature corpse completion resets progress before retry")
        T.falsy(recoveredLegacy.workerId,
            "premature corpse completion clears the durable worker")
        T.falsy(recoveredLegacy.payload.haulToken,
            "premature corpse completion clears the stale reservation token")

        -- A saved order may retain BLOCKED state after its live lease has disappeared.
        -- The corpse service must repair that durable-only state on its next pass.
        local persistedLegacy = PNC.WorkRepository.Get(legacyOrder.id)
        local persistedToken = CorpseService.GetCorpseToken(corpse, true)
        persistedLegacy.payload.haulToken = persistedToken
        persistedLegacy.status = Definitions.STATUS.BLOCKED
        persistedLegacy.blockedReason = "CORPSE_NOT_AT_DESTINATION"
        persistedLegacy.progress = persistedLegacy.requiredWork
        persistedLegacy.phase = "SOURCE_APPROACH"
        persistedLegacy.workerId = nil
        CorpseService.Runtime.nextReconcileAt = 0
        CorpseService.Pump(clock + 60000)
        local reconciledLegacy = Work.Queries.Get(legacyOrder.id)
        T.equal(reconciledLegacy.status, Definitions.STATUS.WAITING_FOR_WORKER,
            "saved premature corpse completion is reconciled without a lease")
        T.equal(reconciledLegacy.progress, 0,
            "saved premature corpse completion resets stale progress")
        T.truthy(reconciledLegacy.payload.haulToken,
            "saved premature corpse completion receives a fresh corpse reservation")

        local cleared, clearReason = CorpseService.ClearConfiguration({}, {
            baseId = "base:one",
        })
        T.truthy(cleared, "corpse regions can be cleared")
        T.equal(clearReason, "CORPSE_HAUL_ZONES_CLEARED",
            "corpse region clearing returns a stable result")
    end)

    T.test("corpse_haul_zone_stats", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        PNC = {
            Core = { Now = function() return 1234 end },
            BodyLifecycle = { Corpses = {
                ForEach = function() end,
            } },
            BaseService = {
                Get = function()
                    return { id = "base:zone" }
                end,
            },
            CorpseHaulService = {
                Runtime = { byDrop = {}, destinationStatsByBase = {} },
                Internal = {
                    configurationFor = function()
                        return {
                            revision = 1,
                            destinationRegion = { levels = {} },
                        }
                    end,
                },
                CORPSE_COUNT_CACHE_MS = 2000,
            },
        }

        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Tasking/CorpseHaulService/PNC_CorpseHaulService_World_Helpers.lua"
        )

        -- The regression was a free global `Core` lookup. The module must use the
        -- shared PNC.Core clock and remain safe when no world square is loaded.
        local stats = Service.GetDestinationTileStats("base:zone")
        T.truthy(stats, "destination stats are available")
        T.equal(stats.total, 0, "empty configured region is bounded")
        T.equal(stats.updatedAt, 1234, "shared Core.Now is used")
    end)

    T.test("equipment_lease", function()
        -- uses shared kernel T
        local equipCalls = {}
        PNC = {
            Inventory = {
                EnsureRecordInventory = function(record) return record.inventory end,
                EquipPrimary = function(record, itemID, reason)
                    local inventory = record.inventory
                    local previous = inventory.equipped.primary
                    if previous and inventory.items[previous] then
                        inventory.items[previous].equipSlot = nil
                    end
                    inventory.equipped.primary = itemID
                    if itemID and inventory.items[itemID] then
                        inventory.items[itemID].equipSlot = "primary"
                    end
                    record.equipment = record.equipment or {}
                    record.equipment.primaryFullType = itemID
                        and inventory.items[itemID].type or nil
                    equipCalls[#equipCalls + 1] = {
                        itemID = itemID, reason = reason,
                    }
                    return true, "equipped"
                end,
            },
            Equipment = {},
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Equipment/PNC_Equipment/PNC_Equipment_Leases.lua")

        local record = {
            weaponMode = "mixed",
            inventory = {
                equipped = { primary = "gun" },
                items = {
                    gun = { id = "gun", type = "Base.Pistol", equipSlot = "primary" },
                    axe = { id = "axe", type = "Base.Axe" },
                    hammer = { id = "hammer", type = "Base.Hammer" },
                },
            },
            equipment = { primaryFullType = "Base.Pistol" },
            runtime = {},
        }

        local acquired, reason = PNC.Equipment.AcquirePrimaryLease(
            record, "work:LUMBER", "axe", { priority = "WORK", reason = "lumber" })
        T.equal(acquired, true, "work lease acquired")
        T.equal(reason, "primary_lease_acquired", "work lease reason")
        T.equal(record.inventory.equipped.primary, "axe", "work tool equipped")

        acquired, reason = PNC.Equipment.AcquirePrimaryLease(
            record, "combat", "hammer", { priority = "COMBAT", reason = "combat" })
        T.equal(acquired, true, "combat lease acquired")
        T.equal(record.inventory.equipped.primary, "hammer", "combat weapon equipped")
        T.equal(PNC.Equipment.GetActivePrimaryLease(record).owner,
            "combat", "combat owns primary slot")

        local released
        released, reason = PNC.Equipment.ReleaseCombatLease(record, nil, "combat_end")
        T.equal(released, true, "combat lease released")
        T.equal(record.inventory.equipped.primary, "axe",
            "work tool restored after combat")
        T.equal(PNC.Equipment.GetActivePrimaryLease(record).owner,
            "work:LUMBER", "work lease reactivated")

        released, reason = PNC.Equipment.ReleasePrimaryLease(
            record, "work:LUMBER", { reason = "work_end" })
        T.equal(released, true, "work lease released")
        T.equal(record.inventory.equipped.primary, "gun",
            "original primary restored after work")
        T.equal(record.weaponMode, "mixed", "original weapon mode restored")
        T.equal(#equipCalls, 4, "equipment mutations are bounded")
    end)
end)

return T.finish("tasking_work.tasking_work_bravo")
