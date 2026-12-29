# Plano: extração de animações FBX para Lua e aplicação no editor

Status: **Fases A-E implementadas e validadas em `player.msh` e `carpenter.msh`; Fases F-G implementadas e aguardando validação interativa**

Data da análise: **2026-12-28**

## 1. Objetivo

Organizar o trabalho em cinco marcos:

1. Extrair esqueleto e curvas do FBX para Lua, sem malha.
2. Construir um catálogo local com metadados, caminhos dos FBX e disponibilidade dos payloads Lua.
3. Adicionar ao editor esquelético um WorkTree separado que lista animações do catálogo, prepara uma
   prévia retargetada e, após confirmação, adiciona o clipe à mesh aberta e segue para **Criar e
   Editar Animações**.
4. Extrair payloads Lua seletivamente para os itens ausentes do catálogo, com processamento
   sequencial, progresso e cancelamento, sem aplicar em lote os clipes à mesh.
5. Criar o catálogo pela GUI a partir do pacote completo ou de FBX(s) com CSVs complementares
   opcionais, revisar a prévia e salvar o índice Lua.

O objetivo inicial é reaproveitar os clipes já baixados. Os FBX originais não serão copiados para os
binários da engine ou para projetos de jogo. Os arquivos Lua extraídos serão dados locais da
biblioteca do editor, com caminho configurável; sua inclusão no repositório ou em uma distribuição
deve ser decidida separadamente. A ferramenta não dependerá de conexão com a API Mixamo durante o
uso.

Este estudo distingue uma biblioteca e um fluxo de retarget offline da reprodução integral do
serviço Mixamo. Os FBX fornecem movimentos fixos; os dados associados registram nomes, opções e
valores padrão, mas não documentam o gerador que produz novas variações a partir de parâmetros.
Recriar esses parâmetros fica fora do MVP e pode ser reconsiderado depois.

O primeiro MVP exige esqueleto e pesos válidos no alvo quando a animação for aplicada. Eles podem
ser anteriores ou criados manualmente nos worktrees atuais. O MVP não promete automatizar esse
preparo para qualquer mesh sem rig.

A caracterização inicial separou os dados gravados no FBX dos metadados do catálogo/CSV, verificou
o custo do payload e demonstrou o retarget. Esse gate foi concluído antes da implementação da API.

## 2. Pacote analisado

Origem local informada para este estudo:

```text
/home/michel/mixamo_pacote_completo_editor/
```

O diretório contém quatro arquivos ZIP com 2.446 FBX ao todo. A contagem dos arquivos nos ZIPs é
612, 611, 611 e 612. O pacote identifica 2.317 animações com movimento e 129 poses estáticas. Os
FBX contêm esqueleto e curvas, sem malha do Y Bot. Não foi necessário extrair os ZIPs para consultar
os índices e conferir essas contagens.

O pacote também contém:

- `mixamo_api_parameters.csv`, com 2.446 linhas de animação, nomes, categorias quando disponíveis,
  duração, loopabilidade, suporte a in-place e parâmetros padrão;
- `mixamo_api_details.jsonl`, com os detalhes retornados para os mesmos 2.446 IDs;
- `metadata.csv`, `mixamo_nomes_catalogo_completo.csv` e os índices de poses estáticas;
- `animation_bones.json`, `animation_frames.json` e `animation_prompts.json`;
- `SHA256SUMS_animation.csv`, com tamanho e SHA-256 de cada FBX.

No CSV de parâmetros consultado, os 2.446 registros têm `api_status=ok`, todos listam `Overdrive`
e os outros parâmetros variam por animação. Os valores são os padrões associados aos arquivos; não
constituem, por si só, uma implementação dos controles que criaram as curvas.

O exemplo informado, `Female_Dynamic_Pose_3.fbx`, aparece em `static_clips.csv` com 2 frames,
315 curvas e 0 curvas em movimento. No worktree futuro ele deve ser classificado como **pose
estática**, não como um clipe de movimento. A classificação de tipo pode vir do índice de poses
estáticas; a categoria/gênero deve vir do catálogo quando estiver preenchida, com uma opção
**Sem categoria** para os registros vazios.

Os metadados do CSV bastam para preencher os seletores e exibir informações. Para aplicar a
animação descrita pelo FBX, o payload Lua precisa também transportar a hierarquia, a pose de bind e
as curvas por osso; duração, nome e parâmetros padrão sozinhos não carregam o movimento.

O README do próprio pacote aponta a origem dos arquivos e recomenda revisar os termos do Mixamo da
Adobe antes de redistribuir os ativos ou incluí-los em um produto. Essa revisão é um bloqueio para
qualquer distribuição do pacote, não para este documento de planejamento.

## 3. O que a engine já oferece

