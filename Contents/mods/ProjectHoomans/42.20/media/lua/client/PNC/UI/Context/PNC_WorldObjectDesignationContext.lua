-- Right-click context menu entry for RimWorld-style sleepable object
-- assignment inside an owned Base Zone. Opens PNC.BedAssignmentModal.
require "ISUI/ISContextMenu"

local SquareRules = require "PsychopatzCore/World/PsychopatzSquareRules"

PNC = PNC or {}
PNC.WorldObjectDesignationContext = PNC.WorldObjectDesignationContext or {}

local Context = PNC.WorldObjectDesignationContext

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    return value and value ~= "" and value ~= key and value or fallback
end

local function readVanillaBedType(object, kind)
    if object and type(object.getProperties) == "function" then
        local props = object:getProperties()
        if props and type(props.get) == "function" then
            local val = props:get("BedType")
            if val ~= nil and tostring(val) ~= "" then return tostring(val) end
        elseif props and type(props.Val) == "function" then
            local val = props:Val("BedType")
            if val ~= nil and tostring(val) ~= "" then return tostring(val) end
        end
    end
    return kind == "sofa" and "badBed" or "averageBed"
end

local function sleepableKey(square, object)
    if not square or not object or not SquareRules
        or type(SquareRules.ClassifySleepSurface) ~= "function"
        or type(SquareRules.DescribeSleepSurface) ~= "function"
    then
        return nil
    end
    local kind = SquareRules.ClassifySleepSurface(object)
    if kind ~= "bed" and kind ~= "sofa" then return nil end
    local desc = SquareRules.DescribeSleepSurface(square, object)
    if not desc then return nil end
    local x = tonumber(desc.x) or square:getX()
    local y = tonumber(desc.y) or square:getY()
    local z = tonumber(desc.z) or square:getZ() or 0
    local key = tostring(kind) .. ":"
        .. tostring(math.floor(x * 2 + 0.5)) .. ":"
        .. tostring(math.floor(y * 2 + 0.5)) .. ":"
        .. tostring(math.floor(z))
    return key, kind, desc, readVanillaBedType(object, kind)
end

local function findSleepable(worldObjects, square)
    local seen = {}
    for _, obj in ipairs(worldObjects or {}) do
        if obj and not seen[obj] then
            seen[obj] = true
            local sq = obj.getSquare and obj:getSquare() or square
            local key, kind, desc, bedType = sleepableKey(sq, obj)
            if key then return key, kind, desc, sq, bedType end
        end
    end
    if square and square.getObjects then
        local objs = square:getObjects()
        if objs and objs.size and objs.get then
            for i = 0, objs:size() - 1 do
                local obj = objs:get(i)
                if obj and not seen[obj] then
                    local key, kind, desc, bedType = sleepableKey(square, obj)
                    if key then return key, kind, desc, square, bedType end
                end
            end
        end
    end
    return nil
end

