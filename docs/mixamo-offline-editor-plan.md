# Plano de viabilidade: biblioteca offline de animações Mixamo

Status: **Estudo de viabilidade; nenhuma implementação aprovada**  
Data da análise: **2026-12-27**

## 1. Objetivo

Avaliar uma ferramenta offline integrada ao **Skeletal Animation Editor** para pesquisar o pacote
local de FBX, exportar esqueleto e curvas para um arquivo de intercâmbio Lua, pré-visualizar uma
animação em um personagem da Mini MBM, mapear os ossos e aplicar o resultado como um clipe
esquelético no `.msh` existente.

O objetivo inicial é reaproveitar os clipes já baixados. O pacote não será copiado para o repositório
da engine, para os binários da engine ou para projetos de jogo. A ferramenta não dependerá de
conexão com a API Mixamo durante o uso.

Este estudo distingue uma biblioteca e um fluxo de retarget offline da reprodução integral do
serviço Mixamo. Os FBX fornecem movimentos fixos; os dados associados registram nomes, opções e
valores padrão, mas não documentam o gerador que produz novas variações a partir de parâmetros.
Recriar esses parâmetros fica fora do MVP e pode ser reconsiderado depois.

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

Também não existe ainda um catálogo de diretório para os 2.446 arquivos, uma entrada direta para
esqueletos e curvas sem malha, nem uma interface específica para as opções Mixamo de mirror,
trim, in-place, arm-space e parâmetros por animação. O recurso de importação em lote atual importa
os clipes de um arquivo selecionado; ele não indexa nem importa o pacote inteiro.

## 4. Avaliação inicial de viabilidade

| Capacidade desejada | Viabilidade inicial | Condição ou limite |
|---|---|---|
| Catálogo offline com busca por nome e categoria | Alta | Reconciliar IDs do CSV com nomes e caminhos dentro dos ZIPs. |
| Mostrar duração, loopabilidade, in-place e parâmetros padrão | Alta | Esses dados já aparecem nos índices; precisam ser tratados como metadados do arquivo. |
| Pré-visualizar uma animação em um personagem alvo | Alta, após adaptar a entrada | O editor já tem retarget e prévia; falta ingerir origem sem malha. |
| Importar um clipe para um `.msh` existente | Alta, após adaptar a entrada | O editor pode consumir a tabela Lua, reutilizar o retarget e gravar o clipe canônico. |
| Importar vários itens escolhidos do catálogo | Alta | Precisa de processamento sob demanda e aplicação transacional em lote. |
| Reproduzir poses estáticas | Média | Escolher entre clipe de uma chave e predefinição de pose após validar duração zero e avaliação. |
| Reproduzir fielmente qualquer parâmetro do Mixamo | Não demonstrada | Os arquivos contêm curvas fixas e valores padrão, não a lógica de geração das variações. |
| Mirror, trim, in-place e arm-space | Parcial / a validar | Algumas operações podem ser transformações locais de curvas; cada semântica deve ser definida e comparada. |

O resultado provável é um **Motion Library** integrado ao Skeletal Animation Editor: uma biblioteca
offline de movimentos fixos com retarget e controles de edição suportados pela Mini MBM. Com o
material disponível, não se deve prometer um clone funcional do gerador de animações Mixamo.

## 5. Fluxo e arquitetura propostos

