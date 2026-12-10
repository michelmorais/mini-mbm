# Plano de migração da física legada `INFO_PHYSICS`

Status: **planejamento para um PR futuro; não implementa a migração neste PR**.

Este documento registra as decisões e perguntas sobre a retirada gradual da persistência de
`INFO_PHYSICS` em meshes e sprites. A entrega atual de Rig Physics e Render Bounds continua usando
o comportamento existente até que um plano de migração seja aprovado e implementado separadamente.

O plano complementa [`rig-physics-and-render-bounds-plan.md`](rig-physics-and-render-bounds-plan.md),
que definiu bounds de renderização e colliders vinculados a rig, mas ainda descreve a física estática
legada como persistente.

## 1. Decisões alinhadas

- A migração de bounds deve usar a geometria renderizada da mesh.
- O cálculo deve ocorrer **somente durante uma operação de salvamento**. O carregamento de uma mesh,
  a entrada em um editor e o loop normal não devem percorrer todos os vértices para calcular bounds.
- O custo observado em meshes grandes, com cerca de 65 mil triângulos, torna inaceitável calcular
  bounds automaticamente ao carregar o asset.
- Bounds calculados são persistidos em `SECTION_RENDER_BOUNDS`.
- A intenção em estudo é deixar `SECTION_DETAIL_PHYSICS` disponível para leitura de assets antigos
  e encerrar sua escrita por novos salvamentos. A política completa das APIs legadas ainda precisa
  ser decidida antes da implementação.
- Este trabalho pertence a um PR futuro, separado do PR atual.

## 2. Conceitos que a migração precisa manter separados

| Dado | Papel | Persistência atual |
|---|---|---|
| `INFO_PHYSICS` | Formas de colisão sem alvo de rig; também fornece fallback para AABB e algumas consultas de tamanho | `SECTION_DETAIL_PHYSICS` (20) |
| `RENDER_BOUNDS` | Envelope local da geometria renderizada usado para AABB, seleção e frustum | `SECTION_RENDER_BOUNDS` (49) |
| `PHYSICS_RIG` | Colliders ligados a bones, partes articuladas ou sockets | `SECTION_PHYSICS_RIG` (50) |

As formas de `INFO_PHYSICS` não são necessariamente um envelope da geometria. Uma caixa de colisão
pode cobrir apenas uma parte da mesh ou exceder sua geometria. Por isso, a migração não deve tratar
automaticamente o AABB dos colliders como bounds finais de renderização.

`PHYSICS_RIG` continua independente desta migração. `world:attachRigPhysics` lê essa definição e não
usa `INFO_PHYSICS`.

## 3. Comportamento atual relevante

- Os loaders de MSH leem `SECTION_DETAIL_PHYSICS` para `INFO_PHYSICS`.
- Se não existir `SECTION_RENDER_BOUNDS`, o runtime atualmente deriva o AABB de `INFO_PHYSICS` como
  fallback legado para o frustum. Com bounds persistidos, `SECTION_RENDER_BOUNDS` tem precedência.
- `MESH_MBM_DEBUG::saveV11` sempre escreve `SECTION_DETAIL_PHYSICS`. Se não houver formas, cria um
  cubo a partir da geometria antes de salvar ([`mesh-manager.cpp`](../src/core_mbm/mesh-manager.cpp)).
- O WorkTree `Render Bounds` calcula bounds da geometria quando é aberto sem bounds persistidos.
  Esse cálculo precisa ser movido para a ação explícita de salvar ou para uma ação explícita de
  calcular; abrir/carregar o asset deve apenas indicar que os bounds ainda não foram calculados.
- Há produtores de assets que escrevem `SECTION_DETAIL_PHYSICS` diretamente, além dos que chamam
  `meshDebug:setPhysics`. A migração precisa cobrir ambos.

Referências de implementação: [`renderizable.cpp`](../src/core_mbm/renderizable.cpp),
[`mesh.cpp`](../src/render/mesh.cpp), [`mesh-manager.cpp`](../src/core_mbm/mesh-manager.cpp),
[`physic_editor.lua`](../editor/physic_editor.lua) e
[`blender_mesh_export.py`](../editor/blender_mesh_export.py).

