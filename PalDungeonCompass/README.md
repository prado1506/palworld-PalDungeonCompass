# PalDungeonCompass

Mostra na bússola, para todo jogador online, o que as habilidades de busca dos pals
mostrariam — **sem precisar dos pals no time ativo**.

| pal | acha |
|---|---|
| **Tombat** (`CatBat`) | portais de calabouço e map objects — baú, pilha de drop |
| **Nox** | efígies (as estátuas) |

As duas juntas, na mesma bússola, como o jogo já permite quando os dois pals estão no time.

Server-side. Nenhum arquivo no cliente, o que inclui quem joga em console.

O nome do mod ficou de quando era só calabouço. Renomear custaria apagar a pasta antiga no
servidor — e se sobrasse uma, as duas versões rodariam juntas.

## Por que isso é possível (e a chance de captura na mira não era)

Dias atrás a pergunta equivalente foi feita para o `PalCaptureBosses`: dá para mostrar a
chance real de captura na mira do cliente? A resposta foi não, e foi medida: o cálculo
vive em `WBP_CaptureReticle_C:GetAimingDisplayPercent`, um Widget Blueprint do cliente. O
servidor baixou as flags de 58 chefes e a mira continuou em 0%.

Aqui é o contrário, e também está medido. Os pontos de interesse vão para o
`PalLocationManager`, e o jogo tem `PalLocationReplicator`,
`FastPalLocationRepInfoArray` e `PalLocationRepInfo`. **A lista é replicada**: o cliente
apenas desenha o que o servidor registrou. A bússola não decide nada localmente — ela já
tem inclusive o widget pronto para portal de calabouço (`WBP_IngameCompass_dungeonPortal`).

## O mecanismo

A sequência abaixo não foi deduzida: foi capturada com ganchos de leitura no servidor em
produção, enquanto um Tombat de verdade usava a habilidade (`tools/compass-probe`).

```
BP_AIActionSearchDungeonMapObject_C            (ação de IA no controlador do parceiro)
  PalUtility:GetCoopSkillSearchSystem(self)    -> singleton no PalGameInstance
  system:CreateSearchObject(classe)            -> objeto de busca
  search:Start(FVector origem, int32 rank, FGuid requerente)
    SearchDungeonPortalAndMapObjects(<array>, FVector, raio, FGuid)   uma vez por Start
  search:Tick(float delta, PalCoopSkillSearchLocationRegister)        a cada quadro
    OnAddedLocationForCompass(FGuid, PalLocationPoint_MapObject)      um por ponto
```

O mod repete `Start` e `Tick`, por jogador, em intervalo. O resto é o próprio jogo.

### Por que o mod tica a busca

`Start` não publica nada — ele **coleta**. Quem entrega os pontos ao `register` é o `Tick`,
e no jogo quem tica é a ação de IA do Pal parceiro, quadro a quadro. É exatamente essa
peça que falta quando não há parceiro no time.

Medido, alternando `Tick` ligado e desligado no mesmo lugar:

| | pontos na bússola |
|---|---|
| tick ligado | 10, depois 4 |
| tick desligado | 0, as duas vezes |

Sem `Tick` não é menos alcance: é nada.

Os 10 e depois 4 dizem outra coisa útil: `OnAddedLocationForCompass` dispara só para ponto
**novo**. Varredura repetida é barata e o conhecimento acumula.

O `register` que o `Tick` exige é subobjeto do próprio sistema de busca, um por servidor,
resolvido por `FindFirstOf`.

### A classe de busca precisa ser carregada, não só encontrada

`StaticFindObject` procura; não carrega. E `BP_CoopSkillSearchDungeonMapObject_C` não está
na memória de um servidor que nunca viu um Pal de busca em ação — carregar o mapa não a
traz.

`LoadAsset` resolve, com o formato certo. Os dois casos foram medidos:

| caminho | resultado |
|---|---|
| `/Game/.../BP_CoopSkillSearchDungeonMapObject` | aceito sem erro, **não carrega** |
| `/Game/.../BP_CoopSkillSearchDungeonMapObject.BP_CoopSkillSearchDungeonMapObject` | carrega; a classe aparece no caminho com `_C` |

**As classes de busca são as do jogo, de propósito.** Usar a classe do jogo em vez de
listar categorias na mão faz a paridade ser por construção: o que a habilidade acha, isto
acha — e se uma atualização mudar a lista, muda para os dois juntos.

| habilidade | busca | ação de IA |
|---|---|---|
| Tombat | `BP_CoopSkillSearchDungeonMapObject` | `BP_AIActionSearchDungeonMapObject` |
| Nox | `BP_CoopSkillSearchRelic` | `BP_AIActionSearchRelic` |

