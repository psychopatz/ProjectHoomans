-- Owner: ProjectHoomans  Domain: DialogueAndEmotes (PlayerDialogue)

local Events = {
    ["player_dialogue_hostile_remark"] = {
        ["aliases"] = {
            "player_spoke_hostile_remark",
        },
        ["approvalDelta"] = -2,
        ["code"] = 88085849,
        ["consolidationFamily"] = "hoomans:hostile_remark",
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
        ["id"] = "player_dialogue_hostile_remark",
        ["maxConsolidatedApproval"] = 100,
        ["maxConsolidatedRespect"] = 100,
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
    ["player_dialogue_insult"] = {
        ["aliases"] = {
            "player_spoke_insult",
        },
        ["approvalDelta"] = -4,
        ["code"] = 45938118,
        ["consolidationFamily"] = "hoomans:dialogue_insult",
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
        ["id"] = "player_dialogue_insult",
        ["maxConsolidatedApproval"] = 100,
        ["maxConsolidatedRespect"] = 100,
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
    ["player_dialogue_threat"] = {
        ["aliases"] = {
            "player_threatened_npc",
        },
        ["approvalDelta"] = -8,
        ["code"] = 4533617,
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
        ["id"] = "player_dialogue_threat",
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
}

return Events
