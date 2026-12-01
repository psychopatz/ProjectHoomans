-- Build 42.20 NPC presentation palette implementation.
PNC = PNC or {}
PNC.NPCTypePalette = PNC.NPCTypePalette or {}

local Palette = PNC.NPCTypePalette

Palette.COLORS = Palette.COLORS or {
    colonist = { r = 0.08, g = 0.42, b = 0.16 },
    follower = { r = 0.15, g = 0.90, b = 0.25 },
    dead = { r = 0.55, g = 0.55, b = 0.55 },
    deadColonist = { r = 0.55, g = 0.55, b = 0.55 },
    neutral = { r = 0.95, g = 0.75, b = 0.20 },
    hostile = { r = 1.00, g = 0.25, b = 0.20 },
}

local function firstValue(...)
    local index
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if value ~= nil and tostring(value) ~= "" then
            return value
        end
    end
    return nil
end

local function entryFacts(entry)
    entry = type(entry) == "table" and entry or {}
    local snapshot = type(entry.snapshot) == "table" and entry.snapshot or {}
    local record = type(entry.record) == "table" and entry.record or {}
    local orderSpec = type(record.orderSpec) == "table"
        and record.orderSpec or {}
    local corpseState = PNC.Const
        and PNC.Const.PRESENCE_CORPSE
    local verifier = PNC.Identity
        and PNC.Identity.Verifier or nil
    local tacticalClass = string.lower(tostring(firstValue(
        entry.tacticalClass,
        snapshot.tacticalClass,
        record.tacticalClass,
        "neutral"
    )))
    local function ownedByLocalPlayer()
        local localPlayer = type(getPlayer) == "function" and getPlayer() or nil
        if not localPlayer then return true end
        if verifier and type(verifier.IsOwnedByPlayer) == "function" then
            return verifier.IsOwnedByPlayer(entry, localPlayer) == true
        end
        local ownerUser = firstValue(entry.ownerUsername, snapshot.ownerUsername, record.ownerUsername)
        if ownerUser ~= nil and localPlayer.getUsername then
            return tostring(ownerUser) == tostring(localPlayer:getUsername() or "")
        end
        return true
    end

    local isMultiplayer = (type(isClient) == "function" and isClient() == true)
        or (type(isServer) == "function" and isServer() == true)
    local factionName = string.lower(tostring(firstValue(
        entry.faction,
        snapshot.faction,
        record.faction,
        ""
    )))
    local rawColonist = verifier
        and verifier.IsColonyOwnedNPC
        and verifier.IsColonyOwnedNPC(entry)
        or factionName == "colonist"
        or tacticalClass == "colonist"
        or entry.colonyOwned == true
        or entry.recruited == true
        or snapshot.colonyOwned == true
        or snapshot.recruited == true
        or record.colonyOwned == true
        or record.recruited == true
    local colonist = rawColonist and (not isMultiplayer or ownedByLocalPlayer())
    local deathMarker = entry.deathMarker == true
        or snapshot.deathMarker == true
        or record.deathMarker == true
        or entry.alive == false
        or snapshot.alive == false
        or record.alive == false
        or corpseState ~= nil and (
            entry.presenceState == corpseState
            or snapshot.presenceState == corpseState
            or record.presenceState == corpseState
        )
    local function localPlayerMatchesKeys(keys)
        if type(keys) ~= "table" then return false end
        if keys["*"] == true then return true end
        local localPlayer = type(getPlayer) == "function" and getPlayer() or nil
        if not localPlayer then
            if type(getSpecificPlayer) == "function" then
                local okP, p = pcall(getSpecificPlayer, 0)
                if okP then localPlayer = p end
            end
        end
        if not localPlayer then return false end
        if PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
            local pKey = PNC.PlayerCharacters.GetEntityKey(localPlayer)
            if pKey and keys[tostring(pKey)] == true then return true end
        end
        if type(localPlayer.getUsername) == "function" then
            local okU, uname = pcall(localPlayer.getUsername, localPlayer)
            if okU and uname and tostring(uname) ~= "" then
                local u = tostring(uname)
                if keys[u] == true or keys["user:" .. u] == true then return true end
            end
        end
        if type(localPlayer.getOnlineID) == "function" then
            local okO, oid = pcall(localPlayer.getOnlineID, localPlayer)
            if okO and oid ~= nil and keys["oid:" .. tostring(oid)] == true then
                return true
            end
        end
        return false
    end

    local function hostilityTableMatches(h)
        if type(h) ~= "table" then return false end
        if h.attackPlayers == true then return true end
        local mode = string.lower(tostring(h.mode or ""))
        if mode == "hostile" or mode == "faction_war" then return true end
        if type(h.hostilePlayerKeys) == "table" and localPlayerMatchesKeys(h.hostilePlayerKeys) then
            return true
        end
        return false
    end

    local hostileToViewer = entry.hostileToPlayer == true
        or snapshot.hostileToPlayer == true
        or tacticalClass == "hostile"
        or hostilityTableMatches(entry.hostility)
        or hostilityTableMatches(snapshot.hostility)
        or hostilityTableMatches(record.hostility)

    local orderKind = string.lower(tostring(firstValue(
        entry.orderKind,
        snapshot.orderKind,
        orderSpec.kind,
        ""
    )))
    return tacticalClass, colonist, deathMarker, orderKind, hostileToViewer
end

function Palette.ResolveType(entry)
    local tacticalClass, colonist, deathMarker, orderKind, hostileToViewer = entryFacts(entry)
    if deathMarker then
        return colonist and "deadColonist" or "dead"
    end
    if colonist
        and orderKind
            == string.lower(tostring(
                PNC.Const and PNC.Const.ORDER_FOLLOW or "follow"
            ))
    then
        return "follower"
    end
    if colonist then return "colonist" end
    if hostileToViewer then return "hostile" end
    if Palette.COLORS[tacticalClass] then return tacticalClass end
    return "neutral"
end

function Palette.Get(typeID)
    return Palette.COLORS[tostring(typeID or "")]
        or Palette.COLORS.neutral
end

function Palette.Resolve(entry)
    return Palette.Get(Palette.ResolveType(entry))
end

function Palette.BuildConversationTheme(entry)
    local typeID = Palette.ResolveType(entry)
    local color = Palette.Get(typeID)
    return {
        id = typeID,
        accent = {
            r = color.r,
            g = color.g,
            b = color.b,
        },
    }
end

return Palette
