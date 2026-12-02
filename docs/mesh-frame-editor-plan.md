# Plano: Mesh Frame Editor

## 1. Objetivo

Criar um editor orientado à autoria de uma única mesh, com foco em edição de
frames, subsets, geometria, UVs, normais e transformação direta na viewport.
O editor deverá permitir começar de uma mesh existente, criar uma mesh nova a
partir de primitivas ou combinar as duas abordagens.

O MeshDebug continuará sendo a ferramenta de inspeção e processamento de várias
meshes. A janela **Bulk Window / Apply All** permanece nele, incluindo as
operações em lote de transformação, frame, UV, material, shader, física e
normais.

Este documento é o plano de discovery e implementação do editor. As fases
concluídas abaixo refletem o estado atual do código e dos testes.

## 2. Problema e resultado esperado

Hoje o MeshDebug concentra duas experiências diferentes:

1. inspeção e processamento de muitos arquivos;
2. autoria detalhada de uma mesh, distribuída em worktrees como
   **Transform**, **Frame** e **Normals**.

A segunda experiência precisa de seleção, histórico, gizmos, criação de
geometria e manipulação direta na viewport. O resultado esperado é um editor
mais fluido, no qual uma alteração visual seja atualizada imediatamente em
memória e só seja persistida quando o usuário escolher salvar ou exportar.

## 3. Decisões de escopo

### Decisões confirmadas

- O novo editor trabalha principalmente com uma mesh selecionada.
- O MeshDebug mantém o processamento em lote pela Bulk Window.
- Os worktrees individuais de Transform, Frame e Normal migram para o novo
  editor.
- O novo editor terá criação de primitivas 3D e geração de UVs.
- O novo editor poderá carregar uma mesh base, criar uma mesh própria ou
  adicionar geometria como frame/subset.
- A mesh base autoritativa continuará em `meshDebug`; a viewport usará uma
  instância estática `mesh:new('3d')` por frame/subset.
- `Apply Transform` confirmará transformações no projeto; `Atualizar binário`
  será responsável por materializá-las no MSH final.
- Subsets removidos permanecerão no projeto como instâncias marcadas com
  `removed = true` e poderão ser restaurados antes da atualização do binário;
  `visible` continua sendo um estado independente de renderização.
- O editor terá projetos com criar, carregar, salvar, desfazer e refazer.
- A viewport permitirá transformação e rotação diretamente sobre a mesh.
- A disposição visual seguirá o MeshDebug: operações à esquerda, câmera no
  canto superior direito e luz no canto inferior direito.

### Propostas para validação durante a implementação

- Nome de trabalho: **Mesh Frame Editor**.
- Atalho: `mesh_frame_editor`.
- Extensão de projeto: `*.mfmesh` ou `*.meshproj`; a extensão final deve ser
  decidida antes da implementação da persistência.
- O projeto deve armazenar uma representação editável própria, e não apenas um
  caminho para um MSH e uma sequência de comandos. Isso torna o projeto
  reabrível mesmo depois que o arquivo de origem mudar.
- O MSH continua sendo o formato de exportação/runtime; o projeto é o formato
  de autoria.

## 4. Limite entre os editores

| Responsabilidade | Mesh Frame Editor | MeshDebug |
|---|---:|---:|
| Editar uma mesh/frame/subset | Sim | Não como fluxo principal após a migração |
| Criar primitivas, revolução e extrusão | Sim | Não |
| Gizmo e arraste direto na viewport | Sim | Apenas compatibilidade durante a transição |
| Editar normais de uma mesh | Sim | Não como worktree individual |
| Importar frame/subset para uma mesh | Sim | Manter somente o que for necessário ao fluxo em lote/diagnóstico |
| Carregar pasta com muitas meshes | Não | Sim |
| Apply All / Bulk Window | Não | Sim, sem redução de capacidade |
| Diagnóstico, auditoria e simplificação em lote | Não | Sim |
| Exportar MSH | Sim, para a mesh do projeto | Sim, para operações existentes |

A migração não deve apagar as APIs compartilhadas. Módulos como
`mesh_debug_transform.lua` e `mesh_debug_normals.lua` podem ser reutilizados
como lógica de domínio, mas a UI do novo editor deve ser independente da árvore
de worktrees do MeshDebug.

## 5. Layout e experiência de uso

### Layout base

- Painel esquerdo: menu de operações, projeto, frames, subsets, propriedades,
  primitivas, UV, transformação, normais, revolução e extrusão.
- Área central: viewport 3D principal, com wireframe opcional, eixos, seleção,
  origem/pivô e feedback de operação.
- Canto superior direito: janela de câmera.
- Canto inferior direito: janela de luz.
- A câmera e a luz devem seguir os controles e a linguagem visual já usados no
  MeshDebug.

### Seleção e interação direta

O fluxo principal deve ser:

1. passar o mouse sobre a viewport;
2. detectar mesh, frame, subset ou componente selecionável;
3. destacar o alvo sob o cursor;
4. clicar para selecionar;
5. arrastar para mover, rotacionar ou usar o gizmo ativo;
6. atualizar a prévia em memória durante o gesto;
7. confirmar uma única operação no mouse-up, gerando um único passo de Undo.

O editor deve distinguir claramente:

- seleção da mesh inteira;
- seleção de um frame;
- seleção de um subset;
- seleção de uma primitiva ou perfil em edição;
- seleção de vértices, quando o modo de normais ou edição de geometria exigir.

### Picking e feedback visual do subset

O picking inicial deve usar o AABB real de cada subset. Os limites `min/max` são
calculados percorrendo os vértices de cada frame/subset durante o carregamento da
mesh ou depois de uma alteração que reconstrua a prévia. O resultado fica em
cache; o loop de renderização não deve recalcular vértices, índices ou triângulos.

Quando mais de um AABB for atingido, o subset com menor distância no raio da
câmera vence, mas somente quando o escopo for `Frame atual + Subset atual`.
O feedback visual não deve transformar a mesh em wireframe:

- `Frame atual + Subset atual`: subset sob o cursor em cubo amarelo e subset
  selecionado em cubo ciano, ambos com faces translúcidas;
- `Frame atual + Todos os subsets`: picking de subset desativado e o cubo ciano
  representa o AABB combinado do frame atual;
- `Todos os frames + Todos os subsets`: picking de subset desativado e o cubo
  ciano representa apenas o frame atualmente visualizado como contexto;
- sem alvo sob o cursor: o cubo amarelo fica oculto;
- a mesh original continua sendo renderizada com seus materiais e texturas.

Quando uma transformação em prévia alterar o volume aparente, o cubo de feedback
deve recalcular o AABB a partir das oito pontas do volume original transformado.
Esse recálculo ocorre somente quando a seleção ou a transformação muda, nunca a
cada frame ocioso.

