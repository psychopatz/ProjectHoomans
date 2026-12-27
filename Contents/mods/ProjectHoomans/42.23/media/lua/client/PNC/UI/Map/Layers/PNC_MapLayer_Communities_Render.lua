-- Community map rendering and hover presentation provider.

PNC = PNC or {}
PNC.CommunityMapLayer = PNC.CommunityMapLayer or {}
local CommunityLayer = PNC.CommunityMapLayer
local Internal = CommunityLayer.Internal or {}
CommunityLayer.Internal = Internal
local ClientState = PNC.Network.ClientState
local Palette = PNC.NPCTypePalette
local ActorMap = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
local BannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
local text = Internal.Text
local isVisible = Internal.IsVisible
local communitiesBySite = Internal.CommunitiesBySite
local relationFor = Internal.RelationFor
local colorFor = Internal.ColorFor
local darkTextColor = Internal.DarkTextColor
local drawRadius = Internal.DrawRadius
local drawBounds = Internal.DrawBounds
local lineDistance = Internal.LineDistance
local labelFor = Internal.LabelFor
local isKnowledgeBypassed = Internal.IsKnowledgeBypassed
local isSettlementKnown = Internal.IsSettlementKnown

local function statusText(snapshot, site, community)
    local relation = relationFor(snapshot, community)
    if site.status == "vacant" or not community
        or community.status ~= "active"
        or relation and relation.factionStatus
            and relation.factionStatus ~= "active"
    then
        return text(
            "UI_PNC_CommunityMapCollapsed",
            "Collapsed / unoccupied"
        )
    end
    if relation and relation.isPlayerFaction == true then
        return text(
            "UI_PNC_CommunityMapOwnFaction",
            "Your faction"
        )
    end
    if relation and relation.atWar == true then
        return text(
            "UI_PNC_CommunityMapAtWar",
            "At war with your faction"
        )
    end
    if relation and relation.allied == true then
        return text(
            "UI_PNC_CommunityMapAllied",
            "Allied with your faction"
        )
    end
    return text(
        "UI_PNC_CommunityMapRelation",
        "Relation"
    ) .. ": " .. tostring(
        relation and relation.state or "unknown"
    )
end

local function drawHoverCard(
    map,
    snapshot,
    site,
    community,
    mouseX,
    mouseY,
    color
)
    local relation = relationFor(snapshot, community)
    local banner = relation and relation.banner
    local leaderName = relation and relation.leaderName
    local bannerSize = 52
    local bannerPanelWidth = bannerSize + 12
    local cardPadding = 9
    local name = community and community.name
        or text(
            "UI_PNC_CommunityMapUnoccupied",
            "Unoccupied hideout"
        )
    local population = community
        and tostring(community.currentPopulation or 0)
            .. "/" .. tostring(
                community.populationCapacity or 0
            )
        or "0"
    local lines = {
        name,
        text(
            "UI_PNC_CommunityMapLeader",
            "Leader"
        ) .. ": " .. tostring(leaderName or "Unassigned"),
        text(
            "UI_PNC_CommunityMapPopulation",
            "Population"
        ) .. ": " .. population,
        statusText(snapshot, site, community),
    }
    local manager = getTextManager and getTextManager() or nil
    local infoWidth = 130
    local index
    for index = 1, #lines do
        local measured = manager and manager.MeasureStringX
            and manager:MeasureStringX(
                UIFont.Small,
                lines[index]
            ) or #lines[index] * 7
        infoWidth = math.max(infoWidth, measured + cardPadding * 2)
    end
    local lineHeight = manager and manager.getFontHeight
        and manager:getFontHeight(UIFont.Small) or 14
    local height = math.max(
        lineHeight * #lines + 14,
        bannerSize + 12
    )
    local width = bannerPanelWidth + infoWidth
    local x = math.min(
        map.width - width - 5,
        mouseX + 12
    )
    local y = math.min(
        map.height - height - 5,
        mouseY + 12
    )
    if x < 5 then x = 5 end
    if y < 5 then y = 5 end
    map:drawRect(x, y, width, height, 0.94, 0.055, 0.055, 0.055)
    map:drawRectBorder(
        x,
        y,
        width,
        height,
        1,
        color.r,
        color.g,
        color.b
    )
    map:drawRect(
        x + bannerPanelWidth,
        y + 1,
        1,
        height - 2,
        0.72,
        color.r,
        color.g,
        color.b
    )
    if banner and BannerRenderer and BannerRenderer.DrawBanner then
        local bannerW = 36
        local bannerH = 48
        BannerRenderer.DrawBanner(
            map,
            banner,
            x + 6 + math.floor((bannerSize - bannerW) / 2),
            y + math.floor((height - bannerH) / 2),
            bannerW,
            bannerH,
            { useBannerBackground = true }
        )
    end
    for index = 1, #lines do
        local shade = index == 1 and 1 or 0.78
        map:drawText(
            lines[index],
            x + bannerPanelWidth + cardPadding,
            y + 5 + (index - 1) * lineHeight,
            shade,
            shade,
            shade,
            1,
            UIFont.Small
        )
    end
end

