-- Consolidated SemanticCatalog module: PNC_SemanticCatalog_QuestionPatterns_Backstory.lua (S2)
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Internal = PNC.ConvoEngine.Catalog and PNC.ConvoEngine.Catalog.Internal

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_Backstory_Core]
-- Shared backstory question registration adapter.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog question module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog question module requires RegisterPattern")
end

function Internal.RegisterBackstoryQuestion(id, match, kind, confidence, priority)
    registerPattern(id, match, {
        intent = "QUESTION",
        speechAct = "QUESTION",
        subject = "NPC_BACKSTORY",
        slots = { backstoryKind = kind },
        socialContext = { directed = true, personalQuestion = true },
    }, confidence, priority)
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_Backstory_CareerAndOrigin]
-- Career and origin backstory question registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog question spoke requires Catalog.Internal")
end

local register = Internal.RegisterBackstoryQuestion
if type(register) ~= "function" then
    error("semantic catalog question spoke requires RegisterBackstoryQuestion")
end

function Internal.RegisterCareerAndOriginQuestions()
    register("pnc.question.backstory.former_job", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "did" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "do" },
        { kind = "literal", value = "before" },
    }, "former_job", .96, 94)
    register("pnc.question.backstory.work", {
        { kind = "literal", value = "what" },
        { kind = "concept", id = "FORMER_JOB" },
        { kind = "literal", value = "did" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "do" },
    }, "former_job", .95, 93)
    register("pnc.question.backstory.what_was_your_job", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "was" },
        { kind = "literal", value = "your" },
        { kind = "literal", value = "job" },
    }, "former_job", .97, 110)
    register("pnc.question.backstory.hometown", {
        { kind = "literal", value = "where" },
        { kind = "literal", value = "are" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "from" },
    }, "hometown", .96, 94)
    register("pnc.question.backstory.where_grow_up", {
        { kind = "literal", value = "where" },
        { kind = "literal", value = "did" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "grow" },
        { kind = "literal", value = "up" },
    }, "hometown", .96, 110)
    register("pnc.question.backstory.education", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "did" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "study" },
    }, "education", .93, 92)
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_Backstory_PersonalLife]
-- Personal life backstory question registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog question spoke requires Catalog.Internal")
end

local register = Internal.RegisterBackstoryQuestion
if type(register) ~= "function" then
    error("semantic catalog question spoke requires RegisterBackstoryQuestion")
end

function Internal.RegisterPersonalLifeQuestions()
    register("pnc.question.backstory.hobby", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "is" },
        { kind = "literal", value = "your" },
        { kind = "concept", id = "HOBBY" },
    }, "hobby", .94, 92)
    register("pnc.question.backstory.fun", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "do" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "do" },
        { kind = "literal", value = "for" },
        { kind = "literal", value = "fun" },
    }, "hobby", .96, 110)
    register("pnc.question.backstory.family", {
        { kind = "literal", value = "tell" },
        { kind = "literal", value = "me" },
        { kind = "literal", value = "about" },
        { kind = "concept", id = "FAMILY" },
    }, "family_background", .94, 92)
    register("pnc.question.backstory.family_literal", {
        { kind = "literal", value = "tell" },
        { kind = "literal", value = "me" },
        { kind = "literal", value = "about" },
        { kind = "literal", value = "your" },
        { kind = "literal", value = "family" },
    }, "family_background", .97, 110)
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_Backstory_SurvivalAndIdentity]
-- Survival and identity backstory question registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog question spoke requires Catalog.Internal")
end

local register = Internal.RegisterBackstoryQuestion
if type(register) ~= "function" then
    error("semantic catalog question spoke requires RegisterBackstoryQuestion")
end

function Internal.RegisterSurvivalAndIdentityQuestions()
    register("pnc.question.backstory.survival", {
        { kind = "literal", value = "how" },
        { kind = "literal", value = "did" },
        { kind = "literal", value = "you" },
        { kind = "concept", id = "SURVIVAL_ORIGIN" },
    }, "survival_origin", .92, 90)
    register("pnc.question.backstory.how_survive", {
        { kind = "literal", value = "how" },
        { kind = "literal", value = "did" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "survive" },
    }, "survival_origin", .96, 110)
    register("pnc.question.backstory.birthday", {
        { kind = "literal", value = "when" },
        { kind = "literal", value = "your" },
        { kind = "concept", id = "BIRTHDAY" },
    }, "date_of_birth", .94, 92)
    register("pnc.question.backstory.when_birthday", {
        { kind = "literal", value = "when" },
        { kind = "literal", value = "is" },
        { kind = "literal", value = "your" },
        { kind = "literal", value = "birthday" },
    }, "date_of_birth", .97, 110)
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_Backstory_ValuesAndEvents]
-- Values and difficult events backstory question registrations.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog question spoke requires Catalog.Internal")
end

local register = Internal.RegisterBackstoryQuestion
if type(register) ~= "function" then
    error("semantic catalog question spoke requires RegisterBackstoryQuestion")
end

function Internal.RegisterValuesAndEventsQuestions()
    register("pnc.question.backstory.values", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "do" },
        { kind = "literal", value = "you" },
        { kind = "concept", id = "PERSONAL_VALUE" },
    }, "value", .94, 92)
    register("pnc.question.backstory.what_value", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "do" },
        { kind = "literal", value = "you" },
        { kind = "literal", value = "value" },
    }, "value", .96, 110)
    register("pnc.question.backstory.fear", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "are" },
        { kind = "literal", value = "you" },
        { kind = "concept", id = "PERSONAL_FEAR" },
        { kind = "literal", value = "of" },
    }, "fear", .94, 92)
    register("pnc.question.backstory.tragedy", {
        { kind = "literal", value = "what" },
        { kind = "concept", id = "PERSONAL_TRAGEDY" },
        { kind = "literal", value = "to" },
        { kind = "literal", value = "you" },
    }, "tragedy", .92, 90)
    register("pnc.question.backstory.what_happened", {
        { kind = "literal", value = "what" },
        { kind = "literal", value = "happened" },
        { kind = "literal", value = "to" },
        { kind = "literal", value = "you" },
    }, "tragedy", .96, 110)
    register("pnc.question.backstory.tragedy_concept", {
        { kind = "concept", id = "PERSONAL_TRAGEDY" },
        { kind = "literal", value = "to" },
        { kind = "literal", value = "you" },
    }, "tragedy", .96, 110)
end
end

do -- [folded from PNC_SemanticCatalog_QuestionPatterns_Backstory]
-- NPC personal-history question registration hub.
--
-- Keep this public path stable; spokes own the ordered backstory families.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog
local Internal = Catalog and Catalog.Internal
if type(Internal) ~= "table" then
    error("semantic catalog question module requires Catalog.Internal")
end

local registerPattern = Internal.RegisterPattern
if type(registerPattern) ~= "function" then
    error("semantic catalog question module requires RegisterPattern")
end


function Internal.RegisterBackstoryQuestions()
    Internal.RegisterCareerAndOriginQuestions()
    Internal.RegisterPersonalLifeQuestions()
    Internal.RegisterValuesAndEventsQuestions()
    Internal.RegisterSurvivalAndIdentityQuestions()
end
end


return Internal
