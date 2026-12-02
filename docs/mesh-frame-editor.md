# Mesh Frame Editor - estado atual

## Visão geral

O Mesh Frame Editor é o editor de autoria de uma composição 3D formada por
frames e subsets. Ele permite importar meshes existentes, adicionar subsets ou
meshes completas, criar primitivas, editar transformações, normais, UVs,
texturas, materiais e fronteiras, e exportar o resultado para um arquivo MSH.

O projeto editável é mantido separadamente do MSH. Alterações feitas no editor
permanecem no projeto até que o usuário escolha `Atualizar binário`.

O MeshDebug continua sendo o editor de inspeção e processamento em lote. A sua
Bulk Window permanece responsável pelas operações aplicadas a várias meshes,
incluindo transformação, normais, material, UV, textura, shader e física.

Este documento descreve somente o comportamento disponível atualmente. Não há
compatibilidade com versões antigas do projeto nem uma seção de funcionalidades
planejadas.

## Execução e integração

O editor é iniciado com:

```sh
mini-mbm --scene editor/mesh_frame_editor.lua --nosplash --name mesh_frame_editor
```

O CMake gera o shortcut `mesh_frame_editor` para Linux e macOS. O editor também
está disponível no seletor de aplicações dos launchers Linux, macOS e Windows.

Os arquivos Lua do editor ficam em `editor/`. Os módulos específicos são:

- `mesh_frame_model.lua`: modelo e validação do projeto;
- `mesh_frame_io.lua`: leitura e gravação do projeto;
- `mesh_frame_history.lua`: Undo/Redo;
- `mesh_frame_primitives.lua`: geração das primitivas;
- `mesh_frame_operations.lua`: transformações e operações geométricas;
- `mesh_frame_gizmo.lua`: gizmos de transformação;
- `mesh_frame_normals.lua` e `mesh_frame_normal_visual.lua`: normais;
- `mesh_frame_uv.lua` e `mesh_frame_uv_preview.lua`: UV e shader de prévia;
- `mesh_frame_textures.lua`: sobrescritas de texturas;
- `mesh_frame_material.lua`: estado do material;
- `mesh_frame_boundaries.lua`: fronteiras físicas;
- `mesh_frame_capture.lua`: captura de subsets.

Não existe uma entrada específica do editor nos launchers Android e iOS.

## Layout e janelas

O editor mantém o padrão visual do MeshDebug:

- painel principal de operações à esquerda;
- viewport 3D principal à esquerda/centro;
- janela de câmera alinhada à direita na parte superior;
- janela de luz alinhada à direita na parte inferior.

A câmera possui orbit, pan, zoom com foco no ponto sob o cursor e `Reset view`
com enquadramento dos bounds da composição. A luz possui gizmo e controles de
direção, cor e intensidade.

Os worktrees são exclusivos: somente um worktree de operações fica aberto por
vez. Os gizmos correspondentes ao worktree Transform ficam ocultos quando
outro worktree está ativo.

## Projeto e persistência

O formato do projeto usa:

```lua
schema = 'mini-mbm-mesh-frame'
version = 7
```

O carregamento valida o schema e a versão. Projetos com versões anteriores ou
com o modelo antigo de `instance.frame`/`instance.subset` são rejeitados.

O projeto suporta:

- criar projeto vazio;
- abrir projeto;
- salvar e salvar como;
- desfazer e refazer;
- adicionar mesh, adicionar subset e adicionar primitiva;
- atualizar o binário MSH.

Um projeto pode ser composto apenas por primitivas. Nesse caso `sourcePath` pode
permanecer vazio.

Cada entrada de `instances` usa um destino e uma origem independentes:

```lua
instances = {
    {
        destination = {frame = 1, subset = 1},
        origin = {
            path = '/assets/ChompBot.msh',
            frame = 1,
            subset = 1,
            group = 'base',
        },
    },
}
```

`origin.frame` e `origin.subset` indicam qual geometria é carregada da fonte.
`destination.frame` e `destination.subset` indicam onde a instância aparece no
projeto. O destino pode armazenar o subset como número ou como:

```lua
destination = {
    frame = 1,
    subset = {index = 7, desired_order = 2},
}
```

`desired_order` representa somente a ordem desejada para a persistência no MSH.
Reordenar a tabela não altera a geometria renderizada nem a identidade da
instância.

As instâncias possuem estados independentes:

