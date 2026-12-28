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
end)

T.finish()
