-- FS25 Smart AutoFill 1.0.0.0 - laboratorio single-player.
-- Derivato dal prototipo 0.1 recuperato; il pacchetto 0.2 non era disponibile.
-- La motrice NON serve: osserviamo le fill unit gia' rilevate da LoadTrigger.
-- FS25 trasferisce i litri. Qui decidiamo soltanto quando avviare/arrestare.

SmartAutoFill = {
    VERSION = "1.0.0.0",
    enabled = false,
    preferredFillType = nil,
    preferredName = nil,
    selectionRevision = 0,
    runtimeError = false,
    hooksInstalled = false,
    assignments = setmetatable({}, {__mode = "k"}),
    triggers = setmetatable({}, {__mode = "k"})
}

local PREFIX = "[SmartAutoFill] "
local POLL_MS = 500

local function isMultiplayer()
    local mission = g_currentMission
    return mission ~= nil and (
        (mission.missionDynamicInfo ~= nil and mission.missionDynamicInfo.isMultiplayer == true)
        or (mission.missionInfo ~= nil and mission.missionInfo.isMultiplayer == true))
end

-- Una chiave debole non tiene artificialmente in vita un oggetto eliminato.
local function stateFor(trigger)
    if trigger.safState == nil then
        trigger.safState = {
            attempts = setmetatable({}, {__mode = "k"}),
            stockBlocked = setmetatable({}, {__mode = "k"}),
            managed = nil,
            pollMs = 0
        }
    end
    SmartAutoFill.triggers[trigger] = true
    return trigger.safState
end

-- La tabella nativa e' indicizzata per NODO, non per rimorchio. Due nodi
-- possono appartenere alla stessa coppia oggetto/unita': non contiamoli due volte.
function SmartAutoFill.isInTrigger(trigger, object, unitIndex)
    for _, entry in pairs(trigger.fillableObjects or {}) do
        if type(entry) == "table" and entry.object == object
            and entry.fillUnitIndex == unitIndex then
            return true
        end
    end
    return false
end

