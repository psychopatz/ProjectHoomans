-- Room-entry, darkness/lighting, day-cycle, quiet-moment, and territory state watchers.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Places = {}

local NOTABLE_ROOMS = {
    pharmacy = true,
    clinic = true,
    armory = true,
    police = true,
    firestation = true,
    military = true,
    prison = true,
    library = true,
    school = true,
    kitchen = true,
    restaurant = true,
    bakery = true,
    bar = true,
    church = true,
    grocery = true,
    hardware = true,
    clothing = true,
    electronics = true,
    bank = true,
    office = true,
    motel = true,
    garage = true,
    gasstation = true,
    warehouse = true,
    farm = true,
    gym = true,
    store = true,
    house = true,
}

local function resolveFollowedPlayer(ctx)
    local exp = ctx and ctx.exposure or nil
    if type(exp) == "table" and exp.followedPlayer ~= nil then
        return exp.followedPlayer
    end
    local members = ctx and ctx.group and ctx.group.members or nil
    if type(members) ~= "table" then return nil end
    local common = PNC and PNC.BehaviorCommon
    if not common or type(common.GetOwner) ~= "function" then return nil end
    local followOrder = tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
    for i = 1, #members do
        local m = members[i]
        local orderKind = tostring(m and m.orderSpec and m.orderSpec.kind or "")
        local following = orderKind == followOrder
            or (type(m and m.runtime) == "table" and m.runtime.followOrderActive == true)
        if following then
            local owner = common.GetOwner(m)
            if owner then return owner end
        end
    end
    return nil
end

local function rawRoomNameOfActor(actor)
    if type(actor) == "table" and type(actor.roomName) == "string" and actor.roomName ~= "" then
        return actor.roomName
    end
    local sq = nil
    if type(actor) == "table" and type(getCell) == "function" then
        local cell = getCell()
        sq = cell and type(cell.getGridSquare) == "function" and cell:getGridSquare(
            math.floor(tonumber(actor.x) or 0), math.floor(tonumber(actor.y) or 0), math.floor(tonumber(actor.z) or 0)
        ) or nil
    elseif actor ~= nil and type(actor.getCurrentSquare) == "function" then
        local ok, res = pcall(actor.getCurrentSquare, actor)
        if ok then sq = res end
    end
    local room = sq and sq.getRoom and sq:getRoom() or nil
    if not room then return nil end
    local def = room.getRoomDef and room:getRoomDef() or nil
    local raw = (def and def.getName and def:getName()) or (room.getName and room:getName())
    return (type(raw) == "string" and raw ~= "") and raw or nil
end

local function resolveDynamicRoomLabel(ctx)
    local callout = PsychopatzCore and PsychopatzCore.LocationCallout or nil
    if not callout then
        local ok, mod = pcall(require, "PsychopatzCore/Spatial/PsychopatzLocationCallout")
        if ok and type(mod) == "table" then callout = mod end
    end
    if not callout or type(callout.HumanizeRoomName) ~= "function" then return nil end
    local followed = resolveFollowedPlayer(ctx)
    local raw = (followed and rawRoomNameOfActor(followed)) or nil
    if not raw then
        local members = ctx.group and ctx.group.members or nil
        if type(members) == "table" and members[1] then
            raw = rawRoomNameOfActor(members[1])
        end
    end
    if not raw then return nil end
    local info = callout.HumanizeRoomName(raw)
    return info and info.withArticle or nil
end

local function sampleGroupRoom(ctx)
    local BC = PNC and PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if not BC or type(BC.GetActorRoomKind) ~= "function" then return "outside" end
    local followed = resolveFollowedPlayer(ctx)
    if followed ~= nil then
        local playerRoom = BC.GetActorRoomKind(followed)
        if NOTABLE_ROOMS[playerRoom] then
            return playerRoom
        end
    end
    local members = ctx.group and ctx.group.members or nil
    if type(members) == "table" and members[1] then
        return BC.GetActorRoomKind(members[1])
    end
    return "outside"
end

