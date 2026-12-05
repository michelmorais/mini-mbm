-- Example only. Rename to action-config.lua and adapt it before requiring it.
-- These are gameplay semantics and input bindings, not editor-exported data.
return {
    input = {
        jump = 'J',
        high_jump = 'H',
        block = 'B',
        run = 'R',
    },
    initial = {
        block = 6,
        jump = 3,
        high_jump = 3,
        run = 3,
    },
    high_jump = {
        multiplier = 4,
    },
    run = {
        duration = 2,
        speedMultiplier = 2,
    },
}