Enquanto houver uma transformação pendente e ainda não houver uma prévia
texturizada por subset, os combos de seleção ficam travados. No caso de subset,
o alvo permanece no subset atual; o gizmo e a câmera continuam operáveis, mas o
clique em outro local não pode trocar o subset até que a operação seja aplicada
ou cancelada. Isso evita que o picking use uma posição diferente da geometria
efetivamente renderizada.

### Contexto de seleção e escopo da operação

A seleção deve ficar no topo do painel esquerdo, antes dos worktrees, e deve
separar o que está sendo visualizado do escopo que receberá a operação:

- `Frame visualizado`: frame mostrado na viewport;
- `Subset visualizado`: subset destacado na viewport apenas quando o escopo
  permitir edição de um subset;
- `Frames da operação`: frame atual ou todos os frames;
- `Subsets da operação`: subset atual ou todos os subsets do frame selecionado.

O worktree `Frame` deve aparecer logo depois de `Transform` e apresentar uma
tabela única com frame, subset, visibilidade e ações. A tabela não diferencia
subsets importados dos subsets da mesh base. O hover de uma linha deve destacar
temporariamente o AABB do frame/subset correspondente na viewport, sem alterar
a seleção atual. O worktree `Frame` é exclusivo; enquanto estiver aberto, os
gizmos de transformação permanecem ocultos.

As combinações permitidas inicialmente são:

| Frames da operação | Subsets da operação | Resultado |
|---|---|---|
| Frame atual | Subset atual | Edita um subset de um frame |
| Frame atual | Todos os subsets | Edita todos os subsets do frame atual |
| Todos os frames | Todos os subsets | Edita todos os frames e subsets |

`Todos os frames` com um subset específico não deve ser permitido no primeiro
momento. O índice de subset pode não representar o mesmo elemento em todos os
frames, especialmente em meshes animadas.

Quando `Frames da operação` estiver em `Todos os frames`, o pivô global deve ser
calculado a partir dos bounds combinados do frame atualmente visualizado. A
mesma transformação deve então ser aplicada aos centros de todos os subsets de
todos os frames, mantendo as posições relativas entre eles. As rotações e
escalas individuais de cada subset devem ser preservadas e receber apenas o
delta angular ou de escala da operação global. Assim, uma rotação no eixo Y
produz o mesmo resultado esperado no MeshDebug: o conjunto inteiro orbita em
torno do frame atual, sem girar cada subset isoladamente em torno do próprio
centro.

Quando apenas o frame atual estiver selecionado, o comportamento continua
usando o centro combinado dos subsets desse frame como pivô da operação local.

A prévia, o AABB, o picking e as linhas de normais devem usar a mesma ordem de
transformação do renderizador: escala, rotacao em Z, rotacao em Y e rotacao em
X. Isso evita que uma instância com rotações combinadas apareça em um ponto
enquanto seu gizmo, bounds ou normais apareçam em outro.

O frame visualizado é apenas o contexto de prévia; ele não altera sozinho o
escopo da operação. Uma operação aplicada a vários frames deve entrar no
histórico como uma única ação de Undo/Redo.

`Adicionar primitiva` deve respeitar a seleção atual, mas não deve criar
primitivas em todos os frames por acidente. A criação em múltiplos frames deve
ser uma ação explícita futura.

Operações incompletas devem poder ser canceladas com Escape. Um arraste
cancelado não entra no histórico.

### Atualização sem salvamento intermediário

O estado editável deve viver em memória. A viewport não deve depender de o
usuário salvar um MSH temporário para continuar trabalhando.

Durante a implementação deve ser feito um spike para substituir o fluxo atual
de preview baseado em salvar um arquivo temporário e recarregá-lo. Se o backend
de render ainda exigir um caminho, esse arquivo poderá existir como cache
interno, invisível ao usuário e recriado somente quando a geometria mudar; ele
não será o mecanismo de persistência, nem interromperá o fluxo de edição.

O preview principal do novo editor seguirá outro modelo: cada frame/subset terá
uma instância renderizável independente. A transformação durante o arraste
será aplicada à instância Lua com `setPos`, `setAngle` e `setScale`, sem editar
vértices a cada movimento.

## 6. Projetos, histórico e persistência

### Menu File

- New Project / Criar projeto.
- Open Project / Carregar projeto.
- Save / Salvar.
- Save As / Salvar como.
- Import Mesh / Carregar mesh base.
- Export MSH / Exportar MSH.
- Close Project / Fechar projeto.

Ao criar um projeto, a cena começa vazia e oferece ações de adicionar
primitiva, revolução, extrusão ou importação de uma mesh existente.

### Modelo de projeto

O projeto deve conter, no mínimo:

- versão do schema;
- nome e caminho do projeto;
- caminhos relativos das texturas;
- mesh editável, com frames e subsets na ordem apresentada;
- posição, rotação, escala e pivô por objeto quando aplicável;
- materiais e texturas primárias/extras;
- UVs, normais e modo de desenho/culling;
- configurações de câmera, luz e viewport que sejam consideradas parte do
  trabalho;
- histórico somente em memória, sem serializar a pilha inteira de Undo/Redo.

O carregamento deve validar o schema e rejeitar projetos incompletos sem
substituir o projeto atual. Durante este branch nao existe retrocompatibilidade
nem migracao de projetos antigos.

### Instâncias renderizáveis por frame/subset

Ao carregar uma mesh base, o editor deve criar uma instância Lua de mesh para
cada combinação `frame/subset` do asset. Todas as instâncias podem existir em
memória, mas somente o frame visualizado precisa ficar habilitado para
renderização, salvo quando o editor estiver em um modo explícito de prévia de
animação.

Cada instância deve manter, no mínimo:

- origem (`frame` e `subset` do asset base, ou origem de uma importação externa);
- estados independentes `visible` e `removed`, sem remover imediatamente a
  entrada do projeto;
- posição, rotação, escala e pivô da edição;
- referência ao objeto `mesh:new('3d')` usado somente para a prévia;
- textura, UV, normais, índices e material necessários para desenhar o subset.

As instâncias de preview são representações estáticas. Elas não carregam
animações esqueléticas, articuladas ou faciais. Esses dados continuam somente
no asset autoritativo mantido pelo `meshDebug` e serão preservados na geração do
MSH final.

Não será necessário um identificador estável exposto ao usuário para cada
subset. Subsets da mesh base são referenciados por `frame/subset` enquanto o
binário base não for atualizado; entradas importadas mantêm sua origem e sua
posição na lista do projeto. O projeto deve, entretanto, validar que a mesh
base carregada ainda corresponde à origem esperada antes de reaplicar essas
referências.

### Preview de um frame/subset

`meshDebug:loadMeshPreview` deve aceitar índices opcionais:

```lua
meshDebug:loadMeshPreview(mesh, path, index_frame, index_subset)
```

- sem os dois índices: mantém o comportamento atual e carrega a mesh inteira;
- com os dois índices: carrega somente o frame/subset solicitado como uma
  representação estática de preview;
