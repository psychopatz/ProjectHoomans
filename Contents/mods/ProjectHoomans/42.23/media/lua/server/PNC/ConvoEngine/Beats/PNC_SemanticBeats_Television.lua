-- Unified TV, Radio, AEBS, VHS, and CD broadcast reaction beats (E7A).
-- ZERO duplicate WorldKnowledge.Publish: Core BroadcastDigest publishes the single
-- flyweight broadcast fact; this module subscribes PH 3D TV commentary and pushes
-- personality-scaled PAD impulses onto nearby listening NPCs via PNC.SpatialIndex
-- with caller-owned outBuffer. Kahlua2-safe Lua 5.1; <= 270 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local CoreDigest = require "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest"
require "PNC/ConvoEngine/Beats/PNC_BroadcastClassifier"
local MediaXP = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_MediaXP"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local Classifier = PNC.ConvoEngine.BroadcastClassifier
local Dir = PNC.ConvoEngine.ConversationDirector
MediaXP.attach(Beats, Classifier)

local BROADCAST_PAD_RADIUS = 14
local _padNearbyScratch = {}

if Dir and type(Dir.RegisterTopicPolicy) == "function" then
    Dir.RegisterTopicPolicy("broadcast_aebs_urgent", {
        tier = 3, urgency = 86, salience = 88, saturationWindowMs = 55000, silenceThreshold = 25,
    })
    Dir.RegisterTopicPolicy("broadcast_news", {
        tier = 2, urgency = 52, salience = 76, saturationWindowMs = 65000, silenceThreshold = 34,
    })
    Dir.RegisterTopicPolicy("broadcast_ambient", {
        tier = 1, urgency = 36, salience = 68, saturationWindowMs = 80000, silenceThreshold = 36,
    })
end

local THEME_ROLES = {
    aebs_air_activity   = { open = "aebs_air_activity_open",   reply = "aebs_air_activity_reply",   chime = "aebs_air_activity_chime",   wrap = "aebs_air_activity_wrap",   act = "WARN" },
    aebs_power_warning  = { open = "aebs_power_warning_open",  reply = "aebs_power_warning_reply",  chime = "aebs_power_warning_chime",  wrap = "aebs_power_warning_wrap",  act = "WARN" },
    aebs_weather_warning= { open = "aebs_weather_warning_open",reply = "aebs_weather_warning_reply",chime = "aebs_weather_warning_chime",wrap = "aebs_weather_warning_wrap",act = "INFORM" },
    military_comms      = { open = "military_comms_open",      reply = "military_comms_reply",      chime = "military_comms_chime",      wrap = "military_comms_wrap",      act = "REACT" },
    survivor_radio      = { open = "survivor_radio_open",      reply = "survivor_radio_reply",      chime = "survivor_radio_chime",      wrap = "survivor_radio_wrap",      act = "REACT" },
    news_outbreak       = { open = "news_outbreak_open",       reply = "news_outbreak_reply",       chime = "news_outbreak_chime",       wrap = "news_outbreak_wrap",       act = "REACT" },
    news_general        = { open = "news_general_open",        reply = "news_general_reply",        chime = "news_general_chime",        wrap = "news_general_wrap",        act = "CHAT" },
    skill_show          = { open = "tv_watching_life_and_living_open", reply = "tv_watching_life_and_living_reply", chime = "tv_watching_life_and_living_chime", wrap = "tv_watching_life_and_living_wrap", act = "CHAT" },
    home_vhs            = { open = "home_vhs_open",            reply = "home_vhs_reply",            chime = "home_vhs_chime",            wrap = "home_vhs_wrap",            act = "CHAT" },
    music_radio         = { open = "music_radio_open",         reply = "music_radio_reply",         chime = "music_radio_chime",         wrap = "music_radio_wrap",         act = "CHAT" },
    entertainment_tv    = { open = "tv_watching_show_open",    reply = "tv_watching_show_reply",    chime = "tv_watching_show_chime",    wrap = "tv_watching_show_wrap",    act = "CHAT" },
}

