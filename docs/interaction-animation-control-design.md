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

## Fases de frame necessárias

O `onLoop()` existente é um callback pós-simulação. Seu contrato não deve mudar implicitamente
para acomodar só este plugin. A proposta é adicionar uma fase explícita de atualização pré-física,
ou uma API equivalente de sincronização de pose com a física:

```text
eventos de entrada -> lógica da cena -> atualização da interação -> Box2D -> plugin pós-física -> renderização
```

O lease é adquirido na chamada a `runtime.start`, de modo que as decisões subsequentes do
controlador já encontrem o ator reservado. A timeline aplica a pose antes do passo do Box2D. O
adaptador de física sincroniza os bodies reservados com essa pose e evita que a etapa de leitura do
body sobrescreva o mesh com dados antigos.

`PLUGIN` é uma interface virtual usada por plugins da Engine. Adicionar um novo método virtual
diretamente à interface pode afetar a compatibilidade binária dos plugins. A implementação precisa
avaliar versionamento ou uma extensão opt-in da interface; um método novo não deve ser tratado como
uma alteração local ao plugin de interação.

Se um evento de término ocorrer na fase pré-física, o lease precisa continuar valendo até a física
concluir o frame. A liberação e o callback `onFinish` devem acontecer no ponto de handoff definido
para a fase pós-física. Isso evita que o body volte ao modo de gameplay no meio da mesma atualização.

## Política de Box2D

Para um body simples, uma opção é mudar temporariamente o body dirigido pela física para um modo
externamente dirigido/kinematic e enviar-lhe a pose da timeline antes do solver. Na saída, o sistema
restaura a configuração anterior e sincroniza o body com a pose escolhida para a saída.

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

## Aquisição e liberação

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

## Superfície de API conceitual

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

Uma implementação é tecnicamente viável, mas não é uma alteração isolada no plugin. Ela atravessa
o loop central, a integração de física, a propriedade das animações e os controladores de jogo.
Um caminho incremental seria:

1. **Contrato e ownership cooperativo:** definir lease por ator, conflito, ciclo de vida e consulta
   para controladores. O jogo deixa de aplicar controles aos atores reservados.
2. **Fase pré-física:** adicionar callback opt-in sem alterar o `onLoop()` existente; mover a
   avaliação de pose da interação para essa fase.
3. **Adapter Box2D:** implementar sincronização e política de handoff para bodies simples.
4. **Rigs e outros backends:** expandir só depois de decidir como ownership interage com `PHYSICS_RIG`
   e com os backends suportados.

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