- `visible`: controla somente a renderização no editor;
- `removed`: marca a instância como removida do projeto e do próximo MSH;
- `transform`: posição, rotação, escala e inversões por eixo;
- `textures`, `mergeGroup`, `importMode` e demais dados autorais quando
  aplicáveis.

Desmarcar `visible` não remove a instância. O botão `X` remove logicamente o
subset e o botão `+` restaura a instância, preservando a transformação.

Arquivos `_mesh_frame_preview.msh` em `/tmp` são caches internos de prévia e
nunca são gravados no projeto.

## Preview e instâncias renderizáveis

Ao carregar uma mesh, o editor cria uma instância renderizável para cada
combinação de frame e subset que participa do projeto. Cada instância Lua é
criada com `mesh:new('3d')` e carregada através de:

```lua
meshDebug:loadMeshPreview(mesh, path, index_frame, index_subset)
```

Quando os índices são fornecidos, somente o frame/subset indicado é carregado
como uma representação estática. A forma sem índices continua carregando a
mesh inteira.

O preview específico contém a geometria, índices, UVs, normais, textura e
material necessários para desenhar o subset, mas não carrega animações
esqueléticas, articuladas ou faciais. Esses dados permanecem no asset
autoritativo usado para a atualização do MSH.

As transformações normais da instância usam posição, rotação e escala do objeto
renderizável. Arquivos temporários podem ser criados para caches que alteram
geometria, material, UV, textura ou winding, mas não são criados a cada
movimento de gizmo e não são usados como persistência do projeto.

Somente o frame de destino atualmente visualizado é renderizado. Ao trocar o
frame visualizado, os subsets do frame anterior deixam de aparecer.

## Seleção, picking e feedback visual

O picking de subsets usa AABBs calculados a partir dos vértices e mantidos em
cache. O cache é invalidado quando a geometria ou a transformação relevante
muda; não há varredura completa de vértices no loop ocioso.

O subset sob o cursor recebe um cubo amarelo translúcido. O subset selecionado
recebe um cubo ciano translúcido. O destaque não converte a mesh inteira em
wireframe e desaparece automaticamente após alguns segundos.

O picking de subset é desabilitado quando o escopo da operação não identifica
um subset único, por exemplo:

- frame atual com todos os subsets;
- todos os frames com todos os subsets.

Enquanto uma transformação estiver pendente, a seleção por picking fica travada
para impedir que outro subset seja escolhido antes da confirmação ou do
cancelamento da operação.

## Worktree Transform

O worktree Transform oferece:

- posição, rotação e escala;
- gizmos de translação, rotação e escala;
- edição por subset, por todos os subsets do frame atual ou por todos os frames;
- pivô no centro do subset selecionado;
- pivô combinado para operações de frame;
- pivô próprio de cada frame quando todos os frames são editados;
- `Apply Transform` e cancelamento de transformações pendentes;
- reset de posição, rotação e escala;
- inversão independente em X, Y e Z, com correção do winding;
- centralização em XYZ ou na base sobre o eixo X;
- escala exata por largura, altura ou profundidade;
- opção de preservar a razão entre os eixos.

Quando todos os frames são editados, o conjunto gira ou escala ao redor do
pivô do frame visualizado, preservando as posições relativas dos subsets. Um
subset isolado gira em torno do próprio centro.

## Worktree Frame

O worktree Frame mostra uma tabela com:

- frame de destino;
- subset;
- quantidade de vértices e índices quando disponível;
- visibilidade;
- seleção para ações;
- reordenação `Up`;
- remoção/restauração.

O combo de frame altera `destination.frame` e coloca o subset no final do frame
de destino. A origem não muda.

Dois ou mais subsets podem ser selecionados para `Merge selected subsets`.
Todos devem pertencer ao mesmo frame. O merge é enfileirado no projeto e
aparece na lista de ações pendentes, que pode ser salva e reaberta. Cada ação
enfileirada pode ser removida antes de `Atualizar binário`.

Subsets com Articulated Parts não podem ser mesclados.

## Worktree Normals

O worktree Normals oferece:

- indicação `Has normals`;
- `Add normals` e `Remove normals`;
- tabela paginada em grupos de 100 vértices;
- status de cada normal;
- ação individual `F` para flip;
- ação individual `Apply`;
- flip e aplicação de método para o subset;
- aplicação para o frame;
- aplicação para todos os frames;
- visualização das normais na viewport.

