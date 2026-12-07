# Plano de física vinculada a rig e limites de renderização

Status: **bounds de renderização, editor de rig physics, runtime neutro e adaptador Box2D cinemático implementados; dynamic, integração Box2D real e round-trip FBX/Blender ainda são pendências da v1**.

O primeiro protótipo editor-side da Fase 0 está em [`rig_physics_model.lua`](../editor/rig_physics_model.lua), com worktree integrado ao [`skeletal_animation_editor.lua`](../editor/skeletal_animation_editor.lua). Ele valida definições backend-neutral e carrega/grava o sidecar `.rigphysics.lua`. O runtime opcional está em [`rig_physics_runtime.lua`](../modules/rig_physics_runtime.lua), e o primeiro adaptador concreto em [`rig_physics_box2d.lua`](../modules/rig_physics_box2d.lua). O [`physic_editor.lua`](../editor/physic_editor.lua) oferece uma prévia Box2D para meshes esqueléticas: carrega um clip, usa as projeções autorais do sidecar ou aplica XY/XZ/ZY apenas à simulação.

## 1. Decisão principal

Separar três conceitos que hoje compartilham `INFO_PHYSICS`:

1. **Limites de renderização** (`RENDER_BOUNDS` ou `VISIBILITY_BOUNDS`): usados pelo AABB, seleção, enquadramento e frustum.
2. **Física estática legada** (`INFO_PHYSICS`): mantida para compatibilidade com assets e APIs existentes.
3. **Física vinculada a rig** (`PHYSICS_RIG`): descrições de colliders ligados a bones, partes articuladas ou sockets.

O frustum deve consultar somente os limites de renderização. Um collider físico nunca deve ser a única fonte de verdade para decidir se uma mesh animada será desenhada.

## 2. Motivação e estado atual

`INFO_PHYSICS` contém listas de cubos, esferas, triângulos e poliedros, sem identidade ou vínculo com bone, parte, subset ou pivot ([`physics.h`](../include/core_mbm/physics.h)).

Atualmente, `RENDERIZABLE::updateAABB()` deriva o AABB de `getInfoPhysics()` ([`renderizable.cpp`](../src/core_mbm/renderizable.cpp)), e `CORE_MANAGER` atualiza esse AABB antes de consultar `isOnFrustum()` ([`core-manager-common.cpp`](../src/core_mbm/core-manager-common.cpp)). O frustum testa o AABB resultante, não as formas individuais ([`frustum.cpp`](../src/core_mbm/frustum.cpp)).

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
- regra de projeção para 2D;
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
| `kinematic` | Animação ou código externo | Caminho principal para colliders que acompanham a pose |
| `dynamic` | Solver Box2D | Entra na v1 com pose inicial e ownership transferido ao solver |
| `character` | Solver, variante dinâmica com rotação fixa | Pode ser tratado como perfil de `dynamic`, se necessário pelo gameplay |

`follow_pose` e `kinematic` continuam representando a intenção de acompanhar a pose; o adaptador
Box2D deve materializá-los como corpos cinemáticos. `sensor=true` pode ser combinado com qualquer
corpo suportado e indica que contatos devem ser reportados sem resposta física.

Um corpo Box2D realmente dinâmico não deve ser reposicionado pela animação a cada frame, porque o solver deixa de ser a autoridade sobre a transformação.

### 5.2 Dynamic dirigido pelo solver

`dynamic` será suportado na v1, mas com uma regra diferente de `follow_pose`: a pose fornece a
transformação inicial e, depois da criação, o runtime não deve chamar `setTransform` a cada frame.
O solver passa a ser a autoridade do corpo. A sincronização do resultado dinâmico de volta para a
pose da mesh, inclusive a definição de joints entre bones, não faz parte deste milestone.

Essa separação permite usar um collider dinâmico para objetos que nascem anexados a uma pose e
depois são liberados para a simulação, sem prometer um ragdoll completo.

### 5.3 Ragdoll ou física dirigida pelo solver

