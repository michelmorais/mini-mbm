-- Example only. Rename to character-config.lua and replace the bindings.
-- Keep original clip names here when gameplay actions use different meshes.
-- Attachment and interaction definitions exported by engine editors remain
-- separate runtime modules; do not copy their definitions into this file.
return {
    typeOrder = {'runner', 'rescued'},
    types = {
        runner = {
            mesh = 'character-a.msh',
            animations = {
                walking = 'Original Walk Clip',
                lookingAround = 'Original Look Around Clip',
                blocking = 'Original Block Clip',
                floating = 'Original Float Clip',
                jump = 'Original Jump Clip',
                running = 'Original Run Clip',
                fallDie = 'Original Fall Clip',
                idle = 'Original Idle Clip',
                interaction = 'Original Interaction Clip',
            },
        },
        rescued = {
            mesh = 'character-b.msh',
            animations = {
                walking = 'Another Walk Clip',
                lookingAround = 'Another Look Around Clip',
                blocking = 'Another Block Clip',
                floating = 'Another Float Clip',
                jump = 'Another Jump Clip',
                running = 'Another Run Clip',
                fallDie = 'Another Fall Clip',
                idle = 'Another Idle Clip',
                interaction = 'Another Interaction Clip',
            },
        },
    },
    assets = {
        propulsor = 'propulsor.msh',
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