-- Restituiamo anche una motivazione leggibile da safScan.
function SmartAutoFill.canFill(trigger, object, unitIndex, fillType)
    if object == nil or unitIndex == nil or fillType == nil then
        return false, "oggetto_unita_o_prodotto_assente"
    end
    if not SmartAutoFill.isInTrigger(trigger, object, unitIndex) then
        return false, "fuori_trigger"
    end
    if SmartAutoFillUnloadGuard ~= nil then
        local blocked, reason = SmartAutoFillUnloadGuard:getBlock(object, unitIndex)
        if blocked then return false, reason end
    end
    if trigger.hasInfiniteCapacity then
        return false, "sorgente_infinita_esclusa"
    end
    local source = trigger.source
    if source == nil or type(source.isa) ~= "function" then
        return false, "sorgente_non_standard"
    end
    -- Non basta una quantita' positiva: anche un negozio puo' dichiararla.
    -- Limitiamo questo prototipo alle LoadingStation native o derivate.
    if BuyingStation ~= nil and source:isa(BuyingStation) then
        return false, "stazione_acquisto_esclusa"
    end
    if LoadingStation == nil or not source:isa(LoadingStation) then
        return false, "sorgente_non_LoadingStation"
    end
    if type(source.getSupportedFillTypes) ~= "function"
        or type(source.getAllFillLevels) ~= "function"
        or type(source.getIsFillAllowedToFarm) ~= "function"
        or type(source.addFillLevelToFillableObject) ~= "function"
        or type(trigger.farmIdForFillableObject) ~= "function" then
        return false, "API_sorgente_incompleta"
    end
    if trigger.fillTypes ~= nil and not trigger.fillTypes[fillType] then
        return false, "prodotto_non_ammesso_dal_trigger"
    end
    local supported = source:getSupportedFillTypes()
    if supported == nil or not supported[fillType] then
        return false, "prodotto_non_supportato_dalla_sorgente"
    end
    if type(object.getFillUnitAllowsFillType) ~= "function"
        or type(object.getFillUnitSupportsToolType) ~= "function"
        or type(object.getFillUnitFreeCapacity) ~= "function" then
        return false, "API_fillUnit_incompleta"
    end
    if not object:getFillUnitAllowsFillType(unitIndex, fillType) then
        return false, "prodotto_non_ammesso_dalla_fillUnit"
    end
    -- FS25 puo' ammettere piccoli residui di un altro materiale. In questo
    -- automatismo scegliamo la regola piu' semplice: non mescolare residui.
    if type(object.getFillUnitFillLevel) == "function"
        and type(object.getFillUnitFillType) == "function" then
        local level = object:getFillUnitFillLevel(unitIndex)
        local currentType = object:getFillUnitFillType(unitIndex)
        if level ~= nil and level > 0 and currentType ~= nil
            and currentType ~= FillType.UNKNOWN and currentType ~= fillType then
            return false, "residuo_di_altro_prodotto"
        end
    end
    -- Questo controllo comprende anche le restrizioni del telone standard.
    if not object:getFillUnitSupportsToolType(unitIndex, ToolType.TRIGGER) then
        return false, "carico_trigger_non_ammesso_controllare_telone"
    end
    local farmId = trigger:farmIdForFillableObject(object)
    if not source:getIsFillAllowedToFarm(farmId) then
        return false, "fattoria_senza_accesso"
    end
    local free = object:getFillUnitFreeCapacity(unitIndex, fillType, farmId)
    if type(free) ~= "number" or free ~= free or free == math.huge or free <= 0 then
        return false, "capacita_esaurita"
    end
    local levels = source:getAllFillLevels(farmId)
    if type(levels) ~= "table" then return false, "scorte_non_valide" end
    local stock = levels[fillType]
    -- Un prodotto supportato puo' essere assente dalla tabella quando e' finito.
    -- Solo un vero esaurimento puo' riarmare il tentativo dopo il rifornimento.
    if stock == nil or stock == 0 then return false, "scorte_esaurite" end
    if type(stock) ~= "number" or stock ~= stock or stock == math.huge or stock < 0 then
        return false, "scorte_non_valide"
    end
    -- DIFFERENZA CHIAVE DALLA V0.1: qui NON chiamiamo getAllowsActivation.
    -- Quel metodo richiede il veicolo controllato e blocca i mezzi sganciati.
    -- Non lo modifichiamo globalmente: il caricamento manuale resta a FS25.
    return true, "pronto"
end

local function rememberEmptyStock(state, object, index, revision, reason)
    if reason == "scorte_esaurite" then
        local units = state.stockBlocked[object] or {}
        state.stockBlocked[object] = units
        units[index] = revision
    elseif reason == "scorte_non_valide" and state.stockBlocked[object] ~= nil then
        state.stockBlocked[object][index] = nil
    end
end

local function displayName(object)
    if object ~= nil and type(object.getName) == "function" then
        local ok, name = pcall(object.getName, object)
        if ok and name ~= nil then return tostring(name) end
    end
    return object and tostring(object.configFileName or object) or "?"
end

-- Nome e coordinate permettono di distinguere i container vicini.
local function describeObject(object, index)
    local text = displayName(object) .. "; ref=" .. tostring(object)
    if type(object.getFillUnitExactFillRootNode) == "function"
        and type(getWorldTranslation) == "function" then
        local okNode, node = pcall(object.getFillUnitExactFillRootNode, object, index)
        if okNode and node ~= nil and node ~= 0
            and (type(entityExists) ~= "function" or entityExists(node)) then
            local okPos, x, y, z = pcall(getWorldTranslation, node)
            if okPos and type(x) == "number" and type(y) == "number" and type(z) == "number" then
                text = text .. string.format("; nodo=(%.2f, %.2f, %.2f)", x, y, z)
            end
        end
    end
    return text
end

local function stillOurSession(trigger, managed)
    return managed ~= nil and trigger.isLoading
        and trigger.currentFillableObject == managed.object
        and trigger.fillUnitIndex == managed.unitIndex
        and trigger.selectedFillType == managed.fillType
