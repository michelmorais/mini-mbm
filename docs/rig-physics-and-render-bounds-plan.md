# Plano de física vinculada a rig e limites de renderização

Status: **bounds de renderização, editor de rig physics, persistência binária de `PHYSICS_RIG` no MSH, migração do editor, base nativa `attachRigPhysics`/solver Box2D, sockets e preview externo C++ validados; troca de animação articulada, callbacks de contato, fixtures adicionais e writeback da mesh dinâmica ainda são pendências da v1**.

O primeiro protótipo editor-side da Fase 0 está em [`rig_physics_model.lua`](../editor/rig_physics_model.lua). A autoria de bones e sockets fica integrada ao [`skeletal_animation_editor.lua`](../editor/skeletal_animation_editor.lua), enquanto a autoria de partes articuladas e sprites articulados pertence ao [`physic_editor.lua`](../editor/physic_editor.lua). Todos usam o mesmo modelo backend-neutral e persistem o rig na seção `PHYSICS_RIG` do asset correspondente. O runtime opcional está em [`rig_physics_runtime.lua`](../editor/rig_physics_runtime.lua), seu validador de projeção Box2D em [`rig_physics_runtime_projection.lua`](../editor/rig_physics_runtime_projection.lua), e o adaptador concreto em [`rig_physics_box2d.lua`](../modules/rig_physics_box2d.lua).

O estado acima ainda é um protótipo editor-side. A integração real não deve começar pelo teste do
TitanWork: primeiro é necessário congelar o contrato de alvos, autoridade da transformação,
persistência e ownership do backend Box2D. Sem isso, um teste integrado poderia validar uma
semântica provisória e esconder diferenças entre pose, corpo cinemático e corpo dinâmico.

No editor esquelético, Rig Physics usa diretamente o plano XY. Não há seleção de projeção por
collider, por rig ou por simulação. O novo formato do arquivo de física não persiste um campo de
projeção; XZ e ZY ficam fora desta entrega.

## 1. Decisão principal

Separar três conceitos que hoje compartilham `INFO_PHYSICS`:

1. **Limites de renderização** (`RENDER_BOUNDS` ou `VISIBILITY_BOUNDS`): usados pelo AABB, seleção, enquadramento e frustum.
2. **Física estática legada** (`INFO_PHYSICS`): mantida para compatibilidade com assets e APIs existentes.
3. **Física vinculada a rig** (`PHYSICS_RIG`): descrições de colliders ligados a bones, partes articuladas ou sockets.

O frustum deve consultar somente os limites de renderização. Um collider físico nunca deve ser a única fonte de verdade para decidir se uma mesh animada será desenhada.

## 2. Motivação e estado atual

`INFO_PHYSICS` contém listas de cubos, esferas, triângulos e poliedros, sem identidade ou vínculo com bone, parte, subset ou pivot ([`physics.h`](../include/core_mbm/physics.h)).

Atualmente, `RENDERIZABLE::updateAABB()` usa primeiro os limites locais explícitos carregados de `SECTION_RENDER_BOUNDS`; quando essa seção não existe, deriva o AABB de `getInfoPhysics()` como fallback legado ([`renderizable.cpp`](../src/core_mbm/renderizable.cpp)). `CORE_MANAGER` atualiza esse AABB antes de consultar `isOnFrustum()` ([`core-manager-common.cpp`](../src/core_mbm/core-manager-common.cpp)). O frustum testa o AABB resultante, não as formas individuais ([`frustum.cpp`](../src/core_mbm/frustum.cpp)).

Isso funciona para meshes estáticas, mas mistura visibilidade com colisão. Em uma mesh esquelética, um volume de colisão criado para um braço pode ser menor que a geometria deformada, enquanto um collider criado apenas para gameplay pode deliberadamente não cobrir toda a mesh.

O editor já evidencia essa sobreposição: o Mesh Frame Editor possui um worktree de `boundaries`, mas atualmente carrega e grava esses limites através de `getPhysics()`/`setPhysics()` ([`mesh_frame_editor.lua`](../editor/mesh_frame_editor.lua), [`mesh_frame_boundaries.lua`](../editor/mesh_frame_boundaries.lua)).

## 3. Resolução dos limites para o frustum

A resolução deve ter uma ordem explícita:

1. `RENDER_BOUNDS` explícito, válido e compatível com o estado atual da mesh;
2. bounds derivados de uma pose atual ou de um envelope pré-calculado do rig;
3. bounds derivados da geometria disponível;
4. `INFO_PHYSICS`, como fallback de compatibilidade para assets antigos;
5. na ausência de dados confiáveis, bounds conservadores ou ausência de culling.

O fallback para `INFO_PHYSICS` é importante para não alterar o comportamento de meshes existentes, mas não deve ser usado como bounds atual de uma mesh esquelética quando o rig, a pose ou as animações invalidaram esse dado.

O resultado deve carregar um estado de validade e uma origem, conceitualmente equivalente a:

- `explicit`
- `pose`
- `geometry`
- `legacy_physics`
- `conservative_fallback`

Alterações em skeleton, pesos, animações, partes, subsets ou escala devem invalidar o cache correspondente.

### 3.1 Skeleton

O primeiro modelo recomendado é um envelope conservador calculado a partir das poses relevantes. Ele pode ser pré-calculado por clip e unido em um envelope do asset. Isso evita recalcular o AABB completo da mesh a cada frame e reduz o risco de uma pose estendida ser cortada pelo frustum.

Uma etapa posterior pode usar a pose atual para obter bounds mais apertados, desde que o custo e a invalidação sejam medidos.

### 3.2 Mesh articulada

Os bounds devem ser obtidos pela união dos subsets ou partes transformados pela hierarquia articulada. O collider de uma parte não deve definir sozinho o bounds visual da mesh inteira.

### 3.3 Facial e outros deformadores

Bounds dependentes de morph ou de outro deformador devem participar do mesmo mecanismo de `RENDER_BOUNDS`. Eles não devem criar novas exceções semânticas em `getInfoPhysics()`.

## 4. Física vinculada a rig

`PHYSICS_RIG` deve representar uma definição autoral, não um `b2Body` ou `btRigidBody` persistido.

Cada definição deve poder conter:

- forma autoral: caixa, esfera, cápsula, cilindro ou poliedro;
- alvo estável: `boneId`, `partId` ou `socketId`;
- transformação local em relação ao alvo;
- dimensões, raio, comprimento e espessura;
- opcionalmente, dois endpoints para volumes definidos entre joints;
- mapeamento direto XY para o solver 2D;
- sensor, grupo, máscara e parâmetros físicos que sejam comuns aos backends.

O dado persistido deve expressar a intenção, por exemplo “cápsula entre dois bones com determinado raio”, e não somente o retângulo resultante de uma pose específica.

IDs estáveis devem ser usados na persistência. Nomes podem ser usados na interface do editor, mas não devem ser a identidade primária do collider.

## 5. Runtime físico

Há dois modos diferentes e eles não devem ser confundidos.

### 5.1 Collider dirigido por animação

O skeleton ou a parte articulada controla a transformação do collider. Esse modo atende hitboxes,
sensores, ataques e áreas de interação. Sensores são uma propriedade da fixture e podem existir em
corpos estáticos, cinemáticos ou dinâmicos; eles não são um tipo de corpo separado.

Os tipos de corpo relevantes para a v1 são:

| Tipo | Autoridade da transformação | Uso no rig physics |
|---|---|---|
| `static` | Mundo/solver, sem movimento esperado | Possível para volumes fixos, mas não é o caminho de um collider que acompanha bones |
| `kinematic` | Código externo, velocidade ou transform | Corpo cinemático; só acompanha a pose quando o binding declarar pose como controlador |
| `dynamic` | Solver Box2D | Meta da v1; ainda pendente no adaptador atual |
| `character` | Solver, variante dinâmica com rotação fixa | Pode ser tratado como perfil de `dynamic`, se necessário pelo gameplay |

`follow_pose` representa autoridade da pose, não um tipo nativo de corpo. O adaptador Box2D atual
materializa esse modo como corpo cinemático. `kinematic` representa um corpo cinemático que pode
ser movido por código externo; ele só deve acompanhar a pose quando um binding explícito definir
essa pose como controlador. `sensor=true` pode ser combinado com qualquer corpo suportado e indica
que contatos devem ser reportados sem resposta física.

