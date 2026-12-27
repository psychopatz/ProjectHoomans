-- Dedicated Portrait Animation Debug & Brute-Force Lab tab for Animation Studio.
--
-- Reuses Core's actual `PsychopatzConversationPortrait` component directly
-- (zero split system!) so dynamic world backdrop, weather/atmosphere, CRT
-- scanlines, faction banner, nameplate, framing, and `playAnimation()` match
-- live conversations 1:1. Lists every portrait animation dynamically from
-- `PsychopatzCore.Performance.Animations` and provides:
--   1. Production `playAnimation(id, dur)` testing
--   2. Raw `PNCPortraitState` override + forced `setVariable` re-apply
--   3. Auto-Cycle brute-force stepper (`Prev`, `Next`, `Auto-Cycle`) to rapidly
--      verify which AnimSet XMLs trigger in-game.

require "ISUI/ISPanel"
require "ISUI/ISComboBox"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait"
require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
local ConvoContext = require "PNC/Conversation/Definition/PNC_ConversationDefinition_Context"

PNC = PNC or {}
PNC.AnimationStudioTabs = PNC.AnimationStudioTabs or {}

local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Animations = PsychopatzCore.Performance and PsychopatzCore.Performance.Animations
local ACTIVE_PORTRAIT_TAB = nil

if Animations and type(Animations.Subscribe) == "function" then
    Animations.Subscribe("PNC_AnimationStudio_PortraitTab", function(entry)
        if not entry or type(entry.portrait) ~= "table" then return end
        local tab = ACTIVE_PORTRAIT_TAB
        if tab and tab.listBox and type(tab.rebuildList) == "function" then
            tab:rebuildList()
        end
    end)
end

local function nowMs()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    return 0
end

local function setBtn(button, title, variant)
    if not button then return end
    if button.setTitle then button:setTitle(title) else button.title = title end
    if UI.SetButtonVariant and variant then UI.SetButtonVariant(button, variant) end
end

local function ensureOwnerBridge(tab)
    if tab._portraitOwnerBridge then return tab._portraitOwnerBridge end
    local bridge = {
        spec = {
            backgroundID = "auto",
            context = { npcName = "TARGET NPC" },
        },
        closing = false,
        paused = false,
        getPartOpacity = function(_, partID, role)
            local convo = PsychopatzCore and PsychopatzCore.Conversation
            if convo and convo.Opacity and type(convo.Opacity.Get) == "function" then
                return convo.Opacity.Get(partID, role)
            end
            return 1.0
        end,
        canUseDebug = function() return false end,
    }
    tab._portraitOwnerBridge = bridge
    return bridge
end

local function resolveNpcEntry(npcId)
    if not npcId or npcId == "" then return nil end
    if PNC and PNC.Registry and type(PNC.Registry.Get) == "function" then
        local rec = PNC.Registry.Get(npcId)
        if type(rec) == "table" then return rec end
    end
    local cs = PNC and PNC.Network and PNC.Network.ClientState
    if cs and type(cs.snapshots) == "table" and type(cs.snapshots[npcId]) == "table" then
        return cs.snapshots[npcId]
    end
    return nil
end

ISPNCAnimationStudioPortraitTab = ISPanel:derive("ISPNCAnimationStudioPortraitTab")

function ISPNCAnimationStudioPortraitTab:initialise()
    ISPanel.initialise(self)
    self:noBackground()
end

