local T = require "tests/support/test"

local SHARED_ROOT =
    T.path("ProjectHoomans", "shared", "PNC/Core/Commands/")
local CLIENT_ROOT =
    T.path("ProjectHoomans", "client", "PNC/")

local records = {}
local broadcasts = {}
local marked = {}
local liveBodies = {}
local sentHome = {}
local releasedWorkers = {}
local activeLease
local fishingJob
local cancelledTaskCount = 0
local cancelledFishingCount = 0
local manualProvisionRequests = 0
local manualCorpseHaulRequests = 0
local encounterIntentCalls = {}
local validatedCampOrigin
local validatedCampRadius

local roomHint = {
    version = 1,
    source = "client_loaded_rooms",
    kind = "camp_site",
    scope = "room",
    siteScope = "room",
    siteID = "room:test-building:test-room",
    roomID = "test-room",
    buildingID = "test-building",
    roomType = "BEDROOM",
    roomBounds = { minX = 0, minY = 0, maxX = 10, maxY = 10, z = 0 },
    x = 4.5,
    y = 2.5,
    z = 0,
    radius = 32,
    score = 1,
}
local campfireHint = {
    version = 1,
    source = "client_loaded_campfire",
    kind = "campfire",
    scope = "campfire",
    siteScope = "campfire",
    campfireID = "campfire@test",
    x = 4.5,
    y = 2.5,
    z = 0,
    radius = 32,
    score = 1,
}

local function companion(id, owner, x)
    return {
        id = id,
        alive = true,
        tacticalClass = "colonist",
        recruited = true,
        ownerUsername = owner,
        ownerOnlineID = owner == "alice" and 7 or 8,
        affiliation = {
            factionID = owner == "alice"
                and "faction_alice" or "faction_bob",
        },
        presenceState = "live",
        x = x or 0,
        y = 0,
        z = 0,
        runtime = {},
    }
end

records.owned = companion("owned", "alice", 2)
records.owned_second = companion("owned_second", "alice", 6)
records.other_owner = companion("other_owner", "bob", 2)
records.far = companion("far", "alice", 40)
records.abstract = companion("abstract", "alice", 2)
records.abstract.presenceState = "abstract"
records.neutral = companion("neutral", "alice", 2)
records.neutral.tacticalClass = "neutral"
records.neutral.recruited = false

