-- Grounded metadata (display name, enemy type, room, POI, portal, count) for ally warnings.

PNC = PNC or {}
PNC.Perception = PNC.Perception or {}
PNC.Perception.Internal = PNC.Perception.Internal or {}

local Perception, Internal = PNC.Perception, PNC.Perception.Internal
local Core = PNC.Core

local function getLocationCallout()
    if PsychopatzCore and PsychopatzCore.LocationCallout then
        return PsychopatzCore.LocationCallout
    end
    local ok, mod = pcall(require, "PsychopatzCore/Spatial/PsychopatzLocationCallout")
    if ok and type(mod) == "table" then return mod end
    return nil
end

local function cleanText(v)
    if v == nil then return nil end
    local s = tostring(v):gsub("^%s+", ""):gsub("%s+$", "")
    return s ~= "" and s or nil
end

local CARDINAL_OFFSETS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function formatRoomLabel(raw)
    if not raw then return nil, false end
    local callout = getLocationCallout()
    if callout and type(callout.HumanizeRoomName) == "function" then
        local info = callout.HumanizeRoomName(raw)
        if info and info.label then return info.label, info.isPOI == true end
    end
    local lbl = raw
    local cs = PNC.ConvoEngine and PNC.ConvoEngine.CampSite
    if cs and cs.DisplayLabel then lbl = cs.DisplayLabel({ roomName = raw }) end
    if lbl == "room" or lbl == "other" or lbl == "unknown" then lbl = raw end
    return lbl, false
end

local function roomNameOfSquare(sq)
    local room = sq and sq.getRoom and sq:getRoom() or nil
    if not room then return nil, false, nil end
    local def = room.getRoomDef and room:getRoomDef() or nil
    local raw = cleanText((def and def.getName and def:getName()) or (room.getName and room.getName()))
    return raw, true, room
end

local function isThumpableBarricaded(thump)
    if not thump then return false end
    if type(thump.isBarricaded) == "function" then
        local ok, res = pcall(thump.isBarricaded, thump)
        if ok and res == true then return true end
    end
    if type(thump.getBarricadeOnSameSquare) == "function" then
        local ok, res = pcall(thump.getBarricadeOnSameSquare, thump)
        if ok and res ~= nil then return true end
    end
    if type(thump.getBarricadeOnOppositeSquare) == "function" then
        local ok, res = pcall(thump.getBarricadeOnOppositeSquare, thump)
        if ok and res ~= nil then return true end
    end
    return false
end

local function classifyThumpable(thump)
    if thump == nil then return nil, false, nil end
    local barricaded = isThumpableBarricaded(thump)
    local thumpSq = nil
    if type(thump.getSquare) == "function" then
        local okSq, sq = pcall(thump.getSquare, thump)
        if okSq then thumpSq = sq end
    end
    if type(instanceof) == "function" then
        local okB, isBar = pcall(instanceof, thump, "IsoBarricade")
        if okB and isBar == true then return "barricade", true, thumpSq end
        local okW, isWin = pcall(instanceof, thump, "IsoWindow")
        if okW and isWin == true then return "window", barricaded, thumpSq end
        local okWF, isWinF = pcall(instanceof, thump, "IsoWindowFrame")
        if okWF and isWinF == true then return "window", barricaded, thumpSq end
        local okD, isDoor = pcall(instanceof, thump, "IsoDoor")
        if okD and isDoor == true then return "door", barricaded, thumpSq end
        local okT, isThump = pcall(instanceof, thump, "IsoThumpable")
        if okT and isThump == true then
            if type(thump.isDoor) == "function" then
                local okTD, td = pcall(thump.isDoor, thump)
                if okTD and td == true then return "door", barricaded, thumpSq end
            end
            if type(thump.isWindow) == "function" then
                local okTW, tw = pcall(thump.isWindow, thump)
                if okTW and tw == true then return "window", barricaded, thumpSq end
            end
            if type(thump.isHoppable) == "function" then
                local okTH, th = pcall(thump.isHoppable, thump)
                if okTH and th == true then return "fence", barricaded, thumpSq end
            end
            return "wall", barricaded, thumpSq
        end
    end
    local cls = tostring(thump.getObjectName and thump:getObjectName() or thump.objectName or "")
    local low = string.lower(cls)
    if string.find(low, "barricade", 1, true) then return "barricade", true, thumpSq end
    if string.find(low, "window", 1, true) then return "window", barricaded, thumpSq end
    if string.find(low, "door", 1, true) then return "door", barricaded, thumpSq end
    if string.find(low, "fence", 1, true) then return "fence", barricaded, thumpSq end
    if string.find(low, "wall", 1, true) or string.find(low, "thumpable", 1, true) then
        return "wall", barricaded, thumpSq
    end
    return nil, barricaded, thumpSq