Um corpo Box2D realmente dinâmico não deve ser reposicionado pela animação a cada frame, porque o solver deixa de ser a autoridade sobre a transformação.

### 5.2 Dynamic dirigido pelo solver

`dynamic` é uma meta da v1, mas ainda não está implementado no adaptador atual. Ele terá uma regra
diferente de `follow_pose`: a pose fornece a transformação inicial e, depois da criação, o runtime
não deve chamar `setTransform` a cada frame.
O solver passa a ser a autoridade do corpo. A sincronização do resultado dinâmico de volta para a
pose da mesh, inclusive a definição de joints entre bones, não faz parte deste milestone.

Essa separação permite usar um collider dinâmico para objetos que nascem anexados a uma pose e
depois são liberados para a simulação, sem prometer um ragdoll completo.

### 5.3 Ragdoll ou física dirigida pelo solver

Cada segmento pode ter um corpo físico, joints e restrições, e o resultado físico pode alimentar a pose do skeleton. Esse é um projeto posterior, com requisitos próprios de estabilidade, ownership da pose, joints, massa, limites angulares e sincronização.

O primeiro MVP de colliders vinculados a bones não deve prometer ragdoll.

### 5.4 Revisão do contrato antes da integração Box2D real

A auditoria do protótipo encontrou três níveis diferentes de suporte que não devem ser confundidos:

| Alvo | Estado atual | Critério para ser considerado suportado |
|---|---|---|
| `bone` | editor, resolvedor neutro e prévia Box2D implementados | fixture real acompanha head/tail em pose animada |
| `part` | catálogo do editor e resolvedor neutro implementados | mesh articulada real, pivot/subset, animação articulada e fixture real |
| `socket` | catálogo do editor e resolvedor neutro implementados | socket real, transformação bind/runtime e fixture real |

Portanto, o código já contém caminhos para partes articuladas e sockets, mas eles ainda não foram
validados como integração. A Fase 0 não deve marcá-los como concluídos apenas porque o combo e o
resolvedor existem. O teste de aceitação precisa cobrir criação, atualização, troca de clip,
destruição e identidade do collider para cada tipo de alvo.

Também fica decidido que `follow_pose`, `kinematic` e `dynamic` não são três valores equivalentes
de uma única propriedade. O contrato final separa a autoridade da transformação do tipo nativo do
corpo:

| Conceito | Significado | Implementação prevista |
|---|---|---|
| `pose` / `follow_pose` | a pose do skeleton, parte ou socket é a autoridade | sincroniza o collider; em Box2D usa corpo cinemático ou sensor |
| `kinematic` | o corpo Box2D é cinemático e é movido por código externo, velocidade ou transform | requer binding explícito entre corpo e mesh/rig; não é apenas outro nome para seguir pose |
| `dynamic` | o solver é a autoridade depois da pose inicial | não recebe `setTransform` contínuo; o retorno para a mesh exige binding de root |

No protótipo atual, `follow_pose` é materializado como `addKinematicBody` e recebe atualização de
transformação; `kinematic` também cria corpo cinemático, mas não recebe sobrescrita após a pose
inicial; `dynamic` cria corpo dinâmico e também não recebe `setTransform` contínuo. Isso valida a
separação no adaptador Lua, mas ainda não é a API definitiva do plugin nem inclui writeback para a
mesh. A UI deve deixar essa limitação explícita.

`mesh:setPos()` e a rotação global da mesh devem afetar os colliders quando a pose for a autoridade,
porque são transformações externas do objeto. Quando o solver for a autoridade, a direção deve ser
inversa: o corpo controla uma transformação raiz definida pelo binding, e a mesh só recebe o
resultado se esse binding estiver habilitado. `setLinearVelocity()` pode controlar um corpo
cinemático ou dinâmico, mas não deve criar implicitamente um ragdoll.

Por esse motivo, a API final não deve se chamar `setPhysicsFromBones`: ela precisa aceitar os três
tipos de alvo. O nome recomendado continua sendo `attachRigPhysics` no objeto Box2D. A assinatura
deve receber uma mesh ou sprite e opções de seleção/ownership; a definição não será recebida como tabela Lua,
mas lida pelo plugin a partir da seção `PHYSICS_RIG` do MSH ou SPT. O contrato deve devolver uma identidade
de rig e handles/identidades de colliders para callbacks, sem expor `b2Body` persistido no asset.

### 5.5 Fronteira entre editor, runtime Lua e plugin Box2D

Os arquivos têm responsabilidades diferentes:

- `editor/rig_physics_model.lua`, `editor/rig_physics_targets.lua`,
  `editor/skeletal_rig_physics_editor.lua`, `editor/rig_physics_runtime.lua` e
  `editor/rig_physics_runtime_projection.lua` pertencem à autoria e ao protótipo runtime-neutral
  usado pelo editor e pelos testes;
- `modules/rig_physics_box2d.lua` é o adaptador Box2D reutilizável usado pelos testes;
- a integração definitiva ficará em uma classe nativa do plugin Box2D, criada pelo caminho
  `newBox2dLua`, com `world:attachRigPhysics(mesh, options)` lendo `PHYSICS_RIG`, criando fixtures,
  resolvendo targets e atualizando o solver em C++;
- `editor/rig_physics_runtime.lua` e `modules/rig_physics_box2d.lua` permanecem como referência
  de comportamento e testes de contrato, mas não podem ser carregados nem executados pelo plugin
  durante o loop físico.

O módulo Lua não é uma dependência de runtime. Durante a migração, ele serve como especificação
executável para comparar o resultado do solver C++ em testes determinísticos. O Physics Editor deve
apenas criar o mundo e chamar a API pública; nenhuma função Lua deve ser chamada pelo Box2D a cada
frame para resolver ou atualizar colliders.

## 6. Relação com `INFO_PHYSICS`

`INFO_PHYSICS` deve permanecer funcionando para:

- assets legados;
- colliders estáticos existentes;
- APIs Lua atuais;
- conversão de formas legadas para os backends físicos.

Ele não deve receber diretamente a responsabilidade por:

- identificar bones ou partes;
- atualizar transformações por pose;
- controlar múltiplos corpos físicos;
- definir os bounds de renderização de uma mesh animada.

Um backend pode converter uma definição de `PHYSICS_RIG` para formas nativas, mas essa conversão deve ocorrer no runtime e fora da representação legada de `INFO_PHYSICS`.

No Box2D atual, várias formas de `INFO_PHYSICS` são agrupadas em um `SHAPE_INFO` e em um único corpo associado ao `RENDERIZABLE` ([`box-2d-wrap.cpp`](../plugins/box2d/box-2d-wrap.cpp)). Isso não fornece identidade individual suficiente para uma física por bone.

### 6.1 Filtros, grupos e parâmetros físicos

Esses conceitos têm papéis diferentes e não devem ser confundidos:

- `sensor` mantém contatos e callbacks, mas remove a resposta de colisão;
- `categoryBits` identifica a camada do collider;
- `maskBits` define quais categorias podem gerar contato;
- `groupIndex` força uma regra entre dois grupos, podendo substituir a combinação de categorias;
- `density` influencia massa e inércia de corpos dinâmicos;
- `friction` controla a resistência tangencial no contato;
- `restitution` controla o quique.

Para a v1, filtros são importantes para evitar auto-colisão entre colliders do mesmo personagem e
para separar hitbox, hurtbox, cenário e personagens. A decisão é incluir `sensor`, categoria,
máscara e grupo no contrato do collider, com valores resolvidos pela instância do mundo quando
possível. Densidade, fricção e restituição devem aceitar defaults do backend e overrides de
runtime; não representam materiais visuais e não devem ser confundidos com o material da mesh.
Ainda falta implementar e testar esses campos no modelo, no adaptador Box2D e no editor.

## 7. Editores

### 7.1 Physic Editor

Deve continuar sendo o editor de física estática e de compatibilidade. A entrada pode oferecer rotas separadas para:

- limites de renderização;
- física estática legada;
- física vinculada a skeleton;
- física vinculada a articulação.

Ele não deve duplicar a seleção de bones, timeline e avaliação de pose.

