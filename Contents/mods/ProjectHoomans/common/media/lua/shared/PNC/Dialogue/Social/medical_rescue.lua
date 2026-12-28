-- Pure-data Dialogue pool for medical rescue overhead beats.
-- Replaces inline English fallback strings in PNC_SemanticBeats_MedicalRescue.lua.
-- Kahlua2-safe Lua 5.1, pure ASCII ('-').

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["ph.medical_rescue.no_rags_notice"] = { { id = "mr_nrn", tier = "fallback", lines = { "Out of bandages... better check that corpse for some cloth to rip." } } },
        ["ph.medical_rescue.no_rags_curtain"] = { { id = "mr_nrc", tier = "fallback", lines = { "No bandages left... I'll pull down that curtain and rip it into rags." } } },
        ["ph.medical_rescue.no_rags_drawer"] = { { id = "mr_nrd", tier = "fallback", lines = { "Running empty on rags... let me grab some clothes out of that drawer to rip." } } },
        ["ph.medical_rescue.no_rags_reply"] = { { id = "mr_nrr", tier = "fallback", lines = { "Good thinking, {listener.name}. Never hurts to keep extra rags on hand." } } },
        ["ph.medical_rescue.scavenge_open"] = { { id = "mr_so", tier = "fallback", lines = { "Hold on, {listener.name}! I'm out of bandages - I'll rip some rags off a corpse right here!" } } },
        ["ph.medical_rescue.scavenge_curtain_open"] = { { id = "mr_sco", tier = "fallback", lines = { "Hold on, {listener.name}! I'm pulling down that curtain to rip into bandages right now!" } } },
        ["ph.medical_rescue.scavenge_drawer_open"] = { { id = "mr_sdo", tier = "fallback", lines = { "Stay with me, {listener.name}! Grabbing some clothes from that drawer to rip for bandages!" } } },
        ["ph.medical_rescue.scavenge_reply"] = { { id = "mr_sr", tier = "fallback", lines = { "Hurry, {listener.name}... I'm losing too much blood!" } } },
        ["ph.medical_rescue.approach_burn_open"] = { { id = "mr_abo", tier = "fallback", lines = { "Stay still, {listener.name} - those burns look bad, I'm wrapping your {slot.wound.part} now." } } },
        ["ph.medical_rescue.approach_bleed_open"] = { { id = "mr_ablo", tier = "fallback", lines = { "Hang in there, {listener.name}, I've got bandages - I'm patching your {slot.wound.part} right now!" } } },
        ["ph.medical_rescue.approach_reply"] = { { id = "mr_ar", tier = "fallback", lines = { "Thank god, {listener.name}... don't let me bleed out here." } } },
        ["ph.medical_rescue.stabilized_open"] = { { id = "mr_sto", tier = "fallback", lines = { "That should hold, {listener.name}. Catch your breath - we've got you." } } },
        ["ph.medical_rescue.stabilized_reply"] = { { id = "mr_str", tier = "fallback", lines = { "You saved my skin, {listener.name}. Thought I was done for." } } },
    },
})
