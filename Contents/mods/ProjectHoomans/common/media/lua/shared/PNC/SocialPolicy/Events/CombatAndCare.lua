-- Owner: ProjectHoomans  Domain: CombatAndCare

local Events = {
    ["abandoned_in_combat"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -20,
        ["code"] = 1102,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.006,
        ["domain"] = "CombatAndCare",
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
        ["familiarityDelta"] = 5,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.65,
            ["maxHops"] = 2,
        },
        ["id"] = "abandoned_in_combat",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -18,
        ["retentionClass"] = "LONG",
        ["salience"] = 235,
        ["saturationCaps"] = {
            ["approval"] = 80,
            ["respect"] = 80,
        },
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["faction_member_attacked"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -2,
        ["code"] = 21584484,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.025,
        ["domain"] = "CombatAndCare",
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
        ["familiarityDelta"] = 0,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.55,
            ["maxHops"] = 2,
        },
        ["id"] = "faction_member_attacked",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 6,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 3,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["subject"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["subject"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -3,
        ["retentionClass"] = "LONG",
        ["salience"] = 200,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["friendship_established"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 0,
        ["code"] = 4519551,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "bond",
                "assistance",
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
            ["allowHearsay"] = true,
            ["attenuation"] = 0.75,
            ["maxHops"] = 1,
        },
        ["id"] = "friendship_established",
        ["maxAnchors"] = 16,
        ["observerPolicy"] = {
            ["allowWitnesses"] = false,
            ["maxObservers"] = 2,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = true,
        ["personalityModulation"] = false,
        ["refStrength"] = "STRONG",
        ["references"] = {
            ["degradeOnPurge"] = "KEEP_HISTORICAL",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 1,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "STRONG",
            },
            ["source"] = "WEAK",
            ["target"] = "STRONG",
        },
        ["respectDelta"] = 0,
        ["retentionClass"] = "ANCHOR",
        ["salience"] = 220,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = true,
    },
    ["player_damaged_npc"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -3,
        ["code"] = 13003562,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.025,
        ["domain"] = "CombatAndCare",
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
        ["familiarityDelta"] = 0,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.65,
            ["maxHops"] = 1,
        },
        ["id"] = "player_damaged_npc",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -4,
        ["retentionClass"] = "LONG",
        ["salience"] = 210,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["protected_from_attacker"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 8,
        ["code"] = 1103,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.02,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "assistance",
            },
            ["relations"] = {
                ["opens"] = {
                    "gratitude",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 4,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 1,
        },
        ["id"] = "protected_from_attacker",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 14,
        ["retentionClass"] = "LONG",
        ["salience"] = 215,
        ["saturationCaps"] = {
            ["approval"] = 50,
            ["respect"] = 70,
        },
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["saved_from_incapacitation"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 18,
        ["code"] = 1101,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.008,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "assistance",
            },
            ["relations"] = {
                ["opens"] = {
                    "gratitude",
                },
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 8,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 2,
        },
        ["id"] = "saved_from_incapacitation",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 25,
        ["retentionClass"] = "LONG",
        ["salience"] = 245,
        ["saturationCaps"] = {
            ["approval"] = 70,
            ["respect"] = 80,
        },
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["survived_combat_together"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 3,
        ["code"] = 42284896,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.035,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "shared_danger",
            },
            ["relations"] = {
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 4,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = false,
            ["attenuation"] = 1,
            ["maxHops"] = 0,
        },
        ["id"] = "survived_combat_together",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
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
        ["respectDelta"] = 6,
        ["retentionClass"] = "LONG",
        ["salience"] = 160,
        ["saturationCaps"] = {
            ["approval"] = 30,
            ["respect"] = 50,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["survived_horde_attack"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 4,
        ["code"] = 1104,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.02,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "shared_danger",
            },
            ["relations"] = {
            },
            ["semantic"] = true,
        },
        ["extensions"] = {
            "ProjectHoomans",
        },
        ["familiarityDelta"] = 5,
        ["hearsayPolicy"] = {
            ["allowHearsay"] = true,
            ["attenuation"] = 0.7,
            ["maxHops"] = 2,
        },
        ["id"] = "survived_horde_attack",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 6,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = 8,
        ["retentionClass"] = "LONG",
        ["salience"] = 245,
        ["saturationCaps"] = {
            ["approval"] = 35,
            ["respect"] = 60,
        },
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
    ["treated_wound"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = 4,
        ["code"] = 16822763,
        ["cooldownHours"] = 12,
        ["decayPerDay"] = 0.05,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "assistance",
            },
            ["relations"] = {
                ["opens"] = {
                    "gratitude",
                },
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
        ["id"] = "treated_wound",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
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
        ["respectDelta"] = 2,
        ["retentionClass"] = "LONG",
        ["salience"] = 180,
        ["saturationCaps"] = {
            ["approval"] = 20,
            ["respect"] = 15,
        },
        ["shareable"] = false,
        ["updateState"] = false,
    },
    ["witnessed_player_hurt"] = {
        ["aliases"] = {
        },
        ["approvalDelta"] = -2,
        ["code"] = 90009323,
        ["cooldownHours"] = 0,
        ["decayPerDay"] = 0.03,
        ["domain"] = "CombatAndCare",
        ["evidence"] = {
            ["classes"] = {
                "witnessed_harm",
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
            ["allowHearsay"] = true,
            ["attenuation"] = 0.65,
            ["maxHops"] = 1,
        },
        ["id"] = "witnessed_player_hurt",
        ["observerPolicy"] = {
            ["allowWitnesses"] = true,
            ["maxObservers"] = 4,
        },
        ["owner"] = "ProjectHoomans",
        ["permanent"] = false,
        ["personalityModulation"] = false,
        ["refStrength"] = "WEAK",
        ["references"] = {
            ["degradeOnPurge"] = "LABEL_ONLY",
            ["maxActorRefs"] = 2,
            ["maxStrongRefs"] = 0,
            ["roles"] = {
                ["source"] = "WEAK",
                ["target"] = "WEAK",
            },
            ["source"] = "WEAK",
            ["target"] = "WEAK",
        },
        ["respectDelta"] = -3,
        ["retentionClass"] = "LONG",
        ["salience"] = 120,
        ["shareable"] = true,
        ["sourceRefStrength"] = "WEAK",
        ["updateState"] = false,
    },
}

return Events
