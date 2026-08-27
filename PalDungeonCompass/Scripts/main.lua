-- PalDungeonCompass - mostra na bussola o que as habilidades de busca dos pals mostrariam,
-- para todo jogador online, sem precisar dos pals no time ativo.
--
-- Hoje sao duas, e o jogo permite as duas juntas na mesma bussola:
--
--     Tombat (CatBat)  portais de calabouco e map objects - bau, pilha de drop
--     Nox              efigies, as estatuas
--
-- O nome do mod ficou de quando era so calabouco. Renomear custaria apagar a pasta antiga
-- no servidor - com o risco de as duas versoes rodarem juntas se sobrasse uma - e o nome
-- aparece no prefixo do log, entao fica como esta.
--
-- COMO FUNCIONA, E POR QUE ASSIM
--
-- Nada aqui e invencao: e a mesma sequencia que o jogo executa quando alguem usa a
-- habilidade de parceiro de um Pal de busca. A sequencia foi MEDIDA com ganchos de
-- leitura no servidor em producao (tools/compass-probe), nao deduzida:
--
--   BP_AIActionSearchDungeonMapObject_C          (acao de IA no parceiro)
--     PalUtility:GetCoopSkillSearchSystem(self)  -> singleton do PalGameInstance
--     system:CreateSearchObject(classe)          -> objeto de busca
--     search:Start(FVector origem, int32 rank, FGuid requerente)
--     search:Tick(float delta, PalCoopSkillSearchLocationRegister)   a cada quadro
--       OnAddedLocationForCompass(FGuid, PalLocationPoint_MapObject) por ponto achado
--
-- O mod repete Start e Tick, por jogador, em intervalo. O resto e o jogo que faz.
--
-- POR QUE ISSO CHEGA NO CLIENTE (e a mira de captura nao chegava)
--
-- A pergunta que derrubou a ideia de mostrar a chance de captura na mira era: o calculo
-- mora no servidor ou no cliente? Morava no cliente, num Widget Blueprint, e nao havia o
-- que fazer. Aqui e o contrario, e ha prova: os pontos vao para o PalLocationManager, e
-- existem PalLocationReplicator, FastPalLocationRepInfoArray e PalLocationRepInfo. A
-- lista e replicada - o cliente so DESENHA o que o servidor registrou. Por isso funciona
-- sem mod no cliente, o que inclui quem joga em console.
--
-- AS CLASSES DE BUSCA SAO AS DO JOGO, DE PROPOSITO
--
-- BP_CoopSkillSearchDungeonMapObject_C foi a classe que a sonda viu o jogo usar para o
-- Tombat; ela cobre portais de calabouco E map objects - bau, pilha de drop, o pacote todo.
-- BP_CoopSkillSearchRelic e a do Nox, achada no manifesto de pacotes ao lado da primeira,
-- com o par BP_AIActionSearchRelic exatamente onde o Tombat tem BP_AIActionSearchDungeon-
-- MapObject.
--
-- Usar as classes do jogo em vez de listar categorias na mao faz a paridade ser por
-- construcao: o que a habilidade acha, isto acha, e uma atualizacao que mude a lista muda
-- os dois juntos.
--
-- POR QUE O MOD TICA A BUSCA
--
-- Start nao publica nada. Ele COLETA; quem entrega os pontos ao register e o Tick, e no
-- jogo quem tica e a acao de IA do Pal parceiro, quadro a quadro.
--
-- Isso foi medido, e a medida corrigiu duas conclusoes minhas anteriores. A primeira era
-- "Start sozinho registra o que esta no raio inicial e para ali" - falso. A segunda era
-- pior: houve uma rodada em que este mod, ainda sem Tick, foi declarado funcionando
-- porque icones apareceram na bussola do jogador. Nao era o mod - era o Tombat dele, que
-- estava no time e teve a habilidade acionada. Um teste alternando Tick ligado e
-- desligado no mesmo lugar mostrou o tamanho do engano:
--
--     tick ligado     10 pontos, depois 4
--     tick DESLIGADO   0 pontos, as duas vezes
--
-- Sem Tick nao e menos alcance: e nada. Entao o mod tica.
--
-- Os 10 e depois 4 dizem outra coisa util: OnAddedLocationForCompass dispara so para
-- ponto NOVO. Varredura repetida e barata e o conhecimento acumula.
--
-- CUIDADOS DESTE BUILD (aprendidos derrubando o servidor)
--
-- - Chamar funcao membro do jogo com aridade errada mata o processo, e pcall NAO protege:
--   a falha e em C++ abaixo do lua_pcallk. Toda chamada aqui usa aridade medida por
--   gancho - inclusive Tick, que por isso nao foi chamado antes de ser medido.
-- - Struct por valor e perigoso de montar na mao (FTransform derrubou o AutoLoot por
--   alinhamento). Aqui os dois structs vem PRONTOS do motor: a origem de
--   K2_GetActorLocation e o guid da property PlayerUId. Nao se monta struct.
-- - So RegisterHook, ExecuteInGameThread e ExecuteInGameThreadWithDelay disparam.
--   ExecuteWithDelay e LoopAsync sao aceitos e nunca rodam.

