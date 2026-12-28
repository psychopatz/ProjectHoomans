if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Service = PNC.NightCampService
local I = Service.Internal
local SquareRules = I.SquareRules
local CAMP_RING_OFFSETS, BUILD_STAND_OFFSETS = I.CAMP_RING_OFFSETS, I.BUILD_STAND_OFFSETS
local nowMs, currentTimeOfDay, worldAgeHours, squareKey, groupKeyFor, isWalkableSpot, isOutdoorCampfireSquare, getSquare =
    I.nowMs, I.currentTimeOfDay, I.worldAgeHours, I.squareKey, I.groupKeyFor, I.isWalkableSpot, I.isOutdoorCampfireSquare, I.getSquare
local findExistingCampfireNear, spawnTemporaryCampfire, sceneIdForCampRole, makeFloorSleepCandidate, pickIndoorRoomFloorSpot =
    I.findExistingCampfireNear, I.spawnTemporaryCampfire, I.sceneIdForCampRole, I.makeFloorSleepCandidate, I.pickIndoorRoomFloorSpot

local function pickCampRole(groupCamp, record)
    local npcId = tostring(record and record.id or "")
    if not groupCamp or npcId == "" then return "sleeper" end
    if groupCamp.sentryNpcId == npcId then return "sentry" end
    -- Multi-member outdoor camps designate 1 awake sentry; solo campers sleep.
    local memberCount = 0
    for _ in pairs(groupCamp.members) do
        memberCount = memberCount + 1
    end
    if memberCount >= 1 and groupCamp.sentryNpcId == nil then
        groupCamp.sentryNpcId = npcId
        return "sentry"
    end
    return "sleeper"
end

local function assignCircleSlot(groupCamp, npcId, cell)
    groupCamp.slots = groupCamp.slots or {}
    local existingIdx = groupCamp.slots[npcId]
    if existingIdx then
        local e = CAMP_RING_OFFSETS[existingIdx]
        if e then
            local sq = getSquare(cell, groupCamp.fireX + e[1], groupCamp.fireY + e[2], groupCamp.fireZ)
            if isWalkableSpot(sq) then
                return groupCamp.fireX + e[1], groupCamp.fireY + e[2], groupCamp.fireZ, e[3]
            end
        end
    end
    local used = {}
    for id, idx in pairs(groupCamp.slots) do
        if id ~= npcId and groupCamp.members[id] then
            used[idx] = true
        end
    end
    for i = 1, #CAMP_RING_OFFSETS do
        if not used[i] then
            local e = CAMP_RING_OFFSETS[i]
            local sx = groupCamp.fireX + e[1]
            local sy = groupCamp.fireY + e[2]
            local sq = getSquare(cell, sx, sy, groupCamp.fireZ)
            if isWalkableSpot(sq) then
                groupCamp.slots[npcId] = i
                return sx, sy, groupCamp.fireZ, e[3]
            end
        end
    end
    for i = 1, #CAMP_RING_OFFSETS do
        local e = CAMP_RING_OFFSETS[i]
        local sx = groupCamp.fireX + e[1]
        local sy = groupCamp.fireY + e[2]
        local sq = getSquare(cell, sx, sy, groupCamp.fireZ)
        if isWalkableSpot(sq) then
            groupCamp.slots[npcId] = i
            return sx, sy, groupCamp.fireZ, e[3]
        end
    end
    return nil
end

local function findBuildStandSpot(groupCamp, cell)
    for i = 1, #BUILD_STAND_OFFSETS do
        local e = BUILD_STAND_OFFSETS[i]
        local sx = groupCamp.fireX + e[1]
        local sy = groupCamp.fireY + e[2]
        local sq = getSquare(cell, sx, sy, groupCamp.fireZ)
        if isWalkableSpot(sq) then
            return sx, sy, groupCamp.fireZ, e[3]
        end
    end
    return assignCircleSlot(groupCamp, groupCamp.builderNpcId or "builder", cell)
end