Para sprites e outros assets 2D autorais, a persistência legada continua sendo a mesma do MSH:
`INFO_PHYSICS` é gravado em `SECTION_DETAIL_PHYSICS`, inclusive quando o arquivo tem tipo `sprite`
e extensão `.spt`. Os fluxos de `sprite_maker.lua` e `articulated_sprite_io.lua` já usam
`setPhysics()` antes do salvamento. `PHYSICS_RIG` não deve substituir essa representação para um
sprite sem bone, parte ou socket.

O editor pode normalizar temporariamente as formas para um documento interno comum, mas esse
documento deve ter um adaptador de persistência explícito:

- `legacy_2d` e `legacy_3d` leem e gravam `INFO_PHYSICS`;
- rig de bones e sockets lê e grava `PHYSICS_RIG` no editor esquelético;
- rig de partes articuladas lê e grava `PHYSICS_RIG` no Physics Editor;
- sprites articulados também gravam `PHYSICS_RIG` no próprio `.spt`, separado de `INFO_PHYSICS`;
- a conversão entre os dois não ocorre automaticamente ao abrir um asset;
- uma conversão futura, se necessária, deve ser uma ação explícita de importação, com confirmação e
  validação das perdas semânticas.

Objetos 2D puramente procedurais, como uma `shape` criada em runtime, não possuem neste milestone
um arquivo autoral próprio para receber física do Physics Editor. Eles continuam usando
`setPhysics()` ou a configuração Lua que os cria. O editor trabalha com assets persistíveis, como
`.spt` e `.msh` com tipo `sprite`.

### 7.2 Skeletal Animation Editor

Deve ser o editor principal para colliders de bones, pois já possui skeleton, seleção, pose, clips e timeline. O usuário deve poder:

- selecionar um bone ou dois endpoints;
- escolher a forma física;
- definir espessura, raio, comprimento e offset;
- visualizar bind pose, pose atual ou clip amostrado;
- alternar entre visualização da mesh, bounds e colliders;
- salvar e desfazer a definição do rig de forma transacional.

Este worktree não edita colliders ligados a partes articuladas. A opção `Target type` fica limitada
a `Bone` e `Socket`. Durante o desenvolvimento, um asset que contenha `part` não é tratado como
compatível pelo editor esquelético; ele deve ser recriado no Physics Editor, sem migração implícita.

### 7.3 Editor articulado

O Physics Editor deve oferecer um worktree próprio para partes articuladas, usando `partId`, subset
e pivot como referências. A UI pode compartilhar o modelo, o catálogo de alvos e a visualização com
o editor esquelético, mas não deve presumir que bone e parte articulada tenham a mesma semântica.

O mesmo editor deve oferecer uma variante para sprites articulados. Nesse caso, a viewport é 2D,
as partes continuam sendo os alvos de `PHYSICS_RIG` e `INFO_PHYSICS` permanece reservado para a
física legada sem vínculo. A edição de partes, pivôs e animações continua no `Sprite Maker
(Articulated)`; o Physics Editor apenas cria e modifica os colliders vinculados às partes.

O runtime nativo de Box2D aceita tanto meshes quanto sprites articulados. Para `SPRITE`, a
resolução nativa usa somente alvos `part`, lendo o `PHYSICS_RIG` embutido no `.spt`; bones e
sockets continuam sendo uma capacidade das meshes esqueléticas. Esse caminho não deve ser
simulado como física legada.

Para meshes, a simulação Box2D Rig 2.5D permanece um único worktree, renomeado na UI para
`Simulação Box2D Rig 2.5D`. Ele seleciona o caminho de animação conforme os alvos do rig:
clips esqueléticos para bones/sockets, clips articulados para parts e pose estática quando uma
mesh articulada não possui clip. Não há um worktree separado para parts; a separação continua
sendo de autoria, com parts no Physics Editor e bones/sockets no editor esquelético.

Sprites articulados usam worktrees próprios no Physics Editor: `Rig Physics - Articulated Sprite`
para autoria e `Simulação Box2D Rig - Sprite Articulado` para teste. A simulação usa mapeamento
direto XY e não oferece convenções de facing 3D. A visualização dos colliders continua sendo
criada exclusivamente pelo editor; o runtime nativo cria apenas fixtures e atualiza a física.

### 7.4 Política de recálculo no salvamento

A opção `Recalculate render bounds on save` deve aparecer somente em editores que geram ou
alteram a geometria/frame que pode ser usada pelo cálculo atual de bounds, ou no WorkTree que
edita explicitamente o envelope de renderização. Nesta fase ela está
disponível no editor esquelético, no `mesh_debug`, no `mesh_frame_editor`, no `sprite_maker`, no
`image_mesh_editor`, no `font_maker` e no `particle_editor`.

Editores de física estática fora do WorkTree `Render Bounds`, textura, shader e material não devem
oferecer essa opção: suas
alterações não mudam o envelope visual. Editores faciais e articulados também permanecem sem a
opção enquanto o cálculo não amostrar seus deformadores; ao exportar uma mesh modificada, devem
descartar bounds persistidos potencialmente obsoletos, mantendo o fallback seguro para
`INFO_PHYSICS`.

O estado da opção é uma preferência da sessão do editor, não parte do asset. O padrão é desligado
para evitar pausas inesperadas em salvamentos comuns. O cálculo só é executado quando o usuário o
solicita explicitamente. A exceção é o WorkTree `Render Bounds`: nele o cálculo/persistência de
bounds é o próprio objetivo da tela e deve ser uma condição explícita de salvamento, sempre
verdadeira. A UI deve mostrar `Recalculate render bounds on save` marcada e não permitir desligá-la
nesse contexto. O WorkTree pode permitir edição manual antes do salvamento, mas deve validar e
persistir o resultado final como bounds explícitos; não deve salvar uma seção de bounds apenas
porque o usuário abriu a tela.

## 8. Persistência no MSH

`SECTION_DETAIL_PHYSICS` deve continuar representando os volumes legados/estáticos. O formato MSH v11 já possui seções próprias para skeleton, animação, partes articuladas e sockets ([`header-mesh.h`](../include/core_mbm/header-mesh.h), [`mesh-v11-format.md`](mesh-v11-format.md)).

Depois de validar o modelo no editor, a persistência final será uma seção dedicada de colliders de rig. Uma seção genérica pode atender bones, partes e sockets por meio de um tipo de alvo, evitando formatos duplicados.

O formato deve guardar definições autorais e IDs estáveis, nunca identificadores de corpos do Box2D/Bullet.

`PHYSICS_RIG` fica embutido no próprio asset fonte (`.msh` ou `.spt`), para que mesh, skeleton,
partes, sockets e colliders sejam distribuídos como um único asset. O editor não cria, lê ou migra
arquivos auxiliares `.msh.rigphysics.lua`; assets sem a seção começam com um rig vazio e devem ser
salvos novamente para receber a seção.

O round-trip final precisa criar, salvar, fechar, reabrir e comparar a seção `PHYSICS_RIG`. O fluxo
FBX/Blender não embute essa seção: o importador pode preservar nomes e hierarquia, mas IDs numéricos
de bones podem mudar entre importações. Antes do merge, é necessário definir remapeamento por
nome/caminho canônico ou invalidar alvos que não possam ser resolvidos. Não se deve considerar o
fluxo FBX/Blender compatível apenas porque o `.msh` foi exportado com sucesso.

Os loaders v11 de runtime e de edição precisam reconhecer explicitamente qualquer nova seção; o formato atual rejeita seções desconhecidas nos loaders completos.

## 9. Fases sugeridas

### Fase 0 - protótipo de dados

- [x] definir o modelo Lua de `PHYSICS_RIG` (protótipo inicial em `editor/rig_physics_model.lua`);
- [x] usar IDs estáveis de bones no primeiro worktree;
- [x] carregar o protótipo exclusivamente da seção `PHYSICS_RIG` embutida no MSH ou SPT;
- [x] criar, atualizar, remover e desfazer colliders simples ligados a um ou dois bones;
- [x] selecionar o bone pelo viewport, destacá-lo e sincronizar `Start bone`/`End bone` (`Shift` + clique);
- [x] visualizar faces translúcidas dos colliders no viewport, com `alwaysOnTop` habilitado por padrão;
- [x] sugerir raio, comprimento e dimensões automaticamente ao trocar os bones, com opção de ajuste manual;
- [x] editar dimensões com `DragFloat` e atualizar o collider selecionado em tempo real, consolidando o undo ao terminar o arraste;
- [x] permitir visualizar a última pose autoral disponível e aplicar o offset local ao referencial do bone;
- [x] concluir a autoria para partes articuladas e sockets, usando o subset/pivô da parte e a transformação de bind do socket;
- [x] validar a autoria de sockets com `demon-1.msh` e confirmar o round-trip do `socketId` no MSH;
- [x] testar conversão direta de segmentos 3D para formas 2D no plano XY;
- persistir a autoria no `PHYSICS_RIG` do MSH ou SPT; não criar, ler ou migrar sidecars.