PNC = {
    Const = {
        TACTICAL_CLASS_COLONIST = "colonist",
        PRESENCE_LIVE = "live",
        ORDER_FOLLOW = "follow",
        ORDER_CAMP = "camp",
        ORDER_GUARD = "guard",
        CAMP_RADIUS = 3,
        COMPANION_COMMAND_RADIUS = 20,
        ATTACK_TYPE_AUTO = "auto",
        ATTACK_TYPE_MELEE = "melee",
        ATTACK_TYPE_RANGED = "ranged",
        ATTACK_TYPE_NONE = "none",
    },
    Core = {
        IsAuthority = function() return true end,
        Now = function() return 1234 end,
        DistanceSq = function(x1, y1, x2, y2)
            local dx = x2 - x1
            local dy = y2 - y1
            return dx * dx + dy * dy
        end,
    },
    Semantics = {
        CombatEncounterIntent = {
            Resolve = function(record, intent, eventRef, source, now)
                encounterIntentCalls[#encounterIntentCalls + 1] = {
                    id = record and record.id,
                    intent = intent,
                    eventRef = eventRef,
                    source = source,
                    now = now,
                }
                return eventRef == "horde:active", intent
            end,
        },
        CampSiteResolver = {
            ValidateClientSite = function(target, context)
                validatedCampOrigin = context and context.selectionOrigin
                validatedCampRadius = target and target.radius
                local hint = target and target.clientHint
                if type(hint) ~= "table" then
                    return nil, "camp_site_hint_required"
                end
                return {
                    kind = "camp_site",
                    scope = hint.scope or hint.siteScope or "room",
                    siteScope = hint.siteScope or hint.scope or "room",
                    siteID = hint.siteID,
                    roomID = hint.roomID,
                    buildingID = hint.buildingID,
                    roomType = hint.roomType,
                    roomBounds = hint.roomBounds,
                    campfireID = hint.campfireID,
                    x = hint.x,
                    y = hint.y,
                    z = hint.z,
                    label = hint.scope == "campfire"
                        and "campfire" or "bedroom",
                    risk = hint.scope == "campfire"
                        and "exposed" or "sheltered",
                    radius = 3,
                    resourceRadius = 12,
                    stopDistance = hint.scope == "campfire"
                        and 1.25 or 0.7,
                }
            end,
        },
    },
    Registry = {
        Get = function(id) return records[tostring(id)] end,
        GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
        ForEach = function(callback)
            local id
            local record
            for id, record in pairs(records) do callback(record, id) end
        end,
        MarkDirty = function(record, domain)
            marked[#marked + 1] = { id = record.id, domain = domain }
        end,
    },
    OrderSystem = {
        SetOrder = function(record, orderSpec)
            record.orderSpec = orderSpec
        end,
    },
    Network = {
        BroadcastRecord = function(record, reason)
            broadcasts[#broadcasts + 1] = {
                id = record.id,
                reason = reason,
            }
        end,
    },
    Equipment = {
        Describe = function(record)
            return {
                combatModeResolved = record.weaponMode,
                weaponStatus = tostring(record.weaponMode) .. "_ready",
            }
        end,
    },
    HomeDutyService = {
        SendHome = function(record, _, reason, options)
            sentHome[#sentHome + 1] = {
                id = record.id,
                reason = reason,
                options = options,
            }
            return true, "RETURNING_HOME"
        end,
    },
    WorkService = {
        Commands = {
            ReleaseWorker = function(id, reason)
                releasedWorkers[#releasedWorkers + 1] = {
                    id = id,
                    reason = reason,
                }
                records[tostring(id)].runtime.workOrderId = nil
                return true
            end,
        },
    },
    ProvisionScheduler = {
        RequestManual = function(record)
            manualProvisionRequests = manualProvisionRequests + 1
            record.manualProvisionRequested = true
            return true, "provision_grabbed"
        end,
    },
    CorpseHaulService = {
        RequestManual = function(record)
            manualCorpseHaulRequests = manualCorpseHaulRequests + 1
            record.manualCorpseHaulRequested = true
            return true, "CORPSE_HAUL_ORDER_FORCED"
        end,
    },
}
PNC.ConvoEngine = PNC.ConvoEngine or {}

T.load(SHARED_ROOT .. "PNC_CompanionCommandRegistry.lua")
T.load(SHARED_ROOT .. "PNC_CompanionCommandDefinitions.lua")
T.load("ProjectHoomans", "shared",
    "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua")
T.load("ProjectHoomans", "shared",
    "PNC/ConvoEngine/Dialogue/RealizationAuthority.lua")
T.load("ProjectHoomans", "shared",
    "PNC/ConvoEngine/CompanionSpeech.lua")
T.truthy(PNC.CompanionCommands.Get("manual_eat"),
    "manual eat command is registered")
T.truthy(PNC.CompanionCommands.Get("manual_drink"),
    "manual drink command is registered")
T.truthy(PNC.CompanionCommands.Get("manual_refill"),
    "manual water refill command is registered")
T.truthy(PNC.CompanionCommands.Get("manual_sleep"),
    "manual sleep command is registered")
T.truthy(PNC.CompanionCommands.Get("manual_provision"),
    "manual provision command is registered")
T.truthy(PNC.CompanionCommands.Get("manual_corpse_haul"),
    "manual corpse haul command is registered")
T.truthy(string.find(
    PNC.CompanionCommands.Get("camp").llmDescription,
    "stay here for now",
    1,
    true
), "camp command intent metadata is registered")
T.truthy(string.find(
    PNC.CompanionCommands.Get("camp").llmDescription,
    "room or campfire",
    1,
    true
), "camp command site metadata is registered")
T.equal(PNC.CompanionCommands.Get("manual_sleep").contextOnly, true,
    "manual sleep stays out of the radial command list")
local playerCommand = PNC.ConvoEngine.CompanionSpeech.ResolvePlayerCommand(
    "follow",
    "valid",
    {
        requestID = "command-semantic-1",
        renderTokens = { name = "Walker Sage", names = "Walker Sage" },
    }
)
T.truthy(playerCommand, "built-in player semantic realization missing")
T.equal(playerCommand.realizationID, "semantic.command.player.follow",
    "player command meaning is selected by the semantic pool")
T.equal(playerCommand.responsePlanID, "semantic.command.player",
    "player command carries its semantic response plan")
T.equal(playerCommand.contentOwner,
    "projecthoomans.dialogue_content.commands_emotes",
    "player command wording has canonical Dialogue Content ownership")
T.truthy(string.find(playerCommand.fallback, "Walker Sage", 1, true),
    "player command realization omitted companion name")

local campNone = PNC.ConvoEngine.CompanionSpeech.ResolvePlayerCommand(
    "camp", "none", { requestID = "command-semantic-2" }
)
T.equal(campNone.realizationID, "semantic.command.player.camp_none",
    "camp without a site keeps the semantic none outcome")
T.equal(campNone.fallback, "...",
    "camp without an NPC retains the accepted ellipsis wording")

local npcReply = PNC.ConvoEngine.CompanionSpeech.ResolveNPCCommand(
    "camp", "invalid", { requestID = "command-semantic-3" }
)
T.equal(npcReply.realizationID, "semantic.command.reply.camp_rejected",
    "NPC command rejection uses the semantic rejection variant")
local campReplyText = string.lower(tostring(npcReply.fallback or ""))
T.truthy(
    string.find(campReplyText, "safe", 1, true)
        or string.find(campReplyText, "shelter", 1, true)
        or string.find(campReplyText, "campfire", 1, true)
        or string.find(campReplyText, "exposed", 1, true)
        or string.find(campReplyText, "open", 1, true)
        or string.find(campReplyText, "danger", 1, true),
    "camp rejection realization explains why the selected site is unsafe")

local player = {
    getUsername = function() return "alice" end,
    getOnlineID = function() return 7 end,
    getX = function() return 0 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    isDead = function() return false end,
}

liveBodies.owned = {
    isDead = function() return false end,
    getX = function() return 3.5 end,
    getY = function() return 1.5 end,
    getZ = function() return 0 end,
}
liveBodies.owned_second = {
    isDead = function() return false end,
    getX = function() return 6 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
}

-- Single-player factions use the slot account key, not the display username.
PNC.PlayerCharacters = {
    GetCharacterUUID = function() return "char_alice" end,
    Registry = {
        byUUID = {
            char_alice = {
                accountKey = "sp_slot_0",
                accountIdentity = "alice",
            },
        },
    },
}
PNC.TaskLeaseService = {
    ForNPC = function(id)
        return activeLease and activeLease.npcId == id
            and activeLease or nil
    end,
}
PNC.Tasking = {
    Commands = {
        CancelForNPC = function(id)
            cancelledTaskCount = cancelledTaskCount + 1
            activeLease = nil
            return true, "LEASE_RELEASED"
        end,
    },
}
PNC.FishingService = {
    GetJob = function(id)
        return fishingJob and fishingJob.npcId == id and fishingJob or nil
    end,
    CancelJob = function(id)
        cancelledFishingCount = cancelledFishingCount + 1
        fishingJob.active = false
        return true, "fishing_task_cancelled"
    end,
}
PNC.EntityRef = {
    ForPlayerIdentity = function(account, uuid)
        return "player:" .. tostring(account) .. ":" .. tostring(uuid)
    end,
}
PNC.Factions = {
    Registry = {
        byID = {
            faction_alice = {
                ownerPlayerKey = "player:sp_slot_0:char_alice",
                playerMemberKeys = {
                    ["player:sp_slot_0:char_alice"] = true,
                },
            },
        },
    },
    Get = function(id)
        return PNC.Factions.Registry.byID[id]
    end,
}
records.owned.affiliation = { factionID = "faction_alice" }
T.equal(PNC.CompanionCommands.IsOwnedByPlayer(records.owned, player),
    true, "single-player faction ownership uses canonical account key")

local combatAffected, combatReason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "combat_engage",
    encounterEpisodeID = "horde:active",
})
T.equal(combatAffected, 1,
    "valid transient combat intent affects exactly one owned companion")
