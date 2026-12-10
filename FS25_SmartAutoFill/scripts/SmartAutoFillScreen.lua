-- Schermata Smart AutoFill con elenco dei mezzi, dettagli e controlli nativi FS25.
SmartAutoFillScreenManager = {active = false, controller = nil, menu = nil, modDirectory = g_currentModDirectory}
SmartAutoFillScreen = {}
local SmartAutoFillScreen_mt = Class(SmartAutoFillScreen, TabbedMenuFrameElement)
local NAME = "SmartAutoFillPausePage"
local TITLE = "Smart AutoFill"
local GUI_FILE = "gui/SmartAutoFillPausePage.xml"
local ICON_FILE = "gui/tabIcon.dds"
local ICON_ATLAS = "smartAutoFillGui"
local ICON_SLICE = ICON_ATLAS .. ".saf_autofillPauseTab"
local ROWS_PER_PAGE = 6
local LABELS = {
    it = {
        fleet = "I tuoi mezzi",
        vehicleColumn = "Mezzo", productColumn = "Prodotti", capacityColumn = "Capacità",
        setup = "Impostazioni del mezzo", empty = "Nessun mezzo compatibile disponibile.",
        previous = "< Precedenti", next = "Successivi >",
        page = "Pagina %d / %d | %d mezzi", unit = "Compartimento", product = "Prodotto",
        defaultChoice = "Usa il prodotto predefinito", noDefault = "Nessun predefinito",
        defaultTitle = "Prodotto predefinito",
        apply = "Applica al compartimento", applyDefault = "Applica predefinito",
        start = "Attiva / riavvia tutti", stop = "Disattiva tutti", save = "Applica e salva scelte",
        refresh = "Aggiorna elenco", none = "Nessuno",
        off = "FERMO", on = "ATTIVO", saved = "Salvato", unsaved = "Scelte da salvare",
        protected = "File impostazioni protetto", state = "%s | %d scelte specifiche | %s | Pausa scarico: 60 s",
        pending = "Scelta da applicare. Applica e salva conferma anche le selezioni in corso.",
        hint = "Applica la scelta per attivare l'autofill.",
        defaultHint = "Si usa per i compartimenti senza una scelta specifica.",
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
        fleet = "Your fleet",
        vehicleColumn = "Vehicle", productColumn = "Products", capacityColumn = "Capacity",
        setup = "Vehicle settings", empty = "No compatible vehicles available.",
        previous = "< Previous", next = "Next >",
        page = "Page %d / %d | %d vehicles", unit = "Compartment", product = "Product",
        defaultChoice = "Use default product", noDefault = "No default product",
        defaultTitle = "Default product",
        apply = "Apply to compartment", applyDefault = "Apply default",
        start = "Enable / restart all", stop = "Disable all", save = "Apply and save choices",
        refresh = "Refresh fleet", none = "None",
        off = "STOPPED", on = "ENABLED", saved = "Saved", unsaved = "Unsaved choices",
        protected = "Settings file protected", state = "%s | %d assignments | %s | Unload pause: 60 s",
        pending = "Pending choice. Apply and save also confirms the current selections.",
        hint = "Apply your choice to enable autofill.",
        defaultHint = "Used for compartments without an individual choice.",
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
    local self = TabbedMenuFrameElement.new(nil, SmartAutoFillScreen_mt)
    self.vehicles, self.products, self.defaultProducts = {}, {}, {}
    self.page, self.selectedIndex, self.unitPosition = 1, nil, 1
    return self
end
function SmartAutoFillScreen:onCreate()
    -- Texture bianca originale, colorata dai profili: i pulsanti e il pannello
    -- non dipendono dalle immagini di un'altra mod o da un atlante privato.
    local filename = SmartAutoFillScreenManager.modDirectory .. "gui/white.dds"
    for _, field in ipairs({"line1", "line2", "settingsLine", "listHeaderLine",
        "previousButton", "nextButton", "applyButton", "applyDefaultButton", "startButton", "stopButton",
        "saveButton", "refreshButton"}) do
        if self[field] ~= nil then self[field]:setImageFilename(filename) end
    end
    self.headerIcon:setImageFilename(SmartAutoFillScreenManager.modDirectory .. ICON_FILE)
    for slot = 1, ROWS_PER_PAGE do
        self["row" .. slot]:setImageFilename(filename)
        self["rowSelection" .. slot]:setImageFilename(filename)
        self["rowDivider" .. slot]:setImageFilename(filename)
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
function SmartAutoFillScreen:onFrameOpen()
    SmartAutoFillScreen:superClass().onFrameOpen(self)
    self.isOpen = true
    SmartAutoFillSettings:ensureLoaded(true)
    self:localize()
    self:refreshFleet()
    self:setMessage(self:text("idle"))
    if FocusManager ~= nil and type(FocusManager.setFocus) == "function" then
        local slot = self.selectedIndex and (self.selectedIndex - 1) % ROWS_PER_PAGE + 1
        FocusManager:setFocus(slot and self["row" .. slot] or self.refreshButton)
    end
    if SmartAutoFillSettings.blocked then self:setMessage(SmartAutoFillSettings.lastMessage) end
end
function SmartAutoFillScreen:onFrameClose()
    SmartAutoFillScreen:superClass().onFrameClose(self)
    self.isOpen = false
    -- Nessun riferimento alla vecchia partita rimane nella GUI riutilizzabile.
    self:clearFleet()
end
function SmartAutoFillScreen:clearFleet()
    self.vehicles, self.products, self.defaultProducts = {}, {}, {}
    self.selectedIndex, self.unitPosition, self.page = nil, 1, 1
    self.targetDirty, self.defaultDirty = false, false
end
function SmartAutoFillScreen:localize()
    for field, key in pairs({fleetTitle="fleet",setupTitle="setup",unitLabel="unit",
        productLabel="product",defaultLabel="defaultTitle",applyButton="apply",applyDefaultButton="applyDefault",
        listVehicleColumn="vehicleColumn",listProductColumn="productColumn",listCapacityColumn="capacityColumn",
        startButton="start",stopButton="stop",saveButton="save",refreshButton="refresh",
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
-- Ogni container a terra ha una riga propria.
function SmartAutoFillScreen:buildVehicles()
    local vehicles, byObject = {}, {}
    for _, target in ipairs(SmartAutoFillMenu:buildTargets()) do
        local vehicle = byObject[target.object]
        if vehicle == nil then
            vehicle = {object = target.object, name = target.name, distance = target.distance,
                units = {}, capacity = 0}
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
    self.page = self.selectedIndex ~= nil and math.floor((self.selectedIndex - 1) / ROWS_PER_PAGE) + 1 or 1
    self.unitPosition, self.targetDirty, self.defaultDirty = 1, false, false
    self:buildDefaultSelector()
    self:renderRows()
    self:renderSelected()
end
function SmartAutoFillScreen:onRefresh()
    self:refreshFleet()
    self:setMessage(self:text("discarded"))
end
-- Ogni riga riassume il prodotto effettivo dei compartimenti.
function SmartAutoFillScreen:vehicleSummary(vehicle)
    local labels, specific = {}, 0
    for _, target in ipairs(vehicle.units) do
        local index, name = SmartAutoFill:getSelection(target.object, target.unitIndex)
        labels[#labels + 1] = "C" .. tostring(target.unitIndex) .. ": " .. productTitle(index, name, self:text("none"))
        if SmartAutoFill:getAssignment(target.object, target.unitIndex) ~= nil then specific = specific + 1 end
    end
    return table.concat(labels, " | "), specific
end
function SmartAutoFillScreen:renderRows()
    local pages = math.max(1, math.ceil(#self.vehicles / ROWS_PER_PAGE))
    self.page = math.max(1, math.min(pages, self.page))
    for slot = 1, ROWS_PER_PAGE do
        local index = (self.page - 1) * ROWS_PER_PAGE + slot
        local vehicle = self.vehicles[index]
        local row = self["row" .. slot]
        row:setVisible(vehicle ~= nil)
        self["rowSelection" .. slot]:setVisible(vehicle ~= nil and index == self.selectedIndex)
        if vehicle ~= nil then
            setText(self["rowName" .. slot], vehicle.name)
            local location = vehicle.distance ~= nil and (tostring(vehicle.distance) .. " m") or ""
            setText(self["rowInfo" .. slot], location)
            local summary = self:vehicleSummary(vehicle)
            setText(self["rowCapacity" .. slot], tostring(math.floor(vehicle.capacity)) .. " L")
            setText(self["rowProducts" .. slot], summary)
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
    self.page = self.page - 1; self:renderRows()
end
function SmartAutoFillScreen:onNext()
    self.page = self.page + 1; self:renderRows()
end
function SmartAutoFillScreen:selectSlot(slot)
    local index = (self.page - 1) * ROWS_PER_PAGE + slot
    if self.vehicles[index] == nil or index == self.selectedIndex then return end
    self.selectedIndex, self.unitPosition, self.targetDirty = index, 1, false
    self:renderRows(); self:renderSelected()
    self:setMessage(self:text("hint"))
end
for i = 1, ROWS_PER_PAGE do
    local slot = i
    SmartAutoFillScreen["onRow" .. i] = function(self) self:selectSlot(slot) end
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
    self:buildTargetSelector(); self:renderRows(); self:setMessage(self:text("applied")); return true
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
    self:renderRows(); self:setMessage(self:text("defaultApplied")); return true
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
-- Il gioco può ricreare InGameMenu al cambio partita. Registriamo una
-- pagina per istanza e lasciamo al menu il controllo di ESC e del focus.
function SmartAutoFillScreenManager:registerPage(menu)
    -- Il prefisso e' fisso: g_currentModName non e' garantito durante update.
    -- Risolviamo l'icona prima di cambiare il menu del gioco.
    if g_overlayManager:getSliceInfoById(ICON_SLICE) == nil then
        g_overlayManager:addTextureConfigFile(self.modDirectory .. "gui/tabIcon.xml", ICON_ATLAS)
    end
    local icon = g_overlayManager:getSliceInfoById(ICON_SLICE)
    if icon == nil then
        error("icona scheda Smart AutoFill non disponibile")
    end

    local controller = SmartAutoFillScreen.new()
    local root = g_gui:loadGui(self.modDirectory .. GUI_FILE, NAME, controller, true)
    if root == nil then return false end

    local function isEnabled()
        return self.active and self.menu == menu and SmartAutoFillMenu:isSinglePlayer()
    end
    local paging = menu.pagingElement
    local ok, reason = pcall(function()
        menu:registerPage(controller, nil, isEnabled)
        menu:addPageTab(controller, icon.filename, icon.uvs, ICON_SLICE)
        -- Il controller riceve onFrameOpen/onFrameClose quando si cambia scheda.
        paging:addElement(controller)
        local page = paging:getPageById(paging:getPageIdByElement(controller))
        page.title = TITLE
        paging:updateAbsolutePosition()
        self.menu, self.controller = menu, controller
        menu:updatePages()
    end)
    if not ok then
        -- Annulla anche una registrazione parziale prima del prossimo ESC.
        self.menu, self.controller = nil, nil
        menu:unregisterPage(SmartAutoFillScreen)
        if controller.parent == paging then
            paging:removeElement(controller)
        end
        menu:updatePages()
        error(reason, 0)
    end
    print(string.format("[SmartAutoFill Menu] Scheda %s v%s registrata.", TITLE, SmartAutoFill.VERSION))
    return true
end
function SmartAutoFillScreenManager:ensurePage()
    if not self.active or not SmartAutoFillMenu:isSinglePlayer() then return false end
    local menu = g_inGameMenu
    if menu == nil or g_gui == nil or menu.pagingElement == nil then return false end
    if self.menu == menu then return self.controller ~= nil end
    if self.failedMenu == menu then return false end
    local ok, registered = pcall(self.registerPage, self, menu)
    if ok and registered then return true end
    self.menu, self.controller, self.failedMenu = nil, nil, menu
    SmartAutoFillMenu:reportError(ok and "scheda Smart AutoFill non caricata" or registered)
    return false
end
function SmartAutoFillScreenManager:open()
    if not SmartAutoFillMenu:isReadyToOpen() or not self:ensurePage() then return false end
    g_gui:showGui("InGameMenu")
    self.menu:goToPage(self.controller)
    -- Il menu ESC e' gia' attivo anche se l'animazione di apertura e' in corso.
    return true
end
function SmartAutoFillScreenManager:loadMap()
    self.active = true
end
function SmartAutoFillScreenManager:update()
    -- Al primo aggiornamento le GUI del gioco sono disponibili.
    self:ensurePage()
end
function SmartAutoFillScreenManager:deleteMap()
    self.active = false
    if self.controller ~= nil then
        self.controller.isOpen = false
        self.controller:clearFleet()
    end
end
addModEventListener(SmartAutoFillScreenManager)
