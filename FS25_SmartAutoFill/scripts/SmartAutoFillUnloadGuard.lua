-- Protezione dopo lo scarico, condivisa da tutti i trigger.
-- Il tempo avanza UNA volta per update della mod, non una volta per silo:
-- lo stesso container in due trigger deve aspettare sempre 60 secondi.
SmartAutoFillUnloadGuard = {
    DELAY_MS = 60000,
    nowMs = 0,
    active = false,
    units = setmetatable({}, {__mode = "k"})
}
local Guard = SmartAutoFillUnloadGuard
local EPSILON = 0.0001

local function readLevel(object, index)
    if object == nil or object.isDeleted or object.isDeleting
        or type(object.getFillUnitFillLevel) ~= "function" then return nil end
    local level = object:getFillUnitFillLevel(index)
    if type(level) ~= "number" or level ~= level or level == math.huge or level < 0 then return nil end
    return level
end

function Guard:reset(active, onReady, onError)
    self.active = active == true
    self.nowMs = 0
    self.units = setmetatable({}, {__mode = "k"})
    self.onReady, self.onError = onReady, onError
end

function Guard:isDischarging(object, index)
    if type(object.getDischargeState) ~= "function" or Dischargeable == nil
        or Dischargeable.DISCHARGE_STATE_OFF == nil then return false end
    local state = object:getDischargeState()
    if state == nil or state == Dischargeable.DISCHARGE_STATE_OFF then return false end
    if type(object.getCurrentDischargeNode) == "function" then
        local node = object:getCurrentDischargeNode()
        if node ~= nil and node.fillUnitIndex ~= nil then return node.fillUnitIndex == index end
    end
    -- Una mod puo' non esporre il nodo attivo: nel dubbio proteggiamo il mezzo.
    return true
end

function Guard:track(object, index)
    if not self.active or object == nil or index == nil or object.isServer == false then return nil end
    local level = readLevel(object, index)
    if level == nil then return nil end
    local units = self.units[object] or {}
    self.units[object] = units
    if units[index] == nil then
        units[index] = {lastLevel = level, untilMs = 0, pending = false}
    end
    return units[index], level
end

function Guard:markUnload(object, index)
    local units = self.units[object]
    local state = units and units[index]
    if not self.active or state == nil or object.isServer == false then return end
    state.untilMs = self.nowMs + self.DELAY_MS
    state.pending = true
    state.lastLevel = readLevel(object, index) or state.lastLevel
end

function Guard:observe(object, index)
    local state, level = self:track(object, index)
    if state == nil then return nil end
    -- Questo confronto copre anche mod che modificano i livelli senza
    -- attraversare la funzione FillUnit intercettata piu' sotto.
    if level < state.lastLevel - EPSILON then self:markUnload(object, index) end
    state.lastLevel = level
    -- Finche' lo scarico e' aperto non carichiamo. Dopo la chiusura resta
    -- l'attesa completa dall'ultimo update che lo ha osservato aperto.
    if self:isDischarging(object, index) then self:markUnload(object, index) end
    return state
end

function Guard:getBlock(object, index)
    local state = self:observe(object, index)
    if state == nil then return false end
    if self:isDischarging(object, index) then return true, "scarico_in_corso" end
    if state.untilMs > self.nowMs then return true, "pausa_dopo_scarico" end
    return false
end

function Guard:remainingSeconds(object, index)
    local units = self.units[object]
    local state = units and units[index]
    return state and math.ceil(math.max(0, state.untilMs - self.nowMs) / 1000) or 0
end

function Guard:summary()
    local count, maximum = 0, 0
    for object, units in pairs(self.units) do
        for index in pairs(units) do
            local seconds = self:remainingSeconds(object, index)
            if seconds > 0 then count = count + 1; maximum = math.max(maximum, seconds) end
        end
    end
    return count, maximum
end

function Guard:clearIdlePauses(filter)
    for object, units in pairs(self.units) do
        if object.isDeleted or object.isDeleting then
            self.units[object] = nil
        else
            for index, state in pairs(units) do
                if (filter == nil or filter(object, index)) and not self:isDischarging(object, index) then
                    state.untilMs, state.pending = 0, false
                    state.lastLevel = readLevel(object, index) or state.lastLevel
                end
            end
        end
    end
end

function Guard:update(dt)
    if not self.active then return end
    if type(dt) == "number" and dt == dt and dt > 0 and dt < math.huge then
        self.nowMs = self.nowMs + dt
    end
    for object, units in pairs(self.units) do
        if object.isDeleted or object.isDeleting then
            self.units[object] = nil
        else
            for index, state in pairs(units) do
                self:observe(object, index)
                if state.pending and state.untilMs <= self.nowMs then
                    state.pending = false
                    if self.onReady ~= nil then self.onReady(object, index) end
                end
            end
        end
    end
end

-- Il delta restituito da FS25 e' la quantita' realmente modificata, non
-- quella richiesta. Uno scarico rifiutato (delta 0) non avvia il timer.
-- Osserviamo soltanto unita' gia' incontrate dall'autofill: non tutti i
-- serbatoi della mappa. La funzione originale conserva il trasferimento.
if FillUnit ~= nil and type(FillUnit.addFillUnitFillLevel) == "function" then
    local original = FillUnit.addFillUnitFillLevel
    FillUnit.addFillUnitFillLevel = function(object, farmId, index, delta, ...)
        local applied = original(object, farmId, index, delta, ...)
        if type(applied) == "number" and applied < -EPSILON then
            local ok, reason = pcall(Guard.markUnload, Guard, object, index)
            if not ok then
                if Guard.onError ~= nil then Guard.onError(reason)
                else print("[SmartAutoFill] Protezione scarico: " .. tostring(reason)) end
            end
        end
        return applied
    end
    Guard.deltaHookInstalled = true
end
