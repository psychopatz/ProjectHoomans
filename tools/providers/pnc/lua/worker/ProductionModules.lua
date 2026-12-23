-- Ordered loader for the production semantic path exercised by the harness.

local ProductionModules = {}

function ProductionModules.load(context)
    local Runtime = context.Runtime
    local repository = context.repository
    local coreRepo = context.coreRepository or os.getenv("SEMANTIC_HARNESS_CORE_REPOSITORY")
        or (repository .. "/../psychopatzCore")
    local corePat = coreRepo .. "/?.lua"
    if not string.find(package.path, corePat, 1, true) then
        package.path = corePat .. ";" .. coreRepo .. "/?/init.lua;" .. package.path
    end
    local Test = dofile(coreRepo .. "/tools/test_kernel/lua/kernel.lua").forMod("ProjectHoomans")
    Test.addPackagePaths()

    -- Strictly worker-only candidate overlay, never loaded in game:
    -- one authored response provider module, dispatched by the normal Lua
    -- require path. All other production modules come from the real checkout.
    local overlayRoot = os.getenv("SEMANTIC_HARNESS_CANDIDATE_OVERLAY_ROOT")
    if overlayRoot and overlayRoot ~= "" then
        local moduleName = os.getenv(
            "SEMANTIC_HARNESS_CANDIDATE_OVERLAY_MODULE"
        ) or ""
        if moduleName ~= "" and not string.match(moduleName,
            "^PNC/ConvoEngine/ResponseCatalog/[%w_]+$")
        then
            error("invalid candidate overlay provider module")
        end
        if moduleName ~= "" then
            local candidateFile = overlayRoot .. "/" .. moduleName .. ".lua"
            local handle = io.open(candidateFile, "rb")
            if not handle then
                error("candidate overlay missing authored response provider")
            end
            handle:close()
            local searchers = package.searchers or package.loaders
            if type(searchers) ~= "table" then
                error("worker Lua runtime does not support overlay searchers")
            end
            table.insert(searchers, 1, function(requestedModule)
                if requestedModule ~= moduleName then return nil end
                local loader, reason = loadfile(candidateFile)
                if not loader then error("invalid isolated candidate Lua: "
                    .. tostring(reason)) end
                return loader
            end)
        end
    end

    local originalRequire = require
    local originalInputClass = PsychopatzConversationMsgInput
    local headlessModules = {
        ["ISUI/ISButton"] = "native_ui",
        ["ISUI/ISPanel"] = "native_ui",
        ["PsychopatzCore/UI/PsychopatzUI"] = "native_ui",
        ["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"] = "native_ui",
        ["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"] = "native_ui",
    }
    local headlessStubs = {
        ["PNC/ConvoEngine/PNC_SemanticTelemetryPrompt"] = {
            Offer = function() return false end,
        },
    }

    Runtime.moduleManifest = Runtime.moduleManifest or {}
    Runtime.loadedModules = Runtime.loadedModules or {}
    Runtime.loadedModulePaths = Runtime.loadedModulePaths or {}
    if Runtime.productionModulesLoaded then
        return true
    end
    local function load(mod, layer, relative, role)
        local key = mod .. ":" .. layer .. ":" .. relative
        if Runtime.loadedModulePaths[key] then
            return nil
        end
        local moduleName = string.gsub(relative, "%.lua$", "")
        local value = Test.load(mod, layer, relative)
        if moduleName ~= relative and layer ~= "client" and package.loaded[moduleName] == nil then
            if value ~= nil then
                package.loaded[moduleName] = value
            else
                package.loaded[moduleName] = true
            end
        end
        Runtime.loadedModulePaths[key] = true
        Runtime.moduleManifest[#Runtime.moduleManifest + 1] = {
            path = key,
            role = role or "production",
            status = "loaded",
        }
        Runtime.loadedModules[#Runtime.loadedModules + 1] = relative
        return value
    end

    -- Semantic entry points require these spokes in order. They are loaded by
    -- their public entry point rather than by separate Test.load
    -- calls, so record the real ownership in the worker manifest without
    -- executing each file a second time.
    local function registerEntryPointModule(mod, layer, relative, role)
        local key = mod .. ":" .. layer .. ":" .. relative
        if Runtime.loadedModulePaths[key] then
            return nil
        end
        Runtime.loadedModulePaths[key] = true
        Runtime.moduleManifest[#Runtime.moduleManifest + 1] = {
            path = key,
            role = role or "entrypoint_dependency",
            status = "loaded_by_entrypoint",
        }
        Runtime.loadedModules[#Runtime.loadedModules + 1] = relative
    end

    PsychopatzConversationMsgInput = {
        new = function(_, x, y, width, height, options)
            return { x = x, y = y, width = width, height = height, options = options }
        end,
    }


    local loadCorePersistence = require "worker/ProductionModules_CorePersistence"
    local loadWorldAuthority = require "worker/ProductionModules_WorldAuthority"
    local loadConversationSemantic = require "worker/ProductionModules_ConversationSemantic"

    local Semantic = loadCorePersistence(load)
    loadWorldAuthority(load)
    loadConversationSemantic(load, registerEntryPointModule)

    -- Only the named native UI edges are replaced in this headless worker.
    -- Unexpected production require failures still fail startup.
    require = function(name)
        local headlessStub = headlessStubs[name]
        if headlessStub then
            Runtime.headlessRequires[name] = {
                role = "headless_presentation",
                reason = "telemetry prompt UI is omitted in the headless worker",
            }
            return headlessStub
        end

        local ok, value = pcall(originalRequire, name)
        if ok then return value end
        local reason = tostring(value or "require_failed")
        local role = headlessModules[name]
        if role then
            Runtime.headlessRequires[name] = {
                role = role,
                reason = reason,
            }
            return true
        end
        error("unexpected production require failure for " .. tostring(name)
            .. ": " .. reason)
    end
    load("ProjectHoomans", "client", "PNC/ConvoEngine/Dialogue/Input.lua", "semantic_entry")
    -- The Conversation semantic façade is loaded after the input entry point
    -- so its lazy dependency seam observes the same worker-owned input table
    -- without executing the entry point a second time through require.
    load(
        "ProjectHoomans", "client",
        "PNC/ConvoEngine/RuntimeFacade.lua",
        "conversation_semantic_runtime"
    )
    for _, spoke in ipairs({
        "Input_FrameSupport.lua",
        "Input_NavigationFrames.lua",
        "Input_SubmissionFrames.lua",
        "Input_State.lua",
    }) do
        registerEntryPointModule(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/" .. spoke,
            "semantic_input_spoke"
        )
    end
    registerEntryPointModule(
        "ProjectHoomans", "client",
        "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation.lua",
        "semantic_lifecycle_spoke"
    )
    registerEntryPointModule(
        "ProjectHoomans", "client",
        "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Navigation.lua",
        "semantic_lifecycle_spoke"
    )
    registerEntryPointModule(
        "ProjectHoomans", "client",
        "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission.lua",
        "semantic_lifecycle_spoke"
    )
    for _, spoke in ipairs({
        "Input_Lifecycle_Submission_Receipts.lua",
        "Input_Lifecycle_Submission_Compound.lua",
        "Input_Lifecycle_Submission_Single.lua",
        "Input_Lifecycle_Submission_Gossip.lua",
    }) do
        registerEntryPointModule(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/" .. spoke,
            "semantic_lifecycle_submission_spoke"
        )
    end
    load(
        "ProjectHoomans", "client",
        "PNC/ConvoEngine/PNC_SemanticCognitionClient.lua",
        "semantic_cognition"
    )
    load(
        "ProjectHoomans", "common_lua",
        "PNC/Conversation/Definitions/Memory/00_PNC_ConversationMemoryDefinitions.lua",
        "conversation_memory"
    )
    load(
        "ProjectHoomans", "shared",
        "PNC/ConvoEngine/Dialogue/BackstoryFactSource.lua",
        "conversation_memory"
    )
    load(
        "ProjectHoomans", "client",
        "PNC/Conversation/Definition/PNC_ConversationDefinition_Builder.lua",
        "conversation_definition"
    )
    load(
        "ProjectHoomans", "client",
        "PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle.lua",
        "conversation_lifecycle"
    )
    load(
        "ProjectHoomans", "shared",
        "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Cognition.lua",
        "network"
    )
    require = originalRequire

    load("ProjectHoomans", "client", "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Registry.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_InteractionResults.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Semantics.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_SemanticIdentity.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Knowledge.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientRequests/PNC_ClientRequests_Internal.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientRequests/PNC_ClientRequests_SemanticCognition.lua", "network")
    load("ProjectHoomans", "client", "PNC/Networking/ClientRequests/PNC_ClientRequests_Knowledge.lua", "network")
    local productionKnowledgeRequest = PNC.Client
        and PNC.Client.RequestNPCKnowledgeTopic or nil
    if type(productionKnowledgeRequest) == "function" then
        -- Keep the worker's transport trace while delegating admission,
        -- request IDs, pending state and server delivery to the production
        -- client request and server command contracts.
        PNC.Client.RequestNPCKnowledgeTopic = function(npcID, topicID, options)
            Runtime.transport[#Runtime.transport + 1] = {
                direction = "client_to_server",
                mode = (Runtime.scenario and Runtime.scenario.runtime or {}).mode,
                command = "KnowledgeDisclosureRequest",
                payload = {
                    npcID = npcID,
                    topicID = topicID,
                    options = context.Values.copy(options),
                },
            }
            return productionKnowledgeRequest(npcID, topicID, options)
        end
        Runtime.productionKnowledgeRequest = productionKnowledgeRequest
    end
    local semanticClient = load(
        "ProjectHoomans", "client",
        "PNC/Networking/ClientRequests/PNC_ClientRequests_Semantic.lua",
        "network"
    )
    Runtime.productionQuestRequest = semanticClient
        and semanticClient.RequestSemanticQuest or nil
    load("ProjectHoomans", "client", "PNC/Networking/ClientRequests/PNC_ClientRequests_Identity.lua", "network")

    PsychopatzConversationMsgInput = originalInputClass
    context.Translations.installInstrumentation(context)
    -- Production Core logging is intentionally kept inside the worker
    -- record; raw print output would corrupt the JSON-lines protocol.
    Runtime.productionLogs = {}
    if PNC.Core then
        PNC.Core.LogInfo = function(message)
            Runtime.productionLogs[#Runtime.productionLogs + 1] = {
                level = "INFO", message = tostring(message or ""),
            }
        end
        PNC.Core.LogWarn = function(message)
            Runtime.productionLogs[#Runtime.productionLogs + 1] = {
                level = "WARN", message = tostring(message or ""),
            }
        end
    end
    if type(Semantic) ~= "table" then error("semantic core failed to load") end
    Runtime.productionModulesLoaded = true
end

function ProductionModules.loadOptional(context)
    local Runtime = context.Runtime
    local npc
    local traderService
    local traderID

    local selected = false
    for _, providerID in ipairs(context.activeProviders or {}) do
        if tostring(providerID) == "DTLive" then
            selected = true
            break
        end
    end
    if not selected then
        return false, "not_selected"
    end
    if Runtime.dynamicTradingLoaded then
        return true, "already_loaded"
    end

    local runtimeEntries = Runtime.loadedRuntimeBootstraps
        and Runtime.loadedRuntimeBootstraps.entries or {}
    local bootstrapLoaded = false
    for _, entry in ipairs(runtimeEntries) do
        if tostring(entry.providerID or "") == "DTLive" then
            bootstrapLoaded = true
            break
        end
    end
    if not bootstrapLoaded then
        return false, "runtime_bootstrap_not_loaded"
    end

    -- The Core activation plan already loaded DTCommon and DTLive from
    -- their live shared entrypoints. Re-run the existing catalog owner so the
    -- newly loaded Dynamic Trading action is discoverable through the normal
    -- provider lane; do not synthesize a worker-side candidate.
    if DTLive
        and DTLive.Conversation
        and type(DTLive.Conversation.Register) == "function"
    then
        DTLive.Conversation.Register()
    end
    local capabilityCatalog = PNC and PNC.Semantics
        and PNC.Semantics.CapabilityCatalog or nil
    if capabilityCatalog
        and type(capabilityCatalog.EnsureAutomaticGeneration) == "function"
    then
        capabilityCatalog.EnsureAutomaticGeneration()
    end
    -- The worker scenario describes the external actor fixture; materialize
    -- that fixture through Dynamic Trading's own registry so role lookup,
    -- category revalidation, and later trade ownership use the dependency's
    -- storage rather than a Hoomans shadow table.
    npc = Runtime.scenario and Runtime.scenario.npc or {}
    traderService = DTCommon and DTCommon.TraderService or nil
    if npc.role == "trader"
        and traderService
        and type(traderService.Create) == "function"
        and type(traderService.BindPhysical) == "function"
    then
        traderID = "harness-trader-" .. tostring(npc.npcID or "npc")
        traderService.Create({
            traderID = traderID,
            displayName = npc.displayName or npc.forename or "Trader",
            traderRole = "merchant",
        })
        traderService.BindPhysical(traderID, npc.npcID)
    end
    Runtime.dynamicTradingLoaded = true
    return true, "loaded"
end

return ProductionModules
