-- Schermata Smart AutoFill: schede testuali, senza miniature del negozio.
SmartAutoFillScreenManager = {active = false, controller = nil, modDirectory = g_currentModDirectory}
SmartAutoFillScreen = {}
local SmartAutoFillScreen_mt = Class(SmartAutoFillScreen, ScreenElement)
local NAME = "SmartAutoFillFleetScreen"
local LABELS = {
    it = {
        title = "SMART AUTOFILL | I TUOI MEZZI", fleet = "Rimorchi, container e cisterne acquistati",
        setup = "Configura il mezzo selezionato", empty = "Nessun mezzo compatibile disponibile.",
        selected = "SELEZIONATO", select = "Seleziona", previous = "< Precedenti", next = "Successivi >",
        page = "Pagina %d / %d | %d mezzi", unit = "Compartimento", product = "Prodotto per questo compartimento",
        defaultChoice = "Usa il prodotto predefinito", noDefault = "Nessuno: solo scelte per mezzo",
        defaultTitle = "Prodotto predefinito per i compartimenti senza una scelta specifica",
        apply = "Applica al compartimento", applyDefault = "Applica predefinito",
        start = "Attiva / riavvia tutti", stop = "Disattiva tutti", save = "Applica e salva scelte",
        refresh = "Aggiorna elenco", close = "Chiudi", none = "Nessuno",
        off = "FERMO", on = "ATTIVO", saved = "Salvato", unsaved = "Scelte da salvare",
        protected = "File impostazioni protetto", state = "%s | %d scelte specifiche | %s | Pausa scarico: 60 s",
        pending = "Scelta da applicare. Applica e salva conferma anche le selezioni in corso.",
        hint = "Scegli con le frecce e premi Applica. Applicare un prodotto attiva l'autofill.",
        defaultHint = "La scelta del compartimento prevale sul predefinito. Alla riapertura della partita premi Attiva.",
        specificCount = "Scelte specifiche: %d / %d", capacity = "%d L | Compartimenti: %d",
        applied = "Scelta applicata al compartimento. Salva per conservarla alla prossima partita.",
        defaultApplied = "Prodotto predefinito applicato. Salva per conservarlo.",
        unavailable = "Mezzo o prodotto non piu disponibile: aggiorna l'elenco.",
        failed = "Scelta non applicata: controlla compatibilita e stato della mod.",
        running = "Autofill attivo. La pausa dopo scarico resta gestita per ciascun compartimento.",
        stopped = "Autofill fermo.", noSelection = "Scegli prima almeno un prodotto.",
        idle = "Le scelte si salvano anche con il normale salvataggio della partita.",
        paused = " | %d in pausa (%d s)", current = "Applicato: ", fallback = "Predefinito: ",
        discarded = "Elenco aggiornato. Le selezioni non applicate sono state scartate."
    },
    en = {
        title = "SMART AUTOFILL | YOUR FLEET", fleet = "Owned trailers, containers and tanks",
        setup = "Configure selected vehicle", empty = "No compatible vehicles available.",
        selected = "SELECTED", select = "Select", previous = "< Previous", next = "Next >",
        page = "Page %d / %d | %d vehicles", unit = "Compartment", product = "Product for this compartment",
        defaultChoice = "Use default product", noDefault = "None: vehicle assignments only",
        defaultTitle = "Default product for compartments without a specific assignment",
        apply = "Apply to compartment", applyDefault = "Apply default",
        start = "Enable / restart all", stop = "Disable all", save = "Apply and save choices",
        refresh = "Refresh fleet", close = "Close", none = "None",
        off = "STOPPED", on = "ENABLED", saved = "Saved", unsaved = "Unsaved choices",
        protected = "Settings file protected", state = "%s | %d assignments | %s | Unload pause: 60 s",
        pending = "Pending choice. Apply and save also confirms the current selections.",
        hint = "Choose with the arrows, then Apply. Applying a product enables autofill.",
        defaultHint = "Compartment choices override the default. Press Enable after loading a savegame.",
        specificCount = "Specific choices: %d / %d", capacity = "%d L | Compartments: %d",
        applied = "Compartment choice applied. Save to keep it for the next session.",
        defaultApplied = "Default applied. Save to keep it.",
        unavailable = "Vehicle or product no longer available: refresh the fleet.",
        failed = "Could not apply choice: check compatibility and mod status.",
        running = "Autofill enabled. Each compartment keeps its own unloading pause.",
        stopped = "Autofill stopped.", noSelection = "Choose at least one product first.",
        idle = "Choices are also saved with the normal game save.",
        paused = " | %d paused (%d s)", current = "Applied: ", fallback = "Default: ",
        discarded = "Fleet refreshed. Unapplied selections were discarded."
    }
}
function SmartAutoFillScreen:text(key)
    local language = g_languageShort == "en" and "en" or "it"
    return LABELS[language][key] or key
