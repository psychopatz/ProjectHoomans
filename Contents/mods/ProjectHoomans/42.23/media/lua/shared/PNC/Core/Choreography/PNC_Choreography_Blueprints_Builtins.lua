-- Built-in Puppet Opera scene definitions.
-- The parent module owns normalization, validation, and the public registry.
PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Registry = PNC.Choreography.Blueprints
if type(Registry) ~= "table" or type(Registry.Register) ~= "function" then
    return false
end

Registry.Definitions = Registry.Definitions or {}

local function socialPairBlueprint(spec)
    local anchors = {
        left = {
            right = 0,
            forward = 0,
            z = 0,
            faceTarget = "actor_2",
        },
        right = {
            right = 1,
            forward = 0,
            z = 0,
            faceTarget = "actor_1",
        },
    }
    local actorDefinitions = {
        actor_1 = {
            allowedKinds = { "local_player", "nearby_live_npc" },
            required = true,
            anchor = "left",
            label = "Initiator",
        },
        actor_2 = {
            allowedKinds = { "local_player", "nearby_live_npc" },
            required = true,
            anchor = "right",
            label = "Partner",
            coupling = {
                attachTo = "actor_1",
                offsetRight = 0,
                offsetForward = spec.offsetForward,
                offsetZ = 0,
                facingMode = "opposite",
                disableCollision = true,
                groundedCheck = true,
            },
        },
    }
    local tracks = {
        actor_1 = {
            route = "anim_vars",
            style = spec.style,
            role = "Initiator",
            phase = spec.phase,
            clip = spec.initiatorClip,
            nonCombat = true,
        },
        actor_2 = {
            route = "anim_vars",
            style = spec.style,
            role = "Partner",
            phase = spec.phase,
            clip = spec.partnerClip,
            nonCombat = true,
        },
    }
    local baseFilters = {
        minAffinity = spec.minAffinity or 40,
    }
    local triggers = {
        {
            event = spec.triggerEvent,
            priority = spec.triggerPriority or 50,
            cooldownSec = 60,
            filters = baseFilters,
        },
    }
    if spec.aliasTriggerEvent and spec.aliasTriggerEvent ~= spec.triggerEvent then
        triggers[#triggers + 1] = {
            event = spec.aliasTriggerEvent,
            priority = spec.aliasTriggerPriority or 45,
            cooldownSec = 60,
            filters = baseFilters,
        }
    end
    return {
        id = spec.id,
        version = 3,
        definitionType = "opera",
        sceneType = spec.sceneType,
        label = spec.label,
        description = spec.description,
        actors = actorDefinitions,
        anchorFrame = {
            origin = "lead_actor",
            orientation = "lead_facing",
            tolerance = 0.75,
            allowOverlap = true,
            searchRadius = 3,
            interactionDistance = spec.offsetForward,
            movementStopDistance = 0.20,
            arrivalTolerance = 0.20,
            anchors = anchors,
        },
        beats = {
            {
                id = spec.phase,
                durationMs = spec.durationMs or 2600,
                mode = "timed",
                tetherActive = true,
                disableCollision = true,
                synchronization = "arrival_and_start_barrier",
                tracks = tracks,
            },
        },
        triggers = triggers,
        playback = {
            defaultMode = "once",
            allowLoop = true,
            gapMs = 250,
        },
    }
end

