-- Owner: ProjectHoomans  Domain: Colony

local DomainData = {
    ["ads"] = {
        ["ad.rest_seat"] = {
            ["band"] = "OPTIONAL",
            ["capability"] = "facility.seat",
            ["cooldownMs"] = 6000,
            ["curve"] = {
                {
                    ["score"] = 0.15,
                    ["value"] = 0,
                },
                {
                    ["score"] = 0.45,
                    ["value"] = 0.4,
                },
                {
                    ["score"] = 0.8,
                    ["value"] = 0.8,
                },
                {
                    ["score"] = 0.95,
                    ["value"] = 1,
                },
            },
            ["distanceWeight"] = 0.2,
            ["domain"] = "Colony",
            ["hysteresis"] = {
                ["critical"] = 0.88,
                ["enter"] = 0.35,
                ["exit"] = 0.18,
            },
            ["id"] = "ad.rest_seat",
            ["maxRange"] = 28,
            ["moodWeights"] = {
                ["bored"] = 0.15,
                ["tired"] = 0.25,
            },
            ["needKey"] = "fatigue",
            ["owner"] = "ProjectHoomans",
            ["tags"] = {
                "ambient",
                "colony",
            },
            ["traitWeights"] = {
                ["Lazy"] = 0.2,
                ["Sociable"] = 0.05,
            },
        },
        ["ad.roam_patrol"] = {
            ["band"] = "IDLE",
            ["capability"] = "patrol.roam",
            ["cooldownMs"] = 6000,
            ["curve"] = {
                {
                    ["score"] = 0.25,
                    ["value"] = 0,
                },
                {
                    ["score"] = 0.55,
                    ["value"] = 0.5,
                },
                {
                    ["score"] = 0.85,
                    ["value"] = 1,
                },
            },
            ["distanceWeight"] = 0.2,
            ["domain"] = "Colony",
            ["hysteresis"] = {
                ["critical"] = 0.88,
                ["enter"] = 0.35,
                ["exit"] = 0.18,
            },
            ["id"] = "ad.roam_patrol",
            ["maxRange"] = 42,
            ["moodWeights"] = {
            },
            ["owner"] = "ProjectHoomans",
            ["tags"] = {
                "ambient",
                "colony",
            },
            ["traitWeights"] = {
                ["Brave"] = 0.2,
            },
        },
        ["ad.social_lounge"] = {
            ["band"] = "OPTIONAL",
            ["capability"] = "facility.lounge",
            ["cooldownMs"] = 8000,
            ["curve"] = {
                {
                    ["score"] = 0.25,
                    ["value"] = 0,
                },
                {
                    ["score"] = 0.55,
                    ["value"] = 0.5,
                },
                {
                    ["score"] = 0.85,
                    ["value"] = 1,
                },
            },
            ["distanceWeight"] = 0.2,
            ["domain"] = "Colony",
            ["hysteresis"] = {
                ["critical"] = 0.88,
                ["enter"] = 0.35,
                ["exit"] = 0.18,
            },
            ["id"] = "ad.social_lounge",
            ["maxRange"] = 28,
            ["moodWeights"] = {
                ["bored"] = 0.35,
            },
            ["needKey"] = "boredom",
            ["owner"] = "ProjectHoomans",
            ["tags"] = {
                "ambient",
                "colony",
            },
            ["traitWeights"] = {
                ["Reserved"] = -0.2,
                ["Sociable"] = 0.3,
            },
        },
    },
    ["situations"] = {
        ["situation.camp_chat"] = {
            ["convoFamilyId"] = "greet",
            ["cooldownMs"] = 42000,
            ["domain"] = "Colony",
            ["id"] = "situation.camp_chat",
            ["maxParticipants"] = 4,
            ["maxRadius"] = 5,
            ["minParticipants"] = 2,
            ["owner"] = "ProjectHoomans",
            ["roles"] = {
                "initiator",
                "responder",
                "listener",
            },
            ["socialOpportunityId"] = "camp_copresence_chat",
        },
        ["situation.lounge_hangout"] = {
            ["convoFamilyId"] = "agree",
            ["cooldownMs"] = 60000,
            ["domain"] = "Colony",
            ["id"] = "situation.lounge_hangout",
            ["maxParticipants"] = 3,
            ["maxRadius"] = 4,
            ["minParticipants"] = 2,
            ["owner"] = "ProjectHoomans",
            ["roles"] = {
                "host",
                "guest",
            },
            ["socialOpportunityId"] = "lounge_copresence_banter",
        },
    },
}

return DomainData