Cada segmento pode ter um corpo físico, joints e restrições, e o resultado físico pode alimentar a pose do skeleton. Esse é um projeto posterior, com requisitos próprios de estabilidade, ownership da pose, joints, massa, limites angulares e sincronização.

O primeiro MVP de colliders vinculados a bones não deve prometer ragdoll.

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

### 7.2 Skeletal Animation Editor

Deve ser o editor principal para colliders de bones, pois já possui skeleton, seleção, pose, clips e timeline. O usuário deve poder:

- selecionar um bone ou dois endpoints;
- escolher a forma física;
- definir espessura, raio, comprimento e offset;
- visualizar bind pose, pose atual ou clip amostrado;
- alternar entre visualização da mesh, bounds e colliders;
- salvar e desfazer a definição do rig de forma transacional.

### 7.3 Editor articulado

Deve oferecer a mesma ideia usando `partId`, subset e pivot como referências. A UI pode compartilhar o modelo e a visualização, mas não deve presumir que bone e parte articulada tenham a mesma semântica.

### 7.4 Política de recálculo no salvamento

A opção `Recalculate render bounds on save` deve aparecer somente em editores que geram ou
alteram a geometria/frame que pode ser usada pelo cálculo atual de bounds. Nesta fase ela está
disponível no editor esquelético, no `mesh_debug`, no `mesh_frame_editor`, no `sprite_maker`, no
`image_mesh_editor`, no `font_maker` e no `particle_editor`.

Editores de física estática, textura, shader e material não devem oferecer essa opção: suas
alterações não mudam o envelope visual. Editores faciais e articulados também permanecem sem a
opção enquanto o cálculo não amostrar seus deformadores; ao exportar uma mesh modificada, devem
descartar bounds persistidos potencialmente obsoletos, mantendo o fallback seguro para
`INFO_PHYSICS`.

O estado da opção é uma preferência da sessão do editor, não parte do asset. O padrão é desligado
para evitar pausas inesperadas em salvamentos comuns. O cálculo só é executado quando o usuário o
solicita explicitamente.

## 8. Persistência no MSH

`SECTION_DETAIL_PHYSICS` deve continuar representando os volumes legados/estáticos. O formato MSH v11 já possui seções próprias para skeleton, animação, partes articuladas e sockets ([`header-mesh.h`](../include/core_mbm/header-mesh.h), [`mesh-v11-format.md`](mesh-v11-format.md)).

Depois de validar o modelo no editor, a persistência recomendada é uma seção dedicada de colliders de rig. Uma seção genérica pode atender bones, partes e sockets por meio de um tipo de alvo, evitando formatos duplicados.

O formato deve guardar definições autorais e IDs estáveis, nunca identificadores de corpos do Box2D/Bullet.

Durante o protótipo, é aceitável manter a definição em um arquivo de projeto Lua ou sidecar. Isso permite validar UX, coordenadas, performance e política de runtime antes de congelar uma nova seção MSH.

O sidecar precisa de um teste de round-trip: criar, salvar, fechar, reabrir e comparar todas as
definições do `PHYSICS_RIG`. Também deve ser testado junto do fluxo FBX/Blender. O sidecar não é
embutido no FBX; o importador pode preservar nomes e hierarquia, mas IDs numéricos de bones podem
mudar entre importações. Antes do merge, é necessário verificar se o mesmo asset mantém os IDs ou
definir uma remapagem por nome/caminho canônico. Não se deve considerar o fluxo FBX/Blender
compatível apenas porque o `.msh` foi exportado com sucesso.

Os loaders v11 de runtime e de edição precisam reconhecer explicitamente qualquer nova seção; o formato atual rejeita seções desconhecidas nos loaders completos.

## 9. Fases sugeridas

### Fase 0 - protótipo de dados