local socialKiss = socialPairBlueprint({
    id = "social.kiss",
    label = "Romantic Kiss",
    sceneType = "social_kiss",
    description = "Actor-agnostic two-actor romantic kiss (normal) with sideways head tilt using native Project Hoomans anim_vars clips and opposite-facing tether.",
    style = "social_kiss",
    phase = "kiss",
    initiatorClip = "PNC_KissInitiator",
    partnerClip = "PNC_KissPartner",
    offsetForward = 0.36,
    durationMs = 4200,
    triggerEvent = "social_kiss",
    minAffinity = 50,
})
local socialKissShort = socialPairBlueprint({
    id = "social.kiss_short",
    label = "Romantic Kiss (Short Peck)",
    sceneType = "social_kiss_short",
    description = "Actor-agnostic two-actor quick peck kiss using native Project Hoomans anim_vars clips and opposite-facing tether.",
    style = "social_kiss_short",
    phase = "kiss",
    initiatorClip = "PNC_KissShortInitiator",
    partnerClip = "PNC_KissShortPartner",
    offsetForward = 0.36,
    durationMs = 2200,
    triggerEvent = "social_kiss_short",
    aliasTriggerEvent = "social_kiss",
    aliasTriggerPriority = 40,
    minAffinity = 45,
})
local socialKissLong = socialPairBlueprint({
    id = "social.kiss_long",
    label = "Romantic Kiss (Long Passionate)",
    sceneType = "social_kiss_long",
    description = "Actor-agnostic two-actor long passionate kiss with deepening head tilt and gentle sway using native Project Hoomans anim_vars clips.",
    style = "social_kiss_long",
    phase = "kiss",
    initiatorClip = "PNC_KissLongInitiator",
    partnerClip = "PNC_KissLongPartner",
    offsetForward = 0.36,
    durationMs = 6400,
    triggerEvent = "social_kiss_long",
    aliasTriggerEvent = "social_kiss",
    aliasTriggerPriority = 60,
    minAffinity = 65,
})
local socialKissForehead = socialPairBlueprint({
    id = "social.kiss_forehead",
    label = "Tender Kiss (Forehead)",
    sceneType = "social_kiss_forehead",
    description = "Actor-agnostic two-actor tender forehead kiss using native Project Hoomans anim_vars clips and opposite-facing tether.",
    style = "social_kiss_forehead",
    phase = "kiss",
    initiatorClip = "PNC_KissForeheadInitiator",
    partnerClip = "PNC_KissForeheadPartner",
    offsetForward = 0.36,
    durationMs = 3800,
    triggerEvent = "social_kiss_forehead",
    minAffinity = 40,
})
local socialHug = socialPairBlueprint({
    id = "social.hug",
    label = "Warm Hug",
    sceneType = "social_hug",
    description = "Actor-agnostic two-actor warm embrace hug using native Project Hoomans anim_vars clips and opposite-facing tether.",
    style = "social_hug",
    phase = "hug",
    initiatorClip = "PNC_HugInitiator",
    partnerClip = "PNC_HugPartner",
    offsetForward = 0.39,
    triggerEvent = "social_hug",
    minAffinity = 35,
})
Registry.Register(socialKiss.id, socialKiss)
Registry.Register(socialKissShort.id, socialKissShort)
Registry.Register(socialKissLong.id, socialKissLong)
Registry.Register(socialKissForehead.id, socialKissForehead)
Registry.Register(socialHug.id, socialHug)