T.equal(combatReason, "commanded",
    "successful transient intent uses the normal companion command receipt")
T.equal(encounterIntentCalls[1].eventRef, "horde:active",
    "server command forwards active encounter identity")
T.equal(encounterIntentCalls[1].source, "semantic_command",
    "server command records semantic source")
T.equal(records.owned.attackType, nil,
    "transient combat command never mutates permanent attackType")

local staleAffected, staleReason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "combat_hold",
    encounterEpisodeID = "horde:stale",
})
T.equal(staleAffected, 0, "stale tactical command is rejected")
T.equal(staleReason, "hold",
    "stubbed encounter owner surfaces rejected stale result without order mutation")

PNC.FacilityJobs = {
    ToggleManual = function()
        return false, "WATER_CONTAINER_FULL"
    end,
}
local manualRefillAffected, manualRefillReason = PNC.CompanionCommands.Execute(
    player, { id = "owned", commandID = "manual_refill" })
T.equal(manualRefillAffected, 0,
    "manual refill rejection reports no affected companion")
T.equal(manualRefillReason, "WATER_CONTAINER_FULL",
    "manual refill preserves the facility rejection reason")
PNC.FacilityJobs = nil

T.equal(#PNC.CompanionCommands.List(), 21, "registered command count")
T.equal(PNC.CompanionCommands.Get("scavenge_nearby").clientOnly, true,
    "scavenge command opens its client setup UI")
T.equal(#PNC.CompanionCommands.ListGroups(), 3,
    "registered command group count")

local provisionAffected, provisionReason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "manual_provision",
})
T.equal(provisionAffected, 1, "manual provision command target count")
T.equal(provisionReason, "commanded", "manual provision command result")
T.equal(manualProvisionRequests, 1,
    "manual provision uses the provision scheduler")
T.equal(records.owned.manualProvisionRequested, true,
    "manual provision targets the selected companion")

local corpseAffected, corpseReason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "manual_corpse_haul",
})
T.equal(corpseAffected, 1, "manual corpse haul command target count")
T.equal(corpseReason, "commanded", "manual corpse haul command result")
T.equal(manualCorpseHaulRequests, 1,
    "manual corpse haul uses the corpse haul service")
T.equal(records.owned.manualCorpseHaulRequested, true,
    "manual corpse haul targets the selected companion")

local requestManual = PNC.CorpseHaulService.RequestManual
PNC.CorpseHaulService.RequestManual = function()
    return false, "NPC_NOT_AT_HOME"
end
local rejectedCorpseAffected, rejectedCorpseReason =
    PNC.CompanionCommands.Execute(player, {
        id = "owned", commandID = "manual_corpse_haul",
    })
T.equal(rejectedCorpseAffected, 0,
    "manual corpse rejection reports no affected companion")
T.equal(rejectedCorpseReason, "NPC_NOT_AT_HOME",
    "manual corpse rejection preserves the service reason")
PNC.CorpseHaulService.RequestManual = requestManual
T.equal(
    PNC.CompanionCommands.GetAttackTypeDefinition("auto").icon,
    "media/ui/Emotes/PNC_EmoteAttackAuto.png",
    "auto attack icon"
)
T.equal(
    PNC.CompanionCommands.GetAttackTypeDefinition("melee").icon,
    "media/ui/Emotes/PNC_EmoteAttackMelee.png",
    "melee attack icon"
)
T.equal(
    PNC.CompanionCommands.GetAttackTypeDefinition("ranged").icon,
    "media/ui/Emotes/PNC_EmoteAttackRanged.png",
    "ranged attack icon"
)
local affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "stay",
})
T.equal(affected, 1, "targeted companion command")
T.equal(reason, "commanded", "targeted companion result")
T.equal(records.owned.orderSpec.kind, "guard", "stay order")
T.equal(records.owned.orderSpec.x, 3.5, "stay live-body anchor x")
T.equal(records.owned.orderSpec.y, 1.5, "stay live-body anchor y")

affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "camp",
    campSiteHint = roomHint,
})
T.equal(affected, 1, "room camp command target count")
T.equal(reason, "commanded", "room camp command result")
T.equal(records.owned.orderSpec.kind, "camp", "room camp order")
T.equal(records.owned.orderSpec.x, roomHint.x, "room camp hint anchor x")
T.equal(records.owned.orderSpec.y, roomHint.y, "room camp hint anchor y")
T.equal(records.owned.orderSpec.radius, 3, "indoor camp order radius")
T.equal(records.owned.orderSpec.scope, "room", "room camp scope")
T.equal(records.owned.orderSpec.siteID, roomHint.siteID,
    "room camp keeps authoritative site identity")
T.equal(validatedCampOrigin, player,
    "server camp validation incorrectly used the companion as origin")
T.equal(validatedCampRadius, 32,
    "camp validation confused command range with site discovery range")

affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "camp",
    campSiteHint = campfireHint,
})
T.equal(affected, 1, "campfire player camp command target count")
T.equal(reason, "commanded", "campfire player camp command result")
T.equal(records.owned.orderSpec.scope, "campfire", "campfire camp scope")
T.equal(records.owned.orderSpec.campfireID, campfireHint.campfireID,
    "campfire camp keeps the authoritative fire identity")

local priorCampOrder = records.owned.orderSpec
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "camp",
})
T.equal(affected, 0, "camp without a client site hint is rejected")
T.equal(reason, "camp_site_hint_required",
    "camp without a hint reports the bounded admission reason")
T.equal(records.owned.orderSpec, priorCampOrder,
    "missing camp hint does not replace the existing order")

-- Faction behavior is a server-owned order producer, not a player command.
-- It remains able to create an outdoor camp order when its policy requires it.
PNC.OrderSystem.SetOrder(records.neutral, {
    kind = "camp", x = 2, y = 2, z = 0,
})
T.equal(records.neutral.orderSpec.kind, "camp",
    "faction-owned order path can override the player camp restriction")

affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "camp",
    campSiteHint = roomHint,
})
T.equal(affected, 1, "camp command target count")
T.equal(reason, "commanded", "camp command result")
T.equal(records.owned.orderSpec.kind, "camp", "camp order")
T.equal(records.owned.orderSpec.x, roomHint.x, "camp room anchor x")
T.equal(records.owned.orderSpec.y, roomHint.y, "camp room anchor y")
T.equal(records.owned.orderSpec.radius, 3, "camp order radius")

-- Server-owned negative permission controls: rejected requests must not
-- replace orders or broadcast a dirty authoritative state.
local neutralOrderBeforeDenied = records.neutral.orderSpec
local otherOwnerOrderBeforeDenied = records.other_owner.orderSpec
local markedBeforeDenied = #marked
local broadcastsBeforeDenied = #broadcasts
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "neutral",
    commandID = "follow",
})
T.equal(affected, 0, "neutral NPC command rejected")
T.equal(reason, "not_companion", "neutral rejection reason")

affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "other_owner",
    commandID = "follow",
})
T.equal(affected, 0, "other player's companion rejected")
T.equal(reason, "not_owner", "ownership rejection reason")

for _, rejected in ipairs({
    { id = "neutral", reason = "not_companion" },
    { id = "other_owner", reason = "not_owner" },
}) do
    affected, reason = PNC.CompanionCommands.Execute(player, {
        id = rejected.id,
        commandID = "stay",
    })
    T.equal(affected, 0, "unauthorized stay rejected by production server")
    T.equal(reason, rejected.reason, "unauthorized stay reason is preserved")
end
T.equal(records.neutral.orderSpec, neutralOrderBeforeDenied,
    "server rejection does not replace neutral NPC order")
T.equal(records.other_owner.orderSpec, otherOwnerOrderBeforeDenied,
    "server rejection does not replace other owner's order")
T.equal(#marked, markedBeforeDenied,
    "server rejection produces no authoritative dirty writes")
T.equal(#broadcasts, broadcastsBeforeDenied,
    "server rejection produces no record broadcasts")

affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "attack_ranged",
    scope = "closest",
    radius = 200,
})
T.equal(affected, 1, "closest command affects one nearby companion")
T.equal(records.owned.orderSpec.kind, "camp",
    "attack type changed movement order")
T.equal(records.owned.weaponMode, "ranged", "ranged attack mode")
T.equal(records.owned.attackType, "ranged", "ranged attack type")
T.equal(records.owned_second.attackType, nil,
    "closest attack type changed a second companion")
T.equal(records.owned.runtime.combatModeResolved, "ranged",
    "attack type equipment state refresh")
T.equal(records.far.attackType, nil, "bulk radius bypassed server maximum")
T.equal(records.abstract.attackType, nil, "abstract companion was commanded")
affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "attack_auto",
    scope = "group",
})
T.equal(affected, 0, "group attack type was accepted")
T.equal(reason, "personalized_command",
    "group attack type rejection reason")
affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "attack_none",
    scope = "group",
})
T.equal(affected, 2, "group attack_none applies to all nearby companions")
T.equal(records.owned.attackType, "none", "group attack_none updated closest companion")
T.equal(records.owned_second.attackType, "none", "group attack_none updated second companion")
records.owned.attackType = "auto"
records.owned_second.attackType = "auto"
records.owned.orderSpec = { kind = "follow" }
records.owned_second.orderSpec = { kind = "follow" }
affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "attack_none",
    scope = "closest",
})
T.equal(affected, 2, "closest attack_none cascades to whole following squad")
T.equal(records.owned.attackType, "none", "squad follower effect updated primary follower")
T.equal(records.owned_second.attackType, "none", "squad follower effect updated second follower")
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "scavenge_nearby",
})
T.equal(affected, 0, "server executed client-only scavenge command")
T.equal(reason, "client_action_required",
    "client-only scavenge rejection reason")
affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "follow",
    scope = "group",
})
T.equal(affected, 2, "group movement command target count")
T.equal(records.owned.orderSpec.kind, "follow",
    "group follow did not update closest companion")
T.equal(records.owned_second.orderSpec.kind, "follow",
    "group follow did not update second companion")
-- Abstract Follow Me remains radio-gated for immersion. Without the relay the
-- order is rejected; with both radios active it is accepted while the NPC is
-- still abstract, so the abstract movement tick can chase the player.
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "abstract",
    commandID = "follow",
})
T.equal(affected, 0, "abstract Follow Me bypassed the radio relay")
T.equal(reason, "not_live", "abstract Follow Me radio rejection reason")

