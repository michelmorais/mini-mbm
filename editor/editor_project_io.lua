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
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|------------------------------------------------------------------------------------------------------------------------|

]]--

local M = {}

local function pack(...)
    return {n = select('#', ...), ...}
end

function M.withNumericLocale(callback, ...)
    assert(type(callback) == 'function', 'callback must be a function')
    if not os or type(os.setlocale) ~= 'function' then
        return callback(...)
    end

    local previousLocale = os.setlocale(nil, 'numeric')
    if not previousLocale then
        return callback(...)
    end
    if not os.setlocale('C', 'numeric') then
        error('Could not select the C numeric locale for project I/O', 2)
    end

    local result = pack(pcall(callback, ...))
    local restored = os.setlocale(previousLocale, 'numeric')
    if not restored then
        local message = 'Could not restore LC_NUMERIC to ' .. previousLocale
        if result[1] then error(message, 2) end
        error(tostring(result[2]) .. '; ' .. message, 0)
    end
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end

function M.formatNumber(value, format)
    local formatted = M.withNumericLocale(function()
        return string.format(format or '%.17g', value)
    end)
    return (formatted:gsub(',', '.'))
end

local function longBracketLevel(source, index)
    if source:sub(index, index) ~= '[' then return nil end
    local equals = source:sub(index):match('^%[(=*)%[')
    if equals == nil then return nil end
    return #equals, index + #equals + 2
end

local function copyQuoted(source, index, quote)
    local cursor = index + 1
    while cursor <= #source do
        local char = source:sub(cursor, cursor)
        if char == '\\' then
            cursor = cursor + 2
        elseif char == quote then
            return cursor + 1
        else
            cursor = cursor + 1
        end
    end
    return #source + 1
end

