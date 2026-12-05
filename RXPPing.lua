--[[--------------------------------------------------------------------
    RXPPing — auto-/ping al targetear el objetivo del paso actual de
    RestedXP (RXPGuides). Para WoW Forever.

    Qué hace:
      • Lee los objetivos del paso activo de la guía (RXP.targeting).
      • Cuando targeteas (o haces mouseover) a uno de esos objetivos,
        lanza automáticamente el slash /ping con el tipo que corresponde:
          - mobs hostiles  -> /ping Atacar
          - NPCs amistosos -> /ping Marcar
          - unitscan/rare  -> configurable (por defecto Atacar)
      • Funciona con mobs en sigilo: se dispara al cambiar de objetivo
        (p. ej. con la macro /targetexact de RXP), no depende de nameplates.
      • Anti-spam: enfriamiento por unidad y global.

    Comandos:
      /rxpping              activa/desactiva
      /rxpping ahora        ping manual al objetivo actual
      /rxpping test         ping de prueba (sin necesidad de guía)
      /rxpping estado       muestra el estado
      /rxpping tipo <tipo> <ping>   cambia el ping de un tipo
                                    (tipos: mob, friendly, unitscan, rare)
      /rxpping sonido on|off
      /rxpping ayuda

    Ejemplos:
      /rxpping tipo rare Alerta
      /rxpping tipo friendly Marcar
----------------------------------------------------------------------]]

local ADDON_NAME = ...
local ADDON = {}

-- ── Locale ──────────────────────────────────────────────────────────
local L = setmetatable({}, { __index = function(t, k) return k end })
local locale = GetLocale()
if locale == "esES" or locale == "esMX" then
    L["RXPPing ON"]                          = "RXPPing ACTIVADO"
    L["RXPPing OFF"]                         = "RXPPing DESACTIVADO"
    L["Ping sent"]                           = "Ping enviado"
    L["Current target is not a guide target"] = "El objetivo actual no es un objetivo de la guía"
    L["No current target"]                   = "Sin objetivo"
    L["RXPGuides not detected"]              = "RXPGuides no detectado (se reintentará)"
    L["Guide targets loaded"]                = "Objetivos de guía cargados"
    L["Sound"]                               = "Sonido"
    L["Usage: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"] =
        "Uso: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"
    L["Ping type for %s set to %s"]          = "Ping de %s puesto a %s"
    L["Kinds"]                               = "Tipos"
    L["auto-ping on targeting the current RestedXP guide step target"] =
        "auto-ping al targetear el objetivo del paso actual de la guía RestedXP"
end

-- ── Defaults ────────────────────────────────────────────────────────
local DEFAULTS = {
    enabled       = true,
    pingOnTarget  = true,
    pingOnMouseover = true,
    sound         = false,
    -- segundos antes de volver a hacer ping a la MISMA unidad
    unitCooldown  = 3,
    -- segundos mínimos entre dos pings cualesquiera
    globalCooldown = 0.8,
    -- tipo de /ping por categoría de objetivo
    types = {
        friendly = "Marcar",   -- NPC amistoso (entregar/aceptar misión)
        mob      = "Atacar",   -- mob hostil a matar
        unitscan = "Atacar",   -- objetivo especial / quest mob
        rare     = "Atacar",   -- raro
    },
}

-- ── Estado ──────────────────────────────────────────────────────────
local lastPingByUnit = {}   -- [nombre_lower] = GetTime()
local lastPingAt     = 0
local lastTargetName = nil
local rxpReady       = false

-- ── Utilidades ──────────────────────────────────────────────────────
local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cFF33FF99RXPPing|r: " .. msg)
end

local function CleanName(name)
    if not name then return nil end
    -- quita el sufijo ::123456 que usan las guías
    name = tostring(name):gsub("::%d+$", "")
    return name
end

local function Now() return GetTime() end

