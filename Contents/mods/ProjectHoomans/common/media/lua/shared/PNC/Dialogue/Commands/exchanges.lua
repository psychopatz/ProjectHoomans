-- ProjectHoomans companion check-in, command lifecycle, and deposit_storage exchanges.
-- Replaces: companion_check_in.convo, companion_commands_lifecycle.convo,
-- deposit_storage.convo. Preserves reasonClass failure replies and courier commands.
-- Pure ASCII, self-registering.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function single(id, line, req)
    return { { id = id, tier = "fallback", when = req and { requiresTokens = req } or nil, lines = { line } } }
end

local function cmdLifecycle(prefix, lines, extras)
    local out = {}
    if lines.say then out[#out + 1] = { id = prefix .. "_say", when = { topic = "say" }, lines = { lines.say } } end
    if lines.completed then out[#out + 1] = { id = prefix .. "_comp", when = { topic = "completed" }, lines = { lines.completed } } end
    if lines.pending then out[#out + 1] = { id = prefix .. "_pend", when = { topic = "pending" }, lines = { lines.pending } } end
    if lines.failed then out[#out + 1] = { id = prefix .. "_fail", when = { topic = "failed" }, lines = { lines.failed } } end
    if lines.rejected then out[#out + 1] = { id = prefix .. "_rej", when = { topic = "rejected" }, lines = { lines.rejected } } end
    if lines.friendly then out[#out + 1] = { id = prefix .. "_qf", when = { topic = "queued", socialStyle = { "warm", "friendly", "protective" } }, lines = { lines.friendly } } end
    if lines.trusted then out[#out + 1] = { id = prefix .. "_qt", when = { topic = "queued", relTier = "trusted" }, lines = { lines.trusted } } end
    if lines.withdrawn then out[#out + 1] = { id = prefix .. "_qw", when = { topic = "queued", socialStyle = { "withdrawn", "guarded", "hostile" } }, lines = { lines.withdrawn } } end
    if lines.repeated then out[#out + 1] = { id = prefix .. "_qr", when = { topic = "queued", repeated = true }, lines = { lines.repeated } } end
    if extras then
        for i = 1, #extras do out[#out + 1] = extras[i] end
    end
    out[#out + 1] = { id = prefix .. "_def", tier = "fallback", lines = { lines.queued } }
    return out
end

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["question.gossip"] = single("ex_q_gos", "Any gossip?"),
        ["question.health"] = single("ex_q_hlth", "Are you hurt?"),
        ["question.needs"] = single("ex_q_need", "Do you need anything?"),

        ["command.camp"] = cmdLifecycle("ex_ccmp", {
            say = "Let's camp here.",
            completed = "We're set up {camp.locationPhrase}.",
            pending = "I'll head {camp.locationPhrase} and set up camp.",
            failed = "I couldn't set up camp there.",
            rejected = "I can't set up camp there right now.",
            queued = "Okay, I'll set up camp there.",
            friendly = "Sure, I'll set up camp there. Sounds good.",
            repeated = "I'm still setting up camp there.",
            trusted = "Alright, I'll make camp there.",
            withdrawn = "I'll set up camp there.",
        }, {
            { id = "ex_ccmp_nosite", tier = "override", when = { reasonClass = "target_unavailable" }, lines = { "I don't see a safe place to camp nearby." } },
            { id = "ex_ccmp_range", tier = "override", when = { reasonClass = "out_of_range" }, lines = { "That camp location is too far away right now." } },
        }),

        ["command.follow"] = cmdLifecycle("ex_cfol", {
            failed = "I couldn't start following you.",
            rejected = "I can't follow you right now.",
            queued = "Okay, I'll follow you.",
            friendly = "Of course, I'll follow you.",
            repeated = "I'm still following you.",
            trusted = "I know you. I'll follow.",
            withdrawn = "I'll follow.",
        }),

        ["command.return_home"] = cmdLifecycle("ex_chom", {
            failed = "I couldn't head home.",
            rejected = "I can't head home right now.",
            queued = "Okay, I'll head home.",
            friendly = "Sure, I'll head home. See you back there soon!",
            repeated = "I'm still heading home.",
            trusted = "Alright, I'm heading home. Guard the rear.",
            withdrawn = "I'll head home.",
        }),

        ["command.stay"] = cmdLifecycle("ex_csty", {
            failed = "I couldn't start the stay order.",
            rejected = "I can't stay here right now.",
            queued = "Okay, I'll stay here.",
            friendly = "Sure, I'll stay here. Take your time!",
            repeated = "I'm already staying here.",
            trusted = "Alright, I'll stay. Watch your back out there.",
            withdrawn = "Okay, I'll stay.",
        }),

        ["command.stop_following"] = cmdLifecycle("ex_cstp", {
            failed = "I couldn't stop following.",
            rejected = "I can't stop following right now.",
            queued = "Okay, I'll stop following.",
            friendly = "Got it, I'll stop following. Take care out there!",
            repeated = "I've already stopped following.",
            trusted = "Understood, I'll stop. I trust your judgment.",
            withdrawn = "Okay, I'll stop.",
        }),

        ["command.deposit_storage"] = cmdLifecycle("ex_cdst", {
            say = "Head back to base and deposit your loot.",
            failed = "I couldn't get that loot back to storage.",
            rejected = "I can't drop loot off at base right now.",
            queued = "Got it. I'll haul this back to base storage.",
            friendly = "Sure thing! I'll run this haul back to base storage.",
            repeated = "Already on my way back to drop this off.",
            trusted = "Copy that. I'll get this gear stowed at base right away.",
            withdrawn = "I'll drop it off at base.",
        }, {
            { id = "ex_cdst_part", tier = "override", when = { reasonClass = "deposited_partial" }, lines = { "Dropped off what fit at base storage, still carrying the rest - stockpile's full." } },
            { id = "ex_cdst_none", tier = "override", when = { reasonClass = "no_depositable_items" }, lines = { "Nothing loose on me to drop off - just my gear and essentials." } },
            { id = "ex_cdst_nostk", tier = "override", when = { reasonClass = "stockpile_required" }, lines = { "We don't have a stockpile set up at base yet." } },
            { id = "ex_cdst_full", tier = "override", when = { reasonClass = "storage_full" }, lines = { "Base storage is packed solid - no room left." } },
        }),

        ["command.deposit_storage_return"] = cmdLifecycle("ex_cdsr", {
            say = "Drop your loot at base and come right back.",
            failed = "I couldn't make the supply run right now.",
            rejected = "I can't make a drop-off run right now.",
            queued = "Got it. I'll drop this at base storage and catch right back up.",
            friendly = "On it! I'll unload at base and hustle right back to you.",
            repeated = "Already on the supply run - I'll be back once I unload.",
            trusted = "Copy that. Quick drop at the stockpile and I'm right back on your six.",
            withdrawn = "I'll drop it off and come back.",
        }, {
            { id = "ex_cdsr_none", tier = "override", when = { reasonClass = "no_depositable_items" }, lines = { "Nothing loose on me worth running back for." } },
            { id = "ex_cdsr_nostk", tier = "override", when = { reasonClass = "stockpile_required" }, lines = { "No stockpile at base to drop this into yet." } },
            { id = "ex_cdsr_full", tier = "override", when = { reasonClass = "storage_full" }, lines = { "Base storage is full - no point making the run." } },
        }),

        -- Deposit storage directives & semantic command extensions
        ["command.companion.deposit_storage"] = { { id = "ex_ccd_st", tier = "fallback", lines = { "Deposit your loot at base.", "Drop your haul off in base storage." } } },
        ["command.companion.deposit_storage_return"] = { { id = "ex_ccd_sr", tier = "fallback", lines = { "Drop your loot at base and come back." } } },
        ["command.player.deposit_storage"] = {
            { id = "ex_cpd_st_n", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, deposit your loot at base.", "{listener.name}, haul that loot back to storage." } },
            { id = "ex_cpd_st", tier = "fallback", lines = { "Deposit your loot at base.", "Take what you're carrying back to the stockpile." } },
        },
        ["command.player.deposit_storage_return"] = {
            { id = "ex_cpd_sr_n", when = { requiresTokens = { "listener.name" } }, lines = { "{listener.name}, run that loot back to base and rejoin me." } },
            { id = "ex_cpd_sr", tier = "fallback", lines = { "Drop your haul at storage and come right back." } },
        },
        ["command.reply.deposit_storage"] = { { id = "ex_crd_st", tier = "fallback", lines = { "Heading back to deposit this loot.", "I'll unload this at base storage.", "On it. Taking this haul back to the stockpile." } } },
        ["command.reply.deposit_storage_return"] = { { id = "ex_crd_sr", tier = "fallback", lines = { "Running this back to storage - I'll catch up right after.", "I'll drop this at base and head straight back to you." } } },

        ["semantic.command.player"] = {
            { id = "ex_scp_ds_n", when = { commandID = "deposit_storage", requiresTokens = { "listener.name" } }, lines = { "{listener.name}, deposit your loot at base.", "{listener.name}, drop off your haul at storage." } },
            { id = "ex_scp_ds", when = { commandID = "deposit_storage" }, lines = { "Deposit your loot at base.", "Head back and unload into base storage." } },
            { id = "ex_scp_dsr_n", when = { commandID = "deposit_storage_return", requiresTokens = { "listener.name" } }, lines = { "{listener.name}, drop your loot at base and come back." } },
            { id = "ex_scp_dsr", when = { commandID = "deposit_storage_return" }, lines = { "Run your haul to storage and rejoin me." } },
        },
        ["semantic.command.reply"] = {
            { id = "ex_scr_ds", when = { commandID = "deposit_storage" }, lines = { "Heading back to deposit this loot.", "I'll unload this at base storage.", "Got it, hauling this back to the stockpile." } },
            { id = "ex_scr_dsr", when = { commandID = "deposit_storage_return" }, lines = { "I'll drop this at base and head right back.", "Quick supply run to storage, then I'm back on you." } },
        },
    },
})