end
local function setText(element, value) if element ~= nil then element:setText(value or "") end end
local function disable(element, value) if element ~= nil then element:setDisabled(value) end end
local function productTitle(index, name, fallback)
    if index ~= nil and g_fillTypeManager ~= nil then
        return g_fillTypeManager:getFillTypeTitleByIndex(index) or name or fallback
    end
    return fallback
end
function SmartAutoFillScreen.new()
    local self = ScreenElement.new(nil, SmartAutoFillScreen_mt)
    self.isBackAllowed, self.isCloseAllowed = true, true
    self.vehicles, self.products, self.defaultProducts = {}, {}, {}
    self.page, self.selectedIndex, self.unitPosition = 1, nil, 1
    return self
end
function SmartAutoFillScreen:onCreate()
    -- Texture bianca originale, colorata dai profili: i pulsanti e il pannello
    -- non dipendono dalle immagini di un'altra mod o da un atlante privato.
    local filename = SmartAutoFillScreenManager.modDirectory .. "gui/white.dds"
    for _, field in ipairs({"panelBackground", "line1", "line2", "card1", "card2", "card3", "card4",
        "previousButton", "nextButton", "applyButton", "applyDefaultButton", "startButton", "stopButton",
        "saveButton", "refreshButton", "closeButton"}) do
        if self[field] ~= nil then self[field]:setImageFilename(filename) end
    end
    for _, selector in ipairs({self.unitSelector, self.productSelector, self.defaultSelector}) do
        if selector.leftButtonElement ~= nil then
            selector.leftButtonElement:setImageFilename(filename); selector.leftButtonElement:setText("<")
        end
        if selector.rightButtonElement ~= nil then
            selector.rightButtonElement:setImageFilename(filename); selector.rightButtonElement:setText(">")
        end
    end
end
function SmartAutoFillScreen:onOpen()
    SmartAutoFillScreen:superClass().onOpen(self)
    SmartAutoFillSettings:ensureLoaded(true)
    self:localize()
    self:refreshFleet()
    self:setMessage(self:text("idle"))
    if FocusManager ~= nil and type(FocusManager.setFocus) == "function" then FocusManager:setFocus(self.closeButton) end
    if SmartAutoFillSettings.blocked then self:setMessage(SmartAutoFillSettings.lastMessage) end
end
function SmartAutoFillScreen:onClose()
    SmartAutoFillScreen:superClass().onClose(self)
    -- Nessun riferimento alla vecchia partita rimane nella GUI riutilizzabile.
    self:clearFleet()
end
function SmartAutoFillScreen:clearFleet()
    self.vehicles, self.products, self.defaultProducts = {}, {}, {}
    self.selectedIndex, self.unitPosition, self.page = nil, 1, 1
    self.targetDirty, self.defaultDirty = false, false
end
function SmartAutoFillScreen:onClickBack()
    g_gui:showGui("")
    return false
end
function SmartAutoFillScreen:localize()
    for field, key in pairs({titleText="title",fleetTitle="fleet",setupTitle="setup",unitLabel="unit",
        productLabel="product",defaultLabel="defaultTitle",applyButton="apply",applyDefaultButton="applyDefault",
        startButton="start",stopButton="stop",saveButton="save",refreshButton="refresh",closeButton="close",
        previousButton="previous",nextButton="next",targetHint="hint",defaultHint="defaultHint"}) do
        setText(self[field], self:text(key))
    end
end
function SmartAutoFillScreen:setMessage(message)
    setText(self.messageText, message)
    self:refreshStatus()
