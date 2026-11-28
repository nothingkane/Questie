dofile("setupTests.lua")
dofile("Localization/l10n.lua")

-- Fork feature: docs/fork-adr/0001-polestar-navigation.md
describe("TrackerPolestarNav", function()
    ---@type TrackerPolestarNav
    local TrackerPolestarNav
    local TrackerUtils
    local quest, capabilities, nearest
    local nav, navTarget

    before_each(function()
        Questie.db.profile.trackerPolestarNavigation = true
        Questie.Print = spy.new(function() end)

        quest = {Id = 1}
        capabilities = {canNavigateQuest = true}
        nearest = {spawn = {50, 60}, zone = 12, name = "Wolf"}
        QuestieLoader:ImportModule("TrackerMapEligibility").RefreshAndGetCapabilities = function() return quest, capabilities end
        QuestieLoader:ImportModule("DistanceUtils").GetNearestSpawnForQuest = function()
            return nearest.spawn, nearest.zone, nearest.name
        end
        QuestieLoader:ImportModule("ZoneDB").GetUiMapIdByAreaId = function(_, zone) return 1400 + zone end

        TrackerUtils = QuestieLoader:ImportModule("TrackerUtils")
        TrackerUtils.IsTomTomAvailable = function() return false end
        TrackerUtils.SetTomTomTarget = spy.new(function() end)

        navTarget = nil
        nav = {
            SetTarget = spy.new(function(map, x, y, label)
                navTarget = {map = map, x = x, y = y, label = label}
                return navTarget
            end),
            GetTarget = function() return navTarget end,
            ClearTarget = spy.new(function() navTarget = nil end),
            ReleaseTarget = spy.new(function() navTarget = nil end),
        }
        _G.Polestar = {Nav = nav, Hidden = function() return false end}

        dofile("Modules/Tracker/TrackerPolestarNav.lua")
        TrackerPolestarNav = QuestieLoader:ImportModule("TrackerPolestarNav")
        TrackerPolestarNav.Reset()
    end)

    after_each(function()
        _G.Polestar = nil
    end)

    describe("NavigateQuest", function()
        it("points Polestar's arrow at the quest's nearest spawn, on the spawn zone's map", function()
            assert.is_true(TrackerPolestarNav.NavigateQuest(1))

            assert.spy(nav.SetTarget).was.called_with(1412, 50, 60, "Wolf")
            assert.are.same({map = 1412, x = 50, y = 60, label = "Wolf"}, navTarget)
        end)

        it("leaves Polestar alone while the setting is off", function()
            Questie.db.profile.trackerPolestarNavigation = false

            assert.is_false(TrackerPolestarNav.NavigateQuest(1))

            assert.spy(nav.SetTarget).was.not_called()
        end)

        -- Polestar plans the whole route again on every SetTarget, so the same place must not be sent twice.
        it("does not set the same place again while it is still Polestar's target", function()
            TrackerPolestarNav.NavigateQuest(1)
            TrackerPolestarNav.NavigateQuest(1)

            assert.spy(nav.SetTarget).was.called(1)
        end)

        it("sets the place again once something else replaced Questie's target", function()
            TrackerPolestarNav.NavigateQuest(1)
            navTarget = {map = 1, x = 1, y = 1}

            TrackerPolestarNav.NavigateQuest(1)

            assert.spy(nav.SetTarget).was.called(2)
        end)

        it("drops its target when the quest can no longer be navigated", function()
            TrackerPolestarNav.NavigateQuest(1)
            capabilities = {canNavigateQuest = false}

            assert.is_false(TrackerPolestarNav.NavigateQuest(1))

            assert.spy(nav.ClearTarget).was.called(1)
            assert.is_nil(TrackerPolestarNav.GetCurrent())
        end)

        -- The arrow pressing "nothing happened" was the morning's bug: a missing Polestar must say so.
        it("says once that Polestar is missing, and does not fail", function()
            _G.Polestar = nil

            assert.is_false(TrackerPolestarNav.NavigateQuest(1))
            assert.is_false(TrackerPolestarNav.NavigateQuest(1))

            assert.spy(Questie.Print).was.called(1)
        end)

        it("falls back to TomTom when Polestar is missing and TomTom is there", function()
            _G.Polestar = nil
            TrackerUtils.IsTomTomAvailable = function() return true end

            TrackerPolestarNav.NavigateQuest(1)

            assert.spy(TrackerUtils.SetTomTomTarget).was.called_with(TrackerUtils, "Wolf", 12, 50, 60)
        end)

        -- Polestar.Nav is not Polestar's public API: a renamed or changed call must not break Questie.
        it("survives an error from Polestar and says so once", function()
            nav.SetTarget = function() error("changed signature") end

            assert.is_false(TrackerPolestarNav.NavigateQuest(1))
            assert.is_false(TrackerPolestarNav.NavigateQuest(1))

            assert.spy(Questie.Print).was.called(1)
            assert.is_nil(TrackerPolestarNav.GetCurrent())
        end)

        it("warns once that the route is hidden while Polestar is hidden", function()
            _G.Polestar.Hidden = function() return true end

            assert.is_true(TrackerPolestarNav.NavigateQuest(1))
            TrackerPolestarNav.Clear()
            assert.is_true(TrackerPolestarNav.NavigateQuest(1))

            assert.spy(Questie.Print).was.called(1)
        end)
    end)

    describe("OnQuestUpdated", function()
        it("moves the arrow to the next nearest spawn of the navigated quest", function()
            TrackerPolestarNav.NavigateQuest(1)
            nearest = {spawn = {20, 30}, zone = 12, name = "Wolf Den"}

            TrackerPolestarNav.OnQuestUpdated(1)

            assert.spy(nav.SetTarget).was.called(2)
            assert.are.same({map = 1412, x = 20, y = 30, label = "Wolf Den"}, navTarget)
        end)

        it("ignores updates of other quests", function()
            TrackerPolestarNav.NavigateQuest(1)
            nearest = {spawn = {20, 30}, zone = 12, name = "Wolf Den"}

            TrackerPolestarNav.OnQuestUpdated(2)

            assert.spy(nav.SetTarget).was.called(1)
        end)

        it("does nothing while no quest is navigated", function()
            TrackerPolestarNav.OnQuestUpdated(1)

            assert.spy(nav.SetTarget).was.not_called()
        end)
    end)

    describe("Clear", function()
        it("clears the target Questie set", function()
            TrackerPolestarNav.NavigateQuest(1)

            TrackerPolestarNav.Clear()

            assert.spy(nav.ClearTarget).was.called(1)
            assert.is_nil(navTarget)
        end)

        -- Unfocusing must end the arrow (fork ADR D13): a Polestar guide left open in the background must not take it
        -- over, which is what ReleaseTarget would do.
        it("does not hand the arrow back to a Polestar guide", function()
            TrackerPolestarNav.NavigateQuest(1)

            TrackerPolestarNav.Clear()

            assert.spy(nav.ReleaseTarget).was.not_called()
        end)

        -- The player may have pointed Polestar elsewhere since, or a Polestar guide may have taken over.
        it("keeps a target someone else set since", function()
            TrackerPolestarNav.NavigateQuest(1)
            local theirs = {map = 1, x = 1, y = 1}
            navTarget = theirs

            TrackerPolestarNav.Clear()

            assert.spy(nav.ClearTarget).was.not_called()
            assert.are.equal(theirs, navTarget)
            assert.is_nil(TrackerPolestarNav.GetCurrent())
        end)

        it("uses ReleaseTarget when Polestar has no ClearTarget", function()
            nav.ClearTarget = nil
            TrackerPolestarNav.NavigateQuest(1)

            TrackerPolestarNav.Clear()

            assert.spy(nav.ReleaseTarget).was.called(1)
        end)
    end)
end)