function ISPNCAnimationStudioPortraitTab:createChildren()
    ISPanel.createChildren(self)

    self.useLocalPlayer = false
    self.faceOnly = true
    self.autoCycle = false
    self.autoCycleIntervalMs = 2400
    self.lastCycleAt = 0
    self.lastStatus = "Ready. Select a state or click Auto-Cycle."
    self.selectedFeelingFilter = "all"
    self.filteredEntries = {}

    local bridge = ensureOwnerBridge(self)

    -- Embed the EXACT production PsychopatzConversationPortrait part so the
    -- live world backdrop, CRT scanlines, faction banner, nameplate, and inner
    -- PsychopatzPortraitPanel match live conversations 1:1 (zero split system).
    if PsychopatzConversationPortrait and type(PsychopatzConversationPortrait.new) == "function" then
        self.portraitPart = PsychopatzConversationPortrait:new(10, 10, 240, 280, {
            owner = bridge,
            showNameplate = true,
            backgroundID = "auto",
            minimumWidth = 150,
            minimumHeight = 150,
            title = { key = "UI_PsychopatzConversation_Portrait", fallback = "PORTRAIT FEED" },
        })
        self.portraitPart:initialise()
        self.portraitPart:instantiate()
        self.portraitPart:setReveal(1)
        self:addChild(self.portraitPart)
        self.portrait = self.portraitPart.portrait
    end

    -- Top control buttons (left column under portrait)
    self.targetToggleBtn = UI.CreateButton(self, {
        title = "Model: Target NPC",
        target = self,
        onclick = UI.ButtonCallback(function()
            self.useLocalPlayer = not self.useLocalPlayer
            setBtn(self.targetToggleBtn,
                self.useLocalPlayer and "Model: Local Player" or "Model: Target NPC",
                self.useLocalPlayer and "selected" or "quiet")
            self:refreshPortraitTarget(true)
        end),
        variant = "quiet",
    })
    self.faceOnlyBtn = UI.CreateButton(self, {
        title = "Framing: Face",
        target = self,
        onclick = UI.ButtonCallback(function()
            self.faceOnly = not self.faceOnly
            setBtn(self.faceOnlyBtn,
                self.faceOnly and "Framing: Face" or "Framing: Full",
                self.faceOnly and "selected" or "quiet")
            if self.portrait then self.portrait.faceOnly = self.faceOnly end
            self:refreshPortraitTarget(true)
        end),
        variant = "selected",
    })
    self.resetIdleBtn = UI.CreateButton(self, {
        title = "Reset Idle",
        target = self,
        onclick = UI.ButtonCallback(function() self:resetToIdle() end),
        variant = "quiet",
    })
    self.pulseSpeechBtn = UI.CreateButton(self, {
        title = "Pulse Speech",
        target = self,
        onclick = UI.ButtonCallback(function()
            if self.portrait and self.portrait.pulseSpeech then
                self.portrait:pulseSpeech("Testing portrait speech animation.", nil)
                self.lastStatus = "Pulsed speech animation."
            end
        end),
        variant = "quiet",
    })

    -- Right column: Feeling Filter + Search + List + Brute-Force + Raw State Override
    self.feelingFilterBox = ISComboBox:new(0, 0, 140, 24, self, ISPNCAnimationStudioPortraitTab.onFeelingFilterChanged)
    self.feelingFilterBox:initialise()
    self.feelingFilterBox:instantiate()
    local filterOptions = {
        { label = "All", value = "all" },
        { label = "angry", value = "angry" },
        { label = "disgust", value = "disgust" },
        { label = "afraid", value = "afraid" },
        { label = "annoyed", value = "annoyed" },
        { label = "happy", value = "happy" },
        { label = "flirty", value = "flirty" },
        { label = "grateful", value = "grateful" },
        { label = "proud", value = "proud" },
        { label = "guilty", value = "guilty" },
        { label = "suspicious", value = "suspicious" },
        { label = "sad", value = "sad" },
        { label = "calm", value = "calm" },
        { label = "idles", value = "idles" },
    }
    for i = 1, #filterOptions do
        self.feelingFilterBox:addOptionWithData(filterOptions[i].label, filterOptions[i].value)
    end
    self.feelingFilterBox.selected = 1
    self:addChild(self.feelingFilterBox)

    self.searchBox = ISTextEntryBox:new("", 0, 0, 200, 24)
    self.searchBox:initialise()
    self.searchBox:instantiate()
    self.searchBox:setClearButton(true)
    self.searchBox.onTextChange = function()
        self:rebuildList()
    end
    self:addChild(self.searchBox)

    self.refreshListBtn = UI.CreateButton(self, {
        title = "Reload",
        target = self,
        onclick = UI.ButtonCallback(function()
            local reloadedXml = false
            if type(refreshAnimSets) == "function" then
                local ok = pcall(refreshAnimSets, true)
                reloadedXml = ok == true
            end
            self:rebuildList()
            self.lastStatus = string.format(
                "Loaded %d portrait states%s.",
                #(self.filteredEntries or {}),
                reloadedXml and " + reloaded AnimSets" or ""
            )
        end),
        variant = "quiet",
    })

    self.listBox = ISScrollingListBox:new(0, 0, 300, 240)
    self.listBox:initialise()
    self.listBox:instantiate()
    self.listBox.itemheight = 24
    self.listBox.selected = 1
    self.listBox.joypadParent = self
    self.listBox.font = UIFont.Small
    self.listBox.drawBorder = true
    self.listBox.doDrawItem = function(listSelf, y, item, alt)
        local scrollY = listSelf.getYScroll and listSelf:getYScroll() or 0
        if y + scrollY + listSelf.itemheight <= 0 or y + scrollY >= listSelf.height then
            return y + listSelf.itemheight
        end
        local r, g, b, a = 0.08, 0.11, 0.16, 0.85
        if listSelf.selected == item.index then
            r, g, b, a = 0.14, 0.34, 0.50, 0.95
        elseif alt then
            r, g, b, a = 0.10, 0.14, 0.20, 0.85
        end
        listSelf:drawRect(0, y, listSelf:getWidth(), listSelf.itemheight - 1, a, r, g, b)
        listSelf:drawText(item.text, 8, y + 4, 0.90, 0.94, 0.98, 1, listSelf.font)
        return y + listSelf.itemheight
    end
    self.listBox:setOnMouseDownFunction(self, ISPNCAnimationStudioPortraitTab.onListSelect)
    self.listBox:setOnMouseDoubleClick(self, ISPNCAnimationStudioPortraitTab.onListDoubleClick)
    self:addChild(self.listBox)

    self.playBtn = UI.CreateButton(self, {
        title = "Play (Registry)",
        target = self,
        onclick = UI.ButtonCallback(function() self:playSelected(false) end),
        variant = "primary",
    })
    self.forceHoldBtn = UI.CreateButton(self, {
        title = "Force Hold (60s)",
        target = self,
        onclick = UI.ButtonCallback(function() self:playSelected(true) end),
        variant = "quiet",
    })
    self.prevBtn = UI.CreateButton(self, {
        title = "< Prev",
        target = self,
        onclick = UI.ButtonCallback(function() self:stepSelection(-1) end),
        variant = "quiet",
    })
    self.nextBtn = UI.CreateButton(self, {
        title = "Next >",
        target = self,
        onclick = UI.ButtonCallback(function() self:stepSelection(1) end),
        variant = "quiet",
    })
    self.autoCycleBtn = UI.CreateButton(self, {
        title = "Auto-Cycle: OFF",
        target = self,
        onclick = UI.ButtonCallback(function() self:toggleAutoCycle() end),
        variant = "quiet",
    })

    -- Raw PNCPortraitState brute-force entry
    self.rawStateBox = ISTextEntryBox:new("cry_quiet", 0, 0, 200, 24)
    self.rawStateBox:initialise()
    self.rawStateBox:instantiate()
    self:addChild(self.rawStateBox)

    self.applyRawBtn = UI.CreateButton(self, {
        title = "Apply Raw State",
        target = self,
        onclick = UI.ButtonCallback(function()
            local raw = self.rawStateBox and self.rawStateBox:getText() or ""
            self:applyRawState(raw, 60000)
        end),
        variant = "primary",
    })
    self.reapplyBtn = UI.CreateButton(self, {
        title = "Re-Kick AnimGraph",
        target = self,
        onclick = UI.ButtonCallback(function() self:reKickAnimGraph() end),
        variant = "quiet",
    })

    ACTIVE_PORTRAIT_TAB = self
    self:rebuildList()
    self:onResponsiveLayout()
