-- Consolidated ProjectHoomans ambient immersion, weather, exposure,
-- building/room notices (merged with zero duplicates), darkness/daycycle,
-- quiet moments, and vehicle banter.
-- Replaces: ambient_immersion, world_weather_*, weather_flow,
-- world_exposure_*, world_building_rooms, world_immersion_beats, world_vehicle_banter.
-- Pure ASCII, standalone sentences, no {listener.name} spam.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function r(id, role, lines, extra)
    local when = role and { combatReactionRole = role } or {}
    local hasWhen = role ~= nil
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

local function roomSet(prefix, open, reply, chime)
    return {
        r(prefix .. "_o", prefix .. "_open", { open }),
        r(prefix .. "_r", prefix .. "_reply", { reply }),
        r(prefix .. "_c", prefix .. "_chime", { chime }),
    }
end

local rooms = {}
local function addRoom(slug, open, reply, chime)
    local items = roomSet("room_" .. slug, open, reply, chime)
    for i = 1, #items do rooms[#rooms + 1] = items[i] end
end

addRoom("police", "Police station - check the evidence lockers and armory.", "Cops in riot gear are tough if any turned inside.", "Grab any holsters, radios, or spare mags.")
addRoom("firestation", "Fire station - best spot in Knox for axes, turnout gear, and medkits.", "Solid fire axe and heavy jacket beat getting scratched.", "Check the bays and upstairs bunks too.")
addRoom("military", "Military compound - expect heavy gear and heavy resistance.", "Watch every doorway. If soldiers went down here, it wasn't quiet.", "MREs, rucksacks, and rifles worth sweeping.")
addRoom("prison", "A prison? Tell me we're not staying long - death trap.", "Keep an exit route clear. One locked gate boxes us in.", "Guard towers and armory first, then out.")
addRoom("school", "School building - check lockers for bags and library for books.", "Long hallways echo bad - keep voices low.", "Cafeteria and nurse's office are worth a look.")
addRoom("restaurant", "Diner here - check dry storage for canned stock.", "Anything in the freezers is probably spoiled by now.", "I'd trade half my pack for a fresh hot burger.")
addRoom("bakery", "Bakery - might still have flour, sugar, or cans in back.", "Non-perishables and big cooking pots are always handy.", "Check behind the counter before moving on.")
addRoom("grocery", "Grocery store! Hit the canned aisles before anyone else clears it.", "Watch the endcaps - big stores always have stragglers.", "High-calorie cans and water bottles first.")
addRoom("hardware", "Hardware store - nails, saws, sledges, and duct tape!", "One good crowbar or box of nails goes a long way.", "Check the back loading bay for generators or gas cans.")
addRoom("clothing", "Clothing shop - good chance to swap torn layers or grab coats.", "Leather jackets and sturdy boots beat thin shirts.", "Extra cloth strips for bandages are worth grabbing.")
addRoom("electronics", "Electronics shop - check for batteries, flashlights, and radios.", "Grab any skill VHS tapes or walkie-talkies too.", "Scrap electronics come in handy for generators.")
addRoom("bank", "A bank - funny how stacks of cash aren't worth a can of beans now.", "Check the break room and guard desk for a pistol or first-aid kit.", "Heavy doors at least - good in a pinch.")
addRoom("office", "Office building - check the break room for snacks and desks for notes.", "Watch the cubicles - easy for walkers to hide behind partitions.", "Good vantage points upstairs for scouting.")
addRoom("motel", "Motel rooms - decent spot to hole up if we clear the doors.", "Listen at every door before opening.", "Luggage inside sometimes has spare clothes and meds.")
addRoom("gasstation", "Gas station! Check pumps and grab fuel cans or snacks.", "Keep an eye on the forecourt - wide open from every side.", "A generator can still run those pumps once power's out.")
addRoom("warehouse", "Warehouse - crates could be packed with tools, seeds, or generators!", "Sweep the catwalks and corners first - big echoey space.", "Bring a crowbar for the back stack.")
addRoom("farm", "Farmstead - check the barn and sheds for tools, seeds, and sacks.", "Quiet compared to town - good spot to catch our breath.", "Plenty of open sightlines out here.")
addRoom("gym", "Rec center - check locker rooms for duffel bags and bottles.", "Wide open floor - easy to kite if anything wanders in.", "Never thought I'd be looting a gym to survive.")
addRoom("house", "Residential house - quick sweep and check bathroom cabinets for meds.", "Closing curtains keeps prying eyes off the windows.", "Check the closets and attached garage.")
addRoom("pharmacy", "Pharmacy! Check behind the counter for antibiotics and bandages.", "Grabbing any painkillers or disinfectant we spot.", "Check the back storage room behind the register.")
addRoom("clinic", "Medical clinic - eyes open for suture needles and clean bandages.", "Clear the exam rooms first before looting.", "Clinics always drew crowds when things went sideways.")
addRoom("armory", "Armory - fingers crossed it isn't picked clean.", "Check racks and ammo boxes, watch for locked doors.", "Don't overload on ammo if we still have to run.")
addRoom("library", "Library - might find survival manuals or skill books.", "Worth scanning shelves for carpentry or medical guides.", "Grab a magazine too if you see one - helps morale.")
addRoom("kitchen", "Kitchen here - check pantry and cabinets for canned goods.", "Skip the fridge if power's been out - no food poisoning.", "Check drawers for a good knife or can opener.")
addRoom("bar", "A bar - grab high-proof liquor for disinfecting wounds.", "Yeah, totally just for wounds.", "Check behind the tap - sometimes folks stashed a shotgun.")
addRoom("church", "Quiet in here... feels strange stepping into a church after all this.", "Let's stay respectful, sweep the pews, keep voices low.", "Good thick walls - decent spot to catch our breath.")
rooms[#rooms + 1] = r("room_dynamic_ol", "room_dynamic_open", { "Stepping into {scene.location} - sweep the corners before grabbing anything." }, { requiresTokens = { "scene.location" } })
rooms[#rooms + 1] = r("room_dynamic_o", "room_dynamic_open", { "Watch the corners in here before grabbing anything." })
rooms[#rooms + 1] = r("room_dynamic_r", "room_dynamic_reply", { "Keep your sightlines clear - never know what's tucked away." })
rooms[#rooms + 1] = r("room_dynamic_c", "room_dynamic_chime", { "Check the back counters and shelves before we move on." })
addRoom("store", "Storefront here - sweep the aisles quick and clean.", "Watch the glass windows - anything outside can spot us.", "Back storeroom usually has untouched crates.")
addRoom("garage", "Garage - keep an eye out for tools, gas cans, or a generator.", "Wrenches, duct tape, and spare parts are always useful.", "Check the wall shelves before heading out.")
rooms[#rooms + 1] = { id = "room_afr", when = { feeling = "afraid" }, lines = { "Check every doorway slow - hate walking into tight rooms blind." } }
rooms[#rooms + 1] = { id = "room_hap", when = { feeling = "happy" }, lines = { "Let's sweep this room and see what goodies are tucked away!" } }
rooms[#rooms + 1] = { id = "room_default", tier = "fallback", lines = { "Let's sweep this room and see what's useful." } }

Dialogue.Define({
    owner = "ProjectHoomans",
    poolMeta = {
        ["semantic.ambient.rain_shelter.enter"] = { feelingPolicy = "contextual" },
        ["semantic.ambient.rain_shelter.clear"] = { feelingPolicy = "contextual" },
        ["semantic.ambient.chopper_shelter.enter"] = { feelingPolicy = "contextual" },
        ["semantic.ambient.chopper_shelter.clear"] = { feelingPolicy = "contextual" },
        ["semantic.ambient.world_event.react"] = { feelingPolicy = "contextual" },
        ["semantic.ambient.player_sight"] = { feelingPolicy = "contextual" },
        ["semantic.world.room.notice"] = { feelingPolicy = "contextual" },
        ["semantic.world.darkness"] = { feelingPolicy = "contextual" },
        ["semantic.world.daycycle"] = { feelingPolicy = "contextual" },
        ["semantic.world.quiet_moment"] = { feelingPolicy = "contextual" },
        ["semantic.world.exposure.relief"] = { feelingPolicy = "contextual" },
        ["semantic.world.exposure.suggest"] = { feelingPolicy = "contextual" },
        ["semantic.world.weather.snow"] = { feelingPolicy = "contextual" },
        ["semantic.world.weather.fog"] = { feelingPolicy = "contextual" },
        ["semantic.world.weather.wind"] = { feelingPolicy = "contextual" },
        ["semantic.world.weather.temperature"] = { feelingPolicy = "contextual" },
        ["semantic.world.weather.rain"] = { feelingPolicy = "contextual" },
        ["semantic.world.weather.thunder"] = { feelingPolicy = "contextual" },
        ["semantic.flow.weather.raining"] = { feelingPolicy = "composed" },
        ["semantic.flow.weather.clear"] = { feelingPolicy = "composed" },
        ["semantic.flow.weather.unknown"] = { feelingPolicy = "composed" },
        ["semantic.world.vehicle.banter"] = { feelingPolicy = "contextual" },
    },
    pools = {
        ["semantic.ambient.rain_shelter.enter"] = {
            r("wr_rse_o", "open", { "Glad we got under a roof before that soaked us through.", "Wait out this rain inside - no sense catching a chill." }),
            r("wr_rse_r", "reply", { "Better dry in here than trudging through mud.", "Catch our breath until it lets up." }),
            { id = "wr_rse_grt", when = { feeling = "grateful" }, lines = { "Thank goodness for a dry ceiling - appreciate ducking in here." } },
            { id = "wr_rse_ann", when = { feeling = "annoyed" }, lines = { "Soaked half to the bone already. At least this roof holds." } },
            { id = "wr_rse_def", tier = "fallback", lines = { "Good to be out of the rain for a bit." } },
        },
        ["semantic.ambient.rain_shelter.clear"] = {
            r("wr_rsc_o", "open", { "Rain's letting up. Let's get moving.", "Looks clear enough - time to hit the road." }),
            r("wr_rsc_r", "reply", { "Right behind you. Eyes open.", "About time. Let's go." }),
            { id = "wr_rsc_hap", when = { feeling = "happy" }, lines = { "Skies are finally breaking - let's get rolling!" } },
            { id = "wr_rsc_ann", when = { feeling = "annoyed" }, lines = { "About damn time that rain quit. Move out." } },
            { id = "wr_rsc_def", tier = "fallback", lines = { "Weather's clearing - time to move." } },
        },
        ["semantic.ambient.chopper_shelter.enter"] = {
            r("wr_cse_o", "open", { "Under a roof - stay away from windows till that chopper passes.", "Out of sight in here. Hold tight till it moves on." }),
            r("wr_cse_r", "reply", { "Better cramped in here than spotted on the street.", "Listening at the door - ready if anything bangs." }),
            { id = "wr_cse_afr", when = { feeling = "afraid" }, lines = { "Keep low, stay off the glass - hope it didn't spot us!" } },
            { id = "wr_cse_ang", when = { feeling = "angry" }, lines = { "Damn helicopter pinning us indoors. Hold the door." } },
            { id = "wr_cse_def", tier = "fallback", lines = { "Hunkering down until that chopper leaves." } },
        },
        ["semantic.ambient.chopper_shelter.clear"] = {
            r("wr_csc_o", "open", { "Chopper's gone. Ease back out and watch for stragglers.", "Quiet overhead - time to move, weapons ready." }),
            r("wr_csc_r", "reply", { "Right behind you. Watch the corners.", "Let's go - don't get trapped in here." }),
            { id = "wr_csc_grt", when = { feeling = "grateful" }, lines = { "Thank god those rotors are gone. Ease out slow." } },
            { id = "wr_csc_afr", when = { feeling = "afraid" }, lines = { "Chopper's gone, though half the street's probably packed with walkers..." } },
            { id = "wr_csc_def", tier = "fallback", lines = { "Chopper passed - heading out carefully." } },
        },
        ["semantic.ambient.world_event.react"] = {
            r("wr_we_gs_r", "open", { "Shots nearby - somebody's burning ammo or dropping loot." }, { topic = "meta_gunshot", voiceRegister = "rough" }),
            r("wr_we_gs_t", "open", { "Gunfire nearby. Check angles and stay off the centerline." }, { topic = "meta_gunshot", voiceRegister = "tactical" }),
            r("wr_we_gs_o", "open", { "Hold up - hear those shots? Keep your head down." }, { topic = "meta_gunshot" }),
            r("wr_we_gs_p", "reply", { "Every dead one in earshot is heading that way. Stay sharp." }, { topic = "meta_gunshot" }),
            r("wr_we_sc_r", "open", { "Someone's screaming - means free pickings or a bad way to die. Keep moving." }, { topic = "meta_scream", voiceRegister = "rough" }),
            r("wr_we_sc_w", "open", { "Oh god... did you hear that scream? I hope they made it out." }, { topic = "meta_scream", voiceRegister = "warm" }),
            r("wr_we_sc_o", "open", { "Hear that scream? Somebody's in real trouble over there." }, { topic = "meta_scream" }),
            r("wr_we_sc_p", "reply", { "Nothing we can do if they're surrounded. Watch the alleys." }, { topic = "meta_scream" }),
            r("wr_we_db_o", "open", { "Stray dog barking nearby - hope it doesn't draw the dead." }, { topic = "meta_dog_bark" }),
            r("wr_we_db_p", "reply", { "Keep an eye out - barking always stirs them up." }, { topic = "meta_dog_bark" }),
            r("wr_we_wh_o", "open", { "Wolves howling... the woods are taking everything back." }, { topic = "meta_wolf_howl" }),
            r("wr_we_wh_p", "reply", { "Gives me chills. Don't linger in the open." }, { topic = "meta_wolf_howl" }),
            r("wr_we_ch_o", "open", { "Chopper overhead! That noise drags every dead one this way." }, { topic = "helicopter_event" }),
            r("wr_we_ch_p", "reply", { "Keep low and get near cover." }, { topic = "helicopter_event" }),
            r("wr_we_mw_o", "open", { "Crashed ambulance - might still be medical supplies if it's clear." }, { topic = { "road_medical_wreck", "medical_wreck" } }),
            r("wr_we_mw_p", "reply", { "Check corners first - ambulances always draw a crowd." }, { topic = { "road_medical_wreck", "medical_wreck" } }),
            r("wr_we_pb_o", "open", { "Police blockade ahead. Looks like things fell apart fast here." }, { topic = { "road_police_blockade", "police_blockade" } }),
            r("wr_we_pb_p", "reply", { "If cops couldn't hold this stretch, don't get comfortable." }, { topic = { "road_police_blockade", "police_blockade" } }),
            r("wr_we_ba_o", "open", { "Looks like an ambush site. Keep your weapon ready." }, { topic = { "road_bandit_ambush", "bandit_activity" } }),
            r("wr_we_ba_p", "reply", { "Eyes up - not getting jumped if they're still around." }, { topic = { "road_bandit_ambush", "bandit_activity" } }),
            r("wr_we_cr_o", "open", { "Pileup ahead - wide berth so we don't get boxed in." }, { topic = "road_crash_horde" }),
            r("wr_we_cc_o", "open", { "Nasty wreck on the road. Check the trunk if it's safe." }, { topic = "road_car_crash" }),
            r("wr_we_sv_o", "open", { "Stranded supply van - lucky find if nobody's cleaned it out." }, { topic = "road_supply_van" }),
            r("wr_we_lv_o", "open", { "Live animals loose out here. Careful not to spook them." }, { topic = { "road_livestock", "zone_livestock_wildlife" } }),
            r("wr_we_oc_o", "open", { "Overrun camp. Didn't give them time to pack." }, { topic = "zone_overrun_camp" }),
            r("wr_we_mr_o", "open", { "Dead aren't the only ones we need to worry about." }, { topic = "zone_murder_or_occult" }),
            r("wr_we_sc2_o", "open", { "Somebody camped here not long ago. Keep an eye out for gear." }, { topic = "zone_survivor_camp" }),
            r("wr_we_sh_o", "open", { "Barricaded safehouse. Move slow - could be survivors or worse." }, { topic = "building_safehouse" }),
            r("wr_we_sg_o", "open", { "Looks like a last stand went down in this building." }, { topic = "building_siege" }),
            r("wr_we_br_o", "open", { "Gutted by fire. Doubt much survived." }, { topic = "building_burnt" }),
            r("wr_we_rep", "reply", { "I see it. Stay alert." }),
            { id = "wr_we_afr", when = { feeling = "afraid" }, lines = { "Did you hear that? Keep close and don't wander off." } },
            { id = "wr_we_sus", when = { feeling = "suspicious" }, lines = { "Something's moving nearby - eyes peeled, hands near weapons." } },
            { id = "wr_we_def", tier = "fallback", lines = { "Something's going on nearby - stay sharp." } },
        },
        ["semantic.ambient.player_sight"] = {
            { id = "wr_ps_ag", when = { topic = "armed", socialStyle = { "guarded", "withdrawn", "hostile" } }, lines = { "Easy - keep that weapon pointed somewhere else." } },
            { id = "wr_ps_ad", when = { topic = "armed" }, lines = { "Whoa, easy with that weapon. Not looking for trouble." } },
            { id = "wr_ps_rw", when = { topic = "reunion", socialStyle = { "friendly", "protective", "warm" }, requiresTokens = { "listener.name" } }, lines = { "Hey, {listener.name}! Good to see you're still in one piece." } },
            { id = "wr_ps_rd", when = { topic = "reunion" }, lines = { "Crossing paths again. Good to see you." } },
            { id = "wr_ps_uf", when = { topic = "unarmed", socialStyle = { "friendly", "protective", "warm" } }, lines = { "Hey there - roads been quiet your way?" } },
            { id = "wr_ps_ug", when = { topic = "unarmed", socialStyle = { "guarded", "withdrawn" } }, lines = { "Keep your distance and we'll get along fine." } },
            { id = "wr_ps_hap", when = { feeling = "happy" }, lines = { "Hey there! Good seeing a living face on this street." } },
            { id = "wr_ps_sus", when = { feeling = "suspicious" }, lines = { "Keep your hands where I can see them and we're fine." } },
            { id = "wr_ps_def", tier = "fallback", lines = { "Stay safe out there." } },
        },

        ["semantic.world.room.notice"] = rooms,

        ["semantic.world.darkness"] = {
            r("wr_dk_io", "dark_indoors_open", { "Pitch black in here - anyone got a flashlight?", "Power's dead. Move slow so we don't hit a sleeper." }),
            r("wr_dk_ir", "dark_indoors_reply", { "Stay close - listen for breathing before opening doors." }),
            r("wr_dk_ic", "dark_indoors_chime", { "A light or generator would make this place ten times safer." }),
            r("wr_dk_lo", "light_restored_open", { "Finally some light in here! Hate stumbling in the dark." }),
            r("wr_dk_lr", "light_restored_reply", { "Keep curtains shut so we don't advertise where we are." }),
            r("wr_dk_lc", "light_restored_chime", { "Way easier checking gear and patching up with light." }),
            { id = "wr_dk_afr", when = { feeling = "afraid" }, lines = { "Can't see a damn thing in these shadows... stay right by me." } },
            { id = "wr_dk_ann", when = { feeling = "annoyed" }, lines = { "Stumbling around in the dark again. Someone grab a flashlight." } },
            { id = "wr_dk_def", tier = "fallback", lines = { "Keep an eye on the shadows." } },
        },
        ["semantic.world.daycycle"] = {
            r("wr_dc_do", "dusk_warning_open", { "Sun's dropping fast - lock down a safehouse before full dark." }),
            r("wr_dc_dr", "dusk_warning_reply", { "Once it's pitch black, every shadow looks like a walker." }),
            r("wr_dc_dc", "dusk_warning_chime", { "Sooner we're inside with doors barred, better we'll sleep." }),
            r("wr_dc_ao", "dawn_survived_open", { "Sun's coming up - made it through another night." }),
            r("wr_dc_ar", "dawn_survived_reply", { "Good seeing daylight again. Check supplies before heading out." }),
            r("wr_dc_ac", "dawn_survived_chime", { "One more sunrise in the books." }),
            { id = "wr_dc_hap", when = { feeling = "happy" }, lines = { "Another day on our feet - let's make good use of the light." } },
            { id = "wr_dc_afr", when = { feeling = "afraid" }, lines = { "Light's shifting fast - don't want to get caught out after dark." } },
            { id = "wr_dc_def", tier = "fallback", lines = { "Keep an eye on the light." } },
        },
        ["semantic.world.quiet_moment"] = {
            r("wr_qm_o", "quiet_downtime_open", { "Surreal having a quiet minute like this.", "Ever think about what you'd be doing if none of this happened?" }),
            r("wr_qm_r", "quiet_downtime_reply", { "Probably complaining about traffic. Funny how perspective changes.", "Glad I'm not riding this out alone." }),
            r("wr_qm_c", "quiet_downtime_chime", { "Take the quiet when you can get it - tomorrow's always loud enough." }),
            { id = "wr_qm_sad", when = { feeling = "sad" }, lines = { "Quiet moments always make me think of the people who aren't here anymore." } },
            { id = "wr_qm_flt", when = { feeling = "flirty" }, lines = { "Quiet evening, no deadheads outside... could get used to company like yours." } },
            { id = "wr_qm_grt", when = { feeling = "grateful" }, lines = { "Really thankful for a peaceful breath with someone I trust." } },
            { id = "wr_qm_def", tier = "fallback", lines = { "Nice to catch a quiet breath for once." } },
        },

        ["semantic.world.exposure.relief"] = {
            r("wr_er_ro", "out_of_rain_open", { "Finally out of that downpour! Boots were turning into buckets." }),
            r("wr_er_rr", "out_of_rain_reply", { "Ten times better just being dry." }),
            r("wr_er_rc", "out_of_rain_chime", { "Dry floors beat muddy streets every time." }),
            r("wr_er_do", "dried_off_open", { "Feels good to finally be dry again." }),
            r("wr_er_dr", "dried_off_reply", { "Way easier to move when you're not soaked." }),
            r("wr_er_dc", "dried_off_chime", { "Keep it that way if the sky opens up again." }),
            r("wr_er_wo", "warmed_up_open", { "Feeling's finally coming back to my fingers." }),
            r("wr_er_wr", "warmed_up_reply", { "Nice to stop shivering for a minute." }),
            r("wr_er_wc", "warmed_up_chime", { "Good timing before hypothermia set in." }),
            r("wr_er_co", "cooled_down_open", { "That shade hits the spot. Finally cooling down." }),
            r("wr_er_cr", "cooled_down_reply", { "Head was pounding in that sun. Good breather." }),
            r("wr_er_cc", "cooled_down_chime", { "Smart move pacing ourselves before heatstroke." }),
            r("wr_er_wco", "weather_cleared_open", { "Skies are clearing - nice to see straight again." }),
            r("wr_er_wcr", "weather_cleared_reply", { "Makes scouting way less nerve-wracking." }),
            r("wr_er_wcc", "weather_cleared_chime", { "Clear skies mean walkers can spot us easier too." }),
            { id = "wr_er_grt", when = { feeling = "grateful" }, lines = { "What a relief - feels amazing getting out of that weather." } },
            { id = "wr_er_hap", when = { feeling = "happy" }, lines = { "Much better! Ready to keep going now." } },
            { id = "wr_er_def", tier = "fallback", lines = { "Glad that's behind us." } },
        },
        ["semantic.world.exposure.suggest"] = {
            r("wr_es_swo", "soaking_wet_rain_open", { "Drenched to the bone - let's find cover before we catch a cold." }),
            r("wr_es_swr", "soaking_wet_rain_reply", { "Boots sloshing every step. Any dry building will do." }),
            r("wr_es_swc", "soaking_wet_rain_chime", { "Even an awning beats standing in the downpour." }),
            r("wr_es_ero", "exposed_rain_open", { "Been out in this rain a while - duck under cover?" }),
            r("wr_es_err", "exposed_rain_reply", { "Rather wait out the worst of it indoors." }),
            r("wr_es_erc", "exposed_rain_chime", { "Lead the way whenever you spot a safe door." }),
            r("wr_es_fzo", "freezing_exposure_open", { "Freezing out here - get indoors before hypothermia hits." }),
            r("wr_es_fzr", "freezing_exposure_reply", { "Hard to hold a weapon steady with numb fingers." }),
            r("wr_es_fzc", "freezing_exposure_chime", { "Even ten minutes out of the cold helps." }),
            r("wr_es_oho", "overheating_exposure_open", { "Roasting out here - duck into some shade?" }),
            r("wr_es_ohr", "overheating_exposure_reply", { "Shade and water sound amazing right now." }),
            r("wr_es_ohc", "overheating_exposure_chime", { "Remember to hydrate while we're at it." }),
            r("wr_es_cco", "catching_cold_open", { "Coughing out here draws walkers. Let's get dry indoors." }),
            r("wr_es_ccr", "catching_cold_reply", { "Off the street before it turns into something worse." }),
            r("wr_es_ccc", "catching_cold_chime", { "I'll watch the door if we stop to recover." }),
            r("wr_es_hwo", "exposed_harsh_weather_open", { "Rough weather to be out in the open - find shelter?" }),
            r("wr_es_hwr", "exposed_harsh_weather_reply", { "No sense fighting the weather and the dead at once." }),
            r("wr_es_hwc", "exposed_harsh_weather_chime", { "Say the word and we'll follow you inside." }),
            { id = "wr_es_ann", when = { feeling = "annoyed" }, lines = { "Can we get under a roof already? Miserable out here." } },
            { id = "wr_es_afr", when = { feeling = "afraid" }, lines = { "This weather's going to drop us before the dead do - find shelter!" } },
            { id = "wr_es_def", tier = "fallback", lines = { "Shouldn't stay exposed longer than we have to." } },
        },

        ["semantic.world.weather.snow"] = {
            r("wr_sn_bo", "weather_blizzard_open", { "Blizzard rolling in - can't stay out in whiteout conditions!" }, { tier = "override" }),
            r("wr_sn_br", "weather_blizzard_reply", { "We'll freeze solid pushing through this! Get indoors!" }),
            r("wr_sn_bc", "weather_blizzard_chime", { "Stay within arm's reach - nobody wanders off." }),
            r("wr_sn_so", "weather_snow_open", { "Snow's coming down. Hope everyone's layered up." }),
            r("wr_sn_sr", "weather_snow_reply", { "Slick footing and cold fingers are a bad mix." }),
            r("wr_sn_sc", "weather_snow_chime", { "At least snow makes tracks easy to spot." }),
            { id = "wr_sn_afr", when = { feeling = "afraid" }, lines = { "Snow's piling up fast - don't want to freeze out in the open." } },
            { id = "wr_sn_ann", when = { feeling = "annoyed" }, lines = { "Great, freezing snow on top of everything else." } },
            { id = "wr_sn_def", tier = "fallback", lines = { "Snow's coming down - keep warm." } },
        },
        ["semantic.world.weather.fog"] = {
            r("wr_fg_o", "weather_fog_open", { "Fog's getting thick - anything could walk right out of it." }),
            r("wr_fg_r", "weather_fog_reply", { "Listen for footsteps instead of trusting your eyes." }),
            r("wr_fg_c", "weather_fog_chime", { "Waiting this out indoors wouldn't hurt." }),
            { id = "wr_fg_afr", when = { feeling = "afraid" }, lines = { "Can't see ten feet in this fog - stay right beside me!" } },
            { id = "wr_fg_ann", when = { feeling = "annoyed" }, lines = { "Pea-soup fog again. Blind as bats out here." } },
            { id = "wr_fg_def", tier = "fallback", lines = { "Thick fog - watch every shadow." } },
        },
        ["semantic.world.weather.wind"] = {
            r("wr_wd_o", "weather_wind_open", { "Wind's howling - hard to hear anything over it." }),
            r("wr_wd_r", "weather_wind_reply", { "Keep eyes moving since we can't rely on hearing." }),
            r("wr_wd_c", "weather_wind_chime", { "Every rattling door sounds like a walker in wind like this." }),
            { id = "wr_wd_afr", when = { feeling = "afraid" }, lines = { "Can't hear a single footstep over this wind - watch behind us!" } },
            { id = "wr_wd_ann", when = { feeling = "annoyed" }, lines = { "Damn wind's loud enough to drown out everything." } },
            { id = "wr_wd_def", tier = "fallback", lines = { "Strong wind - stay sharp." } },
        },
        ["semantic.world.weather.temperature"] = {
            r("wr_tp_co", "weather_cold_open", { "Temp's dropping fast - can see my breath." }),
            r("wr_tp_cr", "weather_cold_reply", { "Hands are going numb - shelter sounds good." }),
            r("wr_tp_cc", "weather_cold_chime", { "Stay dry - wet clothes in the cold drop you fast." }),
            r("wr_tp_ho", "weather_heat_open", { "Baking out here. Make sure you're drinking water." }),
            r("wr_tp_hr", "weather_heat_reply", { "Hauling gear in this sun is draining." }),
            r("wr_tp_hc", "weather_heat_chime", { "Pace ourselves and check our bottles." }),
            { id = "wr_tp_ann", when = { feeling = "annoyed" }, lines = { "Kentucky weather's trying to kill us faster than the dead." } },
            { id = "wr_tp_afr", when = { feeling = "afraid" }, lines = { "Temperature's turning brutal - need shelter before it drops us." } },
            { id = "wr_tp_def", tier = "fallback", lines = { "Rough temperature out here." } },
        },
        ["semantic.world.weather.rain"] = {
            r("wr_rn_o", "weather_rain_open", { "Rain's picking up. Let's not linger in the open." }),
            r("wr_rn_r", "weather_rain_reply", { "Visibility drops fast in rain - watch your footing." }),
            r("wr_rn_c", "weather_rain_chime", { "Masks our footsteps - just stay close." }),
            r("wr_rn_so", "weather_storm_open", { "Full-blown storm! Get off the street!" }, { tier = "override" }),
            r("wr_rn_sr", "weather_storm_reply", { "Can't hear a thing over this downpour - duck inside!" }),
            r("wr_rn_sc", "weather_storm_chime", { "Watch the corners - wouldn't hear walkers ten feet out!" }),
            { id = "wr_rn_ann", when = { feeling = "annoyed" }, lines = { "Pouring again. Boots are going to be soaked through." } },
            { id = "wr_rn_afr", when = { feeling = "afraid" }, lines = { "Can't hear them coming in this rain - get under a roof!" } },
            { id = "wr_rn_def", tier = "fallback", lines = { "Wet weather - stay alert." } },
        },
        ["semantic.world.weather.thunder"] = {
            r("wr_th_so", "thunder_strike_open", { "Whoa - bolt landed way too close!", "Thunder nearly stopped my heart!" }, { tier = "override" }),
            r("wr_th_sr", "thunder_strike_reply", { "Flash lit up the whole street. Get under a roof!" }),
            r("wr_th_sc", "thunder_strike_chime", { "Boom like that stirs every walker in earshot." }),
            r("wr_th_ro", "thunder_rumble_open", { "Thunder rolling in - plan for shelter soon." }),
            r("wr_th_rr", "thunder_rumble_reply", { "Better find a dry spot before it breaks over us." }),
            r("wr_th_rc", "thunder_rumble_chime", { "At least the rumble gives us a heads-up." }),
            { id = "wr_th_afr", when = { feeling = "afraid" }, lines = { "God, that thunder made me jump! Get inside!" } },
            { id = "wr_th_ann", when = { feeling = "annoyed" }, lines = { "Thunder cracking right overhead - just what we needed." } },
            { id = "wr_th_def", tier = "fallback", lines = { "Thunder's rolling - stay alert." } },
        },
        ["semantic.flow.weather.raining"] = { { id = "wr_fwr", tier = "fallback", lines = { "It's raining right now. I'd wait for a break." } } },
        ["semantic.flow.weather.clear"] = { { id = "wr_fwc", tier = "fallback", lines = { "Weather looks clear right now." } } },
        ["semantic.flow.weather.unknown"] = { { id = "wr_fwu", tier = "fallback", lines = { "Can't confirm the weather from here." } } },

        ["semantic.world.vehicle.banter"] = {
            r("wr_vb_eo", "vehicle_enter_open", { "Shotgun! Everybody buckled in?", "Engines beat walking any day - watch the roadblocks." }),
            r("wr_vb_er", "vehicle_enter_reply", { "Doors locked, weapons in reach. Let's roll before the noise draws a crowd." }),
            r("wr_vb_ec", "vehicle_enter_chime", { "I'll watch mirrors - don't clip any wrecks." }),
            r("wr_vb_fo", "vehicle_low_fuel_open", { "Fuel needle's sitting on empty! Need gas soon." }),
            r("wr_vb_fr", "vehicle_low_fuel_reply", { "Last thing we need is stalling in a highway horde. Spot a wreck to siphon." }),
            r("wr_vb_fc", "vehicle_low_fuel_chime", { "If it sputters, be ready to bail fast." }),
            r("wr_vb_xo", "vehicle_exit_open", { "Engine's off - remember where we parked for a fast exit." }),
            r("wr_vb_xr", "vehicle_exit_reply", { "Covering the flank - keep the car within sprinting distance." }),
            r("wr_vb_xc", "vehicle_exit_chime", { "Check the trunk if we need extra loot room." }),
            r("wr_vb_ro", "vehicle_roadtrip_open", { "Open road almost feels normal for a second." }),
            r("wr_vb_rr", "vehicle_roadtrip_reply", { "Until you pass a burned-out pileup. Still beats hiking ten miles." }),
            r("wr_vb_rc", "vehicle_roadtrip_chime", { "Beats blisters and rain any day." }),
            { id = "wr_vb_hap", when = { feeling = "happy" }, lines = { "Four wheels and an open stretch - beats walking any day!" } },
            { id = "wr_vb_afr", when = { feeling = "afraid" }, lines = { "Watch the wrecks ahead - don't get this car pinned!" } },
            { id = "wr_vb_def", tier = "fallback", lines = { "Stay sharp on the road." } },
        },
    },
})