local function collectLiveGroupRecords(groupCamp, excludeNpcId)
    local out = {}
    local reg = PNC.Registry
    if not groupCamp or not reg or type(reg.Get) ~= "function" then
        return out
    end
    for id in pairs(groupCamp.members or {}) do
        if id ~= excludeNpcId then
            local rec = reg.Get(id)
            if rec and rec.alive ~= false
                and (rec.presenceState == nil or rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live"))
            then
                out[#out + 1] = rec
            end
        end
    end
    return out
end

local function findNearbyPlayer(x, y, z, radius)
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return nil, nil end
    local maxDistSq = (tonumber(radius) or Service.PLAYER_INTERACT_RADIUS) ^ 2
    local bestPlayer, bestName, bestDistSq = nil, nil, maxDistSq
    core.ForEachPlayer(function(p)
        if not p then return end
        local px = p.getX and tonumber(p:getX())
        local py = p.getY and tonumber(p:getY())
        local pz = p.getZ and tonumber(p:getZ()) or 0
        if not px or not py or math.abs(pz - (tonumber(z) or 0)) >= 1 then return end
        local dx, dy = px - x, py - y
        local dSq = dx * dx + dy * dy
        if dSq <= bestDistSq then
            bestDistSq = dSq
            bestPlayer = p
            local desc = p.getDescriptor and p:getDescriptor() or nil
            bestName = (desc and desc.getForename and desc:getForename())
                or (p.getDisplayName and p:getDisplayName())
                or (p.getUsername and p:getUsername())
                or "friend"
        end
    end)
    return bestPlayer, bestName
end

function Service.CommitTemporaryCampfire(groupCamp, at)
    if type(groupCamp) ~= "table" then return nil end
    if groupCamp.fireBuilt == true then
        return Service.TempCampfires[groupCamp.fireKey]
    end
    local cell = type(getCell) == "function" and getCell() or nil
    local sq = cell and getSquare(cell, groupCamp.fireX, groupCamp.fireY, groupCamp.fireZ) or nil
    if not sq then return nil end
    local fireEntry = spawnTemporaryCampfire(sq, groupCamp.groupKey, groupCamp.expiresAt, at)
    if not fireEntry then return nil end
    for id in pairs(groupCamp.members or {}) do
        fireEntry.members[id] = true
    end
    groupCamp.fireBuilt = true
    groupCamp.buildPhase = "built"
    groupCamp.fireKey = fireEntry.key
    return fireEntry
end

local function isRaining()
    local weatherSvc = PNC and PNC.WeatherDressingService or nil
    if weatherSvc and type(weatherSvc.IsRaining) == "function" then
        return weatherSvc.IsRaining() == true
    end
    if PsychopatzCore and PsychopatzCore.Environment
        and type(PsychopatzCore.Environment.Get) == "function"
    then
        local snap = PsychopatzCore.Environment.Get(false)
        return (snap and tonumber(snap.rainIntensity) or 0) >= 0.25
    end
    if type(getClimateManager) == "function" then
        local cm = getClimateManager()
        local intensity = cm and cm.getRainIntensity
            and tonumber(cm:getRainIntensity()) or 0
        return intensity >= 0.25
    end
    return false
end

local function findOutdoorCampfireSquare(cell, ox, oy, oz)
    for r = 1, 4 do
        for dx = -r, r do
            for dy = -r, r do
                if math.abs(dx) == r or math.abs(dy) == r then
                    local sq = getSquare(cell, ox + dx, oy + dy, oz)
                    if isOutdoorCampfireSquare(sq) then
                        return sq
                    end
                end
            end
        end
    end
    local center = getSquare(cell, ox, oy, oz)
    if isOutdoorCampfireSquare(center) then
        return center
    end
    return nil
end

local function resolveOutdoorCampCandidate(record, zombie, cell, plan, at)
    local tod = plan and plan.timeOfDay or currentTimeOfDay()
    if not Service.IsNightTime(tod) then
        return nil
    end
    -- Do not build or sleep around an outdoor campfire in the rain.
    if isRaining() then
        return nil
    end
    local ox = math.floor(zombie:getX())
    local oy = math.floor(zombie:getY())
    local oz = math.floor(zombie:getZ())
    local gKey = groupKeyFor(record)
    local groupCamp = Service.GroupCamps[gKey]
    local npcId = tostring(record.id or "")
    local isCurfew = Service.IsSleepCurfew(tod)

    if not groupCamp then
        local existingFireSq = findExistingCampfireNear(cell, ox, oy, oz, 5)
        local fireSq = existingFireSq
        if not fireSq then
            fireSq = findOutdoorCampfireSquare(cell, ox, oy, oz)
        end
        if not fireSq then return nil end
        local fx, fy, fz = fireSq:getX(), fireSq:getY(), fireSq:getZ()
        local fKey = squareKey(fx, fy, fz)
        groupCamp = {
            groupKey = gKey,
            fireKey = fKey,
            fireX = fx,
            fireY = fy,
            fireZ = fz,
            fireBuilt = existingFireSq ~= nil,
            buildPhase = existingFireSq ~= nil and "built" or "pending",
            builderNpcId = existingFireSq == nil and npcId or nil,
            buildStartedAt = nil,
            buildFinishAt = nil,
            buildBeatFired = false,
            phase = isCurfew and "night_watch" or "evening_fireside",
            watchBeatFired = false,
            nextStoryAt = nowMs(at) + 12000,
            nextPlayerBeatAt = nowMs(at) + 15000,
            storyIndex = 0,
            sentryNpcId = nil,
            members = {},
            slots = {},
            expiresAt = tonumber(plan and plan.wakeAt) or (worldAgeHours() + 8),
        }
        Service.GroupCamps[gKey] = groupCamp
        if existingFireSq ~= nil then
            spawnTemporaryCampfire(existingFireSq, gKey, groupCamp.expiresAt, at)
        end
    end

    groupCamp.members[npcId] = true
    local fireEntry = Service.TempCampfires[groupCamp.fireKey]
    if fireEntry then
        fireEntry.members[npcId] = true
    end

    -- While the campfire is not yet built, the designated builder goes to the
    -- adjacent build spot to perform the LootLow build ritual + dialogue beats,
    -- while other group members gather in the radius-2 circle facing the spot.
    -- If a previous builder was interrupted/released before finishing, hand off
    -- builder ownership to the next live member so the campfire still gets built.
    if groupCamp.fireBuilt ~= true and groupCamp.builderNpcId == nil then
        groupCamp.builderNpcId = npcId
        groupCamp.buildPhase = "pending"
    end
    if groupCamp.fireBuilt ~= true and groupCamp.builderNpcId == npcId then
        local bx, by, bz, bFacing = findBuildStandSpot(groupCamp, cell)
        if not bx then return nil end
        return makeFloorSleepCandidate(
            record, bx, by, bz, bFacing, "builder", groupCamp.fireKey)
    end

    local role
    if isCurfew then
        role = pickCampRole(groupCamp, record)
    else
        role = "fireside"
    end
    local sx, sy, sz, facing = assignCircleSlot(groupCamp, npcId, cell)
    if not sx then return nil end
    return makeFloorSleepCandidate(
        record, sx, sy, sz, facing, role, groupCamp.fireKey)
end

local function switchMemberScene(record, zombie, state, newRole, cell)
    local npcId = tostring(record.id or "")
    local gKey = groupKeyFor(record)
    local groupCamp = Service.GroupCamps[gKey]
    local newSceneId = sceneIdForCampRole(newRole)
    state.campRole = newRole
    state.sceneId = newSceneId
    if state.resource then
        state.resource.campRole = newRole
    end
    if groupCamp and cell then
        local sx, sy, sz, facing = assignCircleSlot(groupCamp, npcId, cell)
        if sx then
            state.target = { x = sx + 0.5, y = sy + 0.5, z = sz }
            state.x, state.y, state.z = state.target.x, state.target.y, state.target.z
            state.sleepFacing = facing or state.sleepFacing or "S"
            state.arrivalSettled = false
            state.positioned = false
        end
    end
    local scenes = PNC.AnimationScenes
    if scenes and scenes.Stop and record.runtime and record.runtime.animationScene then
        pcall(scenes.Stop, record, zombie, "night_camp_phase_transition")
    end
    return true
end

function Service.TickCampMember(record, zombie, state, at, timeOfDayOverride)
    if not record or not zombie or type(state) ~= "table" then return false end
    if not state.tempCampfireKey then return false end
    local gKey = groupKeyFor(record)
    local groupCamp = Service.GroupCamps[gKey]
    if not groupCamp then return false end
    local now = nowMs(at)
    local npcId = tostring(record.id or "")
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    local cell = type(getCell) == "function" and getCell() or nil
    local tod = currentTimeOfDay(timeOfDayOverride)
    local isCurfew = Service.IsSleepCurfew(tod)

    -- 1. Live campfire build ritual: builder plays LootLow while build dialogue beats play,
    -- then spawns & lights the campfire and moves to their radius-2 circle seat.
    if groupCamp.fireBuilt ~= true and state.campRole == "builder" then
        if groupCamp.buildPhase == "pending" then
            groupCamp.buildPhase = "building"
            groupCamp.buildStartedAt = now
            groupCamp.buildFinishAt = now + Service.CAMPFIRE_BUILD_DURATION_MS
            if not groupCamp.buildBeatFired and beats and type(beats.Emit) == "function" then
                groupCamp.buildBeatFired = true
                local helpers = collectLiveGroupRecords(groupCamp, npcId)
                beats.Emit("night_camp.build_start", {
                    builder = record,
                    helpers = helpers,
                    campKey = groupCamp.fireKey,
                    now = now,
                }, now)
            end
        end
        if groupCamp.buildPhase == "building"
            and now >= (tonumber(groupCamp.buildFinishAt) or 0)
        then
            Service.CommitTemporaryCampfire(groupCamp, now)
            local nextRole = isCurfew and pickCampRole(groupCamp, record) or "fireside"
            switchMemberScene(record, zombie, state, nextRole, cell)
            return true
        end
        return false
    end

    if groupCamp.fireBuilt ~= true then
        return false
    end

    -- 2. At 11:00 PM (curfew), transition evening fireside circle into 1 lookout + sleepers.
    if isCurfew then
        if groupCamp.phase ~= "night_watch" then
            groupCamp.phase = "night_watch"
            local desiredRole = pickCampRole(groupCamp, record)
            if not groupCamp.watchBeatFired and beats and type(beats.Emit) == "function" then
                groupCamp.watchBeatFired = true
                local sentryRec = (groupCamp.sentryNpcId == npcId) and record
                    or (PNC.Registry and PNC.Registry.Get and groupCamp.sentryNpcId and PNC.Registry.Get(groupCamp.sentryNpcId))
                    or record
                local others = collectLiveGroupRecords(groupCamp, sentryRec.id)
                beats.Emit("night_camp.watch_handoff", {
                    sentry = sentryRec,
                    sleeper = others[1],
                    campKey = groupCamp.fireKey,
                    now = now,
                }, now)
            end
            if state.campRole == "fireside" then
                switchMemberScene(record, zombie, state, desiredRole, cell)
                return true
            end
        elseif state.campRole == "fireside" then
            local desiredRole = pickCampRole(groupCamp, record)
            switchMemberScene(record, zombie, state, desiredRole, cell)
            return true
        end

        -- Night-watch lookout interacting with a nearby player.
        if state.campRole == "sentry"
            and now >= (tonumber(groupCamp.nextPlayerBeatAt) or 0)
            and beats and type(beats.Emit) == "function"
        then
            local player, playerName = findNearbyPlayer(
                groupCamp.fireX + 0.5, groupCamp.fireY + 0.5, groupCamp.fireZ,
                Service.PLAYER_INTERACT_RADIUS)
            if player then
                groupCamp.nextPlayerBeatAt = now + Service.PLAYER_INTERACT_INTERVAL_MS
                beats.Emit("night_camp.lookout_player", {
                    sentry = record,
                    playerName = playerName,
                    campKey = groupCamp.fireKey,
                    now = now,
                }, now)
            end
        end
        return false
    end

    -- 3. Evening fireside circle (19:00..22:59): stories & player invite beats.
    if beats and type(beats.Emit) == "function" then
        if now >= (tonumber(groupCamp.nextPlayerBeatAt) or 0) then
            local player, playerName = findNearbyPlayer(
                groupCamp.fireX + 0.5, groupCamp.fireY + 0.5, groupCamp.fireZ,
                Service.PLAYER_INTERACT_RADIUS)
            if player then
                groupCamp.nextPlayerBeatAt = now + Service.PLAYER_INTERACT_INTERVAL_MS
                beats.Emit("night_camp.player_invite", {
                    speaker = record,
                    playerName = playerName,
                    campKey = groupCamp.fireKey,
                    now = now,
                }, now)
                return false
            end
        end
        if now >= (tonumber(groupCamp.nextStoryAt) or 0) then
            local others = collectLiveGroupRecords(groupCamp, npcId)
            if #others >= 1 then
                groupCamp.nextStoryAt = now + Service.STORY_INTERVAL_MS
                groupCamp.storyIndex = (tonumber(groupCamp.storyIndex) or 0) + 1
                beats.Emit("night_camp.story", {
                    speaker = record,
                    partner = others[1],
                    third = others[2],
                    campKey = groupCamp.fireKey,
                    now = now,
                }, now)
            end
        end
    end
    return false
end

---Unified entry point for non-colonist night sleep/camping (bed -> bedroom -> outdoor campfire).
function Service.ResolveNightCandidate(record, zombie, plan, at)
    if not record or not zombie then return nil end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or not cell.getGridSquare then return nil end
    local ox = math.floor(zombie:getX())
    local oy = math.floor(zombie:getY())
    local oz = math.floor(zombie:getZ())
    local currentSq = getSquare(cell, ox, oy, oz)
    local building = currentSq and currentSq.getBuilding and currentSq:getBuilding() or nil
    local roamAmbient = PNC.AutonomyExecutors and PNC.AutonomyExecutors.RoamAmbient or nil

    -- 1. If indoors (or near a real bed/sofa), prefer real beds/sofas first.
    if roamAmbient and type(roamAmbient.FindSleepSurface) == "function" then
        local surface = roamAmbient.FindSleepSurface(zombie)
        if surface then return surface end
    end

    -- 2. If inside a building without a bed in immediate reach, prefer bedrooms.
    if building then
        return pickIndoorRoomFloorSpot(record, cell, building, oz, at)
    end

    -- 3. Outdoors at night: establish/join a temporary campfire with 1 awake sentry.
    if currentSq and (not currentSq.isOutside or currentSq:isOutside() == true) then
        return resolveOutdoorCampCandidate(record, zombie, cell, plan, at)
    end
    return nil
end
