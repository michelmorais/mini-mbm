# Estudo: ownership de controle para interação de animação

**Status:** proposta para avaliação; ainda não implementada nem aprovada como API.

## Objetivo

Este estudo avalia como uma interação coreografada poderia assumir temporariamente os atores
envolvidos, coordenando controle de gameplay, transformação, animação e física. O caso de uso
principal é uma sequência ensaiada entre personagens em um jogo que também usa controles de
jogador, IA e Box2D.

A proposta não pretende pausar a cena inteira. Ela investiga uma forma de reservar os atores da
interação e de tornar explícita a transferência de controle entre o jogo, o plugin e a física.

## Comportamento atual

O ciclo atual de atualização é, em termos simplificados:

```text
eventos de entrada -> lógica da cena -> física e áudio -> plugin onLoop -> renderização
```

`CORE_MANAGER::update()` chama a lógica da cena antes de `updatePhysis()` e dos callbacks
`PLUGIN::onLoop()` ([`core-manager-common.cpp`](../src/core_mbm/core-manager-common.cpp),
[`plugin-callback.h`](../include/core_mbm/plugin-callback.h)). O plugin de interação avança a
timeline em `onLoop()` e aplica transformações aos meshes ([`interaction-animation-lua.cpp`](../plugins/interaction-animation/interaction-animation-lua.cpp)).

No Box2D, a atualização de corpos não está conectada ao plugin de interação. Para corpos não
estáticos, o wrapper copia a posição e o ângulo do body para o renderizável antes de executar o
solver ([`box-2d-wrap.cpp`](../plugins/box2d/box-2d-wrap.cpp)). Isso permite que o estado físico e
a pose escrita pela interação divirjam. O loop do jogo também continua executando seus controles
e pode escrever no mesmo mesh ou body.

Meshes avançam suas animações durante a preparação/renderização ([`mesh.cpp`](../src/render/mesh.cpp)).
O jogo e a interação podem, portanto, disputar a seleção e o estado dos clips se ambos tentarem
controlar a animação do mesmo ator.

A documentação atual define a interação como independente de Box2D e Bullet: ela altera os meshes,
enquanto colisões e regras de gameplay ficam com o jogo ([`interaction-animation.md`](interaction-animation.md)).
Esse contrato descreve o comportamento existente; este estudo avalia uma possível integração futura.

## Princípio proposto: lease de controle por ator

Ao iniciar, a interação solicita ownership temporário dos meshes associados aos seus atores. Um
lease identifica quem controla o ator e quais canais estão reservados. O lease é liberado em
término natural, cancelamento, reinício, falha de inicialização ou encerramento da cena.

Os canais considerados são:

| Canal | Efeito durante a interação | Quem precisa respeitar o lease |
|---|---|---|
| Gameplay | O controlador do personagem não aplica input nem decisões de IA ao ator reservado. | Controladores do jogo |
| Transformação | A pose da timeline é a autoridade para posição, rotação e escala. | Engine, plugin e código de jogo que move o ator |
| Animação | A interação pode tocar seus clips sem disputa com a seleção de animação do gameplay. | Engine, plugin e controlador de animação do jogo |
| Física | O body acompanha a pose coreografada e não publica uma pose anterior sobre o mesh. | Adaptador do backend de física |

O lease seria associado ao ator/mesh por estado interno da Engine, sem adicionar armazenamento
mutável público ao `MESH`. Um controlador de gameplay teria uma consulta simples para decidir se
pode agir sobre o ator. O plugin seria autorizado a atualizar os canais que adquiriu.

### Limite de enforcement

A Engine não pode inferir que um trecho arbitrário de `scene:onLoop()` ou C++ customizado está
controlando um personagem. A primeira versão precisa de cooperação dos controladores do jogo: eles
consultam o lease antes de aplicar movimento, ataques e mudanças de estado.

Os sistemas integrados da Engine podem respeitar o ownership diretamente. A escrita arbitrária do
jogo só pode ser bloqueada de forma completa se todas as mutações relevantes passarem por APIs
guardadas por ownership. Referências mutáveis e chamadas diretas existentes dificultam essa
garantia. Por isso, “lease exclusivo” deve significar enforcement nos subsistemas participantes e
um contrato explícito para o gameplay, não uma pausa automática de todo código da cena.

