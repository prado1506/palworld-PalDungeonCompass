-- PalDungeonCompass - configuracao
--
-- Ver README.md para o mecanismo. Resumo: o mod religa, para cada jogador online, a
-- mesma busca que a habilidade de parceiro do Tombat dispara - sem precisar do Tombat
-- no time.

return {
    -----------------------------------------------------
    -- Cadencia
    -----------------------------------------------------
    -- Segundos entre o inicio de uma varredura e o inicio da proxima, por jogador.
    -- Precisa ser maior que sweepSeconds, senao uma varredura reinicia antes de terminar
    -- e o alcance longo nunca acontece.
    intervalSeconds = 20,

    -- Quanto tempo o mod DIRIGE cada varredura, em segundos.
    --
    -- Isto existe porque o jogo nao tica a busca por conta propria. Quem tica, no jogo,
    -- e a acao de IA do Pal parceiro, quadro a quadro - foi medido: sem Pal, a busca
    -- ficava num raio so ("NAO EXPANDIU" no log) e por isso so achava o que estava a 200
    -- m. Sem parceiro no time, o mod precisa fazer esse papel.
    --
    -- O alcance final sai daqui: raio_inicial + 5000 por segundo, com teto na tabela do
    -- jogo (GetSearchRangeMax). Com 12s no rank 5: 20000 + 60000, ou seja 200 m indo a
    -- ~800 m, se o teto do jogo permitir.
    sweepSeconds = 12,

    -- Intervalo entre chamadas de Tick, em milissegundos. A expansao e por SEGUNDO, nao
    -- por quadro, entao nao precisa de 60 fps: 200 ms dao a mesma onda com um terco das
    -- chamadas agendadas.
    tickMs = 200,

    -----------------------------------------------------
    -- Quais buscas rodam
    -----------------------------------------------------
    -- Uma entrada por habilidade de busca. O jogo permite duas ativas ao mesmo tempo,
    -- desenhando na MESMA bussola - Tombat achando calabouco e Nox achando efigie aparecem
    -- juntos, sem uma anular a outra -, e o mod faz o mesmo: uma varredura por entrada, no
    -- mesmo ciclo e do mesmo ponto.
    --
    -- `package` e o caminho do pacote do Blueprint. Os dois caminhos que o jogo usa saem
    -- dele por derivacao (`Pacote.Objeto` para carregar, `Pacote.Objeto_C` para achar),
    -- entao nao se escreve o nome tres vezes.
    --
    -- `rank` e por entrada porque a tabela do jogo e por HABILIDADE, e elas nao coincidem:
    --
    --     Tombat rank 5   raio inicial 20000   expansao +5000/s
    --     Nox    rank 5   raio inicial 25000   expansao +5000/s
    --
    -- 5 e o topo nas duas. `label` e so para o log.
    --
    -- Para desligar uma busca sem apagar a linha, basta comenta-la.
    searches = {
        -- Tombat: portais de calabouco e map objects - bau, pilha de drop.
        { package = "/Game/Pal/Blueprint/Skill/Search/BP_CoopSkillSearchDungeonMapObject",
          rank = 5, label = "calabouco+objetos" },
        -- Nox: efigies (as estatuas). Mesma maquina, outra classe de busca - o par
        -- BP_CoopSkillSearchRelic / BP_AIActionSearchRelic e o equivalente exato do que o
        -- Tombat usa.
        { package = "/Game/Pal/Blueprint/Skill/Search/BP_CoopSkillSearchRelic",
          rank = 5, label = "efigies" },
    },

    -----------------------------------------------------
    -- Quem pediu a busca
    -----------------------------------------------------
    -- O terceiro parametro de Start e um FGuid. O TIPO foi medido; o significado, nao.
    -- A evidencia aponta para "jogador que pediu": existe PalLocationBase -
    -- IsRequestedPlayer, e a tabela de nomes do jogo tem RequestPlayerUId e
    -- ByRequestPlayerUId. Se estiver certo, os icones aparecem so para quem pediu, que
    -- e exatamente o que se quer num servidor com mais gente.
    --
    -- Fica como chave em vez de decisao enterrada no codigo porque e a unica peca ainda
    -- por confirmar, e trocar a teoria nao deve exigir reescrever o mod:
    --
    --   "player"  usa o PlayerUId do proprio jogador (padrao, e a hipotese)
    --   "zero"    guid nulo - se os icones aparecerem assim e nao com "player",
    --             o guid nao e o requerente, e sim uma sessao de busca
    requesterGuid = "player",

    -----------------------------------------------------
    -- Quem recebe
    -----------------------------------------------------
    -- Nivel minimo para o mod agir. 0 desliga a restricao, e e o padrao pedido: o
    -- controle e o proprio arquivo enabled.txt (renomear para .off desliga o mod).
    -- A chave fica porque o gate custa uma linha e reintroduzir um gate depois, sem
    -- ela, custaria reabrir o laco principal.
    minPlayerLevel = 0,

    -----------------------------------------------------
    -- Log
    -----------------------------------------------------
    -- Uma linha por busca disparada. Deixa ligado no comeco: e como se ve que o ciclo
    -- roda e quantos jogadores pegou. Depois de estabilizar, desligar - sao 3 linhas
    -- por minuto por jogador.
    -- Uma linha por ciclo dizendo quantos jogadores foram atendidos.
    --
    -- Desligado. Com logCycles e logSearchDetail ligados o mod escreveu 331 linhas em 37
    -- minutos com dois jogadores - mais que todos os outros mods do servidor somados. A
    -- prova de vida agora vem do resumo periodico, que custa uma linha a cada 10 minutos.
    -- Ligar quando estiver investigando algo especifico.
    logCycles = false,

    -- Ruido de diagnostico: cada objeto resolvido, cada cache preenchido. So serve
    -- enquanto se investiga por que os icones nao aparecem.
    logVerbose = false,

    -- Escreve uma linha ao FIM DE CADA VARREDURA com os pontos que entraram nela.
    --
    -- Controla so essa linha. A contagem em si roda sempre, e alimenta o resumo periodico:
    -- houve uma versao em que desligar isto desligava tambem o gancho que conta, e o resumo
    -- passou a dizer "0 pontos" em todo periodo, inclusive nos de 120 varreduras - numero
    -- que parecia medicao e era contador morto.
    --
    -- A versao anterior disto media o raio passado para o Search, e era medida inutil: o
    -- Search roda uma vez por Start, entao o numero nunca mudava, nem com um Pal de
    -- verdade. Contar pontos responde a pergunta que interessa - se ticar registra mais
    -- coisa - em vez de responder outra com precisao.
    logSearchDetail = false,
    -- Uma linha de resumo a cada N ciclos, com varreduras e pontos novos do periodo.
    -- Com intervalSeconds em 20, 30 ciclos dao uma linha a cada 10 minutos.
    --
    -- Existe para nao escolher entre log limpo e nenhuma evidencia. Zero ponto no resumo
    -- e informacao, nao falha: significa que a vizinhanca ja esta toda registrada, porque
    -- OnAddedLocationForCompass dispara so para ponto NOVO. 0 desliga.
    summaryEveryCycles = 30,


    -- Alterna: uma varredura com Tick, a proxima sem, para comparar as duas no MESMO
    -- lugar. Instrumento de calibragem, nao recurso - metade das varreduras roda sem
    -- expansao de proposito.
    --
    -- Ja cumpriu o papel, e o resultado foi grande demais para deixar ligado: com Tick,
    -- 10 pontos e depois 4; sem Tick, 0 nas duas vezes. Sem Tick o mod nao registra nada.
    -- Religar so se houver duvida nova sobre o efeito do Tick.
    abTest = false,
}