local MOD_NAME = "PalDungeonCompass"

-- As buscas sao uma LISTA, nao uma. O jogo permite duas habilidades de busca ativas ao
-- mesmo tempo, desenhando na mesma bussola - Tombat achando calabouco e Nox achando
-- efigie aparecem juntos, sem uma anular a outra. Cada entrada aqui e uma habilidade.
--
-- O caminho e o do PACOTE. Os dois caminhos que o jogo usa saem dele por derivacao:
--
--     pacote                          /Game/.../BP_CoopSkillSearchRelic
--     objeto, para LoadAsset          /Game/.../BP_CoopSkillSearchRelic.BP_CoopSkillSearchRelic
--     classe, para StaticFindObject   /Game/.../BP_CoopSkillSearchRelic.BP_..._C
--
-- Derivar em vez de escrever os tres: o formato `Pacote.Objeto` para carregar e
-- `Pacote.Objeto_C` para achar foi MEDIDO neste build (o pacote sozinho e aceito e nao
-- carrega nada), entao repetir o nome tres vezes por entrada so criaria chance de erro
-- de digitacao numa string que ninguem confere.
local function caminhosDe(pacote)
    local base = pacote:match("([^/]+)$")
    return {
        objeto = pacote .. "." .. base,
        classe = pacote .. "." .. base .. "_C",
        padrao = pacote .. "." .. "Default__" .. base .. "_C",
    }
end

local CLASSES_CONTROLADOR = { "BP_PalPlayerController_C", "PalPlayerController" }

---------------------------------------------------------
-- Configuracao
---------------------------------------------------------
local padroes = {
    intervalSeconds = 20,
    sweepSeconds = 12,
    tickMs = 200,
    searches = {
        { package = "/Game/Pal/Blueprint/Skill/Search/BP_CoopSkillSearchDungeonMapObject",
          rank = 5, label = "calabouco+objetos" },
        { package = "/Game/Pal/Blueprint/Skill/Search/BP_CoopSkillSearchRelic",
          rank = 5, label = "efigies" },
    },
    requesterGuid = "player",
    minPlayerLevel = 0,
    logCycles = false,
    logVerbose = false,
    logSearchDetail = false,
    summaryEveryCycles = 30,
    abTest = false,
}

local function carregaConfig()
    local ok, arquivo = pcall(require, "config")
    if not ok or type(arquivo) ~= "table" then return padroes, false end
    local final = {}
    for chave, padrao in pairs(padroes) do
        local valor = arquivo[chave]
        if type(valor) == type(padrao) then final[chave] = valor else final[chave] = padrao end
    end
    return final, true
end

local cfg, veioDoArquivo = carregaConfig()

local function log(msg)
    print("[" .. MOD_NAME .. "] " .. msg .. "\n")
    io.stderr:write("[" .. MOD_NAME .. "] " .. msg .. "\n")
end

local function detalhe(msg)
    if cfg.logVerbose then log(msg) end
end

---------------------------------------------------------
-- Ajudantes, os mesmos que os outros mods usam em producao
---------------------------------------------------------
local function safeCall(f)
    local ok, v = pcall(f)
    if not ok then return nil end
    return v
end

