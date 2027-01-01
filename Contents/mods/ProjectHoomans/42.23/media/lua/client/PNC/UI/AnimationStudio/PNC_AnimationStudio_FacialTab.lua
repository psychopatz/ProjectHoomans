-- Dedicated Faces & Emotes lab tab for Animation Studio.
-- Exercises the production PsychopatzCore.Performance.Facial pipeline across:
--   * Portrait Only / Live 3D World Body / Both
--   * Selected Managed NPC / Local Player
--   * All 12 canonical feelings (x3 intensities) + optional synchronized .x clip
--   * All 12 multi-beat physical & vocal reflexes (Achoo, Yawn, Cough, etc.)
--   * Emotive word-by-word lip-sync + Manual 3-layer UV inspector + live telemetry.
-- 100% pure Lua / Kahlua2-safe.

require "ISUI/ISPanel"
require "ISUI/ISComboBox"
require "ISUI/ISTextEntryBox"
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait"
require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
require "PsychopatzCore/Performance/PsychopatzPerformanceFacial"
require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
require "PsychopatzCore/UI/PsychopatzFacialSettings"

PNC = PNC or {}
PNC.AnimationStudioTabs = PNC.AnimationStudioTabs or {}

local UI = PsychopatzCore.UI
local Layout = UI.Layout
local FacialCatalog = PsychopatzCore.Performance and PsychopatzCore.Performance.Facial
    and PsychopatzCore.Performance.Facial.Catalog
local Facial = PsychopatzCore.Performance and PsychopatzCore.Performance.Facial
local FacialSettings = PsychopatzCore.FacialSettings

local FEELINGS = {
    { id = "calm", label = "Calm", family = "baseline" },
    { id = "happy", label = "Happy", family = "positive" },
    { id = "grateful", label = "Grateful", family = "positive" },
    { id = "flirty", label = "Flirty", family = "positive" },
    { id = "proud", label = "Proud", family = "positive" },
    { id = "sad", label = "Sad", family = "vulnerable" },
    { id = "afraid", label = "Afraid", family = "vulnerable" },
    { id = "guilty", label = "Guilty", family = "vulnerable" },
    { id = "annoyed", label = "Annoyed", family = "aversive" },
    { id = "angry", label = "Angry", family = "aversive" },
    { id = "disgust", label = "Disgust", family = "aversive" },
    { id = "suspicious", label = "Suspicious", family = "aversive" },
}

local REFLEXES = {
    { id = "sneeze", label = "Achoo!" },
    { id = "yawn", label = "Yawn" },
    { id = "cough", label = "Cough" },
    { id = "pain", label = "Pain" },
    { id = "shout", label = "Shout" },
    { id = "gasp", label = "Gasp" },
    { id = "cry", label = "Sob" },
    { id = "laugh", label = "Laugh" },
    { id = "kiss", label = "Kiss" },
    { id = "gag", label = "Gag" },
    { id = "shiver", label = "Shiver" },
    { id = "sleep", label = "Sleep" },
}

local ACTIVITIES = {
    { id = "eat", label = "Eat / Chew" },
    { id = "drink", label = "Drink / Sip" },
    { id = "smoke", label = "Smoke" },
    { id = "pills", label = "Take Pills" },
}

local VISEME_TEST_LINE = "*coughs softly* Oh! We have five boxes of food, Mom!"

local SAMPLE_LINE_BY_FEELING = {
    calm = "Take a breath. We still have canned soup, clean bandages, and half a tank left.",
    happy = "*grins warmly* Hey! Look who actually made it back in one piece!",
    grateful = "*exhales softly* Seriously, thank you. I would not have made it without you.",
    flirty = "*tilts head slowly* Well now... did not expect company this good out here.",
    proud = "Cleared the whole block myself. Told you we could hold this street!",
    sad = "*lowers gaze* We lost them back at the highway... nothing left to go back for.",
    afraid = "*shivers and glances back* Wait... did you hear that scratching at the door?!",
    guilty = "*rubs neck awkwardly* Look, I messed up... I should have checked the latch.",
    annoyed = "*pinches bridge of nose* Are we seriously doing this again right now?",
    angry = "*glares fiercely* You left the gate wide open! Are you trying to get us killed?!",
    disgust = "*waves hand in front of face* Ugh, get that rotten mess away from me!",
    suspicious = "*narrows eyes* Funny story... how exactly did you end up with that radio?",
}

