-- Example only. This shows the binding between gameplay semantics and an
-- exported scene. The names must match the scene exported by the editor.
return {
    initialLevel = 'level-01',
    levels = {
        ['level-01'] = {
            scene = 'level-01-scene3d',
            markers = {
                static = '^static%-([%a]+)%-(%d+)$',
                goal = '^character%-goal%-([%a]+)%-(%d+)$',
                characterOrigin = '^character%-origin%-(%d+)$',
                gate = '^gate%-%d+$',
            },
            staticRoles = {floor = true, wall = true, block = true},
            targetRoles = {hazard = true, rescue = true},
            targetAlias = '^([%a]+)%-(%d+)$',
            targetAliasFormat = '%s-%s',
            characterOriginIndex = 1,
            defaultTarget = 'rescue-1',
            interactions = {
                hazard = {definition = 'hazard-interaction'},
                rescue = {definition = 'rescue-interaction'},
            },
            waves = {
                {delay = 0, interval = 4, counts = {runner = 2, rescued = 1}},
            },
        },
    },
}