-- Guardado
local function LoadDB()
    if type(RXPPingDB) ~= "table" then RXPPingDB = {} end
    for k, v in pairs(DEFAULTS) do
        if RXPPingDB[k] == nil then
            if type(v) == "table" then
                local t = {}
                for k2, v2 in pairs(v) do t[k2] = v2 end
                RXPPingDB[k] = t
            else
                RXPPingDB[k] = v
            end
        end
    end
    -- tipos faltantes
    for k, v in pairs(DEFAULTS.types) do
        if RXPPingDB.types[k] == nil then RXPPingDB.types[k] = v end
    end
    ADDON.DB = RXPPingDB
end

-- ── Acceso a RXPGuides ──────────────────────────────────────────────
local function GetRXP()
    -- RXP = tabla principal del addon (depuración, ya expuesta por RXP)
    if type(_G.RXP) == "table" and _G.RXP.targeting then return _G.RXP end
    -- respaldo: instancia AceAddon
    if type(_G.RXPGuides) == "table" then
        local t = _G.RXPGuides
        if t.targeting then return t end
        if t.GetModule and t:GetModule("Targeting", true) then return t end
    end
    return nil
end

-- Devuelve: nombre_limpio -> tipo ("friendly"|"mob"|"unitscan"|"rare")
local function BuildTargetMap()
    local map = {}
    local RXP = GetRXP()
    if not RXP or not RXP.targeting or not RXP.targeting.GetCurrentTargets then
        return map
    end

    local ok, targetList, mobList, unitscanList, rareTargets =
        pcall(RXP.targeting.GetCurrentTargets)
    if not ok then return map end

    local function add(list, kind)
        if type(list) ~= "table" then return end
        for _, name in pairs(list) do
            local n = CleanName(name)
            if n and n ~= "" then
                local k = n:lower()
                -- los primeros tienen prioridad (friendly < mob < unitscan < rare
                -- se registran en orden de especificidad abajo)
                if not map[k] then map[k] = kind end
            end
        end
    end

    -- orden: el más específico gana si un nombre está en varias listas
    add(targetList,    "friendly")
    add(mobList,       "mob")
    add(unitscanList,  "unitscan")
    add(rareTargets,   "rare")
    return map
end

-- ── Envío del slash /ping ───────────────────────────────────────────
-- ── Envío del slash /ping vía MACRO SEGURA ─────────────────────────
-- OJO: invocar SlashCmdList["PING"] o ChatEdit_SendText desde un addon
-- provoca ADDON_ACTION_BLOCKED ("solo disponible para la UI de Blizzard").
-- La vía segura es un botón con SecureActionButtonTemplate cuyo macrotext
-- contiene el slash: el cliente lo ejecuta como si lo hubiera tecleado el
-- jugador (es lo que hace RXP con /tm en Forever).
local pingButton = CreateFrame("Button", "RXPPingSecureButton", UIParent, "SecureActionButtonTemplate")
pingButton:Hide()
pingButton:SetAttribute("type", "macro")

local pendingPing = nil -- comando pendiente por estar en combate

local function ExecuteMacro(command)
    if InCombatLockdown() then
        pendingPing = command
        return false
    end
    if pendingPing then pendingPing = nil end
    pingButton:SetAttribute("macrotext", command)
    pingButton:Click()
    return true
end

local function RunSlashCommand(command)
    return ExecuteMacro(command)
end

local function SendPing(kind, unitName)
    local pingType = ADDON.DB.types[kind] or "Atacar"
    if pingType == "" or pingType == "off" or pingType == "none" then return false end

    local command = "/ping " .. pingType
    local ok = ExecuteMacro(command)
    if ok then
        lastPingAt = Now()
        if unitName then lastPingByUnit[unitName:lower()] = lastPingAt end
        if ADDON.DB.sound then
            PlaySound("RaidWarning") -- feedback discreto
        end
    elseif pendingPing == command then
        -- en combate: se enviará al salir (PLAYER_REGEN_ENABLED)
        lastPingAt = Now()
        if unitName then lastPingByUnit[unitName:lower()] = lastPingAt end
    end
    return ok
end

-- Al salir de combate, envía el ping que quedó pendiente
local function FlushPendingPing()
    if pendingPing and not InCombatLockdown() then
        local cmd = pendingPing
        pendingPing = nil
        pingButton:SetAttribute("macrotext", cmd)
        pingButton:Click()
    end
end

