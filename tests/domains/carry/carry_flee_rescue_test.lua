-- Domain test suite: Emergent AI Flee-Rescue, Cowardice Abandonment,
-- Social/Knowledge hooks, and Live<->Abstract co-move parity.
-- @allow-fault-injection: isolated flee-rescue adapter seam stubs for deterministic unit harness
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makeMockBody(id, x, y, z, actionState)
    local vars = {}
    local modData = {}
    return {
        _id = id,
        _x = x or 100,
        _y = y or 100,
        _z = z or 0,
        _fx = 0,
        _fy = 1,
        _dead = false,
        _actionState = actionState or "idle",
        getX = function(self) return self._x end,
        getY = function(self) return self._y end,
        getZ = function(self) return self._z end,
        setX = function(self, v) self._x = v end,
        setY = function(self, v) self._y = v end,
        setZ = function(self, v) self._z = v end,
        getForwardDirectionX = function(self) return self._fx end,
        getForwardDirectionY = function(self) return self._fy end,
        faceLocation = function(self, tx, ty)
            local dx, dy = tx - self._x, ty - self._y
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 0.001 then self._fx, self._fy = dx / len, dy / len end
        end,
        isDead = function(self) return self._dead == true end,
        getVehicle = function() return nil end,
        isSeatedInVehicle = function() return false end,
        getActionStateName = function(self) return self._actionState end,
        getCurrentActionContextStateName = function(self) return self._actionState end,
        getModData = function() return modData end,
        setCollidable = function() end,
        setSolid = function() end,
        setMoving = function() end,
        setPath2 = function() end,
        setVariable = function(_, k, v) vars[k] = v end,
        clearVariable = function(_, k) vars[k] = nil end,
        getVariableBoolean = function(_, k) return vars[k] == true end,
        getVariableString = function(_, k) return tostring(vars[k] or "") end,
    }
end

local function makeNPC(id, opts)
    opts = opts or {}
    return {
        id = id,
        alive = true,
        x = opts.x or 100,
        y = opts.y or 100,
        z = opts.z or 0,
        presenceState = "live",
        factionID = opts.factionID or "squad_a",
        abstractGroupId = opts.abstractGroupId,
        personality = opts.personality or { bravery = 0.8, loyalty = 0.8, compassion = 0.8 },
        emotions = opts.emotions or { panic = 0.1, stress = 0.1 },
        health = {
            state = opts.healthState or "normal",
            current = opts.healthState == "incapacitated" and 4 or 100,
            max = 100,
            downedAt = opts.healthState == "incapacitated" and 1000 or 0,
        },
        runtime = {},
    }
end

