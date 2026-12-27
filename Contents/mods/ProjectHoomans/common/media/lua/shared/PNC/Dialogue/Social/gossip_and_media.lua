-- Consolidated ProjectHoomans world-sighting, radio/AEBS, and TV/VHS gossip pools.
-- Replaces: gossip_core, gossip_radio, gossip_tv_media.
-- Distinguishes firsthand eyewitnesses from secondhand rumors; strict token guards.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "ProjectHoomans",
    pools = {
        ["semantic.gossip.world.opening"] = {
            -- World sightings & threat patterns
            { id = "gw_threat_7d", when = { topic = "threat_pattern_7d" }, lines = { "We've been hit hard this past week - someone's testing our perimeter." } },
            { id = "gw_chopper", when = { topic = "helicopter_event" }, lines = { "That chopper drew half the dead in the county right through here." } },
            { id = "gw_med_wreck_fh", when = { topic = "medical_wreck", firsthand = true, requiresTokens = { "scene.location" } }, lines = { "I saw a crashed ambulance {scene.location} - might still have meds." } },
            { id = "gw_med_wreck", when = { topic = "medical_wreck", requiresTokens = { "scene.location" } }, lines = { "Word is there's a crashed ambulance {scene.location} worth checking." } },
            { id = "gw_police", when = { topic = "police_blockade", requiresTokens = { "scene.location" } }, lines = { "Ran into a police blockade {scene.location}. Things went sideways there." } },
            { id = "gw_bandits", when = { topic = "bandit_activity", requiresTokens = { "scene.location" } }, lines = { "Spotted bandits on the road {scene.location}. Stay sharp." } },
            { id = "gw_horde", when = { topic = "horde_sighting", requiresTokens = { "scene.location" } }, lines = { "Big horde moving {scene.location}. Wouldn't go over there alone." } },
            { id = "gw_gunshot", when = { topic = "meta_gunshot", requiresTokens = { "scene.location" } }, lines = { "Heard gunfire {scene.location}. Somebody's still fighting out there." } },
            { id = "gw_scream", when = { topic = "meta_scream", requiresTokens = { "scene.location" } }, lines = { "Heard someone screaming {scene.location}. Didn't sound good." } },
            -- Radio / AEBS
            { id = "gw_aebs_air", when = { topic = "aebs_air_activity", requiresTokens = { "slot.gossip_headline" } }, lines = { "Caught the emergency broadcast: {slot.gossip_headline}" } },
            { id = "gw_aebs_util", when = { topic = "aebs_utilities", requiresTokens = { "slot.gossip_headline" } }, lines = { "Emergency broadcast warned about the grid: {slot.gossip_headline}" } },
            { id = "gw_aebs_power", when = { topic = "aebs_power_warning" }, lines = { "Caught a warning on the emergency band - power grid's failing." } },
            { id = "gw_aebs_weather", when = { topic = "aebs_weather_warning" }, lines = { "Emergency band warned rough weather's rolling in." } },
            { id = "gw_pastor_w", when = { topic = "pastor_radio", feelingFamily = "positive" }, lines = { "Caught that pastor on the radio - honestly gave me a little comfort." } },
            { id = "gw_pastor_c", when = { topic = "pastor_radio", feelingFamily = "aversive" }, lines = { "Caught some preacher on the band. Prayers don't stop walkers." } },
            { id = "gw_pastor", when = { topic = "pastor_radio" }, lines = { "Heard a preacher still broadcasting out there." } },
            { id = "gw_news_out", when = { topic = "news_outbreak" }, lines = { "Caught a grim news report on the radio - sounds worse past the county line." } },
            { id = "gw_ob_refugee", when = { topic = "open_band_refugee" }, lines = { "Heard refugees calling on open band - hope they find solid walls." } },
            { id = "gw_ob_trader", when = { topic = "open_band_trader" }, lines = { "Picked up a trader group on open band moving through the county." } },
            { id = "gw_ob_settle", when = { topic = "open_band_settlement" }, lines = { "A settlement's still broadcasting on open band - folks are actually rebuilding." } },
            { id = "gw_ob_trap", when = { topic = "open_band_looter_trap" }, lines = { "Heard looters running a fake supply call on open band. Watch out." } },
            { id = "gw_numbers", when = { topic = "numbers_station" }, lines = { "Caught a numbers station looping on shortwave. Gives me the chills." } },
            { id = "gw_cannibal", when = { topic = "cannibal_radio" }, lines = { "Heard something sick on the airwaves earlier. Stay off that frequency." } },
            -- TV / VHS media
            { id = "gw_skill_w", when = { topic = "skill_show", stance = "positive" }, lines = { "Caught an old skill show earlier - actually picked up a trick or two." } },
            { id = "gw_skill", when = { topic = "skill_show" }, lines = { "Watched part of a how-to tape. Handy if we find the gear for it." } },
            { id = "gw_hvhs", when = { topic = "home_vhs" }, lines = { "Watched an old home tape. Reminds you what normal felt like." } },
            { id = "gw_music", when = { topic = "music_radio" }, lines = { "Caught a bit of music on the dial. Forgot how much I missed that." } },
            { id = "gw_ent", when = { topic = "entertainment_tv" }, lines = { "Caught part of an old show. Nice break from the noise outside." } },
            { id = "gw_afraid_gen", when = { feeling = "afraid" }, lines = { "Heard bad chatter on the road earlier - keep your eyes peeled." } },
            { id = "gw_default", tier = "fallback", lines = { "Spotted something strange out on the roads earlier." } },
        },

        ["semantic.gossip.world.followup"] = {
            { id = "gwf_afraid", when = { feeling = "afraid" }, lines = { "Didn't stick around to check closely - way too risky out there." } },
            { id = "gwf_pos", when = { action = "stance_positive" }, lines = { "Glad we see it the same way. Makes moving together easier." } },
            { id = "gwf_neu", when = { action = "stance_neutral" }, lines = { "Hard to call either way. We'll see how it plays out." } },
            { id = "gwf_neg", when = { action = "stance_negative" }, lines = { "Fair enough - better skeptical than dead out here." } },
            { id = "gwf_where", when = { action = "where", requiresTokens = { "scene.location" } }, lines = { "It was {scene.location}." } },
            { id = "gwf_when", when = { action = "when", requiresTokens = { "slot.gossip_time" } }, lines = { "Happened {slot.gossip_time}, right before things went quiet." } },
            { id = "gwf_who", when = { action = "who" }, lines = { "Couldn't make out any faces - kept my distance." } },
            { id = "gwf_plan", when = { action = "plan" }, lines = { "Best we can do is stay sharp and avoid walking straight into trouble." } },
            { id = "gwf_more_med", when = { topic = "medical_wreck", action = "more" }, lines = { "Cab was already picked over, though the back doors looked jammed." } },
            { id = "gwf_more_pol", when = { topic = "police_blockade", action = "more" }, lines = { "Shell casings and tipped barricades - didn't stick around long." } },
            { id = "gwf_more_ban", when = { topic = "bandit_activity", action = "more" }, lines = { "They were armed and moving fast. Kept low until they cleared." } },
            { id = "gwf_default", tier = "fallback", lines = { "Didn't linger long enough to search - too many stragglers around." } },
        },

        ["semantic.gossip.world.closure"] = {
            { id = "gwc_afraid", when = { feeling = "afraid" }, lines = { "Stay off the open roads until we know it's clear." } },
            { id = "gwc_warm", when = { feelingFamily = "positive" }, lines = { "Watch yourself out there - glad I could pass it along." } },
            { id = "gwc_default", tier = "fallback", lines = { "Best keep our heads up either way.", "Just thought you should know." } },
        },
    },
})