A primeira linha foi capturada pela sonda vendo o jogo em ação. A segunda saiu do manifesto
de pacotes, no mesmo diretório e com o mesmo par — o que é evidência estrutural, não
palpite por semelhança de nome: só existem cinco pacotes em `/Blueprint/Skill/Search/`, e
`Relic` é o único que corresponde a efígie.

## Duas buscas, uma bússola

O jogo permite duas habilidades de busca ativas ao mesmo tempo, desenhando na mesma
bússola. O mod faz igual: uma varredura por entrada de `searches`, no mesmo ciclo e do
mesmo ponto. Cada busca registra o tipo dela na mesma lista de localizações, e é por isso
que os ícones não se atrapalham.

O `rank` é **por entrada**, porque a tabela do jogo é por habilidade e elas não coincidem:

| habilidade | rank 5: raio inicial | expansão |
|---|---|---|
| Tombat | 20000 | +5000/s |
| Nox | 25000 | +5000/s |

Um `rank` único no topo esconderia essa diferença.

O cache de objetos de busca é chaveado por **jogador + pacote**. Era só por jogador, e com
duas buscas a segunda reusaria o objeto da primeira — com a classe errada.

## A busca é sonar, não círculo

Tabela do jogo, por rank do Pal (1 a 5, exibido como 0 a 4 estrelas):

| rank | raio inicial | expansão |
|---|---|---|
| 1 | 10000 | — |
| 5 | 20000 | +5000/s |

O rank 1 foi medido pela sonda com um Tombat de verdade; a linha do rank 5 veio da tabela
do jogo. O mod passa `rank = 5`, o topo.

Duas consequências para a configuração:

- `intervalSeconds` tem que ser **maior** que `sweepSeconds`. Religar no meio reinicia o
  raio no mínimo e o alcance longo nunca acontece.
- `sweepSeconds` é o que define o alcance final: raio inicial mais 5000 por segundo, com
  teto em `GetSearchRangeMax`. Com 12 s no rank 5, 20000 indo a 80000 — se o teto do jogo
  permitir.

## Configuração

| chave | padrão | o que faz |
|---|---|---|
| `intervalSeconds` | `20` | segundos entre o início de uma varredura e o da próxima |
| `sweepSeconds` | `12` | quanto tempo o mod dirige cada varredura chamando `Tick` |
| `tickMs` | `200` | intervalo entre chamadas de `Tick` |
| `searches` | Tombat + Nox | lista de buscas; `package`, `rank` e `label` por entrada |
| `requesterGuid` | `"player"` | `"player"` usa o `PlayerUId`; `"zero"` usa guid nulo |
| `minPlayerLevel` | `0` | nível mínimo; `0` desliga a restrição |
| `logCycles` | `false` | uma linha por ciclo com quantos jogadores foram atendidos |
| `logVerbose` | `false` | ruído de diagnóstico: objetos resolvidos, cache preenchido |
| `logSearchDetail` | `false` | conta os pontos registrados por varredura |
| `summaryEveryCycles` | `30` | uma linha de resumo a cada N ciclos; `0` desliga |
| `abTest` | `false` | alterna varredura com e sem `Tick`; instrumento, já cumpriu o papel |

Para desligar o mod: renomear `enabled.txt` para `enabled.txt.off`.

## Volume de log, e dois defeitos que ele denunciou

Com `logCycles` e `logSearchDetail` ligados o mod escreveu **331 linhas em 37 minutos** com
dois jogadores online — mais que todos os outros mods do servidor somados. Ambos passaram a
`false`, e a prova de vida virou uma linha de resumo a cada 10 minutos:

```
resumo: 30 ciclos, 58 varredura(s), 214 ponto(s) novo(s) na bussola
```

Zero ponto no resumo é informação, não falha: significa que a vizinhança já está toda
registrada, porque `OnAddedLocationForCompass` dispara só para ponto **novo**.

Lendo esse mesmo log apareceram duas coisas que não eram volume:

**73 linhas `Asset was found but not loaded` do UE4SS.** Lidas como desperdício, e a
conclusão estava errada — ver a seção seguinte. Elas eram o mod se recuperando do garbage
collector, e "consertar" isso derrubou o servidor duas vezes.

**`FindFirstOf` por tick.** O `register` era resolvido dentro do laço de `Tick`: 60 vezes
por varredura por jogador, cada uma varrendo os objetos do jogo. Agora é resolvido uma vez
por varredura e entra por parâmetro.

Nenhum dos dois aparecia como erro. Apareceram porque o log estava barulhento — o que é um
argumento a favor de manter algum log, e contra manter todo ele.

## O SIGSEGV que eu causei tentando limpar o log

Vale contado inteiro, porque o erro foi de leitura de evidência e não de código.

O cache da classe de busca conferia validade antes de reusar:

```lua
if isAlive(classeCache) then return classeCache end
```

Isso fazia `LoadAsset` rodar com frequência, e eu li isso como cache que não segurava —
afinal uma `BlueprintGeneratedClass` é objeto permanente, então a checagem parecia só estar
descartando cache bom. Troquei por `classeCache ~= nil`.