- [x] definir o modelo Lua de `PHYSICS_RIG` (protótipo inicial em `editor/rig_physics_model.lua`);
- [x] usar IDs estáveis de bones no primeiro worktree;
- [x] carregar/gravar o protótipo em sidecar junto com o editor esquelético;
- [x] criar, atualizar, remover e desfazer colliders simples ligados a um ou dois bones;
- [x] selecionar o bone pelo viewport, destacá-lo e sincronizar `Start bone`/`End bone` (`Shift` + clique);
- [x] visualizar faces translúcidas dos colliders no viewport, com `alwaysOnTop` habilitado por padrão;
- [x] sugerir raio, comprimento e dimensões automaticamente ao trocar os bones, com opção de ajuste manual;
- [x] editar dimensões com `DragFloat` e atualizar o collider selecionado em tempo real, consolidando o undo ao terminar o arraste;
- [x] permitir visualizar a última pose autoral disponível e aplicar o offset local ao referencial do bone;
- [x] estender a autoria para partes articuladas e sockets, usando o subset/pivô da parte e a transformação de bind do socket;
- [x] testar conversão de segmentos 3D para formas 2D, com preview de círculos, caixas e cápsulas compostas para XY/XZ/ZY;
- não alterar ainda o formato MSH.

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
- [x] oferecer prévia no Physics Editor com seleção de clip e projeção configurada ou sobrescrita para XY/XZ/ZY;
- [ ] materializar colliders `dynamic` com pose inicial e ownership transferido ao solver;
- [ ] validar projeções XY/XZ/ZY em uma cena de integração, usando um personagem do `/home/michel/TitanWork`;
- [ ] implementar e testar `categoryBits`, `maskBits` e `groupIndex`, além dos overrides físicos;
- [ ] validar o round-trip do sidecar e sua resolução após exportação/importação FBX via Blender.

O módulo [`rig_physics_runtime.lua`](../modules/rig_physics_runtime.lua) entrega a primeira ponte
runtime-neutral. O adaptador [`rig_physics_box2d.lua`](../modules/rig_physics_box2d.lua) cria um
renderizável proxy oculto por collider, registra-o como corpo cinemático/sensor e sincroniza sua
transformação com a pose. Ele suporta projeções `xy`, `xz` e `zy`, caixas e esferas diretamente, e
aproxima cápsulas/cilindros por retângulos 2D. Colliders `dynamic` continuam rejeitados até que a
implementação da v1 seja concluída com a autoridade do solver definida acima; o protótipo atual
ainda os rejeita e o proxy não altera `INFO_PHYSICS` da mesh original.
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

- [x] definir seção v11 versionada;
- [x] atualizar os dois loaders e o writer;
- [x] migrar o editor para salvar a seção;
- [x] preservar `INFO_PHYSICS` existente sem conversão destrutiva.

### Fase 4 - ragdoll, se necessário

- decidir autoridade entre solver e animação;
- definir joints, massa, limites e sincronização;
- tratar como projeto separado do sistema de hitboxes.

### Fase 5 - preparação para merge com `master`

- [ ] concluir o suporte a `dynamic` da v1 sem sobrescrever a transformação pelo runtime de pose;
- [ ] executar a cena de integração Box2D real, cobrindo criação, atualização, contato, identidade e destruição;
- [ ] validar XY/XZ/ZY no personagem de teste do TitanWork;
- [ ] validar sidecar Lua após salvar/reabrir e após o fluxo FBX/Blender;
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

- a v1 suporta sensores, corpos cinemáticos e corpos dinâmicos; ragdoll permanece separado;
- `dynamic` é solver-owned depois da pose inicial e não recebe `setTransform` contínuo da animação;
- a projeção 2D é configurável entre XY, XZ e ZY;
- um collider pode ter um alvo ou dois endpoints;
- o culling por bounds de renderização foi validado manualmente;
- o sidecar Lua continua sendo a persistência provisória do `PHYSICS_RIG` até que o contrato MSH seja congelado.

Pendências que bloqueiam o merge:

- implementação e teste do caminho `dynamic`;
- teste real de fixtures Box2D, incluindo callbacks e destruição;
- teste de projeção XY/XZ/ZY no TitanWork;
- suporte a filtros, grupos e parâmetros físicos;
- round-trip do sidecar e compatibilidade de IDs após FBX/Blender;
- validação final de build, performance e documentação.