end

local function stopManaged(trigger)
    local state = trigger.safState
    if state ~= nil then
        local managed = state.managed
        state.managed = nil
        if stillOurSession(trigger, managed) then
            trigger:setIsLoading(false)
        end
    end
end

-- Un errore nei nostri hook disattiva l'automazione una sola volta.
-- Gli errori dell'update originale NON vengono intercettati/nascosti.
local function fail(reason)
    SmartAutoFill.runtimeError = true
    SmartAutoFill.enabled = false
    print(PREFIX .. "ERRORE: automazione disabilitata; ricaricare la partita. " .. tostring(reason))
    for trigger in pairs(SmartAutoFill.triggers) do
        local ok, stopReason = pcall(stopManaged, trigger)
        if not ok then
            print(PREFIX .. "Arresto non riuscito: " .. tostring(stopReason))
        end
    end
end

local function safely(fn, ...)
    local ok, reason = pcall(fn, ...)
    if not ok then
        fail(reason)
    end
end

local function wakeKnownTriggers()
    for trigger in pairs(SmartAutoFill.triggers) do
        local state = stateFor(trigger)
        state.pollMs = 0
        if next(trigger.fillableObjects or {}) ~= nil then
            trigger:raiseActive()
        end
    end
end

-- La scelta specifica appartiene all'OGGETTO e alla sua FILL UNIT, non
-- al camion. Ciascuna assegnazione e' anche un token di revisione distinto:
-- cambiarne una non invalida i tentativi degli altri mezzi.
function SmartAutoFill:getAssignment(object, index)
    if object == nil or object.isDeleted or object.isDeleting then return nil end
    local units = self.assignments[object]
    return units and units[index] or nil
end

function SmartAutoFill:getSelection(object, index)
    if object ~= nil and (object.isDeleted or object.isDeleting) then return nil end
    local setting = self:getAssignment(object, index)
    if setting ~= nil then return setting.fillType, setting.name, setting end
    return self.preferredFillType, self.preferredName, self.selectionRevision
end

function SmartAutoFill:countAssignments()
    local count = 0
    for object, units in pairs(self.assignments) do
        if not object.isDeleted and not object.isDeleting then
            for index in pairs(units) do
                if type(object.getFillUnitExists) ~= "function" or object:getFillUnitExists(index) then
                    count = count + 1
                end
            end
        end
    end
    return count
end

function SmartAutoFill:hasSelection()
    return self.preferredFillType ~= nil or self:countAssignments() > 0
end

function SmartAutoFill:canConfigureUnit(object, index)
    if object == nil or object.isDeleted or object.isDeleting or type(index) ~= "number"
        or index < 1 or index % 1 ~= 0 then return false end
    if type(object.getOwnerFarmId) ~= "function" then return false end
    local mission = g_currentMission
    if mission ~= nil and type(mission.getFarmId) == "function"
        and object:getOwnerFarmId() ~= mission:getFarmId() then return false end
    if type(object.getFillUnitExists) == "function" and not object:getFillUnitExists(index) then return false end
    return true
end

function SmartAutoFill:unitSupportsProduct(object, index, fillType)
    if type(object.getFillUnitSupportsFillType) == "function" then
        return object:getFillUnitSupportsFillType(index, fillType) == true
    end
    if type(object.getFillUnitSupportedFillTypes) == "function" then
        local supported = object:getFillUnitSupportedFillTypes(index)
        return supported ~= nil and supported[fillType] == true
    end
    return false
end

local function rearmAllAttempts(mod)
    for trigger in pairs(mod.triggers) do
        local state = trigger.safState
        if state ~= nil then
            state.attempts = setmetatable({}, {__mode = "k"})
            state.stockBlocked = setmetatable({}, {__mode = "k"})
            state.pollMs = 0
        end
    end
end

