-- Domain test suite: Incapacitated Carry (Puppet Opera readiness, CarryService,
-- atomic claims, safety guards, context UX, and SP/MP transport parity).
-- @allow-fault-injection: isolated carry adapter seam stubs for deterministic unit harness
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function makeMockBody(id, x, y, z, actionState)
    local vars = {}
    local modData = {}
    local body = {
        _id = id,
        _x = x or 100,
        _y = y or 100,
        _z = z or 0,
        _fx = 0,
        _fy = 1,
        _dead = false,
        _actionState = actionState or "idle",
        _collidable = true,
        _solid = true,
        _moving = false,
        _aiming = false,
        _attacking = false,
        _sprinting = false,
        _running = false,
        _endurance = 0.8,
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
        setCollidable = function(self, v) self._collidable = v end,
        setSolid = function(self, v) self._solid = v end,
        setMoving = function(self, v) self._moving = v end,
        setPath2 = function() end,
        setVariable = function(_, k, v) vars[k] = v end,
        clearVariable = function(_, k) vars[k] = nil end,
        getVariableBoolean = function(_, k) return vars[k] == true end,
        getVariableString = function(_, k) return tostring(vars[k] or "") end,
        isAiming = function(self) return self._aiming == true end,
        isAttackStarted = function(self) return self._attacking == true end,
        isDoingAttack = function(self) return self._attacking == true end,
        isPlayerMoving = function(self) return self._moving == true end,
        isMoving = function(self) return self._moving == true end,
        setSprinting = function(self, v) self._sprinting = v end,
        setRunning = function(self, v) self._running = v end,
        isBlockMovement = function() return false end,
        setBlockMovement = function() end,
        isIgnoreAutoVault = function() return false end,
        setIgnoreAutoVault = function() end,
        getStats = function(self)
            return {
                getEndurance = function() return self._endurance end,
                setEndurance = function(_, v) self._endurance = v end,
            }
        end,
        getOnlineID = function(self) return tonumber(self._onlineId) or -1 end,
        getUsername = function(self) return self._username end,
        _vars = vars,
    }
    return body
end

local function makeRecord(id, opts)
    opts = opts or {}
    return {
        id = id,
        name = opts.name or id,
        alive = opts.alive ~= false,
        x = opts.x or 100,
        y = opts.y or 100,
        z = opts.z or 0,
        presenceState = "live",
        recruited = opts.recruited == true,
        ownerUsername = opts.ownerUsername,
        tacticalClass = opts.tacticalClass or "neutral",
        factionID = opts.factionID,
        orderSpec = opts.orderSpec or { kind = "follow" },
        homeAnchor = opts.homeAnchor,
        health = {
            state = opts.healthState or "normal",
            current = opts.hp or (opts.healthState == "incapacitated" and 4 or 100),
            max = 100,
            downedAt = opts.healthState == "incapacitated" and 1000 or 0,
        },
        runtime = {},
    }
end

