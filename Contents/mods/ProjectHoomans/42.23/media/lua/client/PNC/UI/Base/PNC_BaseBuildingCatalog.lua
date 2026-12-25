-- Stable base-building catalog entry point.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.BaseBuildingCatalog = PNC.BaseBuildingCatalog or {}

-- The providers retain FilterFacilityRecipes, SetRowsStable, and the
-- buildRecipePreview surface used by the base UI contract.
-- The debug material action remains `building_debug_get_items` behind the
-- `CanUseDebug` availability gate.

require "PNC/UI/Base/PNC_BaseBuildingCatalog_Core"
do -- [folded from PNC_BaseBuildingCatalog_Catalog]
-- Building recipe, category, and queue projections.
local Building = PNC.BaseBuildingCatalog
local Internal = Building.Internal
local listState = Internal.listState
local restoreListState = Internal.restoreListState
local activeRecipe = Internal.activeRecipe
local isFavorite = Internal.isFavorite
local setCatalogRows = Internal.setCatalogRows
local updateFavoriteControls = Internal.updateFavoriteControls
local RecipeState = Internal.RecipeState
local QueueActions = Internal.QueueActions
local SearchIndex = require "PsychopatzCore/UI/PsychopatzSearchIndex"

local function _compareSort1(left, right)
    if left == right then return false end
    if left == "ALL" then return true end
    if right == "ALL" then return false end
    return left < right
end