end

-- PZ Build 42 IsoMovingObject exposes getThumpTarget() (NOT getThumped()).
-- Retain getThumped fallback strictly for legacy test mocks.
local function detectThumpPortal(obj)
    if not obj then return nil, false, nil, nil end
    local thump = nil
    if type(obj.getThumpTarget) == "function" then
        local ok, res = pcall(obj.getThumpTarget, obj)
        if ok and res ~= nil then thump = res end
    end
    if thump == nil and type(obj.getThumped) == "function" then
        local ok, res = pcall(obj.getThumped, obj)
        if ok and res ~= nil then thump = res end
    end
    if thump == nil then return nil, false, nil, nil end
    local portal, barricaded, thumpSq = classifyThumpable(thump)
    return portal, barricaded, thumpSq, thump
end

Internal.ClassifyThumpable = classifyThumpable
Internal.DetectThumpPortal = detectThumpPortal

local function roomInfoAt(obj, x, y, z, hintRoom, hintBuilding, hintPortal, hintBarricaded)
    local cell = type(getCell) == "function" and getCell() or nil
    local sq = obj and obj.getCurrentSquare and obj:getCurrentSquare() or nil
    local fx, fy, fz = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0), math.floor(tonumber(z) or 0)
    if not sq and cell and cell.getGridSquare then
        sq = cell:getGridSquare(fx, fy, fz)
    end
    -- Detect door/window/barricade thumping for BOTH indoor and outdoor targets.
    local portal, barricaded, thumpSq, thumpObj = detectThumpPortal(obj)
    portal = cleanText(hintPortal) or portal
    if hintBarricaded == true then barricaded = true end

    local sqRaw, hasRoom, sqRoomObj = roomNameOfSquare(sq)
    local raw = cleanText(hintRoom) or sqRaw
    local roomObj = sqRoomObj
    local indoors = hasRoom and true or (sq ~= nil and false or nil)

    if not raw and thumpObj then
        local oppSq = nil
        if type(thumpObj.getOppositeSquare) == "function" then
            local okOpp, res = pcall(thumpObj.getOppositeSquare, thumpObj)
            if okOpp then oppSq = res end
        end
        local candSqs = { thumpSq, oppSq }
        for i = 1, 2 do
            local cRaw, cHas, cRoom = roomNameOfSquare(candSqs[i])
            if cHas and cRaw then
                raw, roomObj = cRaw, cRoom
                break
            end
        end
    end

    if not raw and cell and cell.getGridSquare then
        for i = 1, 4 do
            local off = CARDINAL_OFFSETS[i]
            local nsq = cell:getGridSquare(fx + off[1], fy + off[2], fz)
            local adjRaw, adjHas, adjRoom = roomNameOfSquare(nsq)
            if adjHas and adjRaw then
                raw, roomObj = adjRaw, adjRoom
                if not portal then portal = "outside" end
                break
            end
        end
    end

    local callout = getLocationCallout()
    if callout and type(callout.ResolveSpot) == "function" then
        local building = (roomObj and type(roomObj.getBuilding) == "function" and roomObj:getBuilding())
            or (sq and type(sq.getBuilding) == "function" and sq:getBuilding())
            or nil
        local spot = callout.ResolveSpot(x, y, z, {
            square = sq,
            roomName = raw,
            buildingName = cleanText(hintBuilding),
            building = building,
            portal = portal,
            isBarricaded = barricaded,
            isIndoors = indoors,
        })
        if type(spot) == "table" then
            return spot.roomLabel, spot.buildingLabel, spot.isRoomPOI == true, spot.isIndoors, portal, barricaded
        end
    end

    local rLabel, isPoi = formatRoomLabel(raw)
    return rLabel, cleanText(hintBuilding), isPoi == true, indoors, portal, barricaded
end