-- Engancha los botones de objetivo de RXP para que su macro también haga /ping.
-- Así, al pulsar el botón de RXP (clic real del usuario) targetea Y hace ping,
-- incluso en combate.
local function HookRXPButtons()
    local RXP = GetRXP()
    if not RXP or not RXP.targeting then return end
    local targeting = RXP.targeting
    if targeting.__rxpping_hooked then return end
    local orig = targeting.ConfigureTargetButton
    if type(orig) ~= "function" then return end

    targeting.ConfigureTargetButton = function(self, button, targetName, kind, index, marking, targetMacro)
        orig(self, button, targetName, kind, index, marking, targetMacro)
        if not (ADDON.DB and ADDON.DB.enabled) then return end
        if targetMacro then return end -- macro personalizada del usuario: no tocar
        local pingType = ADDON.DB.types[kind] or "Atacar"
        if not pingType or pingType == "" or pingType == "off" or pingType == "none" then return end
        local macrotext = button:GetAttribute("macrotext")
        if type(macrotext) == "string" and not macrotext:find("/ping", 1, true) then
            button:SetAttribute("macrotext", macrotext .. "\n/ping " .. pingType)
        end
    end
    targeting.__rxpping_hooked = true
end

-- ── Núcleo: evaluar una unidad ──────────────────────────────────────
local function EvaluateUnit(unit)
    if not ADDON.DB.enabled then return end
    if not unit or not UnitExists(unit) then return end
    if UnitIsPlayer(unit) then return end
    if UnitIsUnit(unit, "pet") then return end

    local name = CleanName(UnitName(unit))
    if not name or name == "" then return end

    local map = BuildTargetMap()
    local kind = map[name:lower()]
    if not kind then return end

    -- anti-spam
    local now = Now()
    if now - lastPingAt < (ADDON.DB.globalCooldown or 0.8) then return end
    local last = lastPingByUnit[name:lower()]
    if last and (now - last) < (ADDON.DB.unitCooldown or 3) then return end

    SendPing(kind, name)
end

-- ── Eventos ─────────────────────────────────────────────────────────
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
eventFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

eventFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        LoadDB()
        self:UnregisterEvent("ADDON_LOADED")

    elseif event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        HookRXPButtons()
        if GetRXP() then
            if not rxpReady then
                rxpReady = true
                Print(L["Guide targets loaded"])
            end
        else
            -- RXP puede cargar después; lo reintentamos en el temporizador
            C_Timer.After(3, function()
                if GetRXP() and not rxpReady then
                    rxpReady = true
                    HookRXPButtons()
                    Print(L["Guide targets loaded"])
                end
            end)
            HookRXPButtons()
        end

    elseif event == "PLAYER_REGEN_ENABLED" then
        FlushPendingPing()

    elseif event == "PLAYER_TARGET_CHANGED" then
        if ADDON.DB and ADDON.DB.pingOnTarget then
            lastTargetName = CleanName(UnitName("target"))
            EvaluateUnit("target")
        end

    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        if ADDON.DB and ADDON.DB.pingOnMouseover then
            EvaluateUnit("mouseover")
        end
    end
end)

-- Temporizador de respaldo (0.5 s): cubre el caso de "ya lo tenía targeteado"
-- y de cambios de paso de la guía sin cambiar de objetivo.
local ticker = CreateFrame("Frame")
local elapsedAcc = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
    elapsedAcc = elapsedAcc + elapsed
    if elapsedAcc < 0.5 then return end
    elapsedAcc = 0

    if not ADDON.DB or not ADDON.DB.enabled then return end
    if not ADDON.DB.pingOnTarget then return end

    local name = CleanName(UnitName("target"))
    if not name or name == "" then return end
    -- solo re-evalúa si el objetivo no cambió hace poco (evita doble ping)
    if name ~= lastTargetName then return end

    -- si ya se hizo ping hace poco a esta unidad, el debounce interno lo frena
    EvaluateUnit("target")
end)

