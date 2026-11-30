-- Dedicated per-colonist looting settings modal launched from the Work window's
-- Scavenge cog button. Every setting is scoped to a single owned colonist (npcId)
-- so configurations never bleed between colonists.
require "PsychopatzCore/UI/PsychopatzUI"

PNC = PNC or {}
PNC.ScavengeSettingsModal = PNC.ScavengeSettingsModal or {}

local Modal = PNC.ScavengeSettingsModal
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Theme = UI.Theme

local function tr(key, fallback)
    local value = getText and PNC.Translation and PNC.Translation.GetKey
        and PNC.Translation.GetKey(key) or nil
    if value and value ~= "" and value ~= key then return value end
    if getText and key then
        local v2 = getText(key)
        if v2 and v2 ~= "" and v2 ~= key then return v2 end
    end
    return fallback
end

local function categoryDefinitions()
    if PNC.WorldItemCategories and type(PNC.WorldItemCategories.List) == "function" then
        return PNC.WorldItemCategories.List()
    end
    return {
        { id = "food", labelKey = "UI_PNC_ScavengeCategory_Food", label = "Food" },
        { id = "water", labelKey = "UI_PNC_ScavengeCategory_Water", label = "Water" },
        { id = "medical", labelKey = "UI_PNC_ScavengeCategory_Medical", label = "Medical" },
        { id = "weapons", labelKey = "UI_PNC_ScavengeCategory_Weapons", label = "Weapons" },
        { id = "ammo", labelKey = "UI_PNC_ScavengeCategory_Ammo", label = "Ammo" },
        { id = "tools", labelKey = "UI_PNC_ScavengeCategory_Tools", label = "Tools" },
        { id = "materials", labelKey = "UI_PNC_ScavengeCategory_Materials", label = "Materials" },
        { id = "clothing", labelKey = "UI_PNC_ScavengeCategory_Clothing", label = "Clothing" },
    }
end

local SOURCE_DEFINITIONS = {
    { id = "containers", labelKey = "UI_PNC_Scavenge_SourceContainers", label = "Containers" },
    { id = "floorItems", labelKey = "UI_PNC_Scavenge_SourceFloor", label = "Floor Items" },
    { id = "corpses", labelKey = "UI_PNC_Scavenge_SourceCorpses", label = "Corpses" },
}

local function personName(person)
    if type(person) ~= "table" then return "" end
    return tostring(person.name or person.displayName or person.fullName or person.id or "")
end

ISPNCScavengeSettingsWindow = PsychopatzWindow:derive("ISPNCScavengeSettingsWindow")

function ISPNCScavengeSettingsWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPNCScavengeSettingsWindow:currentPolicy()
    local client = PNC.Client
    if client and type(client.GetNpcScavengePolicy) == "function" and self.npcId ~= "" then
        return client.GetNpcScavengePolicy(self.npcId)
    end
    return {
        categories = {},
        preferences = {
            containers = true, floorItems = true, corpses = true,
            allowStealing = false, opportunisticScavenge = false,
        },
    }
end

function ISPNCScavengeSettingsWindow:syncFromPolicy()
    local policy = self:currentPolicy()
    local cats = type(policy) == "table" and type(policy.categories) == "table" and policy.categories or {}
    local prefs = type(policy) == "table" and type(policy.preferences) == "table" and policy.preferences or {}
    self._syncing = true
    for catId, cb in pairs(self.categoryCheckboxes or {}) do
        cb:setChecked(cats[catId] == true)
    end
    for srcId, cb in pairs(self.sourceCheckboxes or {}) do
        cb:setChecked(prefs[srcId] ~= false)
    end
    if self.opportunisticCheckbox then
        self.opportunisticCheckbox:setChecked(prefs.opportunisticScavenge == true)
    end
    if self.stealCheckbox then
        self.stealCheckbox:setChecked(prefs.allowStealing == true)
    end
    self._syncing = false
end

function ISPNCScavengeSettingsWindow:setPerson(person)
    if type(person) ~= "table" then return false end
    local id = tostring(person.id or "")
    if id == "" then return false end
    self.person = person
    self.npcId = id
    self.npcName = personName(person)
    if self.setTitle then
        self:setTitle(tr("UI_PNC_Scavenge_ModalTitle", "Looting Settings") .. " — " .. self.npcName)
    end
    self:syncFromPolicy()
    return true
end

function ISPNCScavengeSettingsWindow:onCategoryChanged(catId, enabled)
    if self._syncing or self.npcId == "" then return end
    local client = PNC.Client
    if client and type(client.SetNpcScavengeCategory) == "function" then
        client.SetNpcScavengeCategory(self.npcId, catId, enabled == true)
    end
end

function ISPNCScavengeSettingsWindow:onSelectAllCategories(enabled)
    if self.npcId == "" then return end
    local map = {}
    for _, def in ipairs(categoryDefinitions()) do
        map[def.id] = enabled == true
    end
    local client = PNC.Client
    if client and type(client.SetNpcScavengeCategories) == "function" then
        client.SetNpcScavengeCategories(self.npcId, map)
    end
    self:syncFromPolicy()
end


