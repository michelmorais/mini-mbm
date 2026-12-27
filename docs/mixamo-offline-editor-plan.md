# Plano: extração de animações FBX para Lua e aplicação no editor

Status: **Estudo de viabilidade; nenhuma implementação aprovada**  
Data da análise: **2026-12-27**

## 1. Objetivo

Planejar duas etapas separadas:

1. Criar uma API/ferramenta de extração que converta os dados de esqueleto e curvas de um FBX em um
   arquivo de intercâmbio Lua, sem malha.
2. Em uma etapa posterior, adicionar ao worktree **Criar e Editar Animações** um painel que liste os
   dados Lua disponíveis, mapeie os ossos e aplique o clipe a um `.msh` aberto que já tenha
   esqueleto canônico e pesos de vértice.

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

Antes de implementar o worktree de aplicação, o primeiro trabalho é caracterizar a extração: quais
dados estão realmente gravados em cada FBX, quais vêm apenas do catálogo/CSV, quais são úteis para
retarget e qual seria o custo de armazená-los como payload Lua. A prova de conceito e o relatório
de extração são o gate para decidir o escopo seguinte.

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

Há uma limitação decisiva para este pacote: a exportação Blender atual só produz a representação
esquelética canônica quando encontra um armature com ossos, uma malha controlada por esse armature
e pesos de vértice utilizáveis. Sem malha, o conversor não produz o `.msh` canônico que o fluxo
atual usa como fonte para o retarget. Portanto, o importador existente não demonstrou compatibilidade
direta com os FBX deste pacote. A regra está implementada em
[`blender_mesh_export.py`](../editor/blender_mesh_export.py) e descrita em
[`bones-armatures-and-fbx.md`](bones-armatures-and-fbx.md).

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
| Importar vários itens escolhidos do catálogo | Alta | Precisa de processamento sob demanda e aplicação transacional em lote. |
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

O intermediário de origem deve ser um arquivo Lua versionado e orientado a dados. Uma proposta de
identificação é `schema = "mini-mbm-skeletal-source-1"`. A tabela deve conter somente hierarquia,
bind pose, curvas amostradas, taxa de quadros, intervalo temporal, nome e metadados necessários.
Ela não deve conter funções, metatables, chamadas de API ou dependências globais. O leitor deve
carregá-la em um ambiente vazio e validar completamente o schema e os limites numéricos antes de
usar qualquer dado. Isso segue o padrão de ambiente isolado já usado para mapas de ossos em
[`skeletal_bone_mapper.lua`](../editor/skeletal_bone_mapper.lua).

Um esboço do conteúdo seria:

```lua
return {
    schema = "mini-mbm-skeletal-source-1",
    source = { sha256 = "...", fps = 30, frameStart = 1, frameEnd = 60 },
    skeleton = {
        bones = {
            { name = "Hips", parentIndex = 0,
              bindLocal = { translation = {0, 0, 0}, rotation = {0, 0, 0, 1}, scale = {1, 1, 1} } },
        },
    },
    clips = {
        { name = "Example", duration = 2, loopHint = true,
          tracks = {
              { boneName = "Hips", channelMask = 3,
                keys = { { time = 0, translation = {0, 0, 0}, rotation = {0, 0, 0, 1} } } },
          },
        },
    },
}
```

O exemplo define apenas uma forma inicial de transportar os dados; não fixa ainda detalhes como
compressão, nomes finais de campos ou política de amostragem.

O arquivo Lua representa a animação de origem, não um mesh de runtime. Ele não deve inventar uma
malha ou pesos para satisfazer o formato `.msh`. Depois do retarget, a autoria no `meshDebug` grava
as tracks no `.msh` alvo. A conversão deve ocorrer sob demanda para não manter as curvas de toda a
biblioteca em memória. O tamanho real dos arquivos Lua deve ser medido na prova de conceito; se
ficar excessivo, o schema pode usar dados compactos ou um formato binário versionado mantendo a
mesma fronteira de autoria.

Neste plano, **API de extração** significa uma interface de ferramenta do editor, apoiada pelo
conversor Blender já usado no fluxo offline. Não significa criar uma nova API de playback em C++ ou
uma binding Lua que faça o jogo avaliar tabelas de curvas a cada frame.

