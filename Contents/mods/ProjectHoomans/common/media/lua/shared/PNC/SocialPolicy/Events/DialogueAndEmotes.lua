-- Owner: ProjectHoomans  Domain: DialogueAndEmotes

local Events = {
    ["necroa_mask_removed"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -3,
        ["code"] = 49250651,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.04,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 0,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "necroa_mask_removed",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -3,
        ["retentionClass"] = "LONG",
        ["salience"] = 140,
        ["saturationCaps"] = {
            ["approval"] = 30,
            ["respect"] = 30,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["necroa_player_mask_removed"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -6,
        ["code"] = 79922120,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.035,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "necroa_player_mask_removed",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -5,
        ["retentionClass"] = "LONG",
        ["salience"] = 170,
        ["saturationCaps"] = {
            ["approval"] = 60,
            ["respect"] = 50,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["npc_dialogue_hostile_remark"] = {
        ["aliases"] = {
            "npc_spoke_hostile_remark",
        },
        ["approvalDelta"] = -2,
        ["code"] = 73631898,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.08,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
                "hostility",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "npc_dialogue_hostile_remark",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -2,
        ["retentionClass"] = "LONG",
        ["salience"] = 130,
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["npc_dialogue_insult"] = {
        ["aliases"] = {
            "npc_spoke_insult",
        },
        ["approvalDelta"] = -4,
        ["code"] = 78196123,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.05,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
                "hostility",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "npc_dialogue_insult",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -3,
        ["retentionClass"] = "LONG",
        ["salience"] = 150,
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["npc_dialogue_threat"] = {
        ["aliases"] = {
            "npc_threatened_npc",
        },
        ["approvalDelta"] = -8,
        ["code"] = 24956781,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.025,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "grievance",
                "hostility",
            },
            ["relations"] = {
                ["opens"] = {
                    "repair",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 1,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "npc_dialogue_threat",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -8,
        ["retentionClass"] = "LONG",
        ["salience"] = 200,
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["npc_proximity_greeting"] = {
        ["aliases"] = {
            "npc_greeted_player",
        },
        ["approvalDelta"] = 2,
        ["code"] = 30525295,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.08,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "greeting",
            },
            ["relations"] = {
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 2,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "npc_proximity_greeting",
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 1,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 1,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["target"] = "WEAK",
            },
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 0,
        ["retentionClass"] = "LONG",
        ["salience"] = 30,
        ["saturationCaps"] = {
            ["approval"] = 20,
            ["respect"] = 10,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
}

local function mergeEvents(target, source)
    for k, v in pairs(source) do
        target[k] = v
    end
end

local playerDialogue = require "PNC/SocialPolicy/Events/DialogueAndEmotes_PlayerDialogue"
mergeEvents(Events, playerDialogue)
local emotes = require "PNC/SocialPolicy/Events/DialogueAndEmotes_Emotes"
mergeEvents(Events, emotes)

return Events
