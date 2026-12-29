-- Self-registering dynamic shortcut providers for ProjectHoomans into
-- PsychopatzCore.ConvoEngine.TopicRegistry.
-- Kahlua2-safe Lua 5.1.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local TopicRegistry = (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry)
    or require "PsychopatzCore/ConvoEngine/TopicRegistry"

if not TopicRegistry or type(TopicRegistry.RegisterShortcutProvider) ~= "function" then
    return false
end

local OWNER = "ProjectHoomans"

TopicRegistry.RegisterShortcutProvider("ph.faction_toll", {
    owner = OWNER,
    priority = 98,
    surfaces = { "root", "inline" },
    matches = function()
        local tc = PNC.FactionTollConversation
        return type(tc) == "table" and type(tc.ActiveDemand) == "table"
            and type(tc.BuildChoices) == "function"
    end,
    collect = function()
        local tc = PNC.FactionTollConversation
        local choices = tc.BuildChoices(tc.ActiveDemand) or {}
        local rows = {}
        for i = 1, #choices do
            local c = choices[i]
            local id = tostring(c.id or "")
            local variant = (id == "pay" or id == "spare") and "success"
                or ((id == "refuse" or id == "no_mercy") and "danger" or "quiet")
            rows[#rows + 1] = {
                id = id,
                label = tostring(c.label or id),
                text = tostring(c.label or id),
                utterance = tostring(c.utterance or c.label or id),
                tooltip = c.tooltip,
                enabled = c.enabled ~= false,
                band = (id == "leave") and "farewell" or "urgent",
                salience = 98 - i,
                semanticRole = c.intent,
                isFarewell = (id == "leave"),
                variant = variant,
                semanticKey = "TOLL:" .. id,
                _source = "faction_toll",
            }
        end
        return rows
    end,
})

TopicRegistry.RegisterShortcutProvider("ph.beat_offers", {
    owner = OWNER,
    priority = 82,
    surfaces = { "root", "inline", "radio" },
    matches = function(ctx)
        local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
        return beats ~= nil and type(beats.BuildPlayerNeedRequestChoices) == "function"
            and type(ctx) == "table" and (ctx.playerKey or ctx.speakerKey or ctx.player) ~= nil
    end,
    collect = function(ctx)
        local beats = PNC.ConvoEngine.DialogueBeats
        local pKey = ctx.playerKey or ctx.speakerKey or ctx.player
        local npcId = ctx.npcID or ctx.npcId or (ctx.npc and ctx.npc.id)
        local list = beats.BuildPlayerNeedRequestChoices(pKey, npcId)
        if type(list) ~= "table" or #list == 0 then return nil end
        local out = {}
        for i = 1, #list do
            local ch = list[i]
            if type(ch) == "table" then
                ch.band = ch.band or "action"
                ch.salience = tonumber(ch.salience) or (75 - i)
                ch.variant = ch.variant or "primary"
                out[#out + 1] = ch
            end
        end
        return out
    end,
})

return true