## Alternativas discutidas

### Máscara de ownership no `RENDERIZABLE`

A ideia de manter o estado perto do objeto é atraente: `RENDERIZABLE` já é a referência comum para
mesh, sprite e outros objetos, e `MESH` herda dele. O estado, porém, deveria ficar na implementação
privada de `RENDERIZABLE`, acessível por métodos controlados. Um campo público `int` adicionaria
armazenamento mutável ao header público, contrariando a direção PIMPL da Engine.

Uma máscara única mistura recursos diferentes. A física pode dirigir posição e rotação enquanto o
gameplay escolhe animações; durante a interação, outro sistema precisa assumir os dois. Isso pede
ownership por canal, por exemplo transformação e animação. Além disso, uma máscara de bits responde
“quais classes podem escrever?”, mas não resolve sozinha conflito, prioridade ou transferência
exclusiva entre dois escritores.

No exemplo proposto, se Box2D acrescenta seu bit e mantém o bit da Engine, depois a interação
remove somente o bit da Engine, Box2D continua autorizado a escrever posição/rotação. O sistema
precisaria transferir ou suspender especificamente esse canal de física; somar/remover bits sem
uma regra de autoridade não garante a posse exclusiva pretendida.

Os identificadores atuais de `plugin_stamp_userdata()` não devem ser usados como bits de owner:
eles identificam uma categoria/metatable de userdata para validação Lua, e vários plugins começam
com o mesmo valor local. Um owner de execução precisaria ser um token/handle próprio, ou uma
enumeração fixa de participantes internos com limites documentados.

Também é preciso distinguir o autor da chamada. `mesh:playSkeletalAnimation()` e
`ANIMATION_MANAGER::setAnimation()` são APIs da Engine chamadas pelo gameplay e pelo plugin; o
método não sabe quem iniciou a chamada. O plugin de interação teria de apresentar um token de
ownership, e o gameplay teria de passar por uma consulta ou API que respeite esse token. Para
transformação, só proteger `setPosition()` também não basta: Box2D escreve atualmente através das
referências mutáveis de `getPosition()` e `getAngle()`.

Isso torna “Engine” um owner ambíguo: o core executa o método, mas a intenção de escolher o clip
pode vir do gameplay. Se toda chamada via binding Lua for classificada como Engine, retirar o owner
Engine bloqueia tanto o jogo quanto a interação; mantê-lo permite que ambos disputem a animação.

**Avaliação:** `RENDERIZABLE` parece um lugar razoável para guardar estado privado por objeto, mas
um único `int ownership` público não representa a política necessária. Se esse caminho for
escolhido, a unidade mais clara é um lease por canal com owner opaco, mantendo animação e
transformação separadas.

### Listas de atualização/renderização no `CORE_MANAGER`

`CORE_MANAGER::render()` controla quais objetos preparados são desenhados. `setEnableRender(false)`
remove um renderizável do caminho de desenho, mas não suspende `scene:onLoop()`, o body registrado
no Box2D nem chamadas diretas do jogo. A física percorre seus próprios registros em
`updatePhysis()`; a lógica da cena é uma chamada à cena, sem associação genérica entre personagens
e objetos renderizáveis.

Uma lista ou registro central pode ajudar a Engine a omitir sua própria atualização de animação ou
a ordenar fases de sistema. Por si só, não suspende os controles de gameplay nem transfere a
autoridade de um body. Portanto, isso pode apoiar a solução, mas não substitui ownership por ator.

### Clones temporários dos meshes

Um clone visual separaria a pose da interação do renderizável que o gameplay usa. Isso pode servir
para uma cena puramente visual, desde que o jogo também decida o que acontece com os atores reais
durante a cena e como reconciliar o estado ao terminar.

O clone atual recarrega o asset, copia posição, escala, ângulo e o índice de animação legado. Ele
não duplica automaticamente os bodies de física, referências de plugins/attachments ou o estado
completo do player de animação esquelética. Esconder o original também não interrompe Box2D nem o
código do jogo que continua escrevendo nele.

