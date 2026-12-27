-- Consolidated ProjectHoomans combat ally warnings, tactical callouts,
-- post-combat assist gratitude, horde reactions, and combat_dialogue pools.
-- Replaces: combat_ally_warn, combat_assist, combat_horde_reactions, combat_dialogue.
-- Pure ASCII, clipped crisis overrides, no MMO slang, no {listener.name} spam.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function r(id, role, style, lines, extra)
    local when = {}
    local hasWhen = false
    if role then when.combatReactionRole = role; hasWhen = true end
    if style then when.combatStyle = style; hasWhen = true end
    if extra then
        for k, v in pairs(extra) do
            if k ~= "tier" then when[k] = v; hasWhen = true end
        end
    end
    return {
        id = id,
        tier = (extra and extra.tier) or nil,
        when = hasWhen and when or nil,
        lines = lines,
    }
end

local function topicList(prefix, entries, extra)
    local out = {}
    if extra then
        for i = 1, #extra do out[#out + 1] = extra[i] end
    end
    for k, v in pairs(entries) do
        if k == "default" then
            out[#out + 1] = { id = prefix .. "_def", tier = "fallback", lines = { v } }
        else
            out[#out + 1] = { id = prefix .. "_" .. k, when = { topic = k }, lines = { v } }
        end
    end
    return out
end

local function single(id, line, req)
    return { { id = id, tier = "fallback", when = req and { requiresTokens = req } or nil, lines = { line } } }
end

local function feelCombat(prefix, defLine, afrLine, angLine)
    return {
        { id = prefix .. "_afr", when = { feeling = "afraid" }, lines = { afrLine } },
        { id = prefix .. "_ang", when = { feeling = "angry" }, lines = { angLine } },
        { id = prefix, tier = "fallback", lines = { defLine } },
    }
end

local function allyCalloutVariants(prefix, isHostile)
    local defLine = isHostile and "Hostile contact! Weapons ready!" or "Heads up - got movement! Watch yourself!"
    local tacLine = isHostile and "Hostile contact! Hold your sector!" or "Contact ahead - weapons up!"
    local hosLine = isHostile and "Flush 'em out!" or "Put 'em down fast!"
    return {
        { id = prefix .. "_crawl_loc", tier = "override", when = { combatReactionRole = "crawler", requiresTokens = { "scene.location" } }, lines = { "Crawler {scene.location}! Watch your feet!" } },
        { id = prefix .. "_crawl", tier = "override", when = { combatReactionRole = "crawler" }, lines = { "Crawler down low! Watch your feet!" } },
        { id = prefix .. "_blind_n", tier = "override", when = { combatReactionRole = "blindside", requiresTokens = { "listener.name" } }, lines = { "Look out, {listener.name}! Right behind you!" } },
        { id = prefix .. "_blind", tier = "override", when = { combatReactionRole = "blindside" }, lines = { "Look out! Right behind you!" } },

        -- Door, window, and barricade breach alerts (interpolate dynamic room/POI/portal)
        r(prefix .. "_bbr_tac", "barricade_breach", "tactical", { "Barricade taking hits {scene.location} - reinforce or cover it!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_bbr_shk", "barricade_breach", "shaken", { "They're tearing at the boards {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_bbr_hos", "barricade_breach", "hostile", { "Bastards are hammering {scene.location} - get ready!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_bbr_loc", "barricade_breach", nil, { "Hold up - {target.name} pounding {scene.location}!", "Something's hammering the boards {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_bbr_def", "barricade_breach", nil, { "Something's pounding on the barricade!" }, { tier = "override" }),

        r(prefix .. "_dbr_tac", "door_breach", "tactical", { "Contact banging {scene.location} - cover the entry!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_dbr_shk", "door_breach", "shaken", { "Shit - something's trying to beat down {scene.location}!", "Listen - banging {scene.location}! They're gonna get in!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_dbr_hos", "door_breach", "hostile", { "Something's hammering {scene.location} - weapons up!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_dbr_loc", "door_breach", nil, { "Hold up - {target.name} banging {scene.location}!", "Listen - something's pounding {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_dbr_def", "door_breach", nil, { "Something's banging on the door! Watch the entry!" }, { tier = "override" }),

        r(prefix .. "_wbr_tac", "window_breach", "tactical", { "Movement hitting {scene.location} - watch the glass!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_wbr_shk", "window_breach", "shaken", { "Glass isn't gonna hold - something's slamming {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_wbr_hos", "window_breach", "hostile", { "Deadheads beating {scene.location} - drop 'em when it breaks!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_wbr_loc", "window_breach", nil, { "Watch out - {target.name} banging {scene.location}!", "Heads up - something's pounding {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_wbr_def", "window_breach", nil, { "Something's banging on the window! Watch the glass!" }, { tier = "override" }),

        -- Portal-broken escalation (door/window just gave way after a breach alert)
        r(prefix .. "_brk_tac", "breach_broken", "tactical", { "Entry's blown {scene.location} - engage!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_brk_shk", "breach_broken", "shaken", { "Shit - they broke right through {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_brk_hos", "breach_broken", "hostile", { "Barrier gave {scene.location} - put 'em down!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_brk_loc", "breach_broken", nil, { "They broke through {scene.location} - watch out!", "It gave way {scene.location} - they're coming in!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_brk_def", "breach_broken", nil, { "They broke through - watch the entry!" }, { tier = "override" }),

        -- Massive horde / infested building or room alerts
        r(prefix .. "_hrd_tac", "horde_spotted", "tactical", { "Heavy contact - {target.name} {scene.location}! Hold fire or pull back!" }, { tier = "override", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_hrd_shk", "horde_spotted", "shaken", { "Oh god... there's {target.name} {scene.location}! Don't draw 'em!" }, { tier = "override", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_hrd_hos", "horde_spotted", "hostile", { "Whole damn herd {scene.location} - don't get boxed in!" }, { tier = "override", requiresTokens = { "scene.location" } }),
        r(prefix .. "_hrd_rgh", "horde_spotted", nil, { "Shitload of deadheads packed {scene.location}!" }, { tier = "override", voiceRegister = "rough", requiresTokens = { "scene.location" } }),
        r(prefix .. "_hrd_loc", "horde_spotted", nil, { "Christ - {target.name} {scene.location}! Keep it quiet!", "Whoa - {target.name} packed {scene.location}!" }, { tier = "override", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_hrd_def", "horde_spotted", nil, { "Massive horde ahead! Don't draw them!" }, { tier = "override" }),

        -- Spatial contact callouts (room / POI / relative bearing + enemy count)
        r(prefix .. "_spc_fam", "spatial_contact", nil, { "Stay behind me, {slot.bond.vocative} - {target.name} {scene.location}!" }, { relBond = "family", requiresTokens = { "scene.location", "target.name", "slot.bond.vocative" } }),
        r(prefix .. "_spc_tac", "spatial_contact", "tactical", { "Contact - {target.name} {scene.location}! Weapons up!" }, { requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_spc_shk", "spatial_contact", "shaken", { "Careful! Got {target.name} {scene.location}!" }, { requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_spc_hos", "spatial_contact", "hostile", { "Got {target.name} {scene.location} - put 'em down!" }, { requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_spc_rgh", "spatial_contact", nil, { "Got {target.name} {scene.location} - smash 'em!" }, { voiceRegister = "rough", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_spc_mrc", "spatial_contact", nil, { "Watch the gear - {target.name} {scene.location}!" }, { voiceRegister = "mercantile", requiresTokens = { "scene.location", "target.name" } }),
        r(prefix .. "_spc_def", "spatial_contact", nil, { "Heads up - {target.name} {scene.location}!", "Watch it - got {target.name} {scene.location}!" }, { requiresTokens = { "scene.location", "target.name" } }),

        { id = prefix .. "_bond_fam", when = { relBond = "family", requiresTokens = { "slot.bond.vocative" } }, lines = { "Watch yourself, {slot.bond.vocative}! Got movement!" } },
        { id = prefix .. "_bond_fam_d", when = { relBond = "family" }, lines = { "Stay behind me! Got movement!" } },
        { id = prefix .. "_vr_rough", when = { voiceRegister = "rough" }, lines = { "Deadheads incoming - smash 'em!" } },
        { id = prefix .. "_vr_merc", when = { voiceRegister = "mercantile" }, lines = { "Trouble coming - protect the gear and stay sharp!" } },

        r(prefix .. "_swov_shk", "swarm_overwhelmed", "shaken", { "Shit - they're all over me! Help!", "Can't hold 'em! Get 'em off me!" }, { tier = "override" }),
        r(prefix .. "_swov_hos", "swarm_overwhelmed", "hostile", { "Get over here! I'm buried in these bastards!", "Pull 'em off me before they drag me down!" }, { tier = "override" }),
        r(prefix .. "_swov_tac", "swarm_overwhelmed", "tactical", { "Position overrun - need backup now!", "Pinned down by a whole pack! Draw 'em off my back!" }, { tier = "override" }),
        r(prefix .. "_swov_def", "swarm_overwhelmed", nil, { "Completely swarmed! Help me out!", "Too many on me! Get 'em off!" }, { tier = "override" }),

        r(prefix .. "_swhl_shk", "swarm_help", "shaken", { "Pack on me! Give me a hand!", "Getting swarmed here! Help!" }, { tier = "override" }),
        r(prefix .. "_swhl_hos", "swarm_help", "hostile", { "Quit standing there and help clear this pack!" }, { tier = "override" }),
        r(prefix .. "_swhl_agg", "swarm_help", "aggressive", { "They're piling on me! Help thin 'em out!" }, { tier = "override" }),
        r(prefix .. "_swhl_tac", "swarm_help", "tactical", { "Swarm on my position - need flank support!", "Getting boxed in - draw a few off me!" }, { tier = "override" }),
        r(prefix .. "_swhl_def", "swarm_help", nil, { "I'm swarmed! Need a hand over here!", "Getting surrounded! Pull a few off me!" }, { tier = "override" }),

        r(prefix .. "_swby_shk", "swarm_bystander_help", "shaken", { "Don't just stand there! Help us!" }),
        r(prefix .. "_swby_hos", "swarm_bystander_help", "hostile", { "Grab a weapon and get in here!" }),
        r(prefix .. "_swby_agg", "swarm_bystander_help", "aggressive", { "Quit watching and jump in!" }),
        r(prefix .. "_swby_tac", "swarm_bystander_help", "tactical", { "We're engaged - cover our flank!" }),
        r(prefix .. "_swby_def", "swarm_bystander_help", nil, { "Quit watching and help us out here!" }),

        r(prefix .. "_swthx", "swarm_rescue_thanks", nil, { "Thanks - thought they had me for a second!", "Appreciate the save! Owe you one!" }),

        r(prefix .. "_relp_shk", "reloading_panic", "shaken", { "Mag won't seat! Cover me!", "Reloading - keep 'em off me!" }, { tier = "override" }),
        r(prefix .. "_relp_hos", "reloading_panic", "hostile", { "Ran dry! Keep 'em back while I reload!" }, { tier = "override" }),
        r(prefix .. "_relp_agg", "reloading_panic", "aggressive", { "Reloading right in their faces - push 'em back!" }, { tier = "override" }),
        r(prefix .. "_relp_tac", "reloading_panic", "tactical", { "Mag's dry under pressure - hold that lane!" }, { tier = "override" }),
        r(prefix .. "_relp_def", "reloading_panic", nil, { "Dry right here! Reloading - cover me!" }, { tier = "override" }),

        r(prefix .. "_relc_tac", "reloading_cover", "tactical", { "Reloading! Cover my sector!", "Mag out - watch my front!" }),
        r(prefix .. "_relc_def", "reloading_cover", nil, { "Reloading! Cover me!", "Swapping mags - watch my back!" }),

        r(prefix .. "_last", "last_one", nil, { "Last one left! Put it down!" }),
        r(prefix .. "_bslf", "bandaging_self", nil, { "Cover me - bandaging up!" }),
        r(prefix .. "_ball", "bandaging_ally", nil, { "Cover us - patching a teammate!" }),
        r(prefix .. "_chki", "checkin_injured", nil, { "All clear! You okay?" }),
        r(prefix .. "_chkc_l", "checkin_clear", nil, { "All clear {scene.location}. Everybody good?", "That's the last of them {scene.location}. Everyone intact?" }, { requiresTokens = { "scene.location" } }),
        r(prefix .. "_chkc", "checkin_clear", nil, { "That's the last of them. Everybody good?" }),
        r(prefix .. "_rain", "weather_rain_open", nil, { "Starting to pour. We'll want cover soon." }),
        r(prefix .. "_stmw", "stamina_winded", nil, { "Give me a second to catch my breath." }),
        r(prefix .. "_stme", "stamina_exhausted", nil, { "Completely gassed! Cover me a second!" }, { tier = "override" }),

        r(prefix .. "_swpl_tac", "swarm_peel", "tactical", { "Boxed in - peeling back to open space!" }),
        r(prefix .. "_swpl_shk", "swarm_peel", "shaken", { "Too close! Backing out!" }),
        r(prefix .. "_swpl_hos", "swarm_peel", "hostile", { "Not getting cornered here! Shifting out!" }),
        r(prefix .. "_swpl_def", "swarm_peel", nil, { "Too crowded - pulling back for room!" }),

        r(prefix .. "_dmdg_tac", "damage_disengage", "tactical", { "Clipped me - creating distance!" }),
        r(prefix .. "_dmdg_shk", "damage_disengage", "shaken", { "Hit! Need room!" }),
        r(prefix .. "_dmdg_def", "damage_disengage", nil, { "Took a hit - backing off to reset!" }),

        r(prefix .. "_rstf_tac", "ranged_strafe", "tactical", { "Taking fire - don't bunch up!" }),
        r(prefix .. "_rstf_shk", "ranged_strafe", "shaken", { "Shooting right at me - moving!" }),
        r(prefix .. "_rstf_hos", "ranged_strafe", "hostile", { "Nice try! Flanking wide!" }),
        r(prefix .. "_rstf_def", "ranged_strafe", nil, { "Shifting angle - staying mobile!" }),

        r(prefix .. "_rlhp_tac", "ranged_low_hp_fallback", "tactical", { "Hit bad - breaking line of sight! Cover my retreat!" }, { tier = "override" }),
        r(prefix .. "_rlhp_shk", "ranged_low_hp_fallback", "shaken", { "Bleeding out here - getting behind cover!" }, { tier = "override" }),
        r(prefix .. "_rlhp_def", "ranged_low_hp_fallback", nil, { "Hurting bad! Falling back for cover!" }, { tier = "override" }),

        { id = prefix .. "_bond", when = { relBond = { "family", "parent", "child", "sibling", "lover", "spouse" } }, lines = { "Stay behind me! Watch out!" } },
        { id = prefix .. "_rough", when = { voiceRegister = "rough" }, lines = { "Drop 'em and keep moving!" } },
        { id = prefix .. "_merc", when = { voiceRegister = "mercantile" }, lines = { "Watch the goods - trouble ahead!" } },
        { id = prefix .. "_afr", when = { feeling = "afraid" }, lines = { isHostile and "Hostiles! Watch out - don't let them trap us!" or "Movement! Watch your back - don't let them close in!" } },
        { id = prefix .. "_ang", when = { feeling = "angry" }, lines = { isHostile and "Hostiles ahead - light 'em up!" or "Deadheads incoming - tear 'em down!" } },
        { id = prefix .. "_prd", when = { feeling = "proud" }, lines = { isHostile and "Hostiles spotted - we've got this, hold steady!" or "Movement ahead - nothing we can't handle!" } },
        { id = prefix .. "_tac", when = { combatStyle = "tactical" }, lines = { tacLine } },
        { id = prefix .. "_hos", when = { combatStyle = "hostile" }, lines = { hosLine } },
        { id = prefix .. "_def", tier = "fallback", lines = { defLine } },
    }
end

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.combat.ally_warn.callout.zombie"] = { feelingPolicy = "contextual" },
        ["semantic.combat.ally_warn.callout.hostile"] = { feelingPolicy = "contextual" },
        ["semantic.combat.ally_warn.reply.engaging"] = { feelingPolicy = "contextual" },
        ["semantic.combat.ally_warn.reply.alerted"] = { feelingPolicy = "contextual" },
        ["semantic.combat.ally_warn.reply.defensive"] = { feelingPolicy = "contextual" },
        ["semantic.combat.assist.gratitude"] = { feelingPolicy = "contextual" },
        ["semantic.combat.assist.companion_exchange"] = { feelingPolicy = "contextual" },
        ["semantic.combat.horde.prompt"] = { feelingPolicy = "contextual" },
        ["semantic.combat.horde"] = { feelingPolicy = "contextual" },
        ["semantic.combat.reaction"] = { feelingPolicy = "contextual" },
        ["combat.callout.reply_alerted"] = { feelingPolicy = "contextual" },
        ["combat.callout.reply_defensive"] = { feelingPolicy = "contextual" },
        ["combat.callout.reply_engage"] = { feelingPolicy = "contextual" },
        ["combat.callout.reply_wingman"] = { feelingPolicy = "contextual" },
        ["combat.callout.threat"] = { feelingPolicy = "contextual" },
        ["combat.checkin.reply"] = { feelingPolicy = "contextual" },
        ["combat.checkin.warn"] = { feelingPolicy = "contextual" },
        ["condition.stamina.reply"] = { feelingPolicy = "contextual" },
        ["condition.stamina.warn"] = { feelingPolicy = "contextual" },
        ["medical.bandage.cover_reply"] = { feelingPolicy = "contextual" },
        ["medical.bandage.cover_warn"] = { feelingPolicy = "contextual" },
        ["medical.injury.status_reply"] = { feelingPolicy = "contextual" },
        ["world.weather.rain_reply"] = { feelingPolicy = "contextual" },
        ["world.weather.rain_warn"] = { feelingPolicy = "contextual" },
        ["combat.horde.choice"] = { feelingPolicy = "composed" },
        ["combat.horde.deescalated"] = { feelingPolicy = "contextual" },
        ["combat.horde.default"] = { feelingPolicy = "contextual" },
        ["combat.horde.escalated"] = { feelingPolicy = "contextual" },
        ["combat.horde.started"] = { feelingPolicy = "contextual" },
        ["combat.reaction.default"] = { feelingPolicy = "contextual" },
        ["combat.reaction.retreat"] = { feelingPolicy = "contextual" },
        ["combat.reaction.threat"] = { feelingPolicy = "contextual" },
        ["combat.tactical_spatial.hostile"] = { feelingPolicy = "composed" },
        ["combat.tactical_spatial.zombie.clock"] = { feelingPolicy = "composed" },
        ["combat.tactical_spatial.zombie.coarse"] = { feelingPolicy = "composed" },
        ["combat.assault.betrayal"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.combat.ally_warn.callout.zombie"] = allyCalloutVariants("cw_awz", false),
        ["semantic.combat.ally_warn.callout.hostile"] = allyCalloutVariants("cw_awh", true),

        ["semantic.combat.ally_warn.reply.engaging"] = {
            r("cw_re_wm_shk", "wingman", "shaken", { "More of 'em? Stay close!" }),
            r("cw_re_wm_brv", "wingman", "brave", { "I'm ready. Let's finish them." }),
            r("cw_re_wm_agg", "wingman", "aggressive", { "Save one for me!" }),
            r("cw_re_wm_hos", "wingman", "hostile", { "Going around - save some for me!" }),
            r("cw_re_wm_tac", "wingman", "tactical", { "Flanking wide - keep 'em pinned!" }),
            r("cw_re_wm_def", "wingman", nil, { "Right behind you - taking the flank!" }),
            r("cw_re_an_tac", "anchor", "tactical", { "Rear guard set - push forward!" }),
            r("cw_re_an_def", "anchor", nil, { "Got the rear covered!" }),
            r("cw_re_shk", nil, "shaken", { "Stay right by me!" }),
            r("cw_re_hos", nil, "hostile", { "Got 'em in my sights - finishing this!" }),
            r("cw_re_agg", nil, "aggressive", { "Let's drop 'em!" }),
            r("cw_re_exh", nil, "exhausted", { "Beat as hell, but still watching your flank." }),
            r("cw_re_brv", nil, "brave", { "Ready. Let's drop 'em." }),
            r("cw_re_sup", nil, "supportive", { "Stay behind me if it gets ugly!" }),
            r("cw_re_tac", nil, "tactical", { "Visual confirmed - engaging!" }),
            { id = "cw_re_ang", when = { feeling = "angry" }, lines = { "Right behind you - tearing straight into them!" } },
            { id = "cw_re_afr", when = { feeling = "afraid" }, lines = { "Okay, okay - sticking right on your shoulder!" } },
            { id = "cw_re_prd", when = { feeling = "proud" }, lines = { "We've got this - moving in!" } },
            { id = "cw_re_def", tier = "fallback", lines = { "Moving in!" } },
        },

        ["semantic.combat.ally_warn.reply.alerted"] = {
            r("cw_ra_wm_shk", "wingman", "shaken", { "More of 'em? Stay close!" }),
            r("cw_ra_wm_brv", "wingman", "brave", { "Ready. Let's finish them." }),
            r("cw_ra_wm_agg", "wingman", "aggressive", { "Save one for me!" }),
            r("cw_ra_wm_tac", "wingman", "tactical", { "Covering your six - scanning!" }),
            r("cw_ra_wm_def", "wingman", nil, { "Moving up behind you!" }),
            r("cw_ra_an_tac", "anchor", "tactical", { "Rear guard set - push forward!" }),
            r("cw_ra_an_def", "anchor", nil, { "Got the rear covered!" }),
            r("cw_ra_hos", nil, "hostile", { "Keep 'em busy - coming over now!" }),
            r("cw_ra_tac", nil, "tactical", { "Copy contact - scanning now!" }),
            { id = "cw_ra_afr", when = { feeling = "afraid" }, lines = { "I hear 'em too - watching every corner!" } },
            { id = "cw_ra_ang", when = { feeling = "angry" }, lines = { "Good - let 'em come!" } },
            { id = "cw_ra_def", tier = "fallback", lines = { "Heard you - eyes up!" } },
        },

        ["semantic.combat.ally_warn.reply.defensive"] = {
            r("cw_rd_bld", "blindside_reply", nil, { "Good catch - I'm on it!" }),
            r("cw_rd_brc", "breach_reply", nil, { "I hear it - watching that entry!", "Got my eyes on it - ready if it gives!" }),
            r("cw_rd_hrd", "horde_reply", nil, { "Way too many - keep low and don't draw 'em!", "Copy that - stay clear of 'em!" }),
            r("cw_rd_swm", "swarm_help_reply", nil, { "Hang on - coming to pull 'em off!", "Hold tight - got your back!" }),
            r("cw_rd_swb", "swarm_bystander_help_reply", nil, { "Moving in! Hold tight!" }),
            r("cw_rd_rlc", "reloading_cover_reply", nil, { "Got you covered! Load it up!", "Covering you - hurry with that mag!" }),
            r("cw_rd_lst", "last_one_reply", nil, { "Finish it off - got your back!" }),
            r("cw_rd_cbn", "cover_bandage", nil, { "Got you covered! Take your time." }),
            r("cw_rd_ihb", "injured_has_bandage", nil, { "Bleeding a bit - got bandages, patching up." }),
            r("cw_rd_inb", "injured_no_bandage", nil, { "Bleeding and I'm out of bandages!" }, { tier = "override" }),
            r("cw_rd_mhb", "medic_has_bandage", nil, { "Got a spare bandage! Hold still!" }),
            r("cw_rd_mnb", "medic_no_bandage", nil, { "I'm out too! Keep pressure on it!" }),
            r("cw_rd_cok", "checkin_ok", nil, { "All good here." }),
            r("cw_rd_wrn", "weather_rain_reply", nil, { "Stay sharp - rain hides their footsteps." }),
            r("cw_rd_cwd", "cover_winded", nil, { "Got you covered! Catch your breath!" }),
            r("cw_rd_tcr", "tactical_cover_reply", nil, { "Move! Keeping 'em off your heels!", "Got your flank - reposition!" }),
            r("cw_rd_tfr", "tactical_fallback_reply", nil, { "Get to cover! Holding this lane!", "Fall back - I'll cover!" }),
            r("cw_rd_wm", "wingman", nil, { "You handle that one - staying clear!" }),
            r("cw_rd_shk", nil, "shaken", { "Be careful - I'm staying back!" }),
            { id = "cw_rd_afr", when = { feeling = "afraid" }, lines = { "Pulling back - don't let them box us in!" } },
            { id = "cw_rd_grt", when = { feeling = "grateful" }, lines = { "Good call - keeping clear and watching your back!" } },
            { id = "cw_rd_def", tier = "fallback", lines = { "Keeping clear!" } },
        },

        -- Post-combat assist gratitude (standalone sentences, no brittle DSL macros)
        ["semantic.combat.assist.gratitude"] = {
            { id = "cw_ag_hrd_n", when = { combatReactionRole = "assist_gratitude_horde", isNightOrDusk = true }, lines = { "Phew - that was a nasty pack in the dark. Thanks for having my back." } },
            { id = "cw_ag_hrd", when = { combatReactionRole = "assist_gratitude_horde" }, lines = { "Phew - that was a whole pack of deadheads. Thanks for stepping in." } },
            { id = "cw_ag_ngt", when = { combatReactionRole = "assist_gratitude_night" }, lines = { "Cut it close out here in the dark. Appreciate the backup." } },
            { id = "cw_ag_shk_i", when = { combatReactionRole = "assist_gratitude_shaken", injured = true }, lines = { "I barely kept standing. Thanks for pulling me out of that." } },
            { id = "cw_ag_shk", when = { combatReactionRole = "assist_gratitude_shaken" }, lines = { "That got ugly fast. Thanks for the save." } },
            { id = "cw_ag_war", when = { combatReactionRole = "assist_gratitude_wary" }, lines = { "Didn't expect you to help with those. Alright - I owe you one." } },
            { id = "cw_ag_wrm", when = { combatReactionRole = "assist_gratitude_warm" }, lines = { "Knew I could count on you. Thanks for having my back." } },
            { id = "cw_ag_ach_i", when = { combatReactionRole = "aftermath_checkin", injured = true }, lines = { "That looked like a bad hit - keep pressure on it while we clear out." } },
            { id = "cw_ag_ach", when = { combatReactionRole = "aftermath_checkin" }, lines = { "You breathing okay? Let's make sure the street's clear." } },
            { id = "cw_ag_grt", when = { feeling = "grateful" }, lines = { "Seriously, thank you - wouldn't be standing here without your help." } },
            { id = "cw_ag_afr", when = { feeling = "afraid" }, lines = { "My hands are still shaking... thank god you jumped in when you did." } },
            { id = "cw_ag_prd", when = { feeling = "proud" }, lines = { "Clean teamwork! Dropped the whole lot of them together." } },
            { id = "cw_ag_def", tier = "fallback", lines = { "Those closed in fast. Thanks for the backup." } },
        },
        ["semantic.combat.assist.companion_exchange"] = {
            { id = "cw_ace_hrd", when = { combatReactionRole = "companion_exchange_horde_open" }, lines = { "Your group really held the line against that pack. Didn't think folks out here still had people's backs." } },
            { id = "cw_ace_on", when = { combatReactionRole = "companion_exchange_open", isNightOrDusk = true }, lines = { "Glad you came down this road in the dark. Thanks for stepping in." } },
            { id = "cw_ace_ow", when = { combatReactionRole = "companion_exchange_open", relTier = "wary" }, lines = { "You fight tight. Thanks for pulling those off me, even if we're strangers." } },
            { id = "cw_ace_od", when = { combatReactionRole = "companion_exchange_open" }, lines = { "Appreciate you stepping in on those. Nice to see people looking out for each other." } },
            { id = "cw_ace_chk", when = { combatReactionRole = "companion_exchange_checkin" }, lines = { "Don't mention it - you patched up alright? Looked like you took a hit." } },
            { id = "cw_ace_ngt", when = { combatReactionRole = "companion_exchange_night" }, lines = { "No problem. Stay sharp - dark makes everything twice as risky." } },
            { id = "cw_ace_rs", when = { combatReactionRole = "companion_exchange_reply", socialStyle = { "warm", "friendly", "protective" } }, lines = { "Anytime. Nobody's making it through this alone anyway." } },
            { id = "cw_ace_grt", when = { feeling = "grateful" }, lines = { "I owe you big for stepping in like that. Stay safe out there." } },
            { id = "cw_ace_sus", when = { feeling = "suspicious" }, lines = { "Appreciate the help - still keeping my eyes open, though." } },
            { id = "cw_ace_def", tier = "fallback", lines = { "Just doing what needed doing. Stay sharp." } },
        },

        -- Horde prompt & reactions
        ["semantic.combat.horde.prompt"] = {
            r("cw_hp_eag_l", nil, { "aggressive", "brave" }, { "Hell of a crowd {scene.location}. We taking them?" }, { requiresTokens = { "scene.location" } }),
            r("cw_hp_shk_l", nil, "shaken", { "That's way too many {scene.location}. Are we really fighting that?" }, { requiresTokens = { "scene.location" } }),
            r("cw_hp_res_l", nil, { "reserved", "cold" }, { "Full horde {scene.location}. Engage or go around?" }, { requiresTokens = { "scene.location" } }),
            r("cw_hp_loc", nil, nil, { "That's a massive crowd {scene.location}. Fighting or going around?" }, { requiresTokens = { "scene.location" } }),
            r("cw_hp_eag", nil, { "aggressive", "brave" }, { "Hell of a crowd. We taking them?" }),
            r("cw_hp_shk", nil, "shaken", { "That's a lot of them. Are we really fighting that?" }),
            r("cw_hp_res", nil, { "reserved", "cold" }, { "Horde ahead. Engage or go around?" }),
            { id = "cw_hp_afr", when = { feeling = "afraid" }, lines = { "Too many - please tell me we're going around them." } },
            { id = "cw_hp_ang", when = { feeling = "angry" }, lines = { "Whole herd blocking our path - say the word and we clear 'em." } },
            { id = "cw_hp_def", tier = "fallback", lines = { "That's a lot of them. Fighting or going around?" } },
        },
        ["semantic.combat.horde"] = {
            { id = "cw_h_esc_l", when = { hordePhase = "escalated", requiresTokens = { "scene.location" } }, lines = { "More are piling in {scene.location}. Getting bad." } },
            { id = "cw_h_str_l", when = { hordePhase = "started", requiresTokens = { "scene.location" } }, lines = { "Massive crowd {scene.location}. Stay sharp and keep quiet." } },
            { id = "cw_h_esc", when = { hordePhase = "escalated" }, lines = { "More are piling in. Getting bad." } },
            { id = "cw_h_dec", when = { hordePhase = "deescalated" }, lines = { "Thinning out. Don't relax yet." } },
            { id = "cw_h_str", when = { hordePhase = "started" }, lines = { "That's a lot of them. Stay sharp." } },
            { id = "cw_h_afr", when = { feeling = "afraid" }, lines = { "Horde's right there - keep low and don't make a sound!" } },
            { id = "cw_h_ang", when = { feeling = "angry" }, lines = { "Damn herd's everywhere - watch your flank!" } },
            { id = "cw_h_def", tier = "fallback", lines = { "Horde nearby. Keep your eyes up." } },
        },
        ["semantic.combat.reaction"] = {
            { id = "cw_rx_ret", when = { eventType = "zombie_stamina_retreat" }, lines = { "Need a moment before I can swing again." } },
            { id = "cw_rx_thr", when = { eventType = { "combat_awareness", "zombie_horde_detected" } }, lines = { "Threat's down. Stay alert." } },
            { id = "cw_rx_prd", when = { feeling = "proud" }, lines = { "Clean finish. Nothing gets past us." } },
            { id = "cw_rx_afr", when = { feeling = "afraid" }, lines = { "Thank god that's over - check the corners." } },
            { id = "cw_rx_def", tier = "fallback", lines = { "Good work. Keep watching the area." } },
        },

        -- Legacy non-semantic combat_dialogue pools preserved for direct callers
        ["combat.callout.reply_alerted"] = topicList("cd_cra", {
            alerted_neutral = "Heard you! Scanning now!",
            alerted_tactical = "Copy contact - scanning!",
            alerted_hostile = "Keep 'em busy - coming over!",
            blindside_reply = "Good catch - on it!",
            last_one_reply = "Finish it off - got your back!",
            default = "Eyes up!",
        }, {
            { id = "cd_cra_afr", when = { feeling = "afraid" }, lines = { "Where?! Watching the corners!" } },
            { id = "cd_cra_ang", when = { feeling = "angry" }, lines = { "Bring 'em on - eyes up!" } },
        }),
        ["combat.callout.reply_defensive"] = topicList("cd_crd", {
            defensive_neutral = "Keeping clear!",
            defensive_shaken = "Be careful - staying back!",
            wingman_defensive = "You handle that one - staying clear!",
            default = "Staying back!",
        }, {
            { id = "cd_crd_afr", when = { feeling = "afraid" }, lines = { "Pulling back - watch yourself!" } },
            { id = "cd_crd_grt", when = { feeling = "grateful" }, lines = { "Staying back and covering your flank!" } },
        }),
        ["combat.callout.reply_engage"] = topicList("cd_cre", {
            engaging_neutral = "Closing in!",
            engaging_tactical = "Visual confirmed - engaging!",
            engaging_hostile = "In my sights - finishing this!",
            engaging_shaken = "Stay right by me!",
            engaging_brave = "Ready. Let's drop 'em.",
            engaging_aggressive = "Save one for me!",
            engaging_supportive = "Stay behind me if it gets ugly!",
            engaging_exhausted = "Beat as hell, still watching your flank.",
            anchor_combat = "Got the rear covered!",
            anchor_tactical = "Rear guard set - push forward!",
            default = "Moving in!",
        }, {
            { id = "cd_cre_ang", when = { feeling = "angry" }, lines = { "Let's tear right through them!" } },
            { id = "cd_cre_afr", when = { feeling = "afraid" }, lines = { "Stick close - moving up with you!" } },
        }),
        ["combat.callout.reply_wingman"] = topicList("cd_crw", {
            engaging_neutral = "Right behind you - taking the flank!",
            engaging_tactical = "Flanking wide - keep 'em pinned!",
            engaging_hostile = "Going around - save some for me!",
            shaken = "More of 'em? Stay close!",
            brave = "Ready. Let's finish them.",
            aggressive = "Save one for me!",
            alerted_neutral = "Moving up behind you!",
            alerted_tactical = "Covering your six!",
            default = "On your flank!",
        }, {
            { id = "cd_crw_prd", when = { feeling = "proud" }, lines = { "Right on your flank - we've got this!" } },
            { id = "cd_crw_afr", when = { feeling = "afraid" }, lines = { "Don't get separated - sticking to your flank!" } },
        }),
        ["combat.callout.threat"] = topicList("cd_cth", {
            zombie_neutral = "Heads up - got movement!",
            zombie_tactical = "Contact - weapons up!",
            zombie_hostile = "Drop 'em!",
            hostile_neutral = "Watch out - hostile spotted!",
            hostile_tactical = "Hostile contact - weapons ready!",
            hostile_hostile = "Flush 'em out!",
            crawler = "Crawler down low! Watch your feet!",
            blindside = "Look out! Right behind you!",
            last_one = "Last one left! Put it down!",
            default = "Contact!",
        }, {
            { id = "cd_cth_afr", when = { feeling = "afraid" }, lines = { "Contact - watch out, they're close!" } },
            { id = "cd_cth_ang", when = { feeling = "angry" }, lines = { "Contact ahead - drop every last one!" } },
        }),
        ["combat.checkin.reply"] = feelCombat("cd_ckr", "All good here.", "Shaken up, but still standing.", "Not a scratch - ready for more."),
        ["combat.checkin.warn"] = topicList("cd_ckw", { injured = "All clear! You okay?", clear = "Last of them. Everybody good?", default = "All clear?" }, {
            { id = "cd_ckw_afr", when = { feeling = "afraid" }, lines = { "Tell me that's all of them - anybody bit?" } },
            { id = "cd_ckw_prd", when = { feeling = "proud" }, lines = { "Swept clean! Everybody still in one piece?" } },
        }),
        ["condition.stamina.reply"] = feelCombat("cd_csr", "Got you covered! Catch your breath!", "Breathe fast - I'll try to hold them off!", "Take ten, I'll smash anything that steps close!"),
        ["condition.stamina.warn"] = topicList("cd_csw", { winded = "Give me a second to catch my breath.", exhausted = "Completely gassed! Cover me!", default = "Need a breath." }, {
            { id = "cd_csw_afr", when = { feeling = "afraid" }, lines = { "Can't breathe - don't leave me behind!" } },
            { id = "cd_csw_ann", when = { feeling = "annoyed" }, lines = { "Lungs are burning - give me five seconds." } },
        }),
        ["medical.bandage.cover_reply"] = feelCombat("cd_bcr", "Got you covered! Take your time.", "Hurry with that wrap - keeping eyes on the door!", "Wrap it tight - nothing's getting past me!"),
        ["medical.bandage.cover_warn"] = topicList("cd_bcw", { self = "Cover me - bandaging up!", ally = "Cover us - patching a teammate!", default = "Bandaging!" }, {
            { id = "cd_bcw_afr", when = { feeling = "afraid" }, lines = { "Keep 'em off me while I tie this bleed!" } },
            { id = "cd_bcw_ang", when = { feeling = "angry" }, lines = { "Hold the line a second while I wrap this cut!" } },
        }),
        ["medical.injury.status_reply"] = topicList("cd_isr", {
            injured_has_bandage = "Bleeding a bit - got bandages, patching up.",
            injured_no_bandage = "Bleeding and I'm out of bandages!",
            medic_has_bandage = "Got a spare bandage! Hold still!",
            medic_no_bandage = "I'm out too! Keep pressure on it!",
            default = "Still holding together.",
        }, {
            { id = "cd_isr_afr", when = { feeling = "afraid" }, lines = { "Hurting pretty bad... just keep them away from me." } },
            { id = "cd_isr_ang", when = { feeling = "angry" }, lines = { "Just a bleed - I'm still fighting." } },
        }),
        ["world.weather.rain_reply"] = feelCombat("cd_wrr", "Keep your eyes peeled - rain hides their footsteps.", "Hate fighting blind in the rain - stick close.", "Damn rain - keep your ears open anyway."),
        ["world.weather.rain_warn"] = feelCombat("cd_wrw", "Starting to pour. We'll want cover soon.", "Downpour's starting - we're gonna lose sightlines fast.", "Great, pouring rain on top of everything else."),
        ["combat.horde.choice"] = topicList("cd_chc", { avoid = "Go around.", engage = "Take them.", hold = "Hold for now.", default = "Hold." }),
        ["combat.horde.deescalated"] = feelCombat("cd_chd", "Thinning out. Don't relax yet.", "Finally thinning out... don't let your guard drop.", "Good - they're thinning out, keep pushing."),
        ["combat.horde.default"] = feelCombat("cd_ch0", "Horde nearby. Keep your eyes up.", "Horde's close - stay quiet and watch our exit.", "Horde nearby - weapons ready."),
        ["combat.horde.escalated"] = feelCombat("cd_che", "More are piling in. Getting bad.", "Too many piling in - we need an exit now!", "More piling in - hold tight and hit hard!"),
        ["combat.horde.started"] = feelCombat("cd_chs", "That's a lot of them. Stay sharp.", "Whole crowd ahead - don't draw them over here!", "Big pack right ahead - watch your swing!"),
        ["combat.reaction.default"] = feelCombat("cd_cr0", "Good work. Keep watching the area.", "Thank god that's clear - keep scanning.", "Solid work - stay ready for the next batch."),
        ["combat.reaction.retreat"] = feelCombat("cd_crr", "Need a moment before I can swing again.", "Arms are spent - pulling back a second!", "Give me five seconds to catch my breath, then I'm back in."),
        ["combat.reaction.threat"] = feelCombat("cd_crt", "Threat's down. Stay alert.", "It's down... check behind us.", "Down for good. Keep moving."),
        ["combat.tactical_spatial.hostile"] = {
            { id = "cd_tsh_clk", when = { topic = "clock", requiresTokens = { "scene.clock" } }, lines = { "Hostiles at {scene.clock}!" } },
            { id = "cd_tsh_crs", when = { topic = "coarse", requiresTokens = { "scene.relative" } }, lines = { "Hostiles {scene.relative}!" } },
            { id = "cd_tsh_def", tier = "fallback", lines = { "Hostiles spotted!" } },
        },
        ["combat.tactical_spatial.zombie.clock"] = single("cd_tszc", "Zombies, {scene.clock}!", { "scene.clock" }),
        ["combat.tactical_spatial.zombie.coarse"] = single("cd_tszr", "Zombies {scene.relative}!", { "scene.relative" }),
        ["combat.assault.betrayal"] = topicList("cd_ab", {
            shaken = "Why are you attacking me? Stay back!", brave = "Big mistake jumping someone minding their own!",
            aggressive = "Thought I was an easy target? Big mistake!", default = "I wasn't looking for a fight - now you've got one!",
        }, {
            { id = "cd_ab_ang", when = { feeling = "angry" }, lines = { "You backstabbing bastard! You're dead!" } },
            { id = "cd_ab_afr", when = { feeling = "afraid" }, lines = { "Stop! Why are you doing this?! Stay back!" } },
            { id = "cd_ab_sad", when = { feeling = "sad" }, lines = { "I trusted you... why would you turn on me like this?!" } },
            { id = "cd_ab_dis", when = { feeling = "disgust" }, lines = { "You're lower than the dead. Get away from me!" } },
        }),
    },
})