-- Um wrapper pode se declarar valido com a instancia ja destruida, e chamar funcao membro
-- nesse estado gera erro nativo que pcall nao pega. Endereco nulo descarta o caso antes
-- de qualquer chamada.
local function isAlive(obj)
    if obj == nil then return false end
    local endereco = tonumber(safeCall(function() return obj:GetAddress() end))
    if endereco ~= nil and endereco == 0 then return false end
    return safeCall(function() return obj:IsValid() end) == true
end

---------------------------------------------------------
-- Resolucao dos objetos do jogo
---------------------------------------------------------
-- Resolvidos sob demanda e guardados: nada disso existe no momento em que o MOD carrega.
--
-- A primeira explicacao que dei para isso - "o asset aparece quando alguem carrega o mapa"
-- - estava errada, e a correcao esta em classeDeBusca(): o Blueprint da busca so entra na
-- memoria se algo o carregar, e carregar mapa nao carrega.
local utilityCache, registroCache

-- O cache CONFERE VALIDADE, e essa checagem e carga, nao enfeite.
--
-- Houve uma versao que trocou isAlive por "nao-nil" aqui, com o argumento de que classe e
-- CDO sao objetos permanentes e a checagem so estava fazendo o cache ser descartado toda
-- volta - o que aparecia como LoadAsset por ciclo, 73 chamadas em 37 minutos de log.
--
-- O argumento estava errado e o resultado foi SIGSEGV. As 73 chamadas nao eram desperdicio:
-- eram o mod se recuperando do GARBAGE COLLECTOR. A classe de busca entra por LoadAsset e
-- ninguem segura referencia forte para ela, entao o GC do UE a coleta; o isAlive percebia e
-- recarregava. Sem ele, o cache guarda ponteiro para memoria liberada e entrega esse
-- ponteiro ao CreateSearchObject - que roda quando um jogador entra. Duas de tres entradas
-- mataram o servidor com Signal=11, sempre no connect.
--
-- O custo de recarregar e uma linha do UE4SS e uma chamada de loader. O custo de nao
-- conferir e o servidor cair. Nao ha troca a fazer aqui.
local function palUtility()
    if isAlive(utilityCache) then return utilityCache end
    utilityCache = safeCall(function()
        return StaticFindObject("/Script/Pal.Default__PalUtility")
    end)
    if isAlive(utilityCache) then
        detalhe("PalUtility resolvido")
        return utilityCache
    end
    utilityCache = nil
    return nil
end

-- StaticFindObject PROCURA, nao carrega. E esse Blueprint nao esta carregado num servidor
-- que nunca viu um Pal de busca em acao: quem o trazia para a memoria, nas primeiras
-- rodadas, era o proprio Tombat do jogador usando a habilidade.
--
-- Isso significa que o mod dependia justamente do pal que ele existe para dispensar. Uma
-- rodada de teste sem acionar a habilidade mostrou o efeito com todas as letras: dez
-- ciclos seguidos de "classe de busca nao encontrada", com jogador online.
--
-- LoadAsset (API do UE4SS, nao funcao membro do jogo) resolve, com o formato certo: o
-- caminho do pacote SOZINHO e aceito sem erro e nao carrega nada; `Pacote.Objeto` carrega.
-- Os dois foram medidos, tentando os candidatos em ordem e relatando qual pegou, em vez de
-- chutar um formato por restart. A ordem da lista guarda o resultado.
--
-- Custo de tentar: LoadAsset com caminho invalido nao derruba nada - e API do loader, e
-- pcall alcanca. O que derruba neste build e funcao MEMBRO do jogo com aridade errada.
--
-- Um cache por PACOTE, e cada um confere validade antes de reusar - ver o comentario em
-- palUtility sobre o SIGSEGV que a falta dessa checagem causou.
local classePorPacote = {}
local jaRelatouCarga = {}

local function procuraClasse(caminhos)
    for _, nome in ipairs({ caminhos.classe, caminhos.padrao }) do
        local achado = safeCall(function() return StaticFindObject(nome) end)
        if isAlive(achado) then return achado, nome end
    end
    return nil
end

