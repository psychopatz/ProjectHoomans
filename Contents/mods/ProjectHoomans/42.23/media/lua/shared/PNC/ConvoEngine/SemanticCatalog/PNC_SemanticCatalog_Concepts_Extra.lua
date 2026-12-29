-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_Concepts.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_Concepts_SpeechActs]
-- Speech-act vocabulary shared by every semantic pattern family.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog concept module requires Catalog.Internal")
end

local registerSpeechAct = Internal.RegisterSpeechAct
local registerConcept = Internal.RegisterConcept
if type(registerConcept) ~= "function"
    or type(registerSpeechAct) ~= "function"
then
    error("semantic catalog concept module requires registration adapters")
end

function Internal.RegisterSpeechActs()
    registerSpeechAct("REQUEST")
    registerSpeechAct("OFFER")
    registerSpeechAct("ACCEPT")
    registerSpeechAct("REFUSE")
    registerSpeechAct("QUESTION")
    registerSpeechAct("ANSWER")
    registerSpeechAct("INFORM")
    registerSpeechAct("WARN")
    registerSpeechAct("GREET")
    registerSpeechAct("FAREWELL")
    registerSpeechAct("AGREE")
    registerSpeechAct("DISAGREE")
    registerSpeechAct("ACKNOWLEDGE")
    registerSpeechAct("APOLOGIZE")
    registerSpeechAct("THANK")
    registerSpeechAct("COMPLAIN")
    registerSpeechAct("THREATEN")
    registerSpeechAct("PROMISE")
    registerSpeechAct("ASK_FOR_CLARIFICATION")
    registerSpeechAct("CLARIFY")
    registerSpeechAct("GOSSIP")
end
end

do -- [folded from PNC_SemanticCatalog_Concepts_Actions]
-- Movement, camping, inventory-intent, and world-action concepts.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog concept module requires Catalog.Internal")
end

local registerConcept = Internal.RegisterConcept
local CampSite = PNC.ConvoEngine.CampSite
if type(registerConcept) ~= "function"
then
    error("semantic catalog concept module requires registration adapters")
end
if type(CampSite) ~= "table" or type(CampSite.RoomTypesList) ~= "function" then
    error("semantic catalog concepts require camp-site room definitions")
end

function Internal.RegisterActionConcepts()
    registerConcept(
        "FOLLOW",
        {
            "follow", "follow me", "come with me", "come along",
            "lets go", "let's go", "lets go guys", "let's go guys",
            "lets move", "let's move", "move out", "come on", "come on guys",
            "with me", "on me", "roll out",
        }
    )
    registerConcept("STOP", { "stop", "halt" })
    registerConcept("WAIT", {
        "wait", "stay", "wait here", "stay here", "stay right here",
    })
    registerConcept("CAMP", { "camp", "camping", "rest here" })
    registerConcept("CAMP_PREP", { "at", "in", "inside", "by", "near" })
    registerConcept("CAMPFIRE", {
        "campfire", "fire pit", "firepit", "fire",
    })
    for _, roomDefinition in ipairs(CampSite.RoomTypesList()) do
        registerConcept("ROOM_" .. tostring(roomDefinition.id),
            roomDefinition.aliases, 2)
    end
    registerConcept("GO", { "go", "head", "travel" })
    registerConcept("HOME", { "home" })
    registerConcept("DEPOSIT_VERB", {
        "deposit", "store", "drop", "drop off", "stash", "unload", "empty",
        "put", "put away", "haul", "run",
    })
    registerConcept("LOOT_NOUN", {
        "loot", "your loot", "the loot", "all your loot", "all loot", "all the loot",
        "scavenged loot", "your scavenged loot", "scavenged items", "your scavenged items",
        "what you looted", "what you scavenged", "what you found",
        "your haul", "the haul", "your stuff", "all your stuff",
        "gear", "your gear", "your items", "all your items",
        "supplies", "your supplies", "bags", "your bags",
        "everything",
    })
    -- Keep non-overlapping with CAMP_PREP ("at", "in", "inside", "by", "near")
    registerConcept("STORAGE_PREP", {
        "to", "into", "back to", "back at", "back in", "back into",
    })
    -- Keep non-overlapping with HOME ("home") and ROOM_STORAGE ("storage")
    registerConcept("BASE_STORAGE", {
        "base", "the base", "base storage", "the base storage",
        "the storage", "colony storage", "stockpile", "the stockpile",
    })
    registerConcept("RETURN_AFTER", {
        "and come back", "and come right back", "and return",
        "and rejoin", "and rejoin me", "and catch up", "and catch back up",
        "then come back", "then come right back", "then return",
    })
    registerConcept("FETCH", { "bring", "get", "fetch", "grab" })
    registerConcept("GIVE", { "give", "hand", "pass" })
    registerConcept("HAVE", { "have", "got", "carry", "carrying" })
    registerConcept("ANY_ITEM", {
        "anything", "something", "item", "items", "thing", "things",
        "stuff",
    }, 5)
    registerConcept("WANT", { "want", "wants", "need", "needs" })
    registerConcept("GIFT", { "gift", "present" }, 3)
    registerConcept("HEAR", { "hear", "heard" })
    registerConcept("NEWS", {
        "news", "gossip", "gossips", "rumor", "rumors",
        "rumour", "rumours",
    })
    -- This is a safe, non-mutating conversation root.  The exact dataset
    -- patterns remain authoritative; the concept alias only lets Core's
    -- bounded fuzzy pass recover compact/typo-level variants such as
    -- "whaat up" without making any action command fuzzy.
    registerConcept("WHATS_UP", {
        "what's up", "whats up", "whatsup", "what up",
    }, 6)
end
end


return Internal