function ISPNCScavengeSettingsWindow:onApplyToAllColonists()
    if self.npcId == "" then return end
    local ids = {}
    local seen = {}
    local state = PNC.Network and PNC.Network.ClientState or nil
    local mgmt = state and state.colonyManagement or nil
    for _, p in ipairs(mgmt and (mgmt.people or mgmt.colonists) or {}) do
        local id = type(p) == "table" and tostring(p.id or "") or ""
        if id ~= "" and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    if type(state and state.snapshots) == "table" then
        for id, snap in pairs(state.snapshots) do
            if type(snap) == "table" and snap.alive ~= false and snap.recruited == true then
                local sid = tostring(id)
                if sid ~= "" and not seen[sid] then
                    seen[sid] = true
                    ids[#ids + 1] = sid
                end
            end
        end
    end
    local client = PNC.Client
    if client and type(client.ApplyNpcScavengePolicyToAll) == "function" then
        client.ApplyNpcScavengePolicyToAll(self.npcId, ids)
    end
end

function ISPNCScavengeSettingsWindow:onPreferenceChanged(key, enabled)
    if self._syncing or self.npcId == "" then return end
    local policy = self:currentPolicy()
    local prefs = type(policy.preferences) == "table" and policy.preferences or {}
    local nextPrefs = {
        containers = prefs.containers ~= false,
        floorItems = prefs.floorItems ~= false,
        corpses = prefs.corpses ~= false,
        allowStealing = prefs.allowStealing == true,
        opportunisticScavenge = prefs.opportunisticScavenge == true,
    }
    nextPrefs[key] = enabled == true
    local client = PNC.Client
    if client and type(client.SetNpcScavengePreferences) == "function" then
        client.SetNpcScavengePreferences(self.npcId, nextPrefs)
    end
end

function ISPNCScavengeSettingsWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.categoryCheckboxes = {}
    self.sourceCheckboxes = {}
    self.catDefs = categoryDefinitions()

    for _, def in ipairs(self.catDefs) do
        local catId = def.id
        local cb = UI.CreateCheckbox(self, {
            id = "scavenge-cat:" .. catId,
            label = tr(def.labelKey, def.label),
            target = self,
            value = false,
            font = UIFont.Small,
            onChange = function(_, value)
                self:onCategoryChanged(catId, value)
            end,
        })
        self.categoryCheckboxes[catId] = cb
    end

    self.allButton = UI.CreateButton(self, {
        id = "scavenge-all",
        title = tr("UI_PNC_Scavenge_All", "All"),
        target = self,
        onclick = function() self:onSelectAllCategories(true) end,
        variant = "quiet",
    })
    self.noneButton = UI.CreateButton(self, {
        id = "scavenge-none",
        title = tr("UI_PNC_Scavenge_None", "None"),
        target = self,
        onclick = function() self:onSelectAllCategories(false) end,
        variant = "quiet",
    })
    self.applyAllButton = UI.CreateButton(self, {
        id = "scavenge-apply-all",
        title = tr("UI_PNC_Scavenge_ApplyAll", "Apply to All"),
        target = self,
        onclick = function() self:onApplyToAllColonists() end,
        variant = "quiet",
    })

    for _, src in ipairs(SOURCE_DEFINITIONS) do
        local srcId = src.id
        local cb = UI.CreateCheckbox(self, {
            id = "scavenge-src:" .. srcId,
            label = tr(src.labelKey, src.label),
            target = self,
            value = true,
            font = UIFont.Small,
            onChange = function(_, value)
                self:onPreferenceChanged(srcId, value)
            end,
        })
        self.sourceCheckboxes[srcId] = cb
    end

    self.opportunisticCheckbox = UI.CreateCheckbox(self, {
        id = "scavenge-opportunistic",
        label = tr("UI_PNC_Scavenge_OpportunisticLabel", "Opportunistic Scavenging (Auto-Loot Nearby)"),
        target = self,
        value = false,
        font = UIFont.Small,
        onChange = function(_, value)
            self:onPreferenceChanged("opportunisticScavenge", value)
        end,
    })

    self.stealCheckbox = UI.CreateCheckbox(self, {
        id = "scavenge-steal",
        label = tr("UI_PNC_Scavenge_AllowStealingLabel", "Allow Stealing in Rival Settlements"),
        target = self,
        value = false,
        font = UIFont.Small,
        onChange = function(_, value)
            self:onPreferenceChanged("allowStealing", value)
        end,
    })

    self.closeButton = UI.CreateButton(self, {
        id = "scavenge-close",
        title = tr("UI_Close", "CLOSE"),
        target = self,
        onclick = function() self:close() end,
        variant = "quiet",
    })

    self.lastPolicyRev = -1
    self:syncFromPolicy()
    self:requestResponsiveLayout(true)
end

function ISPNCScavengeSettingsWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 30, bottom = 12 })
    local scale = self.uiScale or Layout.Scale()
    local px = function(v) return Layout.Pixels(v, scale) end
    local gap = px(8)
    local rowH = px(26)
    local y = rect.y + px(24)

    self.catHeaderY = rect.y + px(2)
    local btnW = px(52)
    local applyW = px(92)
    Layout.SetBounds(self.noneButton, rect.x + rect.width - btnW, rect.y, btnW, px(22))
    Layout.SetBounds(self.allButton, rect.x + rect.width - btnW * 2 - px(6), rect.y, btnW, px(22))
    if self.applyAllButton then
        Layout.SetBounds(self.applyAllButton, rect.x + rect.width - btnW * 2 - applyW - px(12), rect.y, applyW, px(22))
    end

    local colW = math.floor((rect.width - gap) / 2)
    for i, def in ipairs(self.catDefs) do
        local cb = self.categoryCheckboxes[def.id]
        if cb then
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            Layout.SetBounds(cb, rect.x + col * (colW + gap), y + row * (rowH + px(4)), colW, rowH)
        end
    end

    local catRows = math.ceil(#self.catDefs / 2)
    y = y + catRows * (rowH + px(4)) + px(14)
    self.sourcesHeaderY = y
    y = y + px(22)
    local srcW = math.floor((rect.width - gap * 2) / 3)
    for i, src in ipairs(SOURCE_DEFINITIONS) do
        local cb = self.sourceCheckboxes[src.id]
        if cb then
            Layout.SetBounds(cb, rect.x + (i - 1) * (srcW + gap), y, srcW, rowH)
        end
    end

    y = y + rowH + px(14)
    self.settlementHeaderY = y
    y = y + px(22)
    if self.opportunisticCheckbox then
        Layout.SetBounds(self.opportunisticCheckbox, rect.x, y, rect.width, rowH)
        y = y + rowH + px(4)
    end
    Layout.SetBounds(self.stealCheckbox, rect.x, y, rect.width, rowH)

    local closeW = px(90)
    local closeH = px(26)
    local bottomY = (tonumber(rect.bottom) or (rect.y + rect.height)) - closeH
    Layout.SetBounds(self.closeButton, rect.x + rect.width - closeW, math.max(y + rowH + gap, bottomY), closeW, closeH)
end

function ISPNCScavengeSettingsWindow:prerender()
    PsychopatzWindow.prerender(self)
    local state = PNC.Network and PNC.Network.ClientState or nil
    local rev = tonumber(state and state.scavengePolicyRevision) or 0
    if rev ~= self.lastPolicyRev then
        self.lastPolicyRev = rev
        self:syncFromPolicy()
    end
end

function ISPNCScavengeSettingsWindow:render()
    PsychopatzWindow.render(self)
    local rect = self:getContentRect({ top = 30, bottom = 12 })
    local accent = Theme.colors.accent or Theme.colors.text
    if self.catHeaderY then
        self:drawText(tr("UI_PNC_Scavenge_CategoriesHeader", "LOOT CATEGORIES"),
            rect.x, self.catHeaderY, accent.r, accent.g, accent.b, accent.a, UIFont.Small)
    end
    if self.sourcesHeaderY then
        self:drawText(tr("UI_PNC_Scavenge_SourcesHeader", "LOOT SOURCES"),
            rect.x, self.sourcesHeaderY, accent.r, accent.g, accent.b, accent.a, UIFont.Small)
    end
    if self.settlementHeaderY then
        self:drawText(tr("UI_PNC_Scavenge_SettlementsHeader", "SETTLEMENT RULES"),
            rect.x, self.settlementHeaderY, accent.r, accent.g, accent.b, accent.a, UIFont.Small)
    end
end

function ISPNCScavengeSettingsWindow:close()
    PsychopatzWindow.close(self)
    if Modal.instance == self then Modal.instance = nil end
end

function ISPNCScavengeSettingsWindow:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    object.collapsible = false
    object.pin = true
    local p = type(options) == "table" and options.person or nil
    object.person = p
    object.npcId = type(p) == "table" and tostring(p.id or "") or ""
    object.npcName = personName(p)
    return object
end

function Modal.Open(person)
    if type(person) ~= "table" or tostring(person.id or "") == "" then return nil end
    if Modal.instance and Modal.instance.setPerson then
        Modal.instance:setPerson(person)
        if Modal.instance.setVisible then Modal.instance:setVisible(true) end
        if Modal.instance.bringToTop then Modal.instance:bringToTop() end
        return Modal.instance
    end
    local win = UI.NewWindow(ISPNCScavengeSettingsWindow, {
        title = tr("UI_PNC_Scavenge_ModalTitle", "Looting Settings") .. " — " .. personName(person),
        person = person,
        collapsible = false,
        resizable = false,
        persistGeometry = false,
        responsiveSpec = {
            width = 460,
            height = 476,
            minWidth = 430,
            minHeight = 445,
            maxWidth = 540,
            maxHeight = 560,
            anchor = "center",
        },
    })
    win:initialise()
    win:instantiate()
    win:addToUIManager()
    if win.setVisible then win:setVisible(true) end
    if win.bringToTop then win:bringToTop() end
    Modal.instance = win
    return win
end

function Modal.SyncPerson(person)
    if Modal.instance and Modal.instance.setPerson and type(person) == "table" then
        Modal.instance:setPerson(person)
    end
end

return Modal