### Fase 1 - limites de renderização

- [x] introduzir uma fonte explícita de `RENDER_BOUNDS` local, calculada da geometria estática disponível;
- [x] preservar o fallback para `INFO_PHYSICS` quando não houver bounds explícitos;
- [x] adicionar validade, origem e invalidação de cache para bounds explícitos;
- [x] gerar um envelope inicial de poses esqueléticas a partir dos clips, pesos e perfis disponíveis;
- [x] persistir os bounds calculados pelo editor em `SECTION_RENDER_BOUNDS` do `.msh` quando solicitado;
- [x] impedir que o carregamento runtime recalcule envelopes de poses;
- [x] validar que saves ordinários não criam envelopes incompletos e que bounds obsoletos são descartados.
- [x] verificar manualmente em um smoke test gráfico que poses animadas nunca são ocultadas por bounds antigos.

Nesta primeira entrega, meshes estáticas recebem bounds geométricos explícitos no editor, durante
o salvamento do `.msh`. Para meshes esqueléticas animadas, o salvamento normal reutiliza bounds
persistidos ou mantém o fallback legado; o envelope de poses é uma operação explícita de editor,
pois pode custar tempo proporcional ao número de vértices, clips e perfis.
Quando a mesh foi modificada e o recálculo não foi solicitado, o editor descarta bounds antigos em
vez de reutilizá-los, preservando a segurança do frustum pelo fallback legado.
Meshes articuladas e faciais permanecem deliberadamente no caminho de `INFO_PHYSICS` até existir
um envelope dependente de seus deformadores. O envelope esquelético inicial amostra tempos de
chave e uma cadência uniforme dos clips, inclui os perfis de pesos e aplica uma margem
conservadora; se a avaliação falhar, o carregamento mantém o fallback legado.

A política de persistência é coberta por `testLib --skeletal-foundation-tests`, no teste
`testRenderBoundsPersistencePolicy()`. O teste valida a presença/ausência da seção v11 sem
depender de janela, GPU ou texturas externas. A inspeção visual de culling foi validada
manualmente com uma mesh esquelética animada; um teste gráfico automatizado continua sendo uma
melhoria opcional, não um bloqueador desta v1.

### Fase 2 - runtime de colliders dirigidos por pose

- [x] resolver targets de bones, partes e sockets por IDs estáveis em um adaptador runtime;
- [x] atualizar o backend somente quando a pose ou a definição resolvida mudar;
- [x] separar o ciclo de vida `create/update/destroy` do backend físico concreto;
- [x] materializar colliders suportados em corpos cinemáticos ou sensores Box2D;
- [x] atualizar transformações somente quando a pose, a transformação do objeto ou a definição mudar;
- [x] garantir identificação do collider nos callbacks;
- [x] medir custo com muitos bones e muitos personagens.
- [x] oferecer prévia no Physics Editor com seleção de clip e mapeamento direto XY;
- [x] separar `authority` e `bodyType` no modelo/runtime Lua, preservando `motion` como normalização transitória;
- [x] exercitar `part` e `socket` com meshes mockadas no teste de runtime;
- [ ] materializar colliders `dynamic` com pose inicial e ownership transferido ao solver;
- [ ] validar o mapeamento direto XY em uma cena de integração, usando um personagem do `/home/michel/TitanWork`;
- [ ] implementar e testar `categoryBits`, `maskBits` e `groupIndex`, além dos overrides físicos;
- [ ] validar o round-trip de `PHYSICS_RIG` e sua resolução após exportação/importação FBX via Blender.

O módulo [`rig_physics_runtime.lua`](../editor/rig_physics_runtime.lua) entrega a primeira ponte
runtime-neutral. O validador [`rig_physics_runtime_projection.lua`](../editor/rig_physics_runtime_projection.lua)
define o contrato de projeção Box2D. O adaptador [`rig_physics_box2d.lua`](../modules/rig_physics_box2d.lua) cria um
renderizável proxy oculto por collider, registra-o como corpo cinemático ou dinâmico conforme a
autoridade e sincroniza somente os colliders `pose` com a pose. Ele suporta projeções `xy`, `xz` e
`zy`, caixas e esferas diretamente, e aproxima cápsulas/cilindros por retângulos 2D. O adaptador
Lua já materializa `dynamic` sem reposicionar o corpo após a criação, mas a fixture real, o
writeback da mesh e a API definitiva do plugin ainda são pendências.
O runtime usa os relógios de animação e a transformação da mesh para evitar copiar a pose em frames
inalterados. `runtime:invalidate()` fica disponível para mudanças externas de pose que não avancem
um relógio, como uma pose autoral ou uma alteração manual de camada.

Cada estado resolvido também carrega uma identidade estável em `state.identity`. No adaptador Box2D,
essa identidade é anexada ao proxy como `proxy.rigPhysicsCollider`, com `colliderId`, `target`,
`targetEnd`, `shape` e `projection`; `proxy.rigPhysicsColliderId` é mantido como atalho. Assim,
callbacks registrados em `world:setContactListener(...)` podem identificar o collider sem depender
do nome visual do proxy. O helper `rig_physics_box2d.getColliderIdentity(body)` retorna essa tabela
ou `nil` para corpos que não pertencem ao sistema de rig physics. `options.rigId`, quando usado ao
criar o adaptador, também é propagado para a identidade.

O custo do runtime é acompanhado por `src/test-lib/rig_physics_runtime_test.lua`, executável com
o Lua incluído. A execução de referência é:

`bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/rig_physics_runtime_test.lua`

O benchmark usa 16 personagens, 32 bones, 24 colliders por personagem e separa 60
frames sem mudança de pose de 120 frames com pose alterada. O primeiro cenário confirma que o
cache não relê poses; o segundo mede o custo efetivo de resolver os colliders. Esse número é uma
baseline do resolvedor e do ciclo de vida do backend mockado, sem incluir o solver ou a criação
real de fixtures Box2D, que devem ser medidos posteriormente em uma cena de integração física.

### Fase 3 - persistência MSH

- [x] decidir que `PHYSICS_RIG` será uma seção v11 versionada e distinta de `SECTION_DETAIL_PHYSICS`;
- [x] definir o payload da seção, incluindo versão, IDs estáveis, target kind, endpoints, motion authority e parâmetros físicos;
- [x] atualizar os loaders e o writer;
- [x] expor a definição imutável no runtime e operações de leitura/escrita no `MESH_MBM_DEBUG`;
- [x] migrar o editor para salvar e carregar somente a seção `PHYSICS_RIG`, removendo a dependência e o fallback de sidecar;
- [x] preservar `INFO_PHYSICS` existente sem conversão destrutiva.

### Fase 4 - ragdoll, se necessário

- decidir autoridade entre solver e animação;
- definir joints, massa, limites e sincronização;
- tratar como projeto separado do sistema de hitboxes.

### Fase 5 - preparação para merge com `master`

- [ ] concluir o suporte a `dynamic` da v1 sem sobrescrever a transformação pelo runtime de pose;
- [x] implementar `attachRigPhysics` no plugin Box2D lendo `PHYSICS_RIG` do MSH ou SPT;
- [x] implementar o solver C++ nativo sem chamar módulos Lua durante o loop; o writeback de corpos dinâmicos para a mesh permanece fora deste milestone;
- [x] adicionar ao Physics Editor um preview externo do caminho nativo Box2D, executado em uma nova
      instância do `mini-mbm` a partir de um arquivo Lua temporário;
- [x] permitir salvar esse preview como uma cena Lua reproduzível, contendo mesh, clip, transform,
      facing e rotação selecionados no WorkTree;
- [x] validar no preview externo o caminho C++ de `attachRigPhysics`, incluindo as orientações
      `front/left/right/back` e a rotação Z explícita sem aplicação duplicada;