local function copyLong(source, index, level, bodyIndex)
    local close = ']' .. string.rep('=', level) .. ']'
    local closeStart = source:find(close, bodyIndex, true)
    return closeStart and (closeStart + #close) or (#source + 1)
end

-- Repair legacy Lua source where a decimal comma was emitted between digits.
-- Strings and comments are copied verbatim so asset paths, labels, and snippets
-- that happen to contain a comma are not rewritten.
function M.normalizeLegacyDecimalCommas(source, fixedDecimalPlaces)
    assert(type(source) == 'string', 'Lua source must be a string')
    if fixedDecimalPlaces ~= nil then
        assert(type(fixedDecimalPlaces) == 'number' and fixedDecimalPlaces >= 0 and
            fixedDecimalPlaces % 1 == 0, 'fixed decimal places must be a non-negative integer')
    end
    local output = {}
    local index = 1
    local particleFloatCounts = {
        setMinOffset = 3, setMaxOffset = 3,
        setMinDirection = 3, setMaxDirection = 3,
        setMinSpeed = 1, setMaxSpeed = 1,
        setMinColor = 3, setMaxColor = 3,
        setMinLifeTime = 1, setMaxLifeTime = 1,
        setMinSize = 1, setMaxSize = 1, setAriseTime = 1,
        setInvertedColor = 3,
    }
    local function numberUnderCLocale(sourceNumber)
        local trimmed = sourceNumber:match('^%s*(.-)%s*$')
        if not trimmed or not trimmed:match('^[+-]?%d+%.?%d*[eE][+-]?%d+$') and
                not trimmed:match('^[+-]?%d+%.?%d*$') and
                not trimmed:match('^[+-]?%.%d+[eE][+-]?%d+$') and
                not trimmed:match('^[+-]?%.%d+$') then
            return nil
        end
        return M.withNumericLocale(function() return tonumber(trimmed) end)
    end
    local function repairInvertedColor(tokens)
        local stage = tokens[1] and tokens[1]:match('^%s*([+-]?%d+)%s*$')
        if not stage then return nil end
        local solutions, values, sourceValues = {}, {}, {}
        local function search(tokenIndex, valueIndex, usedDecimalComma)
            if valueIndex > 3 then
                if tokenIndex > #tokens and usedDecimalComma then
                    local inColorRange = true
                    for _, value in ipairs(values) do
                        if value < -1e-8 or value > 1 + 1e-8 then inColorRange = false end
                    end
                    local key = table.concat(sourceValues, ',')
                    local previous = solutions[key]
                    if not previous or (inColorRange and not previous.inColorRange) then
                        solutions[key] = {values = key, inColorRange = inColorRange}
                    end
                end
                return
            end
            local token = tokens[tokenIndex]
            if not token then return end
            local single = numberUnderCLocale(token)
            if single then
                values[valueIndex] = single
                sourceValues[valueIndex] = token:match('^%s*(.-)%s*$')
                search(tokenIndex + 1, valueIndex + 1, usedDecimalComma)
            end
            local integer = token:match('^%s*([+-]?%d+)%s*$')
            local fractionToken = tokens[tokenIndex + 1]
            local fraction, exponent
            if fractionToken then
                fraction, exponent = fractionToken:match('^%s*(%d+)([eE][+-]?%d+)%s*$')
                if not fraction then fraction = fractionToken:match('^%s*(%d+)%s*$') end
            end
            if integer and fraction then
                local normalized = integer .. '.' .. fraction .. (exponent or '')
                local value = numberUnderCLocale(normalized)
                if value then
                    values[valueIndex] = value
                    sourceValues[valueIndex] = normalized
                    search(tokenIndex + 2, valueIndex + 1, true)
                end
            end
            values[valueIndex], sourceValues[valueIndex] = nil, nil
        end
        search(2, 1, false)
        local selected, inRangeCount = nil, 0
        for _, solution in pairs(solutions) do
            if solution.inColorRange then
                selected = solution.values
                inRangeCount = inRangeCount + 1
            end
        end
        if inRangeCount ~= 1 then
            selected = nil
            if inRangeCount == 0 then
                local total = 0
                for _, solution in pairs(solutions) do
                    selected = solution.values
                    total = total + 1
                end
                if total ~= 1 then selected = nil end
            end
        end
        if not selected then return nil end
        return 'tParticle:setInvertedColor(' .. stage .. ',' .. selected .. ')'
    end
    while index <= #source do
        local char = source:sub(index, index)
        local nextChar = source:sub(index + 1, index + 1)

        if char == '"' or char == "'" then
            local nextIndex = copyQuoted(source, index, char)
            output[#output + 1] = source:sub(index, nextIndex - 1)
            index = nextIndex
        elseif char == '-' and nextChar == '-' then
            local level, bodyIndex = longBracketLevel(source, index + 2)
            local nextIndex
            if level ~= nil then
                nextIndex = copyLong(source, index + 2, level, bodyIndex)
            else
                local newline = source:find('\n', index + 2, true)
                nextIndex = newline or (#source + 1)
            end
            output[#output + 1] = source:sub(index, nextIndex - 1)
            index = nextIndex
        elseif fixedDecimalPlaces ~= nil and source:sub(index, index + 9) == 'tParticle:' then
            local method, arguments = source:sub(index):match('^tParticle:([%a_][%w_]*)%(([^()\r\n]*)%)')
            local floatCount = method and particleFloatCounts[method]
            if floatCount then
                local call = source:sub(index):match('^(tParticle:[%a_][%w_]*%([^()\r\n]*%))')
                local tokens = {}
                for token in (arguments .. ','):gmatch('(.-),') do
                    tokens[#tokens + 1] = token
                end
                local stage = tokens[1] and tokens[1]:match('^%s*([+-]?%d+)%s*$')
                local repaired = nil
                if method == 'setInvertedColor' then
                    repaired = repairInvertedColor(tokens)
                elseif stage and #tokens == 1 + floatCount * 2 then
                    local values, valid = {}, true
                    for tokenIndex = 2, #tokens, 2 do
                        local integer = tokens[tokenIndex]:match('^%s*([+-]?%d+)%s*$')
                        local fraction = tokens[tokenIndex + 1]:match('^%s*(%d+)%s*$')
                        if not integer or not fraction or #fraction ~= fixedDecimalPlaces then
                            valid = false
                            break
                        end
                        values[#values + 1] = integer .. '.' .. fraction
                    end
                    if valid then repaired = 'tParticle:' .. method .. '(' .. stage .. ',' .. table.concat(values, ',') .. ')' end
                end
                if call then
                    output[#output + 1] = repaired or call
                    index = index + #call
                else
                    output[#output + 1] = char
                    index = index + 1
                end
            else
                output[#output + 1] = char
                index = index + 1
            end
        else
            local level, bodyIndex = longBracketLevel(source, index)
            if level ~= nil then
                local nextIndex = copyLong(source, index, level, bodyIndex)
                output[#output + 1] = source:sub(index, nextIndex - 1)
                index = nextIndex
            elseif char:match('%d') and nextChar == ',' then
                local left = source:sub(1, index)
                -- The editors' legacy serializers wrote each numeric value as
                -- an assignment RHS. Restrict repair to that shape: a general
                -- `1,2` token sequence can be a valid Lua array or argument list
                -- and cannot safely be distinguished from a decimal comma.
                local decimalAssignment = left:match('=%s*[%+%-]?%d+$') ~= nil
                local hexAssignment = left:match('=%s*[%+%-]?0[xX][%da-fA-F]+$') ~= nil
                local rightPattern = hexAssignment and '^([%da-fA-F]+)' or '^(%d+)'
                local rightDigits = source:sub(index + 2):match(rightPattern)
                local isDecimalComma = (decimalAssignment or hexAssignment) and rightDigits ~= nil
                if isDecimalComma and fixedDecimalPlaces ~= nil then
                    local afterDigits = source:sub(index + 2 + #rightDigits, index + 2 + #rightDigits)
                    local isDelimiter = afterDigits == '' or afterDigits == ',' or
                        afterDigits == ')' or afterDigits == ']' or afterDigits == '}' or
                        afterDigits == ';' or afterDigits:match('%s') ~= nil
                    isDecimalComma = #rightDigits == fixedDecimalPlaces and
                        isDelimiter
                elseif isDecimalComma then
                    local afterDigits = source:sub(index + 2 + #rightDigits, index + 2 + #rightDigits)
                    local isDelimiter = afterDigits == '' or afterDigits == ',' or
                        afterDigits == ')' or afterDigits == ']' or afterDigits == '}' or
                        afterDigits == ';' or afterDigits:match('%s') ~= nil
                    local exponent = hexAssignment and afterDigits:match('^[pP][%+%-]?%d') or
                        not hexAssignment and afterDigits:match('^[eE][%+%-]?%d')
                    isDecimalComma = isDelimiter or exponent ~= nil
                end
                if isDecimalComma then
                    output[#output + 1] = char
                    output[#output + 1] = '.'
                    index = index + 2
                else
                    output[#output + 1] = char
                    index = index + 1
                end
            else
                output[#output + 1] = char
                index = index + 1
            end
        end
    end
    return table.concat(output)
end

function M.loadSource(source, chunkName, mode, environment, normalizer)
    local normalized
    if type(normalizer) == 'function' then
        normalized = normalizer(source)
    else
        normalized = M.normalizeLegacyDecimalCommas(source)
    end
    local chunk, errorMessage = M.withNumericLocale(function()
        return load(normalized, chunkName, mode or 't', environment)
    end)
    if not chunk then return nil, errorMessage end
    return function(...)
        return M.withNumericLocale(chunk, ...)
    end
end

function M.loadFile(path, mode, environment, normalizer)
    local file, errorMessage = io.open(path, 'rb')
    if not file then return nil, errorMessage end
    local source, readError = file:read('*a')
    local closed, closeError = file:close()
    if not source then return nil, readError end
    if not closed then return nil, closeError end
    return M.loadSource(source, '@' .. tostring(path), mode or 't', environment, normalizer)
end

function M.wrap(module, methodNames)
    for _, methodName in ipairs(methodNames) do
        local method = module[methodName]
        if type(method) == 'function' then
            module[methodName] = function(...)
                return M.withNumericLocale(method, ...)
            end
        end
    end
    return module
end

return M
