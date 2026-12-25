-- Extensible semantic context builder for NPC dialogue and environmental beats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local BC = PNC.ConvoEngine.BeatContext or {}
PNC.ConvoEngine.BeatContext = BC

BC.VERSION = 1

local providers = {}
local providerOrder = {}

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

function BC.RegisterProvider(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    if not providers[id] then providerOrder[#providerOrder + 1] = id end
    providers[id] = fn
    return true
end

function BC.UnregisterProvider(id)
    id = tostring(id or "")
    if not providers[id] then return false end
    providers[id] = nil
    for i = #providerOrder, 1, -1 do
        if providerOrder[i] == id then table.remove(providerOrder, i) end
    end
    return true
end

function BC.ListProviders()
    local out = {}
    for i = 1, #providerOrder do out[i] = providerOrder[i] end
    return out
end

local WeatherEnv = require "PNC/ConvoEngine/PNC_SemanticBeatContext_WeatherEnv"
local resetWeatherEnv = WeatherEnv.attach(BC, safeCall)

local function isRecordIndoors(sp)
    if type(sp) ~= "table" or type(getCell) ~= "function" then return false end
    local cell = getCell()
    if not cell or type(cell.getGridSquare) ~= "function" then return false end
    local sq = cell:getGridSquare(
        math.floor(tonumber(sp.x) or 0), math.floor(tonumber(sp.y) or 0), math.floor(tonumber(sp.z) or 0)
    )
    return sq ~= nil and sq.getRoom and sq:getRoom() ~= nil
end

local ROOM_KIND_PATTERNS = {
    { "pharmacy", "pharmacy" }, { "drugstore", "pharmacy" }, { "drug", "pharmacy" },
    { "medical", "clinic" }, { "clinic", "clinic" }, { "hospital", "clinic" },
    { "doctor", "clinic" }, { "dentist", "clinic" }, { "morgue", "clinic" }, { "vet", "clinic" },
    { "armory", "armory" }, { "gunstore", "armory" }, { "gun", "armory" }, { "ammo", "armory" }, { "shooting", "armory" },
    { "police", "police" }, { "sheriff", "police" }, { "detective", "police" }, { "interrogation", "police" },
    { "firestation", "firestation" }, { "firedept", "firestation" }, { "firestorage", "firestation" },
    { "military", "military" }, { "barracks", "military" }, { "bunker", "military" }, { "armystorage", "military" },
    { "prison", "prison" }, { "jail", "prison" }, { "cellblock", "prison" },
    { "library", "library" }, { "bookstore", "library" }, { "book", "library" }, { "study", "library" },
    { "school", "school" }, { "classroom", "school" }, { "cafeteria", "school" }, { "locker", "school" }, { "principal", "school" },
    { "restaurant", "restaurant" }, { "diner", "restaurant" }, { "spiffo", "restaurant" }, { "pizza", "restaurant" },
    { "burger", "restaurant" }, { "cafe", "restaurant" }, { "coffee", "restaurant" }, { "donut", "restaurant" },
    { "bakery", "bakery" }, { "butcher", "bakery" }, { "fishmarket", "bakery" },
    { "kitchen", "kitchen" }, { "pantry", "kitchen" }, { "dining", "kitchen" },
    { "bar", "bar" }, { "tavern", "bar" }, { "pub", "bar" }, { "liquor", "bar" }, { "nightclub", "bar" },
    { "church", "church" }, { "chapel", "church" }, { "funeral", "church" },
    { "grocery", "grocery" }, { "supermarket", "grocery" }, { "gigamart", "grocery" }, { "convenience", "grocery" }, { "market", "grocery" },
    { "hardware", "hardware" }, { "toolstore", "hardware" }, { "logging", "hardware" }, { "carpentry", "hardware" }, { "construction", "hardware" },
    { "clothing", "clothing" }, { "laundromat", "clothing" }, { "laundry", "clothing" }, { "tailor", "clothing" }, { "boutique", "clothing" },
    { "electronics", "electronics" }, { "radio", "electronics" }, { "video", "electronics" }, { "vhs", "electronics" }, { "music", "electronics" }, { "arcade", "electronics" },
    { "bank", "bank" }, { "vault", "bank" }, { "jewelry", "bank" }, { "pawn", "bank" },
    { "gasstation", "gasstation" }, { "gasstore", "gasstation" }, { "fossoil", "gasstation" }, { "fuel", "gasstation" },
    { "mechanic", "garage" }, { "autoshop", "garage" }, { "carrepair", "garage" }, { "garage", "garage" }, { "tire", "garage" },
    { "warehouse", "warehouse" }, { "factory", "warehouse" }, { "storage", "warehouse" }, { "industrial", "warehouse" }, { "shipping", "warehouse" },
    { "farm", "farm" }, { "barn", "farm" }, { "stable", "farm" }, { "greenhouse", "farm" }, { "shed", "farm" }, { "coop", "farm" },
    { "gym", "gym" }, { "fitness", "gym" }, { "bowling", "gym" }, { "cinema", "gym" }, { "theater", "gym" }, { "museum", "gym" },
    { "office", "office" }, { "postoffice", "office" }, { "courthouse", "office" }, { "newspaper", "office" }, { "lobby", "office" }, { "meeting", "office" },
    { "motel", "motel" }, { "hotel", "motel" }, { "dorm", "motel" }, { "apartment", "motel" },
    { "store", "store" }, { "shop", "store" }, { "mall", "store" }, { "camping", "store" }, { "hunting", "store" }, { "sport", "store" },
    { "livingroom", "house" }, { "bedroom", "house" }, { "bathroom", "house" }, { "basement", "house" }, { "attic", "house" }, { "hall", "house" },
}

function BC.GetActorRoomKind(actor)
    if type(actor) == "table" and type(actor.roomKind) == "string" and actor.roomKind ~= "" then
        return actor.roomKind
    end
    local rawName = nil
    if type(actor) == "table" and type(actor.roomName) == "string" and actor.roomName ~= "" then
        rawName = actor.roomName
    elseif type(actor) == "table" and type(getCell) == "function" then
        local cell = getCell()
        local sq = cell and type(cell.getGridSquare) == "function" and cell:getGridSquare(
            math.floor(tonumber(actor.x) or 0), math.floor(tonumber(actor.y) or 0), math.floor(tonumber(actor.z) or 0)
        ) or nil
        local room = sq and sq.getRoom and sq:getRoom() or nil
        if room and type(room.getName) == "function" then
            rawName = tostring(room:getName() or "")
        elseif room ~= nil then
            return "indoors"
        end
    elseif actor ~= nil and type(actor.getCurrentSquare) == "function" then
        local sq = safeCall(actor, "getCurrentSquare")
        local room = sq and sq.getRoom and sq:getRoom() or nil
        if room and type(room.getName) == "function" then
            rawName = tostring(room:getName() or "")
        elseif room ~= nil then
            return "indoors"
        end
    end
    if not rawName or rawName == "" then
        return BC.IsActorIndoors(actor) and "indoors" or "outside"
    end
    local lower = string.lower(rawName)
    for i = 1, #ROOM_KIND_PATTERNS do
        if string.find(lower, ROOM_KIND_PATTERNS[i][1], 1, true) then
            return ROOM_KIND_PATTERNS[i][2]
        end
    end
    return "indoors"
end

function BC.IsActorIndoors(actor)
    if type(actor) == "table" then
        if actor.isOutside ~= nil and type(actor.isOutside) == "function" then
            return safeCall(actor, "isOutside") == false
        end
        if actor.isIndoors ~= nil then
            return actor.isIndoors == true
        end
        if actor.isOutside ~= nil then
            return actor.isOutside == false
        end
        return isRecordIndoors(actor)
    end
    if actor ~= nil and type(actor.isOutside) == "function" then
        return safeCall(actor, "isOutside") == false
    end
    return false
end

-- Actor-agnostic group exposure snapshot: works for both player-led groups and
-- autonomous AI-controlled NPC squads (zero player dependency).
function BC.GetGroupExposure(group, env, now)
    now = tonumber(now) or (PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now())) or 0
    local members = type(group) == "table" and group.members or nil
    if type(members) ~= "table" or #members == 0 then
        return BC.GetPlayerExposure(nil, now)
    end

    -- Check if this group is following/owned by a live player; if so, blend
    -- player's Build 42 moodles/stats with the squad's indoor/outdoor state.
    local player = nil
    local common = PNC.BehaviorCommon
    for i = 1, #members do
        local m = members[i]
        local orderKind = tostring(m.orderSpec and m.orderSpec.kind or "")
        local following = orderKind == tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
            or (m.runtime and m.runtime.followOrderActive == true)
        if following and common and type(common.GetOwner) == "function" then
            local owner = common.GetOwner(m)
            if owner and safeCall(owner, "isDead") ~= true then
                player = owner
                break
            end
        end
    end

    if player ~= nil then
        local pe = BC.GetPlayerExposure(player, now)
        pe.isPlayerLed = true
        pe.followedPlayer = player
        return pe
    end

    -- Pure AI-controlled group: derive exposure directly from member squares,
    -- conditionStats/needs, and live world weather.
    local outsideCount = 0
    local maxWetness = 0
    local maxWetLevel = 0
    local maxHypo = 0
    local maxHyper = 0
    local anyCold = false
    for i = 1, #members do
        local m = members[i]
        if not BC.IsActorIndoors(m) then
            outsideCount = outsideCount + 1
        end
        local c = type(m.conditionStats) == "table" and m.conditionStats or nil
        if c then
            local w = tonumber(c.wetness) or 0
            if w > maxWetness then maxWetness = w end
            local wl = tonumber(c.wetLevel) or 0
            if wl > maxWetLevel then maxWetLevel = wl end
            local hy = tonumber(c.hypothermia) or 0
            if hy > maxHypo then maxHypo = hy end
            local ht = tonumber(c.hyperthermia) or 0
            if ht > maxHyper then maxHyper = ht end
            if c.hasCold == true then anyCold = true end
        end
    end

    local isOutside = outsideCount > 0
    local isRaining = env and env.isRaining == true
    local isColdWeather = env and (env.isCold == true or env.isSnowing == true or env.isBlizzard == true)
    local isHotWeather = env and env.isHot == true

    return {
        hasPlayer = false,
        isPlayerLed = false,
        isOutside = isOutside,
        wetLevel = maxWetLevel,
        wetness = maxWetness,
        hypoLevel = maxHypo,
        hyperLevel = maxHyper,
        windchillLevel = (isOutside and env and env.isWindy and isColdWeather) and 2 or 0,
        coldMoodleLevel = anyCold and 1 or 0,
        hasCold = anyCold,
        isSoakingWet = maxWetLevel >= 2 or maxWetness >= 35,
        isFreezing = maxHypo >= 2 or (isOutside and env and env.isBlizzard == true),
        isChilly = maxHypo >= 1 or (isOutside and isColdWeather),
        isOverheating = maxHyper >= 2,
        isHot = maxHyper >= 1 or (isOutside and isHotWeather),
        isRainingOutside = isOutside and isRaining,
    }
end

local ActorStats = require "PNC/ConvoEngine/PNC_SemanticBeatContext_ActorStats"
local resetActorStats = ActorStats.attach(BC)

BC.RegisterProvider("actor_stats", function(ctx, sp, _, opts)
    if type(sp) ~= "table" then return end
    ctx.actor = BC.ResolveActorStats(sp, opts, ctx.now)
end)

BC.RegisterProvider("environment_weather", function(ctx, sp)
    local w = BC.GetWorldWeather(ctx.now)
    local env = type(ctx.env) == "table" and ctx.env or {}
    for k, v in pairs(w) do env[k] = v end
    env.isIndoors = isRecordIndoors(sp)
    ctx.env = env
end)

BC.RegisterProvider("environment_utilities", function(ctx, speaker)
    local u = BC.GetWorldUtilities(ctx.now)
    local env = type(ctx.env) == "table" and ctx.env or {}
    for k, v in pairs(u) do env[k] = v end
    local roomKind = BC.GetActorRoomKind(speaker)
    env.roomKind = roomKind
    ctx.env = env
    if roomKind and roomKind ~= "outside" and roomKind ~= "indoors" then
        ctx.tokens["scene.room"] = roomKind
    end
end)

function BC.Build(speaker, addressee, opts)
    opts = type(opts) == "table" and opts or {}
    local now = tonumber(opts.now) or (PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now())) or 0
    local ctx = {
        now = now,
        speaker = speaker,
        addressee = addressee,
        opts = opts,
        actor = {},
        partner = {},
        relationship = {},
        env = {},
        tokens = {},
    }
    for i = 1, #providerOrder do
        local fn = providers[providerOrder[i]]
        if fn then pcall(fn, ctx, speaker, addressee, opts) end
    end
    return ctx
end

function BC.ResetRuntime()
    resetWeatherEnv()
    resetActorStats()
end

require "PNC/ConvoEngine/PNC_SemanticBeatContext_Pair"
require "PNC/ConvoEngine/PNC_SemanticBeatContext_MemoryWorld"

return BC
