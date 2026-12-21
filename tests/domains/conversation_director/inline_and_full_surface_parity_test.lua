local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function installMinimalUIStubs(nowBox)
    getCore = function()
        return {
            getScreenWidth = function() return 1280 end,
            getScreenHeight = function() return 720 end,
            getOptionUIFont = function() return nil end,
        }
    end
    getTimeInMillis = function() return nowBox.t end
    getTimestampMs = getTimeInMillis
    getSpecificPlayer = function()
        return {
            getUsername = function() return "Psycho" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            Say = function() end,
        }
    end
    getPlayer = getSpecificPlayer
    Events = Events or {
        OnTick = { Add = function() end, Remove = function() end },
        OnServerCommand = { Add = function() end, Remove = function() end },
    }
    ISPanel = ISPanel or {}
    function ISPanel:derive(name)
        local cls = { _name = name }
        setmetatable(cls, { __index = self })
        return cls
    end
    function ISPanel:new(x, y, w, h)
        local o = { x = x, y = y, width = w, height = h, children = {} }
        setmetatable(o, { __index = self })
        return o
    end
    function ISPanel:initialise() end
    function ISPanel:instantiate() end
    function ISPanel:addToUIManager() end
    function ISPanel:removeFromUIManager() end
    function ISPanel:setVisible(v) self._visible = v end
    function ISPanel:setX(v) self.x = v end
    function ISPanel:setY(v) self.y = v end
    function ISPanel:setWidth(v) self.width = v end
    function ISPanel:setHeight(v) self.height = v end
    function ISPanel:getX() return self.x end
    function ISPanel:getY() return self.y end
    function ISPanel:getWidth() return self.width end
    function ISPanel:getHeight() return self.height end
    function ISPanel:setAlwaysOnTop() end
    function ISPanel:bringToTop() end
    function ISPanel:addChild(c) self.children[#self.children + 1] = c end
    function ISPanel:update() end
    function ISPanel:prerender() end
    function ISPanel:drawRect() end
    function ISPanel:drawTextCentre() end
    function ISPanel:onKeyRelease() return false end

    package.preload["ISUI/ISPanel"] = function() return ISPanel end
    package.preload["ISUI/ISButton"] = function() ISButton = ISButton or ISPanel:derive("ISButton"); return ISButton end
    package.preload["ISUI/ISTextEntryBox"] = function() ISTextEntryBox = ISTextEntryBox or ISPanel:derive("ISTextEntryBox"); return ISTextEntryBox end
    package.preload["ISUI/ISCollapsableWindow"] = function() ISCollapsableWindow = ISCollapsableWindow or ISPanel:derive("ISCollapsableWindow"); return ISCollapsableWindow end
    package.preload["ISUI/ISUIElement"] = function() ISUIElement = ISUIElement or ISPanel:derive("ISUIElement"); return ISUIElement end
    package.preload["ISUI/ISScrollingListBox"] = function() ISScrollingListBox = ISScrollingListBox or ISPanel:derive("ISScrollingListBox"); return ISScrollingListBox end
    package.preload["ISUI/ISComboBox"] = function() ISComboBox = ISComboBox or ISPanel:derive("ISComboBox"); return ISComboBox end
    package.preload["ISUI/ISTickBox"] = function() ISTickBox = ISTickBox or ISPanel:derive("ISTickBox"); return ISTickBox end
    package.preload["ISUI/ISToolTip"] = function() ISToolTip = ISToolTip or ISPanel:derive("ISToolTip"); return ISToolTip end
    package.preload["ISUI/ISModalDialog"] = function() ISModalDialog = ISModalDialog or ISPanel:derive("ISModalDialog"); return ISModalDialog end
    package.preload["ISUI/ISLabel"] = function() ISLabel = ISLabel or ISPanel:derive("ISLabel"); return ISLabel end
    package.preload["ISUI/ISSliderPanel"] = function() ISSliderPanel = ISSliderPanel or ISPanel:derive("ISSliderPanel"); return ISSliderPanel end
    package.preload["ISUI/ISRichTextPanel"] = function() ISRichTextPanel = ISRichTextPanel or ISPanel:derive("ISRichTextPanel"); return ISRichTextPanel end
    package.preload["ISUI/ISPanelJoypad"] = function() ISPanelJoypad = ISPanelJoypad or ISPanel:derive("ISPanelJoypad"); return ISPanelJoypad end
    package.preload["ISUI/ISTabPanel"] = function() ISTabPanel = ISTabPanel or ISPanel:derive("ISTabPanel"); return ISTabPanel end
    package.preload["ISUI/ISResizeableButton"] = function()
        ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
        ISResizeableButton = ISResizableButton
        return ISResizableButton
    end
    package.preload["ISUI/ISResizeWidget"] = function() ISResizeWidget = ISResizeWidget or ISPanel:derive("ISResizeWidget"); return ISResizeWidget end
    package.preload["ISUI/ISImage"] = function() ISImage = ISImage or ISPanel:derive("ISImage"); return ISImage end
    package.preload["ISUI/ISProgressBar"] = function() ISProgressBar = ISProgressBar or ISPanel:derive("ISProgressBar"); return ISProgressBar end
    package.preload["ISUI/ISUI3DModel"] = function() ISUI3DModel = ISUI3DModel or ISPanel:derive("ISUI3DModel"); return ISUI3DModel end

    PsychopatzConversationMsgInput = {
        new = function(_, x, y, w, h, opts)
            local part = {
                x = x, y = y, width = w, height = h,
                opts = opts, title = opts.title,
                entry = { focus = function() end, unfocus = function() end },
                _refreshCount = 0,
            }
            function part:initialise() end
            function part:instantiate() end
            function part:addToUIManager() end
            function part:removeFromUIManager() end
            function part:setReveal() end
            function part:setAlwaysOnTop() end
            function part:bringToTop() end
            function part:setVisible(v) self._visible = v end
            function part:setX(v) self.x = v end
            function part:setY(v) self.y = v end
            function part:getX() return self.x end
            function part:getY() return self.y end
            function part:getWidth() return self.width end
            function part:getHeight() return self.height end
            function part:refreshControls()
                self._refreshCount = self._refreshCount + 1
                if self.opts and type(self.opts.getState) == "function" then
                    self._lastState = self.opts.getState(self.opts.owner)
                end
            end
            function part:blurInput() end
            return part
        end,
    }
end

T.suite("conversation_director.inline_and_full_surface_parity", function()
    T.test("lifecycle_refresh_and_disclosure_route_through_get_active_host_for_inline_world", function()
        T.addPackagePaths()
        local nowBox = { t = 1000 }
        installMinimalUIStubs(nowBox)

        local CoreConv = require("PsychopatzCore/UI/Conversation/PsychopatzConversation")
        local Landing = require("PsychopatzCore/Conversation/PsychopatzActorConversationLanding")

        PNC = PNC or {}
        PNC.Conversation = PNC.Conversation or {}
        PNC.Conversation.Relationship = PNC.Conversation.Relationship or {
            SetConversationRefreshHandler = function() end,
        }
        PNC.Conversation.Composer = PNC.Conversation.Composer or {
            AttachBlock = function() end,
        }
        PsychopatzCore.Conversation.Registry = PsychopatzCore.Conversation.Registry or {
            GetBlock = function() return nil end,
        }
        PsychopatzCore.Conversation.TextCatalog = PsychopatzCore.Conversation.TextCatalog or {
            EnsureSource = function() end,
        }

        local known = { nameKnown = false, knownName = nil }
        local function buildSpec(entry, player)
            local ctx = {
                entry = entry,
                player = player,
                npcID = entry.id,
                identityNameKnown = known.nameKnown,
                knownName = known.knownName,
            }
            local landing = Landing.Build({
                context = ctx,
                mode = "in_person",
                landingID = "landing",
                greetingFallback = "Hey there.",
                choices = function(liveCtx)
                    local list = {}
                    if not liveCtx.identityNameKnown then
                        list[#list + 1] = { id = "ask_name", text = "Who are you?", order = 10, next = "landing" }
                    else
                        list[#list + 1] = { id = "ask_about", text = "Tell me more.", order = 10, next = "landing" }
                    end
                    list[#list + 1] = { id = "goodbye", text = "Bye.", close = true, order = 99 }
                    return list
                end,
            })
            return {
                npcID = entry.id,
                mode = "in_person",
                surface = "inline_world",
                surfaceProfile = "world",
                persistHistory = false,
                start = landing.start,
                nodes = landing.nodes,
                context = ctx,
                groupActorIDs = { [entry.id] = true, npc_neighbor_2 = true },
            }
        end

        PNC.Conversation.BuildDefinition = buildSpec

        require("PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Refresh")
        require("PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Disclosure")

        local entry = { id = "npc_alpha", name = "Alpha" }
        local player = getSpecificPlayer()
        local host = CoreConv.OpenInline(buildSpec(entry, player))
        T.truthy(host ~= nil, "inline world host opened via Core OpenInline")
        T.equal(CoreConv.instance, nil, "no full view instance exists")
        T.equal(CoreConv.GetActiveHost("npc_alpha"), host, "GetActiveHost matches primary inline NPC")
        T.equal(CoreConv.GetActiveHost("npc_neighbor_2"), host, "GetActiveHost matches group member")

        -- Finish greeting typing delay
        nowBox.t = 1800
        host:tick(nowBox.t)
        T.equal(host.choicesPart.choices[1].id, "ask_name", "ask_name present before disclosure")

        -- Queue disclosure reply (sets session.busy = true) AND flip identity knowledge
        known.nameKnown = true
        known.knownName = "Elena"
        local handled = PNC.Conversation.ReceiveDisclosureResult({
            npcID = "npc_alpha",
            topicID = "identity",
            success = true,
            responseText = "Name's Elena.",
        })
        T.equal(handled, true, "ReceiveDisclosureResult routes to inline world host via GetActiveHost")
        T.equal(host.session.busy, true, "disclosure reply queued (busy=true)")
        T.truthy(host.session.pendingChoices ~= nil, "updated choices queued into pendingChoices while busy")

        -- Typing completes -> pendingChoices replace ask_name with ask_about
        nowBox.t = 2800
        host:tick(nowBox.t)
        T.equal(host.session.busy, false, "inline host no longer busy")
        T.equal(host.choicesPart.choices[1].id, "ask_about", "ask_name replaced by ask_about after disclosure")

        -- Re-entering landing keeps ask_about (session.spec was updated in place!)
        host.session:enterNode("landing", true)
        T.equal(host.choicesPart.choices[1].id, "ask_about", "updated spec persists on re-entering landing")

        CoreConv.CloseInline("test_done")
        T.equal(CoreConv.GetActiveHost("npc_alpha"), nil, "inline host unregistered cleanly on close")
    end)

    T.test("inline_chat_open_delegates_to_core_open_inline_without_private_msginput", function()
        local f = io.open(T.path("runtime_client", "PNC/Conversation/InlineChat/PNC_InlineChatOpen.lua"), "r")
        T.truthy(f ~= nil, "PNC_InlineChatOpen.lua readable")
        local src = f:read("*a")
        f:close()
        T.equal(string.find(src, "MsgInput:new", 1, true), nil, "zero private MsgInput:new in PNC_InlineChatOpen")
        T.truthy(string.find(src, "coreConv.OpenInline", 1, true) ~= nil, "delegates to Core OpenInline")
        T.truthy(string.find(src, 'surfaceProfile = "world"', 1, true) ~= nil, "uses world surface profile")
    end)
end)

return T.finish("conversation_director.inline_and_full_surface_parity")