function Beats.RegisterBroadcastTheme(theme, spec)
    theme = tostring(theme or "")
    if theme == "" or type(spec) ~= "table" then return false end
    THEME_ROLES[theme] = {
        open = tostring(spec.open or (theme .. "_open")),
        reply = tostring(spec.reply or (theme .. "_reply")),
        chime = tostring(spec.chime or (theme .. "_chime")),
        wrap = tostring(spec.wrap or (theme .. "_wrap")),
        act = tostring(spec.act or "CHAT"),
    }
    return true
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

local function getDeviceData(obj) return obj and safeCall(obj, "getDeviceData") or nil end

local function isTelevision(obj, dd)
    if not obj then return false end
    if dd and safeCall(dd, "getIsTelevision") == true then return true end
    if type(instanceof) == "function" and instanceof(obj, "IsoTelevision") == true then return true end
    return type(obj) == "table" and obj.isTelevision == true
end

local function isMediaDevice(obj, dd)
    if not obj then return false end
    if isTelevision(obj, dd) or dd ~= nil then return true end
    return type(obj) == "table" and (obj.isRadio == true or obj.isEmergencyBroadcast == true or obj.isMediaDevice == true)
end

local function buildTelevisionPlan(anchor, partner, openRole, replyRole, fam, refPrefix, showName, poolID, extra)
    if type(Beats.BuildWorldThread) ~= "function" then return nil end
    extra = type(extra) == "table" and extra or {}
    local tokens = extra.tokens or (showName and { ["slot.show.name"] = showName, ["show.name"] = showName } or nil)
    return Beats.BuildWorldThread(anchor, partner, {
        refPrefix = refPrefix, family = fam,
        poolID = poolID or (extra.isBroadcast == true and "semantic.world.media.broadcast" or "semantic.world.object.notice"),
        eventType = "world_television_beat", domain = "world", channel = "world",
        topic = tostring(extra.topic or "television"),
        openAct = tostring(extra.openAct or "CHAT"),
        replyAct = "CHAT", chimeAct = "CHAT", wrapAct = "CHAT",
        openRole = openRole, replyRole = partner and replyRole or nil,
        chimeRole = extra.third and extra.chimeRole or nil,
        wrapRole = extra.fourth and extra.wrapRole or nil,
        third = extra.third, fourth = extra.fourth,
        priority = tonumber(extra.priority) or 28,
        delayMs = 1100, chimeDelayMs = 2400, wrapDelayMs = 3700,
        tokens = tokens,
    })
end

-- Subscribe to Core's BroadcastDigest to push personality-scaled PAD impulses
-- and 1-string factID acquisition onto nearby listening NPCs (caller-owned outBuffer).
local function onCoreBroadcastDigested(info)
    if type(info) ~= "table" then return end
    local nx, ny = tonumber(info.x), tonumber(info.y)
    local sp = PNC and PNC.SpatialIndex or nil
    if not nx or not ny or not sp or type(sp.QueryNPCs) ~= "function" then return end
    local nearby = sp.QueryNPCs(nx, ny, BROADCAST_PAD_RADIUS, _padNearbyScratch) or _padNearbyScratch
    local floorZ = math.floor(tonumber(info.z) or 0)
    for i = 1, #nearby do
        local rec = nearby[i]
        if type(rec) == "table" and rec.alive ~= false
            and math.floor(tonumber(rec.z) or 0) == floorZ
        then
            CoreDigest.ApplyListeningReaction(rec, info, {
                actorID = rec.actorID or rec.actorId or rec.id,
                worldAgeHours = info.worldAgeHours,
            })
        end
    end
end

if CoreDigest and type(CoreDigest.RegisterListener) == "function" then
    CoreDigest.RegisterListener("pnc.television.pad_listeners", onCoreBroadcastDigested, 40)
end

if type(Beats.RegisterObjectBeatHook) == "function" then
    Beats.RegisterObjectBeatHook("world_object.television_vicinity", {
        priority = 25, cooldownMs = 90000, maxDistance = 3,
        matches = function(obj)
            local dd = getDeviceData(obj)
            if not isTelevision(obj, dd) then return false end
            return not (dd and safeCall(dd, "getIsTurnedOn") == true)
        end,
        evaluate = function(obj, _, anchor, partner, ctx)
            local dd = getDeviceData(obj)
            local powerOff = (type(ctx and ctx.env) == "table" and ctx.env.powerOn == false)
                or (dd and safeCall(dd, "canBePoweredHere") == false)
            if powerOff then
                return buildTelevisionPlan(anchor, partner, "tv_power_out_open", "tv_power_out_reply", "world_tv_power_out", "world:tv_power_out", nil)
            end
            return buildTelevisionPlan(anchor, partner, "tv_reminisce_open", "tv_reminisce_reply", "world_tv_reminisce", "world:tv_reminisce", nil)
        end,
    })
