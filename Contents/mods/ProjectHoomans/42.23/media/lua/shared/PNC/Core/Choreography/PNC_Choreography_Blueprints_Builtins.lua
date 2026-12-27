-- Built-in Puppet Opera scene definitions.
-- The parent module owns normalization, validation, and the public registry.
PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Registry = PNC.Choreography.Blueprints
if type(Registry) ~= "table" or type(Registry.Register) ~= "function" then
    return false
end

Registry.Definitions = Registry.Definitions or {}

local function dedicatedSocialPairBlueprint(spec)
    local tracks = {}
    local actorDefinitions = {}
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
    for index, actorKind in ipairs(spec.actorKinds) do
        local actorID = "actor_" .. tostring(index)
        local anchor = index == 1 and "left" or "right"
        local roleName = index == 1 and "Initiator" or "Partner"
        local clipName = index == 1 and spec.initiatorClip or spec.partnerClip
        local def = {
            kind = actorKind,
            allowedKinds = { actorKind },
            required = true,
            anchor = anchor,
            label = roleName,
        }
        if index == 2 then
            def.coupling = {
                attachTo = "actor_1",
                offsetRight = 0,
                offsetForward = spec.offsetForward,
                offsetZ = 0,
                facingMode = "opposite",
                disableCollision = true,
                groundedCheck = true,
            }
        end
        actorDefinitions[actorID] = def
        tracks[actorID] = {
            route = "anim_vars",
            style = spec.style,
            role = roleName,
            phase = spec.phase,
            clip = clipName,
            nonCombat = true,
        }
    end
    local hasPlayer = false
    for index = 1, #spec.actorKinds do
        if spec.actorKinds[index] == "local_player" then
            hasPlayer = true
            break
        end
    end
    local baseFilters = {
        minAffinity = spec.minAffinity or 40,
        requirePlayer = hasPlayer,
        allowPlayer = hasPlayer,
        actorKinds = table.concat(spec.actorKinds, "+"),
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

local playerNPCKiss = dedicatedSocialPairBlueprint({
    id = "social.kiss_player_npc",
    label = "Player and NPC Kiss",
    sceneType = "player_npc_kiss",
    description = "Dedicated two-actor romantic kiss (normal) with sideways head tilt using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "local_player", "nearby_live_npc" },
    style = "social_kiss",
    phase = "kiss",
    initiatorClip = "PNC_KissInitiator",
    partnerClip = "PNC_KissPartner",
    offsetForward = 0.36,
    durationMs = 4200,
    triggerEvent = "social_kiss",
    minAffinity = 50,
})
local npcNPCKiss = dedicatedSocialPairBlueprint({
    id = "social.kiss_npc_npc",
    label = "NPC and NPC Kiss",
    sceneType = "npc_npc_kiss",
    description = "Dedicated two-actor romantic kiss (normal) with sideways head tilt using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "nearby_live_npc", "nearby_live_npc" },
    style = "social_kiss",
    phase = "kiss",
    initiatorClip = "PNC_KissInitiator",
    partnerClip = "PNC_KissPartner",
    offsetForward = 0.36,
    durationMs = 4200,
    triggerEvent = "social_kiss",
    minAffinity = 50,
})
local playerNPCKissShort = dedicatedSocialPairBlueprint({
    id = "social.kiss_short_player_npc",
    label = "Player and NPC Kiss (Short Peck)",
    sceneType = "player_npc_kiss_short",
    description = "Dedicated two-actor quick peck kiss using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "local_player", "nearby_live_npc" },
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
local npcNPCKissShort = dedicatedSocialPairBlueprint({
    id = "social.kiss_short_npc_npc",
    label = "NPC and NPC Kiss (Short Peck)",
    sceneType = "npc_npc_kiss_short",
    description = "Dedicated two-actor quick peck kiss using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "nearby_live_npc", "nearby_live_npc" },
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
local playerNPCKissLong = dedicatedSocialPairBlueprint({
    id = "social.kiss_long_player_npc",
    label = "Player and NPC Kiss (Long Passionate)",
    sceneType = "player_npc_kiss_long",
    description = "Dedicated two-actor long passionate kiss with deepening head tilt and gentle sway using native Project Hoomans anim_vars clips.",
    actorKinds = { "local_player", "nearby_live_npc" },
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
local npcNPCKissLong = dedicatedSocialPairBlueprint({
    id = "social.kiss_long_npc_npc",
    label = "NPC and NPC Kiss (Long Passionate)",
    sceneType = "npc_npc_kiss_long",
    description = "Dedicated two-actor long passionate kiss with deepening head tilt and gentle sway using native Project Hoomans anim_vars clips.",
    actorKinds = { "nearby_live_npc", "nearby_live_npc" },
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
local playerNPCKissForehead = dedicatedSocialPairBlueprint({
    id = "social.kiss_forehead_player_npc",
    label = "Player and NPC Kiss (Forehead)",
    sceneType = "player_npc_kiss_forehead",
    description = "Dedicated two-actor tender forehead kiss using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "local_player", "nearby_live_npc" },
    style = "social_kiss_forehead",
    phase = "kiss",
    initiatorClip = "PNC_KissForeheadInitiator",
    partnerClip = "PNC_KissForeheadPartner",
    offsetForward = 0.36,
    durationMs = 3800,
    triggerEvent = "social_kiss_forehead",
    minAffinity = 40,
})
local npcNPCKissForehead = dedicatedSocialPairBlueprint({
    id = "social.kiss_forehead_npc_npc",
    label = "NPC and NPC Kiss (Forehead)",
    sceneType = "npc_npc_kiss_forehead",
    description = "Dedicated two-actor tender forehead kiss using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "nearby_live_npc", "nearby_live_npc" },
    style = "social_kiss_forehead",
    phase = "kiss",
    initiatorClip = "PNC_KissForeheadInitiator",
    partnerClip = "PNC_KissForeheadPartner",
    offsetForward = 0.36,
    durationMs = 3800,
    triggerEvent = "social_kiss_forehead",
    minAffinity = 40,
})
local playerNPCHug = dedicatedSocialPairBlueprint({
    id = "social.hug_player_npc",
    label = "Player and NPC Hug",
    sceneType = "player_npc_hug",
    description = "Dedicated two-actor warm embrace hug using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "local_player", "nearby_live_npc" },
    style = "social_hug",
    phase = "hug",
    initiatorClip = "PNC_HugInitiator",
    partnerClip = "PNC_HugPartner",
    offsetForward = 0.39,
    triggerEvent = "social_hug",
    minAffinity = 35,
})
local npcNPCHug = dedicatedSocialPairBlueprint({
    id = "social.hug_npc_npc",
    label = "NPC and NPC Hug",
    sceneType = "npc_npc_hug",
    description = "Dedicated two-actor warm embrace hug using native Project Hoomans anim_vars clips and opposite-facing tether.",
    actorKinds = { "nearby_live_npc", "nearby_live_npc" },
    style = "social_hug",
    phase = "hug",
    initiatorClip = "PNC_HugInitiator",
    partnerClip = "PNC_HugPartner",
    offsetForward = 0.39,
    triggerEvent = "social_hug",
    minAffinity = 35,
})
Registry.Register(playerNPCKiss.id, playerNPCKiss)
Registry.Register(npcNPCKiss.id, npcNPCKiss)
Registry.Register(playerNPCKissShort.id, playerNPCKissShort)
Registry.Register(npcNPCKissShort.id, npcNPCKissShort)
Registry.Register(playerNPCKissLong.id, playerNPCKissLong)
Registry.Register(npcNPCKissLong.id, npcNPCKissLong)
Registry.Register(playerNPCKissForehead.id, playerNPCKissForehead)
Registry.Register(npcNPCKissForehead.id, npcNPCKissForehead)
Registry.Register(playerNPCHug.id, playerNPCHug)
Registry.Register(npcNPCHug.id, npcNPCHug)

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