Isso não elimina uma versão melhor do caminho de clones. Um modo opt-in do plugin poderia guardar
as referências originais, criar renderizáveis temporários com uma cópia do estado de animação,
ocultar os originais e dirigir os clones durante a interação. Nesse modelo, o jogo continua
responsável por suspender seu controlador e a física que atua nos originais, e por reconciliar o
estado ao final.

### Modo opt-in com clones

O fluxo conceitual seria:

1. Capturar a pose e o estado de animação que a interação acabou de aplicar aos atores originais.
2. Criar clones temporários e aplicar a eles essa pose/estado; ocultar os originais.
3. Direcionar a timeline, os clips e as poses de interação aos clones.
4. O jogo decidir se suspende os bodies dos originais; o loop da cena pode continuar, pois os
   controladores do jogo continuam endereçando os originais e a interação passa a endereçar os
   clones.
5. No término, transferir a pose final dos clones aos originais, sincronizar seus bodies e deixar o
   jogo selecionar o estado de animação seguinte; destruir os clones e restaurar visibilidade.

O método `instance:useClones()` chamado em `onStart` é um ponto coerente para esse fluxo. O
`resetInstance()` roda antes de `onStart`, prepara a pose inicial da interação, inicia os clips
base e processa os eventos de tempo zero. Portanto, `useClones()` deve copiar o estado da
interação já em andamento, não a animação de gameplay que existia antes de `runtime.start`.
Depois da cópia, o plugin troca os meshes internos dos atores para os clones e mantém referências
separadas aos originais para visibilidade, handoff e destruição. Essa troca precisa acontecer
antes de a interação avançar para o primeiro frame visível.

O snapshot precisa cobrir mais que o índice de animação legado. Para o legado, há estado de frame
e tempo entre frames. Para esquelética, há clip base, tempo, velocidade, perfil e possíveis layers.
Para articulada, pode haver vários clips ativos com prioridades, pesos e tempos. O runtime atual
expõe partes desses dados por APIs públicas, mas não um snapshot completo e uniforme desses
players. `ANIMATION_BACKUP` já copia estado de animações de frame, porém seu `backup()` libera as
animações do manager de origem; não é diretamente uma operação de clone não destrutiva. A
implementação precisaria de uma operação interna de cópia de runtime state, ou teria de limitar
claramente quais tipos e configurações são suportados. A mesma análise vale para clips morph, que
o plugin de interação também pode executar.

`MESH::enableSkeletalPoseSharing()` é um recurso existente que pode servir de referência para
compatibilidade e avaliação de pose entre meshes. Ele mantém um seguidor ligado à pose da origem;
isso não é, por si só, um snapshot independente que o clone possa continuar animando depois que o
plugin começa a controlar seus próprios clips.

#### Física manual dos originais

Se o jogo decidir desativar Box2D no `onStart`, precisa distinguir as duas APIs disponíveis:

- `world:setActive(body, false)` solicita a desativação do body; a implementação atual enfileira
  essa alteração para o final da atualização de física.
- `world:setEnable(body, false)` altera a máscara de colisão dos fixtures para zero. Não pausa a
  gravidade, a simulação nem a sincronização de posição do body com o mesh.

Assim, para suspender a simulação de um body, `setActive` é o controle relevante; repetir `setEnable`
em `onUpdate` não é necessário e não substitui a desativação. Ao devolver o controle, o jogo pode
copiar a pose final do clone para o original, chamar `world:setTransform(body)` — a binding para
`PHYSICS_BOX2D::interference` — e solicitar `setActive(body, true)`. Como `setActive` é enfileirado,
uma chamada no `onStart` ainda permite que o body execute o passo físico atual antes de ser
desativado; uma chamada no handoff também é aplicada no ciclo de física seguinte. Se essa latência
for inadequada, pode-se ajustar a API para aplicar a ativação imediatamente quando o mundo não
estiver no meio de um passo e continuar enfileirando chamadas feitas durante o solver.

Se o body continuar ativo durante a interação, a sincronização precisa ocorrer antes do passo do
solver para que a física siga o clone; o `onUpdate` atual da interação roda no ciclo pós-física e
não é por si só um callback pré-solver. Para um modo simples, desligar o body original uma vez e
reativá-lo no handoff tende a ser mais direto.