local function classeDeBusca(pacote)
    local guardada = classePorPacote[pacote]
    if isAlive(guardada) then return guardada end

    local caminhos = caminhosDe(pacote)
    local achado = procuraClasse(caminhos)
    if achado ~= nil then
        classePorPacote[pacote] = achado
        return achado
    end

    if type(LoadAsset) ~= "function" then
        if not jaRelatouCarga[pacote] then
            jaRelatouCarga[pacote] = true
            -- Aviso claro em vez de "nao encontrada" para sempre: sem LoadAsset o mod volta
            -- a depender de alguem usar um Pal de busca, que e o defeito que ele corrige.
            log("LoadAsset indisponivel neste build - sem como carregar " .. pacote)
        end
        return nil
    end

    -- `Pacote.Objeto` primeiro porque foi o medido; o pacote sozinho fica como alternativa
    -- caso uma atualizacao mude o comportamento do loader.
    for _, caminho in ipairs({ caminhos.objeto, pacote, caminhos.classe }) do
        local ok = pcall(function() LoadAsset(caminho) end)
        local depois, onde = procuraClasse(caminhos)
        if depois ~= nil then
            if not jaRelatouCarga[pacote] then
                jaRelatouCarga[pacote] = true
                log(string.format("classe carregada: %s (via %s)", onde, caminho))
            end
            classePorPacote[pacote] = depois
            return depois
        end
        if not ok and not jaRelatouCarga[pacote] then
            detalhe("LoadAsset recusou " .. caminho)
        end
    end

    if not jaRelatouCarga[pacote] then
        jaRelatouCarga[pacote] = true
        log("nenhum formato de caminho carregou " .. pacote .. " - ver README")
    end
    return nil
end

-- O sistema de busca e um objeto do PalGameInstance, e o jogo o obtem passando qualquer
-- objeto do mundo como contexto - na medicao passou a propria acao de IA. Aqui vai o
-- controlador do jogador, que serve de contexto igual.
local function sistemaDeBusca(controlador)
    local utility = palUtility()
    if utility == nil then return nil end
    local sistema = safeCall(function()
        return utility:GetCoopSkillSearchSystem(controlador)
    end)
    if isAlive(sistema) then return sistema end
    return nil
end

-- O register que o Tick exige. E subobjeto do proprio sistema de busca, um por servidor -
-- no jogo quem o passa e a acao de IA do parceiro.
local function registroDeLocais()
    if isAlive(registroCache) then return registroCache end
    registroCache = safeCall(function()
        return FindFirstOf("PalCoopSkillSearchLocationRegister")
    end)
    if isAlive(registroCache) then
        detalhe("register de locais resolvido")
        return registroCache
    end
    registroCache = nil
    return nil
end

---------------------------------------------------------
-- Dados do jogador
---------------------------------------------------------
local function pawnDe(controlador)
    local pawn = safeCall(function() return controlador.Pawn end)
    if isAlive(pawn) then return pawn end
    return nil
end

local function origemDe(pawn)
    -- FVector pronto, vindo do motor: nao se monta struct neste build.
    local loc = safeCall(function() return pawn:K2_GetActorLocation() end)
    if loc == nil then return nil end
    -- Ler X confirma que e vetor de verdade e nao um wrapper vazio; property, nao
    -- chamada, entao ler nao pode derrubar nada.
    if type(safeCall(function() return loc.X end)) ~= "number" then return nil end
    return loc
end

-- O guid do requerente. `player` devolve o FGuid que o proprio jogo guarda no PlayerState
-- - de novo, struct pronto. `zero` monta a alternativa a mao, e e o unico lugar do mod
-- que constroi struct; e uma tabela de quatro inteiros, o mesmo formato que o PalUtility
-- ja aceita para chat em producao.
local function guidDe(controlador)
    if cfg.requesterGuid == "zero" then
        return { A = 0, B = 0, C = 0, D = 0 }
    end
    local estado = safeCall(function() return controlador.PlayerState end)
    if not isAlive(estado) then return nil end
    local guid = safeCall(function() return estado.PlayerUId end)
    if guid == nil then return nil end
    return guid
end

local function nivelDe(controlador)
    if cfg.minPlayerLevel <= 0 then return nil end     -- sem gate: nao le nem gasta
    local pawn = pawnDe(controlador)
    if pawn == nil then return nil end
    local param = safeCall(function() return pawn.CharacterParameterComponent end)
    if not isAlive(param) then return nil end
    local nivel = safeCall(function() return param.Level end)
    if type(nivel) == "number" then return nivel end
    return nil
end

