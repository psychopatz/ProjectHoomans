-- Optional mod compat pack: Bandits.
-- Self-guards on active mod: zero RAM, zero warnings when Bandits isn't loaded.

local Compat = require "PsychopatzCore/ConvoEngine/DialogueCompat"
if not Compat.AnyModActive({ "Bandits", "Bandits2", "BanditsDayOne" }) then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Reactions = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions)
    or require "PNC/ConvoEngine/Social/Reaction"

Dialogue.Define({
    owner = "compat:bandits",
    poolMeta = {
        ["semantic.compat.bandits.hooman_hurt"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.compat.bandits.hooman_hurt"] = {
            { id = "cmb_bnd_col", tier = "override", when = { relBond = "colonist" }, lines = { "Bandit fire! Pull back and cover the wounded!" } },
            { id = "cmb_bnd_lov", tier = "override", when = { relBond = { "lover", "spouse" } }, lines = { "Bandit fire. Stay close - I've got you." } },
            { id = "cmb_bnd_fam", tier = "override", when = { relBond = { "family", "parent", "child", "sibling" } }, lines = { "Bandit fire! Stay together and cover them!" } },
            { id = "cmb_bnd_afr", when = { feeling = "afraid" }, lines = { "Bandits shooting at us! Get behind cover and drag the wounded clear!" } },
            { id = "cmb_bnd_ang", when = { feeling = "angry" }, lines = { "Damn bandits drew blood! Light 'em up and cover our wounded!" } },
            { id = "cmb_bnd_def", tier = "fallback", lines = { "Bandit fire! Stay with the wounded survivor and watch the flank." } },
        },
    },
})

if Reactions and type(Reactions.RegisterEventPool) == "function" then
    Reactions.RegisterEventPool("bandit_attack", "semantic.compat.bandits.hooman_hurt")
end