Mesmo com clones, esconder o original só o retira do desenho. O loop do jogo pode continuar
alterando os originais, e isso não modifica os clones que o plugin está dirigindo. Essa separação
é suficiente quando a interação é visual e o estado de gameplay pode continuar ou ser reconciliado
no `onFinish`. Se regras de combate, colisão ou AI precisarem congelar junto da pose, o jogo pode
usar seu próprio estado de interação para suspendê-las; não é necessário pausar `scene:onLoop()`
inteiro.

**Avaliação:** a alternativa é promissora como modo explícito e pouco invasivo para o loop central
da Engine. O custo passa a ser duplicar corretamente o estado de animação, gerenciar a vida dos
clones e definir o handoff de pose/física. O loop de gameplay pode continuar nos originais; o jogo
decide separadamente se precisa suspender corpos de física ou regras de combate/AI.

### Direção de trabalho provisória

As direções continuam abertas. O lease por canal segue adequado quando a Engine precisa coordenar
transformação, animação e física de forma integrada. O modo de clones pode reduzir a mudança no
loop central: a interação controla cópias visuais, enquanto o gameplay continua com referências
dos originais. O jogo desativa os bodies originais apenas se quiser congelar sua simulação; não
precisa parar `scene:onLoop()` para isolar a pose visível.

Para o modo de clones, a primeira pergunta técnica é se a Engine consegue capturar e restaurar de
forma não destrutiva o estado da interação já iniciado. A primeira pergunta de integração é qual
política usar para pausar e reativar os bodies originais, sincronizar a pose final e tratar a
velocidade na saída.

## Fase pré-física para ownership integrado

Esta fase só é necessária se a interação dirigir bodies ativos como parte da coreografia. Para o
modo de clones, se os clones não tiverem bodies e os bodies originais forem desativados, o plugin
pode continuar usando seu callback `onLoop()` pós-física. A timeline move os clones para a
renderização; `onFinish` sincroniza os originais e seus bodies.

Se a física precisar seguir os clones durante a sequência, o `onUpdate()` atual não basta: ele
roda após o passo de física. Nesse caso, seria necessário sincronizar antes do solver usando uma
fase pré-física opt-in ou outro caminho de transformação voltado à física. O `onLoop()` existente
não deve mudar implicitamente, pois seu contrato é compartilhado por todos os plugins.

```text
Modo de clones:
eventos -> lógica da cena -> Box2D dos originais (opcionalmente inativo)
        -> interação atualiza clones -> renderização

Modo de ownership integrado:
eventos -> lógica da cena -> interação atualiza pose -> Box2D sincroniza/soluciona
        -> handoff pós-física -> renderização
```

`PLUGIN` é uma interface virtual usada por plugins da Engine. Adicionar um novo método virtual
diretamente à interface pode afetar a compatibilidade binária dos plugins. A implementação precisa
avaliar versionamento ou uma extensão opt-in da interface; um método novo não deve ser tratado como
uma alteração local ao plugin de interação.

Se um evento de término ocorrer na fase pré-física, o lease precisa continuar valendo até a física
concluir o frame. A liberação e o callback `onFinish` devem acontecer no ponto de handoff definido
para a fase pós-física. Isso evita que o body volte ao modo de gameplay no meio da mesma atualização.

## Política de Box2D para ownership integrado

Esta política trata o caminho em que Box2D participa da interação frame a frame. Para um body
simples, uma opção é mudar temporariamente o body dirigido pela física para um modo externamente
dirigido/kinematic e enviar-lhe a pose da timeline antes do solver. Na saída, o sistema restaura a
configuração anterior e sincroniza o body com a pose escolhida para a saída.

Essa política requer decisões explícitas sobre:

- se a sequência deve manter colisões, sensores ou ignorar colisões de gameplay;
- se a velocidade anterior é restaurada, zerada ou substituída por uma velocidade de saída;
- se o término natural conserva a pose final e se `stop()` conserva a semântica atual de restaurar
  a pose inicial;
- como adquirir e sincronizar todos os colliders quando o personagem usa um `PHYSICS_RIG`;
- o comportamento quando o mesh não tem body, quando o body é estático ou quando há mais de um
  backend/plugin de física.

`PHYSICS_RIG` merece tratamento próprio: seus colliders podem seguir a pose do renderizável ou ter
autoridade de simulação. O lease não deve alterar silenciosamente uma configuração que o rig
considera solver-owned.

