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

do -- [folded from PNC_SemanticCatalog_Concepts_Context]
-- Health, personal-history, and conversational context concepts.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog concept module requires Catalog.Internal")
end

local registerConcept = Internal.RegisterConcept
if type(registerConcept) ~= "function"
then
    error("semantic catalog concept module requires registration adapters")
end

function Internal.RegisterContextConcepts()
    registerConcept("BITTEN", { "bitten", "got bitten", "was bitten" })
    registerConcept("BITE", { "bite", "bites", "biting" })
    registerConcept("RESIDENCE", {
        "house", "residence", "settlement", "where i live",
    })
    registerConcept("HEALTH_STATUS", {
        "health", "hurt", "injured", "wounded", "wounds",
    })
    registerConcept("KNOW", { "know", "knows", "aware" })
    registerConcept("FORMER_JOB", {
        "job", "work", "occupation", "profession", "career",
    }, 4)
    registerConcept("HOMETOWN", {
        "hometown", "home town", "where i grew up", "where i'm from",
    }, 4)
    registerConcept("EDUCATION", {
        "education", "school", "college", "studies", "studied",
    }, 4)
    registerConcept("HOBBY", {
        "hobby", "hobbies", "pastime", "pastimes", "free time",
    }, 4)
    registerConcept("FAMILY", {
        "family", "relatives", "parents", "siblings",
    }, 4)
    registerConcept("PERSONAL_VALUE", {
        "values", "value", "beliefs", "belief", "principles",
    }, 4)
    registerConcept("SURVIVAL_ORIGIN", {
        "survival", "surviving", "how i survived",
    }, 4)
    registerConcept("PERSONAL_FEAR", {
        "afraid", "fear", "fears", "scared", "frightened",
    }, 4)
    registerConcept("PERSONAL_TRAGEDY", {
        "tragedy", "loss", "what happened", "what i went through",
        "what did you go through",
    }, 4)
    registerConcept("BIRTHDAY", {
        "birthday", "birth date", "date of birth",
    }, 4)
end
end

do -- [folded from PNC_SemanticCatalog_Concepts_Dialogue]
-- Response, social acknowledgement, time, and weather concepts.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog concept module requires Catalog.Internal")
end

local registerConcept = Internal.RegisterConcept
if type(registerConcept) ~= "function"
then
    error("semantic catalog concept module requires registration adapters")
end