local function setBtn(button, title, variant)
    if not button then return end
    if button.setTitle then button:setTitle(title) else button.title = title end
    if UI.SetButtonVariant and variant then UI.SetButtonVariant(button, variant) end
end

local function ensureOwnerBridge(tab)
    if tab._facialOwnerBridge then return tab._facialOwnerBridge end
    local bridge = {
        spec = {
            backgroundID = "auto",
            context = { npcName = "TARGET" },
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
    tab._facialOwnerBridge = bridge
    return bridge
end

local function resolveLocalPlayer()
    if PsychopatzCore and PsychopatzCore.Players and PsychopatzCore.Players.GetLocal then
        return PsychopatzCore.Players.GetLocal()
    end
    if type(getSpecificPlayer) == "function" then return getSpecificPlayer(0) end
    if type(getPlayer) == "function" then
        local ok, p = pcall(getPlayer)
        if ok then return p end
    end
    return nil
end

ISPNCAnimationStudioFacialTab = ISPanel:derive("ISPNCAnimationStudioFacialTab")

function ISPNCAnimationStudioFacialTab:initialise()
    ISPanel.initialise(self)
    self:noBackground()
end

function ISPNCAnimationStudioFacialTab:createChildren()
    ISPanel.createChildren(self)

    self.useLocalPlayer = false
    self.faceOnly = true
    self.applySink = "both" -- "portrait" | "world" | "both"
    self.alsoPlayClip = true
    self.selectedFeeling = "calm"
    self.selectedIntensity = "moderate"
    self.activeActivityId = nil
    self.manualBlink = nil
    self.lastStatus = "Ready. Pick a feeling, reflex, activity, or speak a line."
    self.feelingButtons = {}
    self.reflexButtons = {}
    self.activityButtons = {}
    self.intensityButtons = {}

    local bridge = ensureOwnerBridge(self)
    if PsychopatzConversationPortrait and type(PsychopatzConversationPortrait.new) == "function" then
        self.portraitPart = PsychopatzConversationPortrait:new(10, 10, 240, 260, {
            owner = bridge,
            showNameplate = false,
            backgroundID = "auto",
            minimumWidth = 150,
            minimumHeight = 150,
            title = { key = "UI_PsychopatzConversation_Portrait", fallback = "FACIAL PREVIEW" },
        })
        self.portraitPart:initialise()
        self.portraitPart:instantiate()
        self.portraitPart:setReveal(1)
        self:addChild(self.portraitPart)
        self.portrait = self.portraitPart.portrait
    end

    -- Left controls under portrait
    self.targetToggleBtn = UI.CreateButton(self, {
        title = "Target: NPC",
        target = self,
        onclick = UI.ButtonCallback(function()
            self.useLocalPlayer = not self.useLocalPlayer
            setBtn(self.targetToggleBtn,
                self.useLocalPlayer and "Target: Player" or "Target: NPC",
                self.useLocalPlayer and "selected" or "quiet")
            self:refreshTarget(true)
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
            if self.portrait then
                self.portrait.faceOnly = self.faceOnly
                if type(self.portrait.setViewRegion) == "function" then
                    self.portrait:setViewRegion(self.faceOnly and "head" or "body", true, false)
                end
            end
            self:refreshTarget(true)
        end),
        variant = "selected",
    })
    self.applySinkBtn = UI.CreateButton(self, {
        title = "Apply: Both",
        target = self,
        onclick = UI.ButtonCallback(function()
            if self.applySink == "both" then
                self.applySink = "portrait"
                setBtn(self.applySinkBtn, "Apply: Portrait", "quiet")
            elseif self.applySink == "portrait" then
                self.applySink = "world"
                setBtn(self.applySinkBtn, "Apply: Live 3D", "primary")
            else
                self.applySink = "both"
                setBtn(self.applySinkBtn, "Apply: Both", "selected")
            end
            self.lastStatus = "Apply sink set to: " .. self.applySink
        end),
        variant = "selected",
    })
    self.alsoClipBtn = UI.CreateButton(self, {
        title = "Play .x Clip: ON",
        target = self,
        onclick = UI.ButtonCallback(function()
            self.alsoPlayClip = not self.alsoPlayClip
            setBtn(self.alsoClipBtn,
                self.alsoPlayClip and "Play .x Clip: ON" or "Play .x Clip: OFF",
                self.alsoPlayClip and "selected" or "quiet")
        end),
        variant = "selected",
    })
    self.openSettingsBtn = UI.CreateButton(self, {
        title = "Facial Settings",
        target = self,
        onclick = UI.ButtonCallback(function()
            if FacialSettings and type(FacialSettings.Open) == "function" then
                FacialSettings.Open()
            end
        end),
        variant = "quiet",
    })
    self.resetFaceBtn = UI.CreateButton(self, {
        title = "Strip / Reset",
        target = self,
        onclick = UI.ButtonCallback(function() self:resetFace() end),
        variant = "danger",
    })

    -- Right column Section 1: Intensity + 12 Canonical Feelings
    for _, inten in ipairs({ "mild", "moderate", "strong" }) do
        local label = string.upper(string.sub(inten, 1, 1)) .. string.sub(inten, 2)
        local btn = UI.CreateButton(self, {
            title = label,
            target = self,
            onclick = UI.ButtonCallback(function()
                self.selectedIntensity = inten
                self:syncIntensityButtons()
                self:applyFeeling(self.selectedFeeling)
            end),
            variant = (inten == self.selectedIntensity) and "selected" or "quiet",
        })
        self.intensityButtons[inten] = btn
    end

    for i = 1, #FEELINGS do
        local f = FEELINGS[i]
        local btn = UI.CreateButton(self, {
            title = f.label,
            target = self,
            onclick = UI.ButtonCallback(function()
                self:applyFeeling(f.id)
            end),
            variant = (f.id == self.selectedFeeling) and "selected" or "quiet",
        })
        self.feelingButtons[i] = { id = f.id, button = btn }
    end

    -- Right column Section 2: 12 Multi-Beat Physical & Vocal Reflexes
    for i = 1, #REFLEXES do
        local rx = REFLEXES[i]
        local btn = UI.CreateButton(self, {
            title = rx.label,
            target = self,
            onclick = UI.ButtonCallback(function()
                self:triggerReflex(rx.id)
            end),
            variant = "quiet",
        })
        self.reflexButtons[i] = { id = rx.id, button = btn }
    end

    -- Right column Section 2B: 4 Looping Consumable Activities
    for i = 1, #ACTIVITIES do
        local act = ACTIVITIES[i]
        local btn = UI.CreateButton(self, {
            title = act.label,
            target = self,
            onclick = UI.ButtonCallback(function()
                self:toggleActivity(act.id)
            end),
            variant = "quiet",
        })
        self.activityButtons[i] = { id = act.id, button = btn }
    end

    -- Right column Section 3: Emotive Viseme Speech Lip-Sync Bar
    self.speechBox = ISTextEntryBox:new(SAMPLE_LINE_BY_FEELING.calm, 0, 0, 260, 24)
    self.speechBox:initialise()
    self.speechBox:instantiate()
    self:addChild(self.speechBox)

    self.visemeTestBtn = UI.CreateButton(self, {
        title = "Viseme",
        target = self,
        onclick = UI.ButtonCallback(function()
            if self.speechBox and self.speechBox.setText then
                self.speechBox:setText(VISEME_TEST_LINE)
            end
            self:speakCurrentLine()
        end),
        variant = "primary",
    })
    self.speakBtn = UI.CreateButton(self, {
        title = "Speak",
        target = self,
        onclick = UI.ButtonCallback(function() self:speakCurrentLine() end),
        variant = "good",
    })
    self.stopSpeakBtn = UI.CreateButton(self, {
        title = "Stop",
        target = self,
        onclick = UI.ButtonCallback(function() self:stopSpeech() end),
        variant = "quiet",
    })

    -- Right column Section 4: Manual 3-Layer UV Inspector
    self.upperBox = ISComboBox:new(0, 0, 140, 24, self, ISPNCAnimationStudioFacialTab.onManualLayerChanged)
    self.upperBox:initialise()
    self.upperBox:instantiate()
    self.upperBox:addOptionWithData("Upper: Auto", "")
    local uppers = (FacialCatalog and FacialCatalog.UPPER_VARIANTS) or {}
    for i = 1, #uppers do
        self.upperBox:addOptionWithData("Upper: " .. uppers[i], uppers[i])
    end
    self.upperBox.selected = 1
    self:addChild(self.upperBox)

    self.mouthBox = ISComboBox:new(0, 0, 140, 24, self, ISPNCAnimationStudioFacialTab.onManualLayerChanged)
    self.mouthBox:initialise()
    self.mouthBox:instantiate()
    self.mouthBox:addOptionWithData("Mouth: Auto", "")
    local mouths = (FacialCatalog and FacialCatalog.MOUTH_VARIANTS) or {}
    for i = 1, #mouths do
        self.mouthBox:addOptionWithData("Mouth: " .. mouths[i], mouths[i])
    end
    self.mouthBox.selected = 1
    self:addChild(self.mouthBox)

    self.holdBlinkBtn = UI.CreateButton(self, {
        title = "Hold Blink",
        target = self,
        onclick = UI.ButtonCallback(function()
            self.manualBlink = (self.manualBlink == "blink") and nil or "blink"
            self:syncManualBlinkButtons()
            self:onManualLayerChanged()
        end),
        variant = "quiet",
    })
    self.holdSqueezeBtn = UI.CreateButton(self, {
        title = "Hold ><",
        target = self,
        onclick = UI.ButtonCallback(function()
            self.manualBlink = (self.manualBlink == "squeeze") and nil or "squeeze"
            self:syncManualBlinkButtons()
            self:onManualLayerChanged()
        end),
        variant = "quiet",
    })

    self:onResponsiveLayout()
end

function ISPNCAnimationStudioFacialTab:syncIntensityButtons()
    for inten, btn in pairs(self.intensityButtons or {}) do
        setBtn(btn, string.upper(string.sub(inten, 1, 1)) .. string.sub(inten, 2),
            inten == self.selectedIntensity and "selected" or "quiet")
    end
end

function ISPNCAnimationStudioFacialTab:syncFeelingButtons()
    for i = 1, #(self.feelingButtons or {}) do
        local entry = self.feelingButtons[i]
        setBtn(entry.button, entry.button.title,
            entry.id == self.selectedFeeling and "selected" or "quiet")
    end
end

function ISPNCAnimationStudioFacialTab:syncManualBlinkButtons()
    setBtn(self.holdBlinkBtn, self.manualBlink == "blink" and "Blink: HELD" or "Hold Blink",
        self.manualBlink == "blink" and "selected" or "quiet")
    setBtn(self.holdSqueezeBtn, self.manualBlink == "squeeze" and "Squeeze: HELD" or "Hold ><",
        self.manualBlink == "squeeze" and "selected" or "quiet")
end

function ISPNCAnimationStudioFacialTab:setContext(host)
    self.host = host
    self:refreshTarget(true)
end

function ISPNCAnimationStudioFacialTab:resolveTargetBody()
    if self.useLocalPlayer then
        return resolveLocalPlayer(), { key = "facial_studio_player", name = "Local Player" }
    end
    local body = self.host and self.host.resolveBody and self.host:resolveBody() or nil
    local npcId = self.host and tostring(self.host.npcId or "") or ""
    if body then
        return body, {
            key = "facial_studio_npc_" .. (npcId ~= "" and npcId or "live"),
            npcID = npcId,
            actorID = npcId,
            name = self.host and self.host.npcName or "Selected NPC",
        }
    end
    return resolveLocalPlayer(), { key = "facial_studio_player_fallback", name = "Local Player (Fallback)" }
end

function ISPNCAnimationStudioFacialTab:refreshTarget(force)
    if not self.portraitPart then return end
    local char, spec = self:resolveTargetBody()
    spec = spec or {}
    spec.faceOnly = self.faceOnly
    if self._facialOwnerBridge and self._facialOwnerBridge.spec and self._facialOwnerBridge.spec.context then
        self._facialOwnerBridge.spec.context.npcName = spec.name or "TARGET"
    end
    if type(self.portraitPart.setTarget) == "function" then
        self.portraitPart:setTarget(char, spec)
    end
    if self.portrait and force and self.portrait.setFacialFeeling then
        self.portrait:setFacialFeeling(self.selectedFeeling, self.selectedIntensity)
    end
end

function ISPNCAnimationStudioFacialTab:wantPortrait()
    return self.applySink == "portrait" or self.applySink == "both"
end

function ISPNCAnimationStudioFacialTab:wantWorld()
    return self.applySink == "world" or self.applySink == "both"
end

function ISPNCAnimationStudioFacialTab:applyFeeling(feelingID)
    self.selectedFeeling = tostring(feelingID or "calm")
    self:syncFeelingButtons()
    if self.upperBox then self.upperBox.selected = 1 end
    if self.mouthBox then self.mouthBox.selected = 1 end
    self.manualBlink = nil
    self:syncManualBlinkButtons()

    local sample = SAMPLE_LINE_BY_FEELING[self.selectedFeeling]
    if sample and self.speechBox and self.speechBox.setText then
        self.speechBox:setText(sample)
    end

    local fSpec = FacialCatalog and FacialCatalog.GetFeeling and FacialCatalog.GetFeeling(self.selectedFeeling) or nil
    local family = fSpec and fSpec.family or "baseline"
    local applied = {}

    if self:wantPortrait() and self.portrait then
        if self.portrait.clearFacialManualOverride then self.portrait:clearFacialManualOverride() end
        if self.portrait.setRestingMood then
            self.portrait:setRestingMood(family, self.selectedFeeling, self.selectedIntensity)
        elseif self.portrait.setFacialFeeling then
            self.portrait:setFacialFeeling(self.selectedFeeling, self.selectedIntensity)
        end
        if self.alsoPlayClip and self.portrait.playAnimation then
            self.portrait:playAnimation("emotion." .. self.selectedFeeling, 2200)
        end
        applied[#applied + 1] = "Portrait"
    end

    if self:wantWorld() and Facial then
        local body = self:resolveTargetBody()
        if body then
            local ok, reason = Facial.IsEligibleWorldBody(body)
            if ok then
                Facial.SetBodyFeeling(body, self.selectedFeeling, self.selectedIntensity)
                Facial.Tick()
                applied[#applied + 1] = "Live3D"
            else
                applied[#applied + 1] = "Live3D blocked(" .. tostring(reason) .. ")"
            end
        end
    end

    self.lastStatus = "Feeling [" .. self.selectedFeeling .. "/" .. self.selectedIntensity .. "] -> "
        .. (#applied > 0 and table.concat(applied, " + ") or "none")
end

function ISPNCAnimationStudioFacialTab:triggerReflex(reflexID)
    local applied = {}
    if self:wantPortrait() and self.portrait and self.portrait.triggerFacialReflex then
        self.portrait:triggerFacialReflex(reflexID)
        applied[#applied + 1] = "Portrait"
    end
    if self:wantWorld() and Facial then
        local body = self:resolveTargetBody()
        if body then
            local ok, reason = Facial.IsEligibleWorldBody(body)
            if ok then
                Facial.TriggerBodyReflex(body, reflexID)
                Facial.Tick()
                applied[#applied + 1] = "Live3D"
            else
                applied[#applied + 1] = "Live3D blocked(" .. tostring(reason) .. ")"
            end
        end
    end
    self.lastStatus = "Reflex [" .. tostring(reflexID) .. "] -> "
        .. (#applied > 0 and table.concat(applied, " + ") or "none")
end

function ISPNCAnimationStudioFacialTab:speakCurrentLine()
    local line = (self.speechBox and self.speechBox:getText()) or ""
    if line == "" then line = SAMPLE_LINE_BY_FEELING[self.selectedFeeling] or "Testing speech." end
    local applied = {}
    if self:wantPortrait() and self.portrait then
        if self.portrait.clearFacialManualOverride then self.portrait:clearFacialManualOverride() end
        if self.portrait.pulseSpeech then
            local gesture = self.alsoPlayClip and ("emotion." .. self.selectedFeeling) or nil
            self.portrait:pulseSpeech(line, gesture, {
                feeling = self.selectedFeeling,
                intensity = self.selectedIntensity,
            })
        elseif self.portrait.startFacialSpeech then
            self.portrait:startFacialSpeech(line, {
                feeling = self.selectedFeeling,
                intensity = self.selectedIntensity,
            })
        end
        applied[#applied + 1] = "Portrait"
    end
    if self:wantWorld() and Facial then
        local body = self:resolveTargetBody()
        if body then
            local ok, reason = Facial.IsEligibleWorldBody(body)
            if ok then
                Facial.StartBodySpeech(body, line, {
                    feeling = self.selectedFeeling,
                    intensity = self.selectedIntensity,
                })
                Facial.Tick()
                applied[#applied + 1] = "Live3D"
            else
                applied[#applied + 1] = "Live3D blocked(" .. tostring(reason) .. ")"
            end
        end
    end
    self.lastStatus = "Speaking [" .. self.selectedFeeling .. "] -> " .. table.concat(applied, " + ")
end

function ISPNCAnimationStudioFacialTab:stopSpeech()
    if self.portrait and self.portrait.stopFacialSpeech then
        self.portrait:stopFacialSpeech()
    end
    if Facial then
        local body = self:resolveTargetBody()
        if body then Facial.StopBodySpeech(body) end
    end
    self.lastStatus = "Stopped active facial speech."
end

function ISPNCAnimationStudioFacialTab:onManualLayerChanged()
    local upper = self.upperBox and self.upperBox.getOptionData
        and self.upperBox:getOptionData(self.upperBox.selected) or ""
    local mouth = self.mouthBox and self.mouthBox.getOptionData
        and self.mouthBox:getOptionData(self.mouthBox.selected) or ""
    if upper == "" then upper = nil end
    if mouth == "" then mouth = nil end
    if self.portrait and self.portrait.setFacialManualOverride then
        if not upper and not mouth and not self.manualBlink then
            self.portrait:clearFacialManualOverride()
        else
            self.portrait:setFacialManualOverride({
                upper = upper,
                blink = self.manualBlink,
                mouth = mouth,
            })
        end
    end
    self.lastStatus = "Manual UV: upper=" .. tostring(upper or "auto")
        .. " blink=" .. tostring(self.manualBlink or "auto")
        .. " mouth=" .. tostring(mouth or "auto")
end

function ISPNCAnimationStudioFacialTab:syncActivityButtons()
    for i = 1, #(self.activityButtons or {}) do
        local entry = self.activityButtons[i]
        setBtn(entry.button, entry.button.title,
            entry.id == self.activeActivityId and "selected" or "quiet")
    end
end

function ISPNCAnimationStudioFacialTab:toggleActivity(activityID)
    local nextId = (self.activeActivityId == activityID) and nil or activityID
    self.activeActivityId = nextId
    self:syncActivityButtons()
    local applied = {}
    if self:wantPortrait() and self.portrait then
        if nextId and self.portrait.setFacialActivity then
            self.portrait:setFacialActivity(nextId)
            applied[#applied + 1] = "Portrait"
        elseif not nextId and self.portrait.clearFacialActivity then
            self.portrait:clearFacialActivity()
            applied[#applied + 1] = "Portrait(cleared)"
        end
    end
    if self:wantWorld() and Facial then
        local body = self:resolveTargetBody()
        if body then
            if nextId then
                local ok, reason = Facial.IsEligibleWorldBody(body)
                if ok then
                    Facial.SetBodyActivity(body, nextId)
                    Facial.Tick()
                    applied[#applied + 1] = "Live3D"
                else
                    applied[#applied + 1] = "Live3D blocked(" .. tostring(reason) .. ")"
                end
            else
                Facial.ClearBodyActivity(body)
                Facial.Tick()
                applied[#applied + 1] = "Live3D(cleared)"
            end
        end
    end
    self.lastStatus = nextId
        and ("Activity [" .. tostring(nextId) .. "] -> " .. table.concat(applied, " + "))
        or ("Stopped activity -> " .. table.concat(applied, " + "))
end

function ISPNCAnimationStudioFacialTab:resetFace()
    self.manualBlink = nil
    self.activeActivityId = nil
    self:syncManualBlinkButtons()
    self:syncActivityButtons()
    if self.upperBox then self.upperBox.selected = 1 end
    if self.mouthBox then self.mouthBox.selected = 1 end
    if self.portrait then
        if self.portrait.stopFacialSpeech then self.portrait:stopFacialSpeech() end
        if self.portrait.clearFacialActivity then self.portrait:clearFacialActivity() end
        if self.portrait.clearFacialManualOverride then self.portrait:clearFacialManualOverride() end
        if self.portrait.setRestingMood then self.portrait:setRestingMood("baseline", "calm", "moderate") end
    end
    if Facial then
        local body = self:resolveTargetBody()
        if body then Facial.ClearBody(body) end
    end
    self.selectedFeeling = "calm"
    self:syncFeelingButtons()
    self.lastStatus = "Reset & stripped facial overlays."
end

function ISPNCAnimationStudioFacialTab:cleanup()
    if self.portrait and type(self.portrait.disposeFacial) == "function" then
        self.portrait:disposeFacial()
    end
end

function ISPNCAnimationStudioFacialTab:prerender()
    ISPanel.prerender(self)
    local pad = 10
    local leftW = math.min(270, math.max(200, math.floor(self.width * 0.29)))
    local rx = pad + leftW + 14

    if self.feelingButtons[1] and self.feelingButtons[1].button then
        self:drawText("12 Canonical Feelings + Intensity:", rx, pad, 0.72, 0.86, 0.96, 1, UIFont.Small)
    end
    if self.reflexButtons[1] and self.reflexButtons[1].button then
        self:drawText("12 Physical & Vocal Reflexes:", rx, self.reflexButtons[1].button.y - 16, 0.96, 0.72, 0.82, 1, UIFont.Small)
    end
    if self.activityButtons[1] and self.activityButtons[1].button then
        self:drawText("Consumable Activities (Eat / Drink / Smoke / Pills):", rx, self.activityButtons[1].button.y - 16, 0.96, 0.86, 0.56, 1, UIFont.Small)
    end
    if self.speechBox then
        self:drawText("7-Viseme Speech Lip-Sync (*stage directions* auto-trigger reflexes):", rx, self.speechBox.y - 16, 0.65, 0.92, 0.78, 1, UIFont.Small)
    end
    if self.upperBox then
        self:drawText("Manual 3-Layer UV Inspector (Portrait):", rx, self.upperBox.y - 16, 0.76, 0.82, 0.92, 1, UIFont.Small)
    end

    -- Footer Telemetry Strip
    local infoY = self.height - 56
    local dbg = self.portrait and self.portrait.getFacialDebugState and self.portrait:getFacialDebugState() or nil
    local body = self:resolveTargetBody()
    local elig, reason = false, "no_facial"
    if Facial and body then elig, reason = Facial.IsEligibleWorldBody(body) end
    local sum = Facial and Facial.GetSettingsSummary and Facial.GetSettingsSummary() or {}

    local line1 = string.format(
        "Face: upper=%s blink=%s mouth=%s reflex=%s act=%s | World3D=%s (%s)",
        tostring(dbg and dbg.upper or "off"),
        tostring(dbg and dbg.blink or "-"),
        tostring(dbg and dbg.mouth or "off"),
        tostring(dbg and dbg.reflex or "-"),
        tostring(dbg and dbg.activity or "-"),
        elig and "ELIGIBLE" or "BLOCKED",
        tostring(reason or "")
    )
    local line2 = string.format(
        "Settings: Master=%s Portrait=%s ModNPC=%s Player=%s%s | %s",
        sum.enabled ~= false and "ON" or "OFF",
        sum.portraitFaces ~= false and "ON" or "OFF",
        sum.worldNpcFaces ~= false and "ON" or "OFF",
        sum.playerFace ~= false and "ON" or "OFF",
        sum.spongieYield and " (SpongieYield)" or "",
        tostring(self.lastStatus or "")
    )
    self:drawText(line1, pad, infoY, 0.48, 0.88, 1.0, 1, UIFont.Small)
    self:drawText(line2, pad, infoY + 18, 0.84, 0.90, 0.95, 1, UIFont.Small)
end

function ISPNCAnimationStudioFacialTab:onResponsiveLayout()
    if (self.width or 0) <= 1 or (self.height or 0) <= 1 then return end
    local w = math.max(1, self.width)
    local h = math.max(1, self.height)
    local pad = 10
    local leftW = math.min(270, math.max(200, math.floor(w * 0.29)))
    local footerH = 62

    local leftCtrlH = 98
    local portraitH = math.max(160, h - footerH - leftCtrlH - pad * 2)
    if self.portraitPart then
        Layout.SetBounds(self.portraitPart, pad, pad, leftW, portraitH)
        if type(self.portraitPart.onPartResize) == "function" then
            self.portraitPart:onPartResize()
        end
    end

    local halfW = math.floor((leftW - 6) / 2)
    local r1 = pad + portraitH + 8
    local r2 = r1 + 30
    local r3 = r2 + 30
    Layout.SetBounds(self.targetToggleBtn, pad, r1, halfW, 24)
    Layout.SetBounds(self.faceOnlyBtn, pad + halfW + 6, r1, leftW - halfW - 6, 24)
    Layout.SetBounds(self.applySinkBtn, pad, r2, halfW, 24)
    Layout.SetBounds(self.alsoClipBtn, pad + halfW + 6, r2, leftW - halfW - 6, 24)
    Layout.SetBounds(self.openSettingsBtn, pad, r3, halfW, 24)
    Layout.SetBounds(self.resetFaceBtn, pad + halfW + 6, r3, leftW - halfW - 6, 24)

    -- Right column sections
    local rx = pad + leftW + 14
    local rw = math.max(260, w - rx - pad)
    local curY = pad + 18

    -- Intensity 3-up
    local intenW = math.floor((rw - 12) / 3)
    local idx = 0
    for _, inten in ipairs({ "mild", "moderate", "strong" }) do
        local btn = self.intensityButtons[inten]
        if btn then
            Layout.SetBounds(btn, rx + (intenW + 6) * idx, curY,
                idx == 2 and (rw - (intenW + 6) * 2) or intenW, 24)
        end
        idx = idx + 1
    end
    curY = curY + 30

    -- 12 Feelings (4 cols x 3 rows)
    local cols = 4
    local fBtnW = math.floor((rw - (cols - 1) * 6) / cols)
    for i = 1, #self.feelingButtons do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local bx = rx + col * (fBtnW + 6)
        local bw = (col == cols - 1) and (rw - col * (fBtnW + 6)) or fBtnW
        Layout.SetBounds(self.feelingButtons[i].button, bx, curY + row * 28, bw, 24)
    end
    curY = curY + 3 * 28 + 24

    -- 12 Reflexes (4 cols x 3 rows)
    for i = 1, #self.reflexButtons do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local bx = rx + col * (fBtnW + 6)
        local bw = (col == cols - 1) and (rw - col * (fBtnW + 6)) or fBtnW
        Layout.SetBounds(self.reflexButtons[i].button, bx, curY + row * 28, bw, 24)
    end
    curY = curY + 3 * 28 + 22

    -- 4 Consumable Activities (4 cols x 1 row)
    for i = 1, #self.activityButtons do
        local col = (i - 1) % cols
        local bx = rx + col * (fBtnW + 6)
        local bw = (col == cols - 1) and (rw - col * (fBtnW + 6)) or fBtnW
        Layout.SetBounds(self.activityButtons[i].button, bx, curY, bw, 24)
    end
    curY = curY + 46

    -- Speech Lip-Sync bar (Box + Viseme + Speak + Stop)
    local visW = 64
    local speakW = 68
    local stopW = 54
    local boxW = math.max(90, rw - visW - speakW - stopW - 18)
    Layout.SetBounds(self.speechBox, rx, curY, boxW, 26)
    Layout.SetBounds(self.visemeTestBtn, rx + boxW + 6, curY, visW, 26)
    Layout.SetBounds(self.speakBtn, rx + boxW + visW + 12, curY, speakW, 26)
    Layout.SetBounds(self.stopSpeakBtn, rx + boxW + visW + speakW + 18, curY, stopW, 26)
    curY = curY + 48

    -- Manual 3-Layer UV Inspector
    local comboW = math.floor((rw - 180) / 2)
    comboW = math.max(100, comboW)
    Layout.SetBounds(self.upperBox, rx, curY, comboW, 24)
    Layout.SetBounds(self.mouthBox, rx + comboW + 6, curY, comboW, 24)
    local blinkX = rx + (comboW + 6) * 2
    local remW = math.max(120, rw - (comboW + 6) * 2)
    local halfRem = math.floor((remW - 6) / 2)
    Layout.SetBounds(self.holdBlinkBtn, blinkX, curY, halfRem, 24)
    Layout.SetBounds(self.holdSqueezeBtn, blinkX + halfRem + 6, curY, remW - halfRem - 6, 24)
end

function ISPNCAnimationStudioFacialTab:new(x, y, width, height)
    local o = ISPanel:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    return o
end

PNC.AnimationStudioTabs.Facial = ISPNCAnimationStudioFacialTab
return ISPNCAnimationStudioFacialTab
