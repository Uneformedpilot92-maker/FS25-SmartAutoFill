-- Smart AutoFill: preferenze appartenenti a UNA partita, non all'installazione.
-- I litri e le scorte restano nei salvataggi nativi. Qui conserviamo soltanto
-- nomi dei prodotti e UUID dei veicoli; gli indici FillType possono cambiare.
SmartAutoFillSettings = {active = false, started = false, restored = false,
    dirty = false, blocked = false, lastMessage = nil, loadedPath = nil}
local PREFIX = "[SmartAutoFill Impostazioni] "
local ROOT, FORMAT = "smartAutoFill", 1
local unpackValues = unpack or table.unpack

local function multiplayer()
    local m = g_currentMission
    return m == nil or (m.missionDynamicInfo and m.missionDynamicInfo.isMultiplayer == true)
        or (m.missionInfo and m.missionInfo.isMultiplayer == true)
end

function SmartAutoFillSettings:getPath()
    local info = g_currentMission and g_currentMission.missionInfo
    local directory = info and info.savegameDirectory
    if type(directory) ~= "string" or directory == "" then return nil end
    return directory:gsub("[/\\]+$", "") .. "/smartAutoFill.xml"
end

-- Il percorso di rete rende stabile anche un XML dentro una mod. Non usiamo
-- il nome visualizzato: due cisterne identiche hanno foto e nome uguali.
function SmartAutoFillSettings:identity(object)
    if object == nil or object.isDeleted or object.isDeleting
        or type(object.getUniqueId) ~= "function" or type(object.getOwnerFarmId) ~= "function"
        or type(object.configFileName) ~= "string" then return nil end
    local id = object:getUniqueId()
    if type(id) ~= "string" or id == "" then return nil end
    local filename = object.configFileName
    if NetworkUtil ~= nil and type(NetworkUtil.convertToNetworkFilename) == "function" then
        filename = NetworkUtil.convertToNetworkFilename(filename)
    end
    if type(filename) ~= "string" or filename == "" then return nil end
    return id, string.lower(filename:gsub("\\", "/")), object:getOwnerFarmId()
end

function SmartAutoFillSettings:resolveProduct(name)
    if type(name) ~= "string" or name == "" or g_fillTypeManager == nil then return nil end
    local index = g_fillTypeManager:getFillTypeIndexByName(name)
    if type(index) ~= "number" or index <= 0 or (FillType and index == FillType.UNKNOWN) then return nil end
    return index
end

local function closeXML(xml)
    if xml ~= nil and type(xml.delete) == "function" then pcall(xml.delete, xml) end
end

function SmartAutoFillSettings:protect(reason)
    self.blocked, self.restored = true, true
    self.lastMessage = "Impostazioni non leggibili: file esistente conservato. " .. tostring(reason)
    print(PREFIX .. self.lastMessage)
    return false
end