local function resetTarget(mod, object, index)
    for trigger in pairs(mod.triggers) do
        local state = trigger.safState
        if state ~= nil then
            local managed = state.managed
            if managed ~= nil and managed.object == object and managed.unitIndex == index then stopManaged(trigger) end
            if state.attempts[object] ~= nil then state.attempts[object][index] = nil end
            if state.stockBlocked[object] ~= nil then state.stockBlocked[object][index] = nil end
            state.pollMs = 0
            if mod.enabled and SmartAutoFill.isInTrigger(trigger, object, index) then trigger:raiseActive() end
        end
    end
end

function SmartAutoFill:setAssignment(object, index, fillTypeName)
    if self.runtimeError or isMultiplayer() or not self:canConfigureUnit(object, index)
        or type(fillTypeName) ~= "string" or g_fillTypeManager == nil then return false end
    local name = string.upper(fillTypeName)
    local fillType = g_fillTypeManager:getFillTypeIndexByName(name)
    if fillType == nil or fillType == FillType.UNKNOWN or not self:unitSupportsProduct(object, index, fillType) then
        return false
    end
    local wasEnabled = self.enabled
    local units = self.assignments[object] or {}
    self.assignments[object] = units
    units[index] = {fillType = fillType, name = name}
    self.enabled = true
    if not wasEnabled then rearmAllAttempts(self) end
    if SmartAutoFillUnloadGuard ~= nil then
        SmartAutoFillUnloadGuard:clearIdlePauses(function(candidate, unit)
            return candidate == object and unit == index
        end)
    end
    resetTarget(self, object, index)
    if not wasEnabled then safely(wakeKnownTriggers) end
    print(PREFIX .. "Assegnato " .. name .. " a " .. displayName(object) .. ", unita " .. tostring(index) .. ".")
    return true
end

function SmartAutoFill:clearAssignment(object, index)
    if self.runtimeError or isMultiplayer() or not self:canConfigureUnit(object, index) then return false end
    local units = self.assignments[object]
    if units ~= nil then units[index] = nil; if next(units) == nil then self.assignments[object] = nil end end
    if SmartAutoFillUnloadGuard ~= nil then
        SmartAutoFillUnloadGuard:clearIdlePauses(function(candidate, unit)
            return candidate == object and unit == index
        end)
    end
    resetTarget(self, object, index)
    return true
end

-- Prima del trasferimento nativo: se cambia una condizione, non aspettiamo
-- il frame successivo per fermare una sessione avviata da Smart AutoFill.
function SmartAutoFill.beforeTriggerUpdate(trigger, dt)
    if not trigger.isServer then return end
    local state = stateFor(trigger)
    -- Registriamo anche mezzi pieni/non ancora caricati: se li svuoti
    -- prima del primo avvio dobbiamo comunque riconoscere lo scarico.
    if SmartAutoFillUnloadGuard ~= nil then
        for _, entry in pairs(trigger.fillableObjects or {}) do
            if type(entry) == "table" and entry.object ~= nil and entry.fillUnitIndex ~= nil then
                SmartAutoFillUnloadGuard:observe(entry.object, entry.fillUnitIndex)
            end
        end
    end
    for object, units in pairs(state.attempts) do
        for index in pairs(units) do
            if not SmartAutoFill.isInTrigger(trigger, object, index) then
                units[index] = nil
                if state.stockBlocked[object] ~= nil then state.stockBlocked[object][index] = nil end
            end
        end
        if next(units) == nil then state.attempts[object] = nil end
    end
    local managed = state.managed
    if managed ~= nil then
        local _, _, currentRevision = SmartAutoFill:getSelection(managed.object, managed.unitIndex)
        if not stillOurSession(trigger, managed) then
            -- Il motore ha finito oppure un altro sistema ha preso il trigger.
            state.managed = nil
        elseif not SmartAutoFill.enabled or SmartAutoFill.runtimeError
            or isMultiplayer() or managed.revision ~= currentRevision then
            stopManaged(trigger)
        else
            local allowed, reason = SmartAutoFill.canFill(trigger, managed.object,
                managed.unitIndex, managed.fillType)
            if not allowed then
                rememberEmptyStock(state, managed.object, managed.unitIndex, managed.revision, reason)
                stopManaged(trigger)
            end
        end
    end
    state.pollMs = math.max(0, state.pollMs - math.max(0, dt or 0))
    -- Manteniamo svegli SOLO i trigger occupati mentre l'automatismo e' attivo.
    -- Non scandiamo tutti i veicoli o tutte le coordinate della mappa.
    if SmartAutoFill.enabled and not SmartAutoFill.runtimeError and not isMultiplayer()
        and next(trigger.fillableObjects or {}) ~= nil then
        trigger:raiseActive()
    end
