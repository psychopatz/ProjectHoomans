-- Optional mod compat pack: Necroa (airborne Knox / masks).
-- Self-guards on active mod: zero RAM, zero warnings when inactive.

local Compat = require "PsychopatzCore/ConvoEngine/DialogueCompat"
if not Compat.AnyModActive({ "Necroa", "Susceptible" }) then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Reactions = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions)
    or require "PNC/ConvoEngine/Social/Reaction"

Dialogue.Define({
    owner = "compat:necroa",
    poolMeta = {
        ["semantic.compat.necroa.mask_warning"] = { feelingPolicy = "contextual" },
        ["semantic.compat.necroa.player_mask_removed"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.compat.necroa.mask_warning"] = {
            { id = "cmb_nec_fam", tier = "override", when = { relBond = { "family", "parent", "child", "sibling" } }, lines = { "Put your mask on. I'm not losing you to the air." } },
            { id = "cmb_nec_col", when = { relBond = "colonist" }, lines = { "Mask up. We keep the camp safe together." } },
            { id = "cmb_nec_afr", when = { feeling = "afraid" }, lines = { "Mask on right now! Don't breathe this air in!" } },
            { id = "cmb_nec_ang", when = { feeling = "angry" }, lines = { "Are you trying to get us all infected? Put your mask on!" } },
            { id = "cmb_nec_def", tier = "fallback", lines = { "Put your mask back on. Knox is airborne." } },
        },
        ["semantic.compat.necroa.player_mask_removed"] = {
            { id = "cmb_nec_ph", when = { stance = "negative" }, lines = { "Put your mask back on before you become a problem." } },
            { id = "cmb_nec_pl", when = { relBond = { "lover", "spouse" } }, lines = { "Please put your mask back on. This air isn't safe." } },
            { id = "cmb_nec_afr", when = { feeling = "afraid" }, lines = { "Please cover your face - you're breathing airborne Knox!" } },
            { id = "cmb_nec_ang", when = { feeling = "angry" }, lines = { "Mask back on, now! Don't risk the whole group!" } },
            { id = "cmb_nec_pd", tier = "fallback", lines = { "Put your mask back on. The air isn't safe." } },
        },
    },
})

if Reactions and type(Reactions.RegisterEventPool) == "function" then
    Reactions.RegisterEventPool("necroa_mask_removed", "semantic.compat.necroa.mask_warning")
    Reactions.RegisterEventPool("necroa_player_mask_removed", "semantic.compat.necroa.player_mask_removed")
end