---------------------------------------------------------
-- Instrumento: pontos registrados por varredura
---------------------------------------------------------
-- A primeira versao disto vigiava o raio que o jogo passa para
-- SearchDungeonPortalAndMapObjects, supondo que uma varredura em expansao chamaria a
-- busca varias vezes com raio crescente. Errado, e o proprio log provou: o Search roda
-- UMA vez por Start, inclusive com um Pal de verdade usando a habilidade (apareceu
-- "10000 x1"). O raio que cresce e o GetCurrentSearchRadius, interno, e nao passa por
-- aquele parametro - entao aquela medida nunca poderia acusar expansao, nem quando ela
-- estivesse acontecendo. Media com precisao a pergunta errada.
--
-- O que responde e quantos PONTOS entraram na bussola: OnAddedLocationForCompass dispara
-- um por ponto. Se ticar serve para algo, ticar registra mais pontos.
local pontosNaVarredura = 0

-- Acumulado para o resumo periodico. Uma linha por varredura era prova de vida honesta e
-- virou poluicao: 331 linhas em 37 minutos, com dois jogadores online - mais que todos os
-- outros mods somados. O resumo mantem a prova e devolve o log.
local totalVarreduras, totalPontos = 0, 0

-- O gancho de contagem entra SEMPRE, independente de logSearchDetail.
--
-- Ele saia antes de registrar quando logSearchDetail era false, e o resumo periodico - que
-- e o unico log que sobrou - passou a reportar "0 ponto(s) novo(s)" em todo periodo,
-- inclusive nos de 120 varreduras. Nao era o mod achando nada: era o contador nunca sendo
-- incrementado. Um zero que parece medicao e pior que nao reportar numero nenhum.
--
-- logSearchDetail agora controla so a linha POR VARREDURA, que e o que fazia volume. O
-- gancho em si custa um incremento por ponto.
local function instalaMedicao()
    if type(RegisterHook) ~= "function" then
        log("RegisterHook indisponivel - o resumo nao tera contagem de pontos")
        return
    end
    local ok = pcall(function()
        RegisterHook("/Script/Pal.PalCoopSkillSearchBase:OnAddedLocationForCompass",
            function() pontosNaVarredura = pontosNaVarredura + 1 end)
    end)
    if not ok then
        log("gancho de contagem recusado - o resumo nao tera contagem de pontos")
    end
end

---------------------------------------------------------
-- Quem tica a busca
---------------------------------------------------------
-- Dirige uma varredura ja iniciada: chama Tick em intervalo, um numero fixo de vezes, e
-- relata quantos pontos entraram na bussola quando acaba.
--
-- Contagem fixa em vez de "ate terminar" de proposito: as funcoes que diriam se acabou
-- (IsFinished, IsRunning) tem aridade que nunca foi medida, e chamar funcao membro com
-- aridade errada mata o processo sem chance de pcall. Um numero de voltas conhecido
-- entrega o mesmo alcance sem apostar em assinatura nenhuma.
--
-- Ticar uma busca que o jogo ja encerrou nao e problema: a guarda e do proprio jogo, que
-- e quem sabe o estado.
-- O register entra por parametro, resolvido uma vez por varredura, porque resolve-lo aqui
-- era resolve-lo por tick: FindFirstOf varre os objetos do jogo, e sao 60 ticks por
-- varredura por jogador.
--
-- Mas o ponteiro E revalidado a cada tick, e isso nao e paranoia: guardar userdata do jogo
-- por 12 segundos sem conferir foi metade da causa de um SIGSEGV nesta mesma funcao. O
-- isAlive e barato - le endereco e chama IsValid - e nao varre nada; o que era caro era o
-- FindFirstOf, que agora so roda se a revalidacao falhar.
local function dirige(busca, restantes, delta, comTick, registro)
    if restantes <= 0 or not isAlive(busca) then
        if cfg.logSearchDetail then
            log(string.format("varredura terminada: %d pontos na bussola (tick %s)",
                pontosNaVarredura, comTick and "ligado" or "DESLIGADO"))
        end
        totalVarreduras = totalVarreduras + 1
        totalPontos = totalPontos + pontosNaVarredura
        pontosNaVarredura = 0
        return
    end

    if comTick then
        -- Revalida, e so vai atras de outro se este morreu no meio da varredura.
        if not isAlive(registro) then
            registro = registroDeLocais()
        end
        if isAlive(registro) then
            -- Aridade medida por gancho: Tick(float, PalCoopSkillSearchLocationRegister).
            local ok = pcall(function() busca:Tick(delta, registro) end)
            if not ok then detalhe("Tick recusado") end
        else
            detalhe("register indisponivel - varredura fica no raio inicial")
        end
    end

    pcall(function()
        ExecuteInGameThreadWithDelay(cfg.tickMs, function()
            dirige(busca, restantes - 1, delta, comTick, registro)
        end)
    end)
