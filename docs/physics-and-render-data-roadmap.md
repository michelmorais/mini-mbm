# Pendências de física e dados de renderização

Este documento lista o trabalho ainda pendente sobre física legada, limites de renderização e
física de rig. Ele não mantém milestones concluídos nem histórico da discussão. O comportamento
atual está descrito em [Arquitetura de física e dados de renderização](physics-and-render-data.md).

## 1. Migrar `INFO_PHYSICS` persistido

A direção acordada é continuar lendo `SECTION_DETAIL_PHYSICS` de assets antigos e parar de gravar
essa seção em novos salvamentos MSH. Os limites devem ser derivados da geometria renderizada
somente durante salvamento ou recálculo explícito; carregar um asset não deve percorrer a geometria
para criar bounds. `SECTION_RENDER_BOUNDS` será o destino dos envelopes de renderização.

O gravador atual ainda emite `SECTION_DETAIL_PHYSICS` e sintetiza um cubo legado quando não há
formas legadas. Essa síntese percorre os vértices da mesh durante o salvamento. Remover esse
comportamento como parte da migração.

Antes de alterar o gravador, definir os contratos restantes das APIs e do editor:

| Superfície | Dependência atual a considerar |
|---|---|
| `meshDebug:getPhysics()` / `setPhysics()` e `obj:getPhysics()` | Leitura ou autoria das formas persistidas em `INFO_PHYSICS`. |
| `obj:getSize()` e `obj:collide(other, false)` | Usam dimensões legadas em vez do AABB renderizado. |
| `getAABB()`, `isOnScreen()`, `isOver()` e `collide()` padrão | Podem depender do fallback `INFO_PHYSICS` quando não há `SECTION_RENDER_BOUNDS`. |
| Box2D `world:addBody`, `addStaticBody`, `addDynamicBody` e `addKinematicBody` | Criam formas legadas a partir de `INFO_PHYSICS`. |
| Bullet `world:addStaticBody`, `addDynamicBody`, `addKinematicBody` e `addDynamicCharacterBody` | Criam formas Bullet a partir de `INFO_PHYSICS`. |
| WorkTree `Edição de Física` | Autoria de colliders estáticos sem vínculo; decidir o destino dessa edição. |
| `line:setPhysics()` e usos procedurais/em memória | Avaliar separadamente da persistência de MSH; não presumir que esses usos devam ser removidos. |
| `world:attachRigPhysics()` | Usa `PHYSICS_RIG` e não depende de `INFO_PHYSICS`. |

Atualizar a documentação da API Lua quando os contratos de persistência e retorno estiverem definidos.

## 2. Tornar explícito o cálculo de bounds no editor

O Editor de Física atualmente percorre frames, subsets e vértices quando o WorkTree `Render Bounds`
abre um asset sem bounds persistidos. Alterar esse fluxo para informar que os bounds estão ausentes
e calculá-los somente após uma ação explícita do usuário ou opção de salvamento. O carregamento
normal de assets deve continuar sem varredura de geometria.

Revisar os controles de salvamento dos editores que podem alterar a geometria renderizada. A opção
`Recalculate render bounds on save` já é opcional e vem desabilitada; preservar bounds explícitos
quando a geometria não mudou e permitir recálculo sob demanda.

## 3. Decidir autoridade dinâmica e writeback na mesh

O modelo de dados e o plugin Box2D podem criar colliders dinâmicos sob autoridade do solver. O
plugin deixa esses corpos sob controle do Box2D e não grava as transformações de volta na pose
completa da mesh esquelética ou articulada.

O contrato de produto para colliders dinâmicos de rig ainda está em aberto: decidir se a v1 inclui
somente o comportamento dinâmico dos colliders, se exige writeback da transformação da mesh ou se
isso deve ser desenvolvido como uma feature de ragdoll separada. O caminho atual de criação de
corpos não representa um sistema completo de ragdoll ou writeback da mesh.

## 4. Filtros e materiais por collider

`attachRigPhysics` atualmente recebe opções globais de densidade, fricção e restituição. A definição
do rig não tem bits de categoria/máscara, grupo de colisão ou materiais por collider. Decidir se
essas propriedades serão persistidas no rig, fornecidas como opções de runtime ou ficarão fora do
escopo inicial.

## 5. WorkTree de simulação Bullet 3D

O Editor de Física contém a opção de simulação Bullet 3D, mas ela está desabilitada. Antes de
habilitá-la, é necessário definir e implementar a criação da cena, primitivas, política de colisão
de meshes e interações do editor.

## 6. Validação de integração e persistência

- Adicionar fixtures de integração Box2D para os alvos e formas de rig suportados antes de fazer
  merge da feature com master. O preview do editor exercita o plugin nativo, mas não substitui uma
  suíte de fixtures repetível.
- Validar a API em uma cena de jogo real, como TitanWork, quando essa integração entrar no roadmap
  do jogo.
- Testar se os fluxos de exportação/importação FBX do Blender preservam ou descartam
  intencionalmente o `PHYSICS_RIG` embutido; definir como restaurar os IDs dos alvos se o MSH for
  reconstruído.
