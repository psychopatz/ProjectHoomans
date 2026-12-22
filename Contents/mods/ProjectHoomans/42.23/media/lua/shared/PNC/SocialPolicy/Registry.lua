-- Owner: ProjectHoomans  Package: hoomans.social_policy

PNC = PNC or {}
PNC.SocialPolicy = PNC.SocialPolicy or {}

local Registry = {
    schema = "psychopatz.social-policy.runtime-plan.v1",
    version = 1,
    owner = "ProjectHoomans",
    package = "hoomans.social_policy",
    fingerprint = "54d39cc4b56cbb965c10b7675bb4b70726db586b710e3a7b5dbf4e2ae6a690fd",
    imports = {
        "psychopatz.core.social_policy",
    },
    extensions = {
        ["ProjectHoomans"] = {
            ["fields"] = {
                "bond",
                "interactionJournal",
                "interactionRevision",
                "morale",
                "conduct",
            },
            ["scope"] = "relationship",
        },
    },
    aliases = {
        ["npc_greeted_player"] = "npc_proximity_greeting",
        ["npc_spoke_hostile_remark"] = "npc_dialogue_hostile_remark",
        ["npc_spoke_insult"] = "npc_dialogue_insult",
        ["npc_threatened_npc"] = "npc_dialogue_threat",
        ["player_disapproved"] = "player_emote_thumbsdown",
        ["player_farewelled"] = "player_emote_wavebye",
        ["player_greeted"] = "player_emote_wavehi",
        ["player_insulted"] = "player_emote_insult",
        ["player_praised"] = "player_emote_thumbsup",
        ["player_saluted"] = "player_emote_salute",
        ["player_spoke_hostile_remark"] = "player_dialogue_hostile_remark",
        ["player_spoke_insult"] = "player_dialogue_insult",
        ["player_thanked"] = "player_emote_thankyou",
        ["player_threatened_npc"] = "player_dialogue_threat",
    },
    sourceMap = {
        ["abandoned_in_combat"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["faction_member_attacked"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["friendship_established"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["necroa_mask_removed"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["necroa_player_mask_removed"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["npc_dialogue_hostile_remark"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["npc_dialogue_insult"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["npc_dialogue_threat"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["npc_proximity_greeting"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_damaged_npc"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["player_dialogue_hostile_remark"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_dialogue_insult"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_dialogue_threat"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_clap"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_insult"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_salute"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_thankyou"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_thumbsdown"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_thumbsup"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_wavebye"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["player_emote_wavehi"] = {
            ["contentHash"] = "36238b70a09b3acedf827527acdef2e5deda1b2e520a038d1c761b514600fb16",
            ["domain"] = "DialogueAndEmotes",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/dialogue_and_emotes.json",
        },
        ["protected_from_attacker"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["saved_from_incapacitation"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["survived_combat_together"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["survived_horde_attack"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["treated_wound"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
        ["witnessed_player_hurt"] = {
            ["contentHash"] = "ebdb76d97cefad0ab640b8c7c04e5896c03d8220aa6929acca951e9f36f032da",
            ["domain"] = "CombatAndCare",
            ["owner"] = "ProjectHoomans",
            ["package"] = "hoomans.social_policy",
            ["sourceFile"] = "events/combat_and_care.json",
        },
    },
    events = {},
}

for eventID, spec in pairs(require "PNC/SocialPolicy/Events/CombatAndCare") do
    Registry.events[eventID] = spec
end
for eventID, spec in pairs(require "PNC/SocialPolicy/Events/DialogueAndEmotes") do
    Registry.events[eventID] = spec
end

function Registry.Resolve(eventType)
    if type(eventType) ~= "string" then return nil end
    local canonical = Registry.aliases[eventType] or eventType
    return Registry.events[canonical]
end

PNC.SocialPolicy.Registry = Registry
if PsychopatzCore and PsychopatzCore.SocialPolicy
    and type(PsychopatzCore.SocialPolicy.RegisterRegistry) == "function"
then
    PsychopatzCore.SocialPolicy.RegisterRegistry(Registry)
end

return Registry