As operações em lote percorrem todos os vértices do alvo, não somente a página
visível na GUI. Subsets importados e primitivas participam das operações como
parte do projeto, sem distinção da mesh base.

O MeshDebug não mantém o worktree individual de Normals, mas mantém as ações
correspondentes na Bulk Window.

## Worktree UV

O worktree UV permite editar e aplicar:

- mapeamento existente;
- mapeamento planar;
- mapeamento cilíndrico;
- mapeamento esférico;
- mapeamento toroidal;
- escala U/V;
- offset U/V;
- rotação em graus;
- flip U/V.

As ações podem atingir o subset atual, o frame atual ou todos os frames.

`Preview only` usa um pixel shader em tempo real para transformar as UVs da
instância de preview sem gerar uma nova mesh para cada alteração da GUI. A
prévia é descartada ao fechar o worktree ou desabilitar o modo. Aplicar o
mapeamento grava a alteração no estado do projeto e no próximo MSH exportado.

As APIs `setPSall` e `setVSall` são usadas quando o shader precisa sincronizar
valor atual, mínimo e máximo. A documentação geral está em
[`docs/lua-api.md`](lua-api.md).

## Worktree Texture

O worktree Texture possui uma tabela por `Role` e os controles:

- `Stage`;
- `Target Frame`;
- `Target Subset`;
- `Set Texture`;
- `Clear Texture`.

As roles suportadas são `primary`, `normal`, `specular`, `emissive` e `mask`.
As sobrescritas podem ser aplicadas ao subset atual, ao frame ou a todos os
frames, e são persistidas por instância.

## Worktree Material

O worktree Material edita:

- Diffuse;
- Ambient;
- Specular;
- Emissive;
- Power.

O valor padrão de Power é `1`. O valor padrão de Specular usado pelo editor é
`(60, 60, 60, 255)`.

Quando a primeira mesh MSH é carregada em um projeto vazio, o material do
projeto é inicializado com o material dessa mesh. Meshes carregadas depois não
substituem esse material. Em um projeto composto somente por primitivas, o
material padrão do editor é usado até ser alterado pelo usuário.

## Adicionar primitiva

O worktree Adicionar primitiva permite escolher se a forma será adicionada como
frame ou subset. O modo padrão é subset.

As formas disponíveis no seletor são:

- cubo;
- esfera;
- cilindro;
- cone;
- pirâmide;
- plano;
- toro;
- meia esfera/calota;
- cápsula;
- tronco de cone;
- tubo.

Os parâmetros incluem dimensões, raios, segmentos, anéis, lados, tampas,
chanfro e arredondamento quando aplicável. Os campos possuem largura fixa.
O editor mostra a estimativa de vértices e triângulos e valida o limite de
vértices do formato.

O cubo, cilindro, tronco de cone e tubo possuem chanfro com opção de perfil
externo ou interno. O plano possui os modos retângulo e círculo. O retângulo
aceita segmentos X/Y; o círculo aceita segmentos radiais.

Com `Preview only`, a primitiva aparece diretamente na viewport sem pertencer
ao projeto. Ela é reconstruída somente quando seus parâmetros mudam e é
descartada ao fechar o worktree ou confirmar/cancelar a criação.

O plano possui recursos adicionais disponíveis na prévia:

- `Editar pontos`;
- `Extrusão`;
- `Revolução`.

## Extrusão e revolução do plano

Extrusão e revolução são operações do plano, não entradas independentes do
seletor principal de formas.

### Extrusão

A extrusão usa o perfil do plano e um ponto final XYZ editável na GUI ou por
gizmo. A linha da extrusão parte da origem do plano. A escala da seção final
funciona assim:

- `0`: os pontos finais convergem no endpoint;
- `1`: a proporção do plano é preservada;
- maior que `1`: a seção final se abre.

O plano possui tampas e UVs para as faces e paredes geradas.

### Revolução

A revolução usa dois pontos do perfil no plano XY, editáveis na GUI e por gizmos.
O usuário informa o ângulo de 0 a 360 graus e a quantidade de segmentos.

A geometria trata as faces internas e externas, as tampas e as faces do corte
quando o ângulo é menor que 360 graus. A contagem de vértices e triângulos é
atualizada junto com a reconstrução da prévia.

## Worktree Fronteiras

O worktree Fronteiras mostra as fronteiras físicas da mesh, usadas para auxiliar
verificações de frustum. As formas são desenhadas na viewport enquanto o
worktree está aberto.