function Internal.RegisterDialogueConcepts()
    registerConcept("HELP", { "help" })
    registerConcept("TAKE", { "take" })
    registerConcept("THANK", { "thanks", "thank you" })
    registerConcept("APOLOGIZE", {
        "sorry", "i'm sorry", "i am sorry", "apologies",
    })
    registerConcept("ACCEPT", {
        "yes", "yeah", "yep", "yup", "sure", "okay", "ok",
        "yes please", "yeah please", "of course", "sure thing",
        "go ahead", "please do", "you can have it",
    })
    registerConcept("REFUSE", {
        "no", "nope", "nah", "no thanks", "not now", "keep it",
        "leave it",
    })
    registerConcept("AGREE", {
        "i agree", "sounds good", "that sounds good", "that works",
        "works for me", "all right", "fine by me",
    })
    -- Acknowledgment confirms that the player heard the NPC. Keep it separate
    -- from ACCEPT and AGREE so it cannot authorize a pending gift.
    registerConcept("ACKNOWLEDGE", {
        "i understand", "i understand what you mean", "i hear you",
        "i see what you mean", "understood",
    }, 3)
    -- Keep requests for conversational continuation distinct from ACCEPT and
    -- generic open-ended captures.  The exact continuation patterns require
    -- a complete utterance, so this vocabulary cannot authorize a gameplay
    -- action or steal an item phrase such as "give me more food".
    registerConcept("MORE", {
        "more", "anything else", "what else", "go on", "continue",
        "keep going",
    }, 3)
    registerConcept("DISAGREE", {
        "i disagree", "i don't agree", "i do not agree", "not really",
        "not this time", "that doesn't work", "that does not work",
        "i'd rather not",
    })
    registerConcept("SKEPTICISM", {
        "yeah right", "as if", "sure you did", "right sure",
        "i don't believe that", "i do not believe that",
    }, 3)
    registerConcept("GREET", {
        "hello", "hello there", "hi", "hi there", "hey", "hey there",
        "good morning", "good afternoon", "good evening",
        "it's nice to see you", "its nice to see you", "it is nice to see you",
        "it's good to see you", "its good to see you", "it is good to see you",
        "it's nice to meet you", "its nice to meet you", "it is nice to meet you",
        "good meeting you", "happy to meet you",
    })
    -- Closed-set compositional vocabulary for social pleasantries so natural
    -- variations ("so glad to see you", "really nice meeting you too") match
    -- deterministically without enumerating every flat combination.
    registerConcept("INTENSIFIER", {
        "so", "really", "very", "truly", "pretty", "super",
    }, 1)
    registerConcept("PLEASANTRY_ADJ", {
        "good", "glad", "happy", "pleased",
    }, 1)
    registerConcept("PLEASANTRY_VERB_YOU", { "see you", "meet you" }, -1)
    registerConcept("PLEASANTRY_GERUND_YOU", { "seeing you", "meeting you" }, -1)
    registerConcept("RECIPROCAL_TAIL", { "again", "too" }, 1)
    registerConcept("THANK_AMOUNT", { "lot", "ton", "bunch" }, 1)
    registerConcept("FAREWELL", {
        "bye", "goodbye", "good bye", "see you", "see ya",
        "see you later", "see you around", "see you soon",
        "gotta go", "got to go", "have to go", "i have to go", "i gotta go",
        "talk later", "talk to you later", "catch you later",
        "farewell", "heading out", "i'm heading out", "im heading out",
        "take care", "we're done", "we are done",
    })
    registerConcept("TIME", {
        "time", "what time is it", "what day is it", "today", "date",
        "morning", "afternoon", "evening", "night",
    })
    -- Keep calendar-date questions distinct from clock questions. The
    -- higher-priority concept wins when both concepts share an alias such as
    -- "what day is it", allowing the response layer to use the same world
    -- snapshot without adding a sentence-specific parser branch.
    registerConcept("DAY", {
        "what day is it", "what day", "what is the date",
        "what's the date", "what date is it", "today's date",
    }, 5)
    registerConcept("WEATHER", {
        "weather", "what is the weather", "what's the weather",
        "is it raining", "raining",
        "rain", "fog", "foggy", "mist", "temperature",
    })
    registerConcept("IDENTITY", {
        "name", "who are you", "what is your name", "what's your name",
    })
    registerConcept("NICKNAME", {
        "nickname", "nick name", "what is your nickname",
        "what's your nickname", "what do people call you",
        "what should i call you", "what are you called",
    }, 5)
    registerConcept("SURNAME", {
        "surname", "last name", "family name", "what is your surname",
        "what's your surname", "what is your last name",
        "what's your last name", "what is your family name",
        "what's your family name",
    }, 5)
    registerConcept("FACTION_IDENTITY", {
        "faction", "which faction are you with", "what faction are you in",
        "what faction are you with", "what faction do you belong to",
        "which faction do you belong to", "what faction is this",
        "which faction is this", "what faction is that",
        "what's your faction", "what is your faction", "your faction",
        "what group are you with", "which group are you with",
        "what group is this", "which group is this",
        "what settlement is this", "who runs this place",
        "who are you with", "who do you belong to",
        "are you with any faction",
    }, 5)
end
end

do -- [folded from PNC_SemanticCatalog_Concepts]
-- Project Hoomans semantic concept registration hub.
--
-- Keep this public path stable; the spokes only own registration families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog module requires Catalog.Internal")
end

local registerConcept = Internal.RegisterConcept
local registerSpeechAct = Internal.RegisterSpeechAct
if type(registerConcept) ~= "function"
    or type(registerSpeechAct) ~= "function"
then
    error("semantic catalog concepts require registration adapters")
end

local CampSite = PNC.ConvoEngine.CampSite
if type(CampSite) ~= "table" or type(CampSite.RoomTypesList) ~= "function" then
    error("semantic catalog concepts require camp-site room definitions")
end

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_Concepts_Items"

function Internal.RegisterVocabulary()
    Internal.RegisterSpeechActs()
    Internal.RegisterActionConcepts()
    Internal.RegisterContextConcepts()
    Internal.RegisterItemConcepts()
    Internal.RegisterDialogueConcepts()
end
end


return Internal