-- onStartMission arriva dopo il caricamento dei veicoli. Il menu e i comandi
-- richiamano lo stesso metodo, cosi' una scelta nuova non viene sovrascritta
-- da un ripristino tardivo. Prima leggiamo tutto, poi applichiamo i dati validi.
function SmartAutoFillSettings:ensureLoaded(force)
    if not self.active or multiplayer() then return false end
    if self.restored then return not self.blocked end
    if not self.started and not force then return false end
    local path = self:getPath()
    self.loadedPath = path
    local info = g_currentMission and g_currentMission.missionInfo
    -- Una carriera nuova puo riusare lo stesso slot di una vecchia: il suo
    -- predefinito non va ereditato da un eventuale XML rimasto nella cartella.
    if path == nil or (info and info.isValid == false) then
        self.restored = true; return true
    end
    if type(fileExists) ~= "function" or XMLFile == nil then return self:protect("API XML assente") end
    if not fileExists(path) then self.restored = true; return true end
    local xml
    local ok, payload = pcall(function()
        xml = XMLFile.load("smartAutoFillSettings", path)
        if xml == nil then error("XML non caricato") end
        if xml:getInt(ROOT .. "#format") ~= FORMAT then error("formato non riconosciuto") end
        local rows = {}
        xml:iterate(ROOT .. ".assignment", function(_, key)
            if #rows >= 10000 then error("troppe assegnazioni") end
            rows[#rows + 1] = {id = xml:getString(key .. "#vehicleId"),
                model = xml:getString(key .. "#model"), farm = xml:getInt(key .. "#farmId"),
                unit = xml:getInt(key .. "#unit"), product = xml:getString(key .. "#product")}
        end)
        return {default = xml:getString(ROOT .. "#defaultProduct"), rows = rows}
    end)
    closeXML(xml)
    if not ok then return self:protect(payload) end
    local applied, skipped = 0, 0
    -- Un UUID ambiguo o una riga duplicata non devono indirizzare il mezzo sbagliato.
    local objects, duplicates, rowCounts = {}, {}, {}
    for _, object in pairs(g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles or {}) do
        local id = self:identity(object)
        if id ~= nil then
            if objects[id] ~= nil then duplicates[id] = true else objects[id] = object end
        end
    end
    for _, row in ipairs(payload.rows) do
        local key = tostring(row.id) .. ":" .. tostring(row.unit)
        rowCounts[key] = (rowCounts[key] or 0) + 1
    end
    local defaultIndex = self:resolveProduct(payload.default)
    if defaultIndex ~= nil then
        SmartAutoFill.preferredName, SmartAutoFill.preferredFillType = payload.default, defaultIndex
        SmartAutoFill.selectionRevision = SmartAutoFill.selectionRevision + 1
    end
    for _, row in ipairs(payload.rows) do
        local object = objects[row.id]
        local id, model, farm = self:identity(object)
        local index = self:resolveProduct(row.product)
        local key = tostring(row.id) .. ":" .. tostring(row.unit)
        if id ~= nil and not duplicates[id] and rowCounts[key] == 1 and model == row.model and farm == row.farm
            and type(row.unit) == "number" and row.unit >= 1 and row.unit % 1 == 0
            and index ~= nil and SmartAutoFill:canConfigureUnit(object, row.unit)
            and SmartAutoFill:unitSupportsProduct(object, row.unit, index) then
            local units = SmartAutoFill.assignments[object] or {}
            SmartAutoFill.assignments[object] = units
            -- Ripristino dati, NON setAssignment: quel comando avvia il carico
            -- e cancella la pausa del destinatario per una scelta manuale.
            units[row.unit] = {name = row.product, fillType = index}
            applied = applied + 1
        else skipped = skipped + 1 end
    end
    self.restored, self.dirty = true, false
    self.lastMessage = string.format("Ripristinate %d scelte; ignorate %d. Autofill da attivare.", applied, skipped)
    print(PREFIX .. self.lastMessage)
    return true
end