local function isGroupSquareLit(ctx)
    local util = ctx.util or {}
    if util.powerOn == true then return true end
    local followed = resolveFollowedPlayer(ctx)
    if followed ~= nil and type(followed.getCurrentSquare) == "function" then
        local okSq, sq = pcall(followed.getCurrentSquare, followed)
        if okSq and sq and type(sq.haveElectricity) == "function" then
            local okEl, elec = pcall(sq.haveElectricity, sq)
            if okEl and elec == true then return true end
        end
    end
    local members = ctx.group and ctx.group.members or nil
    local m = type(members) == "table" and members[1] or nil
    if type(m) == "table" and m.hasLight ~= nil then
        return m.hasLight == true
    end
    if type(m) == "table" and type(getCell) == "function" then
        local cell = getCell()
        local sq = cell and type(cell.getGridSquare) == "function" and cell:getGridSquare(
            math.floor(tonumber(m.x) or 0), math.floor(tonumber(m.y) or 0), math.floor(tonumber(m.z) or 0)
        ) or nil
        if sq and type(sq.haveElectricity) == "function" then
            local ok, elec = pcall(sq.haveElectricity, sq)
            if ok and elec == true then return true end
        end
    end
    return false
end

local function sampleGroupTerritory(ctx)
    local Perc = PNC and PNC.Perception
    if not Perc or type(Perc.ResolveTerritoryAt) ~= "function" then return nil end
    local members = ctx.group and ctx.group.members or nil
    local anchor = type(members) == "table" and members[1] or nil
    if type(anchor) ~= "table" then return nil end
    local fid = tostring(anchor.factionId or anchor.factionID or "")
    return Perc.ResolveTerritoryAt(anchor, nil, nil, fid)
end