-- Showcase v3 Blueprint 1: NPC-to-NPC Incapacitated Teammate Carry
Registry.Register("rescue.carry_incapacitated_npc", {
    id = "rescue.carry_incapacitated_npc",
    version = 3,
    definitionType = "opera",
    sceneType = "npc_rescue_carry",
    label = "Rescue Carry (Incapacitated NPC)",
    description = "Rescuer lifts and carries an incapacitated teammate using tethered locomotive beats and emergency combat drop.",
    actors = {
        actor_1 = {
            kind = "nearby_live_npc",
            allowedKinds = { "nearby_live_npc" },
            required = true,
            anchor = "carrier",
            label = "Carrier",
            allowedInitialStates = { "standing" },
        },
        actor_2 = {
            kind = "nearby_live_npc",
            allowedKinds = { "nearby_live_npc" },
            required = true,
            anchor = "passenger",
            label = "Incapacitated Teammate",
            stationary = true,
            allowedInitialStates = { "incapacitated", "standing" },
            coupling = {
                attachTo = "actor_1",
                offsetRight = 0,
                offsetForward = 0,
                offsetZ = 0,
                facingMode = "match",
                disableCollision = true,
                groundedCheck = false,
                blockVaulting = true,
                abstractCoMove = true,
            },
        },
    },
    anchorFrame = {
        origin = "target_actor",
        originActor = "actor_2",
        orientation = "lead_facing",
        tolerance = 0.75,
        allowOverlap = true,
        searchRadius = 3,
        movementStopDistance = 0.35,
        arrivalTolerance = 0.55,
        anchors = {
            carrier = { right = 0, forward = -0.45, z = 0, faceTarget = "actor_2" },
            passenger = { right = 0, forward = 0, z = 0, faceTarget = "actor_1" },
        },
    },
    beats = {
        {
            id = "lift",
            durationMs = 700,
            mode = "timed",
            phaseLock = "leader_track",
            tetherActive = true,
            disableCollision = true,
            interruptPolicy = "emergency_drop",
            tracks = {
                actor_1 = {
                    route = "anim_vars",
                    style = "carry_shoulder",
                    role = "Carrier",
                    phase = "lift",
                    clip = "PNC_CarryShoulderLift",
                },
                actor_2 = {
                    route = "anim_vars",
                    style = "carry_shoulder",
                    role = "Passenger",
                    phase = "lift",
                    clip = "PNC_CarriedShoulderLift",
                },
            },
        },
        {
            id = "carry",
            durationMs = 2000,
            mode = "locomotive",
            phaseLock = "leader_track",
            tetherActive = true,
            disableCollision = true,
            interruptPolicy = "emergency_drop",
            tracks = {
                actor_1 = {
                    route = "anim_vars",
                    style = "carry_shoulder",
                    role = "Carrier",
                    phase = "carry",
                    clip = "PNC_CarryShoulderWalk",
                },
                actor_2 = {
                    route = "anim_vars",
                    style = "carry_shoulder",
                    role = "Passenger",
                    phase = "carry",
                    clip = "PNC_CarriedShoulderWalk",
                },
            },
        },
        {
            id = "lower",
            durationMs = 600,
            mode = "timed",
            phaseLock = "leader_track",
            tetherActive = true,
            disableCollision = true,
            interruptPolicy = "emergency_drop",
            tracks = {
                actor_1 = {
                    route = "anim_vars",
                    style = "carry_shoulder",
                    role = "Carrier",
                    phase = "lower",
                    clip = "PNC_CarryShoulderLower",
                },
                actor_2 = {
                    route = "anim_vars",
                    style = "carry_shoulder",
                    role = "Passenger",
                    phase = "lower",
                    clip = "PNC_CarriedShoulderLower",
                },
            },
        },
    },
    triggers = {
        {
            event = "teammate_incapacitated",
            priority = 90,
            cooldownSec = 10,
            filters = { sameFaction = true, allowPlayer = false },
        },
    },
    playback = { defaultMode = "once", allowLoop = false, gapMs = 100 },
})

