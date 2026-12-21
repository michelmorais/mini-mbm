--[[
-------------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation        |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|
]]--

local M = {}

local function timelineOf(event)
    return type(event) == 'table' and event.timeline or 'main'
end

local function eventStartTime(event)
    if type(event) == 'table' and event.action == 'transform' and
        (event.transition == 'smooth' or event.transition == 'bezier') then
        return tonumber(event.transitionStart) or tonumber(event.time) or 0
    end
    if type(event) == 'table' and event.action == 'camera' and
        (event.operation == 'transform' or event.operation == 'restore') and
        event.transition == 'smooth' then
        return tonumber(event.transitionStart) or tonumber(event.time) or 0
    end
    return tonumber(event and event.time) or 0
end

local function eventEndTime(event)
    if type(event) ~= 'table' then return 0 end
    if event.action == 'transform' and
        (event.transition == 'smooth' or event.transition == 'bezier') then
        return tonumber(event.transitionEnd) or tonumber(event.time) or 0
    end
    if event.action == 'camera' then
        if (event.operation == 'transform' or event.operation == 'restore') and
            event.transition == 'smooth' then
            return tonumber(event.transitionEnd) or tonumber(event.time) or 0
        end
        if event.operation == 'effect' then
            return (tonumber(event.time) or 0) + (tonumber(event.duration) or 0)
        end
    end
    return tonumber(event.time) or 0
end

local function eventPriority(event)
    if event and event.action == 'initial_distance' then return 0 end
    if event and event.action == 'conditional' then return 1 end
    return 2
end

local function eventLess(left, right)
    local leftTime = tonumber(left.event.time) or 0
    local rightTime = tonumber(right.event.time) or 0
    if leftTime ~= rightTime then return leftTime < rightTime end
    local leftPriority = eventPriority(left.event)
    local rightPriority = eventPriority(right.event)
    if leftPriority ~= rightPriority then return leftPriority < rightPriority end
    return left.index < right.index
end

function M.sortEvents(events)
    local indexed = {}
    for index, event in ipairs(events) do
        indexed[index] = {event = event, index = index}
    end
    table.sort(indexed, eventLess)
    for index, item in ipairs(indexed) do events[index] = item.event end
end

function M.timelineNames(events)
    local names = {main = true}
    for _, event in ipairs(events) do
        names[timelineOf(event)] = true
        if event.action == 'conditional' then
            if event.onTrue and event.onTrue ~= '' then names[event.onTrue] = true end
            if event.onFalse and event.onFalse ~= '' then names[event.onFalse] = true end
        end
    end
    local result = {}
    for name in pairs(names) do table.insert(result, name) end
    table.sort(result, function(left, right)
        if left == right then return false end
        if left == 'main' then return true end
        if right == 'main' then return false end
        return left < right
    end)
    return result
end

function M.isActive(event, pathSet)
    return pathSet[timelineOf(event)] == true
end

function M.pathTo(events, target)
    if target == 'main' then return {'main'}, {main = true} end
    if type(target) ~= 'string' or target == '' then return nil end

    local parent = {}
    for _, event in ipairs(events) do
        if event.action == 'conditional' then
            if event.onTrue and event.onTrue ~= '' then parent[event.onTrue] = timelineOf(event) end
            if event.onFalse and event.onFalse ~= '' then parent[event.onFalse] = timelineOf(event) end
        end
    end

    local reversePath = {target}
    local visited = {[target] = true}
    local current = target
    while current ~= 'main' do
        current = parent[current]
        if not current or visited[current] then return nil end
        visited[current] = true
        table.insert(reversePath, current)
    end

    local path = {}
    local pathSet = {}
    for index = #reversePath, 1, -1 do
        local timeline = reversePath[index]
        table.insert(path, timeline)
        pathSet[timeline] = true
    end
    return path, pathSet
end

function M.selectionForTimeline(events, target)
    local path, pathSet = M.pathTo(events, target)
    if not path then return nil end
    local conditionalByTimeline = {}
    for _, event in ipairs(events) do
        if event.action == 'conditional' then
            conditionalByTimeline[timelineOf(event)] = event
        end
    end
    local conditions = {}
    for index = 2, #path do
        local parent = path[index - 1]
        local destination = path[index]
        local event = conditionalByTimeline[parent]
        if not event then return nil end
        local value
        if event.onTrue == destination then
            value = true
        elseif event.onFalse == destination then
            value = false
        else
            return nil
        end
        if conditions[event.condition] ~= nil and conditions[event.condition] ~= value then
            return nil
        end
        conditions[event.condition] = value
    end
    return {path = path, pathSet = pathSet, conditions = conditions}
end