```mermaid
flowchart LR
    A[ZIPs e metadados locais] --> B[Catálogo e manifesto]
    B --> C[Selecionar um FBX]
    C --> D[Blender headless]
    D --> E[Arquivo Lua: esqueleto e curvas]
    E --> F[Validar e mapear origem -> alvo]
    F --> G[Transformações suportadas]
    G --> H[Prévia no Skeletal Animation Editor]
    H --> I[Gravar clipe canônico no MSH alvo]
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

O catálogo deve ler os metadados uma vez, associar cada registro ao caminho do FBX e guardar um
manifesto derivado com identificador, tamanho e hash. A conversão do FBX deve ocorrer sob demanda,
para o item selecionado, e resultados intermediários válidos podem ser guardados em cache local
fora do repositório. O Blender continua sendo uma dependência offline da primeira versão, salvo se
um importador FBX nativo for avaliado em um estudo separado.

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

1. Conferir os 2.446 caminhos, IDs e hashes, incluindo os 129 itens de pose estática, sem exigir a
   extração de todos os ZIPs ao mesmo tempo.
2. Selecionar uma amostra que cubra movimento locomotor, gesto, movimento com raiz, movimento de
   braços, um clipe longo, animações com parâmetros variados e poses estáticas.
3. Verificar com a versão de Blender usada pelo editor se os FBX expõem um armature, uma ação
   selecionável, uma bind pose utilizável e curvas de pose sem uma malha.
4. Gerar um intermediário com esqueleto e curvas, carregá-lo no retarget atual e pré-visualizar o
   resultado em pelo menos um `.msh` alvo com pesos canônicos.
5. Comparar hierarquia, nomes de ossos, número de chaves, tempo inicial/final, FPS, movimento de
   raiz e poses extremas entre origem amostrada e clipe retargetado.

**Saída da fase:** um relatório de compatibilidade da amostra, uma lista de limitações concretas e
uma prova de conceito que importa um FBX sem malha. Se Blender não conseguir extrair as curvas de
modo consistente, encerrar ou rever a entrada antes de construir o catálogo.

### Fase B - exportar FBX para Lua sem malha

Criar uma saída Lua versionada que preserve dados de origem suficientes para o retarget sem emitir
geometria fictícia, seção 42 ou mesh de runtime. Adicionar um leitor de dados isolado no editor e
validações para hierarquia pai-antes-do-filho, transformações finitas, índices/nomes de osso, tempo
crescente e quaterniões normalizados. A via de `.msh` existente permanece disponível para origens
que já contenham malha e pesos.

### Fase C - catálogo e importação individual

Adicionar ao Skeletal Animation Editor uma área de biblioteca com nome, categoria, duração,
loopabilidade, filtros e prévia do item selecionado. Exibir claramente estado de conversão,
compatibilidade do mapa e ossos sem correspondência. Permitir importar um clipe por vez, editar o
nome e revisar a prévia antes de gravar no `.msh` aberto.

### Fase D - operações e importação em lote

Implementar apenas operações cuja definição passe pelas provas da Fase A. Fazer trim e loop primeiro
se os testes confirmarem o comportamento; tratar mirror e in-place como incrementos próprios.
Importar em lote somente itens selecionados ou filtrados, com relatório de falhas, nomes duplicados,
cancelamento e uma única transação de Undo para o lote aceito. Não carregar todas as curvas do
pacote na memória nem converter arquivos que não foram selecionados. O arquivo Lua de origem pode
ser mantido como cache/exportação reutilizável sem substituir a persistência final do `.msh`.

### Fase E - validação da experiência e documentação

Verificar a prévia e o save/reload em um conjunto de rigs alvo, inclusive um mapa manual com ossos
sem correspondência. Conferir clipes importados no runtime e registrar limites por backend somente
se forem diferentes da capacidade documentada. Atualizar o guia do Skeletal Animation Editor após
a implementação, não durante esta investigação.

## 8. Critérios para prosseguir

A primeira versão só deve avançar para implementação do catálogo se a prova de conceito demonstrar
que:

- os FBX de amostra fornecem bind pose e tracks suficientes sem geometria;
- um arquivo Lua de intercâmbio pode representar esses dados de forma legível, validável e
  carregável sob demanda;
- uma origem sem malha pode ser retargetada para um mesh canônico sem criar pesos ou geometria
  artificiais;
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

O MVP recomendado é uma biblioteca local que pesquisa o catálogo, exporta sob demanda um FBX
selecionado para Lua sem malha, reutiliza o mapeamento e a prévia existentes e grava o clipe no
`.msh` alvo. O arquivo Lua pode ser salvo para reutilização e inspeção. Ele não será executado pelo
runtime de jogo como uma animação por frame. O MVP não oferece edição genérica dos parâmetros do
Mixamo e não inclui os arquivos do pacote na engine.

Depois da Fase A, a decisão deve registrar para cada operação se ela é suportada diretamente,
suportada como transformação própria da Mini MBM ou fora do escopo. Esse resultado deve orientar a
implementação, sem presumir compatibilidade completa com o serviço Mixamo.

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
