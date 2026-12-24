-- Scannable ephemeral FM radio discovery & ambient static-filler seeder.
--
-- Replaces the retired 69.0 MHz Open World Band with standard FM-band ephemeral
-- signals published into PsychopatzCore.RadioEphemeralSignals so Radio OS Auto
-- Scan rewards Tracking skill with real voiced intel and atmospheric chatter.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Discovery = PNC.WorldDiscovery
local Internal = Discovery.Internal
local Types = PNC.WorldDiscoveryTypes

Discovery._lastEphemeralSeedAt = Discovery._lastEphemeralSeedAt or -100
Discovery.EPHEMERAL_SEED_INTERVAL_HOURS = 0.5

local function resolveEphemeralBus()
    local eph = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals or nil
    if eph then return eph end
    local ok, loaded = pcall(require, "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function selectPackLines(eventType, context)
    local radio = PsychopatzCore and PsychopatzCore.CustomRadio or nil
    local chan = PNC.RadioDiscoveryChannel
    if not radio or type(radio.SelectMessage) ~= "function" or not chan then
        return nil
    end
    local msg = radio.SelectMessage(chan.ID, eventType, context or {})
    if type(msg) ~= "table" or type(msg.lines) ~= "table" or #msg.lines == 0 then
        return nil
    end
    local out = {}
    for i = 1, #msg.lines do
        local ln = msg.lines[i]
        local txt = type(ln) == "table" and tostring(ln.text or "") or tostring(ln or "")
        if txt ~= "" then
            out[#out + 1] = {
                text = txt,
                speakerRole = type(ln) == "table" and ln.speakerRole or "primary",
            }
        end
    end
    return #out > 0 and out or nil
end

function Discovery.RefreshEphemeralBroadcasts(nowHours)
    local eph = resolveEphemeralBus()
    if not eph or type(eph.Publish) ~= "function" then return 0 end
    if not Discovery.RadioDiscoveryEnabled() then return 0 end
    local at = tonumber(nowHours) or Internal.WorldHour()
    if (at - (tonumber(Discovery._lastEphemeralSeedAt) or -100)) < Discovery.EPHEMERAL_SEED_INTERVAL_HOURS then
        return 0
    end
    Discovery._lastEphemeralSeedAt = at
    eph.PruneExpired(at)

    local seeded = 0
    -- 1. Seed up to 2 world-entity discovery chatter bursts (using existing voiced packs)
    local entities = Discovery.ListWorldEntities() or {}
    local entityCount = 0
    for i = 1, #entities do
        if entityCount >= 2 then break end
        local entity = entities[i]
        if type(entity) == "table" and entity.entityID and tonumber(entity.x) and tonumber(entity.y) then
            local sigID = "pnc:disc:" .. tostring(entity.kind or "group") .. ":" .. tostring(entity.entityID)
            if not eph.Get(sigID) then
                local ctx = Discovery.BuildRadioTemplateContext
                    and Discovery.BuildRadioTemplateContext(nil, entity, Types.PHASE_RUMORED)
                    or { kind = entity.kind, groupType = entity.groupType, location = "nearby" }
                local lines = selectPackLines("discovery", ctx)
                if lines then
                    local okPub = eph.Publish({
                        id = sigID,
                        ownerModID = "ProjectHoomans",
                        category = "discovery",
                        kind = tostring(entity.kind or "mobile_group"),
                        title = tostring(entity.groupType or entity.kind or "Survivor Signal"),
                        summary = lines[1].text,
                        lines = lines,
                        x = entity.x,
                        y = entity.y,
                        z = entity.z or 0,
                        priority = 60,
                        ttlHours = 3.0,
                        xpBase = 10,
                        consumeOnLock = true,
                        speakerNPCID = ctx and ctx.speakerNPCID or nil,
                        secondarySpeakerNPCID = ctx and ctx.secondarySpeakerNPCID or nil,
                        payload = {
                            kind = entity.kind,
                            entityID = entity.entityID,
                            groupType = entity.groupType,
                            identityIntroduced = ctx and ctx.identityIntroduced == true,
                            templateContext = ctx,
                        },
                    }, at)
                    if okPub then
                        entityCount = entityCount + 1
                        seeded = seeded + 1
                    end
                end
            else
                entityCount = entityCount + 1
            end
        end
    end

    -- 2. Seed up to 2 low-priority ambient static-filler chatter bursts
    if Discovery.RadioAmbientEnabled() then
        for slot = 1, 2 do
            local ambID = "pnc:ambient:filler:" .. tostring(slot)
            if not eph.Get(ambID) then
                local ctx = Discovery.BuildAmbientTemplateContext
                    and Discovery.BuildAmbientTemplateContext()
                    or { eventType = "ambient", ambientVariant = slot == 1 and "open_band" or "cross_talk" }
                local lines = selectPackLines("ambient", ctx)
                if lines then
                    local okPub = eph.Publish({
                        id = ambID,
                        ownerModID = "ProjectHoomans",
                        category = "ambient",
                        kind = "ambient",
                        title = "Open Band Chatter",
                        summary = lines[1].text,
                        lines = lines,
                        global = true,
                        priority = 20,
                        ttlHours = 1.5,
                        xpBase = 4,
                        consumeOnLock = true,
                    }, at)
                    if okPub then seeded = seeded + 1 end
                end
            end
        end
    end
    return seeded
end

local _ephBus = resolveEphemeralBus()
if _ephBus and type(_ephBus.RegisterServerInterceptListener) == "function"
    and not Discovery._ephemeralInterceptRegistered
then
    Discovery._ephemeralInterceptRegistered = true
    _ephBus.RegisterServerInterceptListener("projecthoomans.world_discovery", function(player, entry, args)
        if not player or type(entry) ~= "table" or entry.ownerModID ~= "ProjectHoomans" then
            return
        end
        local actionID = tostring(type(args) == "table" and args.actionID or "intercept")
        if actionID == "close" then return end
        if entry.category == "discovery" and type(entry.payload) == "table" then
            local kind = tostring(entry.payload.kind or "")
            local entityID = tostring(entry.payload.entityID or "")
            local record = Internal.PlayerRecord(player, true)
            if record and kind ~= "" and entityID ~= "" and record.entities and record.entities[kind] then
                local existing = record.entities[kind][entityID]
                local nextPhase = (actionID == "triangulate" or existing) and Types.PHASE_LOCATED
                    or Types.PHASE_RUMORED
                Discovery.SetPhase(player, kind, entityID, nextPhase, "radio")
                local bInternal = Discovery.RadioBroadcastsInternal
                if entry.payload.identityIntroduced == true
                    and bInternal and type(bInternal.PersistIntroduction) == "function"
                    and type(entry.payload.templateContext) == "table"
                then
                    pcall(bInternal.PersistIntroduction, player, entry.payload.templateContext)
                end
                if PNC.Network and type(PNC.Network.SendWorldDiscovery) == "function" then
                    PNC.Network.SendWorldDiscovery(player, Discovery.BuildSnapshot(player, {
                        ok = true,
                        reason = nextPhase == Types.PHASE_RUMORED and "signal_detected" or "signal_located",
                        entityID = entityID,
                        kind = kind,
                        phase = nextPhase,
                        groupType = entry.payload.groupType,
                        factionRevealed = entry.payload.identityIntroduced == true,
                        notificationID = "eph:" .. tostring(entry.id) .. ":" .. actionID,
                    }))
                end
            end
        end
    end)
end
