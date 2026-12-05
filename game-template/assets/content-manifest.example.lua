-- Example only. Rename to content-manifest.lua and keep it synchronized with
-- the modules and exported scenes that belong to the final runtime package.
return {
    version = 1,
    assetPaths = {
        'assets',
        'assets/logic',
        'assets/levels',
        'assets/meshes',
        'assets/textures',
        'assets/sprites',
        'assets/fonts',
        'assets/sounds',
        'assets/tilesets',
    },
    runtimeModules = {
        'content-manifest',
        'action-config',
        'character-config',
        'config-validator',
        'game',
    },
    generatedArtifacts = {
        scenes = {
            ['level-01'] = {
                module = 'level-01-scene3d',
                file = 'assets/levels/level-01-scene3d.lua',
            },
        },
        interactions = {
            hazard = {
                module = 'hazard-interaction',
                file = 'assets/logic/hazard-interaction.lua',
            },
            rescue = {
                module = 'rescue-interaction',
                file = 'assets/logic/rescue-interaction.lua',
            },
        },
        attachments = {},
    },
    levels = {
        ['level-01'] = {
            scene = 'level-01-scene3d',
            interactions = {
                'hazard-interaction',
                'rescue-interaction',
            },
        },
    },
}