local function bootstrapFleeEnv()
    local nowVal = 10000
    local records = {}
    local liveBodies = {}
    local moveCalls = {}
    local migrations = {}
    local rescueCredits = {}
    local socialEvents = {}
    local medicalWakeups = {}

    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
            HasServerAuthority = function() return true end,
            HasLocalClient = function() return true end,
            HasRemoteClients = function() return false end,
        },
        Util = {
            sort = function(list, cmp) table.sort(list, cmp) end,
        },
    }

    PNC = {
        Const = {
            MODULE = "PNC",
            CMD_CARRY_REQUEST = "CarryRequest",
            CMD_CHOREOGRAPHY_STATE = "ChoreographyState",
            PRESENCE_LIVE = "live",
        },
        Core = {
            Now = function() return nowVal end,
            IsClientOnly = function() return false end,
        },
        Registry = {
            Data = records,
            Get = function(id) return records[tostring(id)] end,
            GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
        },
        BehaviorCommon = {
            MoveRecord = function(rec, body, gx, gy, gz, gait, tol, reason)
                moveCalls[#moveCalls + 1] = { id = rec.id, gx = gx, gy = gy, gait = gait, reason = reason }
                return true
            end,
        },
        AbstractGroups = {
            Get = function(gid) return { id = gid } end,
        },
        AbstractTraversal = {
            BeginFarMigration = function(group, opts)
                migrations[#migrations + 1] = { groupId = group.id, opts = opts }
                return true, "far_migration_started"
            end,
        },
        MedicalCareService = {
            RequestNPC = function(rec, opts)
                medicalWakeups[#medicalWakeups + 1] = { id = rec.id, opts = opts }
            end,
        },
        SocialEventHooks = {
            RecordRescueContribution = function(targetRecord, actorKey)
                rescueCredits[#rescueCredits + 1] = { targetId = targetRecord.id, actorKey = actorKey }
                return true
            end,
        },
        KnowledgeSocialEventAdapter = {
            RecordSocialEvent = function(ev)
                socialEvents[#socialEvents + 1] = ev
                return true
            end,
        },
        Server = {
            TickRegistry = { Register = function() end },
        },
        ServerCommandRouter = {
            CanUseDebug = function() return false end,
            Register = function() end,
        },
    }

    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
    })

    T.load("ProjectHoomans", "shared", "PNC/Core/ActorControl/PNC_ActorControl.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_AnimationDriver.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Trace.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Anchors.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Tether.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Blueprints.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Choreography/PNC_Choreography_Blueprints_PlayerCarry.lua")
    T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")

    PNC.Choreography.NPCMovement = {
        Start = function(_, actor) actor.arrived = true; actor.state = "arrived"; return true end,
        Observe = function(_, actor) actor.arrived = true; actor.state = "arrived"; return true end,
        IsOwned = function() return false end,
        Release = function(_, actor) actor.movementOwned = false end,
    }
    PNC.Choreography.NPCAnimation = {
        Start = function(_, actor, beat, track)
            if actor.body and PNC.AnimationDriver then
                PNC.AnimationDriver.ApplyAnimVars(actor.body, track, { phase = track.phase })
            end
            actor.animationOwned = true
            actor._animStartedAt = nowVal
            actor._animDuration = tonumber(beat and beat.durationMs) or 900
            actor._animMode = beat and beat.mode or "timed"
            return true
        end,
        Observe = function(_, actor)
            if actor._animMode == "locomotive" or actor._animMode == "sustained" then
                return true, "playing"
            end
            if nowVal - (actor._animStartedAt or 0) >= (actor._animDuration or 900) then
                return true, "finished"
            end
            return true, "playing"
        end,
        Maintain = function() return true end,
        IsOwned = function() return false end,
        Release = function(_, actor) actor.animationOwned = false; return true end,
    }

    T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_OverrideAdapter.lua")
    T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_Authority.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Stance.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Flee.lua")
    T.load("ProjectHoomans", "server", "PNC/Carry/PNC_CarryService.lua")

    return {
        setNow = function(v) nowVal = v end,
        getNow = function() return nowVal end,
        addNPC = function(rec, body)
            records[tostring(rec.id)] = rec
            liveBodies[tostring(rec.id)] = body
        end,
        setBody = function(id, body) liveBodies[tostring(id)] = body end,
        moveCalls = moveCalls,
        migrations = migrations,
        rescueCredits = rescueCredits,
        socialEvents = socialEvents,
        medicalWakeups = medicalWakeups,
    }
end

T.suite("carry.carry_flee_rescue", function()
    T.test("behavior_flee_step_moves_and_hands_off_far_migration", function()
        local env = bootstrapFleeEnv()
        local runner = makeNPC("flee_1", { x = 100, y = 100, abstractGroupId = "grp_1" })
        env.addNPC(runner, makeMockBody("flee_1", 100, 100, 0, "idle"))

        local ok = PNC.BehaviorFlee.StartFlee(runner, { threatX = 95, threatY = 100, safeDist = 40 }, 10000)
        T.truthy(ok, "StartFlee succeeded")

        local stepped, state = PNC.BehaviorFlee.Step(runner, 10500)
        T.truthy(stepped, "BehaviorFlee.Step moved fleeing NPC")
        T.equal(state, "fleeing", "fleeing state")
        T.equal(#env.moveCalls, 1, "MoveRecord invoked")

        -- Advance to safe distance -> BeginFarMigration triggers.
        runner.x = 150
        local done, doneState = PNC.BehaviorFlee.Step(runner, 15000)
        T.truthy(done, "BehaviorFlee.Step completed at safe distance")
        T.equal(doneState, "far_migration_started", "handed off to AbstractTraversal")
        T.equal(#env.migrations, 1, "BeginFarMigration called once")
    end)

    T.test("dirty_driven_flee_rescue_single_claimer_and_safe_drop", function()
        local env = bootstrapFleeEnv()
        local ally1 = makeNPC("ally_1", { x = 100, y = 100, personality = { bravery = 0.9, loyalty = 0.9, compassion = 0.9 } })
        local ally2 = makeNPC("ally_2", { x = 101, y = 100, personality = { bravery = 0.85, loyalty = 0.85, compassion = 0.85 } })
        local downed = makeNPC("ally_down", { x = 100, y = 101, healthState = "incapacitated" })
        env.addNPC(ally1, makeMockBody("ally_1", 100, 100, 0, "idle"))
        env.addNPC(ally2, makeMockBody("ally_2", 101, 100, 0, "idle"))
        env.addNPC(downed, makeMockBody("ally_down", 100, 101, 0, "onground"))

        -- Both allies flee; at most 1 claims and carries the downed teammate.
        PNC.BehaviorFlee.StartFlee(ally1, { threatX = 80, threatY = 100, safeDist = 40 }, 10000)
        PNC.BehaviorFlee.StartFlee(ally2, { threatX = 80, threatY = 100, safeDist = 40 }, 10000)

        local carry = PNC.CarryService.Queries.GetByTarget("ally_down")
        T.truthy(carry ~= nil, "downed ally claimed for rescue")
        T.equal(carry.carrierId, "ally_1", "first brave ally claimed rescue")
        T.falsy(carry.forced, "autonomous rescue has forced=false")
        T.truthy(PNC.CarryService.Queries.GetByCarrier("ally_2") == nil, "second ally did not pile on")
        T.truthy(carry.style ~= "drag", "random rescue style never drag")

        -- Pump into locomotive carry beat.
        for step = 1, 12 do
            env.setNow(10000 + step * 500)
            PNC.Choreography.Authority.Pump()
        end

        -- Carrier reaches safe distance -> graceful drop -> lower beat -> COMPLETED -> rescue credit + medical wakeup.
        ally1.x = 150
        PNC.BehaviorFlee.Step(ally1, env.getNow())
        local session = PNC.Choreography.Authority.Sessions[carry.sessionId]
        T.equal(session.beatIndex, 3, "safe arrival entered lower beat")

        for step = 13, 22 do
            env.setNow(10000 + step * 500)
            PNC.Choreography.Authority.Pump()
        end
        T.truthy(session.closed, "rescue session closed cleanly")
        T.equal(session.phase, PNC.Choreography.Phases.COMPLETED, "rescue reached COMPLETED")
        T.equal(#env.rescueCredits, 1, "RecordRescueContribution awarded")
        T.equal(env.rescueCredits[1].actorKey, "npc:ally_1", "rescuer credited")
        T.truthy(#env.medicalWakeups >= 1, "medical care woken after safe drop")
    end)

    T.test("cowardice_abandon_unforced_vs_forced_immunity", function()
        local env = bootstrapFleeEnv()
        local coward = makeNPC("coward_1", {
            x = 100,
            y = 100,
            personality = { bravery = 0.05, loyalty = 0.05, compassion = 0.1 },
            emotions = { panic = 0.95, stress = 0.9 },
        })
        local forcedComp = makeNPC("forced_1", {
            x = 200,
            y = 200,
            personality = { bravery = 0.05, loyalty = 0.05, compassion = 0.1 },
            emotions = { panic = 0.95, stress = 0.9 },
        })
        local down1 = makeNPC("down_1", { x = 100, y = 101, healthState = "incapacitated" })
        local down2 = makeNPC("down_2", { x = 200, y = 201, healthState = "incapacitated" })
        env.addNPC(coward, makeMockBody("coward_1", 100, 100, 0, "idle"))
        env.addNPC(forcedComp, makeMockBody("forced_1", 200, 200, 0, "idle"))
        env.addNPC(down1, makeMockBody("down_1", 100, 101, 0, "onground"))
        env.addNPC(down2, makeMockBody("down_2", 200, 201, 0, "onground"))

        -- Start unforced carry on coward and forced carry on forcedComp.
        local ok1, unforcedCarry = PNC.CarryService.Commands.StartNPCCarry("coward_1", "down_1", {
            forced = false,
            source = "ai_flee_rescue",
            style = "shoulder",
        })
        local ok2, forcedCarry = PNC.CarryService.Commands.StartNPCCarry("forced_1", "down_2", {
            forced = true,
            source = "player_order",
            style = "shoulder",
        })
        T.truthy(ok1 and ok2, "both carries started")

        -- Identical heavy threat pressure:
        local heavyThreat = { panic = 0.95, stress = 0.9, nearestThreatDist = 2, threatCount = 6 }

        -- Forced companion rejects cowardice_abandon both via TickActiveCarry and direct RequestDrop.
        local forcedDropped = PNC.CarryService.FleeRescue.TickActiveCarry(forcedCarry, forcedComp, down2, 20000, heavyThreat)
        T.falsy(forcedDropped, "forced carry never cowardly drops on resolve tick")
        local directOk, directErr = PNC.CarryService.Commands.RequestDrop("forced_1", "emergency", {
            reason = "cowardice_abandon",
        })
        T.falsy(directOk, "direct cowardice_abandon rejected on forced carry")
        T.equal(directErr, "forced_carry_forbids_cowardice_abandon", "forced immunity reason")
        T.truthy(PNC.CarryService.Queries.IsCarrying("forced_1"), "forced companion still carrying")

        -- Unforced coward breaks resolve under identical pressure -> emergency drop + abandoned_in_combat.
        local cowardDropped = PNC.CarryService.FleeRescue.TickActiveCarry(unforcedCarry, coward, down1, 20000, heavyThreat)
        T.truthy(cowardDropped, "unforced coward triggered cowardice_abandon")
        T.falsy(PNC.CarryService.Queries.IsCarrying("coward_1"), "coward dropped passenger")
        T.equal(#env.socialEvents, 1, "abandoned_in_combat social event recorded")
        T.equal(env.socialEvents[1].eventType, "abandoned_in_combat", "social event type")
        T.equal(#env.rescueCredits, 0, "no rescue credit awarded for cowardice drop")
    end)

    T.test("live_to_abstract_comove_parity", function()
        local env = bootstrapFleeEnv()
        local carrier = makeNPC("abs_c", { x = 100, y = 100 })
        local passenger = makeNPC("abs_p", { x = 100, y = 101, healthState = "incapacitated" })
        env.addNPC(carrier, makeMockBody("abs_c", 100, 100, 0, "idle"))
        env.addNPC(passenger, makeMockBody("abs_p", 100, 101, 0, "onground"))

        local ok, carry = PNC.CarryService.Commands.StartNPCCarry("abs_c", "abs_p", {
            forced = false,
            source = "ai_flee_rescue",
            style = "shoulder",
        })
        T.truthy(ok, "autonomous carry started")
        local session = PNC.Choreography.Authority.Sessions[carry.sessionId]

        -- Advance to locomotive carry beat.
        for step = 1, 12 do
            env.setNow(10000 + step * 500)
            PNC.Choreography.Authority.Pump()
        end
        T.equal(session.beatIndex, 2, "reached locomotive carry beat")

        -- Simulate chunk unload: both live bodies become nil while alive == true.
        env.setBody("abs_c", nil)
        env.setBody("abs_p", nil)
        carrier.x = 240
        carrier.y = 315

        env.setNow(17000)
        PNC.Choreography.Authority.Pump()
        T.falsy(session.closed, "session survived Live->Abstract transition without npc_body_changed abort")
        T.truthy(session.abstractMode == true, "session entered abstractMode")
        T.equal(passenger.x, 240, "passenger X synced with carrier via Tether.SyncAbstractPair")
        T.equal(passenger.y, 315, "passenger Y synced with carrier via Tether.SyncAbstractPair")

        -- Graceful end in abstract mode closes cleanly to COMPLETED.
        local gOk = PNC.Choreography.Authority.RequestGracefulEnd(session, "abstract_safe_arrival")
        T.truthy(gOk, "graceful end succeeded in abstractMode")
        T.truthy(session.closed, "session closed in abstractMode")
        T.equal(session.phase, PNC.Choreography.Phases.COMPLETED, "abstract graceful end reached COMPLETED")
    end)
end)

T.finish()
