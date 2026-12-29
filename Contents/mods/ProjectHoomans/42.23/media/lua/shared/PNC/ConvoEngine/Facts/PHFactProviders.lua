-- ProjectHoomans K3 live readiness fact provider & spoken action/radio/emotive bridge.
-- Reads real rec.inventory & IndividualNeeds (zero extra world scans).
-- Enforces Channel.HasCapability deflections for physical-only intents over radio.
-- Kahlua2-safe Lua 5.1; pure tables, zero bare table.sort, zero closures.

local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Bridge = PNC.ConvoEngine.SpokenActionBridge or {}
PNC.ConvoEngine.SpokenActionBridge = Bridge

Bridge.VERSION = 1

-- Register live read-only readiness provider: ph.inventory_readiness
Facts.RegisterProvider("ph.inventory_readiness", {
    owner = "ProjectHoomans",
    priority = 60,
    query = function(ctx)
        local rec = type(ctx.rec) == "table" and ctx.rec or (type(ctx.actor) == "table" and ctx.actor or {})
        local inv = type(rec.inventory) == "table" and rec.inventory or {}
        local needs = type(rec.needs) == "table" and rec.needs or (type(ctx.needs) == "table" and ctx.needs or {})
        local ammo = tonumber(inv.ammoCount or ctx.ammoCount) or 0
        local weapon = tostring(inv.primaryWeapon or ctx.primaryWeapon or "none")
        local hunger = tonumber(needs.hunger) or 0
        local thirst = tonumber(needs.thirst) or 0
        local fatigue = tonumber(needs.fatigue) or 0
        local hasWeaponData = (inv.primaryWeapon ~= nil or ctx.primaryWeapon ~= nil)
        local hasAmmoData = (inv.ammoCount ~= nil or ctx.ammoCount ~= nil)
        return {
            available = (hasAmmoData or hasWeaponData or needs.hunger ~= nil),
            ammoCount = ammo,
            primaryWeapon = weapon,
            unarmed = (weapon == "none" or weapon == ""),
            hasWeaponData = hasWeaponData,
            hasAmmoData = hasAmmoData,
            hunger = hunger,
            thirst = thirst,
            fatigue = fatigue,
            provenance = "witnessed",
        }
    end,
})

local PHYSICAL_ONLY_ACTIONS = {
    BOARD_VEHICLE = true,
    EXIT_VEHICLE = true,
    CARRY_ALLY = true,
    OFFER_MEDICAL_AID = true,
    DEPOSIT_STORAGE = true,
}

local RADIO_DEFLECTIONS = {
    BOARD_VEHICLE = "Can't hop in over the radio - swing by my coordinates first.",
    EXIT_VEHICLE = "Not in your ride right now - I'm out on foot.",
    CARRY_ALLY = "Can't haul anyone over the radio - send me a location and I'll come.",
    OFFER_MEDICAL_AID = "Appreciate it, can't patch wounds over a speaker. Meet me in person.",
    DEPOSIT_STORAGE = "Can't drop loot from here - I'll stow it when we regroup.",
}

local EMOTIVE_CUES = {
    PRAISE_COMBAT = { cue = "proud", anim = "nod_smile" },
    PROMISE_HELP = { cue = "grateful", anim = "warm_nod" },
    FEAR = { cue = "afraid", anim = "tense_look" },
    EMOTION_STATE = { cue = "empathetic", anim = "soft_nod" },
}

local SPOKEN_DISPATCH_MAP = {
    RECRUIT = "recruit",
    SHARE = "share_favor",
    FAVOR = "share_favor",
    RADIO_FREQ_REQUEST = "radio_contact_exchange",
    BOARD_VEHICLE = "board_vehicle",
    EXIT_VEHICLE = "exit_vehicle",
    CARRY_ALLY = "carry_ally",
    OFFER_MEDICAL_AID = "offer_medical_aid",
}

-- Resolve spoken gameplay action with radio capability guard & emotive cue metadata.
function Bridge.ResolveSpokenAction(ir, ctx)
    if type(ir) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    local action = string.upper(tostring(ir.action or ""))
    local subject = string.upper(tostring(ir.subject or ""))
    local channel = string.lower(tostring(ctx.channelMedium or "face_to_face"))
    local isRadio = (channel == "radio")

    if isRadio and PHYSICAL_ONLY_ACTIONS[action] then
        return {
            allowed = false,
            deflected = true,
            reason = "radio_physical_only",
            action = action,
            text = RADIO_DEFLECTIONS[action] or "Can't do that over the radio - meet up first.",
        }
    end

    local emotive = EMOTIVE_CUES[subject] or nil
    local dispatch = SPOKEN_DISPATCH_MAP[action]
    if dispatch then
        local flow = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
        local utilityOutcome, utilityDiag = nil, nil
        if action == "RECRUIT" and flow and type(flow.ResolveRecruitOutcome) == "function" then
            local picked, diag = flow.ResolveRecruitOutcome(ctx, ctx.seed)
            utilityOutcome, utilityDiag = type(picked) == "table" and picked.id or nil, diag
        elseif (action == "SHARE" or action == "FAVOR") and flow and type(flow.ResolveShareFavorOutcome) == "function" then
            local picked, diag = flow.ResolveShareFavorOutcome(ctx, ctx.seed)
            utilityOutcome, utilityDiag = type(picked) == "table" and picked.id or nil, diag
        end
        return {
            allowed = true,
            deflected = false,
            action = action,
            dispatch = dispatch,
            utilityOutcome = utilityOutcome,
            utilityDiag = utilityDiag,
            emotiveCue = emotive,
        }
    end
    if emotive then
        return {
            allowed = true,
            deflected = false,
            action = nil,
            dispatch = nil,
            emotiveCue = emotive,
        }
    end
    return nil
end

if TurnPipeline and type(TurnPipeline.RegisterSpokenActionBridge) == "function" then
    TurnPipeline.RegisterSpokenActionBridge("ph.spoken_actions", Bridge.ResolveSpokenAction, 50)
end

return Bridge