PNC.CommandRelayGate = {
    RELAY = "radio_relay",
    Evaluate = function() return true, "radio_relay" end,
}
PsychopatzCore = {
    RadioDeviceState = {
        FindActivePlayerDevice = function() return {} end,
    },
}
Equipment = {
    RadioGear = {
        HasEquipped = function(record)
            return record == records.abstract
        end,
    },
}
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "abstract",
    commandID = "follow",
})
T.equal(affected, 1, "radio-relayed abstract Follow Me was rejected: "
    .. tostring(reason))
T.equal(reason, "commanded", "radio-relayed abstract Follow Me result")
T.equal(records.abstract.orderSpec.kind, "follow",
    "radio-relayed abstract Follow Me did not install a follow order")
PNC.CommandRelayGate = nil
PsychopatzCore = nil
Equipment = nil

-- Group camp consumes the client-discovered candidate ids, then applies the
-- server's live/materialized/radius gate. Abstract and far followers remain
-- on their existing follow order instead of receiving a camp they cannot
-- physically execute.
records.far.orderSpec = {
    kind = "follow", ownerUsername = "alice", ownerOnlineID = 7,
}
records.abstract.orderSpec = {
    kind = "follow", ownerUsername = "alice", ownerOnlineID = 7,
}
PNC.CampZoneService = {
    BuildGroup = function(_, recipients, options)
        T.equal(#recipients, 2,
            "group camp passed a non-materialized recipient to allocation")
        T.equal(options.rootOnly, true,
            "group camp allocation is bounded to the validated root zone")
        return {
            revision = 9,
            assignments = {
                owned = {
                    zoneID = roomHint.siteID,
                    zoneLabel = "bedroom",
                    needKind = "social",
                    reason = "social_rotation",
                    score = 10,
                    assignmentRevision = 9,
                    zone = roomHint,
                },
                owned_second = {
                    zoneID = "room:test-building:kitchen",
                    zoneLabel = "kitchen",
                    needKind = "food",
                    reason = "need_food",
                    score = 20,
                    assignmentRevision = 9,
                    zone = {
                        kind = "camp_site", scope = "room", siteScope = "room",
                        siteID = "room:test-building:kitchen",
                        roomID = "kitchen", buildingID = "test-building",
                        roomType = "KITCHEN", roomName = "kitchen",
                        roomBounds = { minX = 5, minY = 0, maxX = 10, maxY = 10, z = 0 },
                        x = 7.5, y = 2.5, z = 0, label = "kitchen",
                        radius = 3, resourceRadius = 12,
                    },
                },
            },
        }
    end,
}
affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "camp", scope = "group", campSiteHint = roomHint,
    targetIDs = { "owned", "owned_second", "far", "abstract" },
})
T.equal(affected, 2, "group camp affects nearby materialized followers")
T.equal(reason, "commanded", "group camp result")
T.equal(records.owned.orderSpec.kind, "camp",
    "group camp stopped the nearby follower")
T.equal(records.owned_second.orderSpec.kind, "camp",
    "group camp stopped the second nearby follower")
T.equal(records.owned_second.orderSpec.campId, records.owned.orderSpec.campId,
    "group camp uses one shared group identity")
T.equal(records.owned_second.orderSpec.siteID,
    "room:test-building:kitchen",
    "group camp did not apply the per-NPC zone")
T.equal(records.owned_second.orderSpec.zoneLabel, "kitchen",
    "group camp did not preserve the assigned zone label")
T.equal(records.owned_second.orderSpec.campRootSiteID, roomHint.siteID,
    "group camp lost the validated root site")
T.equal(records.far.orderSpec.kind, "follow",
    "group camp rejected the distant follower")
T.equal(records.abstract.orderSpec.kind, "follow",
    "group camp rejected the abstract follower")