end

-- Dopo il trasferimento originale possiamo scegliere la prossima destinazione.
function SmartAutoFill.onTriggerUpdate(trigger, dt)
    -- Memorizziamo anche il livello DOPO il trasferimento nativo. Altrimenti
    -- un successivo scarico parziale potrebbe sembrare ancora un aumento
    -- rispetto al livello vuoto osservato prima del caricamento.
    if trigger.isServer and SmartAutoFillUnloadGuard ~= nil then
        for _, entry in pairs(trigger.fillableObjects or {}) do
            if type(entry) == "table" and entry.object ~= nil and entry.fillUnitIndex ~= nil then
                SmartAutoFillUnloadGuard:observe(entry.object, entry.fillUnitIndex)
            end
        end
    end
    local mod = SmartAutoFill
    if not trigger.isServer or isMultiplayer() or not mod.enabled
        or mod.runtimeError then return end
    local state = stateFor(trigger)
    if trigger.isLoading then return end -- Non contendiamo un carico gia' attivo.
    state.managed = nil
    if state.pollMs > 0 then return end
    state.pollMs = POLL_MS
    for _, entry in pairs(trigger.fillableObjects or {}) do
        if type(entry) == "table" and entry.object ~= nil and entry.fillUnitIndex ~= nil then
            local object, index = entry.object, entry.fillUnitIndex
            local units = state.attempts[object]
            local fillType, name, revision = mod:getSelection(object, index)
            local allowed, reason = SmartAutoFill.canFill(trigger, object, index, fillType)
            if units ~= nil and units[index] == revision then
                -- V0.3.1: ricordiamo lo zero osservato, poi concediamo UN nuovo
                -- avvio quando torna scorta. Se e' sempre "pronto", un delta
                -- nullo o uno stop manuale NON provocano tentativi continui.
                rememberEmptyStock(state, object, index, revision, reason)
                local blocked = state.stockBlocked[object]
                if allowed and blocked ~= nil and blocked[index] == revision then
                    units[index], blocked[index] = nil, nil
                    print(PREFIX .. "Scorte ripristinate: riarmo " .. displayName(object)
                        .. ", unita " .. tostring(index) .. ".")
                end
            end
            if units == nil or units[index] ~= revision then
                if allowed then
                    units = units or {}
                    state.attempts[object] = units
                    units[index] = revision
                    if state.stockBlocked[object] ~= nil then state.stockBlocked[object][index] = nil end
                    -- Segniamo il tentativo PRIMA dell'avvio. Se una mod rifiuta
                    -- il trasferimento non riproviamo all'infinito ogni frame.
                    state.managed = {object = object, unitIndex = index,
                        fillType = fillType, revision = revision}
                    trigger.validFillableObject = object
                    trigger.validFillableFillUnitIndex = index
                    trigger:setIsLoading(true, object, index, fillType)
                    print(PREFIX .. "Avvio " .. name .. ": " .. displayName(object)
                        .. ", unita " .. tostring(index)
                        .. " (nessun vincolo di motrice).")
                    return
                end
            end
        end
    end
end