- os índices seguem a convenção Lua 1-based;
- `path == nil` continua liberando o preview atual;
- o preview específico deve preservar geometria, UV, normais, índices,
  textura e material, mas não deve carregar os dados de animação do asset.

Essa extensão deve ser implementada na ponte editor-only de
`src/lua-wrap/render-table/mesh-debug-lua.cpp` e no acesso interno de preview.
O carregamento específico deve ocorrer em memória ou em um recurso privado de
preview; não deve gerar um MSH temporário para cada arraste.

### Remoção e restauração de subsets

Remover um subset no projeto não altera imediatamente o binário base:

- a entrada permanece na lista do projeto;
- sua instância fica `removed = true` e deixa de ser renderizada;
- ela deixa de aparecer na viewport;
- a linha mostra o botão `+` em vermelho para restauração;
- restaurar reativa a mesma instância e preserva sua transformação anterior.

Subsets importados externamente seguem a mesma regra de edição e Undo/Redo,
mas sua origem deve ser mantida no projeto para que possam ser reconstruídos.

### Atualizar binário

O botão `Atualizar binário` ficará no início do painel, antes dos worktrees. Ele
é a operação que materializa o projeto em um novo asset:

1. cria ou atualiza um `meshDebug` autoritativo;
2. percorre os frames e subsets ativos do projeto;
3. aplica posição, rotação, escala e inversão dos eixos na geometria
   correspondente;
4. omite subsets marcados como removidos;
5. inclui subsets importados ou criados no projeto;
6. preserva animações esqueléticas, articuladas e faciais do asset base;
7. salva o novo MSH;
8. recria a lista de previews por frame/subset a partir do novo binário.

Salvar o projeto não atualiza o binário. Atualizar o binário estabelece uma nova
base; portanto, um subset removido antes dessa operação só poderá ser restaurado
depois se o binário original tiver sido preservado ou se o usuário utilizar
Undo/backup do projeto.

No novo modelo, `Apply Transform` confirma a transformação da instância no
projeto. O bake definitivo dos vértices ocorre somente em `Atualizar binário`.

### Undo/Redo

Toda operação autoral deve ser transacional:

- edição numérica confirmada: um passo;
- arraste completo: um passo;
- criação de primitiva: um passo;
- importação de frame/subset: um passo;
- edição de vários vértices/normais por uma ação: um passo;
- preview durante o arraste: não cria passos intermediários.

O padrão de histórico do Image Mesh Editor, com cópia do estado anterior e
limite finito de operações, é uma boa referência. A quantidade máxima deve ser
configurável no modelo, com um valor inicial recomendado de 40 operações.

## 7. Geometria e primitivas

O painel **Add Primitive** deve oferecer:

| Forma | Controles mínimos | UV padrão |
|---|---|---|
| Cubo | largura, altura, profundidade, segmentos e bevel/chamfer | seis faces com costuras explícitas |
| Esfera | raio, segmentos, anéis, faixa angular | longitude/latitude com seam duplicado |
| Meia esfera / calota | raio, ângulo inicial/final, segmentos e anéis | mesma parametrização da esfera, limitada à faixa |
| Cilindro | raio, altura, segmentos, tampas e orientação | faixa lateral cilíndrica + UV planar nas tampas |
| Cone | raio, altura, segmentos, tampa e orientação | faixa lateral com tratamento do ápice + tampa planar |
| Pirâmide | número de lados, largura/raio, altura e tampas | projeção por face ou planificação configurável |
| Plano | largura, altura, orientação e subdivisões | projeção planar, com flip e rotação |
| Toro | raio maior, raio menor, segmentos maior/menor e arco opcional | dois ciclos paramétricos, U/V normalizados |

Regras comuns:

- UVs devem ser finitas, previsíveis e, por padrão, ficar em `[0, 1]`.
- Costuras de UV não podem compartilhar vértices quando isso produziria
  interpolação incorreta.
- Polos de esfera e calota devem evitar triângulos degenerados sempre que a
  parametrização escolhida permitir.
- Normais devem ser geradas de forma coerente com a intenção da forma:
  suavizadas em superfícies curvas e separadas em quinas/tampas quando
  necessário.
- A geração deve respeitar o limite de vértices por frame do MSH e informar o
  custo de vértices e triângulos antes de confirmar cada primitiva suportada.
- Cada primitiva deve poder ser criada diretamente como novo frame/subset ou
  como objeto intermediário que depois será aplicado ao projeto.

### Bevel/chamfer e referência do Image Mesh Editor

O Image Mesh Editor deve ser usado como referência para:

- perfil de chanfro e cantos arredondados;
- separação entre frente, costas e laterais;
- mapeamento UV consistente nas faixas laterais;
- preservação de normais e costuras nos limites.

Isso não significa importar a semântica de regiões e mapas de altura para o
novo editor. A primeira entrega deve priorizar:

- bevel de cubo, com largura, bordas frente/topo, verso/base, quinas laterais,
  arredondamento e de 2 a 8 segmentos de curva;
- perfil de borda de plano, caso o plano seja convertido em uma superfície com
  espessura;
- UVs de frente, costas e laterais sem sobreposição acidental.

Bevels arbitrários por seleção de arestas podem ficar para uma fase posterior,
depois que o modelo de topologia estiver validado.

## 8. Revolução e extrusão

### Revolução

O usuário cria ou edita um plano no modo `Editar pontos`, habilita `Revolução`
e manipula uma linha no próprio plano XY. Os dois extremos da linha ficam
disponíveis na GUI e na viewport; a distância entre a linha e a borda do plano
define o raio da revolução. O usuário escolhe:

- os pontos inicial e final do eixo no plano;
- o ângulo de 0 a 360 graus;
- a quantidade de segmentos da revolução;
- o modo de UV.

O mapeamento usa `U` ao redor do eixo e `V` herdado da posição do plano. A
costura angular é duplicada. Uma linha degenerada deve ser substituida por um
eixo padrao e reportada antes de substituir a geometria.

### Extrusão

A primeira versão deve suportar extrusão do plano atual ao longo do vetor que
parte da origem e termina no ponto final 3D escolhido pelo usuário:

- ponto final X/Y/Z editável na GUI e por gizmo;
- escala da secao final: `0` colapsa todos os pontos no endpoint, `1` preserva
  a proporcao e valores maiores que `1` abrem a extrusao;
- tampas da frente e do fim;
- UV planar nas tampas e UV longitudinal nas paredes.

Extrusão ao longo de uma curva, sweep com perfil secundário e operações
booleanas ficam fora do MVP, mas o modelo deve não impedir essa evolução.

## 9. Worktrees migrados do MeshDebug

### Transformação

Migrar para o novo editor:

- translação, rotação, escala e centralização;
- ação `Centralizar selecao` no modo de posição, usando o centro do AABB
  atualmente selecionado e mantendo a confirmação pendente em `Apply Transform`;
- modos de centralização `XYZ` (origem absoluta) e `Acima do eixo X` (base do
  AABB em `Y=0`, com X e Z centralizados);