- [x] validar a criação de objetos temporários e o arraste por mouse joint no mesmo mundo Box2D;
- [x] validar `bone`, `part` e `socket` com fixtures locais pelo simulador nativo, sem alterar o TitanWork; o socket foi confirmado visualmente nos editores e no caminho `world:attachRigPhysics`;
- [x] remover `part` da autoria do Rig Physics no editor esquelético; assets com esse alvo devem ser recriados no Physics Editor durante o desenvolvimento;
- [x] adicionar no Physics Editor a autoria de `PHYSICS_RIG` para partes de meshes articuladas;
- [x] adicionar no Physics Editor a autoria de `PHYSICS_RIG` para partes de sprites articulados;
- [x] limitar a paleta de sprites articulados a retangulo, circulo, triangulo e capsula;
- [x] resolver partes articuladas nativas por `partId`, sem depender de nomes unicos entre frames;
- [x] estender `world:attachRigPhysics` para aceitar `SPRITE` articulado;
- [x] adicionar worktree de simulação Box2D para sprites articulados com mapeamento direto XY;
- [x] migrar o botão `Start rig simulation` do Physics Editor para `world:attachRigPhysics`, mantendo o desenho dos colliders em uma camada exclusiva do editor;
- [x] habilitar o mesmo worktree para parts estáticos e clips articulados, além dos clips esqueléticos;
- [ ] validar troca de clips esqueléticos com bones e sockets durante `attachRigPhysics`, preservando a identidade e a transformação de cada collider;
- [ ] validar animação articulada com alvos `part` de mesh e sprite durante `attachRigPhysics`, antes de considerar concluída a cobertura de troca de animações;
- [ ] executar a cena de integração Box2D real, cobrindo criação, atualização, contato, identidade e destruição;
- futura: validar o mapeamento direto XY no personagem de teste do TitanWork quando essa integração entrar na roadmap;
- [ ] validar `PHYSICS_RIG` no MSH após salvar/reabrir e após o fluxo FBX/Blender;
- [ ] executar a matriz final de build/teste com Lua, ImGui e Box2D habilitados;
- [ ] registrar a decisão final de performance a partir da baseline do benchmark.

## 10. Critérios de aceitação arquitetural

- uma mesh antiga mantém o mesmo frustum e a mesma física sem migração obrigatória;
- o frustum nunca depende da presença de um collider de gameplay;
- um collider pode ser identificado individualmente e associado ao bone/parte correto;
- a animação pode controlar colliders cinemáticos sem criar corpos dinâmicos incoerentes;
- um collider `dynamic` recebe a pose inicial e não é reposicionado pelo runtime enquanto o solver é a autoridade;
- filtros de categoria, máscara e grupo evitam contatos não desejados entre colliders;
- a alteração de um collider não altera silenciosamente o bounds visual;
- bounds obsoletos são invalidados ou substituídos por uma alternativa conservadora;
- skeleton, partes articuladas e sockets usam IDs estáveis;
- o editor esquelético consegue autorar colliders sem duplicar a lógica de avaliação de pose;
- o formato MSH mantém compatibilidade e validação explícita de versões.

## 11. Decisões e pendências

Decisões registradas:

- a v1 pretende suportar sensores, corpos cinemáticos e corpos dinâmicos; no estado atual somente o caminho de pose/cinemático está implementado e ragdoll permanece separado;
- `dynamic` será solver-owned depois da pose inicial e não receberá `setTransform` contínuo da animação;
- Rig Physics usa exclusivamente o mapeamento direto XY nesta entrega;
- o formato atual não persiste uma escolha de projeção; Rig Physics é sempre XY;
- um collider pode ter um alvo ou dois endpoints;
- o culling por bounds de renderização foi validado manualmente;
- sidecars `.msh.rigphysics.lua` não fazem parte da v1; `PHYSICS_RIG` embutido no MSH é a única persistência;
- o próximo milestone é validar a API nativa com fixtures Box2D reais, callbacks de identidade e o cenário do TitanWork.

Pendências que bloqueiam o merge:

- implementação e teste do caminho `dynamic`;
- teste real de fixtures Box2D, incluindo callbacks e destruição;
- teste do mapeamento direto XY no TitanWork;
- suporte a filtros, grupos e parâmetros físicos;
- round-trip de `PHYSICS_RIG` e compatibilidade de IDs após FBX/Blender;
- validação final de build, performance e documentação.

## 12. Extensão do Physics Editor por WorkTrees

Esta seção estende o plano original para transformar o `physic_editor.lua` em uma ferramenta de
autoria e teste com escopos explícitos. A extensão faz parte do caminho de validação da v1, mas não
altera a decisão arquitetural principal: bounds de renderização, `INFO_PHYSICS` e `PHYSICS_RIG`
continuam sendo dados distintos.

### 12.1 Diagnóstico do editor atual

O editor atual combina no mesmo painel e no mesmo menu:

- edição de `INFO_PHYSICS`;
- escolha entre visualização 2D e 3D;
- uma conversão implícita de formas 2D para formas consideradas 3D;
- simulação Box2D convencional;
- prévia Box2D de colliders ligados a rig;
- preparação de objetos temporários para o backend físico.

O booleano `bIs3d` é usado simultaneamente como estado da câmera, classificação do objeto e filtro
de formas disponíveis. Isso torna a UI ambígua e permite que uma mudança de viewport altere a
semântica da edição. A refatoração deve separar, no mínimo:

- `assetKind`: `sprite`, `mesh`, `skeletal_mesh`, `articulated_mesh` ou `unknown`;
- `activeWorktree`: o único WorkTree ativo;
- `editTarget`: `legacy_2d` ou `legacy_3d` para o contrato de `INFO_PHYSICS`;
- `presentationContext`: fluxo de apresentação/editor (`2dw` ou `3d`) e fluxo de simulação ativo;
- `capabilities`: resultado da detecção do asset e dos plugins disponíveis.

A câmera passa a ser uma ferramenta de navegação dentro de um contexto escolhido pelo tipo de
asset e pelo WorkTree. Ela não promove uma física 2D para 3D nem seleciona o backend de simulação.

### 12.2 WorkTrees e nomes

O nome recomendado para o WorkTree que projeta rig 3D em um mundo Box2D é **`Box2D Rig 2.5D`**.
Ele comunica o backend, a origem dos colliders e o objetivo 2.5D melhor que “Box2D simulation
2D.5”. “Projected Rig” pode ser usado como subtítulo, mas não como contrato persistido.

O editor deve apresentar somente um WorkTree ativo por vez. Os demais podem permanecer recolhidos,
mas seus controles, overlays, handles, simulações e callbacks de atualização ficam desabilitados.
Trocar de WorkTree deve executar uma transição explícita, equivalente aos padrões já usados em
`mesh_frame_editor.lua` e `skeletal_animation_editor.lua`:

1. parar e destruir a simulação e os proxies do WorkTree anterior;
2. esconder handles, linhas, faces translúcidas e marcadores que pertencem ao WorkTree anterior;
3. limpar estado temporário de seleção e edição;
4. selecionar o novo WorkTree e inicializar somente seus dados necessários;
5. reconstruir visualizações apenas quando o estado ou a seleção mudar.

O WorkTree não deve repetir `load`, `save`, `seek`, criação de corpos ou varreduras completas a cada
frame. A atualização contínua fica limitada ao que for realmente dependente da simulação, da pose
ou da interação corrente.

### 12.2.1 Contextos de apresentação

O editor não deve alternar o mesmo `sprite` ou `mesh` entre `2dw` e `3d` apenas mudando uma flag.
O tipo de coordenada é definido na criação do renderizável; uma troca exige reconstruir os objetos
visuais, suas linhas, handles, materiais auxiliares e câmera. Fazer isso repetidamente durante a
edição aumenta o risco de referências antigas, objetos duplicados e estados de seleção inválidos.

A solução recomendada é manter fluxos de apresentação explícitos:

- `editor_2d`: cria e atualiza os renderizáveis de edição em `2dw`;
- `editor_3d`: cria e atualiza os renderizáveis de edição em `3d`;
- `box2d_simulation`: cria seus próprios objetos temporários em `2dw`;
- `bullet3d_simulation`: cria seus próprios objetos temporários em `3d`;
- `rig_3d_with_2d_proxy`: mantém a mesh fonte em `3d` e os proxies projetados em `2dw`.

