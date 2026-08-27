-- CompassProbe v3 - sonda descartavel, de leitura pura.
--
-- O QUE JA ESTA RESPONDIDO (v1 e v2, medido, nao suposto)
--
-- O maquinario da busca da bussola vive DENTRO do processo do servidor: instancia viva
-- de BP_CoopSkillSearchSystem_C sob o PalGameInstance, e a porta de entrada e
-- /Script/Pal.PalUtility:GetCoopSkillSearchSystem - o mesmo objeto que ja entrega chat
-- em producao. E a lista de localizacoes e REPLICADA (PalLocationReplicator,
-- FastPalLocationRepInfoArray, PalLocationRepInfo), o que fecha a duvida que derrubou a
-- ideia de mexer na mira de captura: ali a funcao era do cliente; aqui o cliente so
-- desenha o que o servidor registrou.
--
-- A aridade tambem saiu, contando o Context como primeiro argumento:
--
--   PalUtility:GetCoopSkillSearchSystem          2  (Context + 1)
--   PalCoopSkillSearchSystem:CreateSearchObject  2  (Context + 1)
--   PalCoopSkillSearchBase:Start                 4  (Context + 3)
--   PalCoopSkillSearchBase:OnAddedLocationForCompass  3  (Context + 2)
--
-- O QUE ESTA VERSAO VAI BUSCAR
--
--   1. O VALOR de cada parametro. Na v2 todos sairam como "userdata <sem GetFullName>"
--      porque parametro de gancho no UE4SS nao e o valor: e um envelope, e o valor sai
--      por :get(). Sem os valores, a aridade sozinha nao basta - saber que
--      CreateSearchObject recebe um parametro nao diz se e um enum de tipo de busca, uma
--      classe ou um ator.
--
--   2. A classe CONCRETA que o Tombat usa. `Start` foi gancho na classe base, entao o
--      Context diz qual subclasse realmente rodou.
--
--   3. Os ganchos que nao dispararam. SearchDungeonPortal e
--      RegisterMapObjectLocationsToCompass ficaram calados no teste, o que sugere que o
--      Tombat entra por SearchDungeonPortalAndMapObjects - que a v2 nao cobriu. Agora
--      cobre, junto com o modulo de habilidade e o registro no gerenciador.
--
--   4. O RETORNO de CreateSearchObject, via gancho de pos-chamada. E o objeto de busca
--      que o mod vai precisar guardar.
--
-- Continua sem escrever nada: nenhuma propriedade alterada, nenhuma funcao de gameplay
-- chamada. As unicas chamadas sao :get() no envelope de parametro e GetFullName no que
-- sair dele - leitura, com aridade certa.
--
-- DEPOIS DO TESTE: remover.

local MOD_NAME = "CompassProbe"

local function log(msg)
    print("[" .. MOD_NAME .. "] " .. msg .. "\n")
    io.stderr:write("[" .. MOD_NAME .. "] " .. msg .. "\n")
end

---------------------------------------------------------
-- Descricao de valor
---------------------------------------------------------
local function tenta(f)
    local ok, v = pcall(f)
    if ok then return v end
    return nil
end

-- Abre o envelope. Um parametro de gancho responde a :get(); um valor solto ja e o
-- proprio valor. Tentar :get() no que nao tem gera erro de Lua, que pcall pega - o
-- perigo deste build e funcao MEMBRO do jogo com aridade errada, nao campo inexistente.
local function abre(v)
    if type(v) ~= "userdata" then return v, "direto" end
    local dentro = tenta(function() return v:get() end)
    if dentro ~= nil then return dentro, "get()" end
    return v, "cru"
end

