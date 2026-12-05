-- Example only. This shows the binding between gameplay semantics and an
-- exported scene. The names must match the scene exported by the editor.
return {
    initialLevel = 'level-01',
    levels = {
        ['level-01'] = {
            scene = 'level-01-scene3d',
            camera = {
                focusXRatio = 0,
                nearHeightRatio = 0.20,
                farHeightRatio = 0.50,
            },
            physics = {
                gravity = {x = 0, y = -10},
                character = {density = 1, friction = 0.3, restitution = 0},
                static = {density = 0, friction = 0.3, restitution = 1},
            },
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
            gate = {
                leverAlias = 'lever-1',
                gateAlias = 'gate-1',
                duration = 1.0,
                clips = {
                    leverOpen = 'Original Lever Clip',
                    gateOpen = 'Original Gate Open Clip',
                    gateClose = 'Original Gate Close Clip',
                },
            },
            waves = {
                {delay = 0, interval = 4, counts = {runner = 2, rescued = 1}},
            },
        },
    },
}
