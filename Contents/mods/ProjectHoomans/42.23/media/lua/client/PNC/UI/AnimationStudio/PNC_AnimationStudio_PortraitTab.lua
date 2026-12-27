-- Dedicated Portrait Animation Debug & Brute-Force Lab tab for Animation Studio.
--
-- Embeds a live PsychopatzPortraitPanel bound to the selected Target NPC (or
-- Local Player), lists every portrait animation dynamically from
-- PsychopatzCore.Performance.Animations, and provides:
--   1. Production `playAnimation(id, dur)` testing
--   2. Raw `PNCPortraitState` override + forced `setVariable` re-apply
--   3. Auto-Cycle brute-force stepper (`Prev`, `Next`, `Auto-Cycle`) to rapidly
--      verify which AnimSet XMLs trigger in-game.

require "ISUI/ISPanel"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreEmotions"

PNC = PNC or {}
PNC.AnimationStudioTabs = PNC.AnimationStudioTabs or {}

local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Animations = PsychopatzCore.Performance and PsychopatzCore.Performance.Animations

local function nowMs()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    return 0
end

local function setBtn(button, title, variant)
    if not button then return end
    if button.setTitle then button:setTitle(title) else button.title = title end
    if UI.SetButtonVariant and variant then UI.SetButtonVariant(button, variant) end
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
    self.filteredEntries = {}

    -- Exact 1:1 parity with PsychopatzConversationPortrait_Setup.lua:
    -- animSetName="zombie", stateName="idle", portraitAnimation=true,
    -- zoom=14, yOffset=-0.85, faceOnly=true, and resized via setPortraitBounds().
    if PsychopatzPortraitPanel and type(PsychopatzPortraitPanel.new) == "function" then
        self.portrait = PsychopatzPortraitPanel:new(10, 10, 220, 260, {
            showBackground = true,
            showBorder = true,
            faceOnly = true,
            animate = true,
            portraitAnimation = true,
            animSetName = "zombie",
            stateName = "idle",
            zoom = 14,
            yOffset = -0.85,
            padding = 2,
            screenVariant = "subtle",
        })
        self.portrait:initialise()
        self.portrait:instantiate()
        self:addChild(self.portrait)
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

    -- Right column: Search + List + Brute-Force + Raw State Override
    self.searchBox = ISTextEntryBox:new("", 0, 0, 200, 24)
    self.searchBox:initialise()
    self.searchBox:instantiate()
    self.searchBox:setClearButton(true)
    self.searchBox.onTextChange = function()
        self:rebuildList()
    end
    self:addChild(self.searchBox)

    self.refreshListBtn = UI.CreateButton(self, {
        title = "Reload List",
        target = self,
        onclick = UI.ButtonCallback(function() self:rebuildList() end),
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
    if not self.portrait or type(self.portrait.setTarget) ~= "function" then return end
    local char, spec = self:resolvePortraitCharacter()
    spec.faceOnly = self.faceOnly == true
    self.portrait.faceOnly = self.faceOnly == true
    self.portrait:setTarget(char, spec, force == true)
    self.lastStatus = "Bound portrait to: " .. tostring(spec.name or "none")
end

function ISPNCAnimationStudioPortraitTab:rebuildList()
    if not self.listBox then return end
    local q = string.lower(tostring(self.searchBox and self.searchBox:getText() or ""))
    self.listBox:clear()
    self.filteredEntries = {}

    local all = Animations and Animations.List
        and Animations.List({ hasPortrait = true }) or {}
    for i = 1, #all do
        local entry = all[i]
        local p = entry.portrait or {}
        local state = tostring(p.state or "")
        local hay = string.lower(tostring(entry.id or "") .. " " .. state .. " " .. tostring(entry.label or ""))
        if q == "" or string.find(hay, q, 1, true) then
            local loopTag = p.looped == true and "loop" or "once"
            local line = string.format("[%s]  %s  (%dms, %s)", state, tostring(entry.id), tonumber(entry.durationMs) or 2200, loopTag)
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
    if self.portrait then
        if type(self.portrait.setPortraitBounds) == "function" then
            self.portrait:setPortraitBounds(pad, pad, leftW, portraitH)
        else
            Layout.SetBounds(self.portrait, pad, pad, leftW, portraitH)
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
    local reloadW = 92
    Layout.SetBounds(self.searchBox, rx, pad, rw - reloadW - 6, 24)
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