function M.pathAt(events, time, conditions)
    local path = {'main'}
    local pathSet = {main = true}
    local current = 'main'
    local visited = {main = true}
    local decisions = {}
    local safeTime = tonumber(time) or 0
    while true do
        local selected
        for index, event in ipairs(events) do
            if timelineOf(event) == current and event.action == 'conditional' and
                (tonumber(event.time) or 0) <= safeTime then
                if not selected or (tonumber(event.time) or 0) < (tonumber(selected.event.time) or 0) or
                    ((tonumber(event.time) or 0) == (tonumber(selected.event.time) or 0) and
                        conditionalPriority(event) < conditionalPriority(selected.event)) then
                    selected = {event = event, index = index}
                end
            end
        end
        if not selected then break end
        local event = selected.event
        local value = conditions and conditions[event.condition] == true or false
        local destination = value and event.onTrue or event.onFalse
        decisions[selected.index] = {value = value, timeline = destination}
        if visited[destination] then break end
        visited[destination] = true
        pathSet[destination] = true
        table.insert(path, destination)
        current = destination
    end
    return path, pathSet, decisions
end

function M.validateFinishEvents(events)
    local finishByTimeline = {}
    local conditionalByTimeline = {}
    for index, event in ipairs(events) do
        local timeline = timelineOf(event)
        if event.action == 'conditional' then
            conditionalByTimeline[timeline] = event
        elseif event.action == 'finish' then
            local previous = finishByTimeline[timeline]
            if previous then
                return false, 'validation_multiple_finish_events', {
                    eventIndex = index,
                    relatedEventIndex = previous.index,
                    event = event,
                    relatedEvent = previous.event,
                }
            end
            finishByTimeline[timeline] = {event = event, index = index}
        end
    end

    for timeline, finish in pairs(finishByTimeline) do
        local conditional = conditionalByTimeline[timeline]
        if conditional then
            return false, 'validation_finish_on_conditional_timeline', {
                eventIndex = finish.index,
                event = finish.event,
                relatedEvent = conditional,
            }
        end
        local finishTime = tonumber(finish.event.time) or 0
        for index, event in ipairs(events) do
            if event ~= finish.event and timelineOf(event) == timeline then
                local startTime = eventStartTime(event)
                local endTime = eventEndTime(event)
                if startTime > finishTime + 1e-6 or endTime > finishTime + 1e-6 or
                    (math.abs(startTime - finishTime) <= 1e-6 and index > finish.index) then
                    return false, 'validation_event_after_finish', {
                        eventIndex = index,
                        finishEventIndex = finish.index,
                        event = event,
                        finishEvent = finish.event,
                    }
                end
            end
        end
    end
    return true
end

function M.validate(events, duration)
    local function failure(key, index, extra)
        local detail = extra or {}
        detail.key = key
        detail.eventIndex = index
        detail.event = index and events[index] or detail.event
        return false, key, detail
    end

    local numericDuration = tonumber(duration)
    if not numericDuration or numericDuration <= 0 then
        return failure('validation_duration')
    end

    local finishValid, finishError, finishDetail = M.validateFinishEvents(events)
    if not finishValid then return false, finishError, finishDetail end

    local names = M.timelineNames(events)
    local known = {}
    for _, name in ipairs(names) do known[name] = true end
    local incoming = {}
    local parentTime = {}
    local parentTimeline = {}
    local conditionalByTimeline = {}
    local ids = {}
    local eventByTimeline = {}
    for index, event in ipairs(events) do
        if event.id and event.id ~= '' then
            if ids[event.id] then
                return failure('validation_event_id', index, {relatedEventIndex = ids[event.id]})
            end
            ids[event.id] = index
        end
        local timeline = timelineOf(event)
        eventByTimeline[timeline] = eventByTimeline[timeline] or index
        if not known[timeline] then return failure('validation_timeline', index) end
        local eventTime = tonumber(event.time)
        if not eventTime or eventTime < 0 or eventTime > numericDuration then
            return failure('validation_event_time', index)
        end
        if event.action == 'conditional' then
            if type(event.condition) ~= 'string' or event.condition == '' or
                type(event.onTrue) ~= 'string' or event.onTrue == '' or
                type(event.onFalse) ~= 'string' or event.onFalse == '' then
                return failure('validation_conditional', index)
            end
            if conditionalByTimeline[timeline] then
                return failure('validation_multiple_conditionals', index, {
                    relatedEvent = conditionalByTimeline[timeline],
                })
            end
            conditionalByTimeline[timeline] = event
            for _, destination in ipairs({event.onTrue, event.onFalse}) do
                if destination == timeline or destination == 'main' or incoming[destination] then
                    return failure('validation_branch_graph', index)
                end
                incoming[destination] = timeline
                parentTime[destination] = eventTime
                parentTimeline[destination] = timeline
            end
        end
    end

    local visited = {main = true}
    local pending = {'main'}
    while #pending > 0 do
        local timeline = table.remove(pending)
        local conditional = conditionalByTimeline[timeline]
        if conditional then
            for _, destination in ipairs({conditional.onTrue, conditional.onFalse}) do
                if visited[destination] then
                    return failure('validation_branch_graph', eventByTimeline[timeline])
                end
                visited[destination] = true
                table.insert(pending, destination)
            end
            for _, event in ipairs(events) do
                if timelineOf(event) == timeline and event ~= conditional and
                    (tonumber(event.time) or 0) >= (tonumber(conditional.time) or 0) then
                    local index
                    for candidateIndex, candidate in ipairs(events) do
                        if candidate == event then index = candidateIndex; break end
                    end
                    return failure('validation_parent_after_branch', index,
                        {parentEvent = conditional, parentTimeline = timeline})
                end
            end
        end
    end
    for _, timeline in ipairs(names) do
        if not visited[timeline] then
            return failure('validation_unreachable_timeline', eventByTimeline[timeline],
                {timeline = timeline})
        end
    end
    for index, event in ipairs(events) do
        local timeline = timelineOf(event)
        if timeline ~= 'main' then
            local startTime = eventStartTime(event)
            if not parentTime[timeline] or startTime < parentTime[timeline] then
                local parent = parentTimeline[timeline]
                return failure('validation_child_time', index, {
                    timeline = timeline,
                    parentTimeline = parent,
                    parentTime = parentTime[timeline],
                    eventStartTime = startTime,
                    parentEvent = parent and conditionalByTimeline[parent] or nil,
                })
            end
            if not parentTimeline[timeline] then
                return failure('validation_branch_graph', index)
            end
        end
    end
    return true