function Places.Register(Beats)
    -- 11. Room-entry awareness (group-scoped, actor-agnostic)
    Beats.RegisterStateWatcher("environment.room_entered", {
        scope = "group",
        cadence = "fast",
        priority = 27,
        minActiveMs = 0,
        onsetCooldownMs = 180000,
        sample = function(ctx)
            local members = ctx.group and ctx.group.members or nil
            local m = type(members) == "table" and members[1] or nil
            if type(m) == "table" then
                if (type(m.fleeState) == "table" and m.fleeState.active == true)
                    or (m.health and m.health.state == "incapacitated")
                then
                    return false, nil, "fleeing_or_downed"
                end
            end
            local rk = sampleGroupRoom(ctx)
            if NOTABLE_ROOMS[rk] then
                return true, "room_" .. rk, "entered_" .. rk
            end
            if rk == "indoors" then
                local dynLabel = resolveDynamicRoomLabel(ctx)
                if dynLabel then
                    if type(m) == "table" then
                        m.runtime = type(m.runtime) == "table" and m.runtime or {}
                        m.runtime._dynamicRoomLabel = dynLabel
                    end
                    return true, "room_dynamic", "entered_dynamic:" .. dynLabel
                end
            end
            return false, nil, rk
        end,
        onset = {
            poolID = "semantic.world.room.notice",
            act = "REACT",
            replyAct = "AGREE",
            domain = "scavenging",
            channel = "world",
            topic = "supplies_check",
        },
    })

    -- 12. Indoors in unpowered darkness -> light/power restored (group-scoped, actor-agnostic)
    Beats.RegisterStateWatcher("exposure.darkness_lit", {
        scope = "group",
        cadence = "fast",
        priority = 30,
        minActiveMs = 10000,
        remediateWindowMs = 600000,
        onsetCooldownMs = 240000,
        remediateCooldownMs = 180000,
        sample = function(ctx)
            local exp = ctx.exposure or {}
            local env = ctx.env or {}
            local tod = tostring(env.timeOfDay or "day")
            local isDarkHours = tod == "night" or tod == "dusk"
            local indoors = exp.isOutside == false
            local lit = isGroupSquareLit(ctx)
            local darkIndoors = indoors and isDarkHours and not lit
            return darkIndoors, "dark_indoors", darkIndoors and "unpowered_dark" or "lit_or_outside"
        end,
        onset = {
            poolID = "semantic.world.darkness",
            rolePrefix = "dark_indoors",
            act = "WARN",
            replyAct = "AGREE",
            domain = "world",
            channel = "world",
            topic = "night_watch",
        },
        remediate = {
            poolID = "semantic.world.darkness",
            rolePrefix = "light_restored",
            act = "REACT",
            replyAct = "AGREE",
            domain = "world",
            channel = "world",
            topic = "night_watch",
            storyKind = "light_restored",
            storyTopic = "night_watch",
            storySalience = 54,
        },
    })

    -- 13. Dusk warning -> night survived at dawn (world-scoped)
    Beats.RegisterStateWatcher("world.night_survived", {
        scope = "world",
        priority = 28,
        minActiveMs = 15000,
        remediateWindowMs = 3600000,
        onsetCooldownMs = 600000,
        remediateCooldownMs = 600000,
        sample = function(ctx)
            local tod = tostring(ctx.env and ctx.env.timeOfDay or "day")
            local isNightOrDusk = tod == "dusk" or tod == "night"
            return isNightOrDusk, tod, isNightOrDusk and tod or "daylight"
        end,
        onset = {
            poolID = "semantic.world.daycycle",
            rolePrefix = "dusk_warning",
            act = "SUGGEST",
            replyAct = "AGREE",
            domain = "world",
            channel = "world",
            topic = "night_watch",
        },
        remediate = {
            poolID = "semantic.world.daycycle",
            rolePrefix = "dawn_survived",
            act = "REACT",
            replyAct = "AGREE",
            domain = "world",
            channel = "world",
            topic = "road_morale",
            storyKind = "night_survived",
            storyTopic = "night_watch",
            storySalience = 60,
        },
    })

    -- 14. Calm indoor dusk/night downtime reflection (group-scoped, actor-agnostic)
    Beats.RegisterStateWatcher("social.quiet_moment", {
        scope = "group",
        priority = 22,
        minActiveMs = 60000,
        onsetDelayMs = 60000,
        onsetCooldownMs = 600000,
        sample = function(ctx)
            local exp = ctx.exposure or {}
            local env = ctx.env or {}
            local tod = tostring(env.timeOfDay or "day")
            local calmEvening = (tod == "dusk" or tod == "night")
                and exp.isOutside == false
                and exp.isSoakingWet ~= true
                and exp.isFreezing ~= true
                and exp.isOverheating ~= true
            return calmEvening, "quiet_downtime", calmEvening and "calm_safehouse_evening" or "not_downtime"
        end,
        onset = {
            poolID = "semantic.world.quiet_moment",
            rolePrefix = "quiet_downtime",
            act = "CHAT",
            replyAct = "AGREE",
            domain = "social",
            channel = "social",
            topic = "road_morale",
            storyKind = "quiet_moment_shared",
            storyTopic = "road_morale",
            storySalience = 54,
        },
    })

    -- 15. Arriving at a player-owned or NPC base / territory (group-scoped, actor-agnostic)
    Beats.RegisterStateWatcher("territory.base_arrival", {
        scope = "group",
        priority = 34,
        minActiveMs = 0,
        onsetCooldownMs = 180000,
        sample = function(ctx)
            local t = sampleGroupTerritory(ctx)
            if t and t.relation then
                return true, t.relation, "entered_" .. tostring(t.relation)
            end
            return false, nil, "outside_territory"
        end,
        onset = {
            poolID = "semantic.world.territory.arrival",
            act = "REACT",
            replyAct = "AGREE",
            domain = "travel",
            channel = "world",
            topic = "road_morale",
            storyKind = "arrived_at_base",
            storyTopic = "road_morale",
            storySalience = 56,
        },
    })

    -- 16. Escaping / leaving hostile gang territory safely (group-scoped, actor-agnostic)
    Beats.RegisterStateWatcher("territory.hostile_escaped", {
        scope = "group",
        priority = 33,
        minActiveMs = 8000,
        remediateWindowMs = 600000,
        remediateCooldownMs = 180000,
        sample = function(ctx)
            local t = sampleGroupTerritory(ctx)
            local inHostile = t ~= nil and t.relation == "hostile_base"
            return inHostile, "hostile_base", inHostile and "in_hostile_turf" or "clear_of_hostile_turf"
        end,
        remediate = {
            poolID = "semantic.world.territory.arrival",
            rolePrefix = "left_hostile_base",
            act = "REACT",
            replyAct = "AGREE",
            domain = "travel",
            channel = "world",
            topic = "road_morale",
            storyKind = "escaped_hostile_turf",
            storyTopic = "road_morale",
            storySalience = 60,
        },
    })
end

return Places