records.owned.runtime.workOrderId = "work-1"
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "return_home",
})
T.equal(affected, 1, "single go-home command target count")
T.equal(sentHome[#sentHome].id, "owned", "single go-home target")
T.equal(sentHome[#sentHome].reason, "companion_command",
    "single go-home source")
T.truthy(sentHome[#sentHome].options
    and sentHome[#sentHome].options.allowFollowOverride == true,
    "player go-home explicitly overrides the follower owner")
T.equal(releasedWorkers[#releasedWorkers].id, "owned",
    "go-home command released active work")

activeLease = { npcId = "owned", sourceDomain = "fishing" }
fishingJob = { npcId = "owned", active = true }
local taskAffected, taskReason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "return_home",
})
T.equal(taskAffected, 1, "go-home can preempt an active fishing task")
T.equal(taskReason, "commanded", "go-home after fishing task result")
T.equal(cancelledTaskCount, 1,
    "go-home cancels the tasking lease before travel")
T.equal(cancelledFishingCount, 1,
    "go-home cancels a persisted fishing job fallback")
affected, reason = PNC.CompanionCommands.Execute(player, {
    commandID = "return_home",
    scope = "group",
})
T.equal(affected, 2, "all-nearby go-home target count")
T.equal(reason, "commanded", "all-nearby go-home result")
records.owned.runtime.attackAction = { finishAt = 9999 }
affected, reason = PNC.CompanionCommands.Execute(player, {
    id = "owned",
    commandID = "attack_none",
})
T.equal(affected, 1, "don't attack command")
T.equal(records.owned.attackType, "none", "don't attack preference")
T.equal(records.owned.orderSpec.kind, "camp",
    "don't attack preserved movement order")
T.equal(records.owned.runtime.attackAction, nil,
    "don't attack cancelled committed attack")
T.equal(PNC.CompanionCommands.IsCurrent(records.owned, "attack_none"),
    true, "current attack type")
T.truthy(#broadcasts >= 2, "companion changes were not broadcast")

local spoken = {}
player.Say = function(_, text)
    spoken[#spoken + 1] = text
end
player.playEmote = function() end
PNC.CompanionCommandPresentation = nil
T.load(T.path("ProjectHoomans", "client", "PNC/Knowledge/PNC_NPCIdentityPresentation.lua"))
package.preload["PNC/Knowledge/PNC_NPCIdentityPresentation"] =
    function() return PNC.NPCIdentityPresentation end
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
local commandCatalog = Json.Decode(T.read(
    "ProjectHoomans",
    "common_mod",
    "media/translation/EN/Conversation/Text/convo/ConvoEngine_command.json"
)) or {}
PNC.Translation = PNC.Translation or {}
PNC.Translation.GetKey = function(key, fallback)
    local val = commandCatalog[key]
    if type(val) == "string" and val ~= "" then return val end
    return fallback or key or ""
end

T.load(CLIENT_ROOT .. "Commands/PNC_CompanionCommandPresentation.lua")
for i = 1, 8 do
    PNC.CompanionCommandPresentation.ShowPlayerSpeech(
        player,
        "follow",
        {
            eventID = "command-player-" .. tostring(i),
            target = { displayName = "Walker Sage" },
        }
    )
end
local spokenVariants = {}
for i = 1, #spoken do
    T.truthy(string.find(spoken[i], "Walker Sage", 1, true),
        "presented player flavor omitted target name")
    spokenVariants[spoken[i]] = true
end
local spokenVariantCount = 0
for _ in pairs(spokenVariants) do
    spokenVariantCount = spokenVariantCount + 1
end
T.truthy(spokenVariantCount >= 2,
    "presented player flavor remained repetitive")

local npcSpeech = {}
local spokenBeforeRejection = #spoken
liveBodies.owned.Say = function(_, text)
    npcSpeech[#npcSpeech + 1] = text
end
T.equal(PNC.CompanionCommandPresentation.ShowCommandRejection(
    player,
    liveBodies.owned,
    "camp",
    "camp_requires_building",
    { target = records.owned, seed = "camp-rejection" }
), true, "camp rejection flavor was not presented")
T.truthy(#spoken > spokenBeforeRejection,
    "camp rejection did not make the player speak")
T.truthy(string.find(spoken[#spoken], "safe", 1, true)
    or string.find(spoken[#spoken], "shelter", 1, true)
    or string.find(spoken[#spoken], "campfire", 1, true)
    or string.find(spoken[#spoken], "site", 1, true),
    "camp rejection player speech did not explain the missing site")
T.truthy(string.find(npcSpeech[#npcSpeech], "safe", 1, true)
    or string.find(npcSpeech[#npcSpeech], "shelter", 1, true)
    or string.find(npcSpeech[#npcSpeech], "campfire", 1, true)
    or string.find(npcSpeech[#npcSpeech], "site", 1, true)
    or string.find(npcSpeech[#npcSpeech], "exposed", 1, true)
    or string.find(npcSpeech[#npcSpeech], "open", 1, true)
    or string.find(npcSpeech[#npcSpeech], "danger", 1, true),
    "camp rejection speech did not explain the missing site")

local campExchangePlayerSpeech = #spoken
local campExchangeNPCSpeech = #npcSpeech
T.equal(PNC.CompanionCommandPresentation.ShowCampInteraction(
    player,
    records.owned,
    { records.owned },
    "invalid",
    { seed = "camp-invalid-exchange" }
), true, "invalid camp exchange was not presented")
T.truthy(#spoken > campExchangePlayerSpeech,
    "invalid camp exchange omitted the player proposal")
T.truthy(#npcSpeech > campExchangeNPCSpeech,
    "invalid camp exchange omitted the NPC response")

local validExchangePlayerSpeech = #spoken
local validExchangeNPCSpeech = #npcSpeech
T.equal(PNC.CompanionCommandPresentation.ShowCampInteraction(
    player,
    records.owned,
    { records.owned },
    "valid",
    { seed = "camp-valid-exchange" }
), true, "valid camp exchange was not presented")
T.truthy(#spoken > validExchangePlayerSpeech,
    "valid camp exchange omitted the player proposal")
T.truthy(#npcSpeech > validExchangeNPCSpeech,
    "valid camp exchange omitted the NPC response")

T.equal(PNC.CompanionCommandPresentation.ShowCampInteraction(
    player,
    nil,
    {},
    "none",
    { seed = "camp-no-npc" }
), true, "empty camp exchange was not presented")
T.equal(spoken[#spoken], "...",
    "empty camp exchange did not use the ellipsis flavor")

local registeredProvider
local sent = {}
local played = {}

local function newMenu()
    local menu = { options = {} }
    function menu:addOption(name, target, callback)
        local option = { name = name, target = target, callback = callback }
        self.options[#self.options + 1] = option
        return option
    end
    function menu:addSubMenu(option, submenu)
        option.submenu = submenu
    end
    return menu
end

PNC.ContextHub = {
    RegisterProvider = function(provider) registeredProvider = provider end,
    ApplyOptionPresentation = function(option, state)
        option.notAvailable = state.disabled == true
            and state.color == "bad"
        return option
    end,
}
PNC.Client = {
    SendCompanionCommand = function(commandID, npcId)
        sent[#sent + 1] = { commandID = commandID, npcId = npcId }
        return true
    end,
}
PNC.CompanionCommandPresentation = {
    PlayCommand = function(_, commandID, target)
        played[#played + 1] = {
            commandID = commandID,
            target = target,
        }
        return true
    end,
}
ISContextMenu = { getNew = function() return newMenu() end }
getText = function(key) return key end
getTexture = function(path) return path end

T.load(CLIENT_ROOT
    .. "UI/Context/Providers/PNC_ContextProvider_Commands.lua")

local ownedSnapshot = {
    id = "client_owned",
    alive = true,
    tacticalClass = "colonist",
    recruited = true,
    presenceState = "live",
    x = 1,
    y = 0,
    z = 0,
    displayName = "Walker Sage",
    attackType = "none",
    affiliation = { factionID = "faction_alice" },
    characterWindow = { ownerUsername = "alice" },
}

local selectedZombie = {
    getX = function() return 2 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    getModData = function() return { PNC_UUID = "client_owned" } end,
}
local movingObjects = {
    size = function() return 1 end,
    get = function() return selectedZombie end,
}
local selectedSquare = {
    getX = function() return 2 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    getMovingObjects = function() return movingObjects end,
}
PNC.Network.ClientState = {
    snapshots = { client_owned = ownedSnapshot },
}
PNC.Registry.FindRecordByZombie = function() return nil end
instanceof = function() return true end
getCell = function()
    return { getGridSquare = function() return nil end }
end
T.load(CLIENT_ROOT .. "UI/Context/PNC_NPCSelection.lua")
local selectedEntries = PNC.NPCSelection.CollectNearbyNPCs(
    player,
    { { getSquare = function() return selectedSquare end } },
    3
)
T.equal(#selectedEntries, 1, "multiplayer snapshot NPC selection")
T.equal(selectedEntries[1].snapshot, ownedSnapshot,
    "live body selection discarded authoritative client snapshot")

T.equal(registeredProvider.isEnabled(
    selectedEntries[1],
    player
), true, "owned companion context provider")
T.equal(registeredProvider.isEnabled(
    { id = "neutral", snapshot = records.neutral },
    player
), false, "neutral context provider hidden")

local context = newMenu()
registeredProvider.addOptions(
    context,
    selectedEntries[1],
    player
)
T.equal(context.options[1].name, "Companion Commands",
    "context command root")
T.equal(#context.options[1].submenu.options, 7,
    "movement/storage commands and nested attack root (semantic camp is chat-only)")
T.equal(context.options[1].submenu.options[3].name, "Go Home",
    "context go-home command")
local scavengeOpt, attackOpt
for _, opt in ipairs(context.options[1].submenu.options) do
    if opt.name == "Scavenge Nearby" then scavengeOpt = opt end
    if opt.name == "Attack Type" then attackOpt = opt end
end
T.truthy(scavengeOpt, "context scavenge command")
T.truthy(attackOpt, "nested attack type root")
local attackOptions = attackOpt.submenu.options
T.equal(#attackOptions, 4, "attack type definitions")
T.equal(attackOptions[4].notAvailable, true,
    "current attack type is disabled and red")
T.equal(
    attackOpt.iconTexture,
    "media/ui/Emotes/PNC_EmoteAttackNone.png",
    "context attack type icon did not reflect current setting"
)
attackOptions[3].callback()
T.equal(sent[1].commandID, "attack_ranged",
    "context command dispatch")
T.equal(sent[1].npcId, "client_owned",
    "context targeted companion")
T.equal(played[1].commandID, "attack_ranged",
    "context command visual emote")
T.equal(played[1].target.id, "client_owned",
    "context flavor target")

local radialSent = {}
local originalVisual
local displayed = 0
local radialSlices = {}
local radialFlavor
ISEmoteRadialMenu = {
    menu = {},
    icons = {},
    init = function()
        ISEmoteRadialMenu.menu = {}
        ISEmoteRadialMenu.icons = {}
    end,
    emote = function(_, emote)
        originalVisual = emote
        return emote
    end,
    fillMenu = function(self, submenu)
        local menu = getPlayerRadialMenu(self.playerNum or 0)
        local key
        local label
        menu:clear()
        for key, label in pairs(
            ISEmoteRadialMenu.menu[submenu].subMenu
        ) do
            menu:addSlice(
                label,
                ISEmoteRadialMenu.icons[key],
                self.emote,
                self,
                key
            )
        end
        menu:addSlice(
            "Back",
            ISEmoteRadialMenu.icons.back,
            self.fillMenu,
            self,
            nil
        )
        originalVisual = submenu
    end,
    display = function()
        displayed = displayed + 1
    end,
}
getSpecificPlayer = function() return player end
getPlayerRadialMenu = function()
    return {
        clear = function()
            radialSlices = {}
        end,
        addSlice = function(_, label, icon, callback, target, value)
            radialSlices[#radialSlices + 1] = {
                label = label,
                icon = icon,
                callback = callback,
                target = target,
                value = value,
            }
        end,
    }
end
package.preload["ISUI/ISEmoteRadialMenu"] = function()
    return ISEmoteRadialMenu
end
PNC.CompanionCommandEmotes = nil
PNC.Client.SendCompanionCommand = function(commandID, npcId, scope)
    radialSent[#radialSent + 1] = {
        commandID = commandID,
        npcId = npcId,
        scope = scope,
    }
    return true
end
PNC.CompanionCommandPresentation.ShowPlayerSpeech =
    function(_, commandID, contextData)
        radialFlavor = {
            commandID = commandID,
            context = contextData,
        }
        return true
    end

T.load(CLIENT_ROOT .. "Commands/PNC_CompanionCommandEmotes.lua")

PNC.Network.ClientState.snapshots.roster_owned = {
    id = "roster_owned",
    displayName = "Roster Companion",
    alive = true,
    tacticalClass = "colonist",
    recruited = true,
    presenceState = "live",
    x = 0.5,
    y = 0,
    z = 0,
    attackType = "auto",
}
local rosterCandidates =
    PNC.CompanionCommandEmotes.CollectNearbyCompanions(player)
local foundRosterCandidate = false
for i = 1, #rosterCandidates do
    if rosterCandidates[i].id == "roster_owned" then
        foundRosterCandidate = true
    end
end
T.equal(foundRosterCandidate, true,
    "roster snapshot without owner detail hid closest commands")
PNC.Network.ClientState.snapshots.roster_owned = nil

local radial = {}
setmetatable(radial, { __index = ISEmoteRadialMenu })
radial:init()
T.equal(
    ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands.name,
    "Closest Companion: Walker Sage",
    "closest radial command root"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
        .subMenu.PNC_ClosestCommand_follow,
    "Follow Me",
    "closest radial follow slice"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
        .subMenu.PNC_ClosestCommand_return_home,
    "Go Home",
    "closest radial go-home slice"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_GroupCompanionCommands
        .subMenu.PNC_GroupCommand_return_home,
    "Go Home",
    "all-nearby radial go-home slice"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_GroupCompanionCommands
        .subMenu.PNC_GroupCommand_camp,
    nil,
    "semantic camp is not exposed on the all-nearby radial"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
        .subMenu.PNC_ClosestCommandGroup_attack_type,
    "Attack Type",
    "radial nested attack type slice"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_GroupCompanionCommands
        .subMenu.PNC_GroupCommand_attack_auto,
    nil,
    "attack type leaked into group wheel"
)
T.equal(
    ISEmoteRadialMenu.menu.PNC_ClosestCommandGroup_attack_type,
    nil,
    "private attack subgroup leaked into vanilla radial roots"
)
T.equal(
    radial.PNCCommandNestedMenus.PNC_ClosestCommandGroup_attack_type
        .subMenu.PNC_ClosestCommand_attack_none,
    "Don't Attack",
    "radial nested don't attack slice"
)
T.equal(
    ISEmoteRadialMenu.icons.PNC_GroupCompanionCommands,
    "media/ui/Emotes/PNC_EmoteMenu.png",
    "framework group radial icon"
)
T.equal(
    ISEmoteRadialMenu.icons.PNC_ClosestCompanionCommands,
    "media/ui/Emotes/PNC_EmoteAttackNone.png",
    "closest root icon did not reflect target attack type"
)
T.equal(
    ISEmoteRadialMenu.icons.PNC_ClosestCommandGroup_attack_type,
    "media/ui/Emotes/PNC_EmoteAttackNone.png",
    "attack subgroup icon did not reflect target attack type"
)
T.equal(
    ISEmoteRadialMenu.icons.PNC_GroupCommand_follow,
    "media/ui/Emotes/PNC_EmoteFollow.png",
    "framework group follow radial icon"
)
radial:fillMenu("PNC_ClosestCompanionCommands")
local foundAttackTypeSlice = false
for i = 1, #radialSlices do
    if radialSlices[i].value
        == "PNC_ClosestCommandGroup_attack_type"
    then
        foundAttackTypeSlice = true
    end
end
T.equal(foundAttackTypeSlice, true,
    "vanilla closest submenu omitted attack type slice")
radial:emote("PNC_ClosestCommandGroup_attack_type")
T.equal(#radialSlices, 5,
    "nested radial attack commands plus back")
T.equal(radialSlices[1].value, "PNC_ClosestCommand_attack_auto",
    "nested radial stable auto order")
T.equal(radialSlices[4].value, "PNC_ClosestCommand_attack_none",
    "nested radial stable don't-attack order")
T.equal(radialSlices[5].value, "PNC_ClosestCompanionCommands",
    "nested radial back target")
T.equal(displayed, 1, "nested radial displayed")
radial:emote("PNC_ClosestCommand_attack_ranged")
T.equal(radialSent[1].commandID, "attack_ranged",
    "closest radial command dispatch")
T.equal(radialSent[1].npcId, "client_owned",
    "closest radial target")
T.equal(radialSent[1].scope, "closest",
    "closest radial scope")
T.equal(radialFlavor.context.targets[1].name, "Walker Sage",
    "closest radial flavor target name")
radial:emote("PNC_GroupCommand_follow")
T.equal(radialSent[2].commandID, "follow",
    "group radial command dispatch")
T.equal(radialSent[2].npcId, nil, "group radial target should be nil")
T.equal(radialSent[2].scope, "group", "group radial scope")
T.truthy(#radialFlavor.context.targets >= 1,
    "group radial flavor omitted nearby companions")
T.equal(originalVisual, "followme", "radial visual emote")
radial:emote("PNC_GroupCommand_return_home")
T.equal(radialSent[3].commandID, "return_home",
    "group radial go-home dispatch")
T.equal(radialSent[3].npcId, nil,
    "group radial go-home target should be nil")
T.equal(radialSent[3].scope, "group",
    "group radial go-home scope")
radial:emote("PNC_GroupCommand_camp")
T.equal(radialSent[4].commandID, "camp",
    "group radial camp dispatch")
T.equal(radialSent[4].npcId, nil,
    "group radial camp target should be nil")
T.equal(radialSent[4].scope, "group", "group radial camp scope")
T.equal(originalVisual, "freeze", "camp radial visual emote")
T.equal(radialFlavor.commandID, "camp", "camp radial flavor command")
radial:emote("wavehi")
T.equal(originalVisual, "wavehi", "ordinary emote delegation")

local savedForEach = PNC.Registry.ForEach
local savedSnapshots = PNC.Network.ClientState.snapshots
PNC.Registry.ForEach = function() end
PNC.Network.ClientState.snapshots = {}
local syncingRadial = {}
setmetatable(syncingRadial, { __index = ISEmoteRadialMenu })
syncingRadial:init()
T.equal(
    ISEmoteRadialMenu.menu.PNC_ClosestCompanionCommands
        .subMenu.PNC_ClosestCommandGroup_attack_type,
    "Attack Type",
    "sync gap hid personalized attack type"
)
syncingRadial:emote("PNC_ClosestCommand_attack_auto")
T.equal(radialSent[#radialSent].scope, "closest",
    "sync-gap closest command scope")
T.equal(radialSent[#radialSent].npcId, nil,
    "sync-gap closest command trusted a stale target")
PNC.Registry.ForEach = savedForEach
PNC.Network.ClientState.snapshots = savedSnapshots
T.finish("pnc_companion_commands_smoke")

T.finish("pnc_companion_commands_smoke")
