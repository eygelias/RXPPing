--[[--------------------------------------------------------------------
    RXPPing — auto-/ping al targetear el objetivo del paso actual de
    RestedXP (RXPGuides). Para WoW Forever.

    Sigue el mismo método que Polestar (QoL/Buttons.lua):
      • Usa SLASH_PING1 (la palabra de slash del propio cliente).
      • La línea lleva el selector de unidad [@target] para que el ping
        caiga SOBRE EL OBJETIVO y no en el suelo del cursor.
      • Todo va en macros seguras (type/macrotext y type2/macrotext2),
        así funciona pulsado desde el teclado y en combate.

    Comandos:
      /rxpping              activa/desactiva
      /rxpping ahora        ping manual al objetivo actual
      /rxpping test         ping de prueba
      /rxpping estado       estado
      /rxpping tipo <tipo> <ping>   cambia el ping de una categoría
      /rxpping macro on|off   añade /ping al macro de RXP (el de la tecla)
      /rxpping formato <patrón>   patrón de la línea de ping
      /rxpping ayuda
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
    L["Guide targets loaded"]                = "Objetivos de guía cargados"
    L["Sound"]                               = "Sonido"
    L["Ping line"]                           = "Línea de ping"
    L["Usage: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"] =
        "Uso: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"
    L["Ping type for %s set to %s"]          = "Ping de %s puesto a %s"
    L["Kinds"]                               = "Tipos"
    L["auto-ping on targeting the current RestedXP guide step target"] =
        "auto-ping al targetear el objetivo del paso actual de la guía RestedXP"
    L["Macro ping"]                          = "Ping en el macro de RXP"
    L["Format set to %s"]                    = "Formato puesto a %s"
end

-- ── Defaults ────────────────────────────────────────────────────────
local DEFAULTS = {
    enabled         = true,
    pingOnTarget    = true,
    pingOnMouseover = false,
    macroPing       = true,   -- añadir /ping al macro personal de RXP
    sound           = false,
    useType         = true,   -- incluir el tipo (Atacar/Marcar) en la línea
    skipDead        = true,   -- ignorar mobs muertos (solo vivos; los NPCs no)
    disableInInstance = true, -- apagarse dentro de mazmorras/raids (evita bloqueos)
    unitCooldown    = 3,
    globalCooldown  = 0.8,
    -- {cmd} = SLASH_PING1, {tipo} = tipo de ping, {unit} = selector de unidad
    format          = "{cmd} {tipo} {unit}",
    types = {
        friendly = "Marcar",
        mob      = "Atacar",
        unitscan = "Atacar",
        rare     = "Atacar",
    },
}

-- ── Estado ──────────────────────────────────────────────────────────
local lastPingByUnit = {}
local lastPingAt     = 0
local lastTargetName = nil
local rxpReady       = false
local runtimeOff     = false   -- apagado por estar en una estancia
local savedEnabled   = nil     -- estado del usuario antes de entrar


local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cFF33FF99RXPPing|r: " .. msg)
end

local function CleanName(name)
    if not name then return nil end
    name = tostring(name):gsub("::%d+$", "")
    return name
end

local function Now() return GetTime() end

local function InInstance()
    local ok, inInstance = pcall(IsInInstance)
    return ok and inInstance and true or false
end

local function IsOff()
    if runtimeOff then return true end
    return not (ADDON.DB and ADDON.DB.enabled)
end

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
    for k, v in pairs(DEFAULTS.types) do
        if RXPPingDB.types[k] == nil then RXPPingDB.types[k] = v end
    end
    ADDON.DB = RXPPingDB
end

-- ── Acceso a RXPGuides ──────────────────────────────────────────────
local function GetRXP()
    if type(_G.RXP) == "table" and _G.RXP.targeting then return _G.RXP end
    if type(_G.RXPGuides) == "table" then
        local t = _G.RXPGuides
        if t.targeting then return t end
    end
    return nil
end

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
                if not map[k] then map[k] = kind end
            end
        end
    end
    add(targetList,   "friendly")
    add(mobList,      "mob")
    add(unitscanList, "unitscan")
    add(rareTargets,  "rare")
    return map
end

-- ── Línea de ping (al estilo Polestar) ──────────────────────────────
-- Polestar (QoL/Buttons.lua):  return SLASH_PING1 .. " [@target]"
-- El [@target] es lo que hace que el ping caiga sobre el objetivo y no
-- sobre el suelo del cursor. Sin objetivo, el cliente no envía nada.
local function PingCmd()
    local cmd = _G.SLASH_PING1
    if type(cmd) == "string" and cmd:find("^/[^%s%c]+$") then
        return cmd
    end
    return "/ping"
end

-- cond: "harm" | "help" | nil  →  [@target,harm] etc.
local function PingLine(kind, cond)
    local tipo = ADDON.DB.types[kind] or "Atacar"
    if tipo == "" or tipo == "off" or tipo == "none" then return nil end
    -- condiciones del selector de unidad: se acumulan (harm, nodead, ...)
    local conds = {}
    if cond and cond ~= "" then conds[#conds + 1] = cond end
    -- solo para mobs (no amistosos): no pingear cadáveres
    if kind ~= "friendly" and ADDON.DB.skipDead ~= false then
        conds[#conds + 1] = "nodead"
    end
    local unit = "[@target"
    if #conds > 0 then unit = unit .. "," .. table.concat(conds, ",") end
    unit = unit .. "]"
    local fmt = ADDON.DB.format or "{cmd} {tipo} {unit}"
    local line = fmt
    line = line:gsub("{cmd}", PingCmd())
    if ADDON.DB.useType == false then
        line = line:gsub("%s*{tipo}%s*", " ")
        line = line:gsub("%s+", " ")
    else
        line = line:gsub("{tipo}", tipo)
    end
    line = line:gsub("{unit}", unit)
    return (line:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Dos líneas condicionales para macros con mezcla de objetivos.
-- OJO: la condición de amistosos es "noharm" (la que usa Polestar en
-- [@target,noharm,nodead]), NO "help": en este cliente [@target,help] no
-- se cumple para los NPC de misión y la línea se descarta siempre.
-- Un mob muerto sigue siendo "harm", así que no pilla la línea de amistosos.
local function PingMacroLines()
    local harm = PingLine("mob", "harm")
    local fcond = (ADDON.DB and ADDON.DB.friendlyCond) or "noharm"
    if fcond == "" then fcond = nil end
    local help = PingLine("friendly", fcond)
    if harm and help then return harm .. "\n" .. help end
    return harm or help
end

-- ── Botón seguro (macro) ────────────────────────────────────────────
-- Un slash del cliente no se puede llamar desde el código de un addon
-- (ADDON_ACTION_BLOCKED). En macro segura sí, igual que hace Polestar.
local pingButton = CreateFrame("Button", "RXPPingSecureButton", UIParent, "SecureActionButtonTemplate")
pingButton:Hide()
pingButton:SetAttribute("type", "macro")

local pendingPing = nil

local function ExecuteMacro(command)
    if IsOff() or runtimeOff then return false end
    if InCombatLockdown() then
        pendingPing = command
        return false
    end
    pendingPing = nil
    -- en una estancia el cliente puede bloquear /ping: no insistimos
    if InInstance() and ADDON.DB and ADDON.DB.disableInInstance ~= false then
        return false
    end
    pingButton:SetAttribute("macrotext", command)
    pcall(function() pingButton:Click() end)
    return true
end

local function SendPing(kind, unitName)
    if IsOff() or runtimeOff then return false end
    local line = PingLine(kind)
    if not line then return false end
    local ok = ExecuteMacro(line)
    if ok or pendingPing == line then
        lastPingAt = Now()
        if unitName then lastPingByUnit[unitName:lower()] = lastPingAt end
        if ok and ADDON.DB.sound then
            PlaySound("RaidWarning")
        end
    end
    return ok
end

local function FlushPendingPing()
    if pendingPing and not InCombatLockdown() then
        local cmd = pendingPing
        pendingPing = nil
        pingButton:SetAttribute("macrotext", cmd)
        pingButton:Click()
    end
end

-- ── Núcleo ──────────────────────────────────────────────────────────
local function EvaluateUnit(unit)
    if IsOff() then return end
    if runtimeOff then return end
    if not unit or not UnitExists(unit) then return end
    if UnitIsPlayer(unit) then return end
    if UnitIsUnit(unit, "pet") then return end

    local name = CleanName(UnitName(unit))
    if not name or name == "" then return end

    local map = BuildTargetMap()
    local kind = map[name:lower()]
    if not kind then return end

    -- Solo mobs vivos. Un cadáver no se pingea (los NPCs sí, por si toca
    -- entregar algo sobre un NPC muerto: "solo para los mobs").
    if kind ~= "friendly" and ADDON.DB.skipDead ~= false then
        if UnitIsDead(unit) then return end
    end

    local now = Now()
    if now - lastPingAt < (ADDON.DB.globalCooldown or 0.8) then return end
    local last = lastPingByUnit[name:lower()]
    if last and (now - last) < (ADDON.DB.unitCooldown or 3) then return end

    SendPing(kind, name)
end

-- ── Enganches sobre RXP ─────────────────────────────────────────────
-- 1) Botones de objetivo de RXP: su macro también hará /ping.
-- 2) El MACRO PERSONAL de RXP (RXPTargeting), que es el que se asigna a
--    una tecla: le añadimos las líneas de ping para que la tecla funcione.
local function HookRXPButtons()
    local RXP = GetRXP()
    if not RXP or not RXP.targeting then return end
    local targeting = RXP.targeting

    -- 1) botones en pantalla
    if not targeting.__rxpping_btn then
        local orig = targeting.ConfigureTargetButton
        if type(orig) == "function" then
            targeting.ConfigureTargetButton = function(self, button, targetName, kind, index, marking, targetMacro)
                orig(self, button, targetName, kind, index, marking, targetMacro)
                -- los atributos seguros no se pueden tocar en combate ni en
                -- una estancia con el bloqueo activo: fuera, y listo
                if InCombatLockdown() or IsOff() or runtimeOff then return end
                if InInstance() and ADDON.DB and ADDON.DB.disableInInstance ~= false then return end
                local line = PingLine(kind)
                if not line then return end
                local macrotext = button:GetAttribute("macrotext")
                if type(macrotext) == "string" and not macrotext:find("/ping", 1, true) then
                    button:SetAttribute("macrotext", macrotext .. "\n" .. line)
                end
                -- clic derecho: siempre target + ping (como Polestar)
                if not button:GetAttribute("type2") then
                    local right = button:GetAttribute("macrotext") or ""
                    if right ~= "" and not right:find("/ping", 1, true) then
                        right = right .. "\n" .. line
                    end
                    button:SetAttribute("type2", "macro")
                    button:SetAttribute("macrotext2", right)
                end
            end
            targeting.__rxpping_btn = true
        end
    end

    -- 2) macro personal (el de la tecla)
    if not targeting.__rxpping_macro then
        local origM = targeting.UpdateMacro
        if type(origM) == "function" then
            targeting.UpdateMacro = function(self, queuedTargets)
                origM(self, queuedTargets)
                if InCombatLockdown() then return end
                if not (ADDON.DB and ADDON.DB.enabled and ADDON.DB.macroPing) then return end
                if not self.macroName then return end
                local mname, micon, body = GetMacroInfo(self.macroName)
                if not body or body == "" then return end
                if body:find("/ping", 1, true) then return end
                local ping = PingMacroLines()
                if not ping then return end
                if not ping:find("/ping", 1, true) then
                    -- el cliente no expuso SLASH_PING1: usa /ping a secas
                    ping = ping:gsub("^/[^%s%c]+", "/ping")
                end

                -- Si el macro se quedó sobre un mob muerto, soltarlo ANTES de
                -- hacer ping (solo hostiles: los NPCs muertos se dejan).
                local clearDead = ""
                if ADDON.DB.skipDead ~= false then
                    clearDead = "/cleartarget [dead,harm]\n"
                end

                local newBody
                if body:find("\n/tm ", 1, true) then
                    -- como Polestar: las líneas de nombres, luego el ping, luego /tm
                    newBody = body:gsub("(\n/tm )", "\n" .. clearDead .. ping .. "%1", 1)
                elseif body:find("\n/targetlasttarget", 1, true) then
                    newBody = body:gsub("(\n/targetlasttarget)", "\n" .. clearDead .. ping .. "%1", 1)
                else
                    newBody = body .. "\n" .. clearDead .. ping
                end

                -- límite de 255 del macro.
                -- IMPORTANTE: recortar por la cabeza se comía los nombres de
                -- los NPCs amistosos (están al principio de la lista), por eso
                -- la tecla no los marcaba. Ahora se preservan esos nombres.
                local keepNames = {}
                do
                    local rxp = GetRXP()
                    if rxp and rxp.targeting and rxp.targeting.GetCurrentTargets then
                        local ok2, tl = pcall(rxp.targeting.GetCurrentTargets)
                        if ok2 and type(tl) == "table" then
                            for _, n in pairs(tl) do
                                local cn = CleanName(n)
                                if cn then keepNames[cn:lower()] = true end
                            end
                        end
                    end
                end

                local function splitLines(s)
                    local out = {}
                    for line in string.gmatch(s, "([^\n]+)") do
                        out[#out + 1] = line
                    end
                    return out
                end

                local lines = splitLines(newBody)
                while #table.concat(lines, "\n") > 255 do
                    local idx
                    -- primero: la primera /targetexact que NO sea de un amistoso
                    for i, line in ipairs(lines) do
                        if line:find("^/targetexact") then
                            local nm = line:match("^/targetexact%s+(.+)$")
                            local plain = nm and (nm:gsub("^%b[]%s*", "")):lower() or ""
                            if plain ~= "" and not keepNames[plain] then
                                idx = i
                                break
                            end
                        end
                    end
                    -- si todo lo que queda es amistoso u otras líneas: la primera
                    if not idx then
                        for i, line in ipairs(lines) do
                            if line:find("^/targetexact") then
                                idx = i
                                break
                            end
                        end
                    end
                    if not idx then break end
                    table.remove(lines, idx)
                end
                newBody = table.concat(lines, "\n")

                if #newBody <= 255 then
                    EditMacro(self.macroName, self.macroName, micon, newBody)
                end
            end
            targeting.__rxpping_macro = true
        end
    end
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
        -- Auto-off dentro de estancias (mazmorras/raids): ahí el cliente
        -- bloquea /ping y el juego pide desactivar el addon.
        if ADDON.DB and ADDON.DB.disableInInstance ~= false then
            local inInstance, itype = pcall(IsInInstance)
            inInstance = inInstance and itype and true or false
            if InInstance() then
                if not runtimeOff then
                    runtimeOff = true
                    savedEnabled = ADDON.DB.enabled
                end
            elseif runtimeOff then
                runtimeOff = false
                if savedEnabled ~= nil then
                    ADDON.DB.enabled = savedEnabled
                    savedEnabled = nil
                end
            end
        elseif runtimeOff then
            runtimeOff = false
            if savedEnabled ~= nil then
                ADDON.DB.enabled = savedEnabled
                savedEnabled = nil
            end
        end
        HookRXPButtons()
        if GetRXP() then
            if not rxpReady then
                rxpReady = true
                Print(L["Guide targets loaded"])
            end
        else
            C_Timer.After(3, function()
                HookRXPButtons()
                if ADDON.DB and ADDON.DB.disableInInstance ~= false and InInstance() then
                    if not runtimeOff then
                        runtimeOff = true
                        savedEnabled = ADDON.DB.enabled
                    end
                end
                if GetRXP() and not rxpReady then
                    rxpReady = true
                    Print(L["Guide targets loaded"])
                end
            end)
        end

    elseif event == "PLAYER_REGEN_ENABLED" then
        FlushPendingPing()
        HookRXPButtons()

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

-- Sondeo ligero: cubre "ya lo tenía targeteado" y cambios de paso
local ticker = CreateFrame("Frame")
local elapsedAcc = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
    elapsedAcc = elapsedAcc + elapsed
    if elapsedAcc < 0.5 then return end
    elapsedAcc = 0
    if not (ADDON.DB and ADDON.DB.enabled and ADDON.DB.pingOnTarget) then return end
    local name = CleanName(UnitName("target"))
    if not name or name == "" then return end
    if name ~= lastTargetName then return end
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
        if ADDON.DB.enabled then HookRXPButtons() end
        Print(ADDON.DB.enabled and L["RXPPing ON"] or L["RXPPing OFF"])
        return
    end

    if msg == "on" or msg == "activar" then
        ADDON.DB.enabled = true
        HookRXPButtons()
        Print(L["RXPPing ON"])
        return
    end

    if msg == "off" or msg == "desactivar" then
        ADDON.DB.enabled = false
        Print(L["RXPPing OFF"])
        return
    end

    if msg == "estado" or msg == "status" then
        Print(string.format("enabled=%s | macro=%s | tipo=%s | sonido=%s | muertos=%s | estancia=%s",
            tostring(ADDON.DB.enabled and not runtimeOff), tostring(ADDON.DB.macroPing),
            tostring(ADDON.DB.useType), tostring(ADDON.DB.sound),
            ADDON.DB.skipDead ~= false and "ignorar" or "pingear",
            ADDON.DB.disableInInstance ~= false and "auto-off" or "activo"))
        if runtimeOff then
            Print("(apagado ahora por estar en una estancia)")
        end
        Print(string.format("%s: mob=%s friendly=%s unitscan=%s rare=%s",
            L["Kinds"], ADDON.DB.types.mob, ADDON.DB.types.friendly,
            ADDON.DB.types.unitscan, ADDON.DB.types.rare))
        Print(L["Ping line"] .. " mob: " .. (PingLine("mob", "harm") or "-"))
        do
            local fc = (ADDON.DB.friendlyCond ~= nil) and ADDON.DB.friendlyCond or "noharm"
            Print(L["Ping line"] .. " NPC: " .. (PingLine("friendly", fc ~= "" and fc or nil) or "-"))
        end
        local ml = PingMacroLines()
        if ml then
            for ln in string.gmatch(ml, "([^\n]+)") do
                Print("  macro: " .. ln)
            end
        end
        if UnitExists("target") then
            local t = "target"
            Print(string.format("objetivo actual: %s | help=%s harm=%s dead=%s",
                tostring(CleanName(UnitName(t))),
                tostring(not not UnitCanAssist("player", t)),
                tostring(not not UnitCanAttack("player", t)),
                tostring(not not UnitIsDead(t))))
        end
        return
    end

    if msg == "test" then
        local line = PingLine("mob")
        if line and ExecuteMacro(line) then
            Print(L["Ping sent"] .. " (" .. line .. ")")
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
        SendPing(kind, name)
        Print(L["Ping sent"] .. " [" .. kind .. "] " .. (name or ""))
        return
    end

    if msg == "macro on" then
        ADDON.DB.macroPing = true
        HookRXPButtons()
        Print(L["Macro ping"] .. ": ON")
        return
    end
    if msg == "macro off" then
        ADDON.DB.macroPing = false
        Print(L["Macro ping"] .. ": OFF")
        return
    end

    if msg == "tipo on" then ADDON.DB.useType = true  Print("tipo: ON")  return end
    if msg == "tipo off" then ADDON.DB.useType = false Print("tipo: OFF") return end

    if msg == "muertos on" or msg == "dead on" then
        ADDON.DB.skipDead = true
        Print("mobs muertos: IGNORAR")
        return
    end
    if msg == "muertos off" or msg == "dead off" then
        ADDON.DB.skipDead = false
        Print("mobs muertos: pingear también")
        return
    end

    -- /rxpping condicion <texto>  -> condición del selector para amistosos
    --   /rxpping condicion noharm   (por defecto, como Polestar)
    --   /rxpping condicion help
    --   /rxpping condicion          (sin condición: [@target])
    local cond = raw:match("^[Cc]ondicion%s*(.*)$") or raw:match("^[Cc]ondition%s*(.*)$")
    if cond ~= nil then
        cond = cond:gsub("^%s+", ""):gsub("%s+$", "")
        ADDON.DB.friendlyCond = cond
        Print("condición amistosos: [" .. (cond ~= "" and cond or "sin condición") .. "]")
        Print("  " .. (PingLine("friendly", cond ~= "" and cond or nil) or "-"))
        return
    end

    if msg == "estancia on" or msg == "instance on" then
        ADDON.DB.disableInInstance = true
        Print("estancias: AUTO-OFF")
        return
    end
    if msg == "estancia off" or msg == "instance off" then
        ADDON.DB.disableInInstance = false
        Print("estancias: seguir activo")
        return
    end

    if msg == "sonido on" then ADDON.DB.sound = true  Print(L["Sound"] .. ": ON")  return end
    if msg == "sonido off" then ADDON.DB.sound = false Print(L["Sound"] .. ": OFF") return end

    -- /rxpping formato <patrón>   (con {cmd} {tipo} {unit})
    local fmtPat = raw:match("^[Ff]ormato%s+(.+)$") or raw:match("^[Ff]ormat%s+(.+)$")
    if fmtPat then
        ADDON.DB.format = fmtPat
        Print(string.format(L["Format set to %s"], fmtPat))
        Print(L["Ping line"] .. ": " .. (PingLine("mob") or "-"))
        return
    end

    -- /rxpping tipo <kind> <ping>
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
        local ping = pingRest:gsub("^%s+", ""):gsub("%s+$", "")
        ping = ping:gsub("^%l", string.upper)
        ADDON.DB.types[kind] = ping
        Print(string.format(L["Ping type for %s set to %s"], kind, ping))
        return
    end

    if msg == "ayuda" or msg == "help" then
        Print(L["auto-ping on targeting the current RestedXP guide step target"])
        Print("/rxpping — " .. L["RXPPing ON"] .. " / " .. L["RXPPing OFF"])
        Print("/rxpping ahora | test | estado")
        Print("/rxpping macro on|off  (" .. L["Macro ping"] .. ")")
        Print("/rxpping muertos on|off")
        Print("/rxpping tipo <mob|friendly|unitscan|rare> <ping>")
        Print("/rxpping formato {cmd} {tipo} {unit}")
        Print(L["Ping line"] .. ": " .. (PingLine("mob") or "-"))
        return
    end

    Print(L["Usage: /rxpping tipo <mob|friendly|unitscan|rare> <tipo de ping>"])
end

-- ── Público ─────────────────────────────────────────────────────────
_G.RXPPing = ADDON
ADDON.RunSlashCommand = ExecuteMacro
ADDON.SendPing = SendPing
ADDON.PingLine = PingLine
ADDON.PingMacroLines = PingMacroLines
ADDON.GetTargetMap = BuildTargetMap
ADDON.HookRXPButtons = HookRXPButtons
ADDON.FlushPendingPing = FlushPendingPing
