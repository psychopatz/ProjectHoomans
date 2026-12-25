-- Optional mod compat pack: Project A-Life.
-- Self-guards on active mod: zero RAM, zero warnings when inactive.

local Compat = require "PsychopatzCore/ConvoEngine/DialogueCompat"
if not Compat.AnyModActive({ "ProjectALife", "ALife" }) then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Reactions = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions)
    or require "PNC/ConvoEngine/Social/Reaction"

Dialogue.Define({
    owner = "compat:projectalife",
    pools = {
        ["semantic.compat.projectalife.meta"] = {
            { id = "cmb_al_gun", when = { projectALifeKind = "gunfire" }, lines = { "Someone's shooting nearby. Keep your head down." } },
            { id = "cmb_al_hel", when = { projectALifeKind = "heli" }, lines = { "Something's flying over us. Keep listening." } },
            { id = "cmb_al_mil", when = { projectALifeKind = "military" }, lines = { "That aircraft sounds close. Stay sharp." } },
            { id = "cmb_al_crs", when = { projectALifeKind = "crash" }, lines = { "That crash sounded close. Keep your eyes open." } },
            { id = "cmb_al_def", tier = "fallback", lines = { "I don't like that sound. Stay close." } },
        },
        ["semantic.compat.projectalife.encounter"] = {
            { id = "cmb_al_ef", when = { projectALifeStance = "friendly" }, lines = { "Those survivors seem friendly. Keep your hands visible." } },
            { id = "cmb_al_eh", when = { projectALifeStance = { "hostile", "careful" } }, lines = { "That group looks hostile. Keep cover between us." } },
            { id = "cmb_al_ed", tier = "fallback", lines = { "Someone's out there. Let's watch before we approach." } },
        },
        ["semantic.compat.projectalife.faction"] = {
            { id = "cmb_al_fh", when = { projectALifeStance = { "hostile", "careful" } }, lines = { "That faction may be hostile toward us now. Stay alert." } },
            { id = "cmb_al_fi", when = { projectALifeConflictDirection = "incoming" }, lines = { "They just opened fire on us. Stay close." } },
            { id = "cmb_al_fo", when = { projectALifeConflictDirection = "outgoing" }, lines = { "We hit them. They may retaliate soon." } },
            { id = "cmb_al_fd", tier = "fallback", lines = { "Keep an eye on that faction." } },
        },
    },
})

if Reactions and type(Reactions.RegisterEventPool) == "function" then
    Reactions.RegisterEventPool("projectalife_meta", "semantic.compat.projectalife.meta")
    Reactions.RegisterEventPool("projectalife_meta_event", "semantic.compat.projectalife.meta")
    Reactions.RegisterEventPool("projectalife_encounter", "semantic.compat.projectalife.encounter")
    Reactions.RegisterEventPool("projectalife_faction_stance", "semantic.compat.projectalife.faction")
    Reactions.RegisterEventPool("projectalife_faction_conflict", "semantic.compat.projectalife.faction")
end