O formato `.msh` V11 tem seções canônicas separadas para esqueleto (41), pesos de vértice (42) e
animação esquelética (43). O runtime e o Skeletal Animation Editor já consomem esses dados. A seção
43 grava clipes nomeados, duração, opção de loop, tracks por osso e chaves locais de translação,
rotação e escala. Veja [Real-Time Skeletal Animation and Editor](realtime-skeletal-animation.md) e
[Mesh V11 format](mesh-v11-format.md#6h-canonical-skeletal-runtime-persistence).

O editor já tem um fluxo de importação offline de animações externas. Ele aceita FBX, GLB e BLEND,
usa Blender em modo headless para amostrar um clipe, carrega o resultado intermediário, analisa o
esqueleto de origem e permite mapeamento automático sugerido por nomes ou mapa manual. O editor
também consegue importar todos os clipes encontrados em um único arquivo de origem. A saída é
retargetada para o esqueleto do `.msh` aberto, com confirmação e histórico de edição. Consulte
[`skeletal-animation-editor.md`](skeletal-animation-editor.md),
[`skeletal_animation_editor.lua`](../editor/skeletal_animation_editor.lua) e
[`skeletal_animation_import.lua`](../editor/skeletal_animation_import.lua).

O caminho Blender existente de importação para `.msh` ainda exige uma malha e pesos utilizáveis para
produzir a representação esquelética canônica completa. Sem malha, ele não produz o `.msh` que o
fluxo antigo usa como fonte para retarget. A Fase B adiciona um caminho separado,
`--skeletal-lua-output`, que extrai armature, bind pose e Actions sem geometria nem pesos. A
implementação fica em [`blender_mesh_export.py`](../editor/blender_mesh_export.py), com
leitura/adaptação em [`skeletal_animation_source.lua`](../editor/skeletal_animation_source.lua) e
execução assíncrona em [`blender_mesh_importer.lua`](../editor/blender_mesh_importer.lua).

A engine separa a autoria do clipe da reprodução em jogo. `meshDebug` já expõe operações como
`addSkeletalClip` e `pasteSkeletalKeys`, usadas pelo editor para construir dados canônicos no mesh
alvo. Já `mesh:playSkeletalAnimation` reproduz um clipe type-43 que foi salvo no `.msh`; não é uma
API para entregar um array Lua de curvas ao runtime a cada frame. `mesh:setSkeletalAuthoringPalette`
existe como ponte para prévia pausada de uma pose avaliada no editor, mas não substitui a persistência
e reprodução de um clipe type-43. Por isso, a proposta é usar Lua como formato de intercâmbio e
autoria no editor, validar e retargetar esses dados, e gravar o resultado no `.msh`. O jogo continua
usando o runtime esquelético existente.

O escopo escolhido para o primeiro MVP é uma mesh alvo que tenha esqueleto canônico e pesos
válidos no momento da aplicação. O usuário pode prepará-los manualmente com os worktrees atuais:
**Armature Template** aplica um armature ajustado à altura da mesh, **Bone Editor** permite editar
os ossos e gerar pesos iniciais por distância dos vértices aos segmentos, e **Paint Weights** permite
corrigi-los. Essa geração é uma heurística de inicialização, não uma promessa de rig correto para
qualquer topologia. Automatizar o preparo completo de meshes sem rig seria uma etapa separada, mas
não é necessário para o fluxo manual já disponível.

Também não existe ainda um catálogo de diretório para os 2.446 arquivos, uma entrada direta para
esqueletos e curvas sem malha, nem uma interface específica para as opções Mixamo de mirror,
trim, in-place, arm-space e parâmetros por animação. O recurso de importação em lote atual importa
os clipes de um arquivo selecionado; ele não indexa nem importa o pacote inteiro.

## 4. Avaliação inicial de viabilidade

| Capacidade desejada | Viabilidade inicial | Condição ou limite |
|---|---|---|
| API de extração de um FBX para Lua sem malha | Alta, após adaptar a entrada | O importador atual tenta produzir `.msh` e exige uma malha com pesos para exportação esquelética canônica. |
| Catálogo de tipos, categorias e nomes | Alta | Usar os metadados existentes; associar por ID/caminho, sem depender apenas do nome do arquivo. |
| Biblioteca de Lua pronta para aplicação | Alta para um conjunto selecionado | Medir tamanho de payload; a lista de metadados pode incluir todos os IDs sem incluir todas as curvas. |
| Mostrar duração, loopabilidade, in-place e parâmetros padrão | Alta | Esses dados já aparecem nos índices; precisam ser tratados como metadados do arquivo. |
| Worktree para retarget em um `.msh` já rigged e com pesos | Alta, como etapa posterior | Reutilizar o mapeamento, a prévia e a autoria de clipes do editor atual. |
| Aplicar animação em mesh preparada manualmente | Alta | O usuário pode criar/ajustar o rig e os pesos nos worktrees existentes antes do retarget. |
| Automatizar rig e pesos para uma mesh sem preparação | Fora do primeiro MVP | O editor já oferece ferramentas manuais; automatizar o preparo completo exigiria validação própria. |
| Extrair payloads escolhidos do catálogo | Alta | A Fase F processa uma origem por vez, grava payloads sob demanda e permite cancelamento. |
| Aplicar vários clipes à mesh em lote | Alta | Fica fora da Fase F; exige uma transação de autoria e tratamento de nomes duplicados. |
| Reproduzir poses estáticas | Média | Escolher entre clipe de uma chave e predefinição de pose após validar duração zero e avaliação. |
| Reproduzir fielmente qualquer parâmetro do Mixamo | Não demonstrada | Os arquivos contêm curvas fixas e valores padrão, não a lógica de geração das variações. |
| Mirror, trim, in-place e arm-space | Parcial / a validar | Algumas operações podem ser transformações locais de curvas; cada semântica deve ser definida e comparada. |

O resultado provável é primeiro uma API de extração FBX -> Lua e depois um worktree **Aplicar
Animação** dentro de **Criar e Editar Animações**. O primeiro alvo é um `.msh` com rig e pesos válidos,
preparados previamente ou manualmente nos worktrees existentes; o novo worktree aplicaria os
movimentos disponíveis usando o retarget atual. Automatizar a criação de rig e pesos para mesh sem
preparação fica para outro marco. Com o material disponível, não se deve prometer um clone funcional
do gerador de animações Mixamo.

## 5. Fluxo e arquitetura propostos

```mermaid
flowchart LR
    subgraph Extract[Etapa 1: extração]
        A[FBX e metadados locais] --> B[API de extração com Blender]
        B --> C[Payload Lua: esqueleto e curvas]
        A --> D[Manifesto de tipo, categoria e nome]
    end
    subgraph Apply[Etapa 2: worktree futuro]
        E[Carregar MSH alvo] --> F[Selecionar tipo, categoria e animação]
        D --> F
        C --> G[Carregar payload Lua selecionado]
        F --> G
        G --> H[Mapeamento e prévia existentes]
        H --> I[Aplicar e gravar clipe no MSH]
    end
```

O intermediário de origem usa o schema Lua versionado `mini-mbm-skeletal-source-1` e é orientado a
dados. Ele contém hierarquia, bind pose, curvas amostradas, taxa de quadros, intervalo temporal e
identificação da origem. Não contém funções, metatables, chamadas de API nem dependências globais.
O leitor carrega o arquivo em um ambiente vazio e valida schema, limites numéricos, hierarquia,
IDs, tracks e tempos antes de adaptar qualquer dado. O carregamento isolado segue o padrão usado
para mapas de ossos em [`skeletal_bone_mapper.lua`](../editor/skeletal_bone_mapper.lua).

Um recorte do conteúdo exportado:

```lua
return {
    schema = "mini-mbm-skeletal-source-1",
    source = { kind = "fbx", path = "animation.fbx",
        sha256 = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
        frameRate = 30, postProcess = true,
        postProcessAngles = {-90, 0, 0} },
    skeleton = {
        skeletonId = "0123456789abcdef",
        bones = {
            { boneId = "0123456789abcdef", name = "Hips", parentIndex = 0,
              bindLocal = { translation = {0, 0, 0}, rotation = {0, 0, 0, 1}, scale = {1, 1, 1} },
              bindGlobalMatrix = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1},
              bindGlobalY = 0, length = 0, radius = 0.001,
              tailOffset = {0, 1, 0}, connectedToParent = false },
        },
    },
    clips = {
        { clipId = "fedcba9876543210", name = "Example", duration = 2,
          frameStart = 1, frameEnd = 61, sampleStep = 1,
          sourceAction = "Example", sourceObject = "Armature",
          sampling = { interpolation = "linear", frameRate = 30 },
          tracks = {
              { boneId = "0123456789abcdef", boneName = "Hips", channelMask = 7,
                keys = { { time = 0, translation = {0, 0, 0}, rotation = {0, 0, 0, 1},
                    scale = {1, 1, 1} } } },
          },
        },
    },
}
```

O schema registra `sampleStep` e interpolação linear entre as amostras. O campo `loop` e os valores
de controles Mixamo não são inferidos nem incluídos pelo extrator.

O arquivo Lua representa a animação de origem, não um mesh de runtime. Ele não inventa malha ou
pesos para satisfazer o formato `.msh`. Depois do retarget, a autoria no `meshDebug` grava as tracks
no `.msh` alvo. A conversão deve ocorrer sob demanda para não manter as curvas de toda a biblioteca
em memória. As duas amostras iniciais ficaram entre 147 KB e 4,4 MB; medir clipes longos e o total
estimado ainda é necessário antes de escolher uma política de pré-extração. Se os arquivos ficarem
excessivos, o schema pode usar dados compactos ou um formato binário versionado mantendo a mesma
fronteira de autoria.

Aqui, **API de extração** significa um modo do conversor Blender mais uma interface de job Lua do
editor. O modo `--skeletal-lua-output` é acionado por
`blender_mesh_importer.startSkeletalSource`; o resultado pode ser carregado com
`skeletal_animation_source.loadImportData`. Isso não cria uma API de playback em C++ nem uma binding
Lua que faça o jogo avaliar tabelas de curvas a cada frame.

O gerador da Fase C associa cada registro ao caminho relativo do FBX por ID, nome, tamanho e hash.
O leitor do catálogo pode verificar a presença do FBX e do payload pelo ID sem carregar suas curvas.
A futura interface pode apresentar três seletores encadeados: **Tipo** (movimento ou pose
estática), **Categoria** (incluindo **Sem categoria**) e **Animação** (nome/descrição). Assim, nomes
repetidos continuam distinguíveis por ID e descrição.

O payload Lua deve ser produzido pela etapa de extração, sob demanda ou por um lote escolhido, e
guardado em uma biblioteca local associada ao editor. O catálogo de metadados pode listar os 2.446
itens sem trazer as curvas de todos para o repositório. A UI pode indicar quais entradas já têm
payload Lua pronto. Se for requisito selecionar qualquer item sem depender da pasta original de FBX,
será necessário pré-extrair toda a biblioteca; o tamanho dos Lua resultantes deve ser medido antes
de escolher essa política. O Blender continua sendo uma dependência offline da primeira extração,
salvo se um importador FBX nativo for avaliado em estudo separado.

O fluxo deve reutilizar as rotinas atuais de análise, mapeamento e escrita de clipes sempre que as
interfaces existentes servirem. A nova fronteira principal é um exportador Blender para Lua e um
leitor validado no editor que forneçam esqueleto e curvas sem exigir pesos de vértice. A engine alvo
continua sendo um mesh canônico com esqueleto e pesos; só o arquivo de intercâmbio da animação de
origem fica sem malha.

## 6. Operações candidatas

| Operação | Plano inicial | Verificação necessária |
|---|---|---|
| Seleção e nome do clipe | Usar nome e descrição do catálogo; permitir renomear antes de importar. | Tratar IDs e nomes de FBX repetidos sem colisões no catálogo. |
| Duração e taxa de quadros | Exibir valores do catálogo e os valores medidos na amostragem. | Explicar discrepâncias de frame range, FPS e duração, sem alterar tempo silenciosamente. |
| Loop | Preencher a opção inicial com `loopable`; permitir edição no editor. | Verificar transições entre o último e o primeiro frame antes de recomendar loop. |
| Trim | Cortar as curvas no intervalo e rebasear o tempo do clipe. | Preservar interpolação, limites do intervalo e duração final. |
| In-place | Oferecer uma transformação explícita de deslocamento raiz, com a raiz escolhida. | Definir e testar eixo horizontal, rotação, orientação e acumulação do movimento. |
| Mirror | Espelhar pose e trocar pares de ossos esquerdo/direito quando existirem. | Definir plano de reflexão e comportamento para ossos sem par ou hierarquias assimétricas. |
| Arm-Space global | Slider de 0 a 500, neutro em 100, com ajuste aproximado nos ombros e braços superiores mapeados. A cada 100 unidades acima ou abaixo do neutro, aplica mais um offset calibrado. | Comparar mais rigs e movimentos; o ajuste atual não resolve antebraços ou dedos por IK e não promete equivalência exata. |
| Cotovelos | Slider de 0 a 500, neutro em 250; ajuste global nos antebraços mapeados, calibrado a partir das curvas `Grip` do 2hand Idle. | A referência também move outros ossos; validar o ajuste isolado em mais animações. |
| Quadril / coxas | Slider de 0 a 500, neutro em 250; ajuste global nas coxas (`UpLeg`) mapeadas, calibrado a partir das curvas `Stance`. | Não altera o osso central `Hips`; validar em rigs com nomes e eixos diferentes. |
| Joelhos | Slider de 0 a 500, neutro em 250; ajuste global nas pernas inferiores (`Leg`) mapeadas, calibrado a partir das curvas `Stance`. | Validar flexão e direção em mais animações e rigs. |
| Overdrive global | Slider de 0 a 100, neutro em 50, com velocidade `2^((valor-50)/50)` e retiming das chaves. | Medir interações de pose em outros movimentos; alguns exports de Agony mudam braços além do retiming. |
| Parâmetros nomeados por animação, como `Agony Level` | Permanecem metadados; não criar controles específicos por entrada. | Só reabrir se surgir uma regra global aplicável a outras animações sem exportar variantes para cada registro. |
| Poses estáticas | Avaliar importação como pose nomeada ou clipe de uma chave. | Confirmar suporte de duração zero, avaliação e persistência antes de definir a interface. |

Os valores de API registrados para `mirror`, `trim`, `inplace`, `arm-space` e parâmetros nomeados
servem para mostrar como o FBX foi catalogado. Eles não são necessariamente os valores percentuais
vistos nos sliders do site e não carregam a regra de geração das curvas. Os dois sliders globais do
WorkTree são ajustes da engine sobre o payload retargetado; não modificam os metadados do catálogo.

## 7. Fases do estudo e entrega

### Fase A - auditoria do pacote e prova de conceito

1. Conferir os 2.446 registros de metadados, IDs, caminhos e hashes, incluindo os 129 itens de pose
   estática, sem exigir a extração de todos os ZIPs ao mesmo tempo.
2. Selecionar uma amostra que cubra movimento locomotor, gesto, movimento com raiz, movimento de
   braços, um clipe longo, valores de parâmetros variados e poses estáticas.
3. Verificar com a versão de Blender usada pelo editor se os FBX expõem armature, ações/takes,
   hierarquia, bind pose, FPS, intervalo de frames e curvas sem uma malha.
4. Para cada item da amostra, registrar separadamente o que veio do FBX e o que veio dos CSVs/API:
   nomes/descrições/categorias, opções padrão, parâmetro `Overdrive` e outros parâmetros listados.
   Identificar se valores como `arm-space`, `inplace`, `mirror` e `trim` aparecem como dados
   utilizáveis no FBX ou somente como metadados de catálogo.
5. Exportar a amostra para Lua e medir campos, número de ossos/tracks/chaves, tamanho do arquivo e
   tempo de extração/leitura. Adaptar um payload à estrutura que o retarget atual consome e
   pré-visualizar um clipe em pelo menos um `.msh` alvo com pesos canônicos.
6. Comparar hierarquia, nomes de ossos, tempo inicial/final, FPS, movimento de raiz e poses extremas
   entre a origem amostrada e o clipe retargetado. Verificar também se os FBX compartilham a mesma
   estrutura de rig ou se há famílias diferentes.

**Saída da fase:** um relatório que separa dados do FBX de metadados do catálogo, quantifica
cobertura/tamanho e descreve quais elementos podem ser aplicados ao rig alvo; mais uma prova de
conceito que exporta e retargeta um FBX sem malha. O relatório deve recomendar se vale a pena
extrair todos os itens, manter uma seleção curada ou limitar a primeira versão a certas famílias de
rig/animação. Se Blender não extrair as curvas de modo consistente, rever a entrada antes de
construir o catálogo ou o worktree.

#### Resultados iniciais da amostra (2026-12-27)

O manifesto foi conferido contra os arquivos presentes: 2.446 linhas e nomes únicos, 2.446 FBX no
disco e nenhuma divergência de tamanho ou SHA-256. Os 2.446 IDs de `metadata.csv` e do CSV de
parâmetros são únicos e coincidem; os 2.446 registros de detalhes também estão presentes. Os 129
nomes de `static_clips.csv` correspondem a itens de `metadata.csv` por basename. Todos os registros
do CSV de parâmetros incluem `Overdrive`; 1.512 têm categoria preenchida. Isso confirma a cobertura
do catálogo, mas não dá significado operacional aos parâmetros.

Com Blender 5.1.2, foram importados seis FBX cobrindo pose, locomoção, salto, gesto com braços e
clipe longo. Os seis expõem uma armature sem malha, com os mesmos 65 nomes e a mesma ordem de
hierarquia. O exportador canônico da engine conseguiu amostrar os transforms sem depender de pesos
na origem. FPS e duração abaixo vêm do intervalo da Action importada (`(frameEnd-frameStart)/30`);
os outros valores vêm dos CSVs.

| FBX | Frames no índice | Duração amostrada | Duração / `default_frame_length` no catálogo | FBX (bytes) | Lua de prova (bytes) |
|---|---:|---:|---:|---:|---:|
| `2hand_Idle.fbx` | 144 | 4,767 s | 2,50 s / 75 | 568.032 | 6.075.039 |
| `Backward_Walking_Turn.fbx` | 60 | 1,967 s | 5,03 s / 151 | 477.776 | 2.558.380 |
| `Female_Dynamic_Pose_3.fbx` | 2 | 0,033 s | 0 s / 0 | 266.864 | 130.531 |
| `Waving.fbx` | 143 | 4,733 s | 4,73 s / 142 | 626.992 | 6.036.611 |
| `Jumping.fbx` | 38 | 1,233 s | 1,23 s / 37 | 361.040 | 1.638.831 |
| `Arms_Hip_Hop_Dance.fbx` | 660 | 21,967 s | 21,93 s / 658 | 1.980.736 | 27.687.977 |

Os campos de catálogo observados nos mesmos registros são:

| FBX | Loop no catálogo | Categoria | Parâmetros padrão no catálogo |
|---|---:|---|---|
| `2hand_Idle.fbx` | Sim | Combat | Breathing=1, Stance=1, Grip=0, Overdrive=0 |
| `Backward_Walking_Turn.fbx` | Não | vazia | Overdrive=0 |
| `Female_Dynamic_Pose_3.fbx` | Não | vazia | Overdrive=0 |
| `Waving.fbx` | Sim | vazia | Emotion=0, Exaggeration=0, Overdrive=0 |
| `Jumping.fbx` | Sim | vazia | Step Height=0, Overdrive=0 |
| `Arms_Hip_Hop_Dance.fbx` | Sim | Dance | Focus=1, Stance=1, Overdrive=0 |

Esses campos foram copiados do CSV para a parte `catalog` do payload de prova. A extração não os
deduz das curvas, nem demonstra que mudar seus valores alteraria a animação.

As diferenças grandes de duração em `2hand_Idle` e `Backward_Walking_Turn` impedem usar a duração
ou o frame length do catálogo como fonte das chaves do FBX. O intercâmbio precisa preservar os dois
valores separadamente e usar FPS e intervalo lidos da Action para temporizar as amostras. Em
`Jumping` e `Backward_Walking_Turn`, o track local de `mixamorig:Hips` também varia, então a
extração precisa preservar a translação do osso raiz.

Cada Action importada expõe 520 FCurves no Blender (156 de localização, 208 de quaternion e 156 de
escala), com 65 tracks amostrados, um por osso. O total de pontos nas FCurves foi 31.980, 29.430,
530, 53.060, 8.660 e 310.250 na mesma ordem da tabela. Esses números são da representação criada
pelo Blender e não devem ser confundidos com `num_curves` do índice do pacote: para
`Female_Dynamic_Pose_3`, o índice lista 315 curvas planas, enquanto o Blender expõe 520 FCurves e
530 pontos; as duas verificações concordam que a pose não tem movimento. A prova serializou todos
os transforms por osso e por frame em Lua legível. Esse formato exploratório ficou entre 130 KB e
27,7 MB por arquivo e pode superar bastante o FBX; não serve como medição de um serializador
compacto, mas mostra que gerar a biblioteca inteira nesse formato sem otimização precisa ser
reavaliado. Nesta máquina, as extrações de `2hand_Idle` (144 frames) e `Arms_Hip_Hop_Dance` (660
frames) levaram 0,87 s e 2,29 s, incluindo inicialização do Blender, importação e escrita. Carregar,
validar e retargetar os seis payloads no Lua 5.4.1 levou 2,89 s no total; são tempos de uma rodada,
não um benchmark.

Os payloads da primeira prova usaram uma representação exploratória com metadados do catálogo
separados do skeleton e das tracks amostradas. O intérprete Lua 5.4.1 da engine validou os seis
arquivos: nomes e pais dos 65 ossos consistentes, transforms finitos, quaternions normalizados,
tempos crescentes e todas as chaves aceitas pelo `skeletal_animation_import.buildPayload` num
retarget de mesmo esqueleto. A prova usa `sampleStep=1` e interpolação linear entre amostras; ela
confirma os valores nos frames amostrados, mas não mede a diferença entre frames nem preserva o
interpolador original da FCurve como dado explícito. A estrutura exploratória foi formalizada e
revisada na Fase B; os tamanhos da tabela inicial não são os arquivos finais medidos abaixo.

Também foi exercitado o helper de retarget com dados do `.msh` real
[`Lorekeeper-walk.msh`](../src/test-lib/Lorekeeper-walk.msh), que tem 23 ossos e pesos para 9.435
vértices. A sugestão por nome encontrou 3 pares. Um mapa manual de prova com 18 pares produziu
2.592 chaves para `2hand_Idle`, 684 para `Jumping` e 11.880 para `Arms_Hip_Hop_Dance`, sem chaves
não finitas ou inconsistência hierárquica. Cinco ossos do alvo ficaram sem par. Este teste mostra
que o payload sem malha pode alimentar o retarget existente. O smoke de integração nativa do
`mini-mbm` também passou: carregou o `Lorekeeper-walk.msh`, criou um clipe, aplicou as chaves por
`addSkeletalClip` e `pasteSkeletalKeys`, salvou uma MSH comprimida e a recarregou. O relatório
reaberto confirmou 18 tracks e 2.592 chaves. Isso verifica a aceitação do payload e o round-trip
pelas APIs nativas. A inspeção visual posterior descrita abaixo confirmou a orientação corrigida;
a comparação de braços ainda depende de ajuste manual no editor.

**Situação do gate:** extração de amostra, leitura Lua e construção do payload retargetado foram
comprovadas, inclusive save/reload pela API nativa. Na verificação visual posterior, a correção de
eixo X em `-90` deixou a orientação correta na engine. A comparação de `2hand Idle` mostrou uma
diferença de espaçamento entre os braços; pequenos ajustes no editor esquelético melhoraram a pose.
Os controles de espaçamento e demais variações não são reconstruídos a partir dos FBX. A semelhança
de nome entre o arquivo do pacote e uma exportação atual do site não comprova que as curvas sejam
idênticas.

O gate da Fase A está concluído para decidir a viabilidade da extração e do retarget. Os seis FBX de
amostra cobrem o comportamento observado, mas não representam todas as famílias possíveis de rig ou
Action no pacote. Os defaults do CSV continuam sendo metadados separados; a prova não os aplicou
para gerar variações.

#### Resultado da Fase B - API e leitor (2026-12-28)

O exportador agora aceita `--skeletal-lua-output`. Ele importa o FBX no Blender, extrai o armature
sem exigir mesh, descobre Actions que animam ossos de pose e grava um arquivo Lua atômico com o
schema `mini-mbm-skeletal-source-1`. O payload contém IDs em hexadecimal, hierarquia pai-antes-do-
filho, bind local, matriz/altura global, comprimentos dos ossos, FPS e tracks locais com chaves
amostradas. Não inclui geometria, pesos, `loop` inventado nem parâmetros de variação do Mixamo.

[`skeletal_animation_source.lua`](../editor/skeletal_animation_source.lua) carrega os dados com
`loadfile(path, 't', {})`, valida limites, IDs, hierarquia, transforms, quaternions, tracks e tempos,
e `loadImportData` adapta o resultado ao formato aceito por
[`skeletal_animation_import.lua`](../editor/skeletal_animation_import.lua). O caminho assíncrono
[`blender_mesh_importer.startSkeletalSource`](../editor/blender_mesh_importer.lua) usa o wrapper
atual, aceita cancelamento pelo job e aplica por padrão o pós-processamento de importação do editor
(`postProcess=true`, `angleX=-90`). Nenhuma UI ou worktree novo foi adicionado nesta fase.

Validação real com Blender 5.1.2 e Lua 5.4.1:

| Amostra | Ossos | Tracks | Chaves por track | Payload Lua |
|---|---:|---:|---:|---:|
| `2hand_Idle.fbx` | 65 | 65 | 144 | 4.403.312 bytes |
| `Female_Dynamic_Pose_3.fbx` | 65 | 65 | 2 | 147.367 bytes |

Nos dois arquivos, o leitor adaptou os dados e o `skeletal_animation_import.buildPayload` gerou
9.360 e 130 chaves retargetadas para o mesmo esqueleto. O teste também confirmou a posição Y da
matriz global e rejeitou uma sequência de tempos duplicados. Esses tamanhos medem duas amostras; não
definem ainda a política ou o tamanho de uma biblioteca completa.

### Fase B - API de extração FBX para Lua sem malha

**Concluída no primeiro escopo.** A API de extração, o leitor isolado e a adaptação ao formato de
entrada do retarget estão implementados. A via antiga de `.msh` permanece disponível para origens
que já contenham malha e pesos. A seleção por catálogo, a importação em lote e a UI para aplicar o
payload continuam fora desta fase.

### Fase C - catálogo de payloads extraídos

**Concluída no primeiro escopo.** `mixamo_catalog_generator.py` gera um catálogo Lua com metadados
e nomes internos de clipes, sem armazenar as curvas dos FBX. `skeletal_animation_catalog.lua`
valida o schema, consulta por tipo/categoria/texto e verifica a presença dos FBX e payloads sem
carregar curvas. A geração pela GUI foi acrescentada na Fase G: ela aceita o pacote completo ou
fontes FBX personalizadas e grava o catálogo no caminho escolhido pelo usuário. O repositório
contém o gerador e o leitor, não o catálogo privado nem os ativos.

Exemplo de geração local:

```sh
blender -b --factory-startup --python editor/mixamo_catalog_generator.py -- \
  --package-root /home/michel/mixamo_pacote_completo_editor \
  --output /path/to/editor-mixamo/catalog.lua \
  --status-file /tmp/mixamo-catalog.status --verify-sha256
```

O gerador importa cada FBX com o Blender para registrar os nomes internos das Actions que animam
ossos. Essa etapa pode levar algum tempo; a GUI mostra o progresso e permite cancelar entre FBX.

O índice tem 2.446 registros: 2.317 movimentos e 129 poses estáticas. Cada registro preserva o ID,
nome, descrição, categoria, caminho relativo do FBX, tamanho, SHA-256, campos de loop/in-place,
duração e frame length informados pelo catálogo, parâmetros padrão e demais opções Mixamo. O Lua
esperado para uma extração é `payload/<motion_id>.skeletal.lua`, então nomes repetidos não colidem.
Catálogos novos também registram `sourceRoot`, o caminho-base original dos FBX, para que a extração
seletiva encontre o pacote sem pedir outra pasta quando ele ainda estiver no mesmo computador. Esse
caminho é uma conveniência local; a UI permite escolher outra pasta quando o pacote for movido.

Na geração anterior, sem o índice de nomes internos, `--verify-sha256` releu os hashes dos 2.446
FBX e confirmou os valores do índice; os tamanhos também coincidiram. Aquela versão do catálogo de
teste ficou com 2.621.709 bytes. No Lua 5.4.1, a leitura levou 0,119 s e a verificação de
disponibilidade de 2.446 origens e payloads levou 0,032 s naquela rodada. Com dois payloads reais no
diretório, o leitor marcou 2 disponíveis e 2.444 ainda não extraídos, e confirmou que cada payload
correspondia ao hash e caminho do FBX da entrada. Os tempos e o tamanho são medições locais da
versão anterior, não um benchmark nem uma estimativa para catálogos novos.

Os tamanhos dos payloads de movimento e pose variam bastante. Estes dados não justificam pré-gerar
os 2.446 arquivos Lua. A política inicial permanece extração seletiva, sob demanda, mantendo o
catálogo completo sem copiar nem carregar as curvas do pacote.

### Fase D - WorkTree para aplicar animação do catálogo

Implementada em `skeletal_animation_editor.lua` com lógica isolada em
`skeletal_catalog_apply.lua`. **Aplicar animação do catálogo** é um WorkTree separado de **Criar e
Editar Animações** e exige uma mesh aberta com esqueleto canônico válido e pesos de vértice.

O usuário carrega o catálogo Lua; caminhos `payload/...` relativos são resolvidos a partir da pasta
do próprio catálogo. Escolher outra pasta-base de payload é opcional e serve para quando os arquivos
forem movidos para outro local ou computador. O usuário filtra por tipo, categoria e texto. A lista
exibe 24 registros por página. A disponibilidade dos payloads e FBX é verificada ao carregar o
catálogo ou trocar as pastas. Os metadados permanecem carregados; ao selecionar um registro
disponível, somente o payload Lua correspondente é aberto e validado.

O retarget oferece mapeamento automático, sugestão por nome e carregamento de um mapa Lua salvo.
Chaves sem correspondência não viram um clipe vazio: a prévia só fica pronta quando o retarget
produz chaves válidas, e a UI informa ossos de origem/destino sem par. A lista preserva registros
sem payload, marcados como indisponíveis.

A seleção cria uma prévia retargetada sem alterar a mesh de autoria. A nova API
`meshDebug:loadSkeletalAnimationPreview` injeta o clip na cópia privada da mesh runtime em memória,
e substitui a prévia anterior ao trocar a animação, o clipe de origem ou o mapeamento. A API limpa
essa injeção ao cancelar ou sair do WorkTree; ao confirmar, mantém o clip correspondente na cópia
runtime para o WorkTree de edição. A sugestão de mapeamento também cria a definição em memória. A
seleção e a prévia não gravam MSH nem LUA intermediário em `/tmp`. Ao confirmar, o editor ainda usa
seu mecanismo geral de Undo, que guarda snapshots temporários da mesh para Undo/Redo.

Os payloads precisam ser extraídos com o pós-processamento do importador Blender ativo em X=-90.
Essa conversão deve atingir o esqueleto de origem e todas as curvas antes do retarget. O WorkTree
rejeita payloads com `postProcess=false` ou ângulos diferentes, em vez de girar somente o osso raiz.

**Confirmar e editar** adiciona o clipe e suas chaves à mesh atual numa transação de Undo e abre
**Criar e Editar Animações** com o novo clipe selecionado. Poses estáticas são gravadas como clips
sem loop. Para movimentos, a primeira implementação dos ajustes globais **Overdrive** e **Arm-Space**
opera no payload retargetado antes da prévia e da confirmação. Os parâmetros nomeados por animação
continuam como metadados, sem controles próprios por registro. Mirror, trim e in-place permanecem
fora desta fase. Quando os nomes não geram pares, o WorkTree permite associar manualmente cada osso
do payload a um osso da mesh e salvar o mapa para reutilização.

### Incrementos posteriores - transformações e aplicação em lote

Trim, mirror, in-place e variações de parâmetros nomeados por animação continuam fora do WorkTree de
aplicação. Overdrive e Arm-Space têm agora aproximações globais descritas na Fase H. A Fase F abaixo
extrai payloads selecionados em lote, mas não aplica vários clipes à mesh. Uma eventual aplicação em
lote deve reportar falhas e nomes duplicados, permitir cancelamento e gravar uma única transação de
Undo. Não carregar todas as curvas do pacote na memória. O arquivo Lua de origem pode ser mantido
como exportação reutilizável sem substituir a persistência final do `.msh`.

### Fase E - validação da experiência e documentação - concluída

O usuário concluiu a passagem interativa nas meshes `player.msh` e `carpenter.msh`, aplicou as duas
animações de amostra, salvou as meshes e confirmou a animação coerente após reabri-las no editor.
**Confirmar e editar** abre o worktree correto com o clipe aplicado selecionado.

#### Validação interativa registrada (2026-12-28)

Com os payloads `2hand Idle` e `Female Dynamic Pose 3` reextraídos com pós-processamento X=-90,
o usuário confirmou que ambas as prévias funcionam nas duas meshes. Após aplicar, salvar e reabrir
as meshes, as animações permaneceram coerentes e editáveis. No `2hand Idle`, o editor permitiu
descruzar as mãos; os parâmetros de ajuste do Mixamo não fazem parte das curvas extraídas e a
correção foi feita depois no editor.

### Fase F - extração seletiva de payloads em escala - implementada

O WorkTree permite marcar registros indisponíveis individualmente, selecionar ausentes na página ou
nos resultados filtrados e limpar a seleção. A fila processa um FBX por vez com o importador
esquelético existente do Blender. Cada payload é gravado em `payload/<id>.skeletal.lua` sob a pasta
base do catálogo, preservando as curvas sem criar MSH intermediário. O payload só passa a disponível
depois que o leitor valida o schema, o hash SHA-256 de origem e o pós-processamento X=-90.

O caminho-base dos FBX vem do campo `sourceRoot` de catálogos novos; um seletor de pasta permite
substituí-lo, inclusive quando o pacote foi movido ou o catálogo é antigo. O caminho-base de payload
continua sendo a pasta do catálogo e também pode ser substituído. A UI mostra o item atual, progresso
do Blender, total concluído e falhas; é possível cancelar e os itens com falha continuam selecionados
para tentativa posterior. A fila cria payloads, mas não aplica todos os clipes na mesh aberta.

**Pendente de validação interativa:** selecionar alguns itens ausentes e itens filtrados, extrair com
sucesso, cancelar uma extração em andamento e confirmar que as falhas podem ser repetidas. Também
confirmar a descoberta automática dos FBX com um catálogo novo e a escolha manual de origem com um
catálogo antigo ou movido.

### Fase G - criação de catálogo pela GUI - implementada

O WorkTree oferece **Criar catálogo...** tanto no estado inicial sem catálogo quanto depois de abrir
um catálogo. O modo **Pacote completo** seleciona a pasta que contém as pastas FBX e os CSVs. O modo
**Origens FBX personalizadas** aceita uma pasta recursiva ou uma lista de arquivos FBX adicionados
individualmente, além de uma pasta CSV separada opcional. `metadata.csv` faz a associação entre
arquivo e ID; `mixamo_api_parameters.csv`, `SHA256SUMS_animation.csv` e `static_clips.csv` são
complementos opcionais. O CSV de parâmetros depende dos IDs de `metadata.csv`; hashes e poses podem
ser associados por caminho relativo ou nome de arquivo. Um FBX sem associação recebe nome do
arquivo, ID estável e metadados básicos.

O gerador roda em segundo plano com o Python do Blender. A GUI mostra um resumo de registros,
movimentos, poses, categorias e associações com metadados antes de abrir o diálogo de destino.
Durante a geração, o Blender importa cada FBX para indexar os nomes internos dos clipes; a GUI mostra
o progresso e permite cancelar. O Search consulta esses nomes antes mesmo de os payloads serem
extraídos. Antes de salvar, **Editar categorias...** permite criar regras por trecho, sem diferenciar
maiúsculas, sobre nome de arquivo ou nomes de animação. A última regra correspondente atribui uma
categoria ao FBX inteiro, e a tabela mostra quantos FBX cada regra classificará. Depois de salvar, o
novo catálogo é carregado automaticamente. A verificação de SHA-256 contra o CSV é uma opção que
pode aumentar o tempo de criação; quando não há CSV de hashes, a origem é calculada para cada FBX
incluído.

**Pendente de validação interativa:** gerar um catálogo completo, gerar um catálogo personalizado
com vários FBX e CSVs em pasta separada, e gerar um catálogo básico sem CSV. Confirmar a prévia, o
destino salvo, a carga automática, os nomes dos clipes na busca, as regras de categoria e o
comportamento quando faltar Blender ou um CSV obrigatório.

### Fase H - ajustes globais Overdrive, Arm-Space e articulações - protótipo implementado

O WorkTree de aplicação oferece um slider de Overdrive de 0 a 100, neutro em 50, e um slider de
Arm-Space de 0 a 500, neutro em 100. Há também sliders de 0 a 500, neutros em 250, para Cotovelos,
Quadril / coxas e Joelhos.
Overdrive aplica um multiplicador de velocidade `2^((valor-50)/50)` e escala os tempos das chaves e
a duração do clip. Alguns exports de Mixamo também alteram curvas de pose com Overdrive; por isso,
a retimação não reproduz essas mudanças de pose. Arm-Space interpola offsets de quaternion
calibrados com os exports de Agony e 2hand Idle e os aplica aos ombros e braços superiores que foram
mapeados. O expoente do offset é `(valor-100)/100`: 200 aplica um delta calibrado completo e 500
estende o delta até quatro vezes esse valor. O payload-base permanece em memória e é usado para
reconstruir a prévia apenas quando um slider muda; a confirmação recebe o mesmo payload ajustado.
Poses estáticas não mostram esses controles.

Cotovelos aplicam offsets locais somente aos antebraços (`ForeArm`); Quadril / coxas aplica somente
às coxas (`UpLeg`); Joelhos aplica somente às pernas inferiores (`Leg`). Os offsets foram amostrados
das variações controladas de `Grip` e `Stance` do 2hand Idle, isolando os ossos de cada grupo. Os
três controles usam expoente `(valor-250)/100`, permitindo offsets negativos e positivos simétricos.
Como essas opções também mudam outros tracks e durações, os sliders são correções locais aproximadas e
não reproduzem os controles completos do Mixamo. Não há offsets de dedos nem IK. Os defaults
específicos de cada animação permanecem no catálogo como metadados; não há sliders de `Agony Level`,
`Breathing`, `Stance` ou `Grip` por registro.

**Pendente de validação interativa:** conferir Overdrive em 0, 50 e 100, Arm-Space em 0, 100, 200 e
500 e os três novos ajustes em 0, 250, 350 e 500. Visualizar a troca fluida na mesh, confirmar um
clip ajustado, salvá-lo e reabri-lo em **Criar e Editar Animações**. Repetir a inspeção em mais de um
movimento e uma mesh além da usada na calibração.

## 8. Critérios para prosseguir

As Fases A-E foram concluídas; as Fases F-H aguardam validação interativa. Os FBX de amostra fornecem
bind pose e tracks sem geometria; o Lua
passou pela validação e adaptação; o helper de retarget produziu chaves; e o índice completo dos
2.446 itens ficou ligado aos arquivos e hashes do pacote. O usuário confirmou a aplicação das duas
animações de amostra em `player.msh` e `carpenter.msh`, além de save/reload coerente nas duas meshes.

O modo de extração implementado não chama serviços externos e mantém Blender como dependência
local. Operações que alteram a pose, como mirror e in-place, precisam de critérios e fixtures
próprios. Uma indicação de `loopable` não garante que a animação visualmente feche sem salto.

## 9. Riscos, limites e decisões pendentes

- **Origem sem malha:** o retarget lê o payload Lua diretamente e não precisa de geometria no FBX.
  A prévia injeta curvas na cópia privada do runtime em memória, sem gravar um MSH temporário; a
  confirmação ainda passa pelo snapshot temporário do Undo geral do editor.
- **Mesh alvo sem rig:** o fluxo manual já é atendido por Armature Template, Bone Editor e Paint
  Weights. O que fica fora do primeiro MVP é automatizar de ponta a ponta esse preparo e garantir
  boa deformação em qualquer topologia.
- **Variações de esqueleto:** os seis FBX da primeira amostra compartilham a hierarquia de 65 ossos;
  ainda não foi verificado se todos os 2.446 mantêm essa estrutura.
- **Amostragem e tamanho Lua:** os dois payloads medidos ficaram entre 147 KB e 4,4 MB. Isso confirma
  que o tamanho depende do clipe, mas não estima com confiança o volume da biblioteca inteira.
- **Raiz e coordenadas:** root motion, orientação de importação, escala e retarget precisam manter
  a mesma convenção do exportador Blender e do runtime.
- **Parâmetros Mixamo:** os valores padrão são metadados. A geração de valores arbitrários não está
  disponível apenas por possuir os FBX baixados.
- **Poses estáticas:** `Female Dynamic Pose 3` foi aplicada nas meshes de validação; a qualidade das
  demais poses do catálogo depende do rig de destino.
- **Desempenho do editor:** leitura, hash, conversão, reconstrução de preview e gravação devem ser
  acionadas por mudanças ou ações do usuário; o loop ocioso não deve revarrer arquivos nem
  reconstruir buffers continuamente.
- **Distribuição:** revisar os termos indicados pelo README do pacote antes de copiar os ativos para
  outro local ou distribuir uma build que os contenha.

## 10. Limite do MVP recomendado

As Fases A-E estão implementadas e validadas nas meshes `player.msh` e `carpenter.msh`: extração
seletiva, catálogo completo e WorkTree que carrega um payload Lua, retargeta, prepara a prévia e
grava o clipe no estado de autoria após confirmação. A lista é completa, enquanto os payloads
começam por extração seletiva. O arquivo Lua não será executado pelo runtime de jogo como uma
animação por frame. As Fases F-G implementam a fila seletiva e a criação de catálogo pela GUI, ainda
pendentes de validação interativa. Rigging automático de mesh sem preparação e edição genérica dos
parâmetros Mixamo ficam fora desta etapa.

Os resultados confirmam extração suficiente para alimentar o retarget existente e aplicação validada
em dois rigs. Transformações como mirror e in-place ficam fora do primeiro worktree até terem
critérios próprios. A automação de esqueleto e pesos também precisa de plano e critérios de qualidade
próprios; a preparação manual existente pode ser usada antes da aplicação. O escopo não presume
compatibilidade completa com o serviço Mixamo.

## Referências da engine

- [Skeletal Animation Editor](skeletal-animation-editor.md)
- [Bones, Armatures, and FBX](bones-armatures-and-fbx.md)
- [Real-Time Skeletal Animation and Editor](realtime-skeletal-animation.md)
- [Mesh V11 format](mesh-v11-format.md#6h-canonical-skeletal-runtime-persistence)
- [Lua API - canonical skeletal playback](lua-api.md#canonical-skeletal-playback-mesh-gpucpu-lbsdqs-profile)
- [Lua API - Mesh Debug authoring](lua-api.md#15-mesh-debug-authoring)
- [`skeletal_animation_editor.lua`](../editor/skeletal_animation_editor.lua)
- [`skeletal_animation_import.lua`](../editor/skeletal_animation_import.lua)
- [`skeletal_animation_source.lua`](../editor/skeletal_animation_source.lua)
- [`skeletal_animation_catalog.lua`](../editor/skeletal_animation_catalog.lua)
- [`skeletal_catalog_apply.lua`](../editor/skeletal_catalog_apply.lua)
- [`mixamo_catalog_generator.py`](../editor/mixamo_catalog_generator.py)
- [`blender_mesh_export.py`](../editor/blender_mesh_export.py)
- [`blender_mesh_importer.lua`](../editor/blender_mesh_importer.lua)
- [`blender_cli_wrapper.lua`](../editor/blender_cli_wrapper.lua)