function CommunityLayer.Render(map)
    if not isVisible() or not map or not map.mapAPI then
        return
    end
    if PNC.CommunityDebugOverlay
        and PNC.CommunityDebugOverlay.Update
        and isKnowledgeBypassed and isKnowledgeBypassed()
    then
        PNC.CommunityDebugOverlay.Update(false)
    end
    local snapshot = ClientState.communityDebug or {}
    local communityLookup = communitiesBySite(snapshot)
    local mouseX = map:getMouseX()
    local mouseY = map:getMouseY()
    local markerAtMouse = ActorMap
        and ActorMap.FindMarkerAt
        and ActorMap.FindMarkerAt(mouseX, mouseY, 3) or nil
    local hoveredSite
    local hoveredCommunity
    local hoveredColor
    local bestDistance = 7
    local renderedCount = 0
    for _, site in ipairs(snapshot.sites or {}) do
        local home = site.home
        local community = communityLookup[site.id]
        if home and home.x and home.y
            and (not isSettlementKnown or isSettlementKnown(snapshot, site, community))
        then
            renderedCount = renderedCount + 1
            local color = colorFor(
                snapshot,
                site,
                community
            )
            drawRadius(map, home, color)
            if site.kind == "building" then
                drawBounds(map, site.bounds, color)
            end
            local sx = map.mapAPI:worldToUIX(
                home.x,
                home.y
            )
            local sy = map.mapAPI:worldToUIY(
                home.x,
                home.y
            )
            local distance = not markerAtMouse
                and lineDistance(
                    map,
                    site,
                    mouseX,
                    mouseY
                ) or math.huge
            local hovered = distance <= 6
            if hovered and distance < bestDistance then
                hoveredSite = site
                hoveredCommunity = community
                hoveredColor = color
                bestDistance = distance
            end
            local relation = relationFor(snapshot, community)
            local banner = relation and relation.banner
            local isPlayerFac = relation and relation.isPlayerFaction == true
            if BannerRenderer and type(BannerRenderer.DrawMapSettlementMarker) == "function" then
                BannerRenderer.DrawMapSettlementMarker(map, sx, sy, {
                    banner = banner,
                    isPlayer = isPlayerFac,
                    unknown = (banner == nil and community == nil),
                    hovered = hovered,
                    label = labelFor(site, community),
                    subtitle = isPlayerFac and "YOUR SETTLEMENT" or nil,
                    color = color,
                })
            else
                map:drawRect(
                    sx - (hovered and 5 or 3), sy - (hovered and 5 or 3),
                    hovered and 10 or 6, hovered and 10 or 6,
                    1, color.r, color.g, color.b
                )
                local labelColor = darkTextColor(color)
                map:drawTextCentre(
                    labelFor(site, community), sx, sy + 10,
                    labelColor.r, labelColor.g, labelColor.b, 1, UIFont.Small
                )
            end
        end
    end
    if hoveredSite then
        drawHoverCard(
            map,
            snapshot,
            hoveredSite,
            hoveredCommunity,
            mouseX,
            mouseY,
            hoveredColor
        )
    end
    -- Non-debug fallback: render base radius circles & labels for discovered
    -- settlements in ClientState.worldDiscovery even without communityDebug snapshot.
    if renderedCount == 0 and ClientState.worldDiscovery
        and type(ClientState.worldDiscovery.entities) == "table"
    then
        local settlementKind = PNC.WorldDiscoveryTypes and PNC.WorldDiscoveryTypes.KIND_SETTLEMENT or "settlement"
        local minPhase = PNC.WorldDiscoveryTypes and PNC.WorldDiscoveryTypes.PHASE_CONTACTED or 2
        for _, ent in ipairs(ClientState.worldDiscovery.entities) do
            if ent.kind == settlementKind
                and (tonumber(ent.phase) or 0) >= minPhase
                and tonumber(ent.x) and tonumber(ent.y)
            then
                local col = { r = 0.52, g = 0.78, b = 1.00 }
                local sx = map.mapAPI:worldToUIX(ent.x, ent.y)
                local sy = map.mapAPI:worldToUIY(ent.x, ent.y)
                local bannerInfo = BannerRenderer and type(BannerRenderer.ResolveBanner) == "function"
                    and BannerRenderer.ResolveBanner({
                        factionKnown = ent.factionKnown == true,
                        factionName = ent.factionName,
                        factionPresentation = ent.factionPresentation,
                        factionBanner = ent.factionBanner,
                        factionColor = ent.factionColor,
                    }) or nil
                if BannerRenderer and type(BannerRenderer.DrawMapSettlementMarker) == "function" then
                    BannerRenderer.DrawMapSettlementMarker(map, sx, sy, {
                        banner = bannerInfo and bannerInfo.banner or nil,
                        unknown = (ent.factionKnown ~= true) and (bannerInfo == nil),
                        label = tostring(ent.factionName or ent.name or "Unknown settlement"),
                        color = (bannerInfo and bannerInfo.accentColor) or col,
                        territoryRadius = tonumber(ent.radius) or 50,
                        worldX = ent.x,
                        worldY = ent.y,
                    })
                else
                    drawRadius(map, { x = ent.x, y = ent.y, radius = tonumber(ent.radius) or 45 }, col)
                    map:drawRect(sx - 4, sy - 4, 8, 8, 1, col.r, col.g, col.b)
                    map:drawTextCentre(
                        tostring(ent.factionName or ent.name or "Settlement"),
                        sx, sy + 10, 0.95, 0.95, 0.95, 1, UIFont.Small
                    )
                end
            end
        end
    end
end


return CommunityLayer