O manifesto deve associar cada registro ao caminho do FBX por ID, nome, tamanho e hash. A futura
interface pode apresentar três seletores encadeados: **Tipo** (movimento ou pose estática),
**Categoria** (incluindo **Sem categoria**) e **Animação** (nome/descrição). Assim, nomes repetidos
continuam distinguíveis por ID e descrição.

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
| Arm-space | Manter como metadado na primeira versão. | A semântica exata da opção não está especificada pelo pacote; não prometer equivalência. |
| Parâmetros como `Overdrive` | Mostrar os valores padrão como informação do clipe. | Edição só entra no escopo se houver uma regra reproduzível que gere curvas novas sem serviço remoto. |
| Poses estáticas | Avaliar importação como pose nomeada ou clipe de uma chave. | Confirmar suporte de duração zero, avaliação e persistência antes de definir a interface. |

Os valores fornecidos para `mirror`, `trim`, `inplace`, `arm-space` e os parâmetros podem servir
para mostrar como o FBX foi catalogado. Não se deve inferir que alterar esses valores transforma as
curvas já gravadas no FBX.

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

### Fase B - API de extração FBX para Lua sem malha

Criar uma saída Lua versionada que preserve dados de origem suficientes para o retarget sem emitir
geometria fictícia, seção 42 ou mesh de runtime. Adicionar um leitor de dados isolado no editor e
validações para hierarquia pai-antes-do-filho, transformações finitas, índices/nomes de osso, tempo
crescente e quaterniões normalizados. A via de `.msh` existente permanece disponível para origens
que já contenham malha e pesos.

### Fase C - catálogo de payloads extraídos

Criar o manifesto a partir dos CSVs e relacionar tipo, categoria, nome/descrição, ID, metadados e
caminho do payload Lua. Validar tanto entradas com payload disponível como entradas ainda não
extraídas. Medir o tamanho e o tempo de leitura antes de decidir se todos os payloads serão
pré-gerados ou se a biblioteca será seletiva.

### Fase D - worktree futuro para aplicar animação

Adicionar em **Criar e Editar Animações** a área para carregar uma mesh `.msh` que já tenha esqueleto
canônico e pesos válidos, preparados anteriormente ou manualmente no editor, selecionar tipo,
categoria e nome, abrir o payload Lua correspondente,
fazer análise automática/sugestão por nome, permitir ajuste manual de mapa, pré-visualizar e então
aplicar o clipe ao mesh. Uma correção manual deve poder ser reaproveitada pelo mecanismo atual de
mapas de ossos. A animação aplicada deve ficar visível na lista de clipes do próprio worktree para
inspeção e edição posterior.

### Incrementos posteriores - transformações e importação em lote

Trim, mirror, in-place, arm-space e ajustes de parâmetros ficam fora da extração inicial e do
primeiro worktree de aplicação. Se forem desejados depois, implementar apenas as operações cuja
definição passe por provas próprias. Uma eventual importação em lote deve aceitar itens selecionados
ou filtrados, reportar falhas e nomes duplicados, permitir cancelamento e gravar uma única transação
de Undo. Não carregar todas as curvas do pacote na memória. O arquivo Lua de origem pode ser mantido
como exportação reutilizável sem substituir a persistência final do `.msh`.

### Fase E - validação da experiência e documentação

Verificar a prévia e o save/reload em um conjunto de rigs alvo, inclusive um mapa manual com ossos
sem correspondência. Conferir clipes importados no runtime e registrar limites por backend somente
se forem diferentes da capacidade documentada. Atualizar o guia do Skeletal Animation Editor após
a implementação, não durante esta investigação.

## 8. Critérios para prosseguir

A implementação da API de extração só deve avançar além da prova de conceito se ela demonstrar que:

- os FBX de amostra fornecem bind pose e tracks suficientes sem geometria;
- um arquivo Lua de intercâmbio pode representar esses dados de forma legível, validável e
  carregável sob demanda;
- uma origem sem malha pode ser retargetada para um mesh canônico sem criar pesos ou geometria
  artificiais, desde que o mesh alvo já possua esqueleto e pesos válidos;
- o clipe salvo em `.msh` é recarregado e reproduzido com tempo, pose e loop conforme a configuração;
- as falhas de mapeamento são visíveis e não resultam em clipes vazios ou parcialmente incorretos
  sem aviso;
