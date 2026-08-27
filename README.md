# PalDungeonCompass

Bussola que aponta calabocos e efigies usando a lista que o proprio servidor replica.

Mod **server-side** para Palworld: nenhum jogador precisa instalar nada. Validado
em producao num servidor **Linux nativo** (BisectHosting), Palworld v1.0.3.101283,
UE4SS 3.0.1.

A documentacao completa — o que foi medido, as limitacoes reais e por que cada
decisao foi tomada — esta em [`PalDungeonCompass/README.md`](PalDungeonCompass/README.md).

## Instalacao

1. **O loader.** Este mod nao roda sem uma `libUE4SS.so` compilada para Linux.
   A distribuicao oficial do UE4SS e so Windows; a compilada esta em
   [ue4ss-linux-oldglibc](https://github.com/prado1506/ue4ss-linux-oldglibc).
2. **O mod.** Copie a pasta `PalDungeonCompass/` para:

   ```
   Pal/Binaries/Linux/ue4ss/Mods/
   ```

   O `enabled.txt` (vazio) e obrigatorio para o mod ser carregado. Suba com o
   servidor parado.
3. **Uma alteracao no `UE4SS-settings.ini`:**

   ```ini
   [Hooks]
   EngineTickResolveMethod = VTable
   ```

   O padrao e `Scan`, e neste build o endereco encontrado pela varredura difere
   do da vtable — o servidor trava com `SIGSEGV` dentro do hook de `EngineTick`.

## A armadilha do UE4SS em Linux

`ExecuteWithDelay` e `LoopAsync` **nao disparam** neste build. O agendamento e
aceito, a funcao retorna sucesso, o callback nunca executa — silenciosamente.
Isso derrubou quatro mods durante o desenvolvimento, todos "carregando bem" e
nao fazendo nada. `ExecuteInGameThreadWithDelay`, que roda sobre o
`EngineTick`, e o unico temporizador disponivel.

Se um mod de Lua novo parecer morto neste ambiente, e a primeira coisa a checar.

## Tambem neste repositorio

- `tools/compass-probe/` — mod descartavel que dumpa a lista de bussola que o
  servidor replica. Foi ele que mostrou que o cliente apenas desenha, e que duas
  habilidades de busca ativas colidem na mesma bussola.