end

if type(Beats.RegisterDeviceTextHook) == "function" then
    Beats.RegisterDeviceTextHook("device_text.television_show", {
        priority = 35, cooldownMs = 15000, maxDistance = 12,
        matches = function(device, line, _, _, _, _, _, codes, guid)
            local dd = getDeviceData(device)
            if not isMediaDevice(device, dd) then return false end
            if dd and safeCall(dd, "getIsTurnedOn") == false then return false end
            local info = Classifier and Classifier.Classify(guid, codes, line, device) or nil
            return not (info and info.isStatic == true)
        end,
        evaluate = function(device, line, _, _, _, anchor, partner, ctx, codes, guid)
            local now = (type(ctx) == "table" and tonumber(ctx.now)) or nil
            local info = Classifier and Classifier.Classify(guid, codes, line, device) or {
                theme = "entertainment_tv", channelName = "the broadcast", showName = "the broadcast",
                episode = "the broadcast", topicLabel = "that broadcast", storyTopic = "post_entertainment",
                directorPolicy = "broadcast_ambient", urgency = 28, tier = 1,
            }
            if info.isStatic == true then return nil end

            local perc = PNC.Perception
            local gKey = tostring((ctx and ctx.teamKey) or (perc and perc.GetTeamKey and perc.GetTeamKey(anchor)) or (anchor and anchor.id) or "global")
            local director = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
            if director and type(director.GateEmitter) == "function" then
                local okGate = director.GateEmitter(info.directorPolicy or "broadcast_ambient", anchor, {
                    scopeKey = gKey .. ":broadcast:" .. tostring(info.theme), groupKey = gKey,
                    topic = "broadcast:" .. tostring(info.theme), tier = info.tier, urgency = info.urgency, now = now,
                })
                if not okGate then return nil end
            end

            if director and type(director.RecordStoryMoment) == "function" and info.storyTopic then
                director.RecordStoryMoment(gKey, {
                    kind = "heard_broadcast", topic = info.storyTopic, actorId = anchor and anchor.id or nil,
                    salience = info.tier >= 3 and 86 or (info.tier == 2 and 74 or 64),
                    valence = (info.theme == "music_radio" or info.theme == "skill_show" or info.theme == "entertainment_tv") and 1 or -1,
                    ttlMs = 420000,
                    meta = {
                        showName = info.showName, episode = info.episode, channelName = info.channelName,
                        topicLabel = info.topicLabel, theme = info.theme, mediaKind = info.mediaKind,
                    },
                }, now)
            end

            local roles = THEME_ROLES[info.theme] or THEME_ROLES.entertainment_tv
            local third = type(ctx) == "table" and ctx.third or nil
            local fourth = type(ctx) == "table" and (ctx.fourth or (third and anchor or nil)) or nil
            return buildTelevisionPlan(
                anchor, partner, roles.open, roles.reply,
                "world_broadcast_" .. tostring(info.theme), "world:broadcast:" .. tostring(info.theme),
                info.showName, "semantic.world.media.broadcast",
                {
                    isBroadcast = true, topic = tostring(info.theme), openAct = roles.act or "CHAT",
                    chimeRole = roles.chime, wrapRole = roles.wrap, third = third, fourth = fourth,
                    priority = info.tier >= 3 and 50 or (info.tier == 2 and 36 or 28),
                    tokens = {
                        ["slot.show.name"] = info.showName, ["show.name"] = info.showName,
                        ["slot.broadcast.channel"] = info.channelName, ["slot.broadcast.episode"] = info.episode,
                        ["slot.broadcast.topic"] = info.topicLabel, ["slot.broadcast.theme"] = info.theme,
                    },
                }
            )
        end,
    })
end

function Beats.ResetTelevisionRuntime() end

return Beats