As fronteiras da primeira mesh importada são carregadas para o projeto. Meshes
completas adicionadas depois mantêm suas fronteiras por grupo de importação;
subsets isolados não copiam a física global da fonte.

As alterações de fronteira ficam no projeto e são gravadas no MSH somente por
`Atualizar binário`.

## Worktree Capture

O worktree Capture separa faces triangulares de um subset da mesh base. Os
volumes disponíveis são:

- cubo;
- esfera;
- cilindro alinhado ao eixo Z.

O volume possui faces translúcidas, linhas sem `alwaysOnTop` e um gizmo de
movimento com `alwaysOnTop`, cujo tamanho acompanha o volume. Largura, altura e
profundidade não podem ser menores ou iguais a zero.

O usuário pode usar captura manual ou `AutoCapture`. A captura manual permite
selecionar por centro da face, face inteira, qualquer vértice ou interseção.
O resultado informa faces e vértices e mostra os triângulos capturados em
wireframe ciano.

`AutoCapture` analisa ilhas de conectividade e usa métricas da mesh, como
diagonal, aresta típica e menor aresta, para sugerir valores de tolerância.

As capturas são persistidas como receitas no projeto e só são consolidadas no
MSH durante `Atualizar binário`.

Capturas com pesos esqueléticos são suportadas quando a captura ocorre no frame
canônico suportado pelo asset. Os pesos são remapeados para os subsets
resultantes e restaurados por lote.

As seguintes capturas são bloqueadas com mensagem na GUI e no terminal:

- meshes faciais, porque os alvos faciais dependem da topologia original;
- meshes articuladas, porque partes e tracks exigem remapeamento específico;
- subsets importados e primitivas, pois ainda não possuem uma fonte de captura
  compatível no projeto.

## Importação e compatibilidade de skinning

`Adicionar mesh` cria uma nova instância completa, mesmo quando a mesma origem
já foi adicionada anteriormente.

`Adicionar subset` usa o frame e o subset selecionados como origem. O editor
valida a existência do subset. Se a mesh de origem não possuir o frame
selecionado, o frame 1 é usado como origem, enquanto o frame selecionado no
projeto continua sendo o destino.

Ao atualizar o binário, subsets externos com skinning podem exigir resolução.
O editor oferece os modos de compatibilidade disponíveis:

- exigir esqueleto e pesos compatíveis;
- anexar os vértices a um osso de destino;
- importar sem skinning.

Quando a escolha não é compatível com a origem, a atualização é interrompida
sem substituir o projeto atual.

## Atualizar binário

`Atualizar binário` materializa o estado do projeto em um novo MSH. A operação:

1. valida as instâncias e as fontes reais;
2. aplica a ordem desejada dos subsets;
3. omite instâncias removidas;
4. incorpora meshes, subsets e primitivas ativos;
5. aplica transformações e inversões;
6. aplica operações de merge enfileiradas;
7. aplica normais, UVs, texturas e material;
8. grava as fronteiras persistidas;
9. preserva os dados de skinning suportados pelo asset base;
10. recria as instâncias de preview a partir do MSH atualizado.

Salvar o projeto não atualiza o MSH. O caminho e o nome sugeridos para o MSH
seguem o nome base da fonte, com o sufixo `-updated.msh`, ou o tipo da
primitiva quando o projeto não possui uma mesh fonte.

## Limitações atuais

- Não há retrocompatibilidade com projetos anteriores ao schema 7.
- A captura não remapeia alvos faciais nem partes articuladas.
- A captura não opera sobre primitivas ou subsets importados.
- A edição direta de pontos está disponível para planos em prévia; não há
  edição genérica de vértices, arestas ou faces da mesh.
- O MeshDebug mantém seus fluxos de inspeção e Bulk Window, mas não oferece os
  worktrees individuais Transform e Normals removidos durante a migração.
- Material e operações em lote continuam disponíveis no MeshDebug.
- O editor depende de Lua e ImGui.

## Referências de implementação

- Entrada: `editor/mesh_frame_editor.lua`;
- modelo: `editor/mesh_frame_model.lua`;
- geração de primitivas: `editor/mesh_frame_primitives.lua`;
- captura: `editor/mesh_frame_capture.lua`;
- binding de preview: `src/lua-wrap/render-table/mesh-debug-lua.cpp`;
- documentação geral da API Lua: [`docs/lua-api.md`](lua-api.md);
- inventário de editores: [`docs/editors.md`](editors.md).
