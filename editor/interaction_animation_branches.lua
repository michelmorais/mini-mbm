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

local function conditionalPriority(event)
    return event and event.action == 'conditional' and 0 or 1
end

local function eventLess(left, right)
    local leftTime = tonumber(left.event.time) or 0
    local rightTime = tonumber(right.event.time) or 0
    if leftTime ~= rightTime then return leftTime < rightTime end
    local leftPriority = conditionalPriority(left.event)
    local rightPriority = conditionalPriority(right.event)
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

function M.validate(events, duration)
    local numericDuration = tonumber(duration)
    if not numericDuration or numericDuration <= 0 then
        return false, 'validation_duration'
    end

    local names = M.timelineNames(events)
    local known = {}
    for _, name in ipairs(names) do known[name] = true end
    local incoming = {}
    local parentTime = {}
    local parentTimeline = {}
    local conditionalByTimeline = {}
    local ids = {}
    for index, event in ipairs(events) do
        if event.id and event.id ~= '' then
            if ids[event.id] then return false, 'validation_event_id' end
            ids[event.id] = true
        end
        local timeline = timelineOf(event)
        if not known[timeline] then return false, 'validation_timeline' end
        local eventTime = tonumber(event.time)
        if not eventTime or eventTime < 0 or eventTime > numericDuration then
            return false, 'validation_event_time'
        end
        if event.action == 'conditional' then
            if type(event.condition) ~= 'string' or event.condition == '' or
                type(event.onTrue) ~= 'string' or event.onTrue == '' or
                type(event.onFalse) ~= 'string' or event.onFalse == '' then
                return false, 'validation_conditional'
            end
            if conditionalByTimeline[timeline] then return false, 'validation_multiple_conditionals' end
            conditionalByTimeline[timeline] = event
            for _, destination in ipairs({event.onTrue, event.onFalse}) do
                if destination == timeline or destination == 'main' or incoming[destination] then
                    return false, 'validation_branch_graph'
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
                if visited[destination] then return false, 'validation_branch_graph' end
                visited[destination] = true
                table.insert(pending, destination)
            end
            for _, event in ipairs(events) do
                if timelineOf(event) == timeline and event ~= conditional and
                    (tonumber(event.time) or 0) >= (tonumber(conditional.time) or 0) then
                    return false, 'validation_parent_after_branch'
                end
            end
        end
    end
    for _, timeline in ipairs(names) do
        if not visited[timeline] then return false, 'validation_unreachable_timeline' end
    end
    for _, event in ipairs(events) do
        local timeline = timelineOf(event)
        if timeline ~= 'main' then
            if not parentTime[timeline] or (tonumber(event.time) or 0) < parentTime[timeline] then
                return false, 'validation_child_time'
            end
            if not parentTimeline[timeline] then return false, 'validation_branch_graph' end
        end
    end
    return true
end

return M