Resultado: **duas quedas com `Signal=11`, as duas no momento em que um jogador entrava.**

```
CommonUnixCrashHandler: Signal=11     12:49:28  (logo após o join)
CommonUnixCrashHandler: Signal=11     13:04:15  ([RestAPI]: Slesher has connected!)
```

A classe **não** é permanente do jeito que eu supus. Ela entra na memória por `LoadAsset` e
ninguém segura referência forte para ela, então o GC do UE a coleta. As 73 recargas eram o
mod se recuperando disso — frequência de GC, não sintoma de bug. Sem a checagem, o cache
guardava ponteiro para memória liberada e o entregava ao `CreateSearchObject`, que roda
justamente quando um jogador entra.

Duas coisas para levar daqui:

**A checagem de validade é carga, não enfeite.** Userdata do jogo guardada entre ciclos tem
que ser revalidada antes de cada uso. O mesmo erro estava no `register`, guardado por 12
segundos de varredura sem conferir; hoje ele é revalidado por tick, que é barato — lê
endereço e chama `IsValid`, não varre nada.

**Repetição frequente não é sinônimo de desperdício.** O número que me convenceu a remover
a proteção era exatamente a proteção funcionando.

## O que ainda não está confirmado

Duas coisas. Ambas são observáveis no primeiro teste, nenhuma derruba o servidor.

**1. O significado do `FGuid`.** O *tipo* foi medido; o significado, não. A evidência
aponta para "jogador que pediu": existe `PalLocationBase:IsRequestedPlayer`, e a tabela
de nomes do jogo traz `RequestPlayerUId` e `ByRequestPlayerUId`. Se estiver certo, os
ícones aparecem só para quem pediu — que é o desejável num servidor com mais gente. Se os
ícones não aparecerem com `"player"`, trocar para `"zero"`: se aparecerem assim, o guid
identifica uma sessão de busca e não o requerente.

**2. Qual é o alcance final.** `sweepSeconds` deveria dar raio inicial mais 5000 por
segundo, com teto em `GetSearchRangeMax`. O teto não foi medido, então 12 s podem estar
sobrando ou faltando. Isso não afeta a correção do mod, só o quanto ele enxerga.

### Duas conclusões que estavam erradas

**"Funcionando" cedo demais.** Houve uma rodada em que este mod, ainda sem `Tick`, foi
declarado funcionando porque ícones apareceram na bússola do jogador — bau, calabouço,
pilha de drop. Não era o mod: era o Tombat dele, que estava no time e teve a habilidade
acionada. Um mod sem `Tick` registra zero pontos, como a tabela acima mostra. O que
expôs isso foi justamente uma rodada de teste **sem** acionar o pal.

### Uma medição que estava errada

A primeira tentativa de medir isso vigiava o raio passado a
`SearchDungeonPortalAndMapObjects`, supondo que uma varredura em expansão chamaria a busca
várias vezes com raio crescente. Não chama: **o `Search` roda uma vez por `Start`**,
inclusive com um Pal de verdade usando a habilidade. O raio que cresce é o
`GetCurrentSearchRadius`, interno, que não passa por aquele parâmetro.

Então aquela medida jamais poderia acusar expansão, nem quando ela estivesse acontecendo —
e o log dizia `NAO EXPANDIU` com toda a confiança. Media com precisão a pergunta errada. O
instrumento atual conta `OnAddedLocationForCompass`, que é o que de fato entra na bússola.

## Cuidados deste build

Herdados de servidor derrubado, não de documentação:

- Chamar função membro com **aridade errada mata o processo**, e `pcall` não protege — a
  falha é em C++ abaixo do `lua_pcallk`. Toda chamada aqui usa aridade medida por gancho.
- **Não se monta struct por valor.** `FTransform` derrubou o `AutoLootNearbyItems` por
  alinhamento de 16 bytes. Aqui os dois structs vêm prontos do motor: a origem de
  `K2_GetActorLocation()` e o guid da property `PlayerUId`. O único struct construído à
  mão é o guid nulo da opção `"zero"`, e é tabela de quatro inteiros — mesmo formato que o
  `PalUtility` já aceita para chat em produção.
- Só `RegisterHook`, `ExecuteInGameThread` e `ExecuteInGameThreadWithDelay` disparam.
  `ExecuteWithDelay` e `LoopAsync` são aceitos e nunca rodam.
- **Userdata do jogo guardada entre ciclos precisa de `isAlive` antes de cada uso.** Não
  existe objeto "permanente o suficiente" para dispensar isso: a classe carregada por
  `LoadAsset` não tem referência forte e o GC a coleta. Cache sem revalidação entrega
  ponteiro para memória liberada, e o sintoma é `Signal=11` no próximo uso — que neste mod
  é quando um jogador entra.
