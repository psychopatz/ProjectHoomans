-- Optional mod compat pack: Companion Dogs.
-- Self-guards on active mod: zero RAM, zero warnings when inactive.

local Compat = require "PsychopatzCore/ConvoEngine/DialogueCompat"
if not Compat.AnyModActive({ "CompanionDogs", "CompanionDog" }) then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Reactions = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions)
    or require "PNC/ConvoEngine/Social/Reaction"

Dialogue.Define({
    owner = "compat:companion_dogs",
    poolMeta = {
        ["semantic.compat.companion_dogs.greeting"] = { feelingPolicy = "contextual" },
        ["semantic.compat.companion_dogs.feed"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.compat.companion_dogs.greeting"] = {
            { id = "cmb_dog_gm", when = { companionDogSex = "male" }, lines = { "Who's a good boy?" } },
            { id = "cmb_dog_gf", when = { companionDogSex = "female" }, lines = { "Who's a good girl?" } },
            { id = "cmb_dog_ghap", when = { feeling = "happy" }, lines = { "Hey buddy! Always glad to see that wagging tail!" } },
            { id = "cmb_dog_gsad", when = { feeling = "sad" }, lines = { "Hey there, pup... at least you're still here with us." } },
            { id = "cmb_dog_gd", tier = "fallback", lines = { "Who's a good dog?" } },
        },
        ["semantic.compat.companion_dogs.feed"] = {
            { id = "cmb_dog_fm", when = { companionDogSex = "male" }, lines = { "Here you go, good boy." } },
            { id = "cmb_dog_ff", when = { companionDogSex = "female" }, lines = { "Here you go, good girl." } },
            { id = "cmb_dog_fpos", when = { feelingFamily = "positive" }, lines = { "Earned yourself a treat today, buddy - eat up!" } },
            { id = "cmb_dog_favr", when = { feelingFamily = "aversive" }, lines = { "Here, eat quick before we move." } },
            { id = "cmb_dog_fd", tier = "fallback", lines = { "Here you go, good dog." } },
        },
    },
})

if Reactions and type(Reactions.RegisterEventPool) == "function" then
    Reactions.RegisterEventPool("companion_dog_greeting", "semantic.compat.companion_dogs.greeting")
    Reactions.RegisterEventPool("companion_dog_feed", "semantic.compat.companion_dogs.feed")
end