end

---------------------------------------------------------
-- Ciclo
---------------------------------------------------------
-- Um objeto de busca por jogador E POR BUSCA, guardado entre ciclos. Criar um novo a cada
-- volta deixaria lixo pendurado no sistema do jogo; o objeto e reaproveitado e so
-- re-Startado.
--
-- A chave junta o nome completo do controlador com o pacote da busca. O controlador porque
-- userdata nao serve de chave e reconectar cria um controlador novo; o pacote porque duas
-- buscas do mesmo jogador sao dois objetos distintos, e uma chave so por jogador faria a
-- segunda busca reusar o objeto da primeira - com a classe errada.
local buscaPorJogador = {}
local ciclos = 0

local function nomeDe(obj)
    local n = safeCall(function() return obj:GetFullName() end)
    if type(n) == "string" then return n end
    return nil
end

local function buscaDe(controlador, chaveJogador, pacote)
    local chave = chaveJogador .. "|" .. pacote
    local existente = buscaPorJogador[chave]
    if isAlive(existente) then return existente end

    local sistema = sistemaDeBusca(controlador)
    if sistema == nil then return nil, "sistema de busca indisponivel" end
    local classe = classeDeBusca(pacote)
    if classe == nil then return nil, "classe nao carregada" end

    local busca = safeCall(function() return sistema:CreateSearchObject(classe) end)
    if not isAlive(busca) then return nil, "CreateSearchObject nao devolveu objeto" end

    buscaPorJogador[chave] = busca
    detalhe("objeto de busca criado: " .. chave)
    return busca
end

