-- Thin Project Hoomans delegate over PsychopatzCore.Gossip (E7A).
-- Selection, filtering, and template rendering delegate directly to Core while
-- preserving PH's Memory.GetText resolver and compact { c, a } wire packets.
-- Kahlua2-safe Lua 5.1; <= 95 LOC.
local CoreGossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
require "PNC/Conversation/Memory/PNC_ConversationMemory_GossipCatalog"

local Memory = PNC.Conversation.Memory

function Memory.GetGossipTemplates(criteria)
    if type(criteria) == "string" then criteria = { event = criteria } end
    criteria = type(criteria) == "table" and criteria or {}
    return CoreGossip.GetTemplates({
        event = criteria.event,
        sentiment = criteria.sentiment,
        tone = criteria.tone,
        speakerClass = criteria.speakerClass,
        mod = criteria.mod or "ProjectHoomans",
        tag = criteria.tag,
        context = criteria.context,
    })
end

function Memory.SelectGossipTemplate(event, seed, salt, filters)
    filters = type(filters) == "table" and filters or {}
    local identityAPI = PNC and PNC.Identity or nil
    local rangeFn = (identityAPI and type(identityAPI.Range) == "function") and identityAPI.Range or nil
    return CoreGossip.SelectTemplate(event, seed, salt, {
        sentiment = filters.sentiment,
        tone = filters.tone,
        speakerClass = filters.speakerClass,
        mod = filters.mod or "ProjectHoomans",
        tag = filters.tag,
        context = filters.context,
        skipRecentFilter = filters.skipRecentFilter ~= false,
        rangeFn = rangeFn,
        rangeSalt = "pnc:gossip:" .. tostring(event) .. ":" .. tostring(salt or ""),
    })
end

function Memory.GetGossipText(template, language)
    local entry = type(template) == "table" and template or Memory.GetGossipTemplate(template)
    if not entry then return nil, "unknown_gossip_template" end
    return Memory.GetText(entry.textSource, entry.textKey, language)
end

function Memory.RenderGossipTemplate(template, arguments, language)
    local entry = type(template) == "table" and template or Memory.GetGossipTemplate(template)
    if not entry then return nil, "unknown_gossip_template" end
    local raw, reason = Memory.GetText(entry.textSource, entry.textKey, language)
    if not raw then return nil, reason end
    if type(Memory.RenderText) == "function" then
        return Memory.RenderText(raw, arguments)
    end
    return CoreGossip.RenderText(raw, arguments)
end

function Memory.BuildGossipPacket(template, arguments)
    local entry = type(template) == "table" and template or Memory.GetGossipTemplate(template)
    if not entry then return nil, "unknown_gossip_template" end
    if #(entry.arguments or {}) == 0 then return { c = entry.code } end
    arguments = type(arguments) == "table" and arguments or {}
    local packedArguments = {}
    for i = 1, #entry.arguments do
        local name = entry.arguments[i]
        local value = arguments[name]
        if value == nil then value = arguments[i] end
        packedArguments[i] = value == nil and "" or value
    end
    return { c = entry.code, a = packedArguments }
end

function Memory.RenderGossipPacket(packet, language)
    if type(packet) ~= "table" then return nil, "gossip_packet_required" end
    local entry = Memory.GetGossipTemplateByCode(packet.c)
    if not entry then return nil, "unknown_gossip_code" end
    local arguments = {}
    local packedArguments = type(packet.a) == "table" and packet.a or {}
    for i = 1, #(entry.arguments or {}) do
        arguments[entry.arguments[i]] = packedArguments[i]
    end
    return Memory.RenderGossipTemplate(entry, arguments, language)
end