local function categories(recipes)
    local output, seen = { "ALL" }, { ALL = true }
    for _, recipe in ipairs(recipes or {}) do
        local category = tostring(recipe.category or "Miscellaneous")
        if not seen[category] then
            seen[category] = true
            output[#output + 1] = category
        end
    end
    PC_Util.sort(output, _compareSort1)
    return output
end

local function rebuildCategories(window, recipes)
    local list = window.buildCategoryList
    local state = listState(list, function(row)
        return row and row.category
    end)
    state.key = state.key or window.buildCategory or "ALL"
    local rows = {}
    for _, category in ipairs(categories(recipes)) do
        rows[#rows + 1] = { kind = "category", key = tostring(category),
            name = category, category = category,
            restricted = category ~= "ALL" and category
                ~= window.buildCategory }
    end
    setCatalogRows(list, rows)
    restoreListState(list, state, function(row)
        return row and row.category
    end)
end

local function rebuildRecipes(window, recipes)
    local list = window.buildRecipeList
    local state = listState(list, function(row)
        local recipe = row and row.recipe
        return recipe and (recipe.objectInfoName or recipe.recipeKey)
    end)
    local search = window.buildSearch and window.buildSearch:getText() or ""
    window.buildRecipeSearchIndex = window.buildRecipeSearchIndex
        or SearchIndex.New({
            key = function(recipe)
                return recipe and (recipe.objectInfoName
                    or recipe.recipeKey or recipe.id)
            end,
            fields = function(recipe)
                return { recipe and recipe.displayName,
                    recipe and recipe.category, recipe and recipe.recipeName,
                    recipe and recipe.objectInfoName,
                    recipe and recipe.recipeKey, recipe and recipe.id }
            end,
        })
    window.buildRecipeSearchIndex:SetSource(recipes or {},
        window.lastReceiveRevision)
    local chosen = activeRecipe(window)
    state.key = state.key or chosen
        and (chosen.objectInfoName or chosen.recipeKey) or nil
    local found = false
    local matchingRecipes = window.buildRecipeSearchIndex:Query(search,
        function(recipe)
            return window.buildCategory == "ALL"
                or tostring(recipe.category) == tostring(window.buildCategory)
        end)
    local rows = {}
    for _, recipe in ipairs(matchingRecipes) do
            local favorite = isFavorite(recipe)
            if window.buildFavoritesOnly ~= true or favorite then
                local ready = true
                for _, material in ipairs(recipe.materials or {}) do
                    if material.ready ~= true then ready = false; break end
                end
                local metadata = {
                    texture = recipe.iconName and getTexture
                        and getTexture(recipe.iconName) or nil,
                }
                local debugGrantEnabled = window.buildDebugAvailable == true
                local row = {
                    kind = "recipe",
                    key = tostring(recipe.objectInfoName
                        or recipe.recipeKey or recipe.id or recipe.displayName),
                    rowKind = "recipe", recipe = recipe, enabled = ready,
                    debugGrantEnabled = debugGrantEnabled,
                    restricted = not ready,
                    name = tostring(recipe.displayName), favorite = favorite,
                    texture = metadata.texture, catalogCells = {
                        category = tostring(recipe.category or "Miscellaneous"),
                        stock = ready and "AVAILABLE" or "MISSING",
                        action = ready and "PLACE"
                            or debugGrantEnabled and "GIVE" or "NO STOCK",
                    },
                    catalogControls = {
                        action = {{ id = "building_recipe_action",
                            title = ready and "PLACE"
                                or debugGrantEnabled and "GIVE" or "NO STOCK",
                            command = "activate",
                            enabled = ready or debugGrantEnabled,
                            variant = ready and "primary"
                                or debugGrantEnabled and "warning" or "quiet" }},
                    },
                    catalogColors = {
                        stock = ready and "success" or "warning",
                        action = ready and "accent" or "warning",
                    },
                }
                rows[#rows + 1] = row
                if chosen and chosen.objectInfoName
                    == recipe.objectInfoName
                then
                    window.buildSelectedRecipe, found = recipe, true
                end
            end
    end
    if #rows == 0 then
        local message = window.buildFavoritesOnly == true
            and "NO FAVORITED RECIPES" or "NO MATCHING RECIPES"
        rows[#rows + 1] = {
            kind = "empty", key = "recipes", name = message,
            restricted = true, catalogCells = {},
        }
    end
    setCatalogRows(list, rows)
    if not found then
        window.buildSelectedRecipe = rows[1] and rows[1].recipe or nil
        local fallback = window.buildSelectedRecipe
        state.key = fallback and (fallback.objectInfoName
            or fallback.recipeKey) or nil
    end
    restoreListState(list, state, function(row)
        local recipe = row and row.recipe
        return recipe and (recipe.objectInfoName or recipe.recipeKey)
    end)
    updateFavoriteControls(window)
end

local function rebuildQueue(window, queue)
    local list = window.buildQueueList
    local state = listState(list, function(row)
        return row and row.order and row.order.id
    end)
    local rows = {}
    for _, order in ipairs(queue or {}) do
        local worker = order.workerName or "UNASSIGNED"
        local blocked = order.blockedReason
        local action = QueueActions.ActionLabel(window, order)
        rows[#rows + 1] = {
            kind = "queue", key = tostring(order.id or "unknown"),
            name = tostring(order.displayName or order.objectInfoName
                or "BUILD"), order = order, restricted = false,
            catalogCells = {
                worker = worker,
                progress = tostring(order.percent or 0) .. "% "
                    .. tostring(order.status or "QUEUED"),
                action = action,
            },
            catalogControls = { action = {{ id = "building_queue_action",
                title = action, command = "activate",
                enabled = QueueActions.CanCancel(window, order),
                variant = "warning" }} },
            catalogColors = {
                progress = blocked and "warning" or "accent",
                action = "warning",
            },
        }
    end
    setCatalogRows(list, rows)
    restoreListState(list, state, function(row)
        return row and row.order and row.order.id
    end)
end


Internal.categories = categories
Internal.rebuildCategories = rebuildCategories
Internal.rebuildRecipes = rebuildRecipes
Internal.rebuildQueue = rebuildQueue
end
do -- [folded from PNC_BaseBuildingCatalog_Api]
-- Public catalog queries, rebuilding, favorites, and controls.
local Building = PNC.BaseBuildingCatalog
local Internal = Building.Internal
local activeRecipe = Internal.activeRecipe
local giveRecipeMaterials = Internal.giveRecipeMaterials
local updateFavoriteControls = Internal.updateFavoriteControls
local isFavorite = Internal.isFavorite
local setFavorite = Internal.setFavorite
local selectedQueue = Internal.selectedQueue
local Placement = Internal.Placement
local QueueOverlay = Internal.QueueOverlay
local QueueActions = Internal.QueueActions
local RecipeState = Internal.RecipeState
local BuildAudit = Internal.BuildAudit
local rebuildCategories = Internal.rebuildCategories
local rebuildRecipes = Internal.rebuildRecipes
local rebuildQueue = Internal.rebuildQueue
local rebuildMaterials = Internal.rebuildMaterials

function Building.CatalogRecipes(window, building)
    return RecipeState.Catalog(window, building)
end

function Building.Rebuild(window, snapshot)
    snapshot = snapshot or window.snapshot or {}
    window.snapshot = snapshot
    local integrated = window.baseIntegrated == true
        and window.tab == "buildings"
    if window.tab and window.tab ~= "building" and not integrated
        and window.buildingActive ~= true
    then
        return false
    end
    local building = snapshot.building or {}
    QueueActions.Reconcile(window, snapshot, building.queue or {})
    local recipes = Building.CatalogRecipes(window, building)
    QueueOverlay.SetQueue(building.queue or {})
    rebuildCategories(window, recipes)
    rebuildRecipes(window, recipes)
    rebuildQueue(window, building.queue or {})
    rebuildMaterials(window)
    updateFavoriteControls(window)
    return true
end

function Building.IsRecipeFavorite(recipe)
    return isFavorite(recipe)
end

function Building.ToggleRecipeFavorite(window)
    local recipe = activeRecipe(window)
    if not recipe then return false, "RECIPE_REQUIRED" end
    local updated = not isFavorite(recipe)
    if not setFavorite(recipe, updated) then
        return false, "FAVORITE_API_UNAVAILABLE"
    end
    Building.Rebuild(window, window.snapshot or {})
    updateFavoriteControls(window)
    return true, updated
end

function Building.OnControl(window, buttonValue)
    local action = tostring(buttonValue and buttonValue.internal or "")
    if action == "place" then
        local recipe = activeRecipe(window)
        if not recipe then return false end
        if BuildAudit.Enabled() then
            BuildAudit.Log("click", {
                "button=place_blueprint",
                "object=" .. tostring(recipe.objectInfoName or recipe.recipeKey),
            })
        end
        local started, reason = Placement.Begin(window, recipe)
        if started == false then
            -- The placement cursor never appeared, so this click did nothing.
            -- Report it instead of returning success.
            local Shared = require "PNC/UI/Shared/PNC_ColonyUIShared"
            Shared.NotifyBuildFailure(reason)
            return false
        end
        return true
    elseif action == "cancel_placement" then
        if BuildAudit.Enabled() then
            BuildAudit.Log("cancel_clicked", {
                "button=cancel_placement",
                "placement=" .. tostring(window.buildPlacement ~= nil),
            })
        end
        Placement.Cancel(window, "user_cancel")
        return true
    elseif action == "toggle_queue_overlay" then
        local building = window.snapshot and window.snapshot.building or {}
        local enabled = QueueOverlay.Toggle(building.queue or {})
        window.buildQueueOverlay:setTitle(enabled
            and "HIDE QUEUE OVERLAY" or "SHOW QUEUE OVERLAY")
        return true
    elseif action == "toggle_favorite" then
        local ok = Building.ToggleRecipeFavorite(window)
        if not ok and PNC.Core and PNC.Core.Warn then
            PNC.Core.Warn("building favorite unavailable")
        end
        return true
    elseif action == "toggle_favorites" then
        window.buildFavoritesOnly = not (window.buildFavoritesOnly == true)
        Building.Rebuild(window, window.snapshot or {})
        updateFavoriteControls(window)
        return true
    elseif action == "get_items" then
        local recipe = activeRecipe(window)
        giveRecipeMaterials(window, recipe)
        return true
    elseif action == "cancel_order" then
        local order = selectedQueue(window)
        if order then
            QueueActions.RequestCancel(window, order)
        end
        return true
    end
    return false
end
end
return PNC.BaseBuildingCatalog