- escala exata por largura, altura ou profundidade, com opção de manter a
  proporção e aplicação como transformação pendente;
- escala por proporção e por dimensões exatas;
- inversão por eixo, com aplicação independente em X/Y/Z e correção do winding
  quando a reflexão troca a orientação das faces; **concluído neste milestone**;
- seleção de frame/subset como alvo;
- gizmo moderno na viewport;
- pivô calculado pelo centro do subset ou pelos bounds combinados do frame;
- pivô próprio para cada frame em operações aplicadas a todos os frames;
- arraste de subset diretamente na cena;
- preview antes de aplicar;
- validações para meshes articuladas/esqueléticas.

O novo editor deve substituir o fluxo limitado de Transform por uma experiência
orientada à viewport. A lógica matemática existente pode ser reaproveitada e
testada separadamente.

### Frame

Migrar o fluxo autoral do worktree Frame:

- listar frames e subsets com contagem de vértices/índices;
- adicionar e remover frame;
- adicionar e remover subset;
- reordenar subsets;
- mesclar subsets compatíveis;
- selecionar dois ou mais subsets na tabela somente quando pertencem ao mesmo
  frame;
- manter a mesclagem como estado do projeto, sem alterar a preview, e
  consolidá-la somente no `Update Binary`;
- importar frame de outra mesh;
- importar subset de outra mesh;
- escolher entre importação compatível, rígida ou sem skinning quando aplicável;
- selecionar o frame/subset que recebe uma primitiva criada;
- confirmar ou cancelar operações pendentes.

Filtros de preview e operações estritamente diagnósticas do MeshDebug devem ser
avaliados separadamente; não devem ser carregados para o novo editor apenas por
estarem próximos do worktree Frame.

### Normais

Migrar o fluxo individual de normais:

- visualizar normais e seu estado;
- editar componentes de uma normal quando necessário;
- inverter normais;
- recalcular por método selecionado;
- aplicar a um vértice, subset ou frame conforme o contexto;
- revisar a prévia antes de confirmar quando a operação for destrutiva;
- invalidar/atualizar wireframe, tangentes e materiais dependentes.

As operações de normais para todas as meshes continuam na Bulk Window do
MeshDebug.

Primeira entrega do worktree `Normals`: mostra `Has normals`, permite adicionar
ou remover normais, edita a tabela por paginas de 100 vertices e oferece
`Flip`/`Apply method` para o subset selecionado, para todos os subsets do frame
ou para todos os frames. As acoes em lote percorrem todos os vertices do alvo;
a pagina visivel e apenas uma forma de limitar o custo da GUI. O alvo e a
composicao logica do projeto: subsets importados e frames adicionados nao sao
separados da mesh base nas operacoes de frame/all frames. As normais sao
visualizadas na viewport com segmentos sobre os vertices/faces, seguindo as
transformacoes da instancia.

## 10. Carregar, combinar e exportar mesh

### Mesh base

Ao carregar um MSH, o editor deve:

1. manter o asset autoritativo em `meshDebug`;
2. criar uma instância de preview para cada frame/subset;
3. preservar materiais, texturas, UVs, normais e índices das instâncias;
4. manter animações e metadados especiais somente no asset autoritativo;
5. selecionar um frame/subset inicial de forma previsível;
6. ajustar a câmera aos bounds da mesh;
7. indicar claramente alterações não salvas.

### Adicionar como frame ou subset

Ao adicionar um subset, o frame selecionado no projeto e sempre o destino.
O frame/subset selecionado tambem e usado como origem quando existir no arquivo
escolhido; se o arquivo nao possuir esse frame, a origem cai para o frame 1,
mantendo o subset selecionado e validando seu alcance. Assim, um arquivo com
apenas frame 1 pode ser anexado ao frame 2 do projeto sem confundir frame de
destino com frame de origem.

A primeira fatia implementada adiciona meshes completas e subsets externos como
instancias de projeto. Cada entrada de `instances` deve persistir sua propria
origem (`path`, `frame` e `subset`), separada do destino (`destination`):

```lua
instances = {
    {
        destination = {frame = 1, subset = 1},
        origin = {path = '/assets/ChompBot.msh', frame = 1, subset = 1, group = 'base'},
    },
    {
        destination = {frame = 1, subset = 7},
        origin = {path = '/assets/ChompBot.msh', frame = 1, subset = 3, group = 'subset:1'},
    },
}
```

O campo `kind` nao faz parte do formato do editor. A origem especifica do subset
e o grupo opcional determinam qual geometria deve ser carregada. O preview usa
`loadMeshPreview` diretamente no arquivo de origem. A mesh-base
persiste sua origem como grupo `base`. `Adicionar mesh` cria um novo grupo de
frames, permitindo adicionar a mesma mesh mais de uma vez. `Adicionar subset`
usa o frame e o subset atualmente selecionados e valida esses indices no arquivo
escolhido.

Dentro de `destination`, o campo `subset` pode ser um numero (ordem sem
alteracao) ou uma tabela `{ index = N, desired_order = M }`. `index`
e a identidade estavel da instancia usada pelo preview, picking, gizmo e
transformacoes. `desired_order` e somente a ordem solicitada pelo usuario para
a persistencia no MSH; reordenar na tabela nao altera a geometria renderizada
nem troca a identidade do subset. A posicao fisica no binario e calculada
apenas no `Update Binary`.

Na tabela do worktree `Frame`, a coluna `Frame` e um combo com todos os frames
possiveis do projeto. Alterar esse combo move a instancia selecionada para o
frame de destino e a coloca sempre no final da ordem desse frame, atualizando
`destination.frame` e `destination.subset.desired_order`. A origem
(`origin.frame` e `origin.subset`) nao e alterada: ela continua apontando para
a geometria que deve ser carregada no preview. A mudanca e persistida no
`.mfmesh` e o preview passa a exibir a instancia somente quando o frame de
destino estiver sendo visualizado. O frame de origem deixa de recriar
automaticamente essa instancia base durante a sincronizacao do projeto.

O schema `mini-mbm-mesh-frame` esta na versao 7 e e estrito durante este branch
de desenvolvimento. Nao ha
retrocompatibilidade com projetos anteriores: arquivos com outra versao ou
com `instance.frame`/`instance.subset` no lugar de `instance.destination` devem
ser rejeitados. Para os testes, crie um projeto novo e adicione novamente as
meshes, frames e subsets necessarios.

`project.sourcePath` e `origin.path` devem sempre apontar para arquivos MSH
reais escolhidos pelo usuario. Arquivos `_mesh_frame_preview.msh` em `/tmp`
sao apenas previews internos e nunca podem ser persistidos no projeto.

Visibilidade e remocao sao estados independentes da instancia. `visible` controla
somente a exibicao no editor; `removed` controla o estado logico de remocao, o
botao `X`/`+` e a omissao durante o `Update Binary`. Assim, desmarcar `Visible`
nao transforma `X` em `+`, e uma instancia removida pode continuar registrada no
projeto para ser restaurada.