function Internal.ExtractThreatMeta(kind, spec, info, x, y, z)
    local obj, rec, res = info.object, info.record, info.resolved
    local dName, fName
    if kind == "npc" and rec then
        dName = cleanText(rec.name or rec.fullName)
        local fid = Internal.AllyWarningFactionIdOf and Internal.AllyWarningFactionIdOf(rec)
        local facs = PNC.Factions
        if fid and facs then
            local f = facs.GetFaction and facs.GetFaction(fid)
            fName = cleanText((facs.GetFactionName and facs.GetFactionName(fid))
                or (type(f) == "table" and f.name))
        end
    elseif kind == "player" then
        local pd = obj and obj.getDescriptor and obj:getDescriptor()
        dName = cleanText(spec.displayName)
            or cleanText(pd and pd.getForename and pd:getForename())
            or cleanText(info.username)
    elseif kind == "foreign_npc" then
        dName = cleanText(spec.displayName or (res and res.displayName) or spec.name or (res and res.name))
        if not dName and obj and obj.getDescriptor then
            local pd = obj:getDescriptor()
            dName = cleanText(pd and pd.getForename and pd:getForename())
        end
    end
    fName = fName or cleanText(spec.factionName or (res and res.factionName))
    local eType = "hostile"
    if info.semanticClass == "zombie" or kind == "zombie" then
        eType = "zombie"
    else
        local hint = string.lower(tostring(spec.provider or "") .. " "
            .. tostring(spec.threatClass or "") .. " "
            .. tostring(rec and (rec.factionID or rec.activeBehavior) or ""))
        if string.find(hint, "bandit", 1, true) then
            eType = "bandit"
        elseif string.find(hint, "raider", 1, true) or string.find(hint, "looter", 1, true) then
            eType = "raider"
        end
    end
    local rName, bName, isRoomPoi, indoors, rPortal, barricaded = roomInfoAt(
        obj, x, y, z,
        spec.roomName or (res and res.roomName),
        spec.buildingName or (res and res.buildingName),
        spec.roomPortal or (res and res.roomPortal),
        spec.isBarricaded == true or (res and res.isBarricaded == true)
    )
    local posture = nil
    if eType == "zombie" then
        local isCrawl = spec.isCrawler == true
            or (obj and obj.isCrawling and obj:isCrawling() == true)
            or (obj and obj.isProne and obj:isProne() == true)
        local isSprint = spec.isSprinter == true
            or (obj and obj.getSpeedType and tonumber(obj:getSpeedType()) == 1)
        posture = isCrawl and "crawler" or (isSprint and "sprinter" or nil)
    end
    return {
        displayName = dName,
        enemyType = eType,
        enemyPosture = posture,
        factionName = fName,
        roomName = rName,
        buildingName = bName,
        isRoomPOI = isRoomPoi == true,
        roomPortal = rPortal,
        isBarricaded = barricaded == true,
        isIndoors = indoors,
        enemyCount = math.max(1, math.floor(tonumber(spec.enemyCount or spec.count) or 1)),
    }
end

local function distSq(x1, y1, x2, y2)
    if Core and Core.DistanceSq then return Core.DistanceSq(x1, y1, x2, y2) end
    local dx, dy = (tonumber(x2) or 0) - (tonumber(x1) or 0), (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return dx * dx + dy * dy
end

function Internal.EstimateThreatCount(caller, desc, raw)
    local base = math.max(1, math.floor(tonumber(desc.enemyCount) or 1))
    if base > 1 then return base end
    local c, dx, dy, dz = 0, desc.x, desc.y, desc.z
    if desc.kind == "zombie" then
        local entries = caller.runtime and caller.runtime.perceptionFrame
            and caller.runtime.perceptionFrame.entries
        if type(entries) == "table" then
            for i = 1, #entries do
                local zb = entries[i].zombie
                if zb and (not zb.isDead or not zb:isDead()) and zb.getX and zb.getY then
                    if distSq(dx, dy, zb:getX(), zb:getY()) <= 100 then
                        c = c + 1
                        if c >= 25 then break end
                    end
                end
            end
        end
        return math.max(1, c)
    end
    local rels = PNC.Relationships
    if rels and rels.AreNPCsEnemies and type(raw) == "table" then
        local callerId = caller and caller.id ~= nil and tostring(caller.id) or ""
        local callerFac = caller and caller.factionID or nil
        for i = 1, #raw do
            local r = raw[i]
            if type(r) == "table" and r ~= caller and r.alive ~= false
                and (callerId == "" or tostring(r.id or "") ~= callerId)
                and (callerFac == nil or r.factionID ~= callerFac)
                and math.abs((tonumber(r.z) or 0) - dz) < 1
                and distSq(dx, dy, r.x or 0, r.y or 0) <= 64
                and rels.AreNPCsEnemies(caller, r, { ignoreAttackNPCPolicy = true })
            then
                c = c + 1
                if c >= 10 then break end
            end
        end
    end
    return math.max(1, c)
end

function Internal.FastTargetKey(t)
    local k = type(t) == "table" and tostring(t.kind or "") or ""
    if k == "zombie" and t.zombieId ~= nil then return "zombie:" .. tostring(t.zombieId)
    elseif k == "npc" and t.id ~= nil then return "npc:" .. tostring(t.id)
    elseif k == "player" then
        if t.onlineID ~= nil then return "player:" .. tostring(t.onlineID) end
        if t.username ~= nil and t.username ~= "" then return "player:" .. tostring(t.username) end
    elseif k == "foreign_npc" and t.provider ~= nil and (t.actorId or t.id) ~= nil then
        return "foreign_npc:" .. tostring(t.provider) .. ":" .. tostring(t.actorId or t.id)
    end
    return nil
end

return Perception
