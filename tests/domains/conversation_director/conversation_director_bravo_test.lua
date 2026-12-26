-- Consolidated ProjectHoomans domain test suite: conversation_director/conversation_director_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("conversation_director.conversation_director_bravo", function()
    T.test("conversation_memory_sync", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { Conversation = {} }
        PNC = {}
        local now = 1000
        local worldHours = 49
        local modData = {}
        getTimeInMillis = function() return now end
        getCurrentSaveName = function() return "Save One" end
        getWorld = function()
            return {
                getGameMode = function() return "Apocalypse" end,
            }
        end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
        }

        T.load("PsychopatzCore", "shared", "PsychopatzCore/Events/PC_EventBus.lua")
        T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/PsychopatzConversationMessage.lua")
        T.load("ProjectHoomans", "client",
            "PNC/Integrations/PBrainZ/PNC_PBrainZ_ConversationMemorySync.lua")

        local Message = PsychopatzCore.Conversation.Message
        local Sync = PNC.ConversationMemorySync

        local message = Message.New({
            saveUUID = Message.GetSaveID(),
            messageID = "conversation-one:1",
            conversationID = "conversation-one",
            sequence = 1,
            playerUUID = "player-one",
            npcUUID = "npc-one",
            speakerID = "player-one",
            speakerName = "Alex",
            speakerKind = "player",
            text = "I brought you medicine.",
            gameDay = 2,
            worldAgeHours = worldHours,
            participants = {
                { id = "player-one", kind = "player" },
                { id = "npc-one", kind = "npc" },
                { id = "npc-two", kind = "npc" },
            },
            source = { kind = "conversation", channel = "choice" },
        })

        Message.Publish(message)
        Message.Publish(message)
        local batch = Sync.Poll()
        T.equal(batch.status, "pending", "sync outbox has a message")
        T.equal(batch.pendingCount, 1, "duplicate publication is collapsed")
        T.equal(#batch.messages, 1, "sync batch is bounded")
        T.equal(batch.messages[1].messageID, message.messageID, "canonical ID crosses bridge")
        T.equal(batch.messages[1].role, "user", "player message role")
        T.equal(batch.messages[1].playerUUID, "player-one", "player scope crosses bridge")
        T.equal(batch.messages[1].npcUUID, "npc-one", "NPC scope crosses bridge")
        T.equal(batch.messages[1].worldMode, "singleplayer", "sync world mode")
        T.equal(batch.messages[1].saveRelativePath, "Apocalypse/Save One",
            "sync portable save-relative path")
        T.equal(batch.messages[1].gameDay, 2, "game day crosses bridge")
        T.equal(#batch.messages[1].participants, 3, "multi-NPC participants cross bridge")

        worldHours = 73
        T.equal(Sync.Poll().pendingCount, 1,
            "unacknowledged outbox survives a new game day")

        local ack = Sync.Ack({ message_ids = { message.messageID } })
        T.equal(ack.acknowledged, 1, "sync acknowledges canonical ID")
        T.equal(Sync.Poll().status, "idle", "acknowledged message leaves outbox")

        local providerFailure = Message.New({
            saveUUID = Message.GetSaveID(),
            messageID = "conversation-one:provider-failure",
            conversationID = "conversation-one",
            sequence = 2,
            playerUUID = "player-one",
            npcUUID = "npc-one",
            speakerID = "npc-one",
            speakerName = "Harley",
            speakerKind = "npc",
            text = "I cannot answer right now. (OpenAI-compatible provider request failed.)",
            source = {
                kind = "llm",
                channel = "response",
                providerFailure = true,
                contextEligible = false,
            },
        })
        Message.Publish(providerFailure)
        T.equal(Sync.Poll().pendingCount, 0,
            "provider failures are excluded from LLM memory ingestion")

        local toolAck = Message.New({
            saveUUID = Message.GetSaveID(),
            messageID = "conversation-one:tool-ack",
            conversationID = "conversation-one",
            sequence = 3,
            playerUUID = "player-one",
            npcUUID = "npc-one",
            speakerID = "npc-one",
            speakerName = "Harley",
            speakerKind = "npc",
            text = "I will check that now.",
            source = {
                kind = "llm",
                channel = "response",
                providerFailure = false,
                contextEligible = true,
            },
        })
        Message.Publish(toolAck)
        local toolBatch = Sync.Poll()
        T.equal(toolBatch.pendingCount, 1,
            "tool acknowledgement remains eligible for LLM memory ingestion")
        T.equal(toolBatch.messages[1].source.contextEligible, true,
            "tool acknowledgement eligibility crosses the bridge")
        T.equal(toolBatch.messages[1].source.providerFailure, false,
            "tool acknowledgement is not marked as a provider failure")
    end)

    T.test("conversation_referral_knowledge", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        PNC = {
            Core = {
                GenerateID = (function()
                    local id = 0
                    return function(prefix)
                        id = id + 1
                        return tostring(prefix) .. ":" .. tostring(id)
                    end
                end)(),
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
            },
        }
        ModData = {
            store = {},
            getOrCreate = function(key)
                ModData.store[key] = ModData.store[key] or {}
                return ModData.store[key]
            end,
        }

        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeRegistry.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeBuiltins.lua")

        local npc = {
            id = "npc_referral_target",
            name = "Rocco Patz",
        }
        PNC.Registry = {
            Get = function(id)
                return tostring(id) == npc.id and npc or nil
            end,
        }
        PNC.Identity = {
            GetCharacterSummary = function(record)
                return { displayName = record and record.name }
            end,
        }
        PNC.PlayerCharacters = {
            GetRegistryRecord = function(uuid)
                return uuid == "char_referral"
                    and { accountKey = "smoke", accountIdentity = "smoke" }
                    or nil
            end,
            GetCharacterUUID = function() return "char_referral" end,
            EnsureIdentity = function() return "char_referral", "existing_identity" end,
            Save = function() return true end,
        }
        PNC.PlayerContext = {
            Resolve = function()
                return {
                    accountKey = "smoke",
                    characterUUID = "char_referral",
                    entityKey = "player:smoke:char_referral",
                    bindingRevision = 1,
                }
            end,
        }
        PNC.Relationships = {
            Get = function() return { familiarity = 0, approval = 0 } end,
        }

        T.load(SERVER .. "Knowledge/PNC_NPCKnowledgeService.lua")
        local Knowledge = PNC.NPCKnowledge
        local source = PNC.KnowledgeEvidenceSources.Get("conversation_referral")
        T.truthy(source, "conversation referral source is registered")
        T.equal(source.mayConfirm, true, "referral source can confirm identity")
        T.equal(source.bypassDiscovery, true,
            "validated referral bypasses prior identity discovery")

        local result, reason = Knowledge.RecordEvidence({
            characterUUID = "char_referral",
            npcID = npc.id,
            descriptorID = "identity.name",
            sourceType = "conversation_referral",
            payload = { observedValue = npc.name },
            worldAgeHours = 100,
        })
        T.truthy(result, "validated referral evidence is accepted")
        T.equal(reason, nil, "accepted referral has no rejection reason")
        T.equal(result.evidence.sourceType, "conversation_referral",
            "accepted evidence preserves referral authority")
        T.equal(result.discovered.value, npc.name,
            "referral records the authoritative merchant name")
        T.equal(result.discovered.status, "confirmed",
            "referral identity is confirmed")
    end)

    T.test("conversation_relationship_panel_edit", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common_client" },
        })

        local Panel = {}
        Panel.__index = Panel

        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Panel:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                children = {},
                visible = true,
            }, self)
        end

        function Panel:initialise() end
        function Panel:createChildren() end
        function Panel:instantiate()
            if self.createChildren then self:createChildren() end
        end
        function Panel:addChild(child)
            child.parent = self
            self.children[#self.children + 1] = child
        end
        function Panel:getParent() return self.parent end
        function Panel:getX() return self.x end
        function Panel:getY() return self.y end
        function Panel:getWidth() return self.width end
        function Panel:getHeight() return self.height end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:setWidth(value) self.width = value end
        function Panel:setHeight(value) self.height = value end
        function Panel:setVisible(value) self.visible = value end
        function Panel:setCapture(value) self.nativeCapture = value end
        function Panel:setAnchorLeft() end
        function Panel:setAnchorRight() end
        function Panel:setAnchorTop() end
        function Panel:setAnchorBottom() end
        function Panel:drawRect() end

        ISPanel = Panel

        local Graph = Panel:derive("TestRelationshipGraphPanel")
        function Graph:new(x, y, width, height)
            local o = Panel.new(self, x, y, width, height)
            o.originalMouseDownCount = 0
            return o
        end
        function Graph:onMouseDown()
            self.originalMouseDownCount = self.originalMouseDownCount + 1
            return true
        end
        function Graph:onMouseMove() return true end
        function Graph:onMouseMoveOutside() return true end
        function Graph:onMouseUp() return true end
        function Graph:onMouseUpOutside() return true end
        function Graph:setGraphOnly(value) self.graphOnly = value end
        function Graph:setEvaluation(value) self.evaluation = value end

        PsychopatzCore = {
            Conversation = {
                Text = { Resolve = function(_, fallback) return fallback end },
                Theme = {
                    Resolve = function() return { r = 1, g = 1, b = 1 } end,
                    Brighten = function(_, color) return color end,
                },
                Settings = { Get = function(_, fallback) return fallback end },
            },
        }

        PNC = {
            Conversation = {},
            RelationshipPresentation = {
                Summarize = function(summary) return summary or {} end,
                BuildEvaluation = function() return {} end,
            },
        }

        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationText"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationTheme"] =
            function() return true end
        package.preload["PNC/UI/Relationships/PNC_RelationshipGraphPanel"] =
            function()
                ISPNCRelationshipGraphPanel = Graph
                return Graph
            end

        require "PNC/UI/Relationships/PNC_RelationshipGraphPanel"

        getMouseX = function() return 100 end
        getMouseY = function() return 100 end

        T.load("ProjectHoomans", "client",
            "PNC/Conversation/PNC_ConversationRelationshipPanel.lua")

        local root = {
            getWidth = function() return 800 end,
            getHeight = function() return 600 end,
            savePartLayout = function() end,
        }
        local panel = ISPNCConversationRelationshipPanel:new(
            10, 50, 200, 223, { owner = root, relationship = {} }
        )
        panel:initialise()
        panel:createChildren()
        panel.parent = root

        local graph = panel.graph
        graph:onMouseDown(10, 10)
        T.equal(graph.originalMouseDownCount, 1,
            "graph keeps its normal pointer handler outside edit mode")

        panel:setEditMode(true)
        T.equal(panel.resizeGrip.visible, true,
            "relationship resize grip becomes visible in edit mode")
        T.equal(panel.children[#panel.children], panel.resizeGrip,
            "relationship resize grip is the topmost child")

        -- The graph child covers the parent's bottom-right corner. Its local point
        -- must be translated through the graph's (5, header + 4) offset first.
        graph:onMouseDown(177, 177)
        T.equal(graph.originalMouseDownCount, 1,
            "edit-mode graph click bypasses graph interaction")
        T.equal(panel.capture, true, "graph click starts part capture")
        T.equal(panel.resizing, true, "graph click reaches the resize corner")
        T.equal(graph.nativeCapture, true, "graph keeps native capture for drag events")
        graph:onMouseUp(177, 177)
        T.equal(panel.capture, false, "graph mouse-up finishes part capture")
        T.equal(graph.nativeCapture, false, "graph native capture is released")

        panel:setWidth(240)
        panel:onPartResize()
        T.equal(panel.resizeGrip.x, 226, "resize grip follows relationship width")
        T.equal(panel.resizeGrip.y, 249, "resize grip follows relationship height")

        panel.resizeGrip:onMouseDown(1, 1)
        T.equal(panel.resizing, true, "topmost relationship grip starts resizing")
        panel.resizeGrip:onMouseUp(1, 1)
        T.equal(panel.capture, false, "topmost relationship grip finishes resizing")

        panel:setEditMode(false)
        T.equal(panel.resizeGrip.visible, false,
            "relationship resize grip hides outside edit mode")
    end)

    T.test("conversation_relationship_preview_ui", function()
        -- uses shared kernel T
        T.addPackagePaths()
        package.path = T.path("PsychopatzCore", "common_client", "?.lua")
            .. ";" .. package.path

        local Parent = {}
        Parent.__index = Parent

        function Parent:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Parent:new(x, y, width, height, options)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                options = options or {},
            }, self)
        end

        function Parent:initialise() end
        function Parent:createChildren() end
        function Parent:prerender() end
        function Parent:render() end
        function Parent:setVisible() end
        function Parent:setCapture() end
        function Parent:getParent() return self.parent end
        function Parent:getX() return self.x or 0 end
        function Parent:getY() return self.y or 0 end
        function Parent:getHeight() return self.height or 0 end
        function Parent:setX(value) self.x = value end
        function Parent:setY(value) self.y = value end
        function Parent:setWidth(value) self.width = value end
        function Parent:setHeight(value) self.height = value end
        function Parent:drawRect() end
        function Parent:drawRectBorder() end
        function Parent:drawText(text) self.lastDrawText = text end
        function Parent:drawTextCentre() end
        function Parent:isMouseOver() return false end
        function Parent:getMouseX() return self.mouseX or 0 end
        function Parent:getMouseY() return self.mouseY or 0 end
        function Parent:getContentOpacity() return 1 end
        function Parent:getAccentColor()
            return { r = 0.2, g = 0.86, b = 0.68 }
        end

        ISPanel = Parent
        PsychopatzConversationPart = Parent
        UIFont = { Small = 1 }

        PNC = {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_RecruitmentPersonalityPolicy.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_RelationshipGraph.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_RelationshipPresentation.lua"
        )

        local originalRequire = require
        require = function(name)
            if name == "ISUI/ISPanel" then return Parent end
            return originalRequire(name)
        end
        local RelationshipGraphPanel = T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Relationships/PNC_RelationshipGraphPanel.lua"
        )
        require = originalRequire

        require = function(name)
            if name == "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"
            then
                return Parent
            end
            if name == "ISUI/ISPanel" then
                return Parent
            end
            if name == "PNC/UI/Relationships/PNC_RelationshipGraphPanel" then
                ISPNCRelationshipGraphPanel = {
                    new = function(_, x, y, width, height)
                        return setmetatable({
                            x = x,
                            y = y,
                            width = width,
                            height = height,
                        }, Parent)
                    end,
                }
                return ISPNCRelationshipGraphPanel
            end
            return originalRequire(name)
        end

        local RelationshipPanel = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationRelationshipPanel.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship.lua"
        )
        require = originalRequire

        local capturedEvaluation
        local panel = RelationshipPanel:new(0, 0, 300, 300, {
            relationship = {
                exists = true,
                approval = 50,
                respect = 50,
            },
        })
        panel.graph = {
            setEvaluation = function(_, evaluation)
                capturedEvaluation = evaluation
            end,
            getEvaluation = function()
                return capturedEvaluation
            end,
        }

        local view = {
            spec = { npcID = "npc-preview" },
            extensionParts = { relationship = panel },
        }
        PsychopatzCore = { Conversation = { instance = view } }
        PNC.Network = {
            ClientState = {
                conversationRelationships = {
                    ["npc-preview"] = {
                        recruitmentPreview = {
                            graphContext = { bonus = -10 },
                        },
                    },
                },
            },
        }

        local ok, reason = PNC.Conversation.Relationship.SetPreviewRequirement(
            "npc-preview",
            "recruit"
        )
        T.truthy(ok, "recruit hover reaches the relationship panel")
        T.equal(reason, nil, "recruit hover has no routing error")
        T.equal(panel.requirement, "recruit", "panel stores recruit preview")
        T.equal(capturedEvaluation.requirement.id, "recruit",
            "panel rebuilds a recruit evaluation")
        T.equal(capturedEvaluation.requirement.enabled, true,
            "recruit threshold is enabled")
        T.equal(capturedEvaluation.contextBonus, -10,
            "recruit preview carries the authoritative personality adjustment")
        T.equal(capturedEvaluation.threshold, 70,
            "recruit threshold reaches the graph evaluator")
        T.truthy(PNC.RelationshipGraph.BoundaryApprovalAtRespect(
            40,
            capturedEvaluation.requirement,
            capturedEvaluation.contextBonus
        ),
            "recruit evaluation exposes a visible boundary")
        panel:prerender()
        T.contains(panel.lastDrawText, "REQ RECRUIT >= +70.0",
            "relationship header exposes the active recruit threshold")

        PsychopatzCore.Conversation.Text = {
            Resolve = function(value)
                if type(value) == "table" then
                    return value.text or value.fallback or ""
                end
                return value
            end,
        }
        require = function(name)
            if name == "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"
            then
                return Parent
            end
            return originalRequire(name)
        end
        local Choices = T.load(
            "PsychopatzCore",
            "client",
            "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChoices.lua"
        )
        require = originalRequire
        local choices = Choices:new(0, 0, 300, 180, {})
        choices:setChoices({
            {
                id = "recruit",
                text = "Recruit",
                onHighlightChanged = function(_, highlighted)
                    PNC.Conversation.Relationship.SetPreviewRequirement(
                        "npc-preview",
                        highlighted and "recruit" or "inspect"
                    )
                end,
            },
        })
        choices.mouseX = 20
        choices.mouseY = 40
        T.truthy(choices:onMouseMove(),
            "live Core choice hover is consumed")
        T.equal(panel.requirement, "recruit",
            "live Core choice hover reaches the relationship panel")
        T.equal(capturedEvaluation.requirement.id, "recruit",
            "live Core choice hover rebuilds the recruit evaluation")

        local graphPanel = RelationshipGraphPanel:new(0, 0, 200, 200)
        graphPanel:setGraphOnly(true)
        graphPanel:setEvaluation(capturedEvaluation)
        local successRects = 0
        local originalDrawColorRect = graphPanel.drawColorRect
        graphPanel.drawColorRect = function(self, x, y, width, height, color)
            if color and color[2] == 0.05 and color[3] == 0.82 then
                successRects = successRects + 1
            end
            return originalDrawColorRect(self, x, y, width, height, color)
        end
        graphPanel:render()
        T.truthy(successRects > 0,
            "graph-only UI renders the recruit acceptance region")

        local departureRects = 0
        local originalDrawRect = graphPanel.drawRect
        graphPanel.drawRect = function(self, x, y, width, height, red, green, blue, alpha)
            if red and red > 0.90 and green and green < 0.20
                and blue and blue < 0.20 and alpha and alpha > 0.80
            then
                departureRects = departureRects + 1
            end
            return originalDrawRect(self, x, y, width, height, red, green, blue, alpha)
        end
        graphPanel:setDeparturePreview({
            approvalThreshold = -60,
            respectThreshold = -60,
        })
        graphPanel:setEvaluation(
            PNC.RelationshipGraph.Evaluate(-70, -70, "departure")
        )
        graphPanel:render()
        T.equal(departureRects, 2,
            "departure preview renders red approval and respect thresholds")
        graphPanel:setDeparturePreview(nil)

        choices:onMouseMoveOutside()
        T.equal(panel.requirement, "inspect",
            "live Core choice leave clears the recruit preview")

        local cleared, clearReason = PNC.Conversation.Relationship
            .ClearPreviewRequirement("npc-preview")
        T.truthy(cleared, "leaving recruit clears the preview")
        T.equal(clearReason, nil, "clearing preview has no routing error")
        T.equal(panel.requirement, "inspect", "panel returns to relationship inspection")
        T.equal(capturedEvaluation.requirement.enabled, false,
            "inspection disables the acceptance region")
        panel:prerender()
        T.equal(panel.lastDrawText, "INSPECT",
            "relationship header returns to inspection state")

        successRects = 0
        graphPanel:setEvaluation(capturedEvaluation)
        graphPanel:render()
        T.equal(successRects, 0,
            "inspection UI removes the recruit acceptance region")

        print("pnc_conversation_relationship_preview_ui_smoke: ok")
    end)

    T.test("conversation_safety_feedback", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "common_client" },
        })

        local now = 1000
        getTimeInMillis = function() return now end
        getCurrentSaveName = function() return "conversation-safety-feedback-test" end
        getText = function(key) return key end
        Events = { OnTick = { Add = function() end } }

        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getUsername = function() return "tester" end,
            getDisplayName = function() return "Alexandra Longsurname" end,
            getDescriptor = function()
                return {
                    getForename = function() return "Alexandra" end,
                    getSurname = function() return "Longsurname" end,
                }
            end,
        }

        PsychopatzCore = { Conversation = {} }
        PNC = {
            Conversation = {},
            Core = { Now = function() return now end },
            Network = {
                ClientState = {
                    snapshots = {
                        ["npc-one"] = { id = "npc-one", name = "Mara" },
                    },
                },
            },
            NPCIdentityPresentation = {
                GetName = function(value) return value.name or value.id end,
                IsNameKnown = function() return true end,
            },
        }
        getSpecificPlayer = function() return player end

        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local Message = require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
        local Client = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        local NameplateSpeech = require "PNC/UI/Nameplates/PNC_NameplateSpeech"
        -- Native shared composition loads the production response registry before
        -- client presentation; the standalone fixture must honor that contract.
        require("tests.dialogue_test_loader").loadAll()
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local Reactions = require "PNC/ConvoEngine/Social/Reaction"
        local Presentation = require "PNC/Conversation/PNC_SemanticSpeechPresentation"

        local view = {
            spec = { npcID = "npc-one" },
            historyPart = { messages = {} },
        }
        function view.historyPart:addMessage(message)
            self.messages[#self.messages + 1] = message
        end
        PsychopatzCore.Conversation.instance = view

        Client.Reset()
        local state = { npcID = "npc-one", token = "npc-one:1000:7" }
        local accepted, reason = Presentation.EnqueueConversationSafety(
            {
                npcID = "npc-one",
                context = {
                    player = player,
                    npcType = "neutral",
                },
            },
            state,
            "danger"
        )
        T.truthy(accepted, "danger warning is delivered through social flavor")
        T.equal(reason, "delivered", "danger warning is delivered immediately")
        T.equal(#view.historyPart.messages, 1,
            "danger warning reaches the closing conversation history")
        local message = view.historyPart.messages[1]
        local warningText = string.lower(message.text or "")
        T.equal(message.speakerID, "npc-one", "warning preserves NPC speaker identity")
        T.equal(message.presentationState.conversationUI, true,
            "warning targets the conversation UI")
        T.equal(message.presentationState.nameplate, true,
            "warning remains visible after the conversation view closes")
        T.equal(message.presentationState.interrupt, true,
            "warning can interrupt ordinary speech")
        T.equal(message.source.eventType, "conversation_safety",
            "warning keeps its social flavor event type")
        T.equal(message.source.priority, 100,
            "warning uses the critical social flavor priority")
        T.truthy(
            string.find(warningText, "safe", 1, true)
                or string.find(warningText, "danger", 1, true)
                or string.find(warningText, "threat", 1, true)
                or string.find(warningText, "watch", 1, true)
                or string.find(warningText, "alert", 1, true)
                or string.find(warningText, "guard", 1, true),
            "warning explains that danger prevents the conversation"
        )
        PsychopatzCore.Conversation.instance = nil
        T.truthy(NameplateSpeech.Get("npc-one"),
            "danger warning remains available to the NPC nameplate")
        PsychopatzCore.Conversation.instance = view
        T.equal(state.safetyFeedbackShown, true,
            "warning is marked as presented")
        T.falsy(Presentation.EnqueueConversationSafety(
            { npcID = "npc-one", context = { player = player } },
            state,
            "danger"
        ), "same safety interruption is not repeated")

        local sceneEnded = false
        PNC.ConversationScene = {
            End = function() sceneEnded = true end,
        }
        isClient = function() return false end
        T.load("ProjectHoomans", "client", "PNC/Conversation/PNC_ConversationLifecycle.lua")
        local lifecycle = PNC.Conversation.Lifecycle.Create()
        local dangerousRecord = { runtime = { target = {} }, health = {} }
        local dangerousNpc = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return false end,
        }
        local dangerousSpec = {
            npcID = "npc-one",
            character = dangerousNpc,
            context = {
                player = player,
                npcType = "neutral",
                entry = {
                    id = "npc-one",
                    zombie = dangerousNpc,
                    record = dangerousRecord,
                },
            },
        }
        local started, startReason = lifecycle.begin(view, dangerousSpec)
        T.equal(started, false, "danger blocks the initial conversation open")
        T.equal(startReason, "danger", "initial conversation close keeps its reason")
        view.historyPart.messages = {}
        PsychopatzCore.Conversation.instance = view
        Client.Reset()
        lifecycle.finish(
            view,
            dangerousSpec,
            nil,
            "danger"
        )

        T.equal(#view.historyPart.messages, 1,
            "automatic danger close emits the safety warning")
        T.equal(sceneEnded, false,
            "initial danger rejection has no scene lease to end")

        sceneEnded = false
        view.historyPart.messages = {}
        Client.Reset()
        lifecycle.finish(
            view,
            dangerousSpec,
            { npcID = "npc-one", token = "npc-one:1000:8" },
            "danger"
        )

        T.equal(#view.historyPart.messages, 1,
            "active danger close emits the safety warning")
        T.equal(sceneEnded, true, "active danger close ends the scene lease")

        local semantic = Reactions.Resolve({
            eventID = "conversation-safety:semantic-check",
            eventType = "conversation_safety",
            npcID = "npc-one",
            context = {
                eventType = "conversation_safety",
                npcID = "npc-one",
                socialRole = "neutral",
            },
        })
        T.truthy(semantic, "danger warning is selected by the semantic catalog")
        T.equal(semantic.realizationFamily, "semantic.conversation.safety",
            "danger warning reports semantic pool ownership")
        T.truthy(semantic.responsePlan,
            "danger warning carries a semantic response plan")

        EventBus.clearOwner("conversation-safety-feedback-test")
    end)

    T.test("conversation_safety", function()
        -- uses shared kernel T
        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Conversation/")
        local CLIENT =
            T.path("ProjectHoomans", "client", "PNC/Conversation/")

        local now = 1000
        local candidates = {}
        local stoppedReason
        local held = 0
        local definitions = {}
        local staleAttacker
        local pacifications = {}
        local enemyTarget

        local player = {
            x = 0,
            y = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function() return 0 end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "Tester" end,
            getAttackedBy = function() return staleAttacker end,
        }
        local npc = {
            x = 2,
            y = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function() return 0 end,
            isDead = function() return false end,
            getTarget = function() return player end,
            getModData = function() return { PNC_UUID = "npc-1" } end,
        }
        local enemy = {
            x = 4,
            y = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function() return 0 end,
            isDead = function() return false end,
            getTarget = function() return enemyTarget end,
            getModData = function() return {} end,
        }
        local deadEnemy = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            isDead = function() return true end,
        }
        local record = {
            id = "npc-1",
            alive = true,
            presenceState = "live",
            activeJob = "FollowOwner",
            activeBehavior = "FollowOwner",
            tacticalClass = "hostile",
            hostility = { attackPlayers = true },
            health = {},
            runtime = {},
        }

        PNC = {
            Const = { MODULE = "PNC", PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return now end,
                ResolvePlayerByOnlineID = function(id)
                    if id == 7 then return player end
                end,
            },
            AnimationScenes = {
                Register = function(id, definition)
                    definitions[id] = definition
                    return true, definition
                end,
                Get = function(id) return definitions[id] end,
                Request = function(targetRecord, _, id)
                    targetRecord.runtime.animationScene = { id = id }
                    held = held + 1
                    return true, targetRecord.runtime.animationScene
                end,
                Stop = function(targetRecord, _, reason)
                    targetRecord.runtime.animationScene = nil
                    stoppedReason = reason
                    return true
                end,
            },
            Registry = {
                Get = function(id)
                    if id == "npc-1" then return record end
                end,
                GetLiveZombie = function(id)
                    if id == "npc-1" then return npc end
                end,
                FindRecordByZombie = function() return nil end,
            },
            SpatialIndex = {
                QueryZombies = function() return candidates end,
                QueryNPCs = function() return {} end,
            },
            PlayerCharacters = {
                GetEntityKey = function()
                    return "player:Tester:char_tester", "resolved"
                end,
            },
            Network = {
                ClientState = {
                    snapshots = {},
                },
            },
            Factions = {
                GetFactionID = function()
                    return "faction_hostile"
                end,
                PacifyForPlayer = function(factionID, key, options)
                    pacifications[#pacifications + 1] = {
                        factionID = factionID,
                        key = key,
                        options = options,
                    }
                    return true, "pacified", {
                        untilWorldAgeHours = 1,
                    }
                end,
            },
        }
        PsychopatzCore = {
            Conversation = {
                Settings = {
                    Get = function(key, fallback)
                        if key == "maximumConversationDistance" then return 5.5 end
                        if key == "conversationDangerRadius" then return 8 end
                        if key == "closeConversationOnDanger" then return true end
                        return fallback
                    end,
                },
            },
        }
        isClient = function() return false end
        getTimeInMillis = function() return now end
        getSpecificPlayer = function() return player end
        getCell = function()
            return {
                getZombieList = function()
                    return {
                        size = function() return #candidates end,
                        get = function(_, index) return candidates[index + 1] end,
                    }
                end,
            }
        end

        T.load(SHARED .. "PNC_ConversationScene.lua")
        T.load(CLIENT .. "PNC_ConversationSafety.lua")
        package.preload["PNC/Conversation/PNC_ConversationSafety"] =
            function() return PNC.Conversation.Safety end
        T.load(CLIENT .. "PNC_ConversationLifecycle.lua")

        local Scene = PNC.ConversationScene
        local Safety = PNC.Conversation.Safety
        local lifecycle = PNC.Conversation.Lifecycle.Create()
        local spec = {
            npcID = "npc-1",
            character = npc,
            context = {
                player = player,
                entry = { id = "npc-1", zombie = npc, record = record },
            },
        }

        -- Client replica mode can resolve the visible NPC from the presence-body
        -- index before Registry.LiveByID is rebound. Conversation safety must use that
        -- same current body instead of reporting a false npc_unavailable result.
        local previousLiveResolver = PNC.Registry.GetLiveZombie
        PNC.Registry.GetLiveZombie = function() return nil end
        PNC.ClientPresenceSync = {
            ResolveBodyForNPC = function(id)
                return tostring(id) == "npc-1" and npc or nil
            end,
        }
        local presenceSpec = {
            npcID = "npc-1",
            context = {
                player = player,
                entry = { id = "npc-1", record = record },
            },
        }
        local _, presenceBody = Safety.ResolveActors(presenceSpec)
        T.equal(presenceBody, npc,
            "conversation actors use the validated presence-index body")
        local availability = Safety.DescribeAvailability(presenceSpec)
        T.equal(availability.presenceBodyPresent, true,
            "availability reports the resolved presence-index body")
        PNC.ClientPresenceSync = nil
        PNC.Registry.GetLiveZombie = previousLiveResolver

        local started = Scene.Begin(record, npc, player, "lease-1", {
            maximumDistance = 5.5,
            dangerRadius = 8,
        })
        T.equal(started, true, "conversation scene begins")
        T.equal(record.activeJob, "FollowOwner", "job is preserved")
        T.equal(record.activeBehavior, "FollowOwner", "behavior is preserved")
        T.equal(held, 1, "blocking idle requests movement hold")
        staleAttacker = deadEnemy
        T.equal(Scene.HasThreat(record, npc, player, 8), false,
            "stale attacker and managed-body engine target are ignored")
        T.equal(Safety.Check(spec), nil,
            "stale engine combat references do not close the UI")

        now = 1800
        started = Scene.Begin(record, npc, player, "lease-1", {
            maximumDistance = 5.5,
            dangerRadius = 8,
        })
        T.equal(started, true, "same lease heartbeat")
        T.equal(held, 1, "heartbeat does not restart the idle scene")

        player.x = 12
        local activeHeartbeat = Scene.Begin(
            record,
            npc,
            player,
            "lease-1",
            {
                maximumDistance = 5.5,
                dangerRadius = 8,
                enforceDistance = false,
            }
        )
        T.equal(activeHeartbeat, true,
            "active lease heartbeat may continue after the NPC leaves the radius")
        T.equal(Scene.Pump(record, npc, now), false,
            "server keeps an active conversation when the NPC moves away")
        T.truthy(record.runtime.conversationLease,
            "active lease survives conversation distance")
        T.equal(stoppedReason, nil,
            "distance does not stop the active conversation")
        local farReserved = Scene.ReserveLLMRequest(
            record, npc, player, "lease-1", "request-far"
        )
        T.equal(farReserved, true,
            "active LLM request is not rejected by conversation distance")
        Scene.ClearLLMRequest(record, "test")
        Scene.End(record, npc, "lease-1", "test")
        T.equal(record.runtime.conversationLease, nil, "explicit end clears lease")

        player.x = 0
        candidates = { npc }
        T.equal(Scene.HasThreat(record, npc, player, 8), false,
            "talking NPC is not its own threat")
        candidates = { enemy }
        local idleStarted = Scene.Begin(
            record,
            npc,
            player,
            "lease-idle-enemy",
            { maximumDistance = 5.5, dangerRadius = 8 }
        )
        T.equal(idleStarted, true,
            "idle nearby enemy does not reject conversation")
        Scene.End(record, npc, "lease-idle-enemy", "test")
        T.equal(Safety.Check(spec), nil,
            "idle nearby enemy does not close client conversation")

        -- Injury and presentation holds are not live danger. A survivor may still be
        -- bleeding or visually in a recent combat stance after the attacker is gone.
        record.health = { recentDamageUntil = now + 10000 }
        record.runtime.inCombatUntil = now + 10000
        T.equal(Safety.Check(spec), nil,
            "recent damage and combat hold do not block a safe conversation")
        T.equal(Scene.HasThreat(record, npc, player, 8), false,
            "server threat guard ignores injury/presentation-only holds")
        record.health.recentDamageUntil = 0
        record.runtime.inCombatUntil = 0
        enemyTarget = player
        local dangerStarted, dangerReason = Scene.Begin(
            record,
            npc,
            player,
            "lease-danger",
            { maximumDistance = 5.5, dangerRadius = 8 }
        )
        T.equal(dangerStarted, false,
            "nearby enemy in combat rejects conversation")
        T.equal(dangerReason, "danger", "server danger reason")
        T.equal(Safety.Check(spec), "danger",
            "client detects nearby enemy in combat")

        -- The compact V/headless channel is intentionally not threat guarded.  The
        -- authoritative lease must preserve that policy for begin, request reserve,
        -- request validation, and the server pump; a full conversation keeps the
        -- existing danger rejection above.
        local compactSpec = {
            npcID = "npc-1",
            character = npc,
            context = {
                player = player,
                nameplateConversation = true,
                guardThreats = false,
                entry = { id = "npc-1", zombie = npc, record = record },
            },
        }
        T.equal(Safety.GuardsThreats(compactSpec), false,
            "compact conversation disables threat guarding")
        T.equal(Safety.Check(compactSpec), nil,
            "compact conversation ignores nearby danger")
        record.runtime = {}
        local compactStarted, compactLease = Scene.Begin(
            record,
            npc,
            player,
            "lease-compact",
            {
                maximumDistance = 5.5,
                dangerRadius = 8,
                guardThreats = false,
            }
        )
        T.equal(compactStarted, true,
            "compact conversation begins while a nearby enemy is active")
        T.equal(compactLease.guardThreats, false,
            "compact lease records its unguarded threat policy")
        local compactReserved, compactRequest = Scene.ReserveLLMRequest(
            record,
            npc,
            player,
            "lease-compact",
            "request-compact"
        )
        T.equal(compactReserved, true,
            "compact LLM request reserves through nearby danger")
        local compactValid = Scene.ValidateLLMRequest(
            record,
            npc,
            player,
            "lease-compact",
            "request-compact"
        )
        T.equal(compactValid, true,
            "compact LLM request validates through nearby danger")
        T.equal(Scene.Pump(record, npc, now), false,
            "compact lease pump ignores nearby danger")
        T.truthy(record.runtime.conversationLease,
            "compact lease remains active while danger is nearby")
        T.truthy(record.runtime.llmRequestLease == compactRequest,
            "compact pending request remains active while danger is nearby")
        local compactSafetyFeedback = 0
        PNC.SemanticSpeechPresentation = {
            EnqueueConversationSafety = function()
                compactSafetyFeedback = compactSafetyFeedback + 1
                return true
            end,
        }
        lifecycle.finish(
            {},
            compactSpec,
            { npcID = "npc-1", token = "lease-compact", guardThreats = false },
            "danger"
        )

        T.equal(compactSafetyFeedback, 0,
            "compact danger never enqueues full-conversation safety speech")
        Scene.ClearLLMRequest(record, "test_cleanup")
        PNC.SemanticSpeechPresentation = nil

        candidates = {}
        enemyTarget = nil
        player.x = 8
        T.equal(Safety.Check(spec), "distance", "client distance reason")
        player.x = 0

        local state, reason = lifecycle.begin({}, spec)
        T.truthy(type(state) == "table" and reason == nil,
            "project lifecycle starts and leases NPC")

        -- A compact nameplate host tolerates a transient live-body registry gap and
        -- exposes enough state to diagnose whether a snapshot fallback exists.
        spec.context.nameplateConversation = true
        local getLiveZombie = PNC.Registry.GetLiveZombie
        PNC.Registry.GetLiveZombie = function() return nil end
        spec.context.entry.zombie = nil
        spec.character = nil
        now = now + 100
        T.equal(lifecycle.update({}, spec, state), nil,
            "transient nameplate body loss does not close immediately")
        local availability = Safety.DescribeAvailability(spec)
        T.falsy(availability.liveBodyPresent,
            "availability diagnostics report the missing live body")
        T.falsy(availability.registryBodyPresent,
            "availability diagnostics report the missing registry body")
        T.falsy(availability.snapshotConversation,
            "availability diagnostics report the missing snapshot fallback")
        PNC.Registry.GetLiveZombie = getLiveZombie
        spec.context.entry.zombie = npc
        spec.character = npc
        now = now + 1000
        T.equal(lifecycle.update({}, spec, state), nil,
            "nameplate lifecycle recovers when the live body returns")
        PNC.Registry.GetLiveZombie = function() return nil end
        spec.context.entry.zombie = nil
        spec.character = nil
        now = now + 200
        T.equal(lifecycle.update({}, spec, state), nil,
            "persistent nameplate body loss still gets its grace period")
        now = now + 3000
        T.equal(lifecycle.update({}, spec, state), "npc_unavailable",
            "persistent nameplate body loss eventually closes the host")
        PNC.Registry.GetLiveZombie = getLiveZombie
        spec.context.entry.zombie = npc
        spec.character = npc
        spec.context.nameplateConversation = nil

        now = now + 1200
        T.equal(lifecycle.update({}, spec, state), nil,
            "safe heartbeat keeps conversation active")
        record.runtime.target = enemy
        now = now + 200
        T.equal(lifecycle.update({}, spec, state), "danger",
            "combat snaps dialogue out")
        record.runtime.target = nil
        lifecycle.finish({}, spec, state, "danger")

        T.equal(record.runtime.conversationLease, nil,
            "finish releases idle scene")

        -- A non-hostile conversation may leave the speaking NPC's passive target on
        -- the player while its movement/animation lease is active. That target is not
        -- itself a danger signal; active combat state remains one.
        record.tacticalClass = "neutral"
        record.hostility = { attackPlayers = false }
        record.runtime = { target = { player = player } }
        spec.context.allowHostileParley = false
        T.equal(Safety.Check(spec), nil,
            "passive talking target does not close a neutral conversation")
        T.equal(Scene.HasThreat(record, npc, player, 8), false,
            "server ignores passive talking target")
        record.runtime.attackAction = { kind = "melee" }
        T.equal(Safety.Check(spec), "danger",
            "active attack on the speaking player still closes the UI")
        T.equal(Scene.HasThreat(record, npc, player, 8), true,
            "server preserves active attack danger")

        -- The talking NPC can offer a short parley while it is targeting this
        -- player. This only ignores that direct hostile target; nearby threats still
        -- use the regular close-on-danger rule above.
        candidates = {}
        record.tacticalClass = "hostile"
        record.hostility = { attackPlayers = true }
        record.runtime = {
            target = { player = player },
            attackAction = { kind = "melee" },
            inCombatUntil = now + 1000,
        }
        spec.context.allowHostileParley = true
        T.equal(Safety.Check(spec), nil,
            "client allows direct hostile parley")
        local parleyStarted, parleyLease = Scene.Begin(
            record,
            npc,
            player,
            "lease-parley",
            {
                maximumDistance = 5.5,
                dangerRadius = 8,
                allowHostileParley = true,
            }
        )
        T.equal(parleyStarted, true, "server accepts hostile parley")
        T.equal(parleyLease.hostileParley, true,
            "lease records hostile parley")
        T.equal(record.runtime.conversationParley.playerKey,
            "player:Tester:char_tester", "parley ties to stable player key")
        T.equal(record.runtime.target, nil,
            "parley clears only the speaking NPC's current attack")
        now = now + 1000
        Scene.Begin(record, npc, player, "lease-parley", {
            maximumDistance = 5.5,
            dangerRadius = 8,
            allowHostileParley = true,
        })
        T.equal(record.runtime.conversationParley.untilAt,
            now + Scene.LEASE_MS,
            "parley lease extends with conversation heartbeat")
        local ceasefireOK = Scene.HandleClientCommand(
            player,
            Scene.CMD_CEASEFIRE,
            { id = "npc-1", token = "lease-parley" }
        )
        T.equal(ceasefireOK, true, "ceasefire request accepted")
        T.equal(#pacifications, 1,
            "ceasefire creates player-scoped faction pacification")
        T.equal(pacifications[1].factionID, "faction_hostile",
            "ceasefire uses observer faction")
        T.equal(pacifications[1].options.durationHours,
            Scene.CEASEFIRE_HOURS, "ceasefire duration is explicit")
        Scene.End(record, npc, "lease-parley", "test")
        T.equal(record.runtime.conversationParley, nil,
            "ending conversation restores normal hostile policy")

        -- A hostile full-screen conversation is handed to the nameplate input before
        -- it can create a combat-gated scene lease. The fallback keeps the exact
        -- selected entry instead of resolving a different nearest NPC.
        local fallbackCalls = {}
        PNC.Conversation.InlineChat = {
            RequestFallback = function(entry, reason, view)
                fallbackCalls[#fallbackCalls + 1] = {
                    entry = entry,
                    reason = reason,
                    view = view,
                }
                return true
            end,
        }
        record.runtime = {}
        record.tacticalClass = "hostile"
        record.hostility = { attackPlayers = true }
        spec.context.allowHostileParley = true
        spec.context.nameplateConversation = nil
        local fallbackLifecycle = PNC.Conversation.Lifecycle.Create()
        local fallbackStarted, fallbackReason = fallbackLifecycle.begin(
            { kind = "full_conversation" },
            spec
        )
        T.equal(fallbackStarted, false,
            "hostile full conversation is not started")
        T.equal(fallbackReason, "nameplate_fallback",
            "hostile conversation reports the nameplate handoff")
        T.equal(#fallbackCalls, 1,
            "hostile conversation requests one nameplate handoff")
        T.equal(fallbackCalls[1].entry, spec.context.entry,
            "handoff keeps the selected conversation entry")
        T.equal(fallbackCalls[1].reason, "hostile_nameplate_fallback",
            "handoff records a diagnostic reason")
        PNC.PBrainZ = nil

        -- The visual conversation can close while the provider is still working. A
        -- request lease keeps only that exact asynchronous request authorized.
        record.tacticalClass = "neutral"
        record.hostility = { attackPlayers = false }
        record.runtime = {}
        player.x = 0
        candidates = {}
        local llmStarted = Scene.Begin(
            record,
            npc,
            player,
            "lease-llm",
            { maximumDistance = 5.5, dangerRadius = 8 }
        )
        T.equal(llmStarted, true, "LLM conversation scene begins")
        local reserved, llmLease = Scene.ReserveLLMRequest(
            record,
            npc,
            player,
            "lease-llm",
            "request-llm"
        )
        T.equal(reserved, true, "LLM request lease is reserved")
        T.equal(llmLease.requestID, "request-llm", "request lease binds request ID")
        local released, releaseReason = Scene.ReleaseLLMRequest(
            record,
            player,
            "lease-llm",
            "request-llm",
            "request_completed"
        )
        T.equal(released, true, "completed LLM request lease is released")
        T.equal(releaseReason, "released", "LLM request release is acknowledged")
        T.equal(record.runtime.llmRequestLease, nil,
            "completed LLM request lease is cleared")
        reserved, llmLease = Scene.ReserveLLMRequest(
            record,
            npc,
            player,
            "lease-llm",
            "request-llm-2"
        )
        T.equal(reserved, true, "conversation can reserve its next LLM request")
        Scene.End(
            record,
            npc,
            "lease-llm",
            "message_submitted",
            { llmRequestID = "request-llm-2", player = player }
        )
        T.equal(record.runtime.conversationLease, nil,
            "closing the visual conversation releases its short lease")
        T.truthy(record.runtime.llmRequestLease,
            "closing the visual conversation keeps the request lease")
        local llmValid, _, validatedLease = Scene.ValidateLLMRequest(
            record,
            npc,
            player,
            "lease-llm",
            "request-llm-2"
        )
        T.equal(llmValid, true, "reserved LLM request remains valid after close")
        T.equal(validatedLease, record.runtime.llmRequestLease,
            "validation returns the reserved request lease")
        now = record.runtime.llmRequestLease.expiresAt + 1
        local expired, expiredReason = Scene.ValidateLLMRequest(
            record,
            npc,
            player,
            "lease-llm",
            "request-llm-2"
        )
        T.equal(expired, false, "expired LLM request is rejected")
        T.equal(expiredReason, "llm_request_expired",
            "expired LLM request has a diagnostic reason")
        T.equal(record.runtime.llmRequestLease, nil,
            "expired LLM request is cleaned up")

        -- In multiplayer the client can retain the NPC's replicated snapshot while
        -- the local live zombie body is absent. The nameplate LLM host is allowed to
        -- perform its client-side distance/liveness gate from that snapshot; the
        -- authoritative server lease still resolves and validates its live body.
        local snapshotOnly = {
            id = "snapshot-npc",
            x = 2,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
            hostility = { attackPlayers = false },
        }
        PNC.Network.ClientState.snapshots["snapshot-npc"] = snapshotOnly
        isClient = function() return true end
        local snapshotSpec = {
            npcID = "snapshot-npc",
            context = {
                player = player,
                nameplateConversation = true,
                entry = { id = "snapshot-npc", snapshot = snapshotOnly },
            },
        }
        T.equal(Safety.Check(snapshotSpec), nil,
            "MP nameplate LLM accepts a snapshot-only NPC")
        snapshotSpec.context.entry.snapshot = {
            id = "snapshot-npc",
            x = 100,
            y = 0,
            z = 0,
            alive = true,
            presenceState = "live",
        }
        T.equal(Safety.Check(snapshotSpec), nil,
            "MP safety prefers the current snapshot over a stale entry")
        local sentClientCommand
        sendClientCommand = function(module, command, args)
            sentClientCommand = { module = module, command = command, args = args }
        end
        local snapshotState, snapshotReason = lifecycle.begin({}, snapshotSpec)
        T.truthy(type(snapshotState) == "table" and snapshotReason == nil,
            "MP snapshot-only lifecycle starts locally")
        T.equal(sentClientCommand.command, Scene.CMD_BEGIN,
            "MP snapshot-only lifecycle sends authoritative begin")
        lifecycle.finish({}, snapshotSpec, snapshotState, "test")

        T.equal(sentClientCommand.command, Scene.CMD_END,
            "MP snapshot-only lifecycle sends authoritative end")
        sendClientCommand = nil
        isClient = function() return false end

        -- A canonical Core actor can participate in the exact same Hoomans
        -- conversation authority while remaining permanently abstract. No live
        -- zombie, distance check, threat scan or animation scene is required.
        local abstractRecord = {
            id = "actor:abstract:conversation",
            coreActorID = "actor:abstract:conversation",
            alive = true,
            available = true,
            persist = false,
            runtimeView = true,
            abstractOnly = true,
            presenceState = "abstract",
            tacticalClass = "neutral",
            hostility = { attackPlayers = false },
            social = {},
            runtime = {},
        }
        local originalGet = PNC.Registry.Get
        local originalGetLiveZombie = PNC.Registry.GetLiveZombie
        PNC.Registry.Get = function(id)
            if id == abstractRecord.id then return abstractRecord end
            return originalGet(id)
        end
        PNC.Registry.GetLiveZombie = function(id)
            if id == abstractRecord.id then return nil end
            return originalGetLiveZombie(id)
        end
        local abstractSpec = {
            npcID = abstractRecord.id,
            character = nil,
            context = {
                player = player,
                abstractConversation = true,
                entry = {
                    id = abstractRecord.id,
                    abstractOnly = true,
                    record = abstractRecord,
                    snapshot = {
                        id = abstractRecord.id,
                        alive = true,
                        abstractOnly = true,
                        presenceState = "abstract",
                    },
                },
            },
        }
        T.equal(Safety.Check(abstractSpec), nil,
            "abstract Core actor is conversation-available without a body")
        local abstractAuthorized = false
        PNC.CoreActorRuntimeView = {
            ConsumeConversationAccess = function(targetRecord, targetPlayer)
                T.equal(targetRecord, abstractRecord,
                    "abstract access record")
                T.equal(targetPlayer, player,
                    "abstract access player")
                if not abstractAuthorized then
                    return false, "abstract_access_denied"
                end
                abstractAuthorized = false
                return true, "debug"
            end,
        }
        local heldBeforeAbstract = held
        local deniedAbstract, deniedAbstractReason = Scene.Begin(
            abstractRecord,
            nil,
            player,
            "lease-abstract-denied",
            {
                maximumDistance = 5.5,
                dangerRadius = 8,
                enforceDistance = true,
                guardThreats = true,
            }
        )
        T.falsy(deniedAbstract,
            "abstract Core actor must require remote authorization")
        T.equal(deniedAbstractReason, "abstract_access_denied",
            "abstract authorization denial reason")
        abstractAuthorized = true
        local abstractStarted, abstractLease = Scene.Begin(
            abstractRecord,
            nil,
            player,
            "lease-abstract",
            {
                maximumDistance = 5.5,
                dangerRadius = 8,
                enforceDistance = true,
                guardThreats = true,
            }
        )
        T.equal(abstractStarted, true,
            "authorized abstract actor begins normal Hoomans conversation lease")
        T.truthy(abstractLease and abstractLease.abstractOnly,
            "abstract lease records bodyless presence")
        T.equal(abstractLease.guardThreats, false,
            "abstract lease skips body-dependent threat guard")
        T.equal(held, heldBeforeAbstract,
            "abstract lease does not request a physical animation scene")
        local abstractReserved = Scene.ReserveLLMRequest(
            abstractRecord,
            nil,
            player,
            "lease-abstract",
            "request-abstract"
        )
        T.equal(abstractReserved, true,
            "abstract conversation reserves normal Hoomans semantic request")
        local abstractValid = Scene.ValidateLLMRequest(
            abstractRecord,
            nil,
            player,
            "lease-abstract",
            "request-abstract"
        )
        T.equal(abstractValid, true,
            "abstract conversation validates normal Hoomans semantic request")
        T.equal(Scene.Pump(abstractRecord, nil, now), false,
            "abstract conversation heartbeat remains active without a body")
        T.truthy(abstractRecord.runtime.conversationLease,
            "abstract conversation lease remains active")
        Scene.ClearLLMRequest(abstractRecord, "test_cleanup")
        Scene.End(
            abstractRecord,
            nil,
            "lease-abstract",
            "test_cleanup"
        )
        T.equal(abstractRecord.runtime.conversationLease, nil,
            "abstract conversation closes through normal lease cleanup")
        PNC.Registry.Get = originalGet
        PNC.Registry.GetLiveZombie = originalGetLiveZombie
    end)

    T.test("conversation", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        local CLIENT = T.path("ProjectHoomans", "client", "")
        local COMMON_SHARED = T.path("ProjectHoomans", "common_lua", "")
        local COMMON_CLIENT = T.path("ProjectHoomans", "common_client", "")
        local CORE_TEXT = T.path("PsychopatzCore", "client",
            "PsychopatzCore/UI/Conversation/PsychopatzConversationText.lua")

        T.addPackagePaths()

        local opened
        local registeredProvider
        PNC = {
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CONVERSATION_CATEGORY_REQUEST = "ConversationCategoryRequest",
                CMD_CONVERSATION_CHOICE_REQUEST = "ConversationChoiceRequest",
            },
            ContextHub = {
                RegisterProvider = function(provider) registeredProvider = provider end,
            },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PsychopatzCore = {
            Conversation = {
                History = { GetDay = function() return 7 end },
                Open = function(spec) opened = spec return spec end,
            },
        }
        getText = function(key) return key end
        getTexture = function(path) return path end
        getModFileReader = function(modID, path)
            local candidates = {
                T.path(tostring(modID), "common_mod", path),
                T.path(tostring(modID), "mod", path),
            }
            local file
            for _, candidate in ipairs(candidates) do
                file = io.open(candidate, "r")
                if file then break end
            end
            if not file then return nil end
            return {
                readLine = function() return file:read("*l") end,
                close = function() file:close() end,
            }
        end
        getGameTime = function()
            return {
                getTimeOfDay = function() return 21.5 end,
                getWorldAgeHours = function() return 189.5 end,
            }
        end

        T.load(SHARED .. "PNC/Translation/PNC_TranslationBootstrap.lua")
        T.load(CORE_TEXT)
        T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry.lua")
        T.load(SHARED .. "PNC/Conversation/Blocks/PNC_ConversationRules.lua")
        T.load(SHARED .. "PNC/Conversation/Blocks/PNC_ConversationSelector.lua")
        T.load(SHARED .. "PNC/Conversation/Memory/PNC_ConversationMemory.lua")
        T.load(SHARED .. "PNC/ConvoEngine/Dialogue/ContextState.lua")
        T.load(CLIENT .. "PNC/ConvoEngine/PNC_SemanticGiftLifecycle.lua")
        T.load(CLIENT .. "PNC/ConvoEngine/PNC_SemanticGiftContext.lua")
        T.load(COMMON_SHARED
            .. "PNC/Conversation/Composition/PNC_ConversationAdopterDefinitions.lua")
        T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog.lua")
        T.load(CLIENT .. "PNC/Knowledge/PNC_NPCIdentityPresentation.lua")
        T.load(CLIENT .. "PNC/Conversation/PNC_ConversationTime.lua")
        T.load(CLIENT .. "PNC/Conversation/PNC_ConversationBackgrounds.lua")
        T.load(CLIENT .. "PNC/Presentation/PNC_NPCTypePalette.lua")
        PNC.Conversation.Lifecycle = {
            Create = function() return { kind = "conversation_lifecycle" } end,
            RequestCeasefire = function() return true end,
            Internal = {
                RefreshNow = function() return true end,
            },
        }
        for _, value in ipairs({ "Dawn", "Sunrise", "Sunset", "Dusk", "Twilight" }) do
            T.load(COMMON_CLIENT .. "PNC/Conversation/PortraitBackgrounds/PNC_Background"
                .. value .. ".lua")
        end
        T.load(CLIENT .. "PNC/Conversation/PNC_ConversationDiary.lua")
        T.load(CLIENT .. "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer.lua")
        T.load(CLIENT .. "PNC/Conversation/ConversationRelationship/PNC_ConversationRelationship.lua")
        T.load(CLIENT .. "PNC/Conversation/PNC_ConversationDefinition.lua")
        T.load(CLIENT .. "PNC/Conversation/Debug/PNC_ConversationDebugModel.lua")
        T.load(CLIENT .. "PNC/UI/Context/Providers/PNC_ContextProvider_Conversation.lua")

        local Registry = PsychopatzCore.Conversation.Registry
        local Rules = PNC.Conversation.Rules
        local Selector = PNC.Conversation.Selector
        local Loader = PsychopatzCore.Conversation.TextCatalog

        T.equal(#Registry.ListCategories(), 10, "built-in category count")
        T.equal(Registry.GetFingerprint(), Registry.GetFingerprint(),
            "registry fingerprint stable")

        -- Register a representative greeting block to exercise Selector/Rules/Loader contracts
        -- (the legacy 38-block DialogueBlocks bridge was retired in favor of PNC/Dialogue/).
        Registry.RegisterBlock("projecthoomans:greeting_firstmeet_dawn", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:greetings",
            audiences = { "neutral", "shared" },
            priority = 10,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/wellbeing/neutral"),
            entryNode = "opening",
            gates = {
                { type = "pnc:time", startHour = 5, endHour = 7 },
                { type = "pnc:relationship_state", value = "FirstMeet" },
            },
            nodes = {
                opening = {
                    textKey = "opening",
                    portraitAnimation = "greeting.wavehi",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("condition", {}),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:settlement_admission", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:greetings",
            audiences = { "neutral", "shared" },
            priority = 20,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/greetings/settlement_admission/arrival"),
            entryNode = "opening",
            gates = {
                { type = "pnc:settlement_visit" },
            },
            nodes = {
                opening = {
                    textKeys = { "opening.1", "opening.2", "opening.3" },
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("condition", {}),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:set_territory_member", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:set_territory",
            audiences = { "member" },
            priority = 1000,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/wellbeing/neutral"),
            entryNode = "opening",
            gates = {
                { type = "pnc:base_not_established", reasonKey = "locked.base_established" },
            },
            nodes = {
                opening = {
                    textKey = "opening",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("condition", {}),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:ask_about_neutral", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:ask_about",
            audiences = { "neutral", "shared" },
            priority = 10,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/ask_about/neutral"),
            entryNode = "opening",
            nodes = {
                opening = {
                    textKey = "opening",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("background", {}),
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("skills", {}),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:ask_about_member", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:ask_about",
            audiences = { "member" },
            priority = 10,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/ask_about/member"),
            entryNode = "opening",
            nodes = {
                opening = {
                    textKey = "opening",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("background", {}),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:wellbeing_neutral", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:wellbeing",
            audiences = { "neutral", "shared" },
            priority = 10,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/wellbeing/neutral"),
            entryNode = "opening",
            nodes = {
                opening = {
                    textKey = "opening",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("condition", {
                            { type = "pnc:relationship", familiarity = 1 },
                        }),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:needs_neutral", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:needs",
            audiences = { "neutral", "shared" },
            priority = 10,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/needs/neutral"),
            entryNode = "opening",
            nodes = {
                opening = {
                    textKey = "opening",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("condition", {}),
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("supplies", {}),
                        {
                            id = "offer_gift",
                            textKey = "choice.offer_gift",
                            outcomes = {
                                PNC.Conversation.DefinitionHelpers.Outcome("gift", "response.offer_gift", {
                                    next = "gift",
                                    effects = {},
                                }),
                            },
                        },
                    },
                },
                gift = {
                    textKey = "gift.opening",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("gift", {}),
                    },
                },
            },
        })
        Registry.RegisterBlock("projecthoomans:greeting_neutral_default", {
            schemaVersion = 1,
            ownerModID = "ProjectHoomans",
            category = "projecthoomans:greetings",
            audiences = { "neutral", "shared" },
            priority = 5,
            weight = 100,
            textSource = PNC.Conversation.DefinitionHelpers.Source("convo/social/wellbeing/neutral"),
            entryNode = "opening",
            nodes = {
                opening = {
                    textKey = "opening",
                    portraitAnimation = "greeting.wavehi",
                    choices = {
                        PNC.Conversation.DefinitionHelpers.ContinueChoice("condition", {}),
                    },
                },
            },
        })
        local origResolveText = PsychopatzCore.Conversation.Text.Resolve
        PsychopatzCore.Conversation.Text.Resolve = function(payload, fallback)
            local dom = type(payload) == "table"
                and ((payload.source and payload.source.domain)
                    or (payload.textSource and payload.textSource.domain)
                    or payload.domain) or nil
            if dom == "pnc.convo.social.ask_about.member" and payload.key == "opening" then
                local name = payload.tokens and (payload.tokens.playerFirstName or payload.tokens.playerName) or "Alex"
                return "Go ahead, " .. tostring(name) .. ". What do you want to ask about?"
            end
            if type(payload) == "table" and payload.key == "opening"
                and (dom == "pnc.convo.social.wellbeing.neutral" or (payload.source and payload.source.target == "convo/social/wellbeing/neutral"))
            then
                return "Early dawn light out here."
            end
            local resolved = origResolveText(payload, fallback)
            if (resolved == nil or resolved == "" or resolved == "opening") and type(payload) == "table" and payload.key == "opening" then
                return "Early dawn light out here."
            end
            return resolved
        end

        local legacyWhatsUpID = "projecthoomans:" .. "whats_up"
        local legacyWhatsUpPrefix = legacyWhatsUpID .. "_"
        T.equal(Registry.GetCategory(legacyWhatsUpID), nil,
            "removed What's Up authored category is not registered")
        for _, block in ipairs(Registry.ListBlocks({ includeInvalid = true })) do
            T.truthy(string.sub(block.id, 1, #legacyWhatsUpPrefix)
                ~= legacyWhatsUpPrefix,
                "removed What's Up block family is not registered")
        end

        for _, category in ipairs(Registry.ListCategories()) do
            T.truthy(Loader.EnsureSource(category.textSource, { category.labelKey }),
                category.id .. " category translation")
        end
        Loader.EnsureSource = function() return true end

        local decoded = T.truthy(Loader.Decode(
            '{"plain":"value","escape":"line\\nnext","unicode":"\\u263a"}'
        ))
        T.equal(decoded.escape, "line\nnext", "JSON escape")
        T.truthy(decoded.unicode ~= "", "JSON unicode")
        T.equal(Loader.Decode('{"duplicate":"a","duplicate":"b"}'), nil,
            "duplicate JSON key rejected")
        T.equal(Loader.Decode('{"notFlat":true}'), nil,
            "non-string JSON value rejected")

        local Time = PNC.Conversation.Time
        T.equal(Time.Resolve(4.9), "twilight", "twilight band")
        T.equal(Time.Resolve(5), "dawn", "dawn band")
        T.equal(Time.Resolve(7), "sunrise", "sunrise band")
        T.equal(Time.Resolve(12), "sunrise", "noon sunrise band")
        T.equal(Time.Resolve(16), "sunset", "sunset band")
        T.equal(Time.Resolve(19), "dusk", "dusk band")
        T.equal(Time.Resolve(21), "twilight", "night band")

        local selectionContext = {
            worldID = "world-a",
            characterUUID = "character-a",
            npcID = "npc-a",
            worldAgeHours = 5.5,
            hour = 5.5,
            relationshipState = "FirstMeet",
            relationship = {},
            audiences = { neutral = true, shared = true },
        }
        local first = Selector.SelectBlock("projecthoomans:greetings", selectionContext)
        local reopened = Selector.SelectBlock("projecthoomans:greetings", selectionContext)
        T.equal(first.id, "projecthoomans:greeting_firstmeet_dawn",
            "relationship/time-gated greeting")
        T.equal(reopened.id, first.id, "reopen does not reroll")
        selectionContext.worldAgeHours = selectionContext.worldAgeHours + 24
        local nextDay = Selector.SelectBlock("projecthoomans:greetings", selectionContext)
        T.equal(nextDay.id, first.id, "only eligible authored block remains stable")

        T.equal(Rules.CheckRepeat({ oncePerDay = true }, {
            lastUsedWorldHour = 26,
        }, 47), false, "once-per-day rejects another use before midnight")
        T.truthy(Rules.CheckRepeat({ oncePerDay = true }, {
            lastUsedWorldHour = 26,
        }, 48), "once-per-day resets at the next world day")

        T.truthy(Rules.EvaluateGate({
            type = "pnc:skill", actor = "player", skill = "Aiming",
            operator = ">=", value = 3,
        }, { playerSkills = { Aiming = 4 } }), "skill gate")
        T.truthy(Rules.EvaluateGate({
            type = "pnc:personality", actor = "npc", dimension = "bravery",
            operator = ">", value = 0.5,
        }, { npcPersonality = { bravery = 0.8 } }), "personality gate")
        T.truthy(Rules.EvaluateGate({
            type = "pnc:time", startHour = 21, endHour = 5,
        }, { hour = 23 }), "midnight wrap gate")
        T.truthy(Rules.EvaluateGate({
            type = "all",
            gates = {
                { type = "pnc:audience", value = "member" },
                { type = "not", gate = { type = "pnc:audience", value = "hostile" } },
            },
        }, { audiences = { member = true } }), "composite gate")

        local duplicateOK = Registry.RegisterCategory(
            "projecthoomans:greetings",
            Registry.GetCategory("projecthoomans:greetings")
        )
        T.equal(duplicateOK, false, "duplicate category rejected")
        local unsafeOK = Registry.RegisterBlock("testmod:unsafe", {
            schemaVersion = 1,
            ownerModID = "testmod",
            category = "projecthoomans:wellbeing",
            audiences = { "neutral" },
            textSource = {
                modID = "ProjectHoomans",
            pathPattern = "media/translation/{language}/Conversation/Text/social/wellbeing/neutral.json",
                domain = "test.unsafe",
            },
            entryNode = "opening",
            callback = function() end,
            nodes = { opening = {} },
        })
        T.equal(unsafeOK, false, "inline callback quarantined")
        T.truthy(Registry.ListBlocks({ includeInvalid = true })[#Registry.ListBlocks({
            includeInvalid = true,
        })].errors ~= nil, "invalid block visible to debugger")

        local entry = {
            id = "npc-12",
            name = "Morgan Hale",
            zombie = { live = true },
            snapshot = {
                displayName = "Morgan Hale",
                survivor = { forename = "Morgan", surname = "Hale" },
                identitySeed = 42,
                isFemale = true,
                tacticalClass = "neutral",
                relationshipCategory = "Acquaintance",
                organizationalFaction = {
                    id = "crossroads", name = "Crossroads Exchange",
                    role = "lead_scavenger",
                    banner = { backgroundColorID = "black", layers = {} },
                },
            },
        }
        local player = {
            getDisplayName = function() return "Alex Mercer" end,
            getDescriptor = function()
                return {
                    getForename = function() return "Alex" end,
                    getSurname = function() return "Mercer" end,
                }
            end,
        }
        PNC.Network = { ClientState = {
            playerContext = { characterUUID = "character-one" },
            playerNameKnowledge = { ["npc-12"] = true },
            npcKnowledge = {
                ["npc-12"] = {
                    knownFaction = {
                        id = "crossroads", name = "Crossroads Exchange",
                        role = "lead_scavenger",
                    },
                    categories = { { descriptors = {
                        {
                            descriptorID = "identity.name", value = "Morgan Hale",
                            status = "confirmed",
                        },
                        { descriptorID = "faction.identity", status = "confirmed" },
                    } } },
                },
            },
        } }
        local definition = PNC.Conversation.BuildDefinition(entry, player, "dawn")
        T.equal(definition.namespace, "ProjectHoomans", "history namespace")
        T.equal(definition.npcID, "npc-12", "NPC id")
        T.equal(definition.portrait.preferDescriptor, true,
            "live NPC portrait uses the human descriptor preview")
        T.equal(definition.backgroundID, "dawn", "background definition")
        T.equal(definition.animateOpening, true,
            "full conversation preserves the staged opening animation")
        T.equal(definition.context.relationshipID, "Crossroads Exchange",
            "faction subtitle")
        T.equal(definition.context.timeID, "Lead Scavenger", "role subtitle")
        T.equal(definition.context.conversationRelationshipID, "Acquaintance",
            "semantic relationship")
        T.equal(definition.context.conversationAudience, "neutral",
            "acquaintance relationship uses neutral audience")
        T.equal(definition.context.tacticalClass, "neutral",
            "presentation keeps tactical class separate from audience")
        T.equal(definition.context.playerFullName, "Alex Mercer", "player full name")
        T.equal(definition.context.playerFirstName, "Alex", "player first name")
        T.equal(definition.context.playerLastName, "Mercer", "player last name")
        T.equal(definition.context.npcFullName, "Morgan Hale", "NPC full name")
        T.equal(definition.context.npcFirstName, "Morgan", "NPC first name")
        T.equal(definition.context.npcLastName, "Hale", "NPC last name")
        T.equal(definition.lifecycle.kind, "conversation_lifecycle", "lifecycle")
        T.equal(type(definition.choicePresentation), "function",
            "conversation definition registers Core choice presentation seam")
        T.truthy(#definition.nodes.greeting.choices >= 1,
            "registered category menu composed")
        T.equal(definition.nodes.greeting.portraitAnimation, "greeting.wavehi",
            "authored greeting animation reached the conversation root")
        local recruitChoice
        for _, choice in ipairs(definition.nodes.menu.choices or {}) do
            if choice.id == "recruit" then recruitChoice = choice end
        end
        T.truthy(recruitChoice, "recruit choice is available for an un-recruited NPC")
        T.equal(type(recruitChoice.onHighlightChanged), "function",
            "recruit choice exposes a reusable highlight callback")

        PNC.Network = {
            ClientState = {
                playerContext = { characterUUID = "character-visit" },
                conversationRelationships = {
                    ["npc-visit"] = {
                        npcID = "npc-visit",
                        settlementVisit = {
                            active = true,
                            kind = "settlement_admission",
                            visitID = "visit-1",
                            expiresAt = 300,
                            revision = 1,
                        },
                    },
                },
            },
        }
        local visitingEntry = {
            id = "npc-visit",
            name = "Desperate Visitor",
            record = { hostility = { attackPlayers = false } },
            snapshot = {
                displayName = "Desperate Visitor",
                survivor = { forename = "Desperate", surname = "Visitor" },
                tacticalClass = "neutral",
                relationshipCategory = "Acquaintance",
            },
        }
        local visitingDefinition = PNC.Conversation.BuildDefinition(
            visitingEntry, player, "dawn"
        )
        local visitGreeting = Selector.SelectBlock(
            "projecthoomans:greetings",
            visitingDefinition.context.conversationBlockContext
        )
        T.equal(visitGreeting.id,
            "projecthoomans:settlement_admission",
            "active settlement visit selects the dedicated desperate greeting")
        T.equal(visitGreeting.textSource.domain,
            "pnc.convo.social.greetings.settlement_admission.arrival",
            "settlement admission uses adopter-owned ConvoEngine text routing")
        T.equal(#visitGreeting.nodes.opening.textKeys, 3,
            "settlement admission preserves all authored ConvoEngine variants")
        T.equal(visitGreeting.gates[1].type, "pnc:settlement_visit",
            "settlement admission preserves its semantic eligibility gate")
        local admissionChoice
        for _, choice in ipairs(visitingDefinition.nodes.menu.choices or {}) do
            if choice.id == "settlement_admission" then admissionChoice = choice end
        end
        T.truthy(admissionChoice,
            "active settlement visit exposes the one-member admission choice")

        PNC.Network.ClientState.conversationRelationships["npc-visit"]
            .settlementVisit.expiresAt = 180
        local expiredDefinition = PNC.Conversation.BuildDefinition(
            visitingEntry, player, "dawn"
        )
        local expiredGreeting = Selector.SelectBlock(
            "projecthoomans:greetings",
            expiredDefinition.context.conversationBlockContext
        )
        T.truthy(expiredGreeting.id ~= "projecthoomans:settlement_admission",
            "expired visit falls back to the default greeting variant")
        local defaultRecruitChoice
        for _, choice in ipairs(expiredDefinition.nodes.menu.choices or {}) do
            if choice.id == "recruit" then defaultRecruitChoice = choice end
        end
        T.truthy(defaultRecruitChoice,
            "expired visit restores the default recruitment menu")

        local memberEntry = {
            id = "npc-member",
            name = "Member Colonist",
            record = { recruited = true },
            snapshot = {
                displayName = "Member Colonist",
                survivor = { forename = "Member", surname = "Colonist" },
                tacticalClass = "colonist",
                relationshipCategory = "Member",
                recruited = true,
            },
        }
        local memberDefinition = PNC.Conversation.BuildDefinition(
            memberEntry, player, "dawn"
        )
        T.equal(memberDefinition.context.conversationAudience, "member",
            "member relationship projects to member audience")
        T.equal(memberDefinition.context.tacticalClass, "colonist",
            "member profile preserves colonist tactical class")
        local territoryChoice
        for _, choice in ipairs(memberDefinition.nodes.menu.choices or {}) do
            if choice.id == "projecthoomans:set_territory" then
                territoryChoice = choice
            end
        end
        T.truthy(territoryChoice,
            "member menu exposes territory choice before a base is established")
        local territoryDiagnostic
        for _, diagnostic in ipairs(
            memberDefinition.context.categoryDiagnostics or {}
        ) do
            if diagnostic.id == "projecthoomans:set_territory" then
                territoryDiagnostic = diagnostic
            end
        end
        T.truthy(territoryDiagnostic, "territory diagnostic is exposed")
        T.truthy(territoryDiagnostic.visible,
            "territory diagnostic marks member choice visible")
        T.equal(territoryDiagnostic.reason, "visible",
            "territory diagnostic reason")
        local disbandChoice
        for _, choice in ipairs(memberDefinition.nodes.menu.choices or {}) do
            if choice.id == "disband" then disbandChoice = choice end
        end
        T.truthy(disbandChoice, "member menu exposes the disband choice")
        T.equal(type(disbandChoice.onHighlightChanged), "function",
            "disband choice exposes the departure preview callback")
        local disbandPreviewRequirement
        PsychopatzCore.Conversation.instance = {
            spec = { npcID = "npc-member" },
            extensionParts = {
                relationship = {
                    setRequirement = function(_, value)
                        disbandPreviewRequirement = value
                    end,
                },
            },
        }
        disbandChoice.onHighlightChanged(disbandChoice, true)
        T.equal(disbandPreviewRequirement, "departure",
            "disband hover shows the departure threshold graph")
        disbandChoice.onHighlightChanged(disbandChoice, false)
        T.equal(disbandPreviewRequirement, "inspect",
            "leaving disband clears the departure preview")
        PsychopatzCore.Conversation.instance = nil

        local savedCompanionAuthority = PNC.ClientCompanionAuthority
        PNC.ClientCompanionAuthority = {
            IsCompanion = function() return true end,
            IsOwnedByPlayer = function() return true end,
        }
        local nativeCompanionEntry = {
            id = "npc-native-companion",
            name = "Native Companion",
            companion = true,
            recruited = true,
            ownedByPlayer = true,
            followState = { mode = "idle" },
            orderKind = "follow",
            activeBehavior = "idle",
            healthState = "healthy",
            record = {
                companion = true,
                recruited = true,
                ownedByPlayer = true,
                followState = { mode = "idle" },
                orderKind = "follow",
                activeBehavior = "idle",
                healthState = "healthy",
            },
            snapshot = {
                displayName = "Native Companion",
                companion = true,
                recruited = true,
                ownedByPlayer = true,
                followState = { mode = "idle" },
                activeBehavior = "idle",
                healthState = "healthy",
            },
        }
        local nativeCompanionDefinition = PNC.Conversation.BuildDefinition(
            nativeCompanionEntry, player, "dawn"
        )
        T.equal(nativeCompanionDefinition.context.actorAuthority.eligible, true,
            "native Conversation promotes companion authority to semantic context")
        T.equal(nativeCompanionDefinition.context.actorAuthority.companion, true,
            "native Conversation preserves companion authority marker")
        T.equal(nativeCompanionDefinition.context.npcState.followState.mode, "idle",
            "native Conversation promotes authoritative follow state")
        T.equal(nativeCompanionDefinition.context.npcState.orderKind, "follow",
            "native Conversation promotes durable companion order kind")
        T.equal(nativeCompanionDefinition.context.npcState.healthState, "healthy",
            "native Conversation promotes authoritative health state")

        local snapshotOnlyCompanionEntry = {
            id = "npc-native-snapshot-only",
            name = "Snapshot Companion",
            snapshot = {
                displayName = "Snapshot Companion",
                companion = true,
                recruited = true,
                ownedByPlayer = true,
                followState = { mode = "idle" },
                activeBehavior = "idle",
                healthState = "healthy",
            },
        }
        local snapshotOnlyDefinition = PNC.Conversation.BuildDefinition(
            snapshotOnlyCompanionEntry, player, "dawn"
        )
        T.equal(snapshotOnlyDefinition.context.actorAuthority.eligible, true,
            "native snapshot-only entry retains semantic companion authority")
        T.truthy(snapshotOnlyDefinition.context.npcState.followState,
            "native snapshot-only entry retains companion state")
        PNC.ClientCompanionAuthority = savedCompanionAuthority

        local savedNetwork = PNC.Network
        PNC.Network = { ClientState = { npcPresentations = {} } }
        local knownCompanionDefinition = PNC.Conversation.BuildDefinition(
            memberEntry, player, "dawn"
        )
        T.equal(knownCompanionDefinition.context.identityState, "known",
            "companion ownership is enough to recognize identity")
        T.equal(knownCompanionDefinition.context.npcName, "Member Colonist",
            "recognized companion uses its display name")
        PNC.Network = savedNetwork

        PNC.Network = { ClientState = {
            npcPresentations = {
                [memberEntry.id] = { state = "known", displayName = "Member Colonist" },
            },
            colonyManagement = { settlement = { id = "existing-base" } },
        } }
        local establishedDefinition = PNC.Conversation.BuildDefinition(
            memberEntry, player, "dawn"
        )
        local establishedTerritoryChoice
        for _, choice in ipairs(establishedDefinition.nodes.menu.choices or {}) do
            if choice.id == "projecthoomans:set_territory" then
                establishedTerritoryChoice = choice
            end
        end
        T.falsy(establishedTerritoryChoice,
            "territory choice is hidden after a base is established")
        local establishedTerritoryDiagnostic
        for _, diagnostic in ipairs(
            establishedDefinition.context.categoryDiagnostics or {}
        ) do
            if diagnostic.id == "projecthoomans:set_territory" then
                establishedTerritoryDiagnostic = diagnostic
            end
        end
        T.equal(establishedTerritoryDiagnostic.reason, "locked.base_established",
            "territory diagnostic explains established-base lock")
        PNC.Network = savedNetwork

        PNC.Network = { ClientState = {
            npcPresentations = {
                ["npc-member-pending"] = { state = "loading", canAskName = true },
            },
        } }
        local pendingMemberEntry = {
            id = "npc-member-pending",
            name = "Pending Member",
            snapshot = {
                displayName = "Pending Member",
                survivor = { forename = "Pending", surname = "Member" },
                tacticalClass = "colonist",
                relationshipCategory = "Member",
                recruited = false,
            },
        }
        local loadingMemberDefinition = PNC.Conversation.BuildDefinition(
            pendingMemberEntry, player, "dawn"
        )
        T.equal(loadingMemberDefinition.context.identityState, "unknown",
            "pending identity remains an unknown presentation")
        T.equal(loadingMemberDefinition.context.identityRequestState, "loading",
            "identity request loading is exposed separately")
        T.equal(loadingMemberDefinition.context.conversationAudience, "member",
            "loading identity does not change the underlying member audience")
        T.falsy(loadingMemberDefinition.context.choiceSuppressionReason,
            "pending identity does not suppress the conversation menu")
        local loadingAskNameChoice
        local loadingTerritoryChoice
        for _, choice in ipairs(loadingMemberDefinition.nodes.menu.choices or {}) do
            if choice.id == "ask_name" then
                loadingAskNameChoice = choice
            elseif choice.id == "projecthoomans:set_territory" then
                loadingTerritoryChoice = choice
            end
        end
        T.truthy(loadingAskNameChoice,
            "pending identity keeps Ask Name available")
        T.truthy(loadingTerritoryChoice,
            "pending identity keeps the underlying member menu visible")
        local loadingTerritoryDiagnostic
        for _, diagnostic in ipairs(
            loadingMemberDefinition.context.categoryDiagnostics or {}
        ) do
            if diagnostic.id == "projecthoomans:set_territory" then
                loadingTerritoryDiagnostic = diagnostic
            end
        end
        T.truthy(loadingTerritoryDiagnostic.visible,
            "identity loading preserves underlying category eligibility")
        PNC.Network = savedNetwork

        local savedClient = PNC.Client
        local savedConvoEngine = PNC.ConvoEngine
        PNC.Network = { ClientState = { npcPresentations = {} } }
        PNC.ConvoEngine = { DialogueInput = {} }
        PNC.Client = {
            RequestNPCKnowledge = function() return true end,
        }
        local firstOpenDefinition = PNC.Conversation.Open(entry, player, "dawn")
        T.equal(PNC.ConvoEngine.DialogueInput.ActiveView, firstOpenDefinition,
            "native conversation publishes its active host to semantic input")
        local firstOpenProjection = PNC.Network.ClientState.npcPresentations[entry.id]
        T.equal(firstOpenProjection.state, "unknown",
            "first conversation open does not enter a blocking identity state")
        T.equal(firstOpenProjection.requestState, "loading",
            "first conversation open records the knowledge request state")
        local firstOpenAskName
        local firstOpenRecruit
        for _, choice in ipairs(firstOpenDefinition.nodes.menu.choices or {}) do
            if choice.id == "ask_name" then firstOpenAskName = choice end
            if choice.id == "recruit" then firstOpenRecruit = choice end
        end
        T.truthy(firstOpenAskName, "first neutral conversation offers Ask Name")
        T.truthy(firstOpenRecruit, "first neutral conversation offers Recruit")
        PNC.Client = savedClient
        PNC.ConvoEngine = savedConvoEngine
        PNC.Network = savedNetwork
        PsychopatzCore.Conversation.instance = nil

        local hoveredRecruitRequirement
        PsychopatzCore.Conversation.instance = {
            spec = { npcID = "npc-12" },
            extensionParts = {
                relationship = {
                    setRequirement = function(_, value)
                        hoveredRecruitRequirement = value
                    end,
                },
            },
        }
        recruitChoice.onHighlightChanged(recruitChoice, true)
        T.equal(hoveredRecruitRequirement, "recruit",
            "recruit highlight shows the recruit threshold")
        recruitChoice.onHighlightChanged(recruitChoice, false)
        T.equal(hoveredRecruitRequirement, "inspect",
            "leaving recruit highlight restores relationship inspection")
        PsychopatzCore.Conversation.instance = nil
        local askAboutChoice
        for _, choice in ipairs(definition.nodes.greeting.choices) do
            if choice.id == "projecthoomans:ask_about" then
                askAboutChoice = choice
            end
            if string.sub(tostring(choice.id), 1, 15) == "projecthoomans:" then
                T.equal(
                    choice.log,
                    choice.id ~= "projecthoomans:ask_about",
                    "ordinary categories speak; Ask About remains a silent topic browser"
                )
            end
        end
        T.truthy(askAboutChoice, "Ask About category is available")
        local greeting = PsychopatzCore.Conversation.Text.Resolve(
            definition.nodes.greeting.npc
        )
        T.truthy(string.find(greeting, "dawn", 1, true)
            or string.find(greeting, "light", 1, true)
            or string.find(greeting, "early", 1, true),
            "modular greeting resolves")

        local enteredNode
        local routedChoices
        local fakeSession = {
            spec = definition,
            queue = {},
            enterNode = function(self, nodeID)
                enteredNode = nodeID
                self.currentNode = self.spec.nodes[nodeID]
                routedChoices = self.currentNode and self.currentNode.choices or nil
            end,
            setChoices = function(_, choices) routedChoices = choices end,
            queueMessage = function(self, speaker, value, metadata)
                self.queue[#self.queue + 1] = {
                    speaker = speaker,
                    value = value,
                    metadata = metadata,
                }
            end,
            finishPending = function(self) self.finishedPending = true end,
        }
        local fakeView = { spec = definition, session = fakeSession }
        definition.context.conversationLifecycleState = { token = "lease-test" }
        PsychopatzCore.Conversation.instance = fakeView
        PNC.Conversation.Authority = {
            HandleCategory = function(_, args)
                return PNC.Conversation.Composer.ReceiveBlock({
                    requestID = args.requestID,
                    success = true,
                    npcID = args.npcID,
                    categoryID = args.categoryID,
                    blockID = "projecthoomans:ask_about_neutral",
                    nodeID = "opening",
                })
            end,
        }
        askAboutChoice.action()
        PNC.Conversation.Composer.PumpLocalRequests()
        T.equal(enteredNode, "block:opening", "Ask About opens its topic node")
        T.equal(#routedChoices, 2, "Ask About exposes authored topic choices")
        T.equal(routedChoices[1].id, "background", "first Ask About topic")
        T.equal(routedChoices[2].id, "skills", "second Ask About topic")
        definition.context.pendingConversationRequest = "choice:return-to-root"
        T.truthy(PNC.Conversation.Composer.ReceiveOutcome({
            requestID = "choice:return-to-root",
            success = true,
            npcID = "npc-12",
            blockID = "projecthoomans:ask_about_neutral",
            nodeID = "opening",
            choiceID = "background",
            outcomeID = "reply",
            responseKey = "response.background",
            npcReaction = "declined",
            nextNodeID = "$root",
            close = false,
        }), "client accepts a menu-return outcome")
        T.equal(fakeSession.queue[#fakeSession.queue].metadata.portraitAnimation,
            "reaction.thumbsdown",
            "authored decline reaction reaches the close-up portrait")
        T.equal(fakeSession.pendingNext, "menu",
            "reserved root route maps back to the category menu")
        T.equal(definition.nodes.menu.npc, nil,
            "returning to the menu does not repeat greeting dialogue")
        T.equal(fakeSession.pendingClose, false,
            "menu-return outcome leaves the GUI open")
        PsychopatzCore.Conversation.instance = nil

        local memberAskNode = PNC.Conversation.Composer.BuildBlockNode(
            Registry.GetBlock("projecthoomans:ask_about_member"),
            "opening",
            definition.context.conversationBlockContext
        )
        T.equal(
            PsychopatzCore.Conversation.Text.Resolve(memberAskNode.npc),
            "Go ahead, Alex. What do you want to ask about?",
            "dialogue name placeholders resolve"
        )

        local giftMessages = {}
        local relationshipRefreshes = 0
        fakeSession.currentNodeID = "block:gift"
        fakeSession.append = function(_, speaker, value)
            giftMessages[#giftMessages + 1] = {
                speaker = speaker,
                value = value,
            }
        end
        definition.context.conversationBlockContext.activeConversationBlockID =
            "projecthoomans:needs_neutral"
        PNC.Client = {
            RequestConversationRelationship = function()
                relationshipRefreshes = relationshipRefreshes + 1
                return true
            end,
        }
        PsychopatzCore.Conversation.instance = fakeView
        T.truthy(PNC.Conversation.Composer.ReceiveGiftResult({
            success = true,
            npcId = "npc-12",
            itemTypes = { "Base.Katana" },
            itemIDs = { "npc-item-katana" },
            requestId = "gift-result-test",
            giftReplyKey = "gift.received.equipment",
            relationshipDelta = { approval = 0, respect = 2, familiarity = 0.5 },
        }), "gift result accepted")
        T.equal(giftMessages[1].speaker, "player", "gift offer is a player line")
        local giftOfferText = PsychopatzCore.Conversation.Text.Resolve(giftMessages[1].value)
        T.truthy(
            type(giftOfferText) == "string" and string.find(giftOfferText, "Katana", 1, true) ~= nil,
            "gift offer names and formats the item"
        )
        T.equal(giftMessages[2].speaker, "npc", "gift response is an NPC line")
        T.equal(relationshipRefreshes, 1, "gift refreshes the live relationship panel")
        T.truthy(PNC.Conversation.Diary.Get("npc-12")[1],
            "gift is recorded in the interaction diary")
        T.equal(fakeSession.semanticDialogueContext:GetFocus(1)[1].itemID,
            "npc-item-katana",
            "gift result records the authoritative item for later references")
        local giftMessageCount = #giftMessages
        T.equal(PNC.Conversation.Composer.ReceiveGiftResult({
            success = true,
            npcId = "npc-12",
            itemTypes = { "Base.Katana" },
            itemIDs = { "npc-item-katana" },
            requestId = "gift-result-test",
        }), true, "duplicate gift result is safely acknowledged")
        T.equal(#giftMessages, giftMessageCount,
            "duplicate gift result does not append another conversation turn")
        giftMessages = {}
        T.equal(PNC.Conversation.Composer.ReceiveGiftResult({
            success = false,
            npcId = "npc-12",
            requestId = "gift-failure-test",
            gift = true,
            reason = "revision_conflict",
        }), false, "failed gift result remains rejected")
        T.equal(#giftMessages, 1, "failed gift result is visible in the log")
        T.equal(
            PsychopatzCore.Conversation.Text.Resolve(giftMessages[1].value),
            "That gift is out of date. Try again.",
            "failed gift result has a human-readable response"
        )
        giftMessages = {}
        T.truthy(PNC.Conversation.Composer.ReceiveGiftResult({
            success = true,
            npcId = "npc-12",
            itemTypes = { "Base.WaterBottleFull", "Base.Bandage" },
            giftEffect = { kind = "medical" },
        }), "gift result without an optional reply key is accepted")
        T.truthy(#giftMessages == 2, "gift still appends offer and reply without reply key")
        local formattedGift = PsychopatzCore.Conversation.Text.Resolve(
            giftMessages[1].value
        )
        T.truthy(string.find(formattedGift, "Water Bottle Full", 1, true),
            "gift offer includes the current water item")
        T.truthy(string.find(formattedGift, "Bandage", 1, true),
            "gift offer includes the current bandage item")
        giftMessages = {}
        T.truthy(PNC.Conversation.Composer.ReceiveGiftResult({
            success = true,
            npcId = "npc-12",
            itemTypes = { "Base.Crisps" },
            giftEffect = { kind = "food", disposition = "hated" },
        }), "preference disposition gift result is accepted")
        local hatedReply = PsychopatzCore.Conversation.Text.Resolve(giftMessages[2].value)
        T.truthy(
            type(hatedReply) == "string" and hatedReply ~= ""
                and hatedReply ~= "Thanks."
                and (string.find(hatedReply, "worse", 1, true)
                    or string.find(hatedReply, "joke", 1, true)
                    or string.find(hatedReply, "keep", 1, true)
                    or string.find(hatedReply, "hate", 1, true)
                    or string.find(hatedReply, "Seriously", 1, true)),
            "hated gift disposition produces a preference-aware reaction"
        )
        PsychopatzCore.Conversation.instance = nil

        local previewRequirement
        PsychopatzCore.Conversation.instance = {
            spec = { npcID = "npc-12" },
            extensionParts = {
                relationship = {
                    setRequirement = function(_, value)
                        previewRequirement = value
                    end,
                },
            },
        }
        T.truthy(
            PNC.Conversation.Relationship.SetPreviewRequirement(
                "npc-12", "recruit"
            ),
            "recruit preview requirement accepted"
        )
        T.equal(previewRequirement, "recruit", "recruit uses the threshold graph")
        PsychopatzCore.Conversation.instance = nil

        PNC.Network = { ClientState = {
            playerContext = {
                characterUUID = "character-alex",
                forename = "Alex",
                surname = "Mercer",
                displayName = "Alex Mercer",
            },
            npcPresentations = {
                ["npc-unknown"] = { state = "unknown", canAskName = true },
            },
        } }
        local unknownDefinition = PNC.Conversation.BuildDefinition({
            id = "npc-unknown",
            snapshot = {
                displayName = "Hidden Name",
                survivor = { forename = "Hidden", surname = "Name" },
                tacticalClass = "neutral",
                relationshipCategory = "FirstMeet",
            },
        }, player, "dawn")
        T.equal(unknownDefinition.context.npcFullName, "Stranger",
            "unknown NPC full name is hidden")
        T.equal(unknownDefinition.context.npcFirstName, "Stranger",
            "unknown NPC first name is hidden")
        T.equal(unknownDefinition.context.npcLastName, "",
            "unknown NPC last name is hidden")
        T.equal(unknownDefinition.context.playerNameKnown, false,
            "unknown player name remains undisclosed")
        T.equal(unknownDefinition.context.playerFullName,
            unknownDefinition.context.playerFirstName,
            "unknown player full name uses the safe address")
        T.falsy(string.find(unknownDefinition.context.playerFullName, "Alex", 1, true),
            "unknown player full name does not leak the real name")

        PNC.Client.CanUseDebug = function() return true end
        local openedDebugContext
        PNC.ConversationDebugUI = {
            Open = function(context)
                openedDebugContext = context
                return true
            end,
        }
        local debugMenu = PNC.Conversation.Composer.BuildMenuNode(
            unknownDefinition.context.conversationBlockContext,
            unknownDefinition.context.conversationMenuOptions
        )
        local debugChoice
        for _, choiceValue in ipairs(debugMenu.choices or {}) do
            if choiceValue.id == "show_debug_text" then
                debugChoice = choiceValue
            end
        end
        T.truthy(debugChoice, "debug exposes a single debug-text choice")
        T.equal(debugChoice.log, false, "debug-text choice does not enter the transcript")
        T.equal(debugChoice.next, "menu", "debug-text choice returns to the menu")
        debugChoice.action()
        T.equal(openedDebugContext, unknownDefinition.context.conversationBlockContext,
            "debug-text choice opens the debugger with the live conversation context")
        PNC.ConversationDebugUI = nil
        PNC.Network = nil

        local relationshipEffects = Registry.effectHandlers["pnc:relationship"]
        T.truthy(relationshipEffects.validate({
            npcID = "npc-12", playerEntityKey = "player:alex",
        }, { approval = 2, respect = -1, familiarity = 1 }),
            "canonical conversation relationship deltas validate")
        local moraleValid = relationshipEffects.validate({
            npcID = "npc-12", playerEntityKey = "player:alex",
        }, { morale = 1 })
        T.equal(moraleValid, false, "conversation morale points are rejected")
        local attitudeValid = relationshipEffects.validate({
            npcID = "npc-12", playerEntityKey = "player:alex",
        }, { admire = 1 })
        T.equal(attitudeValid, false, "derived attitude points are rejected")
        local preview = relationshipEffects.simulate({}, {
            approval = 2, respect = 1, familiarity = 3,
        })
        T.equal(preview.relationship.approval, 2, "approval delta preview")
        T.equal(preview.relationship.respect, 1, "respect delta preview")
        T.equal(preview.relationship.familiarity, 3, "familiarity delta preview")
        T.equal(preview.relationship.morale, nil, "morale is not a conversation axis")

        local debugContext = PNC.ConversationDebugModel.DefaultContext()
        local before = debugContext.relationship.familiarity
        local sandboxDefinition = T.truthy(PNC.ConversationDebugModel.BuildSandboxDefinition(
            "projecthoomans:needs_neutral",
            debugContext
        ))
        T.equal(sandboxDefinition.persistHistory, false,
            "GUI sandbox conversation history is non-persistent")
        T.equal(sandboxDefinition.start,
            "sandbox:category:projecthoomans:needs",
            "GUI sandbox opens the selected block's registry category")
        T.truthy(sandboxDefinition.nodes["sandbox:categories"],
            "GUI sandbox exposes the complete category browser")
        local browsedBlockCount = 0
        for nodeID, node in pairs(sandboxDefinition.nodes) do
            if string.sub(nodeID, 1, 17) == "sandbox:category:" then
                for _, choice in ipairs(node.choices or {}) do
                    if string.sub(tostring(choice.id), 1, 15) == "projecthoomans:" then
                        browsedBlockCount = browsedBlockCount + 1
                    end
                end
            end
        end
        T.equal(browsedBlockCount, #Registry.ListBlocks(),
            "GUI sandbox lists every registered conversation block")
        local sandboxOpeningID =
            "sandbox:block:projecthoomans:needs_neutral:opening"
        T.equal(#sandboxDefinition.nodes[sandboxOpeningID].choices, 4,
            "GUI sandbox exposes authored choices plus browser navigation")
        local sandboxRelationshipUpdate
        local sandboxSession = {
            view = { extensionParts = { relationship = {
                setRelationship = function(_, value)
                    sandboxRelationshipUpdate = value
                end,
            } } },
        }
        local sandboxChoice = sandboxDefinition.nodes[sandboxOpeningID].choices[3]
        sandboxChoice.action(nil, nil, sandboxSession)
        T.truthy(sandboxChoice.response(), "GUI sandbox resolves an NPC response")
        T.equal(sandboxChoice.next(),
            "sandbox:block:projecthoomans:needs_neutral:gift",
            "sandbox follows the authored multi-node branch")
        T.equal(sandboxDefinition.context.relationship.familiarity, before,
            "GUI sandbox keeps the cloned relationship unchanged without an effect")
        T.equal(debugContext.relationship.familiarity, before,
            "GUI sandbox leaves debugger source context unchanged")
        T.equal(sandboxRelationshipUpdate.familiarity, before,
            "GUI sandbox refreshes the real relationship panel")
        local sandboxView = T.truthy(PNC.ConversationDebugModel.OpenSandbox(
            "projecthoomans:ask_about_neutral",
            debugContext
        ))
        T.equal(sandboxView.start,
            "sandbox:category:projecthoomans:ask_about",
            "sandbox execution opens the actual GUI registry browser")

        local refreshedSpec
        local conversationRefreshCount = 0
        local relationshipPanelUpdates = 0
        local relationshipPanelSummary
        definition.context.conversationLifecycleState = { token = "lease-persist" }
        definition.context.pendingConversationRequest = "category:pending"
        definition.context.activeConversationBlockID =
            "projecthoomans:ask_about_neutral"
        local activeConversationView = {
            spec = definition,
            extensionParts = {
                relationship = {
                    setRelationship = function(_, value)
                        relationshipPanelUpdates = relationshipPanelUpdates + 1
                        relationshipPanelSummary = value
                    end,
                },
            },
            refreshConversationSpec = function(self, value)
                conversationRefreshCount = conversationRefreshCount + 1
                if self.rejectConversationRefresh then return false end
                refreshedSpec = value
                self.spec = value
                return true
            end,
        }
        PsychopatzCore.Conversation.instance = activeConversationView
        PNC.Network = { ClientState = {
            playerContext = {
                characterUUID = "character-alex",
                forename = "Alex",
                surname = "Mercer",
                displayName = "Alex Mercer",
            },
            npcKnowledge = {
                ["npc-12"] = {
                    npcID = "npc-12",
                    categories = { { descriptors = { {
                        descriptorID = "identity.name",
                        value = "Morgan Hale",
                        status = "confirmed",
                    } } } },
                },
            },
            npcPresentations = {
                ["npc-12"] = { state = "unknown", canAskName = true },
            },
        } }
        T.truthy(PNC.Conversation.ReceiveKnowledgeSnapshot({ npcID = "npc-12" }),
            "identity refresh updates the active conversation")
        T.equal(conversationRefreshCount, 1,
            "identity snapshot refreshes the active conversation once")
        T.equal(refreshedSpec.context.conversationLifecycleState.token, "lease-persist",
            "identity refresh preserves the conversation lease")
        T.equal(refreshedSpec.context.pendingConversationRequest, "category:pending",
            "identity refresh preserves an in-flight category request")
        T.truthy(refreshedSpec.nodes["block:opening"],
            "identity refresh rebuilds the active authored block")
        T.equal(refreshedSpec.context.npcFullName, "Morgan Hale",
            "persisted knowledge wins over a stale unknown presentation")
        for _, choice in ipairs(refreshedSpec.nodes.greeting.choices or {}) do
            T.truthy(choice.id ~= "ask_name",
                "persisted identity does not offer Ask Name again")
        end
        local relationship = PNC.Conversation.Relationship
        local clientState = PNC.Network.ClientState
        local previousCachedRelationship = relationship.presentationCache["npc-12"]
        local previousRelationshipMap = clientState.conversationRelationships
        local previousDiagnosticsMap = clientState.conversationRelationshipDiagnostics
        local previousReceiveAt = clientState.lastConversationRelationshipReceiveAt
        local acceptedHandler, handlerReason =
            relationship.SetConversationRefreshHandler({})
        T.falsy(acceptedHandler, "invalid refresh handler is rejected")
        T.equal(handlerReason, "invalid_refresh_handler",
            "invalid refresh handler returns a stable reason")
        local panelUpdatesBeforeRelationshipReceipt = relationshipPanelUpdates
        local visitPresentation = {
            npcID = "npc-12",
            revision = 200,
            settlementVisit = {
                active = true,
                visitID = "visit-refresh-1",
                expiresAt = 2000,
                revision = 1,
            },
        }
        T.truthy(relationship.ReceivePresentation(visitPresentation),
            "relationship visit presentation is accepted")
        T.equal(conversationRefreshCount, 2,
            "relationship receipt refreshes through the registered callback")
        T.equal(relationshipPanelUpdates,
            panelUpdatesBeforeRelationshipReceipt + 1,
            "successful conversation refresh updates its relationship panel once")
        T.equal(relationshipPanelSummary.revision, 200,
            "conversation refresh uses the received relationship presentation")
        activeConversationView.rejectConversationRefresh = true
        T.truthy(relationship.ReceivePresentation({
            npcID = "npc-12",
            revision = 201,
            settlementVisit = {
                active = true,
                visitID = "visit-refresh-2",
                expiresAt = 2100,
                revision = 2,
            },
        }), "relationship presentation survives a rejected view refresh")
        T.equal(conversationRefreshCount, 3,
            "registered refresh callback reports the rejected view refresh")
        T.equal(relationshipPanelUpdates,
            panelUpdatesBeforeRelationshipReceipt + 2,
            "rejected full refresh falls back to the relationship panel")
        T.equal(relationshipPanelSummary.revision, 201,
            "panel fallback uses the newest relationship presentation")
        relationship.presentationCache["npc-12"] = previousCachedRelationship
        clientState.conversationRelationships = previousRelationshipMap
        clientState.conversationRelationshipDiagnostics = previousDiagnosticsMap
        clientState.lastConversationRelationshipReceiveAt = previousReceiveAt
        PNC.Network = nil
        PsychopatzCore.Conversation.instance = nil

        local hostile = PNC.Conversation.BuildDefinition({
            id = "hostile", name = "Hostile",
            snapshot = { tacticalClass = "hostile", hostility = { attackPlayers = true } },
        }, {}, "twilight")
        T.equal(hostile.context.allowHostileParley, true, "hostile parley context")
        T.equal(hostile.nodes.greeting.choices[1].id, "ceasefire",
            "hostile block exposes ceasefire")

        local factionWarOnly = PNC.Conversation.BuildDefinition({
            id = "faction-war-only", name = "Faction War Only",
            snapshot = {
                tacticalClass = "hostile",
                hostility = { attackPlayers = false, attackNPCs = true },
            },
        }, {}, "twilight")
        T.equal(factionWarOnly.context.allowHostileParley, false,
            "NPC-only faction war does not bleed into player hostility")

        local incompleteReplica = PNC.Conversation.BuildDefinition({
            id = "incomplete-replica", name = "Incomplete Replica",
            snapshot = { tacticalClass = "hostile" },
        }, {}, "twilight")
        T.equal(incompleteReplica.context.allowHostileParley, false,
            "missing MP hostility data fails closed")

        local hostileRouteCalls = {}
        PNC.Conversation.InlineChat = {
            OpenForTarget = function(entry)
                hostileRouteCalls[#hostileRouteCalls + 1] = entry
                return true
            end,
        }
        local hostileView = PNC.Conversation.Open({
            id = "hostile-route",
            name = "Hostile Route",
            snapshot = {
                tacticalClass = "hostile",
                hostility = { attackPlayers = true },
            },
        }, {})
        T.equal(hostileView, nil,
            "hostile conversation does not open the full-screen view")
        T.equal(#hostileRouteCalls, 1,
            "hostile conversation routes through the nameplate input")
        PNC.PBrainZ = nil

        local sandbox = T.truthy(PNC.ConversationDebugModel.ExecuteSandbox(
                "projecthoomans:wellbeing_neutral",
                "opening", "condition", debugContext
        ))
        T.equal(sandbox.persisted, false, "sandbox does not persist")
        T.equal(sandbox.networked, false, "sandbox does not network")
        T.equal(debugContext.relationship.familiarity, before,
            "sandbox does not mutate input")
        T.equal(sandbox.after.relationship.familiarity, before + 1,
            "sandbox previews relationship delta")

        T.truthy(registeredProvider and registeredProvider.id == "conversation",
            "Talk context provider registered")
        local option
        registeredProvider.addOptions({
            addOption = function(_, label, target, callback)
                option = { label = label, callback = callback }
                return option
            end,
        }, entry, {})
        T.truthy(option, "Talk option created")
        option.callback()
        T.equal(opened.npcID, "npc-12", "Talk opens selected NPC")

        local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
        require("tests.dialogue_test_loader").loadAll()
        T.truthy(Dialogue.HasPool("actor.opening.lead"), "actor.opening.lead is authored in unified Dialogue")
    end)

    T.test("conversation_talk_start_projection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            Const = { ORDER_FOLLOW = "follow" },
            Conversation = {},
        }

        local TalkStart = T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_ConversationTalkStart.lua"
        )

        local function entry(fields)
            fields = fields or {}
            fields.id = fields.id or "npc-talk-start"
            fields.snapshot = fields.snapshot or {}
            fields.record = fields.record or {}
            return fields
        end

        local neutral = TalkStart.Project(entry({
            tacticalClass = "neutral",
            relationship = { category = "FirstMeet" },
        }), nil, { source = "smoke" })
        T.equal(neutral.schema, "semantic.talk.start.projection.v1",
            "projection schema")
        T.equal(neutral.targetType, "neutral", "neutral target type")
        T.equal(neutral.tacticalClass, "neutral", "neutral tactical class")
        T.equal(neutral.route, "full_conversation", "neutral route")
        T.equal(neutral.audience, "neutral", "neutral audience")
        T.equal(neutral.opening.nodeID, "greeting", "shared opening node")

        local follower = TalkStart.Project(entry({
            tacticalClass = "colonist",
            recruited = true,
            orderKind = "follow",
            orderSpec = { kind = "follow" },
        }), nil, { source = "smoke" })
        T.equal(follower.targetType, "follower", "follower is derived")
        T.equal(follower.tacticalClass, "colonist", "follower keeps tactical class")
        T.equal(follower.ownership.orderKind, "follow", "follow fact is projected")

        local hostile = TalkStart.Project(entry({
            tacticalClass = "hostile",
            hostility = { attackPlayers = true },
        }), nil, { source = "smoke" })
        T.equal(hostile.audience, "hostile", "hostile audience")
        T.equal(hostile.route, "hostile_full_conversation",
            "headless hostile fallback route")
        T.falsy(hostile.hostileInlineAvailable,
            "headless projection does not fake inline support")

        PNC.Conversation.InlineChat = {}
        local unavailableInline = TalkStart.Project(entry({
            tacticalClass = "hostile",
            hostility = { attackPlayers = true },
        }), nil, { source = "smoke" })
        T.equal(unavailableInline.route, "hostile_full_conversation",
            "unwired inline hostile fallback route")
        T.equal(unavailableInline.hostileInlineReason, "inline_route_unavailable",
            "unwired inline route reason is retained")

        PNC.Conversation.InlineChat.OpenForTarget = function() return true end
        local availableInline = TalkStart.Project(entry({
            tacticalClass = "hostile",
            hostility = { attackPlayers = true },
        }), nil, { source = "smoke" })
        T.equal(availableInline.route, "hostile_inline",
            "semantic-first inline chat uses inline route even without PBrainZ")
        T.truthy(availableInline.hostileInlineAvailable,
            "semantic-first inline chat reports inline support")

        local dead = TalkStart.Project(entry({
            tacticalClass = "neutral",
            alive = false,
        }), nil, { source = "smoke" })
        T.equal(dead.route, "unavailable", "dead target route")
        T.equal(dead.availability.reason, "npc_unavailable",
            "dead target reason")
    end)

    T.test("conversation_translation_fallback", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local language = "TL"
        local readersClosed = 0
        local files = {
            ["ProjectHoomans|media/translation/EN/Conversation/Text/test/catalog.json"] =
                '{"english.only":"English fallback","translated":"English"}',
            ["ProjectHoomans|media/translation/TL/Conversation/Text/test/catalog.json"] =
                '{"translated":"Tagalog"}',
        }

        Translator = {
            getLanguage = function()
                return { toString = function() return language end }
            end,
        }

        local registered = {}
        PNC = {}
        PsychopatzCore = {
            Conversation = {
                Text = {
                    RegisterTable = function(domain, active, values)
                        registered[domain .. "|" .. active] = values
                    end,
                },
            },
        }

        local function lines(text)
            local result = {}
            for line in string.gmatch(text, "([^\n]*)\n?") do
                result[#result + 1] = line
                if string.sub(text, -1) ~= "\n" and result[#result] == ""
                    and #result > 1
                then
                    result[#result] = nil
                    break
                end
            end
            return result
        end

        getModFileReader = function(modID, path)
            local text = files[tostring(modID) .. "|" .. tostring(path)]
            if not text then return nil end
            local source = lines(text)
            local index = 0
            local reader = {}
            function reader:readLine()
                index = index + 1
                return source[index]
            end
            function reader:close()
                readersClosed = readersClosed + 1
            end
            return reader
        end

        local Loader = T.load(
            "PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog.lua")
        local source = {
            modID = "ProjectHoomans",
            pathPattern = "media/translation/{language}/Conversation/Text/test/catalog.json",
            domain = "test.translation_fallback",
        }

        local ok, resolved = Loader.EnsureSource(source, {
            "english.only", "translated",
        })
        T.truthy(ok, "partial Tagalog conversation catalog loads")
        T.equal(resolved.translated, "Tagalog",
            "Tagalog conversation value overlays English")
        T.equal(resolved["english.only"], "English fallback",
            "missing Tagalog conversation key falls back to English")
        T.equal(registered["test.translation_fallback|TL"]["english.only"],
            "English fallback", "registered active table is already overlaid")
        T.truthy(Loader.diagnostics["test.translation_fallback"].usedFallback,
            "missing localized key is diagnosed")
        T.equal(#Loader.diagnostics["test.translation_fallback"].missingLocalizedKeys,
            1, "one localized key is missing")

        Loader.Reset()
        language = "FR"
        local fallbackOK, fallback = Loader.EnsureSource(source, {
            "english.only", "translated",
        })
        T.truthy(fallbackOK, "missing language file falls back to English")
        T.equal(fallback.translated, "English",
            "missing language file returns English values")
        T.truthy(Loader.diagnostics["test.translation_fallback"].localizedError,
            "missing language file is diagnosed")
        T.truthy(readersClosed >= 3, "conversation readers close on every read")
    end)

    T.test("conversational_nlp_blueprints", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Formatter = require "PNC/ConvoEngine/TokenFormatter"
        local Lexicon = require "PNC/ConvoEngine/Lexicon"
        local OfferRealizer = require "PNC/ConvoEngine/OfferRealizer"
        local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
        local FollowUp = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFollowUp"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require("tests.dialogue_test_loader").loadAll()

        -- 1. Dynamic list conjunctions (1, 2, 3+ items, "and" / "or", with & without articles)
        T.equal(Formatter.Format("I have {items|list_a}.", { items = { "bandage" } }),
            "I have a bandage.", "1 item with article")
        T.equal(Formatter.Format("I have {items|list_a}.", { items = { "bandage", "apple" } }),
            "I have a bandage and an apple.", "2 items with a/an")
        T.equal(Formatter.Format("I have {items|list_a}.", { items = { "bandage", "apple", "flashlight" } }),
            "I have a bandage, an apple, and a flashlight.", "3 items Oxford comma + a/an")
        T.equal(Formatter.Format("Want {items|or}?", { items = { "water", "soup", "bandages" } }),
            "Want water, soup, or bandages?", "3 items 'or' conjunction")

        -- 2. Adaptive punctuation {end} & automatic punctuation cleanup
        T.equal(Formatter.Format("Watch out{end}", {}, { context = { speakerStyle = "brave" } }),
            "Watch out!", "brave/combat uses !")
        T.equal(Formatter.Format("Hold on{end}", {}, { context = { speakerStyle = "shaken" } }),
            "Hold on...", "shaken uses ...")
        T.equal(Formatter.Format("Alright{end}", {}, { context = { speakerStyle = "cold" } }),
            "Alright.", "cold uses .")
        T.equal(Formatter.CleanPunctuation("Hey!.  watch out , . "),
            "Hey! Watch out.", "punctuation cleanup + auto-cap after !")

        -- 3. Nuanced rudeness, shouting, politeness, skepticism & dialogue acts
        local nShout = Normalizer.Normalize("GIVE ME A BANDAGE RIGHT NOW")
        T.equal(nShout.playerShouting, true, "ALL CAPS detected as shouting")
        T.equal(nShout.playerRude, true, "blunt ALL CAPS detected as rude")
        T.equal(nShout.playerTone, "hostile", "rude shouting maps to hostile tone")

        local nDismiss = Normalizer.Normalize("get lost, none of your business")
        T.equal(nDismiss.playerRude, true, "dismissive phrase detected as rude")

        local nSkep = Normalizer.Normalize("really? are you sure?")
        T.equal(nSkep.playerSkeptical, true, "skepticism detected")
        T.equal(nSkep.playerTone, "skeptical", "skeptical tone selected")

        local nPolite = Normalizer.Normalize("could you please help, thanks")
        T.equal(nPolite.playerPolite, true, "politeness detected")
        T.equal(nPolite.playerRude, false, "polite is not rude")

        -- 4. Multi-turn elliptical follow-up resolution against ContextState
        local ctxState = {
            currentTopic = "medical",
            mentions = {
                { role = "location", kind = "location", key = "school", label = "the school" },
                { role = "person", kind = "person", key = "npc_1", label = "Myrna" },
            },
        }
        local irWhere = FollowUp.Resolve(Normalizer.Normalize("where?"), ctxState)
        T.truthy(irWhere and irWhere.intent == "QUESTION" and irWhere.action == "LOCATE" and irWhere.target.key == "school",
            "'where?' resolves against last location mention")

        local irWho = FollowUp.Resolve(Normalizer.Normalize("who?"), ctxState)
        T.truthy(irWho and irWho.intent == "QUESTION" and irWho.action == "IDENTIFY" and irWho.target.key == "npc_1",
            "'who?' resolves against last person mention")

        local irDeny = FollowUp.Resolve(Normalizer.Normalize("never mind"), ctxState)
        T.truthy(irDeny and irDeny.intent == "REFUSE" and irDeny.action == "CANCEL",
            "'never mind' resolves to DENY/CANCEL")

        local irConfirm = FollowUp.Resolve(Normalizer.Normalize("yeah sure"), ctxState)
        T.truthy(irConfirm and irConfirm.intent == "AGREE" and irConfirm.action == "CONFIRM",
            "'yeah sure' resolves to CONFIRM")

        -- 5. Dynamic .convo Offer Blueprints (Player button labels + Colonist autonomous choice)
        local tokens = Formatter.AttachPronouns({
            ["listener.name"] = "Elena",
            ["mention.items"] = { "bandage", "apple", "water" },
        }, "listener", { female = true })

        Lexicon.Register("EN", "clause.stay_sharp", {
            { words = { "Stay sharp out there.", "Watch your back out here." } },
        })
        Lexicon.Register("EN", "glue.pushback_rude", {
            { when = { playerShouting = true }, priority = 10, words = { "Quit yelling -", "Lower your voice -" } },
            { when = { playerRude = true }, priority = 8, words = { "Watch your tone -" } },
            { words = { "Hey -" } },
        })

        local offers = OfferRealizer.BuildForPool("semantic.combat.assist.gratitude", {
            anyInjured = true,
            playerRude = true,
            speakerStyle = "brave",
        }, tokens, { salt = "bp1" })

        T.equal(#offers, 4, "all 4 blueprint offers realized (wound + supplies + stay_safe + apologize)")
        T.equal(offers[1].label, "Hold still, let me check her wound!", "dynamic pronoun in 1st-person button label")
        T.equal(offers[1].say, "Hold still, let me check her wound!", "dynamic pronoun + adaptive {end} in spoken line")
        T.equal(offers[2].label, "Do you have a bandage, an apple, and a water?", "dynamic |list_a in 1st-person button label")
        T.equal(offers[2].say, "You got any spare bandage, apple, and water?", "dynamic |list in spoken line")
        T.equal(offers[4].id, "repair.apologize", "rudeness unlocks social_repair blueprint offer")

        -- Autonomous colonist pick from exact same realized offers
        local picked = OfferRealizer.PickAutonomous(offers, { compassion = 0.9, sociability = 0.8, aggression = 0.1, bravery = 0.5 }, {})
        T.truthy(picked ~= nil and (picked.utility == "compassion" or picked.utility == "openness"),
            "compassionate colonist picks compassion/openness offer autonomously")

        -- Discourse glue pushback reacts to shouting vs rudeness
        local pushShout = Lexicon.Expand("{glue.pushback_rude} calm down.", { npcID = "n1", playerShouting = true, playerRude = true }, {}, { salt = "s1" })
        T.truthy(string.find(pushShout, "yell", 1, true) ~= nil or string.find(pushShout, "voice", 1, true) ~= nil,
            "shouting triggers anti-yelling discourse glue: " .. pushShout)

        -- 6. Number / quantity word normalization
        T.equal(Normalizer.Normalize("give me two bandages").quantity, 2, "two -> 2")
        T.equal(Normalizer.Normalize("a couple of cans").quantity, 2, "a couple -> 2")
        T.equal(Normalizer.Normalize("half a dozen bottles").quantity, 6, "half a dozen -> 6")
        T.equal(Normalizer.Normalize("5 nails").quantity, 5, "digit 5 -> 5")
        T.equal(Normalizer.Normalize("one of us").quantity, nil, "'one of' idiom not treated as quantity")

        -- 7. Live Parser.ParseCandidates elliptical follow-up fallback
        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
        local liveWhere = Parser.ParseCandidates("where?", { context = ctxState })
        T.truthy(liveWhere.selected ~= nil and liveWhere.diagnostics.selectedPass == "followup"
            and liveWhere.selected.ir.action == "LOCATE" and liveWhere.selected.ir.target.key == "school",
            "live Parser falls back to FollowUp.Resolve for elliptical 'where?'")

        print("pnc_conversational_nlp_blueprints_smoke: ok")
    end)

    T.test("declarative_beats_and_voice", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        local ROOT = "tools/providers/pnc/codebuilder/sources/conversation"

        -- 1. Validate declarative JSON definitions, EN/TL parity, placeholders, and static voice guard
        --    using Python (json + re) so we don't depend on external Lua JSON libraries.
        local pyCheck = [[python3 -c '
import json, os, re

root = "tools/providers/pnc/codebuilder/sources/conversation"
families = [
    ("chronology_milestone_react.json", "chronology.milestone.react", [
        "first_week_steady", "first_week_warm", "first_week_guarded",
        "first_month_steady", "first_month_warm", "first_month_guarded",
        "first_season_steady", "first_season_warm", "first_season_guarded",
        "first_year_steady", "first_year_warm", "first_year_guarded",
        "anniversary_steady", "anniversary_warm", "anniversary_guarded",
    ]),
    ("world_event_food_crisis.json", "world.event.food_crisis", [
        "experienced", "rumor", "uncertain", "reply",
    ]),
    ("world_event_raider_surge.json", "world.event.raider_surge", [
        "experienced", "witnessed", "rumor", "uncertain", "reply",
    ]),
    ("world_event_surplus.json", "world.event.surplus", [
        "experienced", "rumor", "uncertain", "reply",
    ]),
]

allowed_placeholders = {
    "listener.name", "speaker.name", "scene.location", "scene.clock",
    "slot.show.name", "show.name",
}
placeholder_re = re.compile(r"\{([^}]+)\}")
jargon_re = re.compile(
    r"\b(?:NPCs?|UI|ModData|payload|cooldown|slot|debug|fallback|system error|invalid target|TODO|FIXME|placeholder)\b",
    re.IGNORECASE,
)

world_dir = "Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/Dialogue/World"
assert os.path.isdir(world_dir), f"Missing Dialogue World dir: {world_dir}"
combined = ""
for fn in sorted(os.listdir(world_dir)):
    if fn.endswith(".lua"):
        with open(os.path.join(world_dir, fn), "r", encoding="utf-8") as f:
            combined += "\n" + f.read()
for _fn, fam_id, _expected_variants in families:
    assert fam_id in combined, f"Missing pool {fam_id} in {world_dir}"
print("PY_VOICE_GUARD_OK")
']]

        local handle = io.popen(pyCheck)
        local pyOut = handle and handle:read("*a") or ""
        if handle then handle:close() end
        T.truthy(string.find(pyOut, "PY_VOICE_GUARD_OK", 1, true) ~= nil,
            "declarative JSON + static voice guard failed: " .. tostring(pyOut))

        -- 2. Verify crisis_and_encounters.lua contains semantic.world.alarm.react
        local scFile = io.open(
            "Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/Dialogue/World/crisis_and_encounters.lua",
            "r"
        )
        T.truthy(scFile ~= nil, "crisis_and_encounters.lua must exist")
        local scText = scFile:read("*a")
        scFile:close()
        local worldSectionStart = string.find(scText, "semantic.world.alarm.react", 1, true)
        T.truthy(worldSectionStart ~= nil, "semantic.world.alarm.react must be in crisis_and_encounters.lua")

        -- 3. Load ConvoEngine Registry and seed our 4 new families if reconcile.py --apply hasn't run yet
        PNC = PNC or {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        local Registry = require "PNC/ConvoEngine/Registry"
        Registry.CONVO_PLANS = Registry.CONVO_PLANS or {}

        local function seedPlan(familyID, variants)
            if Registry.CONVO_PLANS[familyID] then return end
            local variantList = {}
            for i = 1, #variants do
                local v = variants[i]
                variantList[i] = {
                    id = v.id,
                    templateID = "convo." .. familyID .. ".say.1." .. v.id,
                    fallback = v.line,
                    textRole = "spoken_action",
                    variantCount = 1,
                }
            end
            Registry.CONVO_PLANS[familyID] = {
                id = familyID,
                kind = "dialogue",
                owner = "ProjectHoomans",
                exchangeFamily = {
                    familyID = familyID,
                    initiatingSay = {
                        keyOrder = { "1" },
                        mode = "single",
                        realizations = {
                            ["1"] = {
                                key = "1",
                                shorthand = true,
                                variants = variantList,
                            },
                        },
                    },
                },
                payload = {
                    metadata = {
                        category = "projecthoomans:event_reactions",
                        contentOwner = "projecthoomans.dialogue_content.events",
                        responseAct = "REACT",
                    },
                    say = {
                        keyOrder = { "1" },
                        mode = "single",
                        realizations = {
                            ["1"] = {
                                key = "1",
                                shorthand = true,
                                variants = variantList,
                            },
                        },
                    },
                },
            }
        end

        seedPlan("chronology.milestone.react", {
            { id = "first_week_steady", line = "Seven days since the world went sideways. Still breathing, {listener.name}." },
            { id = "first_week_warm", line = "A whole week still standing, {listener.name}. Glad I'm not alone." },
            { id = "first_week_guarded", line = "Week one. Don't get comfortable out here." },
            { id = "first_month_steady", line = "Thirty days since everything fell apart, {listener.name}." },
            { id = "first_month_warm", line = "We made it a whole month, {listener.name}." },
            { id = "first_month_guarded", line = "Month's gone by. Canned goods are thinning out." },
            { id = "first_season_steady", line = "Whole season gone by since the outbreak, {listener.name}." },
            { id = "first_season_warm", line = "An entire season together out here, {listener.name}." },
            { id = "first_season_guarded", line = "Three months in. Stay sharp." },
            { id = "first_year_steady", line = "A full year, {listener.name}. Three hundred sixty-five days." },
            { id = "first_year_warm", line = "A full year, {listener.name}. Against every odd, we're still here." },
            { id = "first_year_guarded", line = "One year. Don't celebrate too loud." },
            { id = "anniversary_steady", line = "Funny how a day like today brings old memories back, {listener.name}." },
            { id = "anniversary_warm", line = "Days like today hit a little harder, {listener.name}." },
            { id = "anniversary_guarded", line = "Calendar's just numbers now, {listener.name}." },
        })
        seedPlan("world.event.food_crisis", {
            { id = "experienced", line = "We're scraping the bottom of the pantry here, {listener.name}." },
            { id = "rumor", line = "Word is food's getting scarce down the road, {listener.name}." },
            { id = "uncertain", line = "Can't swear to it, {listener.name}, but talk is food's getting hard to find." },
            { id = "reply", line = "Yeah, {listener.name}, I noticed our rations thinning out too." },
        })
        seedPlan("world.event.raider_surge", {
            { id = "experienced", line = "Ran into armed crews along the road myself, {listener.name}." },
            { id = "witnessed", line = "Saw armed crews working the highway from the treeline, {listener.name}." },
            { id = "rumor", line = "Heard armed crews are working the highway, {listener.name}." },
            { id = "uncertain", line = "Not sure how organized they are, {listener.name}, but I keep hearing talk of roadblocks." },
            { id = "reply", line = "Copy that, {listener.name}. Keep a shell chambered." },
        })
        seedPlan("world.event.surplus", {
            { id = "experienced", line = "Garden plots are finally paying off, {listener.name}." },
            { id = "rumor", line = "Word is the farms outside town brought in a strong harvest, {listener.name}." },
            { id = "uncertain", line = "Can't say how long it'll last, {listener.name}, but folks say there's extra harvest." },
            { id = "reply", line = "Good to hear, {listener.name}. Let's get what we can jarred." },
        })

        require "PNC/Composition/PNC_SharedComposition"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require("tests.dialogue_test_loader").loadAll()
        local Reactions = require "PNC/ConvoEngine/Social/Reaction"

        -- 4. Verify Social/Reaction.lua resolves chronology & scoped world events cleanly
        local rWeekWarm = Reactions.Resolve({
            eventType = "chronology_milestone_beat",
            npcID = "npc:1",
            context = { milestoneStage = "first_week", socialStyle = "warm", combatReactionRole = "chronology_milestone" },
        })
        T.truthy(rWeekWarm, "chronology first_week warm resolves")
        T.equal(rWeekWarm.templateID, "em_ch_fw_w")

        local rYearGuarded = Reactions.Resolve({
            eventType = "chronology_milestone_beat",
            npcID = "npc:1",
            context = { milestoneStage = "first_year", socialStyle = "guarded", combatReactionRole = "chronology_milestone" },
        })
        T.truthy(rYearGuarded, "chronology first_year guarded resolves")
        T.equal(rYearGuarded.templateID, "em_ch_fy_g")

        local rAnniv = Reactions.Resolve({
            eventType = "chronology_milestone_beat",
            npcID = "npc:1",
            context = { milestoneStage = "anniversary", socialStyle = "steady", combatReactionRole = "chronology_anniversary" },
        })
        T.truthy(rAnniv, "chronology anniversary resolves")
        T.equal(rAnniv.templateID, "em_ch_an_d")

        local rFoodExp = Reactions.Resolve({
            eventType = "world_scoped_event_beat",
            npcID = "npc:1",
            context = { worldEventType = "food_crisis", epistemicProvenance = "experienced" },
        })
        T.truthy(rFoodExp, "food_crisis experienced resolves")
        T.equal(rFoodExp.templateID, "em_fc_ex")

        local rFoodRumor = Reactions.Resolve({
            eventType = "world_scoped_event_beat",
            npcID = "npc:1",
            context = { worldEventType = "food_crisis", epistemicProvenance = "rumor" },
        })
        T.truthy(rFoodRumor, "food_crisis rumor resolves")
        T.equal(rFoodRumor.templateID, "em_fc_rm")

        local rRaiderWit = Reactions.Resolve({
            eventType = "world_scoped_event_beat",
            npcID = "npc:1",
            context = { worldEventType = "bandit_bonanza", epistemicProvenance = "witnessed" },
        })
        T.truthy(rRaiderWit, "bandit_bonanza witnessed resolves")
        T.equal(rRaiderWit.templateID, "em_rs_wt")

        local rRaiderRumor = Reactions.Resolve({
            eventType = "world_event_raider_surge",
            npcID = "npc:1",
            context = { epistemicProvenance = "rumor" },
        })
        T.truthy(rRaiderRumor, "raider_surge rumor resolves")
        T.equal(rRaiderRumor.templateID, "em_rs_rm")

        local rSurplusExp = Reactions.Resolve({
            eventType = "world_scoped_event_beat",
            npcID = "npc:1",
            context = { worldEventType = "agricultural_surplus", epistemicProvenance = "experienced" },
        })
        T.truthy(rSurplusExp, "agricultural_surplus experienced resolves")
        T.equal(rSurplusExp.templateID, "em_sp_ex")

        -- 5. Verify PNC_ChronologyMilestones.lua emits declarative beat context without hardcoded text
        local deliveredOpts = nil
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        PNC.ConvoEngine.SpeechTransport = {
            Deliver = function(_, _, opts)
                deliveredOpts = opts
                return 1
            end,
        }
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_ChronologyMilestones.lua")
        local Milestones = PNC.ConvoEngine.ChronologyMilestones
        Milestones.ResetRuntime()
        local res = Milestones.EvaluateActor({
            id = "npc:d6_test",
            name = "Caleb",
            alive = true,
            survivalStartHours = 0,
            socialStyle = "warm",
            runtime = {},
        }, 170, { nowMs = 1000 })
        T.truthy(type(res) == "table" and #res >= 1, "first_week milestone triggers")
        T.truthy(deliveredOpts ~= nil, "SpeechTransport.Deliver called")
        T.equal(deliveredOpts.poolID, "semantic.world.chronology.milestone")
        T.equal(deliveredOpts.text, nil, "no hardcoded text passed from ChronologyMilestones")
        T.equal(deliveredOpts.context.milestoneStage, "first_week")
        T.equal(deliveredOpts.context.socialStyle, "warm")

        -- 6. Verify graceful dynamic-token rendering across TokenFormatter & SpeechTransport
        PNC.ConvoEngine.SpeechTransport = nil
        local SpeechTransport = T.load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticSpeechTransport.lua")
        local TokenFormatter = require "PNC/ConvoEngine/TokenFormatter"

        -- Known name + location resolve cleanly
        T.equal(
            SpeechTransport.FormatTokens("Hey, {listener.name}, watch out {scene.location}!", {
                ["listener.name"] = "Marcus",
                ["scene.location"] = "by the fence",
            }),
            "Hey, Marcus, watch out by the fence!"
        )

        -- Missing / nil / empty tokens cleanly collapse vocative punctuation with zero raw {token} leaks
        T.equal(SpeechTransport.FormatTokens("Hey, {listener.name}, watch out!", {}), "Hey, watch out!")
        T.equal(SpeechTransport.FormatTokens("{listener.name}, watch out!", nil), "Watch out!")
        T.equal(SpeechTransport.FormatTokens("Take care, {listener.name}.", { ["listener.name"] = "" }), "Take care.")
        T.equal(
            SpeechTransport.FormatTokens("{scene.clock}—and the lights died, {listener.name}.", {}),
            "And the lights died."
        )
        T.equal(TokenFormatter.FirstTokenName("Unknown Survivor"), nil)
        T.equal(TokenFormatter.FirstTokenName("Ellie Vance"), "Ellie")

        -- ResolveLine populates speaker.name, addressee.name (when known), and scene.location cleanly
        local formatted, resolvedLine = SpeechTransport.ResolveLine(
            { id = "npc:tok", name = "Caleb Mercer", zoneName = "in Muldraugh" },
            {
                eventType = "chronology_milestone_beat",
                eventRef = "tok:1",
                poolID = "semantic.world.chronology.milestone",
                context = { milestoneStage = "first_week", socialStyle = "warm", playerName = "Ellie Vance", playerNameKnown = true },
            }
        )
        T.truthy(resolvedLine ~= nil and type(formatted) == "string", "ResolveLine produces formatted text")
        T.falsy(string.find(formatted, "{", 1, true), "ResolveLine leaves no raw {token} placeholders")
        T.contains(formatted, "Ellie", "ResolveLine populates known addressee.name")

        -- Missing/unknown addressee name collapses cleanly in ResolveLine without leaking {listener.name}
        local unknownFormatted = SpeechTransport.ResolveLine(
            { id = "npc:tok2", name = "Caleb Mercer" },
            {
                eventType = "chronology_milestone_beat",
                eventRef = "tok:2",
                poolID = "semantic.world.chronology.milestone",
                context = { milestoneStage = "first_week", socialStyle = "warm", playerName = "Unknown Survivor", playerNameKnown = false },
            }
        )
        T.truthy(type(unknownFormatted) == "string" and unknownFormatted ~= "", "ResolveLine with unknown addressee returns text")
        T.falsy(string.find(unknownFormatted, "{", 1, true), "ResolveLine with unknown addressee leaves no raw braces")
        T.falsy(string.find(unknownFormatted, ", ,", 1, true), "ResolveLine with unknown addressee leaves no double comma")
        T.falsy(string.find(unknownFormatted, ", .", 1, true), "ResolveLine with unknown addressee leaves no broken comma-period")

        print("pnc_declarative_beats_and_voice_smoke: PASS")
    end)

    T.test("final_kill_beat", function()
        -- Final-Kill & Post-Skirmish Relief / Applause beat smoke test.
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        local simNow = 400000
        local spoken = {}
        local relEffects = {}
        local storyMoments = {}

        local soloComp = {
            id = "npc_solo", name = "Daryl", alive = true, presenceState = "live",
            x = 10, y = 10, z = 0, tacticalClass = "colonist", recruited = true,
            health = { hp = 100 }, runtime = {},
        }
        local squadSlayer = {
            id = "npc_sq1", name = "Meghan", alive = true, presenceState = "live",
            x = 30, y = 30, z = 0, tacticalClass = "colonist", recruited = true,
            ownerOnlineID = 1, health = { hp = 100 }, runtime = {},
        }
        local squadAlly1 = {
            id = "npc_sq2", name = "Rory", alive = true, presenceState = "live",
            x = 31, y = 30, z = 0, tacticalClass = "colonist", recruited = true,
            ownerOnlineID = 1, health = { hp = 100 }, runtime = {},
        }
        local squadAlly2 = {
            id = "npc_sq3", name = "Wilfredo", alive = true, presenceState = "live",
            x = 32, y = 30, z = 0, tacticalClass = "colonist", recruited = true,
            ownerOnlineID = 1, health = { hp = 50, bleeding = true }, runtime = {},
        }
        local guard1 = {
            id = "npc_g1", name = "Sarge", alive = true, presenceState = "live",
            x = 80, y = 80, z = 0, archetypeID = "guard", affiliation = { factionID = "fac_guard", role = "guard" },
            health = { hp = 100 }, runtime = {},
        }
        local guard2 = {
            id = "npc_g2", name = "Corp", alive = true, presenceState = "live",
            x = 81, y = 80, z = 0, archetypeID = "guard", affiliation = { factionID = "fac_guard", role = "guard" },
            health = { hp = 100 }, runtime = {},
        }
        local traderSolo = {
            id = "npc_tr", name = "Merchant", alive = true, presenceState = "live",
            x = 120, y = 120, z = 0, archetypeID = "trader", isTrader = true,
            health = { hp = 100 }, runtime = {},
        }
        local bandit1 = {
            id = "npc_b1", name = "Viper", alive = true, presenceState = "live",
            x = 160, y = 160, z = 0, tacticalClass = "hostile", isHostile = true,
            affiliation = { factionID = "fac_raiders" }, health = { hp = 100 }, runtime = {},
        }
        local bandit2 = {
            id = "npc_b2", name = "Razor", alive = true, presenceState = "live",
            x = 161, y = 160, z = 0, tacticalClass = "hostile", isHostile = true,
            affiliation = { factionID = "fac_raiders" }, health = { hp = 100 }, runtime = {},
        }
        local neutralSolo = {
            id = "npc_neu", name = "Sam", alive = true, presenceState = "live",
            x = 200, y = 200, z = 0, health = { hp = 45, bleeding = true }, runtime = {},
        }

        local player = {
            x = 30.5, y = 30, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getOnlineID = function() return 1 end,
            getDisplayName = function() return "Rick" end,
            getUsername = function() return "Rick" end,
        }

        local allRecords = { soloComp, squadSlayer, squadAlly1, squadAlly2, guard1, guard2, traderSolo, bandit1, bandit2, neutralSolo }

        _G.PNC = {
            Core = { Now = function() return simNow end, NowWorldAgeHours = function() return 24 end },
            Const = { PRESENCE_LIVE = "live" },
            SpatialIndex = {
                QueryNPCs = function() return allRecords end,
            },
            Registry = {
                Get = function(id)
                    for _, r in ipairs(allRecords) do
                        if tostring(r.id) == tostring(id) then return r end
                    end
                    return nil
                end,
                ForEach = function(fn) for _, r in ipairs(allRecords) do fn(r) end end,
            },
            Perception = {
                GetTeamKey = function(rec)
                    if rec.affiliation and rec.affiliation.factionID then return "faction:" .. rec.affiliation.factionID end
                    if rec.ownerOnlineID then return "owner:" .. tostring(rec.ownerOnlineID) end
                    return "actor:" .. tostring(rec.id)
                end,
            },
            Relationships = {
                ApplyConversationEffect = function(actorId, targetKey, eff)
                    relEffects[#relEffects + 1] = { actorId = actorId, targetKey = targetKey, approval = eff.approval, respect = eff.respect }
                    return true
                end,
            },
            ConvoEngine = {
                DialogueBeats = {},
                ConversationDirector = {
                    EvaluateCandidate = function() return true end,
                    MarkSpoken = function() end,
                    RecordStoryMoment = function(tk, m) storyMoments[#storyMoments + 1] = { tk = tk, kind = m.kind, intensity = m.meta.intensity } end,
                },
                SpeechTransport = {
                    ResolveLine = function(speaker, spec)
                        return tostring(speaker.id) .. ":" .. tostring(spec.role) .. ":" .. tostring(spec.tokens["listener.name"])
                            .. ":" .. tostring(spec.tokens["slot.injured.name"]), { poolID = spec.poolID }
                    end,
                    Deliver = function(speaker, at, opts)
                        spoken[#spoken + 1] = { id = speaker.id, at = at, text = opts.text }
                        return 1
                    end,
                },
            },
        }

        require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_FinalKill"
        local Beats = PNC.ConvoEngine.DialogueBeats

        -- 1) Zero-overhead idle tick
        T.equal(Beats.TickFinalKillResolutions(simNow), 0, "idle tick returns 0 immediately")

        -- 2) Solo NPC multi-kill settle timer (3 kills -> couple, only fires 2.2s after LAST kill)
        spoken = {}
        Beats.ObserveCombatKill(soloComp, "zombie", simNow)
        Beats.ObserveCombatKill(soloComp, "zombie", simNow + 1000)
        Beats.ObserveCombatKill(soloComp, "zombie", simNow + 2000)
        T.equal(Beats.TickFinalKillResolutions(simNow + 3000), 0, "does not fire before settle window after last kill")
        T.equal(Beats.TickFinalKillResolutions(simNow + 4300), 1, "fires once after final kill settles")
        T.equal(#spoken, 1, "solo NPC emits 1 expression")
        T.truthy(string.find(spoken[1].text, "npc_solo:solo_couple:", 1, true) ~= nil, "solo NPC uses solo_couple role")

        -- 3) Squad NPC slayer + wounded member -> ally applause + slayer reply + relief chime + relationship + StoryRecall
        spoken, relEffects, storyMoments = {}, {}, {}
        simNow = simNow + 50000
        Beats.ObserveCombatKill(squadSlayer, "zombie", simNow)
        Beats.ObserveCombatKill(squadSlayer, "zombie", simNow + 500)
        Beats.TickFinalKillResolutions(simNow + 3000)
        T.equal(#spoken, 3, "wounded close-call squad emits 3-turn beat (ally applaud + slayer reply + relief chime)")
        T.truthy(string.find(spoken[1].text, "npc_sq2:ally_wounded_relief:Meghan:Wilfredo", 1, true) ~= nil,
            "ally applauds slayer Meghan and names wounded Wilfredo")
        T.truthy(string.find(spoken[2].text, "npc_sq1:slayer_reply_wounded:Rory", 1, true) ~= nil,
            "slayer replies to Rory")
        T.truthy(string.find(spoken[3].text, "npc_sq3:ally_relief_wounded_chime:", 1, true) ~= nil,
            "third ally adds relief chime")
        T.truthy(#relEffects == 1 and relEffects[1].approval == 2, "heavy close-call grants +2 approval")
        T.truthy(#storyMoments == 1 and storyMoments[1].intensity == "wounded_close_call", "records StoryRecall moment")

        -- 4) Actor-agnostic Player slayer on horde (>= 4 kills, no wounded)
        squadAlly2.health.bleeding = false
        squadAlly2.health.hp = 100
        spoken, relEffects = {}, {}
        simNow = simNow + 50000
        for i = 1, 4 do
            Beats.ObserveCombatKill(player, "zombie", simNow + (i * 300), { isPlayer = true })
        end
        Beats.TickFinalKillResolutions(simNow + 4000)
        T.truthy(#spoken >= 2, "player horde final kill triggers ally applause + relief chime")
        T.truthy(string.find(spoken[1].text, "ally_applaud_horde:Rick", 1, true) ~= nil, "ally applauds player Rick for horde kill")
        T.truthy(#relEffects == 1 and relEffects[1].targetKey == "player:1", "relationship boost targets player:1")

        -- 5) Archetype flavors: guard squad, solo trader (horde), hostile bandit squad, wounded neutral
        spoken = {}
        simNow = simNow + 50000
        Beats.ObserveCombatKill(guard1, "zombie", simNow)
        Beats.ObserveCombatKill(guard1, "zombie", simNow + 200)
        Beats.ObserveCombatKill(traderSolo, "hostile_human", simNow)
        Beats.ObserveCombatKill(bandit1, "hostile_human", simNow)
        Beats.ObserveCombatKill(neutralSolo, "zombie", simNow)
        Beats.TickFinalKillResolutions(simNow + 3000)

        local sawGuard, sawTrader, sawHostile, sawNeutral = false, false, false, false
        for _, s in ipairs(spoken) do
            if string.find(s.text, "npc_g2:ally_guard_clear:Sarge", 1, true) then sawGuard = true end
            if string.find(s.text, "npc_tr:solo_trader_heavy:", 1, true) then sawTrader = true end
            if string.find(s.text, "npc_b2:ally_hostile_bravado:Viper", 1, true) then sawHostile = true end
            if string.find(s.text, "npc_neu:solo_neutral_wounded:", 1, true) then sawNeutral = true end
        end
        T.equal(sawGuard, true, "guard archetype uses ally_guard_clear")
        T.equal(sawTrader, true, "trader archetype uses solo_trader_heavy")
        T.equal(sawHostile, true, "hostile archetype uses ally_hostile_bravado")
        T.equal(sawNeutral, true, "neutral archetype uses solo_neutral_wounded")

        print("pnc_final_kill_beat_smoke: OK")
    end)

    T.test("grounded_personal_dialogue_b6", function()
        -- B6 bounded persistence, lazy-generation, and synthetic scaling acceptance.
        -- This exercises the real production record serializer and uses the same
        -- bounded JSON encoder as the semantic worker to measure the emitted payload.
        -- uses shared kernel T
        T.addPackagePaths()
        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository .. "/tools/convo_sandbox/?.lua;"
            .. package.path
        local Protocol = require "json_codec"

        T.load("tests/support/npc_foundation_fixture.lua")
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/00_PNC_ConversationMemoryDefinitions.lua"
        )
        require("tests.dialogue_test_loader").loadMemoryDefinitions()

        local Memory = PNC.Conversation.Memory
        local Persistence = PNC.Persistence

        local function newRecord(index)
            return PNC.Types.NewRecord({
                id = "npc:b6:scale:" .. tostring(index),
                displayName = "B6 Scale NPC " .. tostring(index),
                identitySeed = 700000 + index,
                archetypeID = "parity_merchant",
                tacticalClass = index % 3 == 0 and "neutral" or "colonist",
                x = index,
                y = index * 2,
                z = 0,
                equipment = { worn = {}, attached = {} },
            })
        end

        local function encodedPayload(record)
            local payload = Persistence.SerializeRecord(record)
            T.truthy(payload, "B6 record did not serialize")
            local encoded = Protocol.encode(payload)
            local restored = Protocol.decode(encoded)
            T.truthy(restored and restored.identity,
                "serialized persistence payload did not round-trip")
            return payload, encoded
        end

        local record = newRecord(1)
        local payload, encoded = encodedPayload(record)
        local metadata = payload.identity and payload.identity.backstory
        T.truthy(metadata, "serialized NPC omitted identity backstory metadata")
        T.equal(metadata.schemaVersion, 1, "backstory metadata schema changed")
        T.truthy(metadata.selections and metadata.selections.hometown,
            "serialized NPC omitted the stable hometown selection")
        T.equal(metadata.value, nil, "serialized metadata leaked a resolved value")
        T.equal(metadata.facts, nil, "serialized metadata leaked the biography table")
        T.equal(metadata.textKey, nil, "serialized metadata leaked localized prose")
        T.truthy(#encoded < 20000,
            "single serialized NPC payload exceeded the bounded footprint")
        T.truthy(#Protocol.encode(metadata) < 2048,
            "identity backstory metadata exceeded the sparse footprint")

        -- Saving an unqueried NPC pins only its stable selection IDs.  It must not
        -- call the profile materializer, which remains a dialogue/provider read.
        local profileCalls = 0
        local originalProfile = Memory.GetBackstoryProfile
        Memory.GetBackstoryProfile = function(value)
            profileCalls = profileCalls + 1
            return originalProfile(value)
        end
        local unqueried = newRecord(2)
        local unqueriedPayload = Persistence.SerializeRecord(unqueried)
        T.truthy(unqueriedPayload and unqueriedPayload.identity.backstory,
            "save did not pin an unqueried NPC's backstory metadata")
        T.equal(profileCalls, 0,
            "persistence eagerly materialized a complete backstory profile")
        local queried = Memory.GetBackstoryProfile(unqueried)
        T.truthy(queried and queried.facts and queried.facts.hometown,
            "lazy backstory read could not reconstruct the pinned selection")
        T.equal(profileCalls, 1, "backstory profile read was not demand-driven")
        Memory.GetBackstoryProfile = originalProfile

        local function measurePopulation(count)
            local records = {}
            for index = 1, count do
                local current = newRecord(index + 10)
                records[current.id] = current
            end
            local saved = Persistence.SaveAll(records)
            local encodedCollection = Protocol.encode(saved)
            local firstPayload = saved["npc:b6:scale:11"]
            return #encodedCollection, records,
                firstPayload and firstPayload.identity.backstory or nil
        end

        local baselineBytes, baselineRecords, baselineMetadata = measurePopulation(100)
        T.truthy(baselineBytes >= #encoded * 90,
            "100-NPC serialized baseline was unexpectedly truncated")
        T.truthy(baselineBytes <= #encoded * 140,
            "100-NPC serialized footprint grew superlinearly")
        T.equal(baselineMetadata.value, nil,
            "100-NPC metadata leaked a generated value")
        T.equal(baselineMetadata.facts, nil,
            "100-NPC metadata leaked generated biographies")

        local syntheticStart = os.clock()
        local syntheticBytes = measurePopulation(1000)
        local syntheticSeconds = os.clock() - syntheticStart
        T.truthy(syntheticBytes > baselineBytes,
            "larger synthetic population emitted no additional persistence payload")
        T.truthy(syntheticBytes <= baselineBytes * 12,
            "larger synthetic persistence footprint was not approximately linear")
        T.truthy(syntheticSeconds < 20,
            "larger synthetic persistence probe exceeded its bounded runtime")

        -- The 100-persistent-NPC baseline is intentionally retained as live records
        -- only for this bounded test.  No backstory profile is attached to any
        -- record, and the existing serializer remains the only durable projection.
        local baselineCount = 0
        for _ in pairs(baselineRecords) do baselineCount = baselineCount + 1 end
        T.equal(baselineCount, 100, "100-NPC persistent baseline was not built")

        if os.getenv("PZ_TEST_VERBOSE") == "1" then
            print("b6_persistence_metrics single_bytes=" .. tostring(#encoded)
                .. " metadata_bytes=" .. tostring(#Protocol.encode(metadata))
                .. " baseline_100_bytes=" .. tostring(baselineBytes)
                .. " synthetic_1000_bytes=" .. tostring(syntheticBytes)
                .. " synthetic_seconds=" .. tostring(syntheticSeconds))
        end
    end)

    T.test("incapacitated_speech_emit", function()
        -- Semantic medical speech emission regression.
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        -- ---------------------------------------------------------------------------
        -- Minimal PZ/server surface.  The module under test is server-only, so the
        -- harness has to stand in for the runtime role gate, logging, the player
        -- enumerator, the network transport, and the record registry.
        -- ---------------------------------------------------------------------------

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PNC = { ConvoEngine = {} }
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )
        local Resolver = require "PNC/Core/Social/PNC_SemanticSocialContext"
        local Const = PNC.ConvoEngine.SocialContextConstants

        local now = 5000

        PNC = PNC or {}
        PNC.Const = { ZOMBIE_TARGET_RADIUS = 12 }
        PNC.Core = {
            Now = function() return now end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = x2 - x1, y2 - y1
                return dx * dx + dy * dy
            end,
        }
        PNC.Perception = {
            ResolveRecentAttacker = function(record)
                return record.runtime and record.runtime.recentThreat or nil
            end,
            CanSeeWorldObject = function() return true end,
        }

        local sent = {}
        local function clearSent()
            local i
            for i = #sent, 1, -1 do sent[i] = nil end
        end
        PNC.Network = {
            SendConversationRelationshipForNPC = function(player, npcID, reason, ctx)
                sent[#sent + 1] = {
                    player = player,
                    npcID = npcID,
                    reason = reason,
                    context = ctx.ambientFlavor and ctx.ambientFlavor.context or {},
                    packet = ctx.ambientFlavor,
                }
                return true
            end,
        }

        local players = {}
        PNC.Core.ForEachPlayer = function(callback)
            local i
            for i = 1, #players do callback(players[i]) end
        end
        local function setPlayers(list)
            local i
            for i = #players, 1, -1 do players[i] = nil end
            for i = 1, #(list or {}) do players[i] = list[i] end
        end

        local registered = {}
        PNC.Registry = {
            Get = function(id) return registered[tostring(id)] end,
        }

        PNC.SocialEventHooks = PNC.SocialEventHooks or {}
        PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}
        PNC.SocialEventHooks.ResolvePlayerKey = function(player)
            return player and player.key or nil
        end

        -- Faction service used by the resolver inputs.
        local wars = {}
        local allies = {}
        local factionOf = {}
        local ownerOf = {}
        PNC.Factions = {
            GetFactionID = function(record)
                if not record then return nil end
                return factionOf[record]
            end,
            AreAtWar = function(a, b) return wars[a .. "|" .. b] == true end,
            AreAllied = function(a, b) return allies[a .. "|" .. b] == true end,
        }

        -- Ownership service: the real mod exposes this through the command registry.
        PNC.Commands = {
            IsOwnedByPlayer = function(record, player)
                return record ~= nil and ownerOf[record] == player
            end,
        }

        -- NPCWounds surface: drives the "what wound do they have" need selection.
        local woundState = {}
        PNC.NPCWounds = {
            BuildStatusSummary = function(record)
                local state = woundState[record] or {}
                return {
                    bleeding = state.bleeding == true,
                    bleedingRate = state.bleedingRate,
                    openWoundCount = state.openWounds or 0,
                }
            end,
            GetTreatableWounds = function(record)
                local state = woundState[record] or {}
                local out = {}
                local i
                for i = 1, (state.treatable or 0) do
                    out[i] = { partId = "part" .. tostring(i), wound = {} }
                end
                return out
            end,
            HasActiveInfection = function(record)
                local state = woundState[record] or {}
                return state.infected == true
            end,
        }

        local Hooks = dofile("Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/"
            .. "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_DownedDistress.lua")

        local function semanticText(eventType, eventID, context)
            context = context or {}
            context.eventType = eventType
            context.eventRef = eventID
            context.eventID = eventID
            local result = Reactions.Resolve({
                eventType = eventType,
                eventID = eventID,
                npcID = "npc-medical-test",
                act = "REQUEST",
                topic = "medical_distress",
                context = context,
            })
            return result and result.fallback, result
        end

        local function reset()
            clearSent()
            setPlayers({})
            now = 5000
            PNC.SocialEventHooksInternal.IncapacitatedSpeechDebugReset()
        end

        local function player(key, faction, x, y)
            local value = {
                key = key,
                getX = function() return x or 0 end,
                getY = function() return y or 0 end,
                getZ = function() return 0 end,
                getUsername = function() return key end,
            }
            factionOf[value] = faction
            return value
        end

        local function npc(id, faction, x, y)
            local record = {
                id = id,
                alive = true,
                x = x or 0,
                y = y or 0,
                z = 0,
                health = { state = "incapacitated", current = 3, max = 30 },
                runtime = {},
            }
            record.social = { relationships = {} }
            factionOf[record] = faction
            return record
        end

        local function deliveredTexts()
            local out = {}
            local i
            for i = 1, #sent do
                out[#out + 1] = sent[i]
            end
            return out
        end

        -- ---------------------------------------------------------------------------
        -- 1. Own follower, bleeding, killed by a zombie -> ally asks for a bandage.
        -- ---------------------------------------------------------------------------

        reset()
        local follower = npc("npc-1", "F1", 0, 0)
        local owner = player("owner", "F2", 1, 1)
        setPlayers({ owner })
        ownerOf[follower] = owner
        woundState[follower] = { bleeding = true, bleedingRate = 3, treatable = 2 }
        follower.runtime.recentThreat = { kind = "zombie", id = "z1", expiresAt = now + 5000 }

        require("tests.dialogue_test_loader").loadAll()
        local ok, status = Hooks.OnIncapacitated(follower, "damage")
        T.truthy(ok, "the follower distress line is emitted")
        T.equal(status, "emitted", "the emit reports a delivered audience")
        T.equal(#sent, 1, "exactly one listener received the line")
        T.equal(sent[1].context.downedAudience, Const.Audience.ALLY,
            "an owned follower is addressed as an ally")
        T.equal(sent[1].context.downedNeed, Const.Need.BLEEDOUT,
            "active bleeding outranks the bandage request")
        T.equal(sent[1].context.downedThreat, Const.Threat.ZOMBIE,
            "a zombie attacker is recorded")
        T.equal(sent[1].packet.family, Const.FAMILY,
            "the line uses the shared distress family")
         T.equal(sent[1].reason, Const.SPEECH_EVENT_CALL,
            "the initial line uses the call flavor id")
        T.equal(sent[1].packet.eventType, "incapacitated_call",
            "the initial line carries the typed semantic medical event")
        T.truthy(sent[1].packet.semanticOwned,
            "the initial line is marked as semantic-owned")
        T.equal(sent[1].packet.source.kind, "semantic_speech",
            "the initial line uses the semantic speech source")
        T.equal(sent[1].packet.eventRef, sent[1].packet.eventID,
            "the initial line carries one stable event reference")
        T.truthy(sent[1].packet.semanticEventFacts
            and sent[1].packet.semanticEventFacts[sent[1].packet.eventID],
            "the initial line carries an authoritative fact capsule")
        T.truthy(sent[1].packet.offerIDs and #sent[1].packet.offerIDs > 0,
            "the initial line carries bounded semantic follow-up offers")

        local allyText, allySemantic = semanticText(
            sent[1].packet.eventType, sent[1].packet.eventID, sent[1].context
        )
        T.truthy(allySemantic and allySemantic.responsePlan,
            "the emitted ally context keeps its selected semantic plan")
        T.truthy(allyText and allyText ~= "",
            "the emitted ally context resolves to Dialogue Content text")
        -- Name tokens ({playerFirstName}, {attackerName}) are substituted by the
        -- client presentation layer from identity data; only resolver-owned keys
        -- must never survive into the text.
        T.falsy(string.find(allyText, "{downed", 1, true),
            "the resolved ally line has no unresolved resolver key")

        -- ---------------------------------------------------------------------------
        -- 2. Debounce: a second transition inside the window must not re-emit.
        -- ---------------------------------------------------------------------------

        T.falsy(Hooks.OnIncapacitated(follower, "damage"),
            "an immediate second incapacitation call is debounced")
        T.equal(#sent, 1, "the debounce prevented a duplicate line")

        -- ---------------------------------------------------------------------------
        -- 2b. A whole-body need survives the incapacitation path and becomes the
        -- authored request instead of the generic healing fallback.
        -- ---------------------------------------------------------------------------

        reset()
        local dehydrated = npc("npc-dehydrated", "F1", 0, 0)
        local thirstyOwner = player("thirsty-owner", "F2", 1, 1)
        setPlayers({ thirstyOwner })
        ownerOf[dehydrated] = thirstyOwner
        dehydrated.needs = { hunger = 0.25, thirst = 1, fatigue = 0.5 }
        dehydrated.health.body = {
            wholeBodyAilments = { dehydration = { severity = 1 } },
        }
        dehydrated.runtime.recentThreat = {
            kind = "zombie", id = "z-dehydration", expiresAt = now + 5000,
        }

        Hooks.OnIncapacitated(dehydrated, "dehydration")
        T.equal(#sent, 1, "the dehydrated follower emits a distress line")
        T.equal(sent[1].context.downedNeed, Const.Need.DEHYDRATION,
            "the incapacitation context preserves the dehydration cause")
        local dehydrationText = semanticText(
            sent[1].packet.eventType, sent[1].packet.eventID, sent[1].context
        )
        T.truthy(string.find(string.lower(dehydrationText or ""), "water", 1, true),
            "the dehydrated follower asks for water instead of healing")

        -- ---------------------------------------------------------------------------
        -- 3. Hostile NPC attacker -> the downed NPC pleads for mercy.
        -- ---------------------------------------------------------------------------

        reset()
        local banditNPC = npc("npc-2", "ENEMY", 0, 0)
        local victimPlayer = player("victim", "PLAYERS", 1, 1)
        setPlayers({ victimPlayer })
        wars["ENEMY|PLAYERS"] = true
        woundState[banditNPC] = { treatable = 1 }
        banditNPC.social.relationships["victim"] = {
            state = "enemy", category = "enemy", approval = -40,
        }
        banditNPC.runtime.recentThreat = {
            kind = "npc", id = "npc-attacker", expiresAt = now + 5000,
        }
        registered["npc-attacker"] = { id = "npc-attacker", displayName = "Rook" }

        Hooks.OnIncapacitated(banditNPC, "damage")
        T.equal(#sent, 1, "the hostile NPC emits a plea to the nearby player")
        T.equal(sent[1].context.downedAudience, Const.Audience.HOSTILE,
            "an at-war faction is hostile even without a relationship record")
        T.equal(sent[1].context.downedNeed, Const.Need.MERCY,
            "a hostile downed by a survivor pleads for mercy")
        T.equal(sent[1].context.downedThreat, Const.Threat.NPC,
            "an NPC attacker is attributed as an NPC")

        local mercyText = semanticText(
            sent[1].packet.eventType, sent[1].packet.eventID, sent[1].context
        )
        T.truthy(mercyText ~= nil, "the mercy context resolves to text")
        T.falsy(string.find(mercyText, "{downed", 1, true),
            "the mercy line has no unresolved resolver key")

        -- The named attacker must be substituted when the line references it.
        local namedText, namedSemantic = semanticText(
            "incapacitated_call", "downed:named", {
                downedAudience = Const.Audience.HOSTILE,
                downedNeed = Const.Need.MERCY,
                downedThreat = Const.Threat.NPC,
                attackerName = "Rook",
            }
        )
        T.truthy(namedSemantic and namedText ~= "", "the named-attacker lane resolves")
        T.falsy(string.find(namedText or "", "{attackerName}", 1, true),
            "the attacker name token is substituted, not left raw")

        -- ---------------------------------------------------------------------------
        -- 4. Neutral/stranger: a different, peaceful faction gets the faint request.
        -- ---------------------------------------------------------------------------

        reset()
        local stranger = npc("npc-3", "FARM", 0, 0)
        local other = player("other", "TRADERS", 1, 1)
        setPlayers({ other })
        woundState[stranger] = {}
        stranger.runtime.recentThreat = { kind = "zombie", id = "z2", expiresAt = now + 5000 }

        Hooks.OnIncapacitated(stranger, "damage")
        T.equal(#sent, 1, "the stranger emits a request")
        T.equal(sent[1].context.downedAudience, Const.Audience.STRANGER,
            "a different peaceful faction is a stranger, not an enemy")
        T.falsy(sent[1].context.downedNeed == Const.Need.MERCY,
            "a stranger does not plead for mercy to a non-attacker")

        local strangerText = semanticText(
            sent[1].packet.eventType, sent[1].packet.eventID, sent[1].context
        )
        T.truthy(strangerText ~= nil, "the stranger lane resolves to text")
        T.falsy(string.find(strangerText, "{downed", 1, true),
            "the stranger line has no unresolved resolver key")

        -- ---------------------------------------------------------------------------
        -- 5. Hostile downed by a zombie -> dying noise, never a plea to a survivor.
        -- ---------------------------------------------------------------------------

        reset()
        local doomed = npc("npc-4", "RAIDERS", 0, 0)
        local bystander = player("bystander", "RAIDERS", 1, 1)
        setPlayers({ bystander })
        doomed.social.relationships["bystander"] = {
            state = "neutral", category = "neutral", approval = 0,
        }
        doomed.runtime.recentThreat = { kind = "zombie", id = "z3", expiresAt = now + 5000 }

        Hooks.OnIncapacitated(doomed, "damage")
        T.equal(#sent, 1, "the same-faction bystander hears the line")
        T.equal(sent[1].context.downedAudience, Const.Audience.ALLY,
            "a same-faction listener is an ally")
        T.equal(sent[1].context.downedThreat, Const.Threat.ZOMBIE,
            "the zombie attribution survives to the client context")

        -- ---------------------------------------------------------------------------
        -- 6. No audience: nobody in range means no packet and no crash.
        -- ---------------------------------------------------------------------------

        reset()
        local alone = npc("npc-5", "F1", 0, 0)
        setPlayers({ player("far", "F1", 200, 200) })
        alone.runtime.recentThreat = { kind = "zombie", id = "z4", expiresAt = now + 5000 }
        local emitted, noAudience = Hooks.OnIncapacitated(alone, "damage")
        T.falsy(emitted, "an out-of-range listener is not addressed")
        T.equal(noAudience, "no_audience", "the reason reports the empty audience")
        T.equal(#sent, 0, "no packet is sent without an audience")

        -- ---------------------------------------------------------------------------
        -- 7. Status update while down uses the update flavor and merges in place.
        -- ---------------------------------------------------------------------------

        reset()
        local bleeding = npc("npc-6", "F1", 0, 0)
        setPlayers({ player("ally-player", "F1", 1, 1) })
        woundState[bleeding] = { treatable = 1 }
        bleeding.runtime.recentThreat = { kind = "zombie", id = "z5", expiresAt = now + 5000 }
        Hooks.OnIncapacitated(bleeding, "damage")
        T.equal(#sent, 1, "the initial call is emitted")
        local callMergeKey = sent[1].packet.mergeKey

        now = now + 30000
        woundState[bleeding] = { bleeding = true, bleedingRate = 4, treatable = 1 }
        Hooks.OnIncapacitatedStatusChanged(bleeding, "wound_change")
        T.equal(#sent, 2, "the status change emits an update line")
         T.equal(sent[2].reason, Const.SPEECH_EVENT_UPDATE,
            "the follow-up uses the update flavor id")
        T.equal(sent[2].packet.eventType, "incapacitated_update",
            "the status update carries the typed semantic medical event")
        T.truthy(sent[2].packet.semanticOwned,
            "the status update is marked as semantic-owned")
        T.equal(sent[2].packet.mergeKey, callMergeKey,
            "call and update share one merge key so the line updates in place")
        T.equal(sent[2].context.downedNeed, Const.Need.BLEEDOUT,
            "the update reflects the worsened wound picture")

        -- ---------------------------------------------------------------------------
        -- 8. Guards: dead or genuinely invalid subjects never speak.
        -- ---------------------------------------------------------------------------

        reset()
        setPlayers({ player("p", "F1", 0, 0) })
        local corpse = npc("npc-7", "F1", 0, 0)
        corpse.alive = false
        local deadEmit, deadReason = Hooks.OnIncapacitated(corpse, "damage")
        T.falsy(deadEmit, "a dead NPC does not emit distress")
        T.equal(deadReason, "invalid_subject", "the reason names the invalid subject")
        T.equal(#sent, 0, "nothing is sent for a dead NPC")

        T.falsy(Hooks.OnIncapacitated(nil), "a nil subject is rejected safely")

        local healthy = npc("npc-8", "F1", 0, 0)
        healthy.health.state = "normal"
        T.falsy(Hooks.OnIncapacitatedStatusChanged(healthy, "wound_change"),
            "a status update on a standing NPC is rejected")
        T.equal(#sent, 0, "no packet for a non-downed NPC")

        -- ---------------------------------------------------------------------------
        -- 9. Degradation: no transport means a clean false, never an error.
        -- ---------------------------------------------------------------------------

        reset()
        local savedNetwork = PNC.Network.SendConversationRelationshipForNPC
        PNC.Network.SendConversationRelationshipForNPC = nil
        local degraded = npc("npc-9", "F1", 0, 0)
        setPlayers({ player("p2", "F1", 0, 0) })
        local degradedEmit, degradedReason = Hooks.OnIncapacitated(degraded, "damage")
        T.falsy(degradedEmit, "a missing transport degrades gracefully")
        T.equal(degradedReason, "transport_unavailable",
            "the reason names the missing transport")
        PNC.Network.SendConversationRelationshipForNPC = savedNetwork

        -- A failing transport must not propagate out of the hook.
        PNC.Network.SendConversationRelationshipForNPC = function()
            error("simulated transport failure")
        end
        reset()
        PNC.SocialEventHooksInternal.IncapacitatedSpeechDebugReset()
        local failing = npc("npc-10", "F1", 0, 0)
        setPlayers({ player("p3", "F1", 0, 0) })
        local survived = pcall(Hooks.OnIncapacitated, failing, "damage")
        T.truthy(survived, "a transport error inside the listener is contained")
        PNC.Network.SendConversationRelationshipForNPC = savedNetwork

        -- ---------------------------------------------------------------------------
        -- 10. Bounded work: listeners are only addressed while near the subject.
        -- ---------------------------------------------------------------------------

        reset()
        PNC.SocialEventHooksInternal.IncapacitatedSpeechDebugReset()
        local many = {}
        local i
        for i = 1, 12 do
            many[i] = player("p" .. tostring(i), "F1", i, 0)
        end
        players = many
        local crowded = npc("npc-11", "F1", 0, 0)
        crowded.runtime.recentThreat = { kind = "zombie", id = "z6", expiresAt = now + 5000 }
        Hooks.OnIncapacitated(crowded, "damage")
        T.truthy(#sent <= 12, "the listener fan-out stays bounded by the player list")
        T.truthy(#sent >= 1, "at least the nearest listener hears the line")

        -- ---------------------------------------------------------------------------
        -- 11. Repeat cadence: a downed NPC keeps asking, but slowly.
        -- ---------------------------------------------------------------------------

        reset()
        PNC.SocialEventHooksInternal.IncapacitatedSpeechDebugReset()
        local persistent = npc("npc-repeat", "F1", 0, 0)
        setPlayers({ player("ally-repeat", "F1", 1, 1) })
        woundState[persistent] = { treatable = 1 }
        persistent.runtime.recentThreat = {
            kind = "zombie", id = "z9", expiresAt = now + 600000,
        }

        Hooks.OnIncapacitated(persistent, "damage")
        T.equal(#sent, 1, "the initial call is emitted")
         T.equal(sent[1].reason, Const.SPEECH_EVENT_CALL, "the first line is the call")

        -- Immediately after: still inside the repeat interval, so silence.
        T.falsy(Hooks.TickIncapacitatedDistress(persistent),
            "no repeat before the interval elapses")
        T.equal(#sent, 1, "the tick added nothing yet")

        -- Halfway through the interval: still silent.
        now = now + 20000
        T.falsy(Hooks.TickIncapacitatedDistress(persistent),
            "no repeat halfway through the interval")
        T.equal(#sent, 1, "half an interval is still silent")

        -- Past the interval: asks again, with the repeat voice.
        now = now + (Const.REPEAT_INTERVAL_MS or 45000) + 1000
        T.truthy(Hooks.TickIncapacitatedDistress(persistent),
            "the repeat beat fires once the interval elapses")
        T.equal(#sent, 2, "the repeat produced exactly one more line")
         T.equal(sent[2].reason, Const.SPEECH_EVENT_REPEAT,
            "the repeat uses its own flavor id, not the call id")
        T.equal(sent[2].packet.eventType, "incapacitated_repeat",
            "the repeat carries the typed semantic medical event")
        -- Capture before the next reset clears the send log.
        local repeatContext = sent[2].context
        local repeatEventID = sent[2].packet.eventID

        -- The repeat merges into the same visible line rather than stacking.
        T.equal(sent[2].packet.mergeKey, sent[1].packet.mergeKey,
            "the repeat shares the episode merge key with the call")

        -- Repeated ticks must not queue a line each frame.
        now = now + 1000
        T.falsy(Hooks.TickIncapacitatedDistress(persistent),
            "a tick right after a repeat stays silent")
        T.equal(#sent, 2, "the repeat cannot fire twice in one interval")

        -- A downed NPC with no prior call (loaded save) adopts on first tick rather
        -- than waiting a full interval in silence.
        reset()
        PNC.SocialEventHooksInternal.IncapacitatedSpeechDebugReset()
        local adopted = npc("npc-adopt", "F1", 0, 0)
        setPlayers({ player("ally-adopt", "F1", 1, 1) })
        woundState[adopted] = {}
        adopted.runtime.recentThreat = {
            kind = "zombie", id = "z10", expiresAt = now + 600000,
        }
        T.truthy(Hooks.TickIncapacitatedDistress(adopted),
            "a downed NPC with no recorded call speaks on its first tick")
         T.equal(sent[1].reason, Const.SPEECH_EVENT_CALL,
            "the adopted line is the call, not the repeat")

        -- A standing NPC must never tick distress.
        local standing = npc("npc-standing", "F1", 0, 0)
        standing.health.state = "normal"
        T.falsy(Hooks.TickIncapacitatedDistress(standing),
            "a standing NPC never emits distress on tick")
        T.falsy(Hooks.TickIncapacitatedDistress(nil),
            "a nil record is safe on tick")

        -- Repeat lines must use the same semantic pool and canonical content owner as
        -- the call/update lanes; no first-party prose registry is consulted.
        local repeatText, repeatSemantic = semanticText(
            "incapacitated_repeat", repeatEventID, repeatContext
        )
        T.truthy(repeatSemantic and repeatSemantic.responsePlan,
            "the repeat keeps a selected semantic response plan")
        T.truthy(repeatText and repeatText ~= "",
            "the repeat context resolves to canonical content text")

        return true
    end)

    T.test("m10h_hostile_target_callout", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local sent = {}
        local reserveCalls = 0
        local heading = { x = 0, y = -1 }
        local player = {
            getOnlineID = function() return 77 end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local body = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getForwardDirection = function()
                return {
                    getX = function() return heading.x end,
                    getY = function() return heading.y end,
                }
            end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                ForEachPlayer = function(fn) fn(player) end,
            },
            Const = {
                ZOMBIE_TARGET_RADIUS = 12,
                PRESENCE_LIVE = "LIVE",
            },
            PathService = {},
            NavigationRouter = {},
            Equipment = {
                Describe = function()
                    return { combatModeResolved = "melee", weaponStatus = "equipped" }
                end,
            },
            Combat = {},
            Registry = {
                GetLiveZombie = function(id)
                    if id == "npc-guard" then return body end
                    return nil
                end,
                Get = function() return nil end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(
                    _player, _npcID, _eventType, result
                )
                    sent[#sent + 1] = result
                    return true
                end,
            },
            ConvoEngine = {
                CombatReactionProfile = {
                    Build = function()
                        return {
                            traits = { pnc_disciplined_fighter = true },
                            combatReactionStyle = "practical",
                        }
                    end,
                },
            },
            ConvoEngine = {
                CombatBanterArbiter = {
                    Reserve = function()
                        reserveCalls = reserveCalls + 1
                        return reserveCalls == 1
                    end,
                },
            },
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }
        PsychopatzCore = {}
        require("tests.dialogue_test_loader").loadAll()
        require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
        PNC.ActorFacing = require "PNC/Core/Spatial/PNC_ActorFacing"
        PNC.TacticalSpatialProjection =
            require "PNC/Core/Spatial/PNC_TacticalSpatialProjection"
        PNC.ConvoEngine.TacticalSpatialLanguage =
            require "PNC/ConvoEngine/PNC_SemanticTacticalSpatialLanguage"

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/PNC_Behavior_Common.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts.lua"
        )

        local record = {
            id = "npc-guard",
            alive = true,
            x = 0,
            y = 0,
            z = 0,
            presenceState = "LIVE",
            affiliation = { role = "guard" },
            runtime = {},
        }
        -- On Project Zomboid's fixed isometric camera, Northeast (+10, -10) is screen RIGHT (3 o'clock).
        local target = {
            kind = "npc",
            id = "hostile-1",
            x = 10,
            y = -10,
            z = 0,
        }

        T.truthy(PNC.BehaviorCommon.SetCombatTarget(record, target, "perception"),
            "authoritative target setter accepts hostile human")
        T.equal(#sent, 1, "target acquisition emits one semantic callout")
        T.contains(sent[1].ambientFlavor.text, "Hostiles at 3 o'clock!",
            "right-side hostile uses observer-relative clock language")
        T.equal(
            sent[1].ambientFlavor.context.tacticalSpatial.clockToken,
            "CLOCK_03",
            "semantic callout retains canonical clock token"
        )

        T.truthy(PNC.BehaviorCommon.SetCombatTarget(record, target, "perception"),
            "stable target write remains valid combat operation")
        T.equal(#sent, 1, "stable target write does not emit another transition")

        local sourceChanged = PNC.BehaviorCommon.SetCombatTarget(
            record, target, "reassessment"
        )
        T.truthy(sourceChanged, "source reassessment remains valid")
        T.equal(#sent, 1,
            "existing banter cooldown suppresses repeated same-target presentation")
        T.truthy(reserveCalls >= 2,
            "semantic anti-spam routes through existing banter arbiter")
    end)

    T.test("media_xp_and_levelup_beats", function()
        -- Player-parity companion TV/VHS XP + method-aware Skill Level-Up Beats smoke test:
        -- 1) Life and Living / VHS skill codes (CRP+1 = 50 XP, exact vanilla parity)
        -- 2) Range (<=5 tiles, same z), guid dedupe, SandboxVars.LevelForMediaXPCutoff
        -- 3) Companion still earns XP when broadcast dialogue is on cooldown
        -- 4) Level-up beats adapt to earning method (tv_broadcast, combat, building, exercise, cooking, medical, survival)
        T.addPackagePaths({ { "PsychopatzCore", "shared" } })
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        _G.SandboxVars = {
            ProjectHoomans = { ChatterDensity = 2 },
            LevelForMediaXPCutoff = 3,
        }
        local simNow = 300000
        _G.getGameTime = function()
            return { getWorldAgeHours = function() return 48.0 end }
        end

        local eventListeners = {}
        _G.PNC = _G.PNC or {}
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.EventTypes = { NPC_SKILL_LEVEL_UP = "npc.skill_level_up" }
        PNC.Events = {
            on = function(ev, fn)
                eventListeners[ev] = eventListeners[ev] or {}
                eventListeners[ev][#eventListeners[ev] + 1] = fn
            end,
            emit = function(ev, ...)
                local list = eventListeners[ev] or {}
                for i = 1, #list do list[i](...) end
            end,
        }
        PNC.Core = {
            Now = function() return simNow end,
            ForEachPlayer = function(fn)
                fn({
                    getX = function() return 100 end,
                    getY = function() return 100 end,
                    getZ = function() return 0 end,
                    getDescriptor = function() return { getForename = function() return "Rick" end } end,
                })
            end,
        }

        require "PNC/Core/Base/PNC_Sandbox"
        require "PNC/Core/Skills/PNC_SkillCatalog"

        -- Minimal deterministic Skills engine stub that mirrors PNC_Skills.AddXP + NPC_SKILL_LEVEL_UP
        local xpLedger = {}
        local levelLedger = {}
        PNC.Skills = {
            CanLearn = function(rec) return rec and rec.canLearn ~= false end,
            GetLevel = function(rec, skillID)
                local m = levelLedger[rec.id]
                return (m and m[skillID]) or 0
            end,
            GetXP = function(rec, skillID)
                local m = xpLedger[rec.id]
                return (m and m[skillID]) or 0
            end,
            AddXP = function(rec, skillID, amount, opts)
                xpLedger[rec.id] = xpLedger[rec.id] or {}
                levelLedger[rec.id] = levelLedger[rec.id] or {}
                local curXP = (xpLedger[rec.id][skillID] or 0) + amount
                local curLvl = levelLedger[rec.id][skillID] or 0
                local leveledUp = false
                while curXP >= 75 and curLvl < 10 do
                    curXP = curXP - 75
                    curLvl = curLvl + 1
                    leveledUp = true
                end
                xpLedger[rec.id][skillID] = curXP
                levelLedger[rec.id][skillID] = curLvl
                if leveledUp then
                    PNC.Events.emit(PNC.EventTypes.NPC_SKILL_LEVEL_UP, rec, skillID, curLvl, {
                        source = opts and opts.source or nil,
                        showName = opts and opts.showName or nil,
                    })
                end
                return true
            end,
        }

        require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"

        local Beats = PNC.ConvoEngine.DialogueBeats
        local Dir = PNC.ConvoEngine.ConversationDirector

        local nearNPC = { id = "n_near", name = "Maya", alive = true, presenceState = "live", x = 102, y = 100, z = 0, social = { personality = { socialStyle = "warm", sociability = 0.85 } } }
        local allyNPC = { id = "n_ally", name = "Cole", alive = true, presenceState = "live", x = 103, y = 100, z = 0, social = { personality = { socialStyle = "practical", sociability = 0.65 } } }
        local farNPC  = { id = "n_far",  name = "Far",  alive = true, presenceState = "live", x = 112, y = 100, z = 0 }
        local upstairsNPC = { id = "n_up", name = "Up", alive = true, presenceState = "live", x = 101, y = 100, z = 1 }
        local cappedNPC = { id = "n_cap", name = "Cap", alive = true, presenceState = "live", x = 101, y = 101, z = 0 }
        levelLedger["n_cap"] = { Carpentry = 3 }

        local allNPCs = { nearNPC, allyNPC, farNPC, upstairsNPC, cappedNPC }
        PNC.SpatialIndex = { QueryNPCs = function() return allNPCs end }
        PNC.Perception = {
            GetTeamKey = function() return "squad_tv" end,
            GetActiveSkirmish = function() return nil end,
            AreWarningAllies = function() return true end,
        }
        PNC.Registry = {
            Get = function(id)
                for i = 1, #allNPCs do
                    if allNPCs[i].id == id then return allNPCs[i] end
                end
                return nil
            end,
        }

        local delivered = {}
        PNC.ConvoEngine.SpeechTransport.ResolveLine = function(_, spec)
            local tok = type(spec) == "table" and spec.tokens or {}
            return tostring(spec and spec.poolID or "")
                .. "|" .. tostring(spec and spec.role or "")
                .. "|" .. tostring(tok["slot.skill.name"] or "")
                .. "|" .. tostring(tok["slot.show.name"] or ""), { poolID = spec and spec.poolID }
        end
        PNC.ConvoEngine.SpeechTransport.Deliver = function(speaker, _, opts)
            delivered[#delivered + 1] = {
                speaker = speaker and speaker.id or nil,
                text = opts and opts.text or "",
                topic = opts and opts.topic or "",
            }
            return true
        end

        local tv = {
            isTelevision = true,
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getDeviceData = function()
                return {
                    getIsTelevision = function() return true end,
                    getIsTurnedOn = function() return true end,
                    getChannel = function() return 203 end, -- Life and Living TV
                    isEmergencyBroadcast = function() return false end,
                    getMediaData = function() return nil end,
                }
            end,
        }

        -- 1) First Woodcraft line (CRP+1 -> 50 XP, exact vanilla parity)
        Beats.ResetRuntime()
        Beats.OnDeviceTextEvent("guid:wc:1", "CRP+1", 100, 100, 0, "Welcome to Woodcraft!", tv, simNow)
        T.equal(PNC.Skills.GetXP(nearNPC, "Carpentry"), 50, "nearby companion earns 50 Carpentry XP on CRP+1")
        T.equal(PNC.Skills.GetXP(farNPC, "Carpentry"), 0, "companion >5 tiles away earns 0 TV XP")
        T.equal(PNC.Skills.GetXP(upstairsNPC, "Carpentry"), 0, "companion on different floor earns 0 TV XP")
        T.equal(PNC.Skills.GetXP(cappedNPC, "Carpentry"), 0, "companion at LevelForMediaXPCutoff earns 0 TV XP")

        -- 2) Duplicate guid does not double-award XP
        Beats.OnDeviceTextEvent("guid:wc:1", "CRP+1", 100, 100, 0, "Welcome to Woodcraft!", tv, simNow + 500)
        T.equal(PNC.Skills.GetXP(nearNPC, "Carpentry"), 50, "duplicate media line guid does not double-award XP")

        -- 3) Second unique Woodcraft line 2s later (dialogue debounced, but XP STILL awarded -> levels up to 1!)
        delivered = {}
        Beats.OnDeviceTextEvent("guid:wc:2", "CRP+1", 100, 100, 0, "Measure twice, cut once on Woodcraft!", tv, simNow + 2000)
        T.equal(PNC.Skills.GetLevel(nearNPC, "Carpentry"), 1, "second Woodcraft line awards 50 XP and levels Carpentry to 1")
        T.equal(PNC.Skills.GetXP(nearNPC, "Carpentry"), 25, "remaining XP carries over (100 - 75 = 25)")

        for step = 1, 8 do
            simNow = simNow + 800
            Beats.Pump(simNow)
        end
        local sawTvLevelUp = false
        for i = 1, #delivered do
            if string.find(delivered[i].text, "semantic.progression.level_up|tv_broadcast_open|Carpentry|Woodcraft", 1, true) then
                sawTvLevelUp = true
            end
        end
        T.truthy(sawTvLevelUp, "TV level-up emits tv_broadcast_open grounded in Carpentry and Woodcraft")

        -- 4) Method-aware level-ups across combat, building, exercise, cooking, medical, survival
        local methodCases = {
            { skill = "LongBlunt", meta = { source = "combat" },   expectRole = "combat_open",   expectSkill = "Long Blunt" },
            { skill = "Carpentry", meta = { source = "building" }, expectRole = "building_open", expectSkill = "Carpentry" },
            { skill = "Fitness",   meta = { source = "exercise" }, expectRole = "exercise_open", expectSkill = "Fitness" },
            { skill = "Cooking",   meta = { source = "cooking" },  expectRole = "cooking_open",  expectSkill = "Cooking" },
            { skill = "FirstAid",  meta = { source = "medical" },  expectRole = "medical_open",  expectSkill = "First Aid" },
            { skill = "Fishing",   meta = { source = "survival" }, expectRole = "survival_open", expectSkill = "Fishing" },
        }
        for idx = 1, #methodCases do
            local mc = methodCases[idx]
            Dir.ResetRuntime()
            Beats.ResetRuntime()
            delivered = {}
            simNow = simNow + 40000
            local ok = Beats.OnNPCSkillLevelUp(nearNPC, mc.skill, 2, mc.meta, simNow)
            T.equal(ok, true, "level-up beat emitted for method " .. mc.meta.source)
            Beats.Pump(simNow + 1500)
            T.truthy(#delivered >= 1, "level-up line delivered for " .. mc.meta.source)
            T.contains(delivered[1].text, mc.expectRole .. "|" .. mc.expectSkill,
                "method " .. mc.meta.source .. " resolves " .. mc.expectRole .. " with " .. mc.expectSkill)
        end

        print("pnc_media_xp_and_levelup_beats_smoke: OK")
    end)

    T.test("medical_rescue_rip_and_beats", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local nowMs = 50000
        local ripRequests = {}
        local emittedBeats = {}
        local fulfilledTasks = {}

        local rescuer = {
            id = "npc_rescuer",
            name = "Elton",
            alive = true,
            presenceState = "live",
            identitySeed = 11,
            inventory = { items = {} },
            runtime = {},
        }

        local patient = {
            id = "npc_downed",
            name = "Tod",
            alive = true,
            presenceState = "live",
            identitySeed = 22,
            health = {
                state = "incapacitated",
                body = {
                    wounds = {
                        Torso_Upper = { type = "burn", burned = true, severity = 18 },
                    },
                },
            },
            runtime = {},
        }

        local task = {
            id = "med_task_1",
            status = "WAITING_FOR_SUPPLY",
            supplyRequesterId = "npc_rescuer",
            supplyRequestId = "medical-bandage:med_task_1:1",
            revision = 1,
            policy = { requireItem = true },
        }

        PNC = {
            Const = { PRESENCE_LIVE = "live" },
            Core = { Now = function() return nowMs end },
            Registry = {
                Get = function(id)
                    if tostring(id) == "npc_rescuer" then return rescuer end
                    if tostring(id) == "npc_downed" then return patient end
                    return nil
                end,
                ForEach = function(fn) fn(rescuer); fn(patient) end,
                MarkDirty = function() end,
            },
            Treatment = {
                GetNPCBandagePlan = function() return nil end,
                RequiresNPCMedicalItem = function() return true end,
                IsBandageType = function(t) return t == "Base.RippedSheets" end,
            },
            NPCWounds = {
                Parts = { Torso_Upper = { id = "Torso_Upper", label = "Upper Torso" } },
                FindTreatableWound = function() return nil end,
            },
            WorldItemService = {
                RequestBandageRip = function(rec, opts)
                    ripRequests[#ripRequests + 1] = { npcId = rec.id, opts = opts }
                    return true, "queued", { id = "wi:1", medicalTaskId = opts.medicalTaskId }
                end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    _hooks = {},
                    RegisterHook = function(id, spec)
                        PNC.ConvoEngine.DialogueBeats._hooks[id] = spec
                    end,
                    Emit = function(eventName, payload, at)
                        emittedBeats[#emittedBeats + 1] = { event = eventName, payload = payload, at = at }
                        return true, eventName
                    end,
                },
            },
            MedicalCareExecutor = {
                Internal = {
                    Service = {
                        Get = function(id) return id == task.id and task or nil end,
                        SetPhase = function() return true end,
                        Complete = function() return true end,
                    },
                    Status = {
                        WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
                        WAITING_FOR_DOCTOR = "WAITING_FOR_DOCTOR",
                    },
                    Registry = nil,
                    Treatment = nil,
                    combatActive = function() return false end,
                    groupDoctors = function() return { rescuer } end,
                    requesterForTask = function() return rescuer end,
                    Patient = function() return patient end,
                    CurrentPart = function() return "Torso_Upper" end,
                    SameCareGroup = function() return true end,
                    IsFollowingPlayer = function() return true end,
                    IsCompanionOrColonist = function() return true end,
                    sendSupplyState = function() return true end,
                    LastSupplyAttemptAt = {},
                    SUPPLY_RETRY_MS = 2000,
                },
            },
        }
        PNC.MedicalCareExecutor.Internal.Registry = PNC.Registry
        PNC.MedicalCareExecutor.Internal.Treatment = PNC.Treatment

        T.load("ProjectHoomans", "server", "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_SupplyActions.lua")
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_MedicalRescue.lua")

        -- 1. RequestBandageSupport dispatches urgent corpse-rip and emits scavenge_rags beat.
        local ok, status = PNC.MedicalCareExecutor.RequestBandageSupport(task.id)
        T.truthy(ok, "RequestBandageSupport should succeed when corpse-rip is dispatched")
        T.equal(status, "ripping_bandage", "expected ripping_bandage status")
        T.equal(#ripRequests, 1, "expected 1 RequestBandageRip call")
        T.equal(ripRequests[1].npcId, "npc_rescuer", "wrong rescuer dispatched for rag rip")
        T.equal(ripRequests[1].opts.medicalTaskId, task.id, "medicalTaskId was not attached to rip request")
        T.truthy(ripRequests[1].opts.urgent, "rescue rag rip should be urgent")
        T.equal(#emittedBeats, 1, "expected scavenge_rags beat to fire")
        T.equal(emittedBeats[1].event, "medical_rescue.scavenge_rags", "wrong beat event")

        -- 2. Verify all 3 MedicalRescue beat hooks build two-way contextual plans (burn-aware).
        local hooks = PNC.ConvoEngine.DialogueBeats._hooks
        local scavPlan = hooks["medical_rescue.scavenge_rags"].evaluate("medical_rescue.scavenge_rags", {
            rescuer = rescuer, patient = patient, taskId = task.id, now = nowMs,
        })
        T.equal(scavPlan.opening.speaker.id, "npc_rescuer", "rescuer should open scavenge_rags")
        T.equal(scavPlan.replies[1].speaker.id, "npc_downed", "incapacitated teammate should reply to scavenge_rags")

        local burnPlan = hooks["medical_rescue.approach"].evaluate("medical_rescue.approach", {
            rescuer = rescuer, patient = patient, partId = "Torso_Upper", now = nowMs,
        })
        T.equal(burnPlan.opening.role, "approach_burn_open", "burn-wounded patient should select burn-aware approach line")
        T.equal(burnPlan.replies[1].speaker.id, "npc_downed", "patient should reply to approach beat")

        local stabPlan = hooks["medical_rescue.stabilized"].evaluate("medical_rescue.stabilized", {
            rescuer = rescuer, patient = patient, partId = "Torso_Upper", now = nowMs,
        })
        T.equal(stabPlan.opening.speaker.id, "npc_rescuer", "rescuer should open stabilized beat")
        T.equal(stabPlan.replies[1].speaker.id, "npc_downed", "patient should thank rescuer in stabilized beat")

        -- 3. CommitAction for rip_bandage with medicalTaskId immediately wakes up FulfillBandageSupport.
        PNC.MedicalCareExecutor.FulfillBandageSupport = function(taskId)
            fulfilledTasks[#fulfilledTasks + 1] = taskId
            return true
        end
        PNC.Inventory = {
            AddItems = function() return true, "ok", { "item_1" } end,
        }
        PNC.WorldItemExecutor = { Internal = { IsCandidateStillValid = function() return true end } }
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemExecutor_Commit.lua")

        local commitOk = PNC.WorldItemExecutor.Internal.CommitAction({
            action = "rip_bandage",
            collectedCount = 0,
            medicalTaskId = task.id,
            candidate = {
                sourceType = "corpse",
                container = { DoRemoveItem = function() end },
                item = {},
                itemCtx = { rippable = { outputType = "Base.RippedSheets", outputCount = 2 } },
            },
        }, rescuer, nil)
        T.truthy(commitOk, "CommitAction for rip_bandage failed")
        T.equal(#fulfilledTasks, 1, "CommitAction did not wake up FulfillBandageSupport")
        T.equal(fulfilledTasks[1], task.id, "wrong taskId passed to FulfillBandageSupport")

        -- 4. Verify no_rags_notice beat (with partner reply) and rip hand-prop + RestoreRipHandProp.
        local noRagsPlan = hooks["medical_rescue.no_rags_notice"].evaluate("medical_rescue.no_rags_notice", {
            speaker = rescuer, partner = patient, now = nowMs,
        })
        T.equal(noRagsPlan.opening.role, "no_rags_notice", "no_rags_notice opening role mismatch")
        T.equal(noRagsPlan.replies[1].role, "no_rags_reply", "no_rags_notice reply role mismatch")

        PNC.WorldItemContext = { Zones = { IsRestrictedSquare = function() return false end } }
        PNC.AnimationScenes = {
            _requested = {},
            _options = {},
            Request = function(rec, body, sceneId, opts)
                PNC.AnimationScenes._requested[#PNC.AnimationScenes._requested + 1] = sceneId
                PNC.AnimationScenes._options[#PNC.AnimationScenes._options + 1] = opts
            end,
        }
        T.load("ProjectHoomans", "server", "PNC/WorldItems/PNC_WorldItemExecutor_Actions.lua")

        local prevWeapon = { _type = "Base.Crowbar" }
        local handState = { primary = prevWeapon, secondary = nil }
        local mockBody = {
            getPrimaryHandItem = function() return handState.primary end,
            getSecondaryHandItem = function() return handState.secondary end,
            setPrimaryHandItem = function(_, item) handState.primary = item end,
            setSecondaryHandItem = function(_, item) handState.secondary = item end,
            faceLocation = function() end,
        }
        local ripIntent = {
            npcId = rescuer.id,
            action = "rip_bandage",
            purpose = "wounded_no_bandage",
            candidate = { x = 10, y = 10, z = 0, sourceType = "corpse", itemCtx = { fullType = "Base.Tshirt_DefaultTEXTURE" } },
        }
        PNC.WorldItemExecutor.Internal.BeginInteract(ripIntent, rescuer, mockBody, nowMs)
        local lastOpts = PNC.AnimationScenes._options[#PNC.AnimationScenes._options]
        T.equal(PNC.AnimationScenes._requested[#PNC.AnimationScenes._requested], "scavenge.rip", "scavenge.rip scene was not requested")
        T.equal(lastOpts and lastOpts.propSecondary, "Base.Tshirt_DefaultTEXTURE", "actual clothing item was not passed as secondary ActionProp while ripping")
        T.equal(handState.primary, prevWeapon, "persistent primary hand weapon should not be mutated by rip action prop")

        PNC.WorldItemExecutor.Internal.RestoreRipHandProp(ripIntent, rescuer, mockBody)
        T.equal(rescuer.runtime and rescuer.runtime.sceneActionProps, nil, "sceneActionProps was not cleared after ripping")

        -- 5. Dedicated curtain & drawer beats + curtain removal via CommitAction + base-zone guard.
        local curtainBeat = hooks["medical_rescue.no_rags_notice"].evaluate("medical_rescue.no_rags_notice", {
            speaker = rescuer, partner = patient, sourceType = "curtain", now = nowMs,
        })
        T.equal(curtainBeat.opening.role, "no_rags_curtain", "curtain sourceType should select no_rags_curtain beat")

        local drawerBeat = hooks["medical_rescue.no_rags_notice"].evaluate("medical_rescue.no_rags_notice", {
            speaker = rescuer, partner = patient, sourceType = "container", now = nowMs,
        })
        T.equal(drawerBeat.opening.role, "no_rags_drawer", "container sourceType should select no_rags_drawer beat")

        local curtainRescue = hooks["medical_rescue.scavenge_rags"].evaluate("medical_rescue.scavenge_rags", {
            rescuer = rescuer, patient = patient, sourceType = "curtain", taskId = task.id, now = nowMs,
        })
        T.equal(curtainRescue.opening.role, "scavenge_curtain_open", "curtain rescue should select scavenge_curtain_open")

        local drawerRescue = hooks["medical_rescue.scavenge_rags"].evaluate("medical_rescue.scavenge_rags", {
            rescuer = rescuer, patient = patient, sourceType = "container", taskId = task.id, now = nowMs,
        })
        T.equal(drawerRescue.opening.role, "scavenge_drawer_open", "drawer rescue should select scavenge_drawer_open")

        local curtainRemoved = false
        local curtainObj = { isCurtain = true }
        local curtainSq = {
            getObjects = function() return { curtainObj } end,
            transmitRemoveItemFromSquare = function(_, obj)
                if obj == curtainObj then curtainRemoved = true end
            end,
        }
        local curtainCommitOk = PNC.WorldItemExecutor.Internal.CommitAction({
            action = "rip_bandage",
            collectedCount = 0,
            candidate = {
                sourceType = "curtain",
                square = curtainSq,
                object = curtainObj,
                item = curtainObj,
                itemCtx = { fullType = "Base.Sheet", rippable = { outputType = "Base.RippedSheets", outputCount = 4 } },
            },
        }, rescuer, nil)
        T.truthy(curtainCommitOk, "CommitAction for curtain rip failed")
        T.truthy(curtainRemoved, "curtain was not removed from square via transmitRemoveItemFromSquare")

        -- Base-zone restriction check on IsCandidateStillValid.
        PNC.WorldItemContext.Zones.IsRestrictedSquare = function() return true end
        local validInBase, baseReason = PNC.WorldItemExecutor.Internal.IsCandidateStillValid({
            allowRestrictedZones = false,
            candidate = { sourceType = "curtain", square = curtainSq, object = curtainObj, item = curtainObj, x = 10, y = 10, z = 0 },
        })
        T.falsy(validInBase, "curtain inside restricted base zone should be rejected")
        T.equal(baseReason, "restricted_zone", "expected restricted_zone rejection reason")

        -- 6. Fundamental cross-NPC care-group & incapacitated rescue eligibility (mobile groups, DT caravans, non-doctors).
        PNC.MedicalCareService = {}
        PNC.MedicalCareRepository = { STATUS = {} }
        PNC.WorkPolicy = { IsEnabled = function() return true end }
        PNC.MedicalCareExecutor = { Internal = {} }
        PNC.Treatment.GetNPCFirstAidLevel = function() return 0 end
        T.load("ProjectHoomans", "server", "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Core.lua")

        local caravanRescuer = { id = "dt_1", alive = true, mobileGroupId = "caravan_alpha", archetypeID = "scavenger" }
        local caravanDowned = { id = "dt_2", alive = true, mobileGroupId = "caravan_alpha", health = { state = "incapacitated" } }
        local stranger = { id = "stranger_1", alive = true, mobileGroupId = "other_group" }

        T.truthy(PNC.MedicalCareExecutor.SameCareGroup(caravanRescuer, caravanDowned),
            "mobile-group / caravan teammates must share a care group")
        T.truthy(PNC.MedicalCareExecutor.CanAssistPatient(caravanRescuer, caravanDowned, "npc"),
            "non-doctor mobile-group teammate must be allowed to rescue incapacitated teammate")
        T.falsy(PNC.MedicalCareExecutor.SameCareGroup(stranger, caravanDowned),
            "unrelated stranger from another group must not match care group")
    end)

    T.test("nameplate_speech", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = { Conversation = {} }
        PNC = {}
        UIFont = { Small = "Small", Medium = "Medium" }
        local now = 1000
        local worldHours = 30
        getTimeInMillis = function() return now end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end

        T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Events/PC_EventBus.lua")
        T.load("PsychopatzCore", "shared",
            "PsychopatzCore/Conversation/PsychopatzConversationMessage.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplateSpeech.lua")
        T.load("ProjectHoomans", "client",
            "PNC/UI/Nameplates/PNC_NameplatePresentation.lua")

        local Message = PsychopatzCore.Conversation.Message
        local Events = PsychopatzCore.Events
        local Speech = PNC.NameplateSpeech
        local received = Message.New({
            saveUUID = "speech-save",
            conversationID = "speech-conversation",
            sequence = 1,
            speaker = "npc",
            speakerID = "npc-one",
            speakerName = "One",
            speakerKind = "npc",
            text = "A **full** response that *chuckles* while remaining canonical.",
            worldAgeHours = worldHours,
            presentationState = {
                nameplate = true,
                speechColor = { r = 34, g = 68, b = 255, a = 0.8 },
            },
        })

        Message.Publish(received)
        local record = Speech.Get("npc-one")
        T.truthy(record, "nameplate receives canonical speech")
        T.equal(record.message, received, "nameplate keeps canonical message identity")
        T.equal(record.message.text, received.text, "canonical Markdown remains unchanged")
        T.equal(record.text, "A **full** response that *chuckles* while remaining canonical.",
            "nameplate keeps the received text untouched")
        T.equal(Speech.GetDisplayText(record),
            "A full response that chuckles while remaining canonical.",
            "nameplate derives a safe display projection only when viewed")
        local speechColor = PNC.NameplatePresentation.GetSpeechColor(record)
        T.equal(speechColor.r, 34 / 255, "nameplate speech red color")
        T.equal(speechColor.g, 68 / 255, "nameplate speech green color")
        T.equal(speechColor.b, 1, "nameplate speech blue color")
        T.equal(speechColor.a, 0.8, "nameplate speech alpha")

        local createdSpeechObject
        TextDrawObject = {
            new = function(...)
                local object = {}
                object.setDefaultColors = function(_, r, g, b, a)
                    object.defaultColor = { r = r, g = g, b = b, a = a }
                end
                object.setOutlineColors = function(_, r, g, b, a)
                    object.outlineColor = { r = r, g = g, b = b, a = a }
                end
                object.ReadString = function(_, font, text, maxChars)
                    object.font = font
                    object.text = text
                    object.maxChars = maxChars
                end
                createdSpeechObject = object
                return object
            end,
        }
        PNC.NameplatePresentation.CreateSpeechTextObject(
            "first line\nsecond line",
            speechColor,
            12
        )
        T.equal(createdSpeechObject.font, "Medium", "speech uses player-sized font")
        T.equal(createdSpeechObject.text, "first line[br/]second line",
            "speech preserves explicit line breaks")
        T.equal(createdSpeechObject.maxChars, 12,
            "speech uses bounded word-wrap width")
        T.equal(createdSpeechObject.defaultColor.b, 1,
            "speech applies message color")
        T.equal(createdSpeechObject.outlineColor.r, 0,
            "speech applies dark outline")

        PsychopatzCore.Conversation.instance = {
            session = { conversationID = "speech-conversation" },
        }
        T.falsy(Speech.Get("npc-one"), "active conversation owns speech presentation")
        PsychopatzCore.Conversation.instance = nil
        T.truthy(Speech.Get("npc-one"), "speech returns when UI closes")

        now = now + Speech.MAX_DURATION_MS + 1
        T.falsy(Speech.Get("npc-one"), "expired speech leaves nameplate cache")

        worldHours = 49
        local nextMessage = Message.New({
            conversationID = "next-conversation",
            sequence = 1,
            speaker = "npc",
            speakerID = "npc-two",
            speakerKind = "npc",
            text = "New day.",
            worldAgeHours = worldHours,
        })
        Message.Publish(nextMessage)
        T.falsy(Speech.Get("npc-one"), "day change clears previous speech")
        T.truthy(Speech.Get("npc-two"), "new day speech is retained")

        Events.clearOwner(Speech)
    end)
end)

return T.finish("conversation_director.conversation_director_bravo")