end

function ISPNCAnimationStudioPortraitTab:setContext(host)
    self.host = host
    self:refreshPortraitTarget(true)
end

function ISPNCAnimationStudioPortraitTab:resolvePortraitCharacter()
    if self.useLocalPlayer then
        if PsychopatzCore and PsychopatzCore.Players and PsychopatzCore.Players.GetLocal then
            return PsychopatzCore.Players.GetLocal(), { key = "local_player_portrait", name = "Local Player" }
        end
        if getSpecificPlayer then
            return getSpecificPlayer(0), { key = "local_player_portrait", name = "Local Player" }
        end
        return nil, {}
    end
    local body = self.host and self.host.resolveBody and self.host:resolveBody() or nil
    local npcId = self.host and tostring(self.host.npcId or "") or ""
    if body then
        return body, {
            key = "studio_portrait_" .. (npcId ~= "" and npcId or "npc"),
            npcID = npcId,
            name = self.host and self.host.npcName or "Target NPC",
        }
    end
    -- Fallback to local player so the portrait panel is always testable even with no NPC nearby
    if getSpecificPlayer then
        return getSpecificPlayer(0), { key = "local_player_fallback", name = "Local Player (Fallback)" }
    end
    return nil, {}
end

function ISPNCAnimationStudioPortraitTab:refreshPortraitTarget(force)
    if not self.portraitPart then return end
    local char, spec = self:resolvePortraitCharacter()
    spec = type(spec) == "table" and spec or {}
    spec.faceOnly = self.faceOnly == true

    local entry = (not self.useLocalPlayer) and resolveNpcEntry(spec.npcID) or nil
    local faction = nil
    if entry and ConvoContext and type(ConvoContext.FactionPresentation) == "function" then
        faction = ConvoContext.FactionPresentation(entry)
    end

    local bridge = ensureOwnerBridge(self)
    local displayName = tostring(spec.name or (entry and entry.name) or "TARGET NPC")
    local factionKnown = faction ~= nil and (faction.name ~= nil or faction.banner ~= nil)
    bridge.spec = {
        character = char,
        npcID = spec.npcID,
        backgroundID = "auto",
        factionKnown = factionKnown,
        factionName = faction and faction.name or nil,
        factionRole = faction and faction.role or nil,
        factionBanner = faction and faction.banner or nil,
        factionPresentation = faction,
        factionColor = faction and faction.color or nil,
        context = {
            actorID = spec.npcID,
            npcID = spec.npcID,
            npcName = displayName,
            factionKnown = factionKnown,
            factionName = faction and faction.name or nil,
            factionRole = faction and faction.role or nil,
            factionBanner = faction and faction.banner or nil,
            factionPresentation = faction,
            factionColor = faction and faction.color or nil,
        },
    }

    self.portraitPart.factionKnown = factionKnown
    self.portraitPart.factionName = faction and faction.name or nil
    self.portraitPart.factionPresentation = faction
    self.portraitPart.factionBanner = faction and faction.banner or nil
    self.portraitPart.factionColor = faction and faction.color or nil
    self.portraitPart._cachedBannerKey = nil
    self.portraitPart._cachedBannerInfo = nil

    self.portrait = self.portraitPart.portrait
    if self.portrait then
        self.portrait.faceOnly = self.faceOnly == true
    end
    if type(self.portraitPart.setTarget) == "function" then
        self.portraitPart:setTarget(char, spec)
    end
    if type(self.portraitPart.setBackground) == "function" then
        self.portraitPart:setBackground("auto")
    end
    if type(self.portraitPart.setReveal) == "function" then
        self.portraitPart:setReveal(1)
    end
    self.lastStatus = "Bound live conversation portrait to: " .. displayName
