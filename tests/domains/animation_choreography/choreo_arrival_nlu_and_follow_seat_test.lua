-- Tests for:
-- 1. Puppet Opera PlayerMovementAdapter sub-tile arrival snap (fixes false player_movement_cancelled)
-- 2. Casually seated NPC auto-stand in Choreography Override.Acquire
-- 3. Free-text NLU patterns for "let's kiss" / "hug me" -> SOCIAL_KISS / SOCIAL_HUG
-- 4. FollowSeatPolicy O(1) idle dwell, squad watch split, 5.5-tile snap-out, and seat dialogue beats.

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("animation_choreography.choreo_arrival_nlu_and_follow_seat", function()
    T.test("player_movement_adapter_subtile_snap_and_genuine_cancel", function()
        T.addPackagePaths()
        local activeQueue = { queue = {}, current = nil }
        local onCompleteCb = nil
        local onCompleteCtx = nil
        _G.ISWalkToTimedAction = {
            new = function(_, char, sq)
                local act = { character = char, square = sq, forceStop = function() end }
                act.setOnComplete = function(_, fn, ctx)
                    onCompleteCb = fn
                    onCompleteCtx = ctx
                end
                return act
            end,
        }
        _G.ISTimedActionQueue = {
            getTimedActionQueue = function() return activeQueue end,
            add = function(act)
                activeQueue.queue = { act }
                activeQueue.current = act
            end,
            clear = function()
                activeQueue.queue = {}
                activeQueue.current = nil
            end,
        }
        package.loaded["TimedActions/WalkToTimedAction"] = _G.ISWalkToTimedAction
        package.loaded["TimedActions/ISTimedActionQueue"] = _G.ISTimedActionQueue
        _G.getCell = function()
            return { getGridSquare = function(_, x, y, z) return { x = x, y = y, z = z } end }
        end

        require("PNC/Core/Choreography/PNC_Choreography_Anchors")
        local Adapter = require("PNC/Choreography/PNC_Choreography_PlayerMovementAdapter")

        local px, py, pz = 10782.0, 9783.5, 0
        local cancelled = false
        local fakePlayer = {
            isLocalPlayer = function() return true end,
            isDead = function() return false end,
            isSeatedInVehicle = function() return false end,
            pressedCancelAction = function() return cancelled end,
            isAttacking = function() return false end,
            isAiming = function() return false end,
            getX = function() return px end,
            getY = function() return py end,
            getZ = function() return pz end,
            setX = function(_, v) px = v end,
            setY = function(_, v) py = v end,
            setLx = function() end,
            setLy = function() end,
            setMoving = function() end,
            setPath2 = function() end,
        }
        local origGetPlayer = _G.getSpecificPlayer
        _G.getSpecificPlayer = function() return fakePlayer end

        -- Sub-tile kiss target (0.32 tiles from integer square center 10780.50)
        local target = { x = 10780, y = 9783, z = 0, worldX = 10780.18, worldY = 9783.50, worldZ = 0 }
        local okStart = Adapter.Start("sess_1", target)
        T.equal(okStart, true, "walk started when player is > 1 tile away")

        -- Simulate ISWalkToTimedAction finishing at integer tile center (10780.50, 9783.50)
        px, py = 10780.50, 9783.50
        activeQueue.current = nil
        activeQueue.queue = {}
        if onCompleteCb then onCompleteCb(onCompleteCtx) end

        local okObs, state = Adapter.Observe("sess_1", 0.20)
        T.equal(okObs, true, "completed walk at integer tile center does NOT false-cancel")
        T.equal(state, "arrived", "observed state is arrived")
        T.truthy(math.abs(px - 10780.18) < 0.01, "player snapped cleanly to sub-tile worldX")

        -- Genuine cancel aborts cleanly
        Adapter.Clear("sess_1")
        px, py = 10783.0, 9783.5
        Adapter.Start("sess_2", target)
        cancelled = true
        local okCan, canReason = Adapter.Observe("sess_2", 0.20)
        T.equal(okCan, false, "genuine cancel returns false")
        T.equal(canReason, "player_movement_cancelled")
        Adapter.Clear("sess_2")

        _G.getSpecificPlayer = origGetPlayer
    end)

    T.test("free_text_nlu_kiss_and_hug_patterns", function()
        T.addPackagePaths()
        local Catalog = require("PNC/ConvoEngine/PNC_SemanticCatalog")
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        if Catalog and type(Catalog.EnsureLoaded) == "function" then
            Catalog.EnsureLoaded()
        end

        local kissInputs = { "let's kiss", "kiss me", "can i kiss you", "give me a kiss" }
        for i = 1, #kissInputs do
            local ir = Parser.Parse(kissInputs[i], { catalog = Catalog })
            T.truthy(ir, "parsed: " .. kissInputs[i])
            T.equal(ir.action, "SOCIAL_KISS", kissInputs[i] .. " -> SOCIAL_KISS (got " .. tostring(ir.action) .. ")")
        end

        local hugInputs = { "let's hug", "hug me", "give me a hug", "i need a hug" }
        for i = 1, #hugInputs do
            local ir = Parser.Parse(hugInputs[i], { catalog = Catalog })
            T.truthy(ir, "parsed: " .. hugInputs[i])
            T.equal(ir.action, "SOCIAL_HUG", hugInputs[i] .. " -> SOCIAL_HUG (got " .. tostring(ir.action) .. ")")
        end
    end)

    T.test("follow_seat_policy_dwell_watch_split_snap_out_and_dialogue", function()
        T.addPackagePaths()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local Policy = require("PNC/Tasking/Autonomy/PNC_FollowSeatPolicy")

        local ownerX, ownerY, ownerZ = 100.0, 100.0, 0
        local ownerMoving = true
        local ownerVehicle = nil
        local fakeOwner = {
            getUsername = function() return "leader" end,
            isDead = function() return false end,
            isMoving = function() return ownerMoving end,
            getVehicle = function() return ownerVehicle end,
            getX = function() return ownerX end,
            getY = function() return ownerY end,
            getZ = function() return ownerZ end,
        }
        local origGetPlayer = _G.getSpecificPlayer
        _G.getSpecificPlayer = function() return fakeOwner end

        local follower = {
            id = "npc_f1",
            alive = true,
            presenceState = "live",
            x = 101.0,
            y = 100.0,
            z = 0,
            ownerUsername = "leader",
            orderSpec = { kind = "follow" },
            needs = { fatigue = 0.60 },
            runtime = {},
        }

        -- 1. Blocked while owner is moving
        local okMove, reasonMove = Policy.CanFollowStartRelax(follower, 1000)
        T.equal(okMove, false)
        T.equal(reasonMove, "owner_moving")

        -- 2. Blocked during dwell window, then allowed after tired dwell + stagger
        ownerMoving = false
        local okDwell1, rDwell1 = Policy.CanFollowStartRelax(follower, 2000)
        T.equal(okDwell1, false)
        T.equal(rDwell1, "owner_dwell_pending")
        local okDwell2 = Policy.CanFollowStartRelax(follower, 7000)
        T.equal(okDwell2, true, "tired follower allowed to relax after dwell window")

        -- 3. Distance > 5.5 tiles snaps follower out immediately
        T.equal(Policy.ShouldSnapOutOfRelax(follower), false, "within 5.5 tiles stays seated")
        ownerX = 107.0 -- 6.0 tiles away
        local snapDist, snapDistReason = Policy.ShouldSnapOutOfRelax(follower)
        T.equal(snapDist, true, "owner > 5.5 tiles snaps follower out of relax")
        T.equal(snapDistReason, "follow_owner_moved_away")

        -- 4. Vehicle snaps follower out immediately
        ownerX = 101.5
        ownerVehicle = { fake = true }
        local snapVeh, snapVehReason = Policy.ShouldSnapOutOfRelax(follower)
        T.equal(snapVeh, true)
        T.equal(snapVehReason, "follow_owner_in_vehicle")
        ownerVehicle = nil

        -- 5. Floor change snaps follower out immediately
        ownerZ = 1
        local snapFloor, snapFloorReason = Policy.ShouldSnapOutOfRelax(follower)
        T.equal(snapFloor, true)
        T.equal(snapFloorReason, "follow_owner_floor_changed")
        ownerZ = 0

        -- 6. Seat object description + immersive Dialogue beat with {slot.item}
        local couchInfo = Policy.DescribeSeatObject("Living Room Couch")
        T.equal(couchInfo.label, "couch")
        T.equal(couchInfo.comfort, "comfortable")
        local benchInfo = Policy.DescribeSeatObject("Park Bench")
        T.equal(benchInfo.label, "bench")
        T.equal(benchInfo.comfort, "hard")

        Policy._lastSeatBeatAt = 0
        local emitted, line = Policy.EmitSeatBeat(follower, couchInfo, 50000)
        T.equal(emitted, true, "seat dialogue beat emitted")
        T.truthy(type(line) == "string" and string.find(string.lower(line), "couch", 1, true),
            "seat dialogue includes furniture name: " .. tostring(line))
        -- Squad cooldown suppresses immediate second bark
        local emitted2 = Policy.EmitSeatBeat(follower, benchInfo, 52000)
        T.equal(emitted2, false, "squad cooldown suppresses back-to-back seat barks")

        _G.getSpecificPlayer = origGetPlayer
    end)

    T.test("watchguard_orphan_recovery_debounce_feedback_and_blacklist", function()
        T.addPackagePaths()
        package.loaded["TimedActions/ISBaseTimedAction"] = package.loaded["TimedActions/ISBaseTimedAction"] or {}
        package.loaded["TimedActions/ISTimedActionQueue"] = package.loaded["TimedActions/ISTimedActionQueue"] or {}
        _G.ISBaseTimedAction = _G.ISBaseTimedAction or { derive = function() return {} end }
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local PlayerAnim = require("PsychopatzCore/Animation/PsychopatzPlayerAnimationController")
        require("PNC/Core/Pathing/PNC_LiveBodyControl")
        local LiveBodyControl = PNC.LiveBodyControl
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")
        local Policy = require("PNC/Tasking/Autonomy/PNC_FollowSeatPolicy")

        -- 1. Player AnimVar watchguard respects registered owner & clears orphans after grace
        local pVars = { PNC_AnimActive = "true", PNC_AnimStyle = "emo_happy" }
        local fakePlayer = {
            getVariableString = function(_, k) return tostring(pVars[k] or "") end,
            clearVariable = function(_, k) pVars[k] = nil end,
            setVariable = function(_, k, v) pVars[k] = v end,
        }
        local extOwned = true
        PlayerAnim.RegisterAnimVarOwner("test_watchguard_owner", function() return extOwned end)
        local cleared1, r1 = PlayerAnim.WatchguardCheck(1000, fakePlayer)
        T.equal(cleared1, false)
        T.equal(r1, "owned_externally")
        extOwned = false
        local cleared2, r2 = PlayerAnim.WatchguardCheck(2000, fakePlayer)
        T.equal(cleared2, false)
        T.equal(r2, "orphan_grace")
        local cleared3, r3 = PlayerAnim.WatchguardCheck(5000, fakePlayer)
        T.equal(cleared3, true, "orphaned player AnimVars cleared after grace")
        T.equal(r3, "watchguard_cleared_orphan_anim_vars")
        T.falsy(pVars.PNC_AnimActive)
        PlayerAnim.UnregisterAnimVarOwner("test_watchguard_owner")

        -- 2. NPC orphaned AnimVar watchguard respects owner & heals stuck NPC
        local nVars = { PNC_AnimActive = "true", PNC_AnimStyle = "social_kiss" }
        local nUseless, nCollidable = true, false
        local fakeNPC = {
            getVariableString = function(_, k) return tostring(nVars[k] or "") end,
            clearVariable = function(_, k) nVars[k] = nil end,
            setVariable = function(_, k, v) nVars[k] = v end,
            setUseless = function(_, v) nUseless = v == true end,
            setCollidable = function(_, v) nCollidable = v == true end,
            setSolid = function() end,
        }
        local rec = { id = "npc_wg_1", runtime = { choreographyOverride = { sessionId = "s1" } } }
        local nc1, nr1 = LiveBodyControl.SweepOrphanedAnimVars(fakeNPC, rec, 1000, false)
        T.equal(nc1, false)
        T.equal(nr1, "owned")
        rec.runtime.choreographyOverride = nil
        local nc2, nr2 = LiveBodyControl.SweepOrphanedAnimVars(fakeNPC, rec, 2000, false)
        T.equal(nc2, false)
        T.equal(nr2, "orphan_grace")
        local nc3, nr3 = LiveBodyControl.SweepOrphanedAnimVars(fakeNPC, rec, 5000, false)
        T.equal(nc3, true, "orphaned NPC AnimVars recovered")
        T.equal(nr3, "watchguard_cleared_orphan_npc_anim_vars")
        T.falsy(nVars.PNC_AnimActive)
        T.equal(nUseless, false, "NPC setUseless restored")
        T.equal(nCollidable, true, "NPC setCollidable restored")

        -- 3. Bridge failure feedback + overlapping start rejection
        Bridge.Reset()
        local systemNotices = {}
        local fakeView = {
            isVisible = function() return true end,
            setVisible = function() end,
            session = {
                append = function(_, msg) systemNotices[#systemNotices + 1] = msg end,
            },
        }
        local notified, msg = Bridge.NotifyFailure("blocked_space", {
            actorID = "npc_wg_1", view = fakeView, now = 10000,
        })
        T.equal(notified, true, "failure notice sent to visible chat session")
        T.truthy(type(msg) == "string" and #msg > 0)
        T.equal(#systemNotices, 1)
        -- Throttle suppresses duplicate notice within cooldown
        local notified2 = Bridge.NotifyFailure("blocked_space", {
            actorID = "npc_wg_1", view = fakeView, now = 10500,
        })
        T.equal(notified2, false, "duplicate failure notice throttled")
        Bridge.ActiveHandoff = { actorID = "npc_wg_1", startedAt = 10000 }
        local okOverlap, overlapReason = Bridge.Perform("npc_wg_1", fakeNPC, {
            choreographyEvent = "social_kiss",
        }, {
            channelMedium = "in_person",
            view = fakeView,
            startChoreography = function() return true end,
        })
        T.equal(okOverlap, false)
        T.equal(overlapReason, "scene_already_active")
        Bridge.Reset()

        -- 4. FollowSeatPolicy blacklist & wall/building reachability
        local fRec = { id = "npc_wg_2", runtime = {} }
        Policy.BlacklistSeat(fRec, 10.4, 20.8, 0, 10000)
        T.equal(Policy.IsSeatBlacklisted(fRec, 10.1, 20.2, 0, 20000), true, "seat blacklisted within 30s")
        T.equal(Policy.IsSeatBlacklisted(fRec, 10.1, 20.2, 0, 41000), false, "blacklist expires after 30s")

        local bldgA, bldgB = {}, {}
        local sqA = { getX = function() return 10 end, getY = function() return 20 end, getBuilding = function() return bldgA end, isBlockedTo = function() return false end }
        local sqB = { getX = function() return 11 end, getY = function() return 20 end, getBuilding = function() return bldgB end, isBlockedTo = function() return false end }
        local sqWall = { getX = function() return 11 end, getY = function() return 20 end, getBuilding = function() return bldgA end }
        sqA.isBlockedTo = function(_, other) return other == sqWall end
        local bodySqA = { getSquare = function() return sqA end }
        T.equal(Policy.IsSeatReachableFromBody(bodySqA, { object = { getSquare = function() return sqB end }, target = { x = 11, y = 20, z = 0 } }), false, "rejects cross-building seat")
        T.equal(Policy.IsSeatReachableFromBody(bodySqA, { object = { getSquare = function() return sqWall end }, target = { x = 11, y = 20, z = 0 } }), false, "rejects wall-blocked adjacent seat")

        -- 5. LiveBodyControl.ForceRecover clears stuck state unconditionally
        nVars.PNC_AnimActive = "true"
        nUseless, nCollidable = true, false
        rec.runtime.choreographyOverride = { sessionId = "s2" }
        local frOk, frReason = LiveBodyControl.ForceRecover(rec, fakeNPC, "test_unstick")
        T.equal(frOk, true)
        T.equal(frReason, "watchguard_force_recovered")
        T.falsy(nVars.PNC_AnimActive)
        T.equal(rec.runtime.choreographyOverride, nil)
        T.equal(nUseless, false)
        T.equal(nCollidable, true)

        -- 6. Post-scene kiss afterglow updates portrait resting mood to positive
        local moodSet = nil
        local afterglowView = {
            isVisible = function() return true end,
            setVisible = function() end,
            portrait = { setRestingMood = function(_, m) moodSet = m end },
        }
        Bridge.ActiveHandoff = {
            actorID = "npc_wg_1",
            eventName = "social_kiss",
            blueprintId = "social.kiss",
            view = afterglowView,
            startedAt = 10000,
        }
        Bridge.OnSessionFinished({ phase = "completed", blueprintId = "social.kiss" })
        T.equal(moodSet, "positive", "kiss completion sets positive resting mood")
        Bridge.Reset()

        -- 7. Rest-together dwell shortcut when owner is seated
        local origGetPlayer = _G.getSpecificPlayer
        _G.getSpecificPlayer = function()
            return {
                getUsername = function() return "leader" end,
                isDead = function() return false end,
                getVehicle = function() return nil end,
                isMoving = function() return false end,
                isSitOnGround = function() return true end,
                getX = function() return 100.0 end,
                getY = function() return 100.0 end,
                getZ = function() return 0 end,
            }
        end
        local rtFollower = { id = "npc_rt_1", alive = true, x = 101.0, y = 100.0, z = 0, orderSpec = { kind = "follow" }, runtime = {} }
        local ok0 = Policy.CanFollowStartRelax(rtFollower, 10000)
        T.equal(ok0, false, "dwell starts at t=10000")
        local ok1 = Policy.CanFollowStartRelax(rtFollower, 11500)
        T.equal(ok1, true, "seated owner shortens follower dwell to ~1s")

        -- 8. Unified mutual-exclusion: puppet-owned follower cannot start follow-seat
        rtFollower.runtime.choreographyOverride = { sessionId = "sess_lock" }
        if PNC.ActorControl and type(PNC.ActorControl.IsPuppetOwned) == "function" then
            local okLocked, lockReason = Policy.CanFollowStartRelax(rtFollower, 12000)
            T.equal(okLocked, false)
            T.equal(lockReason, "puppet_owned")
        end
        rtFollower.runtime.choreographyOverride = nil

        -- 9. VisualSync.HasActiveForBody reports tracked spectator bodies
        local VisualSync = require("PNC/Choreography/PNC_Choreography_Client_VisualSync")
        local specBody = { id = "spec_body" }
        VisualSync.Active = { s_spec = { actors = { a1 = { _body = specBody } } } }
        VisualSync.ActiveCount = 1
        T.equal(VisualSync.HasActiveForBody(specBody), true, "VisualSync tracks active spectator body")
        T.equal(VisualSync.HasActiveForBody({}), false, "VisualSync ignores untracked body")
        VisualSync.Reset()

        _G.getSpecificPlayer = origGetPlayer
    end)
end)

T.finish()