- os 2.446 registros podem ser indexados por metadados sem manter todos os FBX ou curvas em memória;
- o modo offline não chama serviços externos. O Blender local permanece identificado como
  dependência, se ainda for usado para importar FBX.

Operações que alteram a pose, como mirror e in-place, precisam de critérios e fixtures próprios.
Uma indicação de `loopable` não garante que a animação visualmente feche sem salto.

## 9. Riscos, limites e decisões pendentes

- **Origem sem malha:** esta é a lacuna técnica principal do fluxo atual.
- **Mesh alvo sem rig:** o fluxo manual já é atendido por Armature Template, Bone Editor e Paint
  Weights. O que fica fora do primeiro MVP é automatizar de ponta a ponta esse preparo e garantir
  boa deformação em qualquer topologia.
- **Variações de esqueleto:** confirmar se os FBX realmente compartilham a hierarquia descrita nos
  índices e como tratar versões ou arquivos divergentes.
- **Amostragem e tamanho Lua:** uma conversão por frame pode criar intermediários Lua grandes.
  Medir quantidade de chaves, tamanho, precisão e tempo antes de processar a biblioteca inteira.
- **Raiz e coordenadas:** root motion, orientação de importação, escala e retarget precisam manter
  a mesma convenção do exportador Blender e do runtime.
- **Parâmetros Mixamo:** os valores padrão são metadados. A geração de valores arbitrários não está
  disponível apenas por possuir os FBX baixados.
- **Poses estáticas:** decidir se são clipes de uma chave ou presets de pose e definir como serão
  salvas no MSH antes de expor essa operação.
- **Desempenho do editor:** leitura, hash, conversão, reconstrução de preview e gravação devem ser
  acionadas por mudanças ou ações do usuário; o loop ocioso não deve revarrer arquivos nem
  reconstruir buffers continuamente.
- **Distribuição:** revisar os termos indicados pelo README do pacote antes de copiar os ativos para
  outro local ou distribuir uma build que os contenha.

## 10. Limite do MVP recomendado

O primeiro resultado necessário é o relatório da Fase A; ele decide se o payload Lua e a API de
extração trazem benefício suficiente para prosseguir. Se a prova de conceito passar, o primeiro MVP
é a API de extração de um FBX para Lua sem malha, com identificação estável e dados suficientes para
reproduzir as curvas originais. O worktree que carrega um payload Lua, usa o mapeamento e a prévia
existentes e grava o clipe em um `.msh` rigged fica para a etapa seguinte. A lista pode ser ampla por
causa do manifesto, enquanto os payloads podem começar por uma seleção curada. O arquivo Lua não
será executado pelo runtime de jogo como uma animação por frame. Rigging automático de mesh sem
preparação e edição genérica dos parâmetros Mixamo ficam fora desta etapa.

Depois da Fase A, a decisão deve registrar se a extração preserva os dados necessários para aplicar
o clipe à mesh alvo. Transformações como mirror e in-place devem permanecer fora do primeiro
worktree até terem critérios próprios. A automação de esqueleto e pesos também precisa de plano e
critérios de qualidade próprios; a preparação manual existente pode ser usada antes da aplicação.
Esse resultado deve orientar a implementação, sem presumir compatibilidade completa com o serviço
Mixamo.

## Referências da engine

- [Skeletal Animation Editor](skeletal-animation-editor.md)
- [Bones, Armatures, and FBX](bones-armatures-and-fbx.md)
- [Real-Time Skeletal Animation and Editor](realtime-skeletal-animation.md)
- [Mesh V11 format](mesh-v11-format.md#6h-canonical-skeletal-runtime-persistence)
- [Lua API - canonical skeletal playback](lua-api.md#canonical-skeletal-playback-mesh-gpucpu-lbsdqs-profile)
- [Lua API - Mesh Debug authoring](lua-api.md#15-mesh-debug-authoring)
- [`skeletal_animation_editor.lua`](../editor/skeletal_animation_editor.lua)
- [`skeletal_animation_import.lua`](../editor/skeletal_animation_import.lua)
- [`blender_mesh_export.py`](../editor/blender_mesh_export.py)