function SmartAutoFill.onTriggerCallback(trigger, triggerId, otherId, onEnter, onLeave)
    if not trigger.isServer then return end
    local state = stateFor(trigger)
    if onEnter and SmartAutoFillUnloadGuard ~= nil then
        local entry = trigger.fillableObjects and trigger.fillableObjects[otherId]
        if entry ~= nil and entry.object ~= nil and entry.fillUnitIndex ~= nil then
            SmartAutoFillUnloadGuard:observe(entry.object, entry.fillUnitIndex)
        end
    end
    -- Il callback originale ha gia' aggiornato la tabella. Un ingresso duplicato
    -- NON riarma i tentativi; l'uscita dell'ultimo nodo della coppia invece si'.
    if onLeave then
        for object, units in pairs(state.attempts) do
            for index in pairs(units) do
                if not SmartAutoFill.isInTrigger(trigger, object, index) then
                    units[index] = nil
                    if state.stockBlocked[object] ~= nil then state.stockBlocked[object][index] = nil end
                end
            end
            if next(units) == nil then state.attempts[object] = nil end
        end
    end
    if onEnter or onLeave then
        state.pollMs = 0
        if SmartAutoFill.enabled and not SmartAutoFill.runtimeError and not isMultiplayer() then
            trigger:raiseActive()
        end
    end
end

function SmartAutoFill:consoleType(fillTypeName)
    if self.runtimeError then return PREFIX .. "Errore precedente: ricarica la partita." end
    if isMultiplayer() then return PREFIX .. "Prototipo solo single-player." end
    if fillTypeName == nil or fillTypeName == "" then
        return "Uso: safType WHEAT (oppure BARLEY, CANOLA, MAIZE...)"
    end
    if g_fillTypeManager == nil then return PREFIX .. "FillTypeManager non pronto." end
    local name = string.upper(fillTypeName)
    if name == "OFF" then return PREFIX .. "Per disattivare usa safOff (senza safType)." end
    local index = g_fillTypeManager:getFillTypeIndexByName(name)
    if index == nil or index == FillType.UNKNOWN then return PREFIX .. "Materiale sconosciuto: " .. name end
    local wasEnabled = self.enabled
    if SmartAutoFillUnloadGuard ~= nil then
        SmartAutoFillUnloadGuard:clearIdlePauses(function(object, unit)
            return self:getAssignment(object, unit) == nil
        end)
    end
    self.preferredName, self.preferredFillType = name, index
    self.enabled = true
    self.selectionRevision = self.selectionRevision + 1
    if not wasEnabled then rearmAllAttempts(self) end
    for trigger in pairs(self.triggers) do
        local managed = trigger.safState and trigger.safState.managed
        if managed ~= nil and self:getAssignment(managed.object, managed.unitIndex) == nil then
            safely(stopManaged, trigger)
        end
    end
    if not self.runtimeError then safely(wakeKnownTriggers) end
    return PREFIX .. "Materiale=" .. name .. "; autofill=" .. (self.enabled and "ON" or "OFF")
end

function SmartAutoFill:clearDefaultProduct()
    if self.runtimeError or isMultiplayer() then return false end
    self.preferredName, self.preferredFillType = nil, nil
    self.selectionRevision = self.selectionRevision + 1
    for trigger in pairs(self.triggers) do
        local managed = trigger.safState and trigger.safState.managed
        if managed ~= nil and self:getAssignment(managed.object, managed.unitIndex) == nil then stopManaged(trigger) end
    end
    return true
end

function SmartAutoFill:consoleOn()
    if self.runtimeError then return PREFIX .. "Errore precedente: ricarica la partita." end
    if isMultiplayer() then return PREFIX .. "Prototipo solo single-player." end
    if not self:hasSelection() then return PREFIX .. "Prima scegli un prodotto generale o per mezzo." end
    if SmartAutoFillUnloadGuard ~= nil then SmartAutoFillUnloadGuard:clearIdlePauses() end
    self.enabled = true
    self.selectionRevision = self.selectionRevision + 1
    for trigger in pairs(self.triggers) do safely(stopManaged, trigger) end
    rearmAllAttempts(self)
    if not self.runtimeError then safely(wakeKnownTriggers) end
    return PREFIX .. "Autofill=" .. (self.enabled and "ON" or "OFF") .. "; tentativi riarmati."
