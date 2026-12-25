-- Plant and campfire tile-hazard protection for managed live NPC bodies.

PNC = PNC or {}
PNC.LiveBodyControl = PNC.LiveBodyControl or {}
local LiveBodyControl = PNC.LiveBodyControl
local Core = PNC.Core
local ActorControl = PNC.ActorControl
local plantProtectionState = setmetatable({}, { __mode = "k" })
local campfireProtectionState = setmetatable({}, { __mode = "k" })

local function hasFarmingPlant(square)
    return square and square.hasFarmingPlant
        and square:hasFarmingPlant() == true
end

local function hasLitCampfire(square)
    local objects
    local count
    local i
    local obj
    if not square then
        return false
    end
    if square.hasLitCampfire and square:hasLitCampfire() == true then
        return true
    end
    objects = square.getObjects and square:getObjects() or nil
    count = objects and objects.size and objects:size() or 0
    for i = 0, count - 1 do
        obj = objects:get(i)
        if obj and obj.isCampfire and obj:isCampfire() == true then
            return true
        end
    end
    return false
end

local function isSquareBurning(square)
    local props
    if not square then
        return false
    end
    if square.isFire and square:isFire() == true then
        return true
    end
    props = square.getProperties and square:getProperties() or nil
    if props and props.has and IsoFlagType and IsoFlagType.burning then
        return props:has(IsoFlagType.burning) == true
    end
    return false
end

local function isZombieOnFire(zombie)
    return zombie and zombie.isOnFire and zombie:isOnFire() == true or false
end

local function extinguishZombie(zombie)
    if not zombie then return false end
    if zombie.StopBurning then
        zombie:StopBurning()
        return true
    end
    if zombie.setOnFire then
        zombie:setOnFire(false)
        return true
    end
    return false
end

local function relocateToSquare(zombie, square)
    local x
    local y
    local z
    if not zombie or not square then
        return false
    end
    x = square.getX and square:getX() or nil
    y = square.getY and square:getY() or nil
    z = square.getZ and square:getZ() or zombie:getZ()
    if x == nil or y == nil then
        return false
    end
    if zombie.setX then zombie:setX(x + 0.5) end
    if zombie.setY then zombie:setY(y + 0.5) end
    if zombie.setZ then zombie:setZ(z) end
    if zombie.setCurrent then zombie:setCurrent(square) end
    return true
end

local function findNearbyPlantFreeSquare(zombie, square)
    local cell
    local x
    local y
    local z
    local radius
    local dx
    local dy
    local candidate
    if not zombie or not square or not zombie.getCell
        or not square.getX or not square.getY
    then
        return nil
    end
    cell = zombie:getCell()
    if not cell or not cell.getGridSquare then
        return nil
    end
    x = square:getX()
    y = square:getY()
    z = square.getZ and square:getZ() or math.floor(zombie:getZ())
    for radius = 1, 4 do
        for dx = -radius, radius do
            for dy = -radius, radius do
                if math.abs(dx) == radius or math.abs(dy) == radius then
                    candidate = cell:getGridSquare(x + dx, y + dy, z)
                    if candidate and not hasFarmingPlant(candidate)
                        and not hasLitCampfire(candidate)
                        and not isSquareBurning(candidate)
                        and (not candidate.isFree or candidate:isFree(false))
                    then
                        return candidate
                    end
                end
            end
        end
    end
    return nil
end

local function setPlantProtectionState(zombie, state, square)
    if state then
        state.square = square
        state.x = zombie:getX()
        state.y = zombie:getY()
        state.z = zombie:getZ()
    else
        plantProtectionState[zombie] = {
            square = square,
            x = zombie:getX(),
            y = zombie:getY(),
            z = zombie:getZ(),
        }
    end
end

function LiveBodyControl.ProtectManagedPlant(zombie)
    local square
    local state
    local safeSquare
    local record
    if not zombie or not Core or not Core.IsManagedNPCBody
        or not Core.IsManagedNPCBody(zombie)
    then
        return false
    end
    record = PNC.Registry and PNC.Registry.FindRecordByZombie
        and PNC.Registry.FindRecordByZombie(zombie) or nil
    -- This earlier plant-recovery helper uses authoritative setX/setY/setZ.
    -- Puppet Opera must never be repositioned by it; its movement lease owns
    -- all scene placement and can abort/release if the target square is bad.
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return false
    end
    square = zombie.getSquare and zombie:getSquare() or nil
    if not square then
        return false
    end
    state = plantProtectionState[zombie]
    if not hasFarmingPlant(square) then
        setPlantProtectionState(zombie, state, square)
        return false
    end
    safeSquare = state and state.square or nil
    if not safeSquare or hasFarmingPlant(safeSquare) then
        safeSquare = findNearbyPlantFreeSquare(zombie, square)
    end
    if safeSquare and relocateToSquare(zombie, safeSquare) then
        setPlantProtectionState(zombie, state, safeSquare)
        return true
    end
    return false
end

local function setCampfireProtectionState(zombie, state, square, wasOnFire)
    if state then
        if square ~= nil then
            state.square = square
            state.x = zombie:getX()
            state.y = zombie:getY()
            state.z = zombie:getZ()
        end
        state.wasOnFireOutsideCampfire = wasOnFire == true
    else
        campfireProtectionState[zombie] = {
            square = square,
            x = zombie:getX(),
            y = zombie:getY(),
            z = zombie:getZ(),
            wasOnFireOutsideCampfire = wasOnFire == true,
        }
    end
end

function LiveBodyControl.ProtectManagedCampfire(zombie)
    local square
    local state
    local safeSquare
    local record
    local extinguished = false
    if not zombie or not Core or not Core.IsManagedNPCBody
        or not Core.IsManagedNPCBody(zombie)
    then
        return false
    end
    if zombie.setFireSpreadProbability then
        zombie:setFireSpreadProbability(0)
    end
    if zombie.setFireKillRate then
        zombie:setFireKillRate(0)
    end
    square = zombie.getSquare and zombie:getSquare() or nil
    if not square then
        return false
    end
    state = campfireProtectionState[zombie]
    if not hasLitCampfire(square) then
        local safeCandidate = (not isSquareBurning(square)
            and not hasFarmingPlant(square)) and square or nil
        setCampfireProtectionState(
            zombie,
            state,
            safeCandidate,
            isZombieOnFire(zombie)
        )
        return false
    end
    -- A lit campfire sets IsoFlagType.burning on its tile every tick, which
    -- makes IsoGameCharacter.FireCheck() ignite IsoZombie shells immediately.
    -- Extinguish campfire-only ignition while preserving fire caught elsewhere.
    if isZombieOnFire(zombie)
        and not (state and state.wasOnFireOutsideCampfire == true)
    then
        extinguished = extinguishZombie(zombie)
    end
    record = PNC.Registry and PNC.Registry.FindRecordByZombie
        and PNC.Registry.FindRecordByZombie(zombie) or nil
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return extinguished
    end
    safeSquare = state and state.square or nil
    if not safeSquare
        or hasLitCampfire(safeSquare)
        or isSquareBurning(safeSquare)
        or hasFarmingPlant(safeSquare)
    then
        safeSquare = findNearbyPlantFreeSquare(zombie, square)
    end
    if safeSquare and relocateToSquare(zombie, safeSquare) then
        setCampfireProtectionState(
            zombie,
            state,
            safeSquare,
            state and state.wasOnFireOutsideCampfire == true
        )
        return true
    end
    return extinguished
end