local function collectFootprintTiles(desc, objSquare)
    local tiles = {}
    local obj = type(desc) == "table" and desc.object or nil
    if obj and type(obj.hasSpriteGrid) == "function" and obj:hasSpriteGrid() == true
        and type(obj.getSpriteGridObjectsIncludingSelf) == "function"
        and type(ArrayList) == "table" and type(ArrayList.new) == "function"
    then
        local parts = ArrayList.new()
        obj:getSpriteGridObjectsIncludingSelf(parts)
        local seen = {}
        for i = 0, parts:size() - 1 do
            local part = parts:get(i)
            local psq = part and part.getSquare and part:getSquare() or nil
            if psq and psq.getX and psq.getY then
                local px, py, pz = psq:getX(), psq:getY(), psq.getZ and psq:getZ() or 0
                local k = tostring(px) .. ":" .. tostring(py) .. ":" .. tostring(pz)
                if not seen[k] then
                    seen[k] = true
                    tiles[#tiles + 1] = { x = px, y = py, z = pz }
                end
            end
        end
        if #tiles > 0 then return tiles end
    end

    local ox = objSquare and objSquare.getX and objSquare:getX() or nil
    local oy = objSquare and objSquare.getY and objSquare:getY() or nil
    local oz = objSquare and objSquare.getZ and objSquare:getZ() or 0
    if not ox or not oy then return tiles end

    if type(desc) == "table" and tonumber(desc.gridX) and tonumber(desc.gridY) then
        local baseX = math.floor(ox) - math.floor(tonumber(desc.gridX))
        local baseY = math.floor(oy) - math.floor(tonumber(desc.gridY))
        local gw = math.max(1, math.floor(tonumber(desc.gridWidth) or 1))
        local gh = math.max(1, math.floor(tonumber(desc.gridHeight) or 1))
        local gz = math.floor(tonumber(desc.z) or oz or 0)
        for dx = 0, gw - 1 do
            for dy = 0, gh - 1 do
                tiles[#tiles + 1] = { x = baseX + dx, y = baseY + dy, z = gz }
            end
        end
    else
        tiles[#tiles + 1] = { x = math.floor(ox), y = math.floor(oy), z = math.floor(oz) }
    end
    return tiles
end

local function openBedModal(bedContext)
    local modal = PNC.BedAssignmentModal
        or require "PNC/UI/SettlementManagement/PNC_BedAssignmentModal"
    if modal and type(modal.Open) == "function" then
        modal.Open(bedContext)
    end
end

function Context.Add(context, worldObjects, square)
    if not context then return false end
    local mgmt = PNC.ColonyManagementContext
    if not mgmt or type(mgmt.GetOwnedSettlement) ~= "function" then
        return false
    end
    local settlement = mgmt.GetOwnedSettlement()
    if not settlement then return false end

    local key, kind, desc, objSquare, bedType = findSleepable(worldObjects, square)
    if not key or not objSquare then return false end

    local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
    local baseRegion = settlement.geometry and (settlement.geometry.region or settlement.geometry) or nil
    if not baseRegion then return false end
    local footprintTiles = collectFootprintTiles(desc, objSquare)
    if #footprintTiles == 0 then return false end
    for i = 1, #footprintTiles do
        local ft = footprintTiles[i]
        if not GridRegion.containsPoint(baseRegion, ft.x, ft.y, ft.z) then
            return false
        end
    end

    local designations = settlement.objectDesignations or {}
    local current = designations[key]
    local role = current and tostring(current.role or "bedroom") or "bedroom"
    local ownerNpcId = current and current.ownerNpcId or nil
    local ownerName = current and current.ownerName or nil

    local statusLabel
    if role == "hospital" then
        statusLabel = tr("UI_PNC_BedAssign_StatusHospital", "Hospital")
    elseif ownerNpcId then
        statusLabel = tr("UI_PNC_BedAssign_StatusOwned", "Bedroom: ")
            .. tostring(ownerName or ownerNpcId)
    else
        statusLabel = tr("UI_PNC_BedAssign_StatusCommunal", "Communal")
    end

    context:addOption(
        tr("UI_PNC_BedAssign_Root", "Bed Assignment")
            .. " [" .. statusLabel .. "]",
        {
            settlement = settlement,
            resourceKey = key,
            kind = kind,
            bedType = bedType,
            x = objSquare:getX(),
            y = objSquare:getY(),
            z = objSquare:getZ() or 0,
            footprintTiles = footprintTiles,
        },
        openBedModal
    )
    return true
end

local function onFillWorldObjectContextMenu(_, context, worldObjects, test)
    if test or not context then return end
    local square = PNC.NPCSelection and PNC.NPCSelection.GetWorldSquare
        and PNC.NPCSelection.GetWorldSquare(worldObjects) or nil
    Context.Add(context, worldObjects, square)
end

if Context.eventsInstalled ~= true then
    if Events and Events.OnFillWorldObjectContextMenu then
        Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)
    end
    Context.eventsInstalled = true
end

return Context
