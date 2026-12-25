if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PNC = PNC or {}
PNC.BuildingService = PNC.BuildingService or {}
PNC.BuildingServiceInternal = PNC.BuildingServiceInternal or {}

local Service = PNC.BuildingService
local H = PNC.BuildingServiceInternal
local Catalog = PNC.BuildRecipeCatalog
local Repository = PNC.WorkRepository
local Definitions = PNC.WorkDefinitions

function H.BuilderFor(order)
    local live = order.workerId and PNC.Registry
        and PNC.Registry.GetLiveZombie
        and PNC.Registry.GetLiveZombie(order.workerId) or nil
    if live and type(live.isBuildCheat) == "function"
        and type(live.getPerkLevel) == "function"
    then return live end
    local onlineID = order.payload and order.payload.requesterOnlineID
    if onlineID and getPlayerByOnlineID then
        local ok, player = pcall(getPlayerByOnlineID, onlineID)
        if ok and player then return player end
    end
    if onlineID == nil and not PC_RuntimeRole.IsServer() and getSpecificPlayer then
        return getSpecificPlayer(0)
    end
    return nil
end

function H.PlayerNumberFor(builder)
    if builder and type(builder.getPlayerNum) == "function" then
        return tonumber(builder:getPlayerNum()) or 0
    end
    return 0
end

function H.FakeRecipeData(builder, descriptor)
    local recorded = ArrayList and ArrayList.new and ArrayList.new() or nil
    local seen = {}
    local inventory = builder and builder.getInventory
        and builder:getInventory() or nil
    local items = inventory and inventory.getItems
        and inventory:getItems() or nil
    if recorded and items and items.size and items.get then
        for _, requirement in ipairs(descriptor.requirements or {}) do
            local needed = math.max(1, math.floor(
                tonumber(requirement.amount) or 1))
            for index = 0, items:size() - 1 do
                if needed <= 0 then break end
                local item = items:get(index)
                local fullType = item and item.getFullType
                    and tostring(item:getFullType()) or ""
                local matches = false
                for _, candidate in ipairs(requirement.itemTypes or {}) do
                    if fullType == tostring(candidate) then
                        matches = true; break
                    end
                end
                if matches and not seen[item] then
                    seen[item] = true
                    recorded:add(item)
                    needed = needed - 1
                end
            end
        end
    end
    return {
        luaCallOnCreate = function() end,
        processDestroyAndUsedItems = function() end,
        getAllRecordedConsumedItems = function() return recorded end,
        getAllConsumedItems = function() return recorded end,
        getAllInputItems = function() return recorded end,
        getRecipe = function() return descriptor.nativeRecipe end,
    }
end

function H.SquareAt(x, y, z)
    local cell = type(_G and _G.getCell) == "function" and _G.getCell() or nil
    if not cell and IsoWorld and IsoWorld.instance then
        cell = IsoWorld.instance.currentCell
    end
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil, false
    end
    return cell:getGridSquare(math.floor(tonumber(x) or 0),
        math.floor(tonumber(y) or 0), math.floor(tonumber(z) or 0)), true
end

function H.HasPlacementConflict(square, blueprint)
    if not square then return false end
    if type(H.ConflictCheckOverride) == "function" then
        return H.ConflictCheckOverride(square, blueprint) == true
    end
    if type(square.isSolid) == "function" and square:isSolid() == true then
        return true
    end
    if type(square.isSolidTrans) == "function" and square:isSolidTrans() == true then
        return true
    end
    return false
end

---Dedicated-MP-safe server-authoritative spawn that does NOT require
---requesterOnlineID or getSpecificPlayer(0).
function H.ServerSpawnDirect(square, blueprint, descriptor)
    if not square or type(blueprint) ~= "table" then
        return false, "BUILD_CHUNK_LOADING"
    end
    if type(H.ServerSpawnOverride) == "function" then
        local ok, reason = H.ServerSpawnOverride(square, blueprint, descriptor)
        return ok == true, reason
    end
    local sprite = tostring(blueprint.sprite or (descriptor and descriptor.sprite) or "")
    local cell = type(_G and _G.getCell) == "function" and _G.getCell() or nil
    if IsoThumpable and type(IsoThumpable.new) == "function" and sprite ~= "" then
        local ok, obj = pcall(IsoThumpable.new, cell, square, sprite,
            blueprint.north == true, {})
        if ok and obj then
            if type(obj.setName) == "function" and blueprint.objectInfoName then
                obj:setName(tostring(blueprint.objectInfoName))
            end
            if type(square.AddSpecialObject) == "function" then
                square:AddSpecialObject(obj)
            elseif type(square.AddTileObject) == "function" then
                square:AddTileObject(obj)
            end
            if type(obj.transmitCompleteItemToClients) == "function" then
                obj:transmitCompleteItemToClients()
            end
            if type(square.RecalcProperties) == "function" then
                square:RecalcProperties()
            end
            return true, "BUILD_OBJECT_SPAWNED"
        end
    end
    return false, "BUILD_ENGINE_UNAVAILABLE"
end

function H.Place(order)
    local payload = order.payload or {}
    local blueprint = payload.blueprint or {}
    if payload.placed == true then return true end
    local descriptor = Catalog and Catalog.Get
        and Catalog.Get(blueprint.objectInfoName) or nil
    local base = PNC.BaseService and PNC.BaseService.Get
        and PNC.BaseService.Get(order.baseId) or nil
    if base and H.TargetValid and not H.TargetValid(base, blueprint, descriptor) then
        return false, "BUILD_TARGET_OUTSIDE_BASE"
    end
    local square, hasCell = H.SquareAt(blueprint.x, blueprint.y, blueprint.z)
    if hasCell and not square then
        return false, "BUILD_CHUNK_LOADING"
    end
    if square and H.HasPlacementConflict(square, blueprint) then
        return false, "BUILD_TILE_CONFLICT"
    end
    local info = descriptor and descriptor.nativeObjectInfo or nil
    local builder = H.BuilderFor(order)
    if info and builder then
        if not ISBuildIsoEntity then
            pcall(require, "BuildingObjects/ISBuildIsoEntity")
        end
        if ISBuildIsoEntity then
            local data = H.FakeRecipeData(builder, descriptor)
            local logic = {
                startCraftAction = function() end,
                performCurrentRecipe = function() return true end,
                getRecipeDataInProgress = function() return data end,
                getRecipeData = function() return data end,
                getAllConsumedItems = function() return nil end,
            }
            local ok, cursor = pcall(ISBuildIsoEntity.new, ISBuildIsoEntity,
                builder, info, blueprint.nSprite or 1, nil, logic)
            if ok and cursor then
                cursor.character = builder
                if cursor.player == nil or cursor.player == false then
                    cursor.player = H.PlayerNumberFor(builder)
                end
                cursor.modData = {}
                cursor.updateModData = function() end
                cursor.blockBuild = false
                cursor.nSprite = blueprint.nSprite or 1
                cursor:getSprite()
                local created, result = pcall(cursor.create, cursor, blueprint.x,
                    blueprint.y, blueprint.z, blueprint.north == true, blueprint.sprite)
                if created and result ~= false then
                    payload.placed = true
                    Repository.MarkDirty()
                    return true
                end
            end
        end
    end
    -- Dedicated MP / headless server fallback: spawn directly on loaded square
    -- without requiring requesterOnlineID or getSpecificPlayer(0).
    local spawned, spawnReason = H.ServerSpawnDirect(square, blueprint, descriptor)
    if not spawned then
        return false, spawnReason or "BUILD_PLACEMENT_FAILED"
    end
    payload.placed = true
    Repository.MarkDirty()
    return true
end