end

function SmartAutoFill:consoleOff()
    self.enabled = false
    self.selectionRevision = self.selectionRevision + 1
    for trigger in pairs(self.triggers) do safely(stopManaged, trigger) end
    return PREFIX .. "Autofill OFF; arrestati i caricamenti riconoscibili avviati dalla mod."
end

-- Alla scadenza della pausa rendiamo possibile UN nuovo tentativo per
-- questa unita', anche se entra in un altro trigger nel frattempo.
function SmartAutoFill:onUnloadPauseEnded(object, index)
    for trigger in pairs(self.triggers) do
        local state = trigger.safState
        if state ~= nil then
            if state.attempts[object] ~= nil then state.attempts[object][index] = nil end
            if state.stockBlocked[object] ~= nil then state.stockBlocked[object][index] = nil end
            state.pollMs = 0
            if self.enabled and SmartAutoFill.isInTrigger(trigger, object, index) then trigger:raiseActive() end
        end
    end
end

function SmartAutoFill:update(dt)
    if SmartAutoFillUnloadGuard ~= nil and not self.runtimeError then
        safely(SmartAutoFillUnloadGuard.update, SmartAutoFillUnloadGuard, dt)
    end
end

function SmartAutoFill:getPauseSummary()
    if SmartAutoFillUnloadGuard ~= nil then return SmartAutoFillUnloadGuard:summary() end
    return 0, 0
end

function SmartAutoFill:consoleStatus()
    return PREFIX .. "v" .. self.VERSION .. "; stato=" .. (self.enabled and "ON" or "OFF")
        .. "; predefinito=" .. (self.preferredName or "nessuno")
        .. "; assegnazioni_specifiche=" .. tostring(self:countAssignments())
        .. "; errore=" .. tostring(self.runtimeError) .. "; pausa_dopo_scarico=60s; single-player; LoadingStation finite."
end

function SmartAutoFill:scan()
    local count, entries = 0, 0
    for trigger in pairs(self.triggers) do
        if next(trigger.fillableObjects or {}) ~= nil then
            count = count + 1
            for _, entry in pairs(trigger.fillableObjects) do
                if type(entry) == "table" and entry.object ~= nil then
                    entries = entries + 1
                    local fillType, name, revision = self:getSelection(entry.object, entry.fillUnitIndex)
                    local _, reason = self.canFill(trigger, entry.object, entry.fillUnitIndex, fillType)
                    local units = trigger.safState and trigger.safState.attempts[entry.object]
                    local attempted = units ~= nil and units[entry.fillUnitIndex] == revision
                    local blocked = trigger.safState and trigger.safState.stockBlocked[entry.object]
                    local wasEmpty = blocked ~= nil and blocked[entry.fillUnitIndex] == revision
                    print(PREFIX .. "Trigger " .. tostring(count) .. ", unita "
                        .. tostring(entry.fillUnitIndex) .. ": " .. reason
                        .. "; prodotto=" .. (name or "nessuno")
                        .. "; scelta=" .. (self:getAssignment(entry.object, entry.fillUnitIndex) ~= nil and "specifica" or "predefinita")
                        .. "; destinatario=" .. describeObject(entry.object, entry.fillUnitIndex)
                        .. "; sorgente=" .. displayName(trigger.source)
                        .. "; tentativo_consumato=" .. tostring(attempted)
                        .. "; attesa_rifornimento=" .. tostring(wasEmpty)
                        .. "; pausa_scarico_secondi=" .. tostring(SmartAutoFillUnloadGuard ~= nil
                            and SmartAutoFillUnloadGuard:remainingSeconds(entry.object, entry.fillUnitIndex) or 0)
                        .. "; carico_attivo=" .. tostring(trigger.isLoading))
                end
            end
        end
    end
    local result = PREFIX .. tostring(count) .. " trigger occupati, " .. tostring(entries) .. " nodi rilevati."
    if entries == 0 then
        result = result .. " Verificare posizione/altezza del punto di riempimento."
    end
    return result