Uma instancia com `removed = true` nao pode permanecer como alvo ativo de
transformacao. Ao remover o subset selecionado, o editor escolhe outro subset
ativo do mesmo frame; se nao houver um, o gizmo e as operacoes de transformacao
ficam sem alvo.

Quando dois ou mais subsets do mesmo frame sao marcados na tabela e a acao
`Merge selected subsets` e confirmada, cada instancia recebe um `mergeGroup`
numerico. Esse campo representa uma operacao pendente do projeto: nao altera a
preview, nao troca a ordem logica das instancias e nao deve ser aplicado a
subsets de frames diferentes. No `Update Binary`, o editor converte cada grupo
em uma chamada `mergeSubsets(frame, subsets)` usando a ordem atual do projeto.
Depois que o binario e reconstruido, o projeto e recarregado a partir do novo
MSH e os grupos pendentes deixam de existir.

As selecoes dos checkboxes sao apenas temporarias para montar uma nova acao.
Depois que o merge e confirmado, ele aparece na lista `Acoes enfileiradas` e
continua persistido mesmo que os checkboxes sejam desmarcados ou o projeto
seja reaberto. Cada entrada pode ser removida individualmente antes do
`Update Binary`.

Subsets que possuem `Articulated Parts` nao podem ser mesclados. O editor
valida essa condicao no momento do enfileiramento e novamente antes de chamar
`mergeSubsets`, evitando gerar um MSH invalido por duas partes articuladas
ocuparem o mesmo subset resultante.

Ao consolidar um subset externo com pesos esqueléticos incompatíveis, o
`Update Binary` interrompe a gravação e abre a janela de resolução. Ela oferece
três caminhos explícitos: exigir esqueleto/pesos compatíveis, anexar todos os
vertices a um osso canonico do destino ou importar sem skinning. A escolha é
registrada na instancia e o binario só é refeito depois da confirmação.

### Primeiro milestone de UV

O worktree `UV` edita o subset atual e pode aplicar a mesma configuracao ao
frame atual ou a todos os frames. A configuracao e persistida por instancia de
destino em `project.uv.edits["frame:subset"]`, sem alterar a origem da mesh.
Os modos iniciais sao manter UV existente, planar XY, cilindrico no eixo Y,
esferico e toroidal. Escala, deslocamento, rotacao em graus e inversao de U/V
sao aplicados em uma acao explicita quando o modo de autoria normal esta ativo;
a previsualizacao em tempo real e descrita abaixo.

O worktree tambem oferece `Preview only`. Enquanto ativo, somente o subset
selecionado do frame atual fica visivel e um pixel shader inline transforma as
UVs atuais em tempo real com escala, deslocamento, rotacao e inversao. Essas
alteracoes sao uniforms do objeto `mesh:new('3d')` ja usado pela viewport; elas
nao geram um novo MSH em `/tmp`, nao entram no historico e sao descartadas ao
fechar o worktree. Os modos de projecao (planar, cilindrico, esferico e
toroidal) continuam sendo aplicados pela acao `Apply`, pois alteram os dados de
UV da mesh.

As UVs editadas sao aplicadas tanto a meshes-base quanto a subsets importados e
primitivas. O `Update Binary` aplica as mesmas edicoes antes de salvar o MSH;
nenhum arquivo de preview temporario e persistido no projeto.

### Worktree Texture

O worktree `Texture` segue a separacao por instancia do projeto. A textura
original continua sendo usada quando a instancia nao possui uma sobrescrita.
Quando o usuario escolhe um arquivo, a sobrescrita e salva em
`instance.textures` por funcao: `primary`, `normal`, `specular`, `emissive` ou
`mask`. Uma string vazia representa uma remocao explicita da textura.

As acoes podem atingir o subset atual, o frame atual ou todos os frames. A
textura e aplicada na previsualizacao da mesh base, de subsets importados e de
primitivas; o `Update Binary` tambem reaplica as sobrescritas antes da
persistencia.

### Worktree Material

O worktree `Material` segue o padrao do MeshDebug, mas aplica o material ao
projeto inteiro. Diffuse, Ambient, Specular, Emissive e Power ficam editaveis
com controles de largura fixa e somente a acao `Apply` altera a previsualizacao
e registra a operacao no historico. O valor inicial de `Specular` e
`(60/255, 60/255, 60/255, 1)`.

O material e persistido no `.mfmesh` e reaplicado tanto aos previews quanto ao
`Update Binary`, incluindo projetos compostos somente por primitivas. O MSH
exportado recebe o material global definido pelo projeto.

Quando um projeto vazio recebe sua primeira mesh MSH, Diffuse, Ambient, Specular,
Emissive e Power sao inicializados a partir do material dessa mesh. Meshes MSH
adicionadas depois nao substituem o material do projeto. Se o projeto iniciar
somente com primitivas, o material padrao do editor permanece ativo ate que o
usuario o altere no worktree `Material`.

### Worktree Fronteiras

O worktree `Fronteiras` apresenta as formas de fisica/boundaries usadas pelo asset para
delimitar a mesh e auxiliar verificacoes de frustum. As formas sao desenhadas como wireframe
na viewport enquanto o worktree esta aberto. A acao `Reset to mesh bounds` substitui as formas
atuais por um cubo baseado nos limites transformados da geometria e essa alteracao fica no
projeto ate o `Update Binary`.

As fronteiras da mesh base sao capturadas ao importar o primeiro MSH. Quando uma mesh completa
e adicionada posteriormente, suas formas sao preservadas por grupo de importacao no projeto;
subsets isolados nao copiam a fisica global da mesh de origem. O `Update Binary` combina as formas
persistidas e grava a lista final no MSH. Assim, salvar o projeto preserva a autoria das fronteiras
sem modificar o binario, enquanto atualizar o binario materializa o cubo ou as formas atuais.

### Worktree Capture

O worktree `Capture` separa faces triangulares de um subset selecionado da mesh base.
O volume de captura pode ser um cubo, uma esfera ou um cilindro alinhado ao eixo Z. O
usuario ajusta centro e tamanho, marca `Start Capture` e, ao encerrar, escolhe o
algoritmo de selecao: centro da face, face inteira, qualquer vertice ou face em
interseccao. A tabela informa faces e vertices encontrados antes de enfileirar a acao,
e um wireframe ciano sobrepoe os triangulos selecionados na viewport para tornar o
resultado verificavel visualmente.

`AutoCapture` analisa as ilhas de conectividade do subset e pode criar um subset por
ilha aceita, usando indices, posicoes de vertices ou arestas compartilhadas, com
tolerancia e minimo de faces. O editor mostra o diagonal, a aresta tipica e a menor
aresta do subset, oferecendo presets de tolerancia como fracoes da aresta tipica;
o valor tambem pode ser editado manualmente nas unidades da mesh. As faces nao
capturadas permanecem no restante da mesh.