-- Showcase v3 Blueprint 2: Holding Hands (Grounded Side-by-Side Locomotive)
Registry.Register("social.hold_hands", {
    id = "social.hold_hands",
    version = 3,
    definitionType = "opera",
    sceneType = "social_handhold",
    label = "Hold Hands Walk",
    description = "Two actors walk side-by-side with grounded collision validation and phase-locked handhold animation.",
    actors = {
        actor_1 = {
            allowedKinds = { "local_player", "nearby_live_npc" },
            required = true,
            anchor = "left",
            label = "Leader",
        },
        actor_2 = {
            allowedKinds = { "local_player", "nearby_live_npc" },
            required = true,
            anchor = "right",
            label = "Partner",
            coupling = {
                attachTo = "actor_1",
                offsetRight = 0.55,
                offsetForward = 0,
                offsetZ = 0,
                facingMode = "match",
                disableCollision = true,
                groundedCheck = true,
                blockVaulting = true,
                abstractCoMove = true,
            },
        },
    },
    anchorFrame = {
        origin = "lead_actor",
        orientation = "lead_facing",
        tolerance = 0.75,
        allowOverlap = true,
        anchors = {
            left = { right = 0, forward = 0, z = 0, faceTarget = "actor_2" },
            right = { right = 0.55, forward = 0, z = 0, faceTarget = "actor_1" },
        },
    },
    beats = {
        {
            id = "walk_together",
            durationMs = 1500,
            mode = "locomotive",
            phaseLock = "leader_track",
            tetherActive = true,
            tracks = {
                actor_1 = {
                    byKind = {
                        local_player = {
                            route = "anim_vars",
                            style = "carry_handhold",
                            role = "Carrier",
                            phase = "carry",
                            clip = "PNC_CarryHandholdWalk",
                        },
                        nearby_live_npc = {
                            route = "anim_vars",
                            style = "carry_handhold",
                            role = "Carrier",
                            phase = "carry",
                            clip = "PNC_CarryHandholdWalk",
                        },
                    },
                },
                actor_2 = {
                    byKind = {
                        local_player = {
                            route = "anim_vars",
                            style = "carry_handhold",
                            role = "Passenger",
                            phase = "carry",
                            clip = "PNC_CarriedHandholdWalk",
                        },
                        nearby_live_npc = {
                            route = "anim_vars",
                            style = "carry_handhold",
                            role = "Passenger",
                            phase = "carry",
                            clip = "PNC_CarriedHandholdWalk",
                        },
                    },
                },
            },
        },
    },
    triggers = {
        {
            event = "escort_handhold",
            priority = 60,
            cooldownSec = 30,
            filters = { minAffinity = 40 },
        },
    },
    playback = { defaultMode = "loop", allowLoop = true, gapMs = 100 },
})

-- Showcase v3 Blueprint 3: Partner Dance (Sustained Phase-Locked Loop)
Registry.Register("social.dance_pair", {
    id = "social.dance_pair",
    version = 3,
    definitionType = "opera",
    sceneType = "social_dance",
    label = "Partner Dance",
    description = "Two actors face each other at sub-tile spacing and loop a phase-locked partner dance.",
    actors = {
        actor_1 = {
            allowedKinds = { "local_player", "nearby_live_npc" },
            required = true,
            anchor = "left",
            label = "Dancer 1",
        },
        actor_2 = {
            allowedKinds = { "local_player", "nearby_live_npc" },
            required = true,
            anchor = "right",
            label = "Dancer 2",
        },
    },
    anchorFrame = {
        origin = "lead_actor",
        orientation = "lead_facing",
        tolerance = 0.75,
        allowOverlap = true,
        anchors = {
            left = { right = -0.30, forward = 0, z = 0, faceTarget = "actor_2" },
            right = { right = 0.30, forward = 0, z = 0, faceTarget = "actor_1" },
        },
    },
    beats = {
        {
            id = "dance_loop",
            durationMs = 2400,
            mode = "sustained",
            phaseLock = "server_clock",
            disableCollision = true,
            tracks = {
                actor_1 = {
                    byKind = {
                        local_player = {
                            route = "anim_vars",
                            style = "partner_dance",
                            role = "Lead",
                            phase = "loop",
                            clip = "PNC_DanceLead",
                        },
                        nearby_live_npc = {
                            route = "anim_vars",
                            style = "partner_dance",
                            role = "Lead",
                            phase = "loop",
                            clip = "PNC_DanceLead",
                        },
                    },
                },
                actor_2 = {
                    byKind = {
                        local_player = {
                            route = "anim_vars",
                            style = "partner_dance",
                            role = "Follow",
                            phase = "loop",
                            clip = "PNC_DanceFollow",
                        },
                        nearby_live_npc = {
                            route = "anim_vars",
                            style = "partner_dance",
                            role = "Follow",
                            phase = "loop",
                            clip = "PNC_DanceFollow",
                        },
                    },
                },
            },
        },
    },
    triggers = {
        {
            event = "camp_dance",
            priority = 55,
            cooldownSec = 120,
            filters = { sameFaction = true },
        },
    },
    playback = { defaultMode = "loop", allowLoop = true, gapMs = 150 },
})

return true