Para a v1, o tipo de asset escolhe o fluxo de edição e não há um botão genérico para converter a
mesma edição entre 2D e 3D:

- sprite autoral usa `editor_2d`;
- mesh estática, esquelética ou articulada usa `editor_3d`;
- o WorkTree Box2D Rig 2.5D usa deliberadamente os dois contextos, com objetos distintos;
- uma inspeção 3D de sprite, se necessária no futuro, será uma prévia explícita e não uma mudança
  do alvo físico.

Se uma versão futura precisar alternar contextos na mesma sessão, a troca deverá reconstruir o
contexto a partir de um documento autoral canônico e substituir o conjunto visual inteiro. Ela não
deve reaproveitar um renderizável criado com o tipo de coordenada anterior.

| WorkTree | Objetivo | Dados que pode alterar | Requisito de ativação |
|---|---|---|---|
| **Edição de Física** | Criar, editar e remover primitivas legadas | `INFO_PHYSICS` | asset com física legada editável |
| **Render Bounds** | Editar o envelope usado por seleção e frustum | `SECTION_RENDER_BOUNDS` | asset com bounds persistíveis |
| **Box2D Simulation** | Testar física 2D convencional | somente estado temporário do mundo | plugin Box2D e asset compatível |
| **Box2D Rig 2.5D** | Projetar rig 3D para fixtures Box2D | somente estado temporário; lê `PHYSICS_RIG` | mesh esquelética/articulada, seção `PHYSICS_RIG` e Box2D |
| **Box2D Rig - Sprite Articulado** | Projetar partes 2D articuladas para fixtures Box2D | somente estado temporário; lê `PHYSICS_RIG` | sprite articulado, seção `PHYSICS_RIG` e Box2D |
| **Bullet3D Simulation** | Testar dinâmica 3D | somente estado temporário do mundo | mesh 3D e plugin Bullet3D |

As simulações não salvam corpos, fixtures ou transforms de solver no asset. O WorkTree de rig
physics do editor esquelético continua sendo a origem de autoria de `PHYSICS_RIG`; o Physics Editor
apenas o consome para teste.

### 12.3 WorkTree `Edição de Física`

Este é o primeiro WorkTree e substitui o painel monolítico atual para a autoria de `INFO_PHYSICS`.
Ele não inicia simulação e não edita bounds de renderização.

Para sprites, o alvo é explicitamente 2D e a lista inicial permanece composta por retângulo,
retângulos triangulados, círculo, círculo triangulado e triângulo. Para meshes 3D, o alvo é
explicitamente 3D e a lista inicial contém cubo, esfera e poliedro convexo. O tipo de objeto e a
capacidade do asset decidem quais controles aparecem.

Não deve existir neste WorkTree um controle genérico “câmera 2D/câmera 3D” que promova um collider.
Sprites permanecem no fluxo `editor_2d`; meshes permanecem no fluxo `editor_3d`. Se uma conversão
entre modelos for necessária no futuro, ela deverá ser uma operação explícita, com confirmação e
contrato de conversão próprio. A navegação da câmera não muda `editTarget`.

Regras de persistência:

- alterações deste WorkTree escrevem somente `INFO_PHYSICS`;
- em sprites autorais, isso significa persistir a lista na `SECTION_DETAIL_PHYSICS` do próprio
  `.spt`/MSH com tipo `sprite`;
- uma forma legada não recebe `boneId`, `partId`, `socketId` ou projeção de rig;
- adicionar/remover uma forma não altera `RENDER_BOUNDS` automaticamente;
- o centro, dimensões e pontos editados devem continuar no espaço esperado pelo formato legado;
- o salvamento deve preservar formas existentes que não pertencem ao conjunto exibido, ou informar
  claramente qualquer conversão destrutiva antes de executá-la.

### 12.4 WorkTree `Render Bounds`

Este WorkTree edita exclusivamente o envelope usado para enquadramento, seleção e frustum. Ele não
é uma segunda página de `Edição de Física`.

A visualização deve exibir, no mínimo, `min`, `max`, `center`, extensão e a origem/validade atual
(`explicit`, `geometry`, `pose`, `legacy_physics` ou `conservative_fallback`). A representação
autoritativa continua sendo a definida pelo contrato MSH; `center` e extensão são derivados quando
isso for apropriado e devem permanecer coerentes com `min`/`max`.

O WorkTree deve oferecer:

- edição numérica e, quando suportado, handles do AABB;
- preview do volume e indicação de quando ele será usado pelo frustum;
- `Reset/Derive from geometry` sem tocar em `INFO_PHYSICS`;
- invalidação explícita de bounds antigos;
- integração com `Recalculate render bounds on save` como condição obrigatória e explícita.

Neste WorkTree, `Recalculate render bounds on save` não é uma preferência opcional: deve aparecer
marcada e bloqueada como verdadeira. O salvamento deve validar/recalcular e persistir
`SECTION_RENDER_BOUNDS`; abrir a tela não deve salvar nem alterar o asset. Caso o usuário faça uma
edição manual do AABB, o resultado editado deve ser validado e persistido como bounds explícitos,
sem ser silenciosamente substituído por um cálculo diferente.

Para um asset sem seção persistível ou sem cálculo seguro, o WorkTree fica desabilitado com a
razão apresentada ao usuário. O fallback para `INFO_PHYSICS` continua sendo decisão do runtime,
não uma cópia automática feita por este WorkTree.

### 12.5 WorkTree `Box2D Simulation`

Este WorkTree migra o fluxo hoje acessível por `Physics -> Simulate` para um espaço de teste
isolado. Ao entrar nele, o editor deve preparar uma simulação com chão estático e inserir o objeto
compatível usando a física 2D legada. O início automático é parte da UX solicitada, mas devem
existir também `Start`, `Stop` e `Reset` para tornar o ciclo de vida explícito e reproduzível.

O escopo inicial é:

- sprites e formas 2D baseadas em `INFO_PHYSICS`;
- adição de retângulo, círculo e triângulo de teste;
- câmera 2D de simulação separada da câmera de edição;
- limpeza garantida de corpos, objetos temporários, joints e callbacks ao sair do WorkTree;
- diagnóstico claro quando Box2D não está disponível ou quando o asset não tem uma representação
  2D compatível.

Esse WorkTree não deve carregar automaticamente a definição de `PHYSICS_RIG`. A entrada de rig tem
um propósito e regras de projeção diferentes e pertence ao WorkTree `Box2D Rig 2.5D`.

### 12.6 WorkTree `Box2D Rig 2.5D`

Este WorkTree é o teste de integração do recurso em desenvolvimento. Ele deve ser habilitado para
meshes esqueléticas e, posteriormente, para meshes articuladas que tenham um resolvedor equivalente.
Ao entrar, deve:

1. validar a seção `PHYSICS_RIG` e a existência de um clip;
2. criar o mundo Box2D, o chão e os proxies temporários;
3. usar o plano XY com mapeamento direto `(x,y)`;
4. iniciar o clip selecionado e atualizar os colliders somente quando a pose mudar;
5. mostrar a identidade de cada collider e o estado de suporte do seu tipo de corpo;
6. destruir toda a simulação ao sair, sem alterar a mesh ou a definição persistida.

O cenário de prévia é 3D: a mesh, o chão procedural e os proxies dos colliders são renderizados como
objetos `3d`. O Box2D continua sendo um solver 2D e recebe diretamente `(x,y)` da mesh. A
coordenada `z` não participa desta simulação. Isso evita interpretações diferentes para o chão,
shapes e colliders entre o editor e o runtime.

O chão procedural e os previews preenchidos continuam usando as primitivas 3D que já carregam sua
geometria física nativa. Como o plano é sempre XY, o chão de largura 500 é centrado em X, de -250
a +250, com Y constante; shapes e colliders usam a mesma orientação.

`Configured` usa o mapeamento direto XY e não altera o arquivo durante a simulação. O editor não
promete migração de arquivos experimentais anteriores que continham projeções alternativas; eles
devem ser recriados no formato atual durante esta fase de desenvolvimento.

