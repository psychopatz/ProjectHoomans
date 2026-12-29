-- Project Hoomans modular broadcast classifier rules & theme registrations for
-- scannable survivor open-band procedural radio chatter (looter traps, trader
-- caravans, refugee maydays, settlement enclaves, on-air arguments).
-- Vanilla Build 42 hidden radio story arcs (M1A1 numbers station, Civilian Radio
-- cannibals, NNR pastor) are owned by PsychopatzCore.BroadcastDigest (E7A).
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
local Classifier = PNC.ConvoEngine.BroadcastClassifier
if not Classifier or type(Classifier.RegisterRule) ~= "function" then return end

local function hasAny(lowerText, list)
    if type(lowerText) ~= "string" or lowerText == "" then return false end
    for i = 1, #list do
        if string.find(lowerText, list[i], 1, true) then return true end
    end
    return false
end

local LOOTER_TRAP_PATTERNS = {
    "come alone", "free supplies", "signal twice", "we will be waiting",
    "crowds draw the dead", "yeah, free",
}
local TRADER_PATTERNS = {
    "caravan calling", "traveling merchants", "fair trades", "we can trade",
    "batteries, tools", "ask for medicine, fuel", "crates of cans",
}
local REFUGEE_PATTERNS = {
    "civilian group", "families, not soldiers", "fever is getting worse",
    "need medicine and food", "battery is nearly gone", "mayday, mayday",
}
local SETTLEMENT_PATTERNS = {
    "enclave broadcasting", "north watch is clear", "our perimeter is near",
    "identify yourself before coming close", "generator is holding", "people are alive here",
}
local CONFLICT_PATTERNS = {
    "you're an idiot", "took the supplies without asking", "keep your people away",
    "marked that place first", "say it to my face", "stop talking over me",
    "filling the channel", "leaving the supplies behind", "check the east road",
}

local function registerTheme(theme, act, storyTopic, recallScore)
    if type(Beats.RegisterBroadcastTheme) == "function" then
        Beats.RegisterBroadcastTheme(theme, {
            open = theme .. "_open",
            reply = theme .. "_reply",
            chime = theme .. "_chime",
            wrap = theme .. "_wrap",
            act = act or "REACT",
        })
    end
    if storyTopic and type(Beats.RegisterBanterRecallTopic) == "function" then
        Beats.RegisterBanterRecallTopic(storyTopic, recallScore or 84)
    end
end

registerTheme("open_band_looter_trap", "WARN",   "post_looter_trap",      89)
registerTheme("open_band_trader",      "CHAT",   "post_trader_radio",     86)
registerTheme("open_band_refugee",     "REACT",  "post_refugee_radio",    87)
registerTheme("open_band_settlement",  "INFORM", "post_settlement_radio", 86)
registerTheme("open_band_conflict",    "REACT",  "post_radio_drama",      83)
registerTheme("numbers_station",       "REACT",  "post_numbers_station",  85)
registerTheme("cannibal_radio",        "WARN",   "post_cannibal_radio",   88)
registerTheme("pastor_radio",          "CHAT",   "post_pastor_radio",     82)

-- Project Hoomans ephemeral survivor radio chatter (delegated to Core BroadcastDigest).
Classifier.RegisterRule("pnc_open_world_band", function(ctx)
    local freq = tonumber(ctx.frequency)
    local lower = string.lower(tostring(ctx.line or ""))

    if not (
        hasAny(lower, LOOTER_TRAP_PATTERNS)
        or hasAny(lower, TRADER_PATTERNS)
        or hasAny(lower, SETTLEMENT_PATTERNS)
        or hasAny(lower, CONFLICT_PATTERNS)
        or hasAny(lower, REFUGEE_PATTERNS)
    ) then
        return nil
    end

    local chName = ctx.channelName or "Survivor Radio"
    if hasAny(lower, LOOTER_TRAP_PATTERNS) then
        return {
            theme = "open_band_looter_trap", mediaKind = "radio",
            channelName = chName, showName = chName,
            episode = "a suspicious supply call", topicLabel = "that looter trap on the radio",
            storyTopic = "post_looter_trap", directorPolicy = "broadcast_news",
            urgency = 62, tier = 2, frequency = freq, isTV = false,
        }
    elseif hasAny(lower, TRADER_PATTERNS) then
        return {
            theme = "open_band_trader", mediaKind = "radio",
            channelName = chName, showName = chName,
            episode = "a trader caravan call", topicLabel = "that trader caravan on the radio",
            storyTopic = "post_trader_radio", directorPolicy = "broadcast_news",
            urgency = 54, tier = 2, frequency = freq, isTV = false,
        }
    elseif hasAny(lower, CONFLICT_PATTERNS) then
        return {
            theme = "open_band_conflict", mediaKind = "radio",
            channelName = chName, showName = chName,
            episode = "an argument on the open band", topicLabel = "that argument we overheard on the radio",
            storyTopic = "post_radio_drama", directorPolicy = "broadcast_news",
            urgency = 46, tier = 2, frequency = freq, isTV = false,
        }
    elseif hasAny(lower, SETTLEMENT_PATTERNS) then
        return {
            theme = "open_band_settlement", mediaKind = "radio",
            channelName = chName, showName = chName,
            episode = "a settlement enclave broadcast", topicLabel = "that settlement enclave on the radio",
            storyTopic = "post_settlement_radio", directorPolicy = "broadcast_news",
            urgency = 54, tier = 2, frequency = freq, isTV = false,
        }
    elseif hasAny(lower, REFUGEE_PATTERNS) then
        return {
            theme = "open_band_refugee", mediaKind = "radio",
            channelName = chName, showName = chName,
            episode = "a refugee distress call", topicLabel = "that refugee mayday on the radio",
            storyTopic = "post_refugee_radio", directorPolicy = "broadcast_news",
            urgency = 56, tier = 2, frequency = freq, isTV = false,
        }
    end
    return nil
end, 30)