end

function SmartAutoFill:consoleScan()
    local ok, result = pcall(self.scan, self)
    if not ok then fail(result); return PREFIX .. "Diagnostica fallita; vedi log.txt." end
    return result
end

function SmartAutoFill:loadMap()
    self.enabled, self.runtimeError = false, not self.hooksInstalled
    self.preferredName, self.preferredFillType = nil, nil
    self.assignments = setmetatable({}, {__mode = "k"})
    self.selectionRevision = self.selectionRevision + 1
    if SmartAutoFillUnloadGuard ~= nil then
        SmartAutoFillUnloadGuard:reset(not isMultiplayer(), function(object, index)
            self:onUnloadPauseEnded(object, index)
        end, fail)
    end
    -- I callback possono essere arrivati durante il caricamento della mappa:
    -- conserviamo i trigger noti per poterli svegliare al comando safType.
    for trigger in pairs(self.triggers) do trigger.safState = nil end
    addConsoleCommand("safType", "Scegli prodotto: safType WHEAT", "consoleType", self)
    addConsoleCommand("safOn", "Attiva e riarma i tentativi", "consoleOn", self)
    addConsoleCommand("safOff", "Ferma l'autofill della mod", "consoleOff", self)
    addConsoleCommand("safStatus", "Stato Smart AutoFill", "consoleStatus", self)
    addConsoleCommand("safScan", "Diagnosi oggetti nei trigger conosciuti", "consoleScan", self)
    print(PREFIX .. "v" .. self.VERSION .. " caricata. Scegli dal menu Smart AutoFill; console: safType WHEAT, safScan.")
end

function SmartAutoFill:deleteMap()
    self:consoleOff()
    for _, name in ipairs({"safType", "safOn", "safOff", "safStatus", "safScan"}) do
        removeConsoleCommand(name)
    end
    self.triggers = setmetatable({}, {__mode = "k"})
    self.assignments = setmetatable({}, {__mode = "k"})
    if SmartAutoFillUnloadGuard ~= nil then SmartAutoFillUnloadGuard:reset(false) end
end

-- Wrapper a catena: chiamiamo sempre una sola volta l'implementazione presente
-- all'installazione. Un'altra mod che la sostituisce dopo puo' rimuovere l'hook:
-- la convivenza con Enhanced Filling/AutoDrive richiede test reali.
if SmartAutoFillUnloadGuard ~= nil and type(SmartAutoFillUnloadGuard.update) == "function"
    and LoadTrigger ~= nil and type(LoadTrigger.update) == "function"
    and type(LoadTrigger.loadTriggerCallback) == "function"
    and Utils ~= nil and type(Utils.appendedFunction) == "function" then
    local originalUpdate = LoadTrigger.update
    LoadTrigger.update = function(trigger, dt)
        if not SmartAutoFill.runtimeError then safely(SmartAutoFill.beforeTriggerUpdate, trigger, dt) end
        originalUpdate(trigger, dt)
        if not SmartAutoFill.runtimeError then safely(SmartAutoFill.onTriggerUpdate, trigger, dt) end
    end
    LoadTrigger.loadTriggerCallback = Utils.appendedFunction(LoadTrigger.loadTriggerCallback,
        function(...) safely(SmartAutoFill.onTriggerCallback, ...) end)
    if type(LoadTrigger.delete) == "function" then
        LoadTrigger.delete = Utils.appendedFunction(LoadTrigger.delete, function(trigger)
            SmartAutoFill.triggers[trigger] = nil
            trigger.safState = nil
        end)
    end
    SmartAutoFill.hooksInstalled = true
    print(PREFIX .. "Hook LoadTrigger v" .. SmartAutoFill.VERSION .. " installati.")
else
    SmartAutoFill.runtimeError = true
    print(PREFIX .. "ERRORE: API LoadTrigger/Utils o protezione scarico assenti; automazione non installata.")
end

addModEventListener(SmartAutoFill)
