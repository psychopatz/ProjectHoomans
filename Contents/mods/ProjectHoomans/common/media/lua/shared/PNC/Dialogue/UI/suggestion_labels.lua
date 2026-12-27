-- ProjectHoomans UI suggestion button labels and availability tooltips.
-- Self-registering Lua Dialogue pack.
-- Pure ASCII, self-registering.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function single(id, line, req)
    return { { id = id, tier = "fallback", when = req and { requiresTokens = req } or nil, lines = { line } } }
end

local function topicMap(prefix, entries, defLine)
    local out = {}
    for k, v in pairs(entries) do
        out[#out + 1] = { id = prefix .. "_" .. k, when = { topic = k }, lines = { v } }
    end
    out[#out + 1] = { id = prefix .. "_def", tier = "fallback", lines = { defLine } }
    return out
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["ui.semantic_suggestions.title"] = { feelingPolicy = "utility" },
        ["ui.suggestion.availability.tooltips"] = { feelingPolicy = "utility" },
        ["ui.suggestion.back.label"] = { feelingPolicy = "utility" },
        ["ui.suggestion.check_in"] = { feelingPolicy = "utility" },
        ["ui.suggestion.companion_camp"] = { feelingPolicy = "utility" },
        ["ui.suggestion.companion_orders.label"] = { feelingPolicy = "utility" },
        ["ui.suggestion.follow"] = { feelingPolicy = "utility" },
        ["ui.suggestion.greeting_report_fine"] = { feelingPolicy = "utility" },
        ["ui.suggestion.greeting_thank"] = { feelingPolicy = "utility" },
        ["ui.suggestion.group"] = { feelingPolicy = "utility" },
        ["ui.suggestion.identity.lie"] = { feelingPolicy = "utility" },
        ["ui.suggestion.identity.real"] = { feelingPolicy = "utility" },
        ["ui.suggestion.identity.rude"] = { feelingPolicy = "utility" },
        ["ui.suggestion.needs_destination.tooltip"] = { feelingPolicy = "utility" },
        ["ui.suggestion.personal_check_in"] = { feelingPolicy = "utility" },
        ["ui.suggestion.stay"] = { feelingPolicy = "utility" },
        ["ui.suggestion.talk_again_about.label"] = { feelingPolicy = "utility" },
        ["ui.suggestion.talk_something_else.label"] = { feelingPolicy = "utility" },
        ["ui.suggestion.trade"] = { feelingPolicy = "utility" },
        ["ui.suggestion.unavailable.tooltip"] = { feelingPolicy = "utility" },
        ["ui.suggestion.wait_at"] = { feelingPolicy = "utility" },
        ["ui.suggestion.whats_up.label"] = { feelingPolicy = "utility" },
    },
    pools = {
        ["ui.semantic_suggestions.title"] = single("ui_sst_title", "CONTEXTUAL SUGGESTIONS"),
        ["ui.suggestion.availability.tooltips"] = topicMap("ui_sat", {
            already_following = "Already following you.",
            already_staying = "Already holding position.",
            camp_site_out_of_range = "This camp location is too far away right now.",
            camp_site_stale = "This camp location is no longer available; choose a fresh location.",
            companion_busy = "Unavailable while the companion is busy or in combat.",
            companion_dead = "Unavailable because the companion is dead.",
            companion_incapacitated = "Unavailable because the companion is incapacitated.",
            go_home_no_base = "Go Home is unavailable because no base has been established.",
            no_camp_site = "No valid camp location is currently available.",
            not_following = "Stay is available while the companion is following you.",
        }, "Unavailable because this companion cannot receive orders right now."),
        ["ui.suggestion.back.label"] = single("ui_sbk", "Back"),
        ["ui.suggestion.check_in"] = single("ui_sci", "How are we doing?"),
        ["ui.suggestion.companion_camp"] = topicMap("ui_scc", {
            here = "Let's camp here.",
            room = "Let's camp in the %1.",
            campfire = "Let's camp by the campfire.",
        }, "Let's make camp."),
        ["ui.suggestion.companion_orders.label"] = single("ui_sco", "I need you to do something..."),
        ["ui.suggestion.follow"] = single("ui_sfol", "Follow me."),
        ["ui.suggestion.greeting_report_fine"] = single("ui_sgrf", "I'm fine, thank you."),
        ["ui.suggestion.greeting_thank"] = single("ui_sgrt", "Thanks."),
        ["ui.suggestion.group"] = topicMap("ui_sgrp", {
            ["actions.label"] = "Conversation actions",
            ["flow.label"] = "Current conversation branch",
            ["identity.label"] = "Identity",
            ["landing.label"] = "Talk",
            ["medical.label"] = "Medical",
            ["movement.label"] = "Owned companion actions",
            ["needs.label"] = "Needs",
            ["response.label"] = "NPC reply",
            ["time.label"] = "Time and date",
            ["utilities.label"] = "Conversation utilities",
            ["weather.label"] = "Weather",
            ["wellbeing.label"] = "Wellbeing",
            ["whats_up.label"] = "What's up",
        }, "Conversation"),
        ["ui.suggestion.identity.lie"] = single("ui_sid_lie", "I'm {slot.identity_claim.name}.", { "slot.identity_claim.name" }),
        ["ui.suggestion.identity.real"] = single("ui_sid_real", "I'm {slot.identity_claim.name}.", { "slot.identity_claim.name" }),
        ["ui.suggestion.identity.rude"] = single("ui_sid_rude", "That's none of your business."),
        ["ui.suggestion.needs_destination.tooltip"] = single("ui_snd_tip", "Choose a destination first."),
        ["ui.suggestion.personal_check_in"] = single("ui_spci", "Anything bothering you?"),
        ["ui.suggestion.stay"] = single("ui_ssty", "Wait here."),
        ["ui.suggestion.talk_again_about.label"] = single("ui_staa", "Talk again about"),
        ["ui.suggestion.talk_something_else.label"] = single("ui_stse", "Let's talk something else"),
        ["ui.suggestion.trade"] = single("ui_strd", "Let's trade."),
        ["ui.suggestion.unavailable.tooltip"] = single("ui_sunav", "Unavailable in the current situation."),
        ["ui.suggestion.wait_at"] = single("ui_swat", "Wait there."),
        ["ui.suggestion.whats_up.label"] = single("ui_swup", "What's up?"),
    },
})