-- ── Slash commands ──────────────────────────────────────────────────
SLASH_RXPPING1 = "/rxpping"
SLASH_RXPPING2 = "/rpp"
SlashCmdList["RXPPING"] = function(msg)
    local raw = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    msg = raw:lower()

    if msg == "" then
        ADDON.DB.enabled = not ADDON.DB.enabled
        Print(ADDON.DB.enabled and L["RXPPing ON"] or L["RXPPing OFF"])
        return
    end

    if msg == "on" or msg == "activar" then
        ADDON.DB.enabled = true
        Print(L["RXPPing ON"])
        return
    end

    if msg == "off" or msg == "desactivar" then
        ADDON.DB.enabled = false
        Print(L["RXPPing OFF"])
        return
    end

    if msg == "estado" or msg == "status" then
        Print(string.format("enabled=%s | target=%s | mouseover=%s | sonido=%s",
            tostring(ADDON.DB.enabled), tostring(ADDON.DB.pingOnTarget),
            tostring(ADDON.DB.pingOnMouseover), tostring(ADDON.DB.sound)))
        Print(string.format("%s: mob=%s friendly=%s unitscan=%s rare=%s",
            L["Kinds"],
            ADDON.DB.types.mob, ADDON.DB.types.friendly,
            ADDON.DB.types.unitscan, ADDON.DB.types.rare))
        return
    end

    if msg == "test" then
        local command = "/ping " .. (ADDON.DB.types.mob or "Atacar")
        if RunSlashCommand(command) then
            Print(L["Ping sent"] .. " (" .. command .. ")")
        end
        return
    end

    if msg == "ahora" or msg == "now" then
        if not UnitExists("target") then
            Print(L["No current target"])
            return
        end
        local name = CleanName(UnitName("target"))
        local map = BuildTargetMap()
        local kind = map[name and name:lower() or ""]
        if not kind then
            Print(L["Current target is not a guide target"])
            return
        end
        -- ping manual: ignora el debounce
        SendPing(kind, name)
        Print(L["Ping sent"] .. " [" .. kind .. "] " .. (name or ""))
        return
    end

    if msg == "sonido on" or msg == "sound on" then
        ADDON.DB.sound = true
        Print(L["Sound"] .. ": ON")
        return
    end
    if msg == "sonido off" or msg == "sound off" then
        ADDON.DB.sound = false
        Print(L["Sound"] .. ": OFF")
        return
    end

    -- /rxpping tipo <kind> <ping>  (el ping puede tener varias palabras)
    -- usa `raw` para conservar mayúsculas: "/ping Atacar"
    local kindTok, pingRest = raw:match("^[Tt]ipo%s+(%S+)%s+(.+)$")
    if not kindTok then
        kindTok, pingRest = raw:match("^[Tt]ype%s+(%S+)%s+(.+)$")
    end
    if kindTok and pingRest then
        local kind = kindTok:lower()
        if kind == "friendly" or kind == "amistoso" then kind = "friendly"
        elseif kind == "mob" or kind == "mobs" then kind = "mob"
        elseif kind == "unitscan" or kind == "scan" then kind = "unitscan"
        elseif kind == "rare" or kind == "raro" then kind = "rare"
        else
            Print(L["Usage: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"])
            return
        end
        -- conserva la escritura del usuario; capitaliza la primera letra
        local ping = pingRest:gsub("^%s+", ""):gsub("%s+$", "")
        ping = ping:gsub("^%l", string.upper)
        ADDON.DB.types[kind] = ping
        Print(string.format(L["Ping type for %s set to %s"], kind, ping))
        return
    end

    if msg == "ayuda" or msg == "help" then
        Print(L["auto-ping on targeting the current RestedXP guide step target"])
        Print("/rxpping — " .. L["RXPPing ON"] .. " / " .. L["RXPPing OFF"])
        Print("/rxpping ahora | test | estado | sonido on|off")
        Print(L["Usage: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"])
        return
    end

    Print(L["Usage: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"])
end

-- Nombre público por si otro addon quiere consultar
_G.RXPPing = ADDON
ADDON.RunSlashCommand = RunSlashCommand
ADDON.HookRXPButtons = HookRXPButtons
ADDON.FlushPendingPing = FlushPendingPing
ADDON.SendPing = SendPing
ADDON.GetTargetMap = BuildTargetMap
