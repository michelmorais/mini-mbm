# Arquitetura de física e dados de renderização

Este documento descreve o formato atual dos assets, o comportamento do runtime, os fluxos dos
editores e os limites conhecidos de física legada, limites de renderização e colliders vinculados
ao rig. As pendências estão no [roadmap de física e dados de renderização](physics-and-render-data-roadmap.md).

## Dados persistidos nos assets

O formato MSH v11 mantém três tipos distintos de dados:

| Dado | Seção MSH v11 | Papel atual |
|---|---:|---|
| `INFO_PHYSICS` | `SECTION_DETAIL_PHYSICS` (20) | Formas de colisão legadas sem vínculo; também são fallback para AABBs e APIs legadas de física. |
| Limites de renderização | `SECTION_RENDER_BOUNDS` (49) | Envelope local min/max usado para criar o AABB do objeto, seleção e culling pelo frustum. |
| Física de rig | `SECTION_PHYSICS_RIG` (50) | Definições de colliders vinculadas a ossos, partes articuladas ou sockets. |

`SECTION_RENDER_BOUNDS` e `SECTION_PHYSICS_RIG` estão descritas no [formato MSH v11](mesh-v11-format.md).
A física de rig fica embutida no asset; arquivos `.msh.rigphysics.lua` não fazem parte do formato
ou do fluxo atual dos editores. A API nativa de rig lê a definição embutida em `.msh` ou `.spt`.

### `INFO_PHYSICS` legado

`SECTION_DETAIL_PHYSICS` continua sendo lida e escrita. O gravador v11 atualmente emite essa seção
em todo salvamento. Se a mesh não tiver formas de física legada, o salvamento cria um cubo a partir
da geometria e o armazena em `INFO_PHYSICS`. Esse comportamento ainda está ativo; a migração não
foi concluída.

Os dados legados ainda são usados por `meshDebug:getPhysics()` / `setPhysics()`, pelos caminhos
legados de criação de corpos Box2D e Bullet e por consultas do objeto renderizável, como
`getPhysics()`. Também existem usos procedurais e em memória de `INFO_PHYSICS`, que devem ser
avaliados separadamente da migração dos assets.

### Limites de renderização e culling pelo frustum

`RENDERIZABLE::updateAABB()` usa os limites persistidos quando estão disponíveis. Se eles estiverem
ausentes ou não puderem ser usados, recorre a `INFO_PHYSICS`; o frustum testa o AABB resultante. O
frustum não consulta os colliders de `PHYSICS_RIG`.

Os limites de renderização são valores min/max no espaço local. São independentes das dimensões
dos colliders e podem representar uma mesh cujo centro não está na origem. O salvamento pode
calcular limites quando solicitado; o gravador também os gera ao salvar assets sem animação que
ainda não os tenham. A amostragem de animações esqueléticas é controlada pela opção explícita
`calculateRenderBounds`, desabilitada por padrão nos controles gerais de salvamento dos editores.

Há uma exceção atual ao fluxo de cálculo explícito: ao entrar no WorkTree `Render Bounds` do Editor
de Física, o editor carrega a mesh de debug e percorre frames, subsets e vértices se o asset não
tiver limites persistidos. O WorkTree exibe os limites derivados. Essa varredura não ocorre no
carregamento normal do objeto renderizável, mas pode demorar ao abrir o WorkTree para assets grandes.
O roadmap registra a correção planejada.

### Física de rig

`PHYSICS_RIG` armazena definições de colliders, não corpos de física em execução. Cada collider
tem um ID estável, um alvo e um alvo final opcional, forma e dimensões, offset/rotação/escala,
flags de sensor e habilitação, além de configurações de movimento, autoridade e tipo de corpo. Os
alvos suportados são osso, parte articulada e socket. As formas de autoria são cubo, esfera,
cápsula, cilindro, poliedro convexo e triângulo. O formato não persiste uma escolha de projeção
XY/XZ/ZY.

O modelo do editor em [`rig_physics_model.lua`](../editor/rig_physics_model.lua) é independente do
backend. O Editor de Animação Esquelética e o Editor de Física compartilham a interface de autoria
de ossos e sockets. O Editor de Física também permite editar partes de meshes e sprites articulados.
As definições são salvas na seção `PHYSICS_RIG` do asset. Com um collider selecionado, ambos os
editores mostram o gizmo de translação no centro do shape; o arraste atualiza seu offset. O gizmo
mostra os eixos XYZ em objetos 3D e XY em sprites 2D.

## Runtime de rig no Box2D

O plugin Box2D expõe `world:attachRigPhysics(meshOrSprite, options?)` e resolve alvos de osso,
parte e socket em C++ nativo. As transformações do rig usam mapeamento direto para XY: posição,
escala, facing e rotações suportadas da mesh são aplicados antes de descartar Z. Colliders cuja
autoridade é a pose acompanham a pose avaliada do alvo nas atualizações do plugin.

O plugin também expõe `detachRigPhysics`, `setRigColliderTransform` e
`setRigColliderLinearVelocity`. Os setters de transformação e velocidade são para colliders
cinemáticos controlados externamente. Colliders dinâmicos sob autoridade do solver ficam sob o
controle do Box2D após a transformação inicial; suas transformações simuladas não são gravadas de
volta na pose completa da mesh.

O Box2D nativo aceita colliders de rig em forma de cubo/retângulo, esfera/círculo, triângulo,
cápsula e cilindro. Colliders de poliedro convexo são rejeitados. O editor de sprite articulado
expõe retângulo, círculo, triângulo e cápsula. As opções globais de attach incluem densidade,
fricção, restituição, facing, rotação, substituição de attachment e uma definição temporária de rig
usada pelos previews do editor. Filtros de colisão e materiais por collider não fazem parte da
definição atual do rig.

O Editor de Física oferece WorkTrees de simulação Box2D nativa para assets 3D esqueléticos ou
articulados usando o mapeamento 2.5D, e para sprites articulados. O preview nativo inicia outra
instância de mini-mbm e usa a mesma API C++ do plugin. O WorkTree de simulação Bullet 3D existe no
editor, mas está desabilitado.

Para o contrato da API Lua, consulte a seção [Plugin Box2D](lua-api.md#10-plugin-box2d).
O inventário de editores está em [editors.md](editors.md).

## Implementação relacionada

- [`header-mesh.h`](../include/core_mbm/header-mesh.h): IDs das seções e registros do rig.
- [`mesh-manager.cpp`](../src/core_mbm/mesh-manager.cpp): leitura e gravação das seções MSH v11.
- [`renderizable.cpp`](../src/core_mbm/renderizable.cpp): seleção do AABB entre render bounds e física legada.
- [`physic_editor.lua`](../editor/physic_editor.lua): WorkTrees de física, bounds, autoria de rig e simulação.
- [`box-2d-wrap.cpp`](../plugins/box2d/box-2d-wrap.cpp): attachment e atualização nativos do rig.