function SmartAutoFillSettings:save()
    if not self.active or multiplayer() then return false, "Salvataggio disponibile solo in single-player." end
    if not self:ensureLoaded(true) or self.blocked then return false, self.lastMessage end
    local path = self:getPath()
    local info = g_currentMission and g_currentMission.missionInfo
    if path == nil or (info and info.isValid == false) then
        return false, "Salva prima la partita, poi salva le impostazioni."
    end
    if self.loadedPath ~= nil and self.loadedPath ~= path then return false, "Percorso della partita cambiato: ricarica la partita." end
    local rows, ids, ambiguous, skipped = {}, {}, {}, 0
    for _, object in pairs(g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles or {}) do
        local id = self:identity(object)
        if id ~= nil then
            if ids[id] ~= nil and ids[id] ~= object then ambiguous[id] = true end
            ids[id] = object
        end
    end
    for object, units in pairs(SmartAutoFill.assignments) do
        local id, model, farm = self:identity(object)
        for unit, assignment in pairs(units) do
            local index = self:resolveProduct(assignment.name)
            if id ~= nil and ids[id] == object and not ambiguous[id]
                and type(farm) == "number" and index ~= nil
                and SmartAutoFill:canConfigureUnit(object, unit)
                and SmartAutoFill:unitSupportsProduct(object, unit, index) then
                rows[#rows + 1] = {id = id, model = model, farm = farm, unit = unit, product = assignment.name}
            else skipped = skipped + 1 end
        end
    end
    table.sort(rows, function(a, b) if a.id == b.id then return a.unit < b.unit end; return a.id < b.id end)
    local xml
    local ok, reason = pcall(function()
        if XMLFile == nil then error("API XML assente") end
        xml = XMLFile.create("smartAutoFillSettings", path, ROOT)
        if xml == nil then error("Impossibile creare il file delle impostazioni") end
        xml:setInt(ROOT .. "#format", FORMAT)
        if self:resolveProduct(SmartAutoFill.preferredName) ~= nil then
            xml:setString(ROOT .. "#defaultProduct", SmartAutoFill.preferredName)
        end
        for i, row in ipairs(rows) do
            local key = string.format("%s.assignment(%d)", ROOT, i - 1)
            xml:setString(key .. "#vehicleId", row.id)
            xml:setString(key .. "#model", row.model)
            xml:setInt(key .. "#farmId", row.farm)
            xml:setInt(key .. "#unit", row.unit)
            xml:setString(key .. "#product", row.product)
        end
        if xml:save() == false then error("Scrittura XML non riuscita") end
    end)
    closeXML(xml)
    if not ok then self.lastMessage = tostring(reason); print(PREFIX .. self.lastMessage); return false, self.lastMessage end
    self.loadedPath, self.dirty = path, skipped > 0
    local message = "Impostazioni salvate per questa partita."
    if skipped > 0 then message = message .. " Scelte senza identita valida escluse: " .. tostring(skipped) end
    self.lastMessage = message
    print(PREFIX .. message)
    return true, message
end

function SmartAutoFillSettings:consoleSave()
    local _, message = self:save()
    return PREFIX .. tostring(message)
end
function SmartAutoFillSettings:loadMap()
    self.active = not multiplayer()
    self.started, self.restored, self.dirty, self.blocked = false, false, false, false
    self.loadedPath, self.lastMessage = nil, nil
    addConsoleCommand("safSave", "Salva le scelte Smart AutoFill", "consoleSave", self)
end
function SmartAutoFillSettings:update(dt)
    if self.active and self.started and not self.restored then self:ensureLoaded() end
end
function SmartAutoFillSettings:deleteMap()
    -- Uscire senza salvare non deve eseguire un salvataggio implicito.
    removeConsoleCommand("safSave")
    self.active, self.started, self.restored = false, false, false
    self.loadedPath, self.lastMessage = nil, nil
end

-- Conserviamo tutti i valori di ritorno dei metodi originali. L'involucro non
-- modifica gli hook LoadTrigger e non interviene sui litri trasferiti da FS25.
local function pack(...) return {n = select("#", ...), ...} end
for _, method in ipairs({"setAssignment", "clearAssignment", "consoleType", "clearDefaultProduct"}) do
    local original = SmartAutoFill[method]
    local methodName = method
    SmartAutoFill[method] = function(mod, ...)
        local settings = SmartAutoFillSettings
        if settings.active then settings:ensureLoaded(true) end
        local revisionBefore = mod.selectionRevision
        local result = pack(original(mod, ...))
        local succeeded = result[1] == true or (methodName == "consoleType" and mod.selectionRevision ~= revisionBefore)
        if settings.active and succeeded then settings.dirty = true end
        return unpackValues(result, 1, result.n)
    end
end
-- Anche un avvio da console deve attendere il ripristino delle preferenze.
local originalOn = SmartAutoFill.consoleOn
SmartAutoFill.consoleOn = function(mod, ...)
    if SmartAutoFillSettings.active then SmartAutoFillSettings:ensureLoaded(true) end
    return originalOn(mod, ...)
end
if Mission00 ~= nil and type(Mission00.onStartMission) == "function" then
    Mission00.onStartMission = Utils.appendedFunction(Mission00.onStartMission, function(mission)
        if mission == g_currentMission and SmartAutoFillSettings.active then SmartAutoFillSettings.started = true end
    end)
end
if FSCareerMissionInfo ~= nil and type(FSCareerMissionInfo.saveToXMLFile) == "function" then
    FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function(info)
        local settings = SmartAutoFillSettings
        if settings.active and settings.started and info.isValid == true
            and g_currentMission ~= nil and info == g_currentMission.missionInfo then
            local ok, reason = pcall(settings.save, settings)
            if not ok then print(PREFIX .. "Salvataggio impostazioni fallito: " .. tostring(reason)) end
        end
    end)
end
addModEventListener(SmartAutoFillSettings)