local function descreve(v)
    local dentro, via = abre(v)
    local t = type(dentro)

    if t == "number" or t == "boolean" or t == "string" then
        return string.format("%s = %s   [%s]", t, tostring(dentro), via)
    end
    if t ~= "userdata" then
        return string.format("%s (%s)   [%s]", t, tostring(dentro), via)
    end

    -- Objeto: o nome completo identifica classe e instancia de uma vez.
    local nome = tenta(function() return dentro:GetFullName() end)
    if type(nome) == "string" then
        return string.format("objeto %s   [%s]", nome, via)
    end

    -- Sem nome completo: provavelmente struct. Vetor e o caso que interessa (origem da
    -- busca), e X/Y/Z sao campos, nao chamadas - ler nao pode derrubar nada.
    local x = tenta(function() return dentro.X end)
    if type(x) == "number" then
        return string.format("vetor X=%.1f Y=%.1f Z=%.1f   [%s]",
            x, tenta(function() return dentro.Y end) or 0,
            tenta(function() return dentro.Z end) or 0, via)
    end
    return string.format("userdata opaco   [%s]", via)
end

---------------------------------------------------------
-- Ganchos
---------------------------------------------------------
local ALVOS = {
    -- entrada
    "/Script/Pal.PalUtility:GetCoopSkillSearchSystem",
    "/Script/Pal.PalCoopSkillSearchSystem:CreateSearchObject",
    "/Script/Pal.PalCoopSkillSearchSystem:StartSearchEffect",
    -- ciclo de vida da busca
    "/Script/Pal.PalCoopSkillSearchBase:Start",
    "/Script/Pal.PalCoopSkillSearchBase:GetSearchRangeByRank",
    "/Script/Pal.PalCoopSkillSearchBase:GetRank",
    "/Script/Pal.PalCoopSkillSearchBase:Terminate",
    -- as buscas concretas: a v2 cobriu so a primeira, e ela ficou calada
    "/Script/Pal.PalCoopSkillSearchDungeonPortal:SearchDungeonPortal",
    "/Script/Pal.PalCoopSkillSearchDungeonPortalMapObject:SearchDungeonPortalAndMapObjects",
    "/Script/Pal.PalCoopSkillSearchMapObject:SearchMapObjects",
    -- registro do icone
    "/Script/Pal.PalCoopSkillSearchLocationRegister:RegisterMapObjectLocationsToCompass",
    "/Script/Pal.PalCoopSkillSearchBase:OnAddedLocationForCompass",
    "/Script/Pal.PalCoopSkillSearchBase:AddSearchResultParameter",
    -- modulo de habilidade, para ver quem inicia tudo
    "/Script/Pal.PalCoopSkillModuleBase:Start",
    "/Script/Pal.PalCoopSkillModuleBase:Initialize",
    "/Script/Pal.PalCoopSkillModuleBase:GetOwnerRank",
}

-- Um relato por alvo e por fase. A busca roda em Tick: sem essa trava, um unico uso da
-- habilidade produz milhares de linhas identicas.
local jaRelatou = {}

local function relata(alvo, fase, ...)
    local marca = alvo .. "|" .. fase
    if jaRelatou[marca] then return end
    jaRelatou[marca] = true

    local quantos = select("#", ...)
    local args = { ... }
    log(string.format("%s %s  (%d argumentos)", fase, alvo, quantos))
    for i = 1, quantos do
        -- arg1 e o Context: o `self` da chamada. E ele que revela a subclasse concreta
        -- quando o gancho esta numa classe base.
        log(string.format("   %s%d: %s", i == 1 and "context" or "arg", i, descreve(args[i])))
    end
end

local function instalaGanchos()
    if type(RegisterHook) ~= "function" then
        log("RegisterHook indisponivel - a sonda nao roda neste build")
        return 0
    end
    local n = 0
    for _, alvo in ipairs(ALVOS) do
        local ok = pcall(function()
            RegisterHook(alvo,
                function(...) relata(alvo, "ANTES", ...) end,
                -- O gancho de pos-chamada e o unico jeito de ver o RETORNO, que para
                -- CreateSearchObject e justamente o objeto que o mod vai guardar.
                function(...) relata(alvo, "DEPOIS", ...) end)
        end)
        if ok then n = n + 1 else log("gancho recusado: " .. alvo) end
    end
    return n
end

log("v3 carregada; " .. instalaGanchos() .. " ganchos armados (antes e depois de cada um)")
log("use a habilidade do Tombat uma vez - cada alvo relata uma vez por fase")
