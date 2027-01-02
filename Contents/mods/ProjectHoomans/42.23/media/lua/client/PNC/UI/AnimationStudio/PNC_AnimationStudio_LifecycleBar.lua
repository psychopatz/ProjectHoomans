-- Compact zero-cost-when-closed Lifecycle & Posture Preview bar for
-- PNC Animation Studio's PortraitTab. Drives Core ActorDailyLifecycle,
-- unified zombie/idle weapon stances, dynamic prop swapping, and OutQuick.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local DailyLifecycle = require "PsychopatzCore/Actors/PsychopatzActorDailyLifecycle"
local UI = PsychopatzCore and PsychopatzCore.UI or nil
local Layout = UI and UI.Layout or nil

local Bar = {}

local HOURS = { 8.0, 13.0, 18.5, 22.5, 2.0 }
local WEATHERS = { "clear", "rain", "cold" }
local TRAVELS = { "parked", "en_route", "packing_up" }
local ROLES = { "merchant", "guard" }

local PROP_BY_HINT = {
    food = { item = "Base.TinnedBeans", state = "eat_box", facial = "eat" },
    drink = { item = "Base.WaterBottle", state = "drink_bottle", facial = "drink" },
    cigarette = { item = "Base.Cigarettes", state = "smoke", facial = "smoke" },
    book = { item = "Base.Book", state = "read_book", facial = nil },
}

local function setBtnTitle(btn, title)
    if not btn then return end
    if btn.setTitle then btn:setTitle(title) else btn.title = title end
end

local function makeCycleButton(parent, label, onClick)
    return UI.CreateButton(parent, {
        title = label,
        target = parent,
        onclick = UI.ButtonCallback(onClick),
        variant = "quiet",
    })
end

function Bar.Attach(tab)
    if not tab or not UI or not Layout then return nil end
    local state = {
        hourIdx = 1,
        weatherIdx = 1,
        travelIdx = 1,
        roleIdx = 1,
    }
    local controls = {}

    controls.hourBtn = makeCycleButton(tab, "Hr: 08:00", function()
        state.hourIdx = (state.hourIdx % #HOURS) + 1
        setBtnTitle(controls.hourBtn, string.format("Hr: %04.1f", HOURS[state.hourIdx]))
        Bar.Apply(tab, state)
    end)
    controls.weatherBtn = makeCycleButton(tab, "Wx: clear", function()
        state.weatherIdx = (state.weatherIdx % #WEATHERS) + 1
        setBtnTitle(controls.weatherBtn, "Wx: " .. WEATHERS[state.weatherIdx])
        Bar.Apply(tab, state)
    end)
    controls.travelBtn = makeCycleButton(tab, "State: parked", function()
        state.travelIdx = (state.travelIdx % #TRAVELS) + 1
        setBtnTitle(controls.travelBtn, "State: " .. TRAVELS[state.travelIdx])
        Bar.Apply(tab, state)
    end)
    controls.roleBtn = makeCycleButton(tab, "Role: merchant", function()
        state.roleIdx = (state.roleIdx % #ROLES) + 1
        setBtnTitle(controls.roleBtn, "Role: " .. ROLES[state.roleIdx])
        Bar.Apply(tab, state)
    end)
    controls.applyBtn = UI.CreateButton(tab, {
        title = "Apply Lifecycle",
        target = tab,
        onclick = UI.ButtonCallback(function() Bar.Apply(tab, state) end),
        variant = "primary",
    })
    controls.outQuickBtn = makeCycleButton(tab, "OutQuick!", function()
        local p = tab.portrait
        if not p then return end
        if p.clearTemporaryProp then p:clearTemporaryProp() end
        if p.setPostureState then p:setPostureState(nil) end
        p:playAnimation("posture.sit_out_quick", 420)
        tab.lastStatus = "Lifecycle Lab: triggered sit_out_quick threat scramble."
    end)

    tab._lifecycleBar = { state = state, controls = controls }
    return tab._lifecycleBar
end

function Bar.Apply(tab, state)
    local p = tab and tab.portrait or nil
    if not p then return nil end
    local hour = HOURS[state.hourIdx] or 13.0
    local weather = WEATHERS[state.weatherIdx] or "clear"
    local travel = TRAVELS[state.travelIdx] or "parked"
    local role = ROLES[state.roleIdx] or "merchant"
    local snap = DailyLifecycle.Resolve({
        actorID = tostring(p.targetKey or "studio_preview"),
        internalRole = role,
        isLeader = (role == "merchant"),
        quirk = (role == "merchant") and "smoker" or nil,
    }, {
        worldAgeHours = 24 + hour,
        timeOfDay = hour,
        travelState = (travel == "en_route") and "en_route" or "parked",
        departureStage = (travel == "packing_up") and "packing_up" or "settled",
        env = {
            raining = (weather == "rain"),
            cold = (weather == "cold"),
            indoors = false,
        },
    })
    p.portraitAnimationEnabled = true
    if p.clearTemporaryProp then p:clearTemporaryProp() end
    local propSpec = snap.propHint and PROP_BY_HINT[snap.propHint] or nil
    if propSpec and p.setTemporaryProp then
        p:setTemporaryProp(propSpec.item, {
            hand = "secondary",
            stowWeapon = true,
            facialActivity = propSpec.facial,
        })
        if p.setPostureState then p:setPostureState(propSpec.state) end
    elseif snap.activity == "warming_hands" then
        if p.setTemporaryProp then p:setTemporaryProp(nil, { stowWeapon = true }) end
        if p.setPostureState then p:setPostureState("sit_warm_hands") end
    elseif snap.posture == "seated_ground" or snap.posture == "seated_chair" then
        if p.setPostureState then p:setPostureState("sit_ground") end
    else
        if p.setPostureState then p:setPostureState(nil) end
    end
    tab.lastStatus = string.format(
        "Lifecycle: %s | posture=%s | sit=%s | prop=%s",
        tostring(snap.activity),
        tostring(snap.posture),
        tostring(snap.canSit),
        tostring(snap.propHint or "none")
    )
    return snap
end

function Bar.Layout(tab, rx, y, rw)
    local bar = tab and tab._lifecycleBar or nil
    if not bar or not Layout then return end
    local c = bar.controls
    local gap = 4
    local w = math.floor((rw - gap * 5) / 6)
    Layout.SetBounds(c.hourBtn, rx, y, w, 24)
    Layout.SetBounds(c.weatherBtn, rx + (w + gap) * 1, y, w, 24)
    Layout.SetBounds(c.travelBtn, rx + (w + gap) * 2, y, w, 24)
    Layout.SetBounds(c.roleBtn, rx + (w + gap) * 3, y, w, 24)
    Layout.SetBounds(c.applyBtn, rx + (w + gap) * 4, y, w, 24)
    Layout.SetBounds(c.outQuickBtn, rx + (w + gap) * 5, y, rw - (w + gap) * 5, 24)
end

return Bar