end
function SmartAutoFillScreen:refreshStatus()
    local settings = SmartAutoFillSettings
    local saveState = settings.blocked and self:text("protected")
        or ((settings.dirty or self.targetDirty or self.defaultDirty) and self:text("unsaved") or self:text("saved"))
    local state = string.format(self:text("state"), SmartAutoFill.enabled and self:text("on") or self:text("off"),
        SmartAutoFill:countAssignments(), saveState)
    local count, seconds = SmartAutoFill:getPauseSummary()
    if count > 0 then state = state .. string.format(self:text("paused"), count, seconds) end
    setText(self.statusText, state)
end

-- buildTargets conosce le fill unit; questa schermata le raggruppa per OGGETTO.
-- Un container a terra e' quindi una scheda autonoma, senza cercare la motrice.
function SmartAutoFillScreen:buildVehicles()
    local vehicles, byObject = {}, {}
    for _, target in ipairs(SmartAutoFillMenu:buildTargets()) do
        local vehicle = byObject[target.object]
        if vehicle == nil then
            local id = SmartAutoFillSettings:identity(target.object)
            vehicle = {object = target.object, name = target.name, distance = target.distance,
                units = {}, id = id, capacity = 0}
            byObject[target.object] = vehicle
            vehicles[#vehicles + 1] = vehicle
        end
        vehicle.units[#vehicle.units + 1] = target
        vehicle.capacity = vehicle.capacity + target.capacity
    end
    for _, vehicle in ipairs(vehicles) do
        table.sort(vehicle.units, function(a,b) return a.unitIndex < b.unitIndex end)
    end
    return vehicles
end
function SmartAutoFillScreen:refreshFleet()
    local previous = self.vehicles[self.selectedIndex or 0]
    self.vehicles, self.selectedIndex = self:buildVehicles(), nil
    for i, vehicle in ipairs(self.vehicles) do
        if previous ~= nil and previous.object == vehicle.object then self.selectedIndex = i end
    end
    if self.selectedIndex == nil and #self.vehicles > 0 then self.selectedIndex = 1 end
    self.page = self.selectedIndex ~= nil and math.floor((self.selectedIndex - 1) / 4) + 1 or 1
    self.unitPosition, self.targetDirty, self.defaultDirty = 1, false, false
    self:buildDefaultSelector()
    self:renderCards()
    self:renderSelected()
end
function SmartAutoFillScreen:onRefresh()
    self:refreshFleet()
    self:setMessage(self:text("discarded"))
end
-- Le schede mostrano capacita e prodotto effettivo di ogni compartimento.
function SmartAutoFillScreen:vehicleSummary(vehicle)
    local labels, specific = {}, 0
    for _, target in ipairs(vehicle.units) do
        local index, name = SmartAutoFill:getSelection(target.object, target.unitIndex)
        labels[#labels + 1] = "C" .. tostring(target.unitIndex) .. ": " .. productTitle(index, name, self:text("none"))
        if SmartAutoFill:getAssignment(target.object, target.unitIndex) ~= nil then specific = specific + 1 end
    end
    return table.concat(labels, " | "), specific
end
function SmartAutoFillScreen:renderCards()
    local pages = math.max(1, math.ceil(#self.vehicles / 4))
    self.page = math.max(1, math.min(pages, self.page))
    for slot = 1, 4 do
        local index = (self.page - 1) * 4 + slot
        local vehicle = self.vehicles[index]
        local card = self["card" .. slot]
        if card ~= nil then card:setVisible(vehicle ~= nil) end
        if vehicle ~= nil then
            setText(self["cardName" .. slot], vehicle.name)
            setText(self["cardInfo" .. slot], (index == self.selectedIndex and self:text("selected") or self:text("select"))
                .. (vehicle.distance ~= nil and (" | " .. tostring(vehicle.distance) .. " m") or "")
                .. " | #" .. tostring(index))
            local summary = self:vehicleSummary(vehicle)
            setText(self["cardCapacity" .. slot], string.format(self:text("capacity"), math.floor(vehicle.capacity), #vehicle.units))
            setText(self["cardProducts" .. slot], summary)
        end
    end
    local selected = self.vehicles[self.selectedIndex or 0]
    if selected ~= nil then
        local _, specific = self:vehicleSummary(selected)
        setText(self.vehicleChoices, string.format(self:text("specificCount"), specific, #selected.units))
    end
    setText(self.emptyText, #self.vehicles == 0 and self:text("empty") or "")
    setText(self.pageText, string.format(self:text("page"), self.page, pages, #self.vehicles))
    disable(self.previousButton, self.page <= 1)
    disable(self.nextButton, self.page >= pages)
end
function SmartAutoFillScreen:onPrevious()
    self.page = self.page - 1; self:renderCards()
end
function SmartAutoFillScreen:onNext()
    self.page = self.page + 1; self:renderCards()
end
function SmartAutoFillScreen:selectSlot(slot)
    local index = (self.page - 1) * 4 + slot
    if self.vehicles[index] == nil then return end
    self.selectedIndex, self.unitPosition, self.targetDirty = index, 1, false
    self:renderCards(); self:renderSelected()
    self:setMessage(self:text("hint"))
end
for i = 1, 4 do
    local slot = i
    SmartAutoFillScreen["onCard" .. i] = function(self) self:selectSlot(slot) end
end
function SmartAutoFillScreen:getTarget()
    local vehicle = self.vehicles[self.selectedIndex or 0]
    local target = vehicle and vehicle.units[self.unitPosition]
    if target == nil or not SmartAutoFillMenu:isTargetAvailable(target) then return nil end
    return target
end
function SmartAutoFillScreen:renderSelected()
    local vehicle = self.vehicles[self.selectedIndex or 0]
    local target = self:getTarget()
    setText(self.vehicleName, vehicle and vehicle.name or self:text("empty"))
    setText(self.vehicleInfo, vehicle and string.format(self:text("capacity"), math.floor(vehicle.capacity), #vehicle.units) or "")
    setText(self.vehicleId, vehicle and ("ID: " .. (vehicle.id or "-")) or "")
    local _, specific = self:vehicleSummary(vehicle or {units = {}})
    setText(self.vehicleChoices, vehicle and string.format(self:text("specificCount"), specific, #vehicle.units) or "")
    local texts = {}
    for i, unit in ipairs(vehicle and vehicle.units or {}) do
        texts[i] = self:text("unit") .. " " .. tostring(unit.unitIndex) .. " | " .. tostring(math.floor(unit.capacity)) .. " L"
    end
    if #texts == 0 then texts = {"-"} end
    self.unitSelector:setTexts(texts)
    self.unitSelector:setState(self.unitPosition)
    disable(self.unitSelector, target == nil)
    disable(self.applyButton, target == nil or SmartAutoFill.runtimeError)
    self:buildTargetSelector()
end
function SmartAutoFillScreen:buildTargetSelector()
    local target, texts, state = self:getTarget(), {self:text("defaultChoice")}, 1
    self.products = target ~= nil and SmartAutoFillMenu:buildProducts(target) or {}
    local assignment = target ~= nil and SmartAutoFill:getAssignment(target.object, target.unitIndex) or nil
    for i, product in ipairs(self.products) do
        texts[i + 1] = product.title
        if assignment ~= nil and assignment.name == product.name then state = i + 1 end
    end
    self.productSelector:setTexts(texts); self.productSelector:setState(state)
    disable(self.productSelector, target == nil or SmartAutoFill.runtimeError)
    self.targetDirty = false
    local index, name = nil, nil
    if target ~= nil then index, name = SmartAutoFill:getSelection(target.object, target.unitIndex) end
    setText(self.currentText, (assignment ~= nil and self:text("current") or self:text("fallback"))
        .. productTitle(index, name, self:text("none")))
end
function SmartAutoFillScreen:buildDefaultSelector()
    self.defaultProducts = SmartAutoFillMenu:buildProducts()
    local texts, state = {self:text("noDefault")}, 1
    for i, product in ipairs(self.defaultProducts) do
        texts[i + 1] = product.title
        if SmartAutoFill.preferredName == product.name then state = i + 1 end
    end
    self.defaultSelector:setTexts(texts); self.defaultSelector:setState(state)
    self.defaultDirty = false
end
function SmartAutoFillScreen:onUnitChanged(state)
    local vehicle = self.vehicles[self.selectedIndex or 0]
    if vehicle == nil or type(state) ~= "number" or vehicle.units[state] == nil then return end
    self.unitPosition, self.targetDirty = state, false
    self:buildTargetSelector(); self:setMessage(self:text("hint"))
end
function SmartAutoFillScreen:onProductChanged() self.targetDirty = true; self:setMessage(self:text("pending")) end
function SmartAutoFillScreen:onDefaultChanged() self.defaultDirty = true; self:setMessage(self:text("pending")) end
function SmartAutoFillScreen:onApplyTarget()
    local target = self:getTarget()
    if target == nil then self:setMessage(self:text("unavailable")); return false end
    -- La mappa dei prodotti resta quella vista dall'utente, anche se un'altra
    -- mod aggiunge un FillType mentre la finestra e' aperta.
    local state, applied = self.productSelector:getState(), false
    if state == 1 then applied = SmartAutoFill:clearAssignment(target.object, target.unitIndex)
    else
        local product = self.products[state - 1]
        if product ~= nil then applied = SmartAutoFill:setAssignment(target.object, target.unitIndex, product.name) end
    end
    if not applied then self:setMessage(self:text("failed")); return false end
    self:buildTargetSelector(); self:renderCards(); self:setMessage(self:text("applied")); return true
end
function SmartAutoFillScreen:onApplyDefault()
    local state = self.defaultSelector:getState()
    if state == 1 then
        if not SmartAutoFill:clearDefaultProduct() then self:setMessage(self:text("failed")); return false end
    else
        local product = self.defaultProducts[state - 1]
        if product == nil then self:setMessage(self:text("failed")); return false end
        SmartAutoFill:consoleType(product.name)
        if SmartAutoFill.preferredName ~= product.name or SmartAutoFill.runtimeError then
            self:setMessage(self:text("failed")); return false
        end
    end
    self.defaultDirty = false
    -- Il testo del prodotto effettivo cambia, ma il draft del compartimento
    -- non va perso quando si conferma il predefinito.
    local target = self:getTarget()
    if target ~= nil then
        local index, name = SmartAutoFill:getSelection(target.object, target.unitIndex)
        setText(self.currentText, self:text("current") .. productTitle(index, name, self:text("none")))
    end
    self:renderCards(); self:setMessage(self:text("defaultApplied")); return true
end
function SmartAutoFillScreen:applyPending()
    if self.defaultDirty and not self:onApplyDefault() then return false end
    if self.targetDirty and not self:onApplyTarget() then return false end
    return true
end
function SmartAutoFillScreen:onStart()
    if not self:applyPending() then return end
    if not SmartAutoFill:hasSelection() then self:setMessage(self:text("noSelection")); return end
    SmartAutoFill:consoleOn()
    self:setMessage(SmartAutoFill.enabled and self:text("running") or self:text("failed"))
end
function SmartAutoFillScreen:onStop()
    SmartAutoFill:consoleOff(); self:setMessage(self:text("stopped"))
end
function SmartAutoFillScreen:onSave()
    if not self:applyPending() then return false end
    local ok, message = SmartAutoFillSettings:save()
    self:setMessage(message)
    return ok
end
function SmartAutoFillScreen:update(dt)
    SmartAutoFillScreen:superClass().update(self, dt)
    if self.isOpen then
        self.statusTimer = (self.statusTimer or 0) + math.max(0, dt or 0)
        if self.statusTimer >= 500 then self.statusTimer = 0; self:refreshStatus() end
    end
end
function SmartAutoFillScreenManager:open()
    if not self.active or not SmartAutoFillMenu:isReadyToOpen() then return false end
    if self.controller == nil then
        local controller = SmartAutoFillScreen.new()
        local gui = g_gui:loadGui(self.modDirectory .. "gui/SmartAutoFillScreen.xml", NAME, controller)
        if gui == nil then return false end
        self.controller = controller
    end
    g_gui:showGui(NAME)
    return self.controller.isOpen == true
end
function SmartAutoFillScreenManager:loadMap() self.active = true end
function SmartAutoFillScreenManager:deleteMap()
    self.active = false
    if self.controller ~= nil then
        if self.controller.isOpen then self.controller:onClickBack() end
        self.controller:clearFleet()
    end
end
addModEventListener(SmartAutoFillScreenManager)
