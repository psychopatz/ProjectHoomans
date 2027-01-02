-- ProjectHoomans K3 live readiness fact provider & spoken action/radio/emotive bridge.
-- Reads real rec.inventory & IndividualNeeds (zero extra world scans).
-- Enforces Channel.HasCapability deflections for physical-only intents over radio.
-- Kahlua2-safe Lua 5.1; pure tables, zero bare table.sort, zero closures.

local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
pcall(require, "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics")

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

-- Register live read-only active-plan introspection provider: ph.active_plan_state
Facts.RegisterProvider("ph.active_plan_state", {
    owner = "ProjectHoomans",
    priority = 62,
    query = function(ctx)
        local snap = type(ctx.activePlanState) == "table" and ctx.activePlanState or nil
        if not snap then
            local rec = type(ctx.rec) == "table" and ctx.rec or (type(ctx.actor) == "table" and ctx.actor or nil)
            local rt = rec and type(rec.runtime) == "table" and rec.runtime or nil
            local plan = rt and (rt.activeActionPlan or rt.lastActionPlan) or nil
            if type(plan) == "table" then
                local idx = tonumber(plan.currentStepIndex) or 1
                local steps = type(plan.steps) == "table" and plan.steps or {}
                local cur = steps[idx]
                snap = {
                    available = true,
                    status = tostring(plan.status or "active"),
                    summary = plan.summary,
                    stepIndex = idx,
                    stepCount = #steps,
                    currentPrimitive = cur and tostring(cur.primitive or cur.kind or "") or nil,
                    currentTarget = cur and type(cur.target) == "table" and cur.target.text or (cur and cur.target) or nil,
                    stopReason = plan.stopReason or plan.pauseReason or plan.lastFailureReason,
                    pausedForCombat = plan.pausedForCombat == true,
                }
            end
        end
        if type(snap) ~= "table" then
            return { available = false, status = "idle", provenance = "witnessed" }
        end
        return {
            available = snap.available ~= false,
            status = tostring(snap.status or "active"),
            summary = snap.summary,
            stepIndex = tonumber(snap.stepIndex) or 1,
            stepCount = tonumber(snap.stepCount) or 0,
            currentPrimitive = snap.currentPrimitive,
            currentTarget = snap.currentTarget,
            stopReason = snap.stopReason,
            pausedForCombat = snap.pausedForCombat == true,
            provenance = "witnessed",
        }
    end,
})

if TurnPipeline and type(TurnPipeline.RegisterFactResponder) == "function" then
    TurnPipeline.RegisterFactResponder("ph.active_plan_state", {
        owner = "ProjectHoomans", priority = 72,
        matches = function(ir, _ctx, _wm, rawText)
            local a = string.upper(tostring(ir.action or ""))
            local s = string.upper(tostring(ir.subject or ""))
            local t = string.lower(tostring(ir.topic or ""))
            if a == "PLAN_STATUS" or s == "ACTIVE_PLAN" or t == "active_plan" then return true end
            local low = string.lower(tostring(rawText or ir.rawText or ""))
            return string.find(low, "what are you doing", 1, true) ~= nil
                or string.find(low, "whatcha doing", 1, true) ~= nil
                or string.find(low, "why did you stop", 1, true) ~= nil
                or string.find(low, "why'd you stop", 1, true) ~= nil
                or string.find(low, "whyd you stop", 1, true) ~= nil
                or string.find(low, "status on that", 1, true) ~= nil
        end,
        respond = function(ir, ctx, _wm, rawText)
            local ps = Facts.Query("ph.active_plan_state", ctx, ir)
            local low = string.lower(tostring(rawText or ir.rawText or ""))
            local askingWhyStopped = string.find(low, "stop", 1, true) ~= nil
            if ps and ps.available then
                if ps.pausedForCombat == true then
                    return "Paused for hostiles nearby - I'll get back to it once we're clear."
                end
                if ps.stopReason and tostring(ps.stopReason) ~= "" then
                    return "Had to stop because of " .. tostring(ps.stopReason):gsub("_", " ") .. "."
                end
                if ps.status == "active" or ps.status == "running" then
                    local cur = ps.currentPrimitive and tostring(ps.currentPrimitive) or "working"
                    local tgt = ps.currentTarget and (" (" .. tostring(ps.currentTarget) .. ")") or ""
                    return "Working on step " .. tostring(ps.stepIndex) .. " of " .. tostring(math.max(1, ps.stepCount))
                        .. " - " .. cur .. tgt .. "."
                end
                if ps.status == "completed" then
                    return askingWhyStopped and "Already finished up what you asked." or "Just wrapped up what you asked - ready for the next order."
                end
            end
            return askingWhyStopped and "Not stuck on anything right now - waiting on your word." or "Holding steady here - just waiting on your next order."
        end,
    })

    TurnPipeline.RegisterFactResponder("ph.ammo_check", {
        owner = "ProjectHoomans", priority = 70,
        matches = function(ir)
            return string.upper(tostring(ir.action or "")) == "AMMO_CHECK"
                or string.upper(tostring(ir.subject or "")) == "AMMO"
        end,
        respond = function(ir, ctx)
            local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
            if rd and rd.available then
                local ammo = tonumber(rd.ammoCount) or 0
                local weapon = tostring(rd.primaryWeapon or "none")
                if weapon == "none" or weapon == "" then
                    return ammo > 0
                        and ("Got " .. tostring(ammo) .. " spare rounds on me, though I don't have a firearm readied.")
                        or "Not carrying a firearm right now - no ammo on me."
                end
                return ammo <= 0
                    and ("Running dry on ammo for my " .. weapon .. " - nothing left in reserve.")
                    or ("Got " .. tostring(ammo) .. " rounds left for my " .. weapon .. ".")
            end
            return "Haven't counted my spare rounds - assume I'm running light and save your shots."
        end,
    })

    TurnPipeline.RegisterFactResponder("ph.weapon_check", {
        owner = "ProjectHoomans", priority = 68,
        matches = function(ir)
            return string.upper(tostring(ir.action or "")) == "WEAPON_CHECK"
                or string.upper(tostring(ir.subject or "")) == "WEAPON"
        end,
        respond = function(ir, ctx)
            local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
            if rd and rd.available then
                local weapon = tostring(rd.primaryWeapon or "none")
                return (weapon ~= "none" and weapon ~= "")
                    and ("Running with my " .. weapon .. " right now.")
                    or "Nothing drawn right now - traveling light."
            end
            return "Just whatever I can swing if trouble gets close."
        end,
    })

    TurnPipeline.RegisterFactResponder("ph.needs_check", {
        owner = "ProjectHoomans", priority = 66,
        matches = function(ir) return string.upper(tostring(ir.action or "")) == "DIRECT_NEEDS_CHECK" end,
        respond = function(ir, ctx)
            local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
            if rd and rd.available then
                if rd.hunger >= 0.6 then return "Getting pretty hungry - could use some food soon." end
                if rd.thirst >= 0.6 then return "Parched out here - need water when we get a chance." end
                if rd.fatigue >= 0.7 then return "Running on fumes - could really use some sleep." end
                return "Doing alright on food, water, and rest for now."
            end
            return nil
        end,
    })
end

if TurnPipeline and type(TurnPipeline.RegisterSpokenActionBridge) == "function" then
    TurnPipeline.RegisterSpokenActionBridge("ph.spoken_actions", Bridge.ResolveSpokenAction, 50)
end

return Bridge