Uma captura enfileirada e persistida como receita em `project.captures`, contendo a
fonte, frame/subset, volume e algoritmo. O projeto nao persiste o caminho de uma mesh
temporaria. Ao reabrir, o editor recarrega a fonte e reaplica as receitas em memoria;
ao salvar o projeto, o binario original continua intacto. Somente `Update Binary`
aplica as capturas ao MSH final e limpa as receitas ja consolidadas.

Nesta primeira integracao, a captura exige uma mesh fonte carregada e atua sobre
subsets da mesh base. Subsets importados e primitivas permanecem bloqueados no
worktree ate que seu mapeamento de fonte seja definido. Meshes com pesos esqueleticos
nao sao mais recusadas: durante a captura, os pesos canonicos do frame 1 sao
temporariamente destacados, remapeados para os vertices dos subsets resultantes e
restaurados por lote. O esqueleto e as animacoes permanecem intactos. Como a API de
pesos canonicos e indexada pelo frame 1, uma captura ponderada em outro frame continua
sendo rejeitada com seguranca.

Meshes com alvos faciais ou partes articuladas sao bloqueadas pelo worktree Capture.
Alvos faciais dependem da topologia e da ordem global dos vertices, enquanto partes
articuladas dependem do mapeamento entre frame, subset, part ID e tracks de animacao.
O MeshDebug tambem nao remapeia esses dados no split capture; liberar a operacao exige
uma transacao especifica para cada formato.

O usuário deve poder importar uma mesh ou selecionar outra mesh carregada e
escolher:

- adicionar como novo frame;
- adicionar os subsets em um frame existente;
- adicionar um único subset;
- copiar materiais/texturas junto;
- remapear ou manter caminhos relativos;
- usar compatibilidade estrita, rigid bone ou unskinned conforme as regras
  existentes da API.

Quando a topologia ou o contrato de skinning não permitirem a operação, o
editor deve apresentar o motivo e não alterar o projeto.

### Exportação

- `Atualizar binário`/exportação explícita para MSH v11.
- Opção para manter texturas por caminho relativo.
- Preparação/recalculo de normais e tangentes somente quando solicitado ou
  necessário para garantir um asset válido.
- Validação do limite de vértices, índices, UVs, normais e frames antes de
  escrever o arquivo.
- O export não deve limpar o estado de Undo/Redo nem substituir o projeto
  aberto.

## 11. Arquitetura de implementação proposta

O editor deve ser uma entrada Lua independente, seguindo o padrão dos demais
editores ImGui:

```text
editor/mesh_frame_editor.lua       # entry point e ciclo ImGui
editor/mesh_frame_model.lua        # estado editável, seleção e validação
editor/mesh_frame_io.lua           # criar/carregar/salvar projeto
editor/mesh_frame_history.lua      # Undo/Redo transacional
editor/mesh_frame_primitives.lua   # cubo, esfera, cilindro, cone, etc.
editor/mesh_frame_uv.lua           # projeções, seams e regras de UV
editor/mesh_frame_uv_preview.lua   # shader inline para preview realtime de UV
editor/mesh_frame_textures.lua     # sobrescritas de texturas por instancia
editor/mesh_frame_operations.lua   # extrusão, revolução, bevel e transforms
editor/mesh_frame_gizmo.lua        # gizmos por modo de transformação
editor/mesh_frame_view.lua         # câmera, picking, gizmos e viewport
editor/mesh_frame_import.lua       # mesh base, frame/subset e materiais
editor/mesh_frame_normals.lua      # leitura paginada e operações de normais
editor/mesh_frame_normal_visual.lua # linhas de normais na viewport
```

Reuso recomendado:

- `editor_utils.lua` para janelas, paths, mensagens e utilidades;
- `lang/language.lua` para localização;
- `mesh_debug_transform.lua` para matemática validada de transformação;
- `mesh_debug_transform_gizmo.lua` como ponto de partida para o gizmo;
- `mesh_debug_normals.lua` e `mesh_debug_normal_preview.lua` para políticas de
  normais e revisão;
- regras de bevel/UV do Image Mesh Editor como referência ou módulo comum,
  somente depois de separar o que é específico de imagem.

O editor deve manter o número de `local` do chunk principal baixo. Helpers de
geometria, IO e histórico devem ficar em módulos separados para evitar o limite
de 200 locais do Lua 5.4.

Toda chamada protegida deve passar pelo wrapper `dpCall`, e nenhum trabalho
caro deve ser repetido enquanto o editor estiver ocioso. Geração de geometria,
recalculo de normais, cópia de snapshots, upload de buffers e validações globais
devem ser acionados por dirty flags, alterações de entrada ou ações explícitas.

O ciclo de preview deve separar explicitamente:

- asset autoritativo `meshDebug`, que mantém a estrutura completa;
- instâncias `mesh:new('3d')`, que desenham um frame/subset estático;
- estado de projeto, que mantém transformações, remoções e importações;
- atualização do binário, que converte o estado de projeto em geometria final.

## 12. Registro no build e nos launchers

O novo editor deve ser tratado como editor oficial do engine desde a primeira
entrega funcional. Não basta criar o arquivo Lua: ele precisa ser copiado para
os artefatos de runtime, aparecer no seletor de aplicações e possuir shortcut
nas plataformas de desenvolvimento.

### CMake e shortcuts

Atualizar `src/CMakeLists.txt` para:

- incluir `mesh_frame_editor.lua` e seus módulos no staging habitual da pasta
  `editor/`;
- adicionar o alias `mesh_frame_editor` ao bloco de shortcuts Linux;
- adicionar o mesmo alias ao bloco de shortcuts macOS;
- manter o alias coerente com o nome do script, o título da aplicação e o
  argumento `--scene`;
- garantir que o alias use o mesmo tamanho de janela e as mesmas variáveis de
  `PATH_LUA_EDITOR` dos outros editores;
- atualizar mensagens/listas auxiliares de aliases quando o CMake imprimir os
  shortcuts disponíveis.

O alias de referência será equivalente a:

```sh
mini-mbm --scene <editor-path>/mesh_frame_editor.lua \
    --nosplash --name mesh_frame_editor
```

### Linux

- adicionar o editor à lista `default_applications` de
  `platform-linux/main-lua.cpp`;
- usar uma string em inglês e outra em português no padrão existente;
- verificar o alias gerado em `shortcuts.sh` e a execução direta por
  `--scene`.

### macOS

- adicionar o editor à lista `default_applications` de
  `platform-macos/main-lua.cpp`;
- manter a mesma identificação usada no alias do CMake;
- verificar a execução pelo launcher, pelo alias e pelo fluxo `main-lua-mas`
  quando aplicável.

### Windows

O caminho Windows deve cobrir as duas formas suportadas:

- no CMake/MinGW, garantir que `editor/` seja copiado para o diretório de
  runtime e que o alias/script de desenvolvimento seja gerado de maneira
  equivalente ao Linux/macOS;
