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
    ["player_emote_clap"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 3,
        ["code"] = 15715252,
        ["cooldownHours"] = 1,
        ["decayPerDay"] = 0.05,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "praise",
            },
            ["relations"] = {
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
        ["id"] = "player_emote_clap",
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
        ["respectDelta"] = 2,
        ["retentionClass"] = "LONG",
        ["salience"] = 60,
        ["saturationCaps"] = {
            ["approval"] = 25,
            ["respect"] = 20,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["player_emote_insult"] = {
        ["aliases"] = {
            "player_insulted",
        },
        ["approvalDelta"] = -4,
        ["code"] = 58651198,
        ["consolidationFamily"] = "hoomans:insult",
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
        ["id"] = "player_emote_insult",
        ["maxConsolidatedApproval"] = 100,
        ["maxConsolidatedRespect"] = 100,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 2,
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
    ["player_emote_salute"] = {
        ["aliases"] = {
            "player_saluted",
        },
        ["approvalDelta"] = 0,
        ["code"] = 10357652,
        ["cooldownHours"] = 2,
        ["decayPerDay"] = 0.05,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "respect",
            },
            ["relations"] = {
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
        ["id"] = "player_emote_salute",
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
        ["respectDelta"] = 3,
        ["retentionClass"] = "LONG",
        ["salience"] = 50,
        ["saturationCaps"] = {
            ["approval"] = 10,
            ["respect"] = 25,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["player_emote_thankyou"] = {
        ["aliases"] = {
            "player_thanked",
        },
        ["approvalDelta"] = 3,
        ["code"] = 78630655,
        ["cooldownHours"] = 1,
        ["decayPerDay"] = 0.05,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "gratitude",
            },
            ["relations"] = {
                ["addresses"] = {
                    "gratitude",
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
        ["id"] = "player_emote_thankyou",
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
        ["respectDelta"] = 1,
        ["retentionClass"] = "LONG",
        ["salience"] = 70,
        ["saturationCaps"] = {
            ["approval"] = 25,
            ["respect"] = 15,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["player_emote_thumbsdown"] = {
        ["aliases"] = {
            "player_disapproved",
        },
        ["approvalDelta"] = -1,
        ["code"] = 27545978,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.08,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "disapproval",
            },
            ["relations"] = {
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
        ["id"] = "player_emote_thumbsdown",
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
        ["respectDelta"] = -1,
        ["retentionClass"] = "LONG",
        ["salience"] = 60,
        ["saturationCaps"] = {
            ["approval"] = 15,
            ["respect"] = 15,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["player_emote_thumbsup"] = {
        ["aliases"] = {
            "player_praised",
        },
        ["approvalDelta"] = 3,
        ["code"] = 48335008,
        ["cooldownHours"] = 1,
        ["decayPerDay"] = 0.05,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "praise",
            },
            ["relations"] = {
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
        ["id"] = "player_emote_thumbsup",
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
        ["respectDelta"] = 2,
        ["retentionClass"] = "LONG",
        ["salience"] = 60,
        ["saturationCaps"] = {
            ["approval"] = 25,
            ["respect"] = 20,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["player_emote_wavebye"] = {
        ["aliases"] = {
            "player_farewelled",
        },
        ["approvalDelta"] = 1,
        ["code"] = 65396429,
        ["cooldownHours"] = 2,
        ["decayPerDay"] = 0.1,
        ["domain"] = "DialogueAndEmotes",
        ["evidence"] = {
            ["classes"] = {
                "farewell",
            },
            ["relations"] = {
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
        ["id"] = "player_emote_wavebye",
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
        ["salience"] = 20,
        ["saturationCaps"] = {
            ["approval"] = 10,
            ["respect"] = 5,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["player_emote_wavehi"] = {
        ["aliases"] = {
            "player_greeted",
        },
        ["approvalDelta"] = 2,
        ["code"] = 54959882,
        ["cooldownHours"] = 2,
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
        ["id"] = "player_emote_wavehi",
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

return Events