O WorkTree deve distinguir `sensor`, `kinematic` e `dynamic`. O caminho `dynamic` da v1 deve
receber a pose inicial e transferir a autoridade ao solver; ele não pode continuar recebendo
`setTransform` a cada atualização da animação. Enquanto esse caminho ainda estiver pendente, o
controle deve aparecer como não disponível e informar o motivo, em vez de falhar durante a
simulação.

Para meshes articuladas, a mesma área poderá consumir colliders ligados a partes, subsets ou pivôs,
mas somente depois que a resolução desses alvos estiver definida. Não se deve usar `boneId` como
atalho para uma parte articulada.

Este será o WorkTree usado para o teste com o personagem do `/home/michel/TitanWork`. O teste deve
verificar o mapeamento XY direto, a criação das fixtures reais, contatos, identidade, destruição e
o comportamento de um collider dinâmico liberado ao solver.

O milestone atual normaliza cada collider internamente em `start` e `finish`. Um bone único usa
head/tail (ou um fallback equivalente); dois alvos usam os dois endpoints selecionados. A instância
da mesh também captura uma posição inicial temporária ao criar o runtime e calcula `deltaPosition`
quando a mesh se move. Esse delta é aplicado aos proxies, usando `X/Y` no Box2D e `Z` somente na
profundidade visual. Nada disso é gravado no arquivo do rig.

### 12.6.1 Política de transformações para Box2D Rig 2.5D

O Box2D Rig 2.5D possui um contrato explícito de projeção direta XY. Ele resolve a pose e os
endpoints em 3D, aplica as transformações suportadas e descarta a coordenada Z ao materializar a
fixture Box2D. A transformação física suportada é composta por:

- translação diferencial `X/Y` da mesh;
- rotação global `Z`, aplicada à posição e à orientação 2D dos colliders;
- orientação discreta `left/right`, representada por espelhamento no eixo X somente quando o
  collider é compatível com essa projeção;
- pose esquelética projetada diretamente de `globalMatrix` para `X/Y`; a profundidade absoluta ou
  relativa dos bones não é uma condição de rejeição.

A rotação visual `Y` usada pelo personagem do Titan para olhar para a esquerda ou para a direita
é aplicada aos endpoints 3D resolvidos antes da projeção. Assim, a posição do collider acompanha a
mesh quando ela muda de `front` para `left`, `right` ou `back`, mas o Box2D continua restrito ao
plano XY e descarta o Z depois dessa transformação. A rotação Y não cria uma nova profundidade nem
altera silenciosamente as dimensões da fixture Box2D. Portanto, `globalMatrix[15]`,
`tailOffset.z` e `offset.z` podem conter valores arbitrários sem tornar o rig incompatível.
`dimensions.z` continua disponível para uma simulação 3D, mas é ignorada pela fixture Box2D; a
largura e a altura 2D usam `dimensions.x` e `dimensions.y`. A composição visual da mesh respeita
a composição usada para alinhar o runtime é primeiro a rotação Y do facing e depois a rotação Z
lógica do mundo 2D. A mesh recebe a decomposição Euler dessa composição, pois a ordem nativa dos
campos Euler do engine não representa diretamente essa sequência. A posição usa a transformação
3D completa, mas o ângulo da fixture é calculado somente
no plano XY e nunca recebe rotação X ou Y. A interface exibe esse último valor em graus, mas o
runtime mantém radianos internamente.

Para sprites articulados, o Physics Editor também oferece edição direta na viewport do collider
selecionado: o círculo pode alterar o raio, o retângulo pode alterar largura e altura pelos cantos
e o triângulo pode alterar seus três pontos. Triângulos antigos sem pontos explícitos continuam
usando a geometria derivada de largura e altura.

O editor deve rejeitar somente dados que não possam ser materializados no contrato direto XY,
como shapes não suportados, targets inexistentes ou rotações locais incompatíveis. A validação não
deve exigir que um bone esteja em `Z=0`, nem comparar largura e profundidade do cubo para decidir
se a simulação Box2D pode iniciar. O mesmo `PHYSICS_RIG` continua válido para Bullet3D.

O editor deve expor quatro estados distintos: `front` (`Y=0`), `left` (`Y=-90 deg`), `right`
(`Y=+90 deg`) e `back` (`Y=180 deg`). O estado inicial é sempre `front` quando a mesh não possui
rotação Y. `right` não é o nome do estado neutro; ele representa explicitamente uma orientação
lateral e passa pelo mesmo validador de `left`. `back` é uma inversão no plano frontal e usa o
mesmo perfil de compatibilidade de `front`. A compatibilidade é global: o rig precisa ser seguro
para uma futura troca de orientação, mesmo quando a simulação atual estiver em `front`.

As rotações produzidas pela animação esquelética são uma fonte diferente da transformação global
da mesh. O runtime deve usar as matrizes globais da pose para resolver head/tail, centro e ângulo
de cada collider. Rotações dos ossos dentro do plano XY são suportadas; inclinações relevantes
para fora desse plano devem gerar aviso ou ser rejeitadas pelo WorkTree, não ser convertidas por
uma aproximação silenciosa.

Não haverá suporte a rotações físicas arbitrárias `X/Y` nesse WorkTree. O modo lateral é uma
variante discreta, aceita apenas após o validador confirmar que os colliders são invariantes ou
compatíveis com a projeção. Quando a simulação exigir profundidade, inclinação real ou contato 3D,
o asset deve usar o WorkTree `Bullet3D Simulation`.

Permanece pendente expor no editor a transformação inicial temporária, com posição visual `X/Y/Z`,
rotação física `Z` e orientação `left/right`. A posição `Z` continua sendo apenas visual e não é
enviada ao Box2D. Nada dessa transformação temporária deve ser salvo no rig.

### 12.7 WorkTree `Bullet3D Simulation`

Este WorkTree é separado do Box2D e deve ser habilitado somente quando o plugin Bullet3D estiver
carregado e o asset for uma mesh 3D. A cena inicial deve conter:

- plano XYZ ou chão 3D estático;
- mesh selecionada como corpo de teste;
- adição de cubo e esfera dinâmicos;
- visualização de gravidade, escala, estado de execução e reset;
- contatos e ray cast somente como instrumentos de diagnóstico, quando necessários.

O binding atual suporta corpos estáticos, dinâmicos, cinemáticos e `dynamic character`, além de
fricção, massa, velocidade, forças, impulsos e callbacks. O editor deve começar usando somente o
subconjunto validado para o smoke test e não duplicar controles que o binding não expõe.

Uma pirâmide 3D não deve ser tratada como se fosse o triângulo 2D do WorkTree Box2D. Como esse
tipo de forma ainda não está implementado e não faz parte desta extensão, ele fica explicitamente
fora do escopo do WorkTree `Bullet3D Simulation`. Não será criado proxy, forma aproximada ou nova
API para a pirâmide neste milestone.

O WorkTree não grava a forma de teste no `INFO_PHYSICS` da mesh. Autoria de colliders legados e
simulação são operações distintas.

### 12.8 Matriz de disponibilidade por objeto

| Asset carregado | Edição de Física | Render Bounds | Box2D Simulation | Box2D Rig 2.5D | Bullet3D Simulation |
|---|---:|---:|---:|---:|---:|
| Sprite 2D | 2D | conforme suporte de persistência | sim | não | não |
| Mesh 3D estática | 3D | sim | somente se houver projeção 2D explícita | não | sim, com plugin |
| Mesh esquelética | 3D legada | sim | não como atalho de rig | sim, com `PHYSICS_RIG` | sim, com plugin |
| Mesh articulada | 3D legada | conforme envelope disponível | não como atalho de rig | depois do resolvedor de partes | sim, com plugin |
| Asset inválido/sem suporte | desabilitado | desabilitado | desabilitado | desabilitado | desabilitado |

Cada item desabilitado deve ter uma mensagem curta explicando o requisito ausente: tipo de asset,
plugin, seção `PHYSICS_RIG`, clip, seção de bounds ou resolvedor de partes. A UI não deve simplesmente esconder
uma capacidade que o usuário espera encontrar.

### 12.9 Fase 6 - refatoração e testes do Physics Editor

#### Fase 6A - contrato de capacidades e shell de WorkTrees

- [ ] mapear o asset carregado para `assetKind` e `capabilities`;
- [ ] substituir o estado semântico baseado apenas em `bIs3d` por `activeWorktree`, `editTarget`
  e `presentationContext`;