- no Visual Studio, adicionar a entrada à lista `default_applications` de
  `platform-msvs/mini-mbm-dev/mini-mbm-dev.cpp`;
- garantir que o projeto `mini-mbm-dev` encontre o novo Lua script e todos os
  módulos auxiliares no diretório de execução;
- testar a execução direta com `mini-mbm-dev --scene` ou com o mecanismo de
  seleção de aplicações, conforme o modo de build.

### Android e iOS

Como os editores são Lua/ImGui, a distribuição nesses alvos deve ser uma
decisão explícita:

- se forem suportados, incluir o script e módulos no pacote de assets e
  permitir a entrada por `--scene`/cena inicial nas entradas Android e iOS;
- se forem somente editores desktop, registrar isso na documentação e não
  adicionar uma opção de launcher falsa nesses alvos.

### Strings, inventário e verificação

- adicionar as strings de nome do editor em `editor/lang/language.lua` e nos
  headers/recursos de launcher que usam `STR_PT_BR_*`;
- adicionar a entrada em `docs/editors.md` com script, atalho e cobertura;
- validar que a mesma combinação nome em inglês, nome em português, atalho e
  arquivo Lua apareça em todos os launchers;
- incluir uma verificação de build que falhe se o launcher apontar para um
  script que não esteja no pacote de runtime.

## 13. Roadmap por fases

### Fase 0 - decisões e spike de preview

- fechar nome, atalho e extensão do projeto;
- inventariar exatamente todos os controles dos worktrees Frame, Transform e
  Normal;
- estender e provar `loadMeshPreview(mesh, path, frame, subset)`; **concluído
  neste milestone**;
- provar a criação de uma instância estática por frame/subset sem carregar as
  animações do asset autoritativo; **concluído no nível da API C++/Lua**;
- definir o contrato de picking e o que é mesh/frame/subset selecionável;
- criar fixtures pequenas para cada primitiva e cada UV seam.

### Fase 1 - casca do editor e projeto

- adicionar entrada do launcher em Linux, macOS e Windows;
- adicionar o alias ao CMake e aos shortcuts gerados;
- confirmar o staging do script e dos módulos Lua em cada build suportado;
- criar layout de três áreas;
- implementar New/Open/Save/Save As;
- criar modelo de projeto, validação e paths relativos;
- implementar Undo/Redo;
- carregar uma mesh base e criar suas instâncias por frame/subset; **concluído
  neste milestone**, com uma instância Lua estática por par e estado persistido
  no projeto.

### Fase 2 - viewport e transformação

- câmera orbit/pan/zoom e fit bounds;
- seleção por hover/click;
- gizmo de translação/rotação/escala;
- transformação independente das instâncias de mesh por frame/subset;
- inversão independente dos vértices em X/Y/Z, com reparo de faces para uma
  quantidade ímpar de eixos;
- commit no mouse-up, cancelamento por Escape e histórico;
- cubos translúcidos e destaque do alvo.

### Fase 3 - frames, subsets e importação

- lista de frames/subsets;
- adicionar/remover/reordenar/mesclar;
- reordenação de subset no projeto com histórico e aplicação equivalente no
  `Update Binary`; **concluído neste milestone**;
- importar frame/subset;
- restaurar subset removido enquanto o binário base não for atualizado;
- atualizar o binário e reconstruir as instâncias de preview;
- preservar materiais, UVs e skinning compatível;
- exportar MSH de um projeto.

### Fase 4 - normais e materiais

- editor de normais; **primeira entrega concluida neste milestone**;
- flip/recompute por subset, frame e todos os frames; **concluido neste
  milestone**;
- review e visualizacao de normais;
- visualização de normais;
- atualização de tangentes e caches quando necessário;
- edição básica de texturas e slots de material.

### Fase 5 - primitivas e UVs

- plano e cubo; **primeira fatia concluida neste milestone**, com definicao
  parametrica, UVs em `[0, 1]`, normais e preview reconstruido em memoria;
- formas do plano; **incremento concluido neste milestone**, com retangulo,
  circulo por triangulacao radial, subdivisoes X/Y no retangulo e `Editar
  pontos` no preview para mover os vertices antes da criacao;
- cilindro e cone; **segunda fatia concluida neste milestone**, com raio,
  altura, segmentos, tampas opcionais, UV lateral e preview reconstruido em
  memoria;
- chanfro do cilindro; **incremento concluido neste milestone**, com chanfro
  simples ou arredondado nas bordas das tampas;
- esfera, meia esfera e calota; **terceira fatia concluida neste milestone**, com esfera parametrica, calota por faixa angular, seam UV duplicada, normais radiais e limite de vertices validado;
- pirâmide; **quarta fatia concluida neste milestone**, com base regular parametrica, UV planar na tampa, UVs laterais por face e normais planas;
- bevel/chamfer de cubo; **quinta fatia concluida neste milestone**, com largura, bordas frente/topo, verso/base, quinas laterais e arredondamento de 2 a 8 segmentos;
- toro; **terceira fatia concluida neste milestone**, com raios maior/menor,
  resolucoes independentes, UV parametrica e normais coerentes;
- capsula, tronco de cone e tubo; **quarta fatia concluida neste milestone**,
  incluindo raio interno/externo e tampas anulares opcionais no tubo;
- direcao do chanfro; **incremento concluido neste milestone**, com a opcao
  `bevelInward` compartilhada entre cubo, cilindro, tronco de cone e tubo;
  desabilitada, ela preserva o chanfro externo; habilitada, gera o perfil
  interno/concavo;
- UV mapping, seams, flips, escalas e diagnósticos de sobreposição; **concluido
  neste milestone**, incluindo preview realtime por shader e escopo alinhado à
  seleção de frames/subsets;
- borda de plano, caso o plano seja convertido em uma superfície com espessura.

Nesta primeira fatia, a definicao da primitiva e persistida dentro da instancia
do projeto. O preview MSH temporario e gerado somente durante a sessao e nunca
e usado como `origin.path`. Projetos compostos somente por primitivas ja podem
ser exportados pelo `Update Binary`; primitivas tambem podem ser combinadas com
uma mesh base e subsets importados no mesmo MSH de destino.

No MSH exportado, cada frame de destino recebe uma animacao pausada propria.
Isso mantem o frame selecionavel no MeshDebug e tambem garante que o runtime
selecione um frame valido ao carregar a mesh gerada.

O worktree tambem possui uma preview temporaria opcional. Quando `Preview only`
esta habilitado, a primitiva e renderizada diretamente na viewport sem criar uma
entrada em `instances`. O objeto temporario e reconstruido somente quando um
parametro geometrico muda, nao entra no projeto nem no historico, e e descartado
ao desabilitar o flag, confirmar a criacao ou fechar o worktree.

### Fase 6 - revolução e extrusão