end

function ISPNCAnimationStudioPortraitTab:onFeelingFilterChanged()
    if self.feelingFilterBox and self.feelingFilterBox.getOptionData then
        local data = self.feelingFilterBox:getOptionData(self.feelingFilterBox.selected or 1)
        self.selectedFeelingFilter = tostring(data or "all")
    else
        self.selectedFeelingFilter = "all"
    end
    self:rebuildList()
    self.lastStatus = string.format(
        "Filter '%s': %d portrait states.",
        tostring(self.selectedFeelingFilter),
        #(self.filteredEntries or {})
    )
end

function ISPNCAnimationStudioPortraitTab:rebuildList()
    if not self.listBox then return end
    local q = string.lower(tostring(self.searchBox and self.searchBox:getText() or ""))
    local filt = string.lower(tostring(self.selectedFeelingFilter or "all"))
    self.listBox:clear()
    self.filteredEntries = {}

    local all = Animations and Animations.List
        and Animations.List({ hasPortrait = true }) or {}
    for i = 1, #all do
        local entry = all[i]
        local p = entry.portrait or {}
        local state = tostring(p.state or "")
        local pool = string.lower(tostring(entry.pool or ""))
        local matchesFilter = true
        if filt == "idles" then
            matchesFilter = (pool == "idle.mood") or (string.sub(state, 1, 5) == "idle_")
        elseif filt ~= "" and filt ~= "all" then
            matchesFilter = (pool == ("emotion." .. filt))
        end
        local hay = string.lower(tostring(entry.id or "") .. " " .. state .. " " .. tostring(entry.label or "") .. " " .. pool)
        if matchesFilter and (q == "" or string.find(hay, q, 1, true)) then
            local loopTag = p.looped == true and "loop" or "once"
            local intTag = entry.intensity and (", " .. tostring(entry.intensity)) or ""
            local line = string.format("[%s]  %s  (%dms, %s%s)", state, tostring(entry.id), tonumber(entry.durationMs) or 2200, loopTag, intTag)
            self.filteredEntries[#self.filteredEntries + 1] = entry
            self.listBox:addItem(line, entry)
        end
    end
    if #self.filteredEntries > 0 then
        self.listBox.selected = math.max(1, math.min(self.listBox.selected or 1, #self.filteredEntries))
    end
end

function ISPNCAnimationStudioPortraitTab:onListSelect(item)
    if type(item) == "table" and item.portrait and self.rawStateBox then
        self.rawStateBox:setText(tostring(item.portrait.state or ""))
    end
    self:playSelected(false)
end

function ISPNCAnimationStudioPortraitTab:onListDoubleClick(item)
    self:onListSelect(item)
end

function ISPNCAnimationStudioPortraitTab:playSelected(forceHold)
    if not self.portrait or not self.listBox then return end
    local idx = self.listBox.selected or 1
    local entry = self.filteredEntries[idx]
    if not entry then
        self.lastStatus = "No portrait animation selected."
        return
    end
    if forceHold then
        local st = entry.portrait and entry.portrait.state or entry.id
        self:applyRawState(st, 60000)
        return
    end
    local dur = tonumber(entry.durationMs) or 2200
    local ok = self.portrait:playAnimation(entry.id, dur)
    self.lastStatus = string.format(
        "playAnimation('%s', %dms) -> %s [state=%s]",
        tostring(entry.id),
        dur,
        ok == true and "OK" or "REJECTED",
        tostring(self.portrait.portraitAnimationState or "idle")
    )
end

function ISPNCAnimationStudioPortraitTab:applyRawState(rawState, durationMs)
    if not self.portrait then return end
    local st = tostring(rawState or "")
    st = string.gsub(st, "^%s+", "")
    st = string.gsub(st, "%s+$", "")
    if st == "" then
        self.lastStatus = "Enter a PNCPortraitState string first."
        return
    end
    local cur = nowMs()
    self.portrait.portraitAnimationEnabled = true
    self.portrait.weaponPoseActive = false
    self.portrait.portraitAnimationState = st
    self.portrait.portraitAnimationUntil = cur + math.max(1000, tonumber(durationMs) or 60000)
    self.portrait.animationAppliedState = nil
    self.portrait:applyAnimationVariables(st)
    self.portrait.animationAppliedState = st
    self.lastStatus = "FORCED PNCPortraitState='" .. st .. "' (bMoving=false, state=idle)"
end

function ISPNCAnimationStudioPortraitTab:reKickAnimGraph()
    if not self.portrait or not self.portrait.modelView then return end
    local st = self.portrait.portraitAnimationState or (self.rawStateBox and self.rawStateBox:getText()) or "idle"
    self.portrait:applyAnimationVariables("idle")
    self.portrait:applyAnimationVariables(st)
    self.portrait.animationAppliedState = st
    self.lastStatus = "Re-kicked AnimGraph: idle -> " .. tostring(st)
end

function ISPNCAnimationStudioPortraitTab:resetToIdle()
    self.autoCycle = false
    setBtn(self.autoCycleBtn, "Auto-Cycle: OFF", "quiet")
    if not self.portrait then return end
    self.portrait.portraitAnimationState = nil
    self.portrait.portraitAnimationUntil = nil
    self.portrait.speechAnimationUntil = nil
    self.portrait.animationAppliedState = "idle"
    self.portrait:applyAnimationVariables("idle")
    self.lastStatus = "Reset portrait to idle."
end

function ISPNCAnimationStudioPortraitTab:stepSelection(delta)
    local n = #self.filteredEntries
    if n == 0 or not self.listBox then return end
    local nextIdx = ((self.listBox.selected or 1) - 1 + delta) % n + 1
    self.listBox.selected = nextIdx
    if self.listBox.ensureVisible then self.listBox:ensureVisible(nextIdx) end
    local entry = self.filteredEntries[nextIdx]
    if entry and entry.portrait and self.rawStateBox then
        self.rawStateBox:setText(tostring(entry.portrait.state or ""))
    end
    self:playSelected(false)
end

function ISPNCAnimationStudioPortraitTab:toggleAutoCycle()
    self.autoCycle = not self.autoCycle
    self.lastCycleAt = nowMs()
    setBtn(
        self.autoCycleBtn,
        self.autoCycle and "Auto-Cycle: ON" or "Auto-Cycle: OFF",
        self.autoCycle and "selected" or "quiet"
    )
    if self.autoCycle then
        self:stepSelection(1)
    end
end

function ISPNCAnimationStudioPortraitTab:update()
    ISPanel.update(self)
    if self.autoCycle and #self.filteredEntries > 0 then
        local cur = nowMs()
        if cur - (self.lastCycleAt or 0) >= self.autoCycleIntervalMs then
            self.lastCycleAt = cur
            self:stepSelection(1)
        end
    end
end

function ISPNCAnimationStudioPortraitTab:prerender()
    ISPanel.prerender(self)
    local pad = 10
    local leftW = math.min(280, math.max(200, math.floor(self.width * 0.30)))
    local infoY = self.height - 62
    local activeState = self.portrait and tostring(self.portrait.animationAppliedState or self.portrait.portraitAnimationState or "idle") or "n/a"
    self:drawText("Applied PNCPortraitState: " .. activeState, pad, infoY, 0.45, 0.85, 1.0, 1, UIFont.Small)
    self:drawText(tostring(self.lastStatus or ""), pad, infoY + 18, 0.85, 0.90, 0.95, 1, UIFont.Small)
    self:drawText("Raw PNCPortraitState Override:", leftW + pad * 2, self.rawStateBox and (self.rawStateBox.y - 16) or 0, 0.72, 0.80, 0.90, 1, UIFont.Small)
end

function ISPNCAnimationStudioPortraitTab:onResponsiveLayout()
    local w = math.max(1, self.width)
    local h = math.max(1, self.height)
    local pad = 10
    local leftW = math.min(280, math.max(200, math.floor(w * 0.30)))
    local footerH = 68

    local portraitH = math.max(180, h - footerH - 76 - pad * 2)
    if self.portraitPart then
        Layout.SetBounds(self.portraitPart, pad, pad, leftW, portraitH)
        if type(self.portraitPart.onPartResize) == "function" then
            self.portraitPart:onPartResize()
        end
    end

    local halfBtn = math.floor((leftW - 6) / 2)
    local row1Y = pad + portraitH + 8
    local row2Y = row1Y + 30
    Layout.SetBounds(self.targetToggleBtn, pad, row1Y, halfBtn, 24)
    Layout.SetBounds(self.faceOnlyBtn, pad + halfBtn + 6, row1Y, leftW - halfBtn - 6, 24)
    Layout.SetBounds(self.resetIdleBtn, pad, row2Y, halfBtn, 24)
    Layout.SetBounds(self.pulseSpeechBtn, pad + halfBtn + 6, row2Y, leftW - halfBtn - 6, 24)

    -- Right column
    local rx = pad + leftW + 14
    local rw = math.max(220, w - rx - pad)
    local filterW = 116
    local reloadW = 84
    if self.feelingFilterBox then
        Layout.SetBounds(self.feelingFilterBox, rx, pad, filterW, 24)
    end
    local searchX = rx + filterW + 6
    local searchW = math.max(80, rw - filterW - reloadW - 12)
    Layout.SetBounds(self.searchBox, searchX, pad, searchW, 24)
    Layout.SetBounds(self.refreshListBtn, rx + rw - reloadW, pad, reloadW, 24)

    local listY = pad + 30
    local rawBlockH = 98
    local listH = math.max(120, h - listY - footerH - rawBlockH)
    Layout.SetBounds(self.listBox, rx, listY, rw, listH)

    local btnY = listY + listH + 8
    local bW = math.floor((rw - 24) / 5)
    Layout.SetBounds(self.playBtn, rx, btnY, bW, 26)
    Layout.SetBounds(self.forceHoldBtn, rx + (bW + 6) * 1, btnY, bW, 26)
    Layout.SetBounds(self.prevBtn, rx + (bW + 6) * 2, btnY, bW, 26)
    Layout.SetBounds(self.nextBtn, rx + (bW + 6) * 3, btnY, bW, 26)
    Layout.SetBounds(self.autoCycleBtn, rx + (bW + 6) * 4, btnY, rw - (bW + 6) * 4, 26)

    local rawY = btnY + 52
    local rawBtnW = 128
    local kickBtnW = 136
    local rawBoxW = math.max(90, rw - rawBtnW - kickBtnW - 12)
    Layout.SetBounds(self.rawStateBox, rx, rawY, rawBoxW, 26)
    Layout.SetBounds(self.applyRawBtn, rx + rawBoxW + 6, rawY, rawBtnW, 26)
    Layout.SetBounds(self.reapplyBtn, rx + rawBoxW + rawBtnW + 12, rawY, kickBtnW, 26)
end

function ISPNCAnimationStudioPortraitTab:new(x, y, width, height)
    local o = ISPanel:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    return o
end

return ISPNCAnimationStudioPortraitTab