end

function M.repairBranchTimes(events, duration)
    local detail = M.diagnose(events, duration)
    if not detail or (detail.key ~= 'validation_parent_after_branch' and
        detail.key ~= 'validation_child_time') then
        return false, 0, duration
    end

    local conditionalByTimeline = {}
    local eventsByTimeline = {}
    for _, event in ipairs(events) do
        local timeline = timelineOf(event)
        local timelineEvents = eventsByTimeline[timeline]
        if not timelineEvents then
            timelineEvents = {}
            eventsByTimeline[timeline] = timelineEvents
        end
        timelineEvents[#timelineEvents + 1] = event
        if event.action == 'conditional' then
            if conditionalByTimeline[timeline] then return false, 0, duration end
            conditionalByTimeline[timeline] = event
        end
    end

    local changedEvents = {}
    local visited = {}
    local visiting = {}
    local function shiftTimeline(timelineEvents, amount)
        for _, event in ipairs(timelineEvents) do
            local previousTime = tonumber(event.time) or 0
            event.time = previousTime + amount
            if event.action == 'transform' and
                (event.transition == 'smooth' or event.transition == 'bezier') then
                if event.transitionStart ~= nil then
                    event.transitionStart = (tonumber(event.transitionStart) or 0) + amount
                end
                if event.transitionEnd ~= nil then
                    event.transitionEnd = (tonumber(event.transitionEnd) or previousTime) + amount
                end
            elseif event.action == 'camera' and
                (event.operation == 'transform' or event.operation == 'restore') and
                event.transition == 'smooth' then
                if event.transitionStart ~= nil then
                    event.transitionStart = (tonumber(event.transitionStart) or 0) + amount
                end
                if event.transitionEnd ~= nil then
                    event.transitionEnd = (tonumber(event.transitionEnd) or previousTime) + amount
                end
            end
            changedEvents[event] = true
        end
    end

    local function repairTimeline(timeline, parentTime)
        if visiting[timeline] or visited[timeline] then return false end
        visiting[timeline] = true
        local timelineEvents = eventsByTimeline[timeline] or {}
        local earliestStart = math.huge
        for _, event in ipairs(timelineEvents) do
            earliestStart = math.min(earliestStart, eventStartTime(event))
        end
        if earliestStart < parentTime then
            shiftTimeline(timelineEvents, parentTime - earliestStart)
        end

        local conditional = conditionalByTimeline[timeline]
        if conditional then
            local latestOtherEvent = -math.huge
            for _, event in ipairs(timelineEvents) do
                if event ~= conditional then
                    latestOtherEvent = math.max(latestOtherEvent, eventEndTime(event))
                end
            end
            if latestOtherEvent > -math.huge and
                (tonumber(conditional.time) or 0) <= latestOtherEvent then
                conditional.time = latestOtherEvent + 0.001
                changedEvents[conditional] = true
            end
            for _, child in ipairs({conditional.onTrue, conditional.onFalse}) do
                if type(child) == 'string' and child ~= '' and
                    not repairTimeline(child, tonumber(conditional.time) or 0) then
                    visiting[timeline] = nil
                    return false
                end
            end
        end
        visiting[timeline] = nil
        visited[timeline] = true
        return true
    end

    if not repairTimeline('main', 0) then return false, 0, duration end
    local repairedDuration = tonumber(duration) or 0
    for _, event in ipairs(events) do
        repairedDuration = math.max(repairedDuration, eventEndTime(event),
            tonumber(event.time) or 0)
    end
    local changed = 0
    for _ in pairs(changedEvents) do changed = changed + 1 end
    return true, changed, repairedDuration
end

function M.diagnose(events, duration)
    local valid, key, detail = M.validate(events, duration)
    if valid then return nil end
    return detail or {key = key}
end

return M