- [ ] separar o documento autoral normalizado dos renderizáveis de `editor_2d`, `editor_3d` e das
  simulações;
- [ ] implementar a transição de WorkTree com cleanup idempotente;
- [ ] garantir que apenas o WorkTree ativo desenhe controles e execute atualizações;
- [ ] adicionar um smoke test Lua para abrir/fechar cada WorkTree sem deixar simulação ou overlay
  vivo.

#### Fase 6B - separação de `Edição de Física`

- [ ] preservar a edição 2D de sprites sem promover o asset pela câmera;
- [ ] preservar a edição 3D de meshes com cubo, esfera e poliedro convexo;
- [ ] separar os construtores e validadores 2D/3D;
- [ ] validar que o salvamento altera somente `INFO_PHYSICS`;
- [ ] validar que `RENDER_BOUNDS` e `PHYSICS_RIG` não são alterados por essa tela.

#### Fase 6C - WorkTree `Render Bounds`

- [x] extrair o editor de AABB para o WorkTree próprio;
- [x] mostrar min/max, centro, extensão, origem e validade;
- [x] conectar reset/derivação da geometria e preview ao contrato existente de bounds;
- [x] manter `Recalculate render bounds on save` explícito e sempre verdadeiro neste WorkTree;
- [x] sincronizar preview e handles 2D com o zoom do sprite;
- [x] permitir redimensionamento direto pelos quatro cantos do retângulo 2D;
- [x] impedir que DragFloat, zoom ou outros eventos da janela ImGui atinjam a viewport;
- [x] manter o marcador amarelo do centro do AABB restrito à `Edição de Física`;
- [x] recalcular a geometria ao solicitar `Resetar / derivar da geometria`;
- [x] permitir redimensionar a janela sem expandir horizontalmente os campos internos;
- [x] em sprites 2D, exibir e editar somente XY; manter Z zerado no payload comum de bounds;
- [x] localizar os rótulos em português/inglês; o nome canônico permanece `Render Bounds`,
      apresentado como `Limites de Renderização` em português;
- [ ] executar regressão de frustum com mesh pivotada fora do centro, incluindo o caso de `y=0`.

#### Fase 6D - WorkTree `Box2D Simulation`

- [x] migrar o fluxo normal de `Physics -> Simulate` para o WorkTree;
- [x] iniciar automaticamente ao entrar e oferecer `Start/Stop/Reset`;
- [x] garantir cleanup ao trocar de WorkTree, carregar outro asset ou fechar o painel;
- [x] manter o estado da simulação temporário, sem salvar corpos ou fixtures no asset;
- [x] oferecer seleção de retângulo, círculo, triângulo ou sprite atual, com inserção no centro
      da viewport e inserção contextual pelo botão direito;
- [x] parametrizar dimensões com `DragFloat` por tipo e escala inicial do sprite em `1.0`;
- [ ] validar sprites e formas legadas com fixtures reais Box2D;
- [ ] manter `PHYSICS_RIG` fora desse caminho.

#### Fase 6E - WorkTree `Box2D Rig 2.5D`

- [x] separar a prévia atual de rig do menu de simulação comum;
- [x] validar a definição transitória de `PHYSICS_RIG`, o clip, o mapeamento XY e a identidade dos colliders antes de criar o mundo;
- [x] manter a mesh, o chão e os proxies em uma cena 3D, com Box2D restrito ao plano projetado;
- [x] separar coordenadas `physicsPosition` e `renderPosition` no runtime;
- [x] manter a câmera 3D e o chão no plano XY, sem conversão de eixos;
- [x] derivar o chão procedural dos bounds XY, sem carregar mesh externa;
- [x] normalizar definições experimentais para `xy` durante a transição, sem introduzir novas projeções;
- [x] desenhar chão e colliders preenchidos com a mesma orientação XY;
- [x] normalizar colliders em endpoints internos, usando head/tail para um bone único;
- [x] capturar a posição inicial temporária da mesh e aplicar o delta de translação aos proxies;
- [x] oferecer retângulo, círculo e triângulo temporários com dimensões editáveis;
- [x] permitir adicionar no centro por botão e no plano projetado por clique direito;
- [x] confirmar a criação no `onTouchUp` e cancelar quando o gesto moveu a câmera;
- [x] selecionar e arrastar shapes temporários com mouse joint no plano projetado;
- [x] selecionar e arrastar a personagem na view 3D, aplicando sua posição diferencial ao runtime;
- [x] restaurar a posição inicial temporária da mesh ao parar, resetar ou sair da simulação;
- [x] definir a política de rotação: `Z` físico, `Y` transforma endpoints antes da projeção XY e `X`/`Y` do Box2D permanecem no plano direto;
- [x] validar a projeção direta XY sem rejeitar profundidade Z ou `dimensions.z`;
- [x] distinguir explicitamente os modos `front`, `left`, `right` e `back` no editor;
- [x] validar novamente toda troca de orientação durante a simulação antes de aplicá-la;
- [x] criar a ação `Run native Box2D preview` no WorkTree, com atalho `F5`, sem exigir alterações no TitanWork;
- [x] oferecer `Save native Box2D preview as...` para reproduzir a validação fora do editor;
- [x] permitir adicionar um cubo projetado a partir do botão direito, usando dimensões editáveis
      ou as dimensões do collider selecionado;
- [x] permitir arrastar objetos temporários no editor e no preview externo com mouse joint;
- [x] permitir trocar o clip esquelético e executar, pausar ou resetar sua animação enquanto a
      simulação Box2D está em execução, sem recriar o mundo nem reanexar o rig;
- [x] explicitar no preview os valores padrão da interface `attachRigPhysics` e adicionar
      deslocamento simples da câmera por `A/D/W/S`;
- [x] aprovar o preview externo como validação da simulação nativa C++ do plugin Box2D;
- [ ] validar o preview externo com fixtures de bone, parte articulada e socket;
- [x] adicionar controles temporários de posição visual, rotação Z e orientação `left/right`;
- [ ] validar poses esqueléticas e rotações locais somente quando produzirem dados incompatíveis com o contrato direto XY;
- [ ] decidir e implementar `dynamic` com ownership do solver em um PR separado; esta entrega não
      habilita writeback para a animação nem comportamento ragdoll;
- [ ] testar filtros, parâmetros físicos, contatos e destruição;
- [ ] testar `PHYSICS_RIG` após salvar/reabrir e após importação/exportação FBX via Blender.

#### Fase 6F - WorkTree `Bullet3D Simulation`

- [ ] carregar Bullet3D somente quando o plugin estiver disponível;
- [ ] criar plano XYZ, mesh, cubo e esfera de teste;
- [ ] validar transformações, gravidade, reset, contatos e cleanup;
- [ ] manter a pirâmide 3D fora da UI e do contrato desta entrega;
- [ ] manter qualquer limitação do binding visível no diagnóstico do WorkTree.

#### Fase 6G - aceitação da refatoração

- [ ] nenhum WorkTree ativo deixa corpos, callbacks, linhas ou faces do WorkTree anterior;
- [ ] mudar a câmera não muda o tipo de física nem o arquivo de persistência;
- [ ] cada WorkTree salva somente o contrato que lhe pertence;
- [ ] os testes Lua passam com o interpretador bundled;
- [ ] a matriz manual cobre sprite 2D, mesh 3D, mesh esquelética e mesh articulada;
- [ ] a cena Box2D real do TitanWork e o smoke test Bullet3D são executados antes do merge.

### 12.10 Critérios de aceite desta extensão

- o usuário identifica visualmente qual WorkTree está ativo e quais estão indisponíveis;
- `Edição de Física` não contém controles de simulação nem edição de bounds;
- `Render Bounds` não cria, remove ou redimensiona colliders físicos;
- `Box2D Simulation` não interpreta automaticamente `PHYSICS_RIG`;
- `Box2D Rig 2.5D` é a única rota do Physics Editor que transforma colliders de bones/partes em
  proxies Box2D;
- `Bullet3D Simulation` não reutiliza a semântica de projeção 2D;
- a câmera é apenas viewport;
- a saída de cada simulação é temporária e o salvamento permanece explícito;
- limitações de backend, inclusive `dynamic` pendente e pirâmide 3D fora do escopo, aparecem antes
  da execução e não como erro tardio do loop.