## Aquisição e liberação no modo de ownership

O caminho proposto é:

1. Validar atores, estado inicial e compatibilidade de física sem alterar os objetos.
2. Solicitar ownership de todos os atores e, se configurado, da câmera. A operação deve ser
   atômica; conflito em um recurso cancela a aquisição inteira.
3. Capturar apenas o estado necessário para a política de saída e iniciar a timeline.
4. Atualizar transformação e animação na fase de ownership da interação e sincronizar a física.
5. Ao terminar, sincronizar a pose de saída, restaurar a política física anterior, liberar o lease e
   então chamar `onFinish` para o jogo escolher o próximo estado do personagem.

Uma nova interação que encontre um ator reservado deve falhar de forma previsível, sem deslocar a
interação atual. Preempção e compartilhamento de ownership ficam fora da primeira versão.

O comportamento de `stop()` exige atenção: hoje ele interrompe os clips e restaura as
transformações capturadas. Com Box2D, a posição restaurada também precisa ser aplicada ao body
antes da devolução ao solver. Já o término natural normalmente deixa a pose final para o jogo
continuar a partir dela.

## Superfície de API conceitual para ownership

Uma forma de expressar a intenção seria uma opção no início da interação:

```lua
local interaction = runtime.start {
    definition = definition,
    actors = {
        actor1 = playerMesh,
        actor2 = opponentMesh,
    },
    ownership = {
        gameplay = "exclusive",
        transform = "exclusive",
        animation = "exclusive",
        physics = "pose_driven",
    },
    callbacks = {
        onFinish = function(instance)
            characterController:resumeFromInteraction()
        end,
    },
}
```

Os nomes e a forma acima são ilustrativos, não uma API definida. A API final pode reduzir opções
se houver uma política adequada para a maioria das interações. A consulta pelo controlador de
personagem também precisa ser definida; por exemplo, uma consulta de disponibilidade de gameplay
para o ator ou uma notificação de mudança de owner.

## Viabilidade e escopo

O modo de clones evita alterar o loop central e não precisa de um novo callback de fase quando os
originais são separados da renderização da interação. Ele ainda requer uma alteração na Engine
para copiar estado de animação sem reiniciar nem interromper a origem, além de gerenciamento e
destruição dos clones pelo plugin.

Um caminho inicial para clones seria:

1. Implementar cópia não destrutiva do runtime state para animação de frames, esquelética,
   articulada e morph, com testes de pose inicial e continuidade.
2. Implementar `instance:useClones()` em `onStart`: criar clones da pose atual da interação,
   ocultar originais, redirecionar o plugin, preservar os originais para handoff e destruir clones
   em todos os caminhos de saída.
3. Definir a sequência Box2D para body disable/enable, `world:setTransform` e política de
   velocidade, inclusive a latência atual do `setActive()`.
4. Adicionar suporte a attachments/rigs se os jogos precisarem que esses recursos apareçam ou
   participem das interações.

O lease por canal continua disponível como uma direção separada para quando for necessário que a
Engine imponha ownership a sistemas de gameplay/physics, em vez de isolar visualmente a interação
com clones.

O primeiro marco não deve prometer interromper qualquer código de jogo. Ele deve garantir que os
controladores que consultam o lease, a animação autorizada e a integração física suportada cedam o
ator durante a interação.

## Questões para discussão

1. Os personagens são controlados por um estado central de gameplay ou há vários scripts que
   escrevem diretamente em mesh/body?
2. Os atores usam bodies Box2D simples, `PHYSICS_RIG` ou uma combinação?
3. Durante a coreografia, os personagens precisam colidir com o cenário, com o outro ator, ou
   somente produzir eventos/sensores?
4. No término natural, a física deve retomar da pose final? Qual deve ser a política de velocidade?
5. No cancelamento, o jogo prefere voltar à pose inicial ou entregar a pose atual ao controlador?
6. A primeira entrega precisa cobrir gameplay C++ e Lua, ou pode começar pelos controladores Lua?

As respostas definem se o primeiro passo deve ser um lease cooperativo, um sistema mais amplo de
ownership de atores ou uma integração física mais estreita com o plugin.
