---@class TrackerPolestarNav
local TrackerPolestarNav = QuestieLoader:CreateModule("TrackerPolestarNav")

---@type TrackerMapEligibility
local TrackerMapEligibility = QuestieLoader:ImportModule("TrackerMapEligibility")
---@type DistanceUtils
local DistanceUtils = QuestieLoader:ImportModule("DistanceUtils")
---@type ZoneDB
local ZoneDB = QuestieLoader:ImportModule("ZoneDB")
---@type TrackerUtils
local TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
---@type l10n
local l10n = QuestieLoader:ImportModule("l10n")

-- Fork feature (docs/fork-adr/0001-polestar-navigation.md): the focused quest is navigated by Polestar.
-- Questie picks the place, the same nearest objective or finisher as the TomTom shortcut, and hands it
-- to Polestar.Nav.SetTarget, which draws the arrow, plans the route and draws the trail on the maps.
-- Polestar.Nav is not part of Polestar's public API (Polestar.API), so every call is checked and protected.

---@class PolestarNavTarget
---@field questId QuestId
---@field zone AreaId
---@field x number
---@field y number
---@field target table The target table Polestar.Nav.SetTarget returned, to recognise it later

---@type PolestarNavTarget|nil
local current
---@type table<string, boolean> Warnings already printed this session
local warned = {}

---@param reason string
---@param text string
local function _WarnOnce(reason, text)
    if warned[reason] then
        return
    end
    warned[reason] = true
    Questie:Print(text)
end

---@return table|nil nav Polestar's Nav table when it can set targets
local function _GetNav()
    local polestar = _G.Polestar
    local nav = type(polestar) == "table" and polestar.Nav
    -- Only presence is checked: a call that fails is caught by pcall where it is made.
    if type(nav) == "table" and nav.SetTarget then
        return nav
    end
    return nil
end

---@return boolean
local function _IsPolestarHidden()
    local polestar = _G.Polestar
    if type(polestar) ~= "table" or type(polestar.Hidden) ~= "function" then
        return false
    end
    local ok, hidden = pcall(polestar.Hidden)
    return ok and hidden == true
end

---@param nav table
---@return boolean
local function _IsStillOurs(nav)
    if (not current) or (not nav.GetTarget) then
        return false
    end
    local ok, target = pcall(nav.GetTarget)
    return ok and target == current.target
end

---@return boolean
function TrackerPolestarNav.IsEnabled()
    return Questie.db.profile.trackerPolestarNavigation == true
end

---Drops the target Questie set. A target another addon or the player set since then is left alone.
function TrackerPolestarNav.Clear()
    if not current then
        return
    end
    local nav = _GetNav()
    if nav and _IsStillOurs(nav) then
        -- ClearTarget, so unfocusing ends the arrow: it also dismisses a Polestar guide's waypoint until the guide
        -- moves on (fork ADR D13). ReleaseTarget would hand the arrow back to that guide, and is only the fallback.
        local release = nav.ClearTarget or nav.ReleaseTarget
        if release then
            pcall(release)
        end
    end
    current = nil
end

---Points Polestar's arrow at the quest's nearest open objective, or at its finisher once it is complete.
---@param questId QuestId
---@param expectedQuest Quest? Original quest captured by the initiating row or menu.
---@return boolean navigating
function TrackerPolestarNav.NavigateQuest(questId, expectedQuest)
    if not TrackerPolestarNav.IsEnabled() then
        return false
    end

    local quest, capabilities = TrackerMapEligibility.RefreshAndGetCapabilities(questId, expectedQuest)
    if not (capabilities and capabilities.canNavigateQuest) then
        TrackerPolestarNav.Clear()
        return false
    end
    local spawn, zone, name = DistanceUtils.GetNearestSpawnForQuest(quest)
    if not spawn then
        TrackerPolestarNav.Clear()
        return false
    end
    local x, y = spawn[1], spawn[2]

    local nav = _GetNav()
    if not nav then
        current = nil
        _WarnOnce("missing", l10n("Polestar is not loaded, so Questie can't navigate the focused quest with it."))
        if TrackerUtils.IsTomTomAvailable() then
            TrackerUtils:SetTomTomTarget(name, zone, x, y)
        end
        return false
    end

    -- The same place again: SetTarget would plan the whole route again for nothing.
    if current and current.questId == questId and current.zone == zone and current.x == x and current.y == y and _IsStillOurs(nav) then
        return true
    end

    local uiMapId = ZoneDB:GetUiMapIdByAreaId(zone)
    if not uiMapId then
        TrackerPolestarNav.Clear()
        return false
    end

    -- No map frame: Questie's spawns are drawn on the live map, which is what Polestar takes them as.
    local ok, target = pcall(nav.SetTarget, uiMapId, x, y, name)
    if not (ok and target) then
        current = nil
        _WarnOnce("error", l10n("Polestar could not set its arrow: %s", tostring(target)))
        return false
    end
    current = {questId = questId, zone = zone, x = x, y = y, target = target}

    if _IsPolestarHidden() then
        _WarnOnce("hidden", l10n("Polestar is hidden, so its route on the maps is hidden too. Show Polestar and close only its guide window to keep the arrow and the route."))
    end
    return true
end

---Follows the focused quest's progress: the next nearest objective, or the finisher once it is complete.
---@param questId QuestId
function TrackerPolestarNav.OnQuestUpdated(questId)
    if current and current.questId == questId then
        TrackerPolestarNav.NavigateQuest(questId)
    end
end

---@return PolestarNavTarget|nil
function TrackerPolestarNav.GetCurrent()
    return current
end

---Forgets the target and the printed warnings. For tests.
function TrackerPolestarNav.Reset()
    current = nil
    warned = {}
end