local function bootstrapCarryEnv(roleOpts)
    for k in pairs(package.loaded) do
        if type(k) == "string" and string.sub(k, 1, 4) == "PNC/" then
            package.loaded[k] = nil
        end
    end
    roleOpts = roleOpts or {}
    local nowVal = 10000
    local liveBodies = {}
    local records = {}
    local medicalWakeups = {}
    local rescueCredits = {}
    local sentCommands = {}

    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
            HasServerAuthority = function() return true end,
            HasLocalClient = function() return roleOpts.hasLocalClient ~= false end,
            HasRemoteClients = function() return roleOpts.hasRemoteClients == true end,
        },
        Util = {
            sort = function(list, cmp) table.sort(list, cmp) end,
        },
    }

    PNC = {
        Const = {
            MODULE = "PNC",
            CMD_CHOREOGRAPHY_REQUEST = "ChoreographyRequest",
            CMD_CHOREOGRAPHY_STATE = "ChoreographyState",
            CMD_CHOREOGRAPHY_VISUAL = "ChoreographyVisual",
            CMD_CARRY_REQUEST = "CarryRequest",
            ORDER_FOLLOW = "follow",
            ORDER_COLONY_HOME = "colony_home",
            TACTICAL_CLASS_HOSTILE = "hostile",
            TACTICAL_CLASS_COLONIST = "colonist",
            PRESENCE_LIVE = "live",
            INCAPACITATED_HP = 4,
            INCAPACITATED_RECOVERY_HP = 5,
            REVIVE_PROTECTION_MS = 5000,
            RECENT_DAMAGE_SHOW_MS = 3000,
            DEBUG_COMBAT_HOLD_MS = 5000,
        },
        Core = {
            Now = function() return nowVal end,
            IsClientOnly = function() return false end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = x1 - x2, y1 - y2
                return dx * dx + dy * dy
            end,
        },
        Registry = {
            Data = records,
            Get = function(id) return records[tostring(id)] end,
            GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
            MarkDirty = function() end,
        },
        Network = {
            SendToPlayer = function(player, cmd, payload)
                sentCommands[#sentCommands + 1] = { player = player, cmd = cmd, payload = payload }
                return true
            end,
        },
        ServerCommandRouter = {
            Handlers = {},
            CanUseDebug = function(player) return player and player._debug == true end,
            Register = function(cmd, fn) PNC.ServerCommandRouter.Handlers[cmd] = fn end,
        },
        MedicalCareService = {
            RequestNPC = function(record, opts)
                medicalWakeups[#medicalWakeups + 1] = { id = record.id, opts = opts }
                return true
            end,
        },
        SocialEventHooks = {
            RecordRescueContribution = function(targetRecord, actorKey)
                rescueCredits[#rescueCredits + 1] = {
                    targetId = targetRecord.id,
                    actorKey = actorKey,
                }
                return true
            end,
            GetDownedEpisodeID = function(record) return "downed:" .. tostring(record.id) .. ":1000" end,
            WorldAgeHours = function() return 10 end,
            OnIncapacitationRecovered = function() end,
        },
        PlayerCharacters = {
            GetEntityKey = function(p) return "player:" .. tostring(p and p._username or "hero") end,
        },
        Server = {
            TickRegistry = {
                Register = function() end,
            },
        },
    }

    T.addPackagePaths({
        { "ProjectHoomans", "shared" },
        { "ProjectHoomans", "server" },
        { "ProjectHoomans", "client" },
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

    -- Lightweight movement/animation adapters for deterministic unit tests.
    PNC.Choreography.NPCMovement = {
        Start = function(session, actor)
            actor.arrived = true
            actor.state = "arrived"
            return true
        end,
        Observe = function(session, actor)
            actor.arrived = true
            actor.state = "arrived"
            return true
        end,
        IsOwned = function() return false end,
        Release = function(session, actor) actor.movementOwned = false end,
    }
    PNC.Choreography.NPCAnimation = {
        Start = function(session, actor, beat, track)
            if actor.body and PNC.AnimationDriver then
                PNC.AnimationDriver.ApplyAnimVars(actor.body, track, { phase = track.phase })
            end
            actor.animationOwned = true
            actor._animStartedAt = nowVal
            actor._animDuration = tonumber(beat and beat.durationMs) or 900
            actor._animMode = beat and beat.mode or "timed"
            return true
        end,
        Observe = function(session, actor)
            if actor._animMode == "locomotive" or actor._animMode == "sustained" then
                return true, "playing"
            end
            if nowVal - (actor._animStartedAt or 0) >= (actor._animDuration or 900) then
                return true, "finished"
            end
            return true, "playing"
        end,
        Maintain = function() return true end,
        IsOwned = function(body, sessionId) return false end,
        Release = function(session, actor) actor.animationOwned = false; return true end,
    }

    T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_OverrideAdapter.lua")
    T.load("ProjectHoomans", "server", "PNC/Choreography/PNC_Choreography_Authority.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Stance.lua")
    T.load("ProjectHoomans", "server", "PNC/Carry/PNC_CarryService.lua")

    return {
        setNow = function(v) nowVal = v end,
        getNow = function() return nowVal end,
        addNPC = function(rec, body)
            records[tostring(rec.id)] = rec
            liveBodies[tostring(rec.id)] = body
        end,
        setBody = function(id, body) liveBodies[tostring(id)] = body end,
        medicalWakeups = medicalWakeups,
        rescueCredits = rescueCredits,
        sentCommands = sentCommands,
    }
end

T.suite("carry.carry_incapacitated", function()
    T.test("select_carry_style_excludes_drag", function()
        bootstrapCarryEnv()
        local seen = {}
        for _ = 1, 200 do
            local style = PNC.CarryService.SelectCarryStyle(nil, nil)
            T.truthy(
                style == "shoulder" or style == "princess" or style == "piggyback",
                "unexpected carry style: " .. tostring(style)
            )
            T.truthy(style ~= "drag", "drag must never be selected for incapacitated carry")
            seen[style] = true
        end
        T.truthy(seen.shoulder and seen.princess and seen.piggyback, "all 3 styles reachable")
        -- Explicit drag override is ignored and replaced by a valid pool style.
        local forcedDrag = PNC.CarryService.SelectCarryStyle(nil, nil, { style = "drag" })
        T.truthy(forcedDrag ~= "drag", "drag override must be rejected")
    end)

    T.test("concurrent_autonomous_sessions_and_graceful_lower", function()
        local env = bootstrapCarryEnv()
        local c1 = makeRecord("npc_c1", { x = 100, y = 100, factionID = "alpha" })
        local p1 = makeRecord("npc_p1", { x = 100, y = 101, healthState = "incapacitated", factionID = "alpha" })
        local c2 = makeRecord("npc_c2", { x = 200, y = 200, factionID = "beta" })
        local p2 = makeRecord("npc_p2", { x = 200, y = 201, healthState = "incapacitated", factionID = "beta" })
        env.addNPC(c1, makeMockBody("npc_c1", 100, 100, 0, "idle"))
        env.addNPC(p1, makeMockBody("npc_p1", 100, 101, 0, "onground"))
        env.addNPC(c2, makeMockBody("npc_c2", 200, 200, 0, "idle"))
        env.addNPC(p2, makeMockBody("npc_p2", 200, 201, 0, "falldown"))

        local Auth = PNC.Choreography.Authority
        local ok1, s1 = Auth.StartAutonomousSession({
            blueprintId = "carry_npc.shoulder",
            actors = { actor_1 = "npc_c1", actor_2 = "npc_p1" },
        })
        local ok2, s2 = Auth.StartAutonomousSession({
            blueprintId = "carry_npc.princess",
            actors = { actor_1 = "npc_c2", actor_2 = "npc_p2" },
        })
        T.truthy(ok1 and type(s1) == "table", "first autonomous session started")
        T.truthy(ok2 and type(s2) == "table", "second concurrent autonomous session started")
        T.truthy(s1.ownerId ~= s2.ownerId, "autonomous sessions have distinct synthetic ownerIds")

        -- Pump through MOVING -> FACING -> READY -> PLAYING(lift) -> READY -> PLAYING(carry).
        for step = 1, 15 do
            env.setNow(10000 + step * 500)
            Auth.Pump()
        end
        T.equal(s1.beatIndex, 2, "session 1 reached locomotive carry beat")
        T.equal(s2.beatIndex, 2, "session 2 reached locomotive carry beat")
        T.truthy(PNC.ActorControl.IsLocomotiveCarrier(c1), "c1 marked locomotive carrier")
        T.truthy(PNC.ActorControl.IsTetheredPassenger(p1), "p1 marked tethered passenger")

        -- Graceful end steps into beat 3 (lower) and completes cleanly.
        local gOk, gReason = Auth.RequestGracefulEnd(s1, "safe_dropoff")
        T.truthy(gOk, "graceful end accepted: " .. tostring(gReason))
        T.equal(s1.beatIndex, 3, "session 1 advanced to lower beat")
        T.falsy(PNC.ActorControl.IsLocomotiveCarrier(c1), "carrier stops locomotive walk during lower")

        for step = 16, 25 do
            env.setNow(10000 + step * 500)
            Auth.Pump()
        end
        T.truthy(s1.closed, "session 1 closed after lower beat")
        T.equal(s1.phase, PNC.Choreography.Phases.COMPLETED, "session 1 reached COMPLETED")
        T.falsy(s2.closed, "session 2 remains active independently")
    end)

    T.test("non_debug_gameplay_acks_and_debug_gate", function()
        local env = bootstrapCarryEnv()
        local player = makeMockBody("p1", 100, 100, 0, "idle")
        player._username = "alice"
        player._debug = false
        local target = makeRecord("npc_down", { x = 100, y = 101, healthState = "incapacitated" })
        env.addNPC(target, makeMockBody("npc_down", 100, 101, 0, "onground"))

        local Auth = PNC.Choreography.Authority
        -- Non-debug player cannot invoke Animation Studio debug start.
        local dbgOk, dbgErr = Auth.HandleRequest(player, {
            action = "start",
            blueprintId = "carry.shoulder",
            actors = { actor_1 = "__local_player__", actor_2 = "npc_down" },
        })
        T.falsy(dbgOk, "debug start rejected for non-debug player")
        T.equal(dbgErr, "debug_not_authorized", "debug gate reason")

        -- Gameplay carry start succeeds for non-debug player via CarryService.
        local cOk, carry = PNC.CarryService.Commands.StartPlayerCarry(player, "npc_down", { style = "shoulder" })
        T.truthy(cOk and type(carry) == "table", "gameplay carry started")
        local session = Auth.Sessions[carry.sessionId]
        T.truthy(session and session.gameplayOwned == true, "session marked gameplayOwned")

        -- Non-debug player can send player_moving ack on their gameplayOwned session.
        local ackOk, ackRes = Auth.HandleRequest(player, {
            action = "player_moving",
            sessionId = session.sessionId,
            revision = session.revision,
        })
        T.truthy(ackOk, "non-debug player_moving ack permitted: " .. tostring(ackRes))

        -- Non-debug player still cannot run dump_trace/preview_start.
        local traceOk, traceErr = Auth.HandleRequest(player, { action = "dump_trace" })
        T.falsy(traceOk, "dump_trace still blocked for non-debug player")
        T.equal(traceErr, "debug_not_authorized", "dump_trace debug gate")

        -- Non-debug player can stop their own gameplayOwned session.
        local stopOk = Auth.HandleRequest(player, {
            action = "stop",
            sessionId = session.sessionId,
        })
        T.truthy(stopOk, "non-debug stop permitted on gameplayOwned session")
        T.truthy(session.closed, "session closed on stop")
    end)

    T.test("downed_visual_precedence_and_safety_guards", function()
        local env = bootstrapCarryEnv()
        local c1 = makeRecord("npc_c1", { x = 100, y = 100, factionID = "alpha" })
        local c2 = makeRecord("npc_c2", { x = 101, y = 100, factionID = "alpha" })
        local downed = makeRecord("npc_down", { x = 100, y = 101, healthState = "incapacitated", factionID = "alpha" })
        local b1 = makeMockBody("npc_c1", 100, 100, 0, "idle")
        local b2 = makeMockBody("npc_c2", 101, 100, 0, "idle")
        local bd = makeMockBody("npc_down", 100, 101, 0, "onground")
        env.addNPC(c1, b1)
        env.addNPC(c2, b2)
        env.addNPC(downed, bd)

        -- First carrier claims and starts carry.
        local ok1, carry1 = PNC.CarryService.Commands.StartNPCCarry("npc_c1", "npc_down", {
            forced = true,
            source = "player_order",
            style = "piggyback",
        })
        T.truthy(ok1, "first carrier acquired claim")

        -- Second carrier blocked by atomic claim / active carry.
        local ok2 = PNC.CarryService.Commands.StartNPCCarry("npc_c2", "npc_down", {
            forced = false,
            source = "ai_flee_rescue",
        })
        T.falsy(ok2, "second carrier blocked from double-carrying same downed NPC")

        -- Pump into locomotive carry beat.
        for step = 1, 12 do
            env.setNow(10000 + step * 500)
            PNC.Choreography.Authority.Pump()
        end

        -- Weapon stance suppressed on both carrier and passenger.
        c1.runtime.combatStanceUntil = 999999
        T.falsy(PNC.CombatStance.IsArmed(c1, 12000), "carrier weapon holstered")
        T.falsy(PNC.CombatStance.IsArmed(downed, 12000), "passenger weapon holstered")

        -- ClientPresenceVisuals_ActionMotion yields to PNC_AnimActive == true.
        local applyDownedCalls = 0
        PNC.Animation = {
            ApplyDowned = function() applyDownedCalls = applyDownedCalls + 1 end,
        }
        PNC.ClientPresenceSync = { Internal = {} }
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_ActionMotion.lua")
        bd:setVariable("PNC_AnimActive", true)
        local handled = PNC.ClientPresenceSync.Internal.ApplyActionMotion(
            { healthState = "incapacitated" },
            bd,
            false,
            { visualState = {}, modData = {}, recordView = downed, motionKey = "k", now = 12000 }
        )
        T.truthy(handled, "ActionMotion handled incapacitated snapshot")
        T.equal(applyDownedCalls, 0, "ApplyDowned not called while PNC_AnimActive is true")

        -- Mid-carry recovery triggers graceful drop into lower beat.
        downed.health.current = 15
        downed.health.state = "normal"
        PNC.CarryService.Commands.OnTargetRecovered(downed, "bandage_healing")
        local session = PNC.Choreography.Authority.Sessions[carry1.sessionId]
        T.equal(session.beatIndex, 3, "mid-carry recovery transitioned into lower beat")
    end)

    T.test("sp_loopback_and_dedicated_mp_command_parity", function()
        for _, mode in ipairs({
            { label = "SP", hasLocalClient = true, hasRemoteClients = false },
            { label = "DedicatedMP", hasLocalClient = false, hasRemoteClients = true },
        }) do
            local env = bootstrapCarryEnv(mode)
            local player = makeMockBody("p1", 100, 100, 0, "idle")
            player._username = "bob"
            player._onlineId = 7
            local comp = makeRecord("comp_1", {
                x = 101,
                y = 100,
                recruited = true,
                ownerUsername = "bob",
                orderSpec = { kind = "colony_home" },
                homeAnchor = { x = 100, y = 100, radius = 5 },
            })
            local downed = makeRecord("down_1", {
                x = 100,
                y = 101,
                healthState = "incapacitated",
                recruited = true,
                ownerUsername = "bob",
            })
            env.addNPC(comp, makeMockBody("comp_1", 101, 100, 0, "idle"))
            env.addNPC(downed, makeMockBody("down_1", 100, 101, 0, "onground"))

            local handler = PNC.ServerCommandRouter.Handlers[PNC.Const.CMD_CARRY_REQUEST]
            T.truthy(type(handler) == "function", mode.label .. ": CMD_CARRY_REQUEST registered")

            local ok, carry = handler(player, {
                action = "order_companion_carry",
                carrierNpcId = "comp_1",
                targetNpcId = "down_1",
                style = "princess",
            })
            T.truthy(ok and carry.forced == true, mode.label .. ": companion carry ordered with forced=true")
            T.equal(carry.companionMode, "base_return", mode.label .. ": companion kept base_return mode")

            -- Pump into locomotive carry, then CarryService.Pump detects base safe zone and gracefully drops.
            for step = 1, 12 do
                env.setNow(10000 + step * 500)
                PNC.Choreography.Authority.Pump()
            end
            PNC.CarryService.Pump(env.getNow())
            local session = PNC.Choreography.Authority.Sessions[carry.sessionId]
            T.equal(session.beatIndex, 3, mode.label .. ": base_return companion auto-lowered in base zone")
        end
    end)
end)

T.finish()
