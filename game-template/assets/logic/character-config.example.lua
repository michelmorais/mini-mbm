-- Example only. Rename to character-config.lua and replace the bindings.
-- Keep original clip names here when gameplay actions use different meshes.
-- Attachment and interaction definitions exported by engine editors remain
-- separate runtime modules; do not copy their definitions into this file.
return {
    -- O catálogo lista ações possíveis; somente requiredAnimations é
    -- obrigatório para toda mesh. As demais capacidades podem faltar.
    animationActions = {
        'walking', 'lookingAround', 'blocking', 'floating', 'jump',
        'running', 'fallDie', 'idle', 'interaction',
    },
    requiredAnimations = {'walking'},
    typeOrder = {'runner', 'rescued'},
    types = {
        runner = {
            mesh = 'character-a.msh',
            animations = {
                walking = 'Original Walk Clip',
                jump = 'Original Jump Clip',
                running = 'Original Run Clip',
            },
        },
        rescued = {
            mesh = 'character-b.msh',
            animations = {
                walking = 'Another Walk Clip',
            },
        },
    },
    assets = {
        propulsor = 'propulsor.msh',
    },
    assetFeatures = {
        propulsor = 'high_jump',
    },
    targetRoles = {
        hazard = {
            mesh = 'hazard.msh',
            characterType = 'runner',
            animations = {alert = 'Alert', attacks = {'Attack'}},
            attackIndex = 1,
        },
        rescue = {
            mesh = 'rescue.msh',
            characterType = 'rescued',
            animations = {alert = 'Alert', help = 'Help'},
        },
    },
}
