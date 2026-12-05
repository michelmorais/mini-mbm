-- Example only. Rename to action-config.lua and adapt it before requiring it.
-- These are gameplay semantics and input bindings, not editor-exported data.
return {
    -- Desligar uma feature remove a exigência de seus clips/assets opcionais.
    enabled = {
        jump = true,
        high_jump = false,
        block = false,
        run = true,
    },
    input = {
        jump = 'J',
        run = 'R',
    },
    initial = {
        jump = 3,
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