- controles de operação no Plano; **primeira fatia concluida neste milestone**,
  com `Editar pontos`, `Extrusao` e `Revolucao` persistidos na definicao do
  plano;
- geração por revolução; **primeira fatia concluida neste milestone**, com
  linha XY de dois pontos, angulo, costura, UV parametrica e normais;
- extrusão planar; **primeira fatia concluida neste milestone**, com ponto final
  XYZ, tampas, UV planar/lateral e normais;
- tampas, paredes, materiais e UVs;
- validação de degeneração e limites.

### Fase 7 - migração e limpeza do MeshDebug

- retirar da UI do MeshDebug os worktrees individuais já cobertos;
- o worktree individual `Transform` fica removido do MeshDebug; a Bulk Window
  continua oferecendo transformações e aplicações para todos;
- o worktree individual `Normals` também fica removido do MeshDebug; a Bulk
  Window continua oferecendo remocao, adicao, flip e recomputacao para todos;
- manter o Bulk Window funcional e coberto por regressão;
- preservar links e mensagens de migração para o novo editor;
- atualizar inventário de editores e documentação;
- separar módulos comuns de UI específica.

## 14. Critérios de aceite

O MVP será considerado funcional quando:

- um projeto vazio puder criar, salvar, fechar e reabrir uma mesh;
- uma mesh base puder ser carregada, editada e exportada sem perda de frames,
  subsets, materiais, UVs ou normais suportados;
- Undo/Redo funcionar para transformações, importações, primitivas, extrusão e
  revolução;
- o arraste na viewport atualizar a prévia em memória e registrar uma única
  operação ao terminar;
- todos os sete grupos de formas solicitados estiverem disponíveis, incluindo
  meia esfera/calota;
- as UVs passarem por testes de faixa, seam, orientação e ausência de valores
  não finitos;
- frame/subset puder ser criado a partir de uma primitiva ou importado de outra
  mesh;
- normais puderem ser visualizadas, invertidas e recalculadas;
- a Bulk Window do MeshDebug continuar aplicando as operações em lote existentes;
- o editor ocioso não reconstruir geometria, copiar snapshots ou fazer uploads
  continuamente;
- o editor aparecer no launcher e iniciar por shortcut em Linux, macOS e
  Windows nos builds suportados;
- o fluxo passar por verificação nos backends suportados relevantes, começando
  por Linux/OpenGL ES e repetindo em Windows/macOS quando houver build;
- projetos inválidos, meshes incompatíveis e limites excedidos falharem sem
  corromper o estado atual.

## 15. Testes planejados

### Testes puros Lua

- contagem de vértices/índices por primitiva;
- geracao de esfera, calota, piramide e cubo chanfrado: `src/test-lib/mesh_frame_primitives_smoke.lua` cobre contagem, UVs, seams, winding, normais, roundtrip MSH e limite de vertices;
- winding e orientação das normais;
- UVs em faixa e costuras duplicadas;
- esfera/calota sem triângulos inválidos;
- cilindro/cone com tampas opcionais;
- revolução com perfil aberto/fechado;
- extrusão com e sem tampas;
- bevel/chamfer dentro dos bounds;
- validação e migração do schema;
- Undo/Redo e cancelamento de transação.

### Smoke tests com engine

- carregar e renderizar uma mesh importada;
- criar cada primitiva e exportar/recarregar MSH;
- editar um subset via gizmo e validar bounds;
- copiar frame/subset com os três modos de compatibilidade;
- visualizar/recalcular normais;
- confirmar que o preview permanece correto sem salvar manualmente;
- verificar contadores de rebuild/upload durante idle;
- verificar que MeshDebug Bulk Window não regrediu.

### Testes de integração do build

- verificar o alias `mesh_frame_editor` nos shortcuts gerados pelo CMake em
  Linux e macOS;
- verificar a entrada no seletor `default_applications` de Linux, macOS e
  Windows;
- executar o script pelo caminho absoluto e pelo caminho copiado para o
  diretório de runtime;
- confirmar que todos os módulos `mesh_frame_*` são encontrados no pacote;
- confirmar que um build sem Lua não anuncia o shortcut do editor.

### Testes manuais

- picking em mesh sobreposta e subsets próximos;
- arraste, rotação, snap e cancelamento;
- câmera/luz e layout em diferentes tamanhos de janela;
- UVs sobre texturas atlas e texturas com transparência;
- meshes grandes próximas ao limite de 65.535 vértices por frame;
- assets com múltiplos frames, subsets, skinning e texturas extras.

## 16. Riscos e dúvidas em aberto

1. **Extração de subset para preview:** resolvido no primeiro spike. A nova
   assinatura aceita índices Lua 1-based, extrai um frame/subset estático e
   compacta UV, normais, índices, textura e slots de material. A integração
   visual do editor ainda será feita na Fase 1/2.
2. **Divergência da mesh base:** o projeto precisa detectar quando o caminho ou
   conteúdo do binário base mudou antes de reaplicar referências `frame/subset`.
3. **Topologia do bevel:** bevel de cubo/plane é viável no MVP; bevel arbitrário
   por aresta exige definir uma representação topológica mais geral.
4. **Piramide e UV:** deve ser escolhida a política padrão entre projeção por
   face e atlas planificado.
5. **Calota:** resolvido nesta fatia como uma faixa esférica arbitrária entre
   dois ângulos de latitude; os valores `0..90` representam a meia esfera
   superior e outras faixas podem ser usadas para calotas parciais.
6. **Meshes esqueléticas:** o preview de cada subset será estático e não
   carregará o esqueleto; a atualização do binário, entretanto, deve preservar
   skeleton, weights, animações e demais dados autoritativos.
7. **Materiais por primitiva:** resolvido nesta fatia com um material global do
   projeto, aplicado também ao export MSH. A separacao por face permanece fora
   do escopo atual.
8. **Padrão de seleção:** confirmar se o clique em uma face deve selecionar o
   subset inteiro no MVP ou se haverá seleção de face/aresta/vértice.
9. **Revolução/extrusão:** definir o conjunto mínimo de edição de perfil e se o
   perfil será salvo como dado paramétrico ou somente como geometria gerada.

## 17. Handoff para a próxima fase

Com o spike de preview concluído, a próxima rodada deve fechar os itens 2, 4,
5, 7 e 8 acima e produzir:

- um mockup do layout;
- um exemplo de projeto mínimo;
- uma tabela de contrato de cada primitiva e UV;
- fixtures de exportação/reload;
- o inventário final dos controles a retirar do MeshDebug;
- a integração do preview por frame/subset ao modelo de instâncias do editor;
- a matriz de launcher/build por plataforma, incluindo CMake, Linux, macOS,
  Windows e a decisão para Android/iOS.

Quando a primeira fase de implementação for concluída, atualizar também:

- `docs/editors.md`;
- `editor/lang/language.lua`;
- launchers e aliases do editor;
- `include/version/version.h`, conforme a regra de versionamento do projeto;
- documentação da API somente se forem adicionados bindings novos.