## 4. Superfícies que dependem da física legada

Esta tabela descreve o impacto conhecido. Ela não decide, por si só, quais APIs serão removidas.

| Superfície | Dependência atual | Trabalho necessário para a migração |
|---|---|---|
| `meshDebug:getPhysics()` / `meshDebug:setPhysics()` | Leem e editam as formas persistidas em `INFO_PHYSICS` | Manter leitura durante a transição; substituir ou retirar a escrita e adaptar os editores |
| WorkTree `Edição de Física` | Autoria de formas estáticas via `INFO_PHYSICS` | Decidir se será encerrado ou se ganhará uma seção de colliders estáticos |
| Box2D `world:addStaticBody`, `addDynamicBody`, `addKinematicBody` e `addBody` | Criam fixtures a partir de `RENDERIZABLE::getInfoPhysics()` | Definir substituição para meshes salvas sem `SECTION_DETAIL_PHYSICS` ou retirar esses usos |
| Bullet3D `world:addStaticBody`, `addDynamicBody`, `addKinematicBody` e `addDynamicCharacterBody` | Criam formas Bullet a partir de `INFO_PHYSICS` | Definir substituição ou retirar esses usos |
| `obj:getPhysics()` | Retorna as formas legadas do renderizable | Definir retorno para assets migrados e data de remoção/depreciação |
| `obj:getSize()` | Usa `getWidthHeight()`, atualmente derivado de `INFO_PHYSICS` | Definir se passará a usar `RENDER_BOUNDS` ou manterá semântica de tamanho físico |
| `obj:collide(other, false)` | Compara dimensões obtidas por `getWidthHeight()` | Atualizar a semântica ou retirar o modo baseado em tamanho legado |
| `getAABB`, `isOnScreen`, `isOver` e `collide()` padrão | Podem depender do fallback legado quando não há `SECTION_RENDER_BOUNDS` | Garantir bounds em assets salvos antes de remover esse fallback |
| `line:setPhysics()` | Cria física em memória para line meshes; não grava `SECTION_DETAIL_PHYSICS` | Avaliar separadamente; pode continuar como API procedural |
| Box2D LiquidFun e objetos procedurais | Alguns fluxos usam `INFO_PHYSICS` em memória, por exemplo em `STEERED_PARTICLE` | Não confundir esses usos com persistência de MSH; decidir se a estrutura in-memory continua |
| `world:attachRigPhysics()` | Lê `PHYSICS_RIG` | Sem dependência de `INFO_PHYSICS`; preservar como rota independente |

O binding comum registra `obj:getPhysics()`. A escrita persistente está em `meshDebug:setPhysics()`;
`line:setPhysics()` é um setter distinto para geometria de linha. A documentação Lua atual apresenta
`obj:setPhysics()` de forma genérica e deve ser ajustada quando o contrato for fechado.

## 5. Política de salvamento proposta para avaliação

1. Ao carregar um asset antigo, ler `SECTION_DETAIL_PHYSICS` para manter a possibilidade de inspeção
   e de executar o comportamento legado antes da migração.
2. Não calcular bounds ao carregar o asset, ao abrir uma janela ou durante `onLoop`.
3. Ao salvar um asset sem `SECTION_RENDER_BOUNDS`, calcular bounds a partir da geometria renderizada
   e gravar a seção 49. Para animações, o cálculo deve incluir o envelope de poses que o formato e
   o editor suportarem.
4. Preservar bounds explícitos existentes quando a geometria relevante não mudou. Quando a geometria
   mudou, aplicar a opção de recálculo de bounds definida para aquele editor.
5. Depois da migração, deixar de emitir `SECTION_DETAIL_PHYSICS`, inclusive o cubo automático que o
   writer atual cria quando a lista de formas está vazia.
6. Não converter shapes legados em colliders `PHYSICS_RIG`: eles não possuem bone, parte ou socket
   como alvo.

