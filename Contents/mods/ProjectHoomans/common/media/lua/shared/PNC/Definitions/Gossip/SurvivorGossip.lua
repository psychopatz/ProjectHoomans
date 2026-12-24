-- Self-registering ProjectHoomans Survivor & Settlement Gossip Definitions.
-- Plugs directly into PsychopatzCore.Gossip so both ProjectHoomans squads and
-- DynamicTrading caravans share one authoritative rumor ecosystem.

local okG, Gossip = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzGossip")
if not okG or type(Gossip) ~= "table" then return false end

Gossip.RegisterTopic("hoomans.skirmish", {
    label = "Survivor Skirmish",
    domain = "danger",
    defaultSentiment = "negative",
})

Gossip.RegisterTopic("hoomans.rescue", {
    label = "Survivor Rescue",
    domain = "world",
    defaultSentiment = "positive",
})

Gossip.RegisterTopic("hoomans.settlement_growth", {
    label = "Settlement Activity",
    domain = "world",
    defaultSentiment = "positive",
})

local TEMPLATES = {
    {
        id = "pnc_gossip_skirmish_1",
        event = "hoomans.skirmish",
        mod = "ProjectHoomans",
        sentiment = "negative",
        tone = "tense",
        arguments = { "place" },
        fallbackText = "Heard rough fighting broke out over near {place}. Good reminder not to drop our guard.",
        weight = 40,
    },
    {
        id = "pnc_gossip_skirmish_2",
        event = "hoomans.skirmish",
        mod = "ProjectHoomans",
        sentiment = "negative",
        tone = "cautious",
        arguments = { "place" },
        fallbackText = "Somebody had a nasty run-in near {place} - keep your weapon loose if we head that way.",
        weight = 35,
    },
    {
        id = "pnc_gossip_rescue_1",
        event = "hoomans.rescue",
        mod = "ProjectHoomans",
        sentiment = "positive",
        tone = "warm",
        arguments = { "actor" },
        fallbackText = "Glad {actor} pulled through back there. Having people who don't run when it gets ugly matters.",
        weight = 40,
    },
    {
        id = "pnc_gossip_settlement_1",
        event = "hoomans.settlement_growth",
        mod = "ProjectHoomans",
        sentiment = "positive",
        tone = "hopeful",
        arguments = { "place" },
        fallbackText = "Folks over at {place} are holding their walls together better than most.",
        weight = 35,
    },
}

for i = 1, #TEMPLATES do
    Gossip.RegisterTemplate(TEMPLATES[i], { override = true })
end

return true
