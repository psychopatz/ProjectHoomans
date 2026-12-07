-- Project Hoomans thin adopter facade binding Hoomans' ResponseCatalog, Lexicon,
-- FlowRegistry, and Offer stores to PsychopatzCore's shared runtime ConvoDSL engine.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local CoreDSL = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL"
require "PNC/ConvoEngine/ConvoDSL/ConvoDSL_Schema"
local Lexicon = PNC.ConvoEngine.Lexicon or require "PNC/ConvoEngine/Lexicon"

local function resolveFlowRegistry()
    if PsychopatzCore and PsychopatzCore.ConvoEngine
        and type(PsychopatzCore.ConvoEngine.FlowRegistry) == "table"
    then
        return PsychopatzCore.ConvoEngine.FlowRegistry
    end
    if type(require) == "function" then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/FlowRegistry")
        if ok and type(loaded) == "table" then
            return loaded
        end
    end
    return nil
end

local function resolveResponseCatalog(allowRequire)
    if type(PNC.ConvoEngine.ResponseCatalog) == "table" then
        return PNC.ConvoEngine.ResponseCatalog
    end
    if allowRequire == true and type(require) == "function" then
        local ok, loaded = pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog")
        if ok and type(loaded) == "table" then
            PNC.ConvoEngine.ResponseCatalog = loaded
            return loaded
        end
        if type(PNC.ConvoEngine.ResponseCatalog) == "table" then
            return PNC.ConvoEngine.ResponseCatalog
        end
    end
    return nil
end

local function bindHoomansTargets(allowRequireCatalog)
    local catalog = resolveResponseCatalog(allowRequireCatalog ~= false)
    local targets = CoreDSL.Loader and CoreDSL.Loader._targets or nil
    if type(targets) == "table"
        and targets.Catalog == catalog
        and targets.Catalog ~= nil
        and targets.FlowRegistry ~= nil
        and targets.Lexicon == Lexicon
        and targets.OfferBlueprints == PNC.ConvoEngine.OfferBlueprints
        and targets.GeneratedOffers == PNC.ConvoEngine.GeneratedOffers
        and targets.GeneratedOfferUses == PNC.ConvoEngine.GeneratedOfferUses
        and CoreDSL.Loader.PRIMARY_MOD_ID == "ProjectHoomans"
    then
        return
    end
    local prevCatalog = type(targets) == "table" and targets.Catalog or nil
    if catalog ~= nil and prevCatalog ~= catalog then
        CoreDSL.Loader._loaded = false
    end
    PNC.ConvoEngine.OfferBlueprints = PNC.ConvoEngine.OfferBlueprints or {}
    PNC.ConvoEngine.GeneratedOffers = PNC.ConvoEngine.GeneratedOffers or {}
    PNC.ConvoEngine.GeneratedOfferUses = PNC.ConvoEngine.GeneratedOfferUses or {}
    CoreDSL.Loader.PRIMARY_MOD_ID = "ProjectHoomans"
    CoreDSL.Loader.BASE_MOD_ID = "ProjectHoomans"
    CoreDSL.BindTargets({
        Catalog = catalog,
        FlowRegistry = resolveFlowRegistry(),
        Lexicon = Lexicon,
        OfferBlueprints = PNC.ConvoEngine.OfferBlueprints,
        GeneratedOffers = PNC.ConvoEngine.GeneratedOffers,
        GeneratedOfferUses = PNC.ConvoEngine.GeneratedOfferUses,
    })
end

-- Do not require ResponseCatalog at module-load time: ResponseCatalog loads
-- ConvoDSL, so requiring it before this chunk returns causes a Kahlua2
-- recursive require() cycle. Runtime entry points bind lazily after load.
bindHoomansTargets(false)
if CoreDSL.StoryCompiler and type(CoreDSL.StoryCompiler.RegisterCapabilities) == "function" then
    CoreDSL.StoryCompiler.RegisterCapabilities({
        ["deposit_storage"] = { kind = "action", action = "DEPOSIT_STORAGE" },
        ["deposit_storage_return"] = { kind = "action", action = "DEPOSIT_STORAGE_RETURN" },
    })
end

local ConvoDSL = PNC.ConvoEngine.ConvoDSL or {}
PNC.ConvoEngine.ConvoDSL = ConvoDSL

ConvoDSL.VERSION = CoreDSL.VERSION
ConvoDSL.Schema = CoreDSL.Schema
ConvoDSL.Parser = CoreDSL.Parser
ConvoDSL.StoryCompiler = CoreDSL.StoryCompiler
ConvoDSL.StoryMetadata = CoreDSL.StoryMetadata
ConvoDSL.Loader = CoreDSL.Loader
ConvoDSL.BASE_ROOT = CoreDSL.BASE_ROOT
ConvoDSL.PACK_SUBDIR = CoreDSL.PACK_SUBDIR

function ConvoDSL.NewStream(sourcePath, defaultLang)
    return CoreDSL.NewStream(sourcePath, defaultLang)
end

function ConvoDSL.ParseText(text, sourcePath, defaultLang)
    return CoreDSL.ParseText(text, sourcePath, defaultLang)
end

function ConvoDSL.ApplyScripts(scripts, langOverride)
    bindHoomansTargets()
    return CoreDSL.ApplyScripts(scripts, langOverride)
end

function ConvoDSL.RegisterModSource(modID, packSubdir)
    return CoreDSL.RegisterModSource(modID, packSubdir)
end

function ConvoDSL.ActiveLanguage()
    return CoreDSL.ActiveLanguage()
end

function ConvoDSL.LoadLanguage(language, opts)
    bindHoomansTargets()
    return CoreDSL.LoadLanguage(language, opts)
end

function ConvoDSL.EnsureActiveLanguage()
    bindHoomansTargets()
    return CoreDSL.EnsureActiveLanguage()
end

function ConvoDSL.EnsurePoolLoaded(poolID)
    bindHoomansTargets()
    return CoreDSL.EnsurePoolLoaded(poolID)
end

function ConvoDSL.StepStream(maxFiles, budgetMs)
    bindHoomansTargets()
    return CoreDSL.StepStream(maxFiles, budgetMs)
end

function ConvoDSL.FlushStream()
    bindHoomansTargets()
    return CoreDSL.FlushStream()
end

function ConvoDSL.PendingCount()
    return CoreDSL.PendingCount()
end

function ConvoDSL.Reload(language, opts)
    bindHoomansTargets()
    return CoreDSL.Reload(language, opts)
end

function ConvoDSL.GetDiagnostics()
    return CoreDSL.GetDiagnostics()
end

function ConvoDSL.GetStory(storyID)
    return CoreDSL.GetStory(storyID)
end

function ConvoDSL.ResolveReaction(storyID, nodeID, context, opts)
    return CoreDSL.ResolveReaction(storyID, nodeID, context, opts)
end

function ConvoDSL.ApplyReactionEffects(actorID, targetKey, reaction, opts)
    return CoreDSL.ApplyReactionEffects(actorID, targetKey, reaction, opts)
end

function ConvoDSL.ProjectPersonalityContext(personality, outCtx)
    return CoreDSL.ProjectPersonalityContext(personality, outCtx)
end

return ConvoDSL