Os itens 1-6 descrevem uma proposta de contrato para orientar o próximo PR. O item 3 ainda precisa
definir como lidar com cálculo indisponível, assets animados e salvamentos que não passam por um
editor com acesso completo à geometria.

## 6. Decisões pendentes antes da implementação

1. **Física estática sem rig:** encerrar a autoria/execução baseada em `INFO_PHYSICS` ou criar uma
   seção versionada de colliders estáticos, independente de `RENDER_BOUNDS` e `PHYSICS_RIG`?
2. **APIs Box2D e Bullet:** quais métodos serão removidos, mantidos apenas para assets antigos ou
   migrados para uma nova definição de colliders?
3. **`obj:getSize()`:** tamanho visual baseado em `RENDER_BOUNDS` ou dimensão de física com outro nome?
4. **`obj:getPhysics()`:** deve retornar vazio para assets migrados, oferecer um aviso de depreciação
   ou ser substituído por uma API nova?
5. **Bounds animados:** quais clips e poses entram no cálculo para skeleton, meshes articuladas,
   sprites articulados e deformadores faciais?
6. **Falha de cálculo no salvamento:** cancelar o salvamento, permitir salvar sem bounds ou solicitar
   bounds explícitos? Não gravar `INFO_PHYSICS` novamente restringe o fallback disponível.
7. **Migração de assets em lote:** será necessário um comando de conversão em lote ou o salvamento
   individual nos editores será suficiente?
8. **Persistência fora do editor:** como tratar exportadores e ferramentas que geram MSH sem passar
   pelo mesmo fluxo de `MESH_MBM_DEBUG::saveV11`?
9. **`INFO_PHYSICS` em memória:** manter o tipo para `line`, partículas e outros objetos
   procedurais, mesmo após encerrar sua persistência em meshes?

## 7. Etapas sugeridas para o PR futuro

### M0 - Fechar contratos

- Resolver as decisões da seção 6.
- Definir depreciação, mensagens de erro e comportamento para projetos que salvarem assets legados.
- Atualizar o plano de Rig Physics para não prometer a escrita legada após a migração.

### M1 - Bounds no salvamento

- Remover cálculo de bounds do caminho de carregamento e de entrada nos editores.
- Calcular somente na ação de salvar ou em ação explicitamente solicitada.
- Persistir em `SECTION_RENDER_BOUNDS` e preservar a edição explícita do usuário.
- Cobrir as rotas de salvamento dos editores e exportadores que podem alterar geometria.

### M2 - Política para colliders estáticos

- Implementar a seção/API substituta escolhida, ou remover de forma coordenada o WorkTree e os
  consumidores de física estática legada.
- Manter `PHYSICS_RIG` como formato dos colliders vinculados a bones, partes e sockets.

### M3 - Encerrar escrita legada

- Alterar `MESH_MBM_DEBUG::saveV11` para não escrever `SECTION_DETAIL_PHYSICS` nem sintetizar cubos.
- Atualizar Blender exporter, editores, importadores e ferramentas de geração de mesh.
- Manter a leitura da seção 20 durante o período de compatibilidade definido no M0.

### M4 - APIs e documentação

- Atualizar ou remover APIs de leitura, tamanho, colisão e criação de corpos conforme os contratos
  decididos.
- Documentar a transição de assets antigos e atualizar `docs/lua-api.md`.
- Atualizar este plano com os resultados e encerrar as pendências implementadas.

## 8. Critérios de conclusão

- Nenhum cálculo de render bounds ocorre ao carregar uma mesh, abrir um editor ou executar o loop.
- Ao salvar um asset sem bounds, a geometria renderizada é usada para criar `SECTION_RENDER_BOUNDS`.
- Nenhum writer de produção emite `SECTION_DETAIL_PHYSICS` depois da fase de remoção.
- Assets antigos continuam legíveis pelo período acordado e têm comportamento de migração documentado.
- Todas as APIs que consumiam `INFO_PHYSICS` têm contrato definido e são cobertas por testes de
  regressão ou migração.
- Bounds de renderização, colliders estáticos e colliders vinculados a rig permanecem dados
  independentes.
