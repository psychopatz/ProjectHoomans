-- Follower casual seat-taking and stand-up rejoin dialogue pools (EN + TL).
-- Pure-data Lua pack for PsychopatzCore.ConvoEngine.Dialogue.
-- Pure ASCII (-), 1993 Knox Country voice, canonical {slot.item} token.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["companion.follow.take_seat"] = {
            {
                id = "follow_seat_comfortable_item",
                tier = "override",
                when = { topic = "comfortable", requiresTokens = { "slot.item" } },
                lines = {
                    "Man, I missed a real {slot.item}. Gonna rest my legs while we hold up.",
                    "Don't mind me - sinking into this {slot.item} for a minute till you're ready.",
                    "A real {slot.item}... yeah, I'm claiming this for a second while we catch our breath.",
                },
            },
            {
                id = "follow_seat_hard_item",
                tier = "override",
                when = { topic = "hard", requiresTokens = { "slot.item" } },
                lines = {
                    "This {slot.item} looks hard as rock, but it still beats standing.",
                    "Grabbing a spot on this {slot.item} for a minute - holler when we're moving.",
                    "Not the softest {slot.item} in Knox Country, but my feet aren't complaining.",
                },
            },
            {
                id = "follow_seat_tired_item",
                when = { tired = true, requiresTokens = { "slot.item" } },
                lines = {
                    "My legs are cooked - gonna sit on this {slot.item} for a minute while we hold up.",
                    "I'm beat. Taking a load off on this {slot.item} till you're ready to roll.",
                    "Feet are killing me - grabbing this {slot.item} for a breather.",
                },
            },
            {
                id = "follow_seat_named_item",
                when = { requiresTokens = { "slot.item" } },
                lines = {
                    "Gonna grab this {slot.item} for a minute while we're stopped here.",
                    "Mind if I take a seat on this {slot.item}? Ready to move whenever you are.",
                    "Taking five on this {slot.item} - just say the word when we're rolling.",
                },
            },
            {
                id = "follow_seat_tired_generic",
                when = { tired = true },
                lines = {
                    "My feet are killing me. Sitting down a second - holler when we're rolling.",
                    "I'm wiped out - gonna take a load off while you look around.",
                    "Need to get off my feet for a minute. I'll jump right up when you head out.",
                },
            },
            {
                id = "follow_seat_fallback",
                tier = "fallback",
                lines = {
                    "Gonna sit down for a minute while we hold up here.",
                    "Taking a quick seat - just head out whenever you're ready.",
                    "Resting my legs for a second. Shout if you need me.",
                },
            },
        },
        ["companion.follow.rejoin_move"] = {
            {
                id = "follow_rejoin_tired",
                when = { tired = true },
                lines = {
                    "Alright, alright - I'm up. Right behind you.",
                    "Break's over, huh? Coming.",
                    "Back on my feet - lead the way.",
                },
            },
            {
                id = "follow_rejoin_fallback",
                tier = "fallback",
                lines = {
                    "Right behind you.",
                    "Wait up, I'm coming.",
                    "Moving out - got your six.",
                    "Alright, let's roll.",
                },
            },
        },
    },
    overlays = {
        TL = {
            follow_seat_comfortable_item = {
                "Nami-miss ko na ang totoong {slot.item}. Uupo muna ako habang nakahinto tayo.",
                "Pahinga muna ako sandali sa {slot.item} na ito habang naghihintay.",
            },
            follow_seat_hard_item = {
                "Matigas man itong {slot.item}, mas ok pa rin kaysa nakatayo.",
                "Uupo muna ako sa {slot.item} na ito - tawagin mo lang ako pag aalis na.",
            },
            follow_seat_tired_item = {
                "Pagod na ang binti ko - uupo muna ako sa {slot.item} na ito sandali.",
                "Ang sakit na ng paa ko - pahinga muna ako sa {slot.item} habang nakahinto tayo.",
            },
            follow_seat_named_item = {
                "Uupo muna ako sa {slot.item} na ito habang nakatigil tayo.",
                "Sandali lang sa {slot.item} na ito - sabihin mo lang pag lalakad na tayo.",
            },
            follow_seat_tired_generic = {
                "Ang sakit na ng paa ko. Uupo muna ako sandali - sabihan mo lang ako pag aalis na.",
                "Pagod na ako - pahinga muna habang nag-iikot ka.",
            },
            follow_seat_fallback = {
                "Uupo muna ako sandali habang nakahinto tayo.",
                "Pahinga muna ng konti - lakad lang pag handa ka na.",
            },
            follow_rejoin_tired = {
                "Sige, sige - tayo na ako. Kasunod mo na.",
                "Tapos na pahinga? Papunta na.",
            },
            follow_rejoin_fallback = {
                "Kasunod mo na.",
                "Hintay lang, paparating na ako.",
                "Tara na, nasa likod mo ako.",
            },
        },
    },
})

return true