local function atendeJogador(controlador)
    local chave = nomeDe(controlador)
    if chave == nil then return false, "controlador sem nome" end

    if cfg.minPlayerLevel > 0 then
        local nivel = nivelDe(controlador)
        -- Nivel ilegivel nao bloqueia: o gate existe para excluir personagem novo, e
        -- tratar "nao sei" como "nao pode" tiraria o recurso de quem tem direito por uma
        -- falha de leitura.
        if nivel ~= nil and nivel < cfg.minPlayerLevel then
            return false, string.format("nivel %d < %d", nivel, cfg.minPlayerLevel)
        end
    end

    local pawn = pawnDe(controlador)
    if pawn == nil then return false, "sem pawn (carregando ou morto)" end
    local origem = origemDe(pawn)
    if origem == nil then return false, "posicao ilegivel" end
    local guid = guidDe(controlador)
    if guid == nil then return false, "guid do jogador ilegivel" end

    -- Com abTest, uma varredura tica e a seguinte nao. Alternar, em vez de rodar duas
    -- sessoes separadas, porque a contagem de pontos depende muito de ONDE o jogador
    -- esta: comparar duas varreduras seguidas no mesmo lugar isola o efeito do tick, que
    -- e a pergunta. Comparar lugares diferentes nao responderia nada.
    local comTick = (not cfg.abTest) or (ciclos % 2 == 1)
    local voltas = math.max(1, math.floor(cfg.sweepSeconds * 1000 / cfg.tickMs))
    local registro = comTick and registroDeLocais() or nil
    if comTick and registro == nil then
        detalhe("register indisponivel - varredura fica no raio inicial")
    end

    -- Uma varredura por busca configurada, no mesmo ciclo e do mesmo ponto. E o que o jogo
    -- faz com dois pals de busca no time, e o motivo de os icones nao se atrapalharem: cada
    -- busca registra o tipo dela na mesma lista de localizacoes.
    local atendidas, falhas = 0, {}
    for _, def in ipairs(cfg.searches) do
        local pacote = type(def) == "table" and def.package or nil
        if type(pacote) ~= "string" then
            falhas[#falhas + 1] = "entrada de busca sem package"
        else
            local busca, motivo = buscaDe(controlador, chave, pacote)
            if busca == nil then
                falhas[#falhas + 1] = (def.label or pacote) .. ": " .. tostring(motivo)
            else
                -- Aridade medida por gancho: Start(FVector, int32, FGuid).
                -- O rank e por busca: a tabela do jogo e por habilidade, e a do Nox nao e a
                -- do Tombat (25000 de raio inicial no rank 5, contra 20000).
                local rank = tonumber(def.rank) or 5
                local ok = pcall(function() busca:Start(origem, rank, guid) end)
                if not ok then
                    falhas[#falhas + 1] = (def.label or pacote) .. ": Start recusado"
                else
                    atendidas = atendidas + 1
                    dirige(busca, voltas, cfg.tickMs / 1000, comTick, registro)
                end
            end
        end
    end

    if atendidas == 0 then
        return false, #falhas > 0 and table.concat(falhas, "; ") or "nenhuma busca configurada"
    end
    return true
end

local function ciclo()
    ciclos = ciclos + 1

    local controladores = nil
    for _, nome in ipairs(CLASSES_CONTROLADOR) do
        local lista = safeCall(function() return FindAllOf(nome) end)
        if type(lista) == "table" and #lista > 0 then controladores = lista; break end
    end

    local atendidos, recusados = 0, {}
    if controladores ~= nil then
        for _, controlador in ipairs(controladores) do
            if isAlive(controlador) then
                local ok, motivo = atendeJogador(controlador)
                if ok then atendidos = atendidos + 1
                else recusados[#recusados + 1] = motivo or "?" end
            end
        end
    end

    -- Resumo periodico: uma linha a cada N ciclos, com o que aconteceu no periodo. E a
    -- prova de vida do mod sem uma linha por varredura. Zero pontos e informacao tambem:
    -- significa que a vizinhanca ja esta toda registrada, porque OnAddedLocationForCompass
    -- dispara so para ponto novo.
    if cfg.summaryEveryCycles > 0 and ciclos % cfg.summaryEveryCycles == 0 then
        log(string.format("resumo: %d ciclos, %d varredura(s), %d ponto(s) novo(s) na bussola",
            cfg.summaryEveryCycles, totalVarreduras, totalPontos))
        totalVarreduras, totalPontos = 0, 0
    end

    if cfg.logCycles then
        if atendidos > 0 or #recusados > 0 then
            local extra = #recusados > 0 and ("; nao atendidos: " .. table.concat(recusados, ", ")) or ""
            log(string.format("busca disparada para %d jogador(es)%s", atendidos, extra))
        elseif ciclos % 15 == 1 then
            -- Servidor vazio e o caso normal a maior parte do tempo; dizer isso a cada
            -- 20s so enche o log.
            log("nenhum jogador online")
        end
    end

    pcall(function()
        ExecuteInGameThreadWithDelay(cfg.intervalSeconds * 1000, ciclo)
    end)
end

---------------------------------------------------------
-- Entrada
---------------------------------------------------------
if type(ExecuteInGameThreadWithDelay) ~= "function" then
    log("ExecuteInGameThreadWithDelay indisponivel - o mod nao roda neste build")
    return
end

local rotulos = {}
for _, def in ipairs(cfg.searches) do
    rotulos[#rotulos + 1] = string.format("%s(rank %s)",
        type(def) == "table" and (def.label or def.package) or "?",
        type(def) == "table" and tostring(def.rank or 5) or "?")
end
log(string.format(
    "carregado (config %s): varredura de %ds a cada %ds, tick %dms, guid %s, nivel minimo %d"
    .. ", buscas: %s",
    veioDoArquivo and "lida" or "PADRAO, arquivo nao lido",
    cfg.sweepSeconds, cfg.intervalSeconds, cfg.tickMs,
    cfg.requesterGuid, cfg.minPlayerLevel,
    #rotulos > 0 and table.concat(rotulos, ", ") or "NENHUMA"))

instalaMedicao()

-- Primeira volta com folga: o PalUtility e o mapa precisam existir antes.
ExecuteInGameThreadWithDelay(30000, ciclo)
