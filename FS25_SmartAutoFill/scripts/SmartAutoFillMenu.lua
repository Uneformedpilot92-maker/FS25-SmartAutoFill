-- Smart AutoFill: menu nativo FS25. La logica dei litri resta nel modulo base.
-- API: OptionDialog.show(callback, title, text, options).
-- I due dialoghi sono aperti in frame distinti: OptionDialog e' riutilizzato
-- dal gioco e non va riaperto mentre la callback precedente lo sta chiudendo.

SmartAutoFillMenu = {
    active = false,
    session = 0,
    pendingMenu = nil,
    dialogOpen = false,
    actionEvents = {},
    modName = g_currentModName,
    lastError = nil
}

local PREFIX = "[SmartAutoFill Menu] "
local FALLBACK = {
    title = "Smart AutoFill", status = "Stato", enabled = "ATTIVO", disabled = "FERMO",
    product = "Predefinito", none = "Nessuno", choose = "Prodotto predefinito...",
    targets = "Prodotto per mezzo / compartimento", assignments = "Scelte specifiche",
    onlyAssignments = "Usa solo assegnazioni per mezzo", targetTitle = "Scegli mezzo / compartimento",
    targetHint = "La scelta specifica prevale sul prodotto predefinito.",
    targetProductHint = "La scelta vale soltanto per questo compartimento e attiva l'autofill.",
    targetChoose = "Scegli il prodotto per questa unita", useDefault = "Usa prodotto predefinito",
    otherTargets = "Altri mezzi", mainMenu = "Menu principale", unit = "Compartimento",
    noTargets = "Nessun compartimento compatibile della tua fattoria disponibile.",
    targetGone = "Il mezzo non e' piu disponibile.", specific = "Scelta specifica", fromDefault = "Scelta predefinita",
    assignmentFailed = "Impossibile assegnare il prodotto: verifica il mezzo e la compatibilita.",
    start = "Attiva / riavvia tutti", stop = "Disattiva tutti",
    productTitle = "Smart AutoFill - Sfusi e liquidi",
    productHint = "Cambia solo il prodotto predefinito. Le scelte specifiche restano invariate.",
    mainHint = "Le assegnazioni per mezzo prevalgono sul prodotto predefinito.",
    selected = "selezionato", noProducts = "Nessun prodotto sfuso o liquido disponibile.",
    pause = "Ripartenza dopo scarico: 60 secondi", pausedUnits = "Unita in pausa", seconds = "s",
    close = "Chiudi", error = "Automatismo non disponibile. Ricarica la partita e consulta il registro.",
    consoleHint = "Chiudi la console per aprire il menu.",
    notAvailable = "Menu non disponibile in questo momento."
}

local function text(key)
    local id = "saf_ui_" .. key
    if g_i18n ~= nil and type(g_i18n.getText) == "function" then
        local has = type(g_i18n.hasText) ~= "function" or g_i18n:hasText(id, SmartAutoFillMenu.modName)
        if has then
            local value = g_i18n:getText(id, SmartAutoFillMenu.modName)
            if type(value) == "string" and value ~= "" and value ~= id then return value end
        end
    end
    return FALLBACK[key] or key
end

local function isMultiplayer()
    local m = g_currentMission
    return m ~= nil and ((m.missionDynamicInfo ~= nil and m.missionDynamicInfo.isMultiplayer == true)
        or (m.missionInfo ~= nil and m.missionInfo.isMultiplayer == true))
end

function SmartAutoFillMenu:reportError(reason)
    reason = tostring(reason)
    if self.lastError ~= reason then
        self.lastError = reason
        print(PREFIX .. "Menu: " .. reason .. ". I comandi console restano disponibili.")
    end
end

function SmartAutoFillMenu:isSinglePlayer()
    return g_currentMission ~= nil and not isMultiplayer()
end

function SmartAutoFillMenu:isReadyToOpen()
    if not self.active or SmartAutoFill == nil or not self:isSinglePlayer() then return false end
    if g_gui == nil then return false end
    if type(g_gui.getIsGuiVisible) == "function" and g_gui:getIsGuiVisible() then return false end
    if type(g_gui.getIsDialogVisible) == "function" and g_gui:getIsDialogVisible() then return false end
    if type(g_currentMission.getAllowsGuiDisplay) == "function"
        and not g_currentMission:getAllowsGuiDisplay() then return false end
    local input = g_localPlayer and g_localPlayer.inputComponent
    if input ~= nil and input.locked == true then return false end
    return not self.dialogOpen
end

function SmartAutoFillMenu:currentProductTitle()
    local mod = SmartAutoFill
    if mod == nil or mod.preferredFillType == nil then return text("none") end
    local manager = g_fillTypeManager
    if manager ~= nil and type(manager.getFillTypeTitleByIndex) == "function" then
        local title = manager:getFillTypeTitleByIndex(mod.preferredFillType)
        if type(title) == "string" and title ~= "" then return title end
    end
    return mod.preferredName or text("none")
end

-- Le categorie includono anche liquidi aggiunti dalle mod. I nomi espliciti
-- coprono liquidi standard che non appartengono a una categoria universale.
local LIQUID_NAMES = {
    MILK = true, BUFFALOMILK = true, GOATMILK = true, WATER = true,
    LIQUIDMANURE = true, DIGESTATE = true, LIQUIDFERTILIZER = true,
    HERBICIDE = true, DIESEL = true, DEF = true, SILAGE_ADDITIVE = true
}
local LIQUID_CATEGORIES = {"LIQUIDFOOD", "SLURRYTANK"}
local function selectableProduct(manager, index, name)
    if manager:getIsFillTypeInCategory(index, "BULK") or LIQUID_NAMES[name] then return true end
    for _, category in ipairs(LIQUID_CATEGORIES) do
        if manager:getIsFillTypeInCategory(index, category) then return true end
    end
    return false
end

function SmartAutoFillMenu:buildProducts(target)
    local manager = g_fillTypeManager
    local products, seen = {}, {}
    if manager == nil or type(manager.getFillTypes) ~= "function"
        or type(manager.getIsFillTypeInCategory) ~= "function" then return products end
    for key, descriptor in pairs(manager:getFillTypes() or {}) do
        if type(descriptor) == "table" then
            local index = descriptor.index or key
            local name = descriptor.name
            if type(index) == "number" and index > 0 and not seen[index]
                and (FillType == nil or index ~= FillType.UNKNOWN)
                and type(name) == "string" and name ~= "" and name ~= "UNKNOWN"
                and selectableProduct(manager, index, name)
                and (target == nil or (SmartAutoFill:canConfigureUnit(target.object, target.unitIndex)
                    and SmartAutoFill:unitSupportsProduct(target.object, target.unitIndex, index))) then
                local title = descriptor.title
                if type(manager.getFillTypeTitleByIndex) == "function" then
                    title = manager:getFillTypeTitleByIndex(index) or title
                end
                if type(title) ~= "string" or title == "" then title = name end
                products[#products + 1] = {index = index, name = name, title = title}
                seen[index] = true
            end
        end
    end
    table.sort(products, function(a, b)
        local left, right = string.lower(a.title), string.lower(b.title)
        if left == right then return a.name < b.name end
        return left < right
    end)
    return products
end

-- Un errore della GUI viene riportato senza disattivare il caricamento base.
function SmartAutoFillMenu:showOptions(title, body, options, onChoice)
    if not self:isReadyToOpen() then return false end
    if OptionDialog == nil or type(OptionDialog.show) ~= "function" then
        self:reportError("OptionDialog.show assente")
        return false
    end
    local session = self.session
    self.dialogOpen = true
    local ok, reason = pcall(OptionDialog.show, function(index)
        if not self.active or session ~= self.session then return end
        self.dialogOpen = false
        -- Annullamento: FS25 puo' passare nil, 0 oppure un valore negativo.
        if type(index) ~= "number" or index % 1 ~= 0 or options[index] == nil then return end
        local applied, errorReason = pcall(onChoice, index)
        if not applied then self:reportError(errorReason) end
    end, title, body, options)
    if not ok then
        self.dialogOpen = false
        self:reportError(reason)
        return false
    end
    return true
end

function SmartAutoFillMenu:openMenu()
    if SmartAutoFillScreenManager ~= nil and self:isReadyToOpen() then
        local ok, opened = pcall(SmartAutoFillScreenManager.open, SmartAutoFillScreenManager)
        if ok and opened then return true end
        if not ok then self:reportError(opened) end
    end
    local mod = SmartAutoFill
    if mod == nil then return false end
    if mod.runtimeError then
        return self:showOptions(text("title"), text("error"), {text("close")}, function() end)
    end
    self.selectedTarget = nil
    local state = mod.enabled and text("enabled") or text("disabled")
    local body = text("status") .. ": " .. state .. "\n" .. text("product") .. ": "
        .. self:currentProductTitle()
    if type(mod.countAssignments) == "function" then body = body .. " | " .. text("assignments") .. ": " .. tostring(mod:countAssignments()) end
    body = body .. "\n" .. text("pause")
    if type(mod.getPauseSummary) == "function" then
        local count, remaining = mod:getPauseSummary()
        if count > 0 then body = body .. "\n" .. text("pausedUnits") .. ": " .. tostring(count)
            .. " (" .. tostring(remaining) .. " " .. text("seconds") .. ")" end
    end
    body = body .. "\n\n" .. text("mainHint")
    return self:showOptions(text("title"), body,
        {text("choose"), text("start"), text("stop"), text("targets"), text("onlyAssignments")}, function(index)
            if index == 1 then
                self.pendingMenu = "products"
            elseif index == 2 then
                local hasSelection = type(mod.hasSelection) == "function" and mod:hasSelection() or mod.preferredFillType ~= nil
                if not hasSelection then
                    self.pendingMenu = "products"
                else
                    print(mod:consoleOn())
                    self.pendingMenu = "main"
                end
            elseif index == 3 then
                print(mod:consoleOff())
                self.pendingMenu = "main"
            elseif index == 4 then
                self.pendingMenu = "targets"
            elseif index == 5 then
                mod:clearDefaultProduct()
                self.pendingMenu = "main"
            end
        end)
end

local function objectTitle(object)
    if type(object.getName) == "function" then
        local ok, name = pcall(object.getName, object)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "Veicolo"
end

local function selectedTitle(fillType, name)
    if fillType == nil then return text("none") end
    if g_fillTypeManager ~= nil and type(g_fillTypeManager.getFillTypeTitleByIndex) == "function" then
        return g_fillTypeManager:getFillTypeTitleByIndex(fillType) or name or text("none")
    end
    return name or text("none")
end

function SmartAutoFillMenu:isTargetAvailable(target)
    return type(target) == "table" and SmartAutoFillFleet:isUnitListed(target.object, target.unitIndex)
end

-- L'elenco viene costruito soltanto aprendo il menu, non a ogni frame.
-- VehicleSystem contiene anche rimorchi sganciati e container a terra.
function SmartAutoFillMenu:buildTargets()
    local objects, seenObjects, targets = {}, {}, {}
    local mission = g_currentMission
    local function add(object)
        if object ~= nil and not seenObjects[object] then
            seenObjects[object] = true
            objects[#objects + 1] = object
        end
    end
    for _, object in pairs(mission and mission.vehicleSystem and mission.vehicleSystem.vehicles or {}) do add(object) end
    for trigger in pairs(SmartAutoFill.triggers or {}) do
        for _, entry in pairs(trigger.fillableObjects or {}) do
            if type(entry) == "table" then add(entry.object) end
        end
    end
    for order, object in ipairs(objects) do
        if SmartAutoFillFleet:isOwnedTransport(object) and type(object.getFillUnits) == "function" then
            for key, data in pairs(object:getFillUnits() or {}) do
                local index = type(data) == "table" and (data.fillUnitIndex or key) or key
                if SmartAutoFill:canConfigureUnit(object, index) then
                    local capacity = type(object.getFillUnitCapacity) == "function" and object:getFillUnitCapacity(index)
                        or (type(data) == "table" and data.capacity)
                    local exactNode = type(object.getFillUnitExactFillRootNode) == "function" and object:getFillUnitExactFillRootNode(index)
                    local known = false
                    for trigger in pairs(SmartAutoFill.triggers or {}) do
                        if SmartAutoFill.isInTrigger(trigger, object, index) then known = true; break end
                    end
                    local target = {object = object, unitIndex = index, name = objectTitle(object), order = order}
                    if type(capacity) == "number" and capacity == capacity and capacity > 0 and capacity < math.huge
                        and ((exactNode ~= nil and exactNode ~= false and exactNode ~= 0) or known)
                        and #self:buildProducts(target) > 0 then
                        target.capacity = capacity
                        if exactNode ~= nil and exactNode ~= false and exactNode ~= 0 and type(getWorldTranslation) == "function"
                            and g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function"
                            and (type(entityExists) ~= "function" or entityExists(exactNode)) then
                            local ok, x, _, z = pcall(getWorldTranslation, exactNode)
                            local px, _, pz = g_localPlayer:getPosition()
                            if ok and type(x) == "number" and type(z) == "number" and type(px) == "number" and type(pz) == "number" then
                                target.distance = math.floor(math.sqrt((x-px)^2 + (z-pz)^2))
                            end
                        end
                        targets[#targets + 1] = target
                    end
                end
            end
        end
    end
    table.sort(targets, function(a, b)
        if a.distance ~= nil and b.distance ~= nil and a.distance ~= b.distance then return a.distance < b.distance end
        if a.distance ~= nil and b.distance == nil then return true end
        if b.distance ~= nil and a.distance == nil then return false end
        if a.name ~= b.name then return string.lower(a.name) < string.lower(b.name) end
        if a.unitIndex ~= b.unitIndex then return a.unitIndex < b.unitIndex end
        return a.order < b.order
    end)
    return targets
end

function SmartAutoFillMenu:openTargetsMenu()
    if not self:isReadyToOpen() then return false end
    local targets, options = self:buildTargets(), {}
    if #targets == 0 then
        return self:showOptions(text("targetTitle"), text("noTargets"), {text("close")}, function() self.pendingMenu = "main" end)
    end
    for i, target in ipairs(targets) do
        local fillType, name = SmartAutoFill:getSelection(target.object, target.unitIndex)
        options[i] = tostring(i) .. ". " .. target.name .. " - " .. text("unit") .. " " .. tostring(target.unitIndex)
            .. " - " .. tostring(math.floor(target.capacity)) .. " L - " .. selectedTitle(fillType, name)
        if target.distance ~= nil then options[i] = options[i] .. " (" .. tostring(target.distance) .. " m)" end
    end
    return self:showOptions(text("targetTitle"), text("targetHint"), options, function(index)
        self.selectedTarget = targets[index]
        self.pendingMenu = "targetOptions"
    end)
end

function SmartAutoFillMenu:openTargetMenu()
    local target = self.selectedTarget
    if not self:isTargetAvailable(target) then
        return self:showOptions(text("targetTitle"), text("targetGone"), {text("close")}, function() self.pendingMenu = "targets" end)
    end
    local fillType, name = SmartAutoFill:getSelection(target.object, target.unitIndex)
    local assigned = SmartAutoFill:getAssignment(target.object, target.unitIndex) ~= nil
    local title = target.name .. " - " .. text("unit") .. " " .. tostring(target.unitIndex)
    local body = (assigned and text("specific") or text("fromDefault")) .. ": " .. selectedTitle(fillType, name)
        .. "\n\n" .. text("targetHint")
    return self:showOptions(title, body,
        {text("targetChoose"), text("useDefault"), text("otherTargets"), text("mainMenu")}, function(index)
            if index == 1 then self.pendingMenu = "targetProducts"
            elseif index == 2 then
                if SmartAutoFill:clearAssignment(target.object, target.unitIndex) then self.pendingMenu = "targetOptions"
                else self.pendingMenu = "notice" end
            elseif index == 3 then self.pendingMenu = "targets"
            elseif index == 4 then self.pendingMenu = "main" end
        end)
end

function SmartAutoFillMenu:openAssignmentNotice()
    return self:showOptions(text("title"), text("assignmentFailed"), {text("close")}, function() self.pendingMenu = "targets" end)
end

function SmartAutoFillMenu:openProductMenu(target)
    if not self:isReadyToOpen() then return false end
    if target ~= nil and not self:isTargetAvailable(target) then return self:openTargetMenu() end
    local products = self:buildProducts(target)
    if #products == 0 then
        return self:showOptions(text("productTitle"), text("noProducts"), {text("close")}, function()
            self.pendingMenu = "main"
        end)
    end
    local options = {}
    for i, product in ipairs(products) do
        options[i] = product.title
        local selected = target ~= nil and SmartAutoFill:getSelection(target.object, target.unitIndex) or SmartAutoFill.preferredFillType
        if selected == product.index then
            options[i] = options[i] .. " (" .. text("selected") .. ")"
        end
    end
    local title = target ~= nil and (target.name .. " - " .. text("unit") .. " " .. tostring(target.unitIndex)) or text("productTitle")
    local hint = target ~= nil and text("targetProductHint") or text("productHint")
    return self:showOptions(title, hint, options, function(index)
        -- Manteniamo la mappa indici->nomi catturata all'apertura. Una mod che
        -- cambia il catalogo non deve far selezionare un altro prodotto.
        local product = products[index]
        if target ~= nil then
            self.selectedTarget = target
            if SmartAutoFill:setAssignment(target.object, target.unitIndex, product.name) then self.pendingMenu = "targetOptions"
            else self.pendingMenu = "notice" end
        else
            print(SmartAutoFill:consoleType(product.name))
            self.pendingMenu = "main"
        end
    end)
end

function SmartAutoFillMenu:onAction(actionName, inputValue)
    if InputAction ~= nil and actionName ~= InputAction.SAF_OPEN_MENU then return end
    if type(inputValue) == "number" and inputValue <= 0 then return end
    if self.pendingMenu ~= nil or not self:isReadyToOpen() then return end
    local ok, reason = pcall(self.openMenu, self)
    if not ok then self:reportError(reason) end
end

function SmartAutoFillMenu:consoleMenu()
    if not self.active or isMultiplayer() then return PREFIX .. text("notAvailable") end
    self.pendingMenu = "main"
    return PREFIX .. text("consoleHint")
end

function SmartAutoFillMenu:update(dt)
    if not self.active or self.pendingMenu == nil or not self:isReadyToOpen() then return end
    local pending = self.pendingMenu
    self.pendingMenu = nil
    local method = self.openMenu
    if pending == "products" then method = self.openProductMenu
    elseif pending == "targets" then method = self.openTargetsMenu
    elseif pending == "targetOptions" then method = self.openTargetMenu
    elseif pending == "targetProducts" then method = function() return self:openProductMenu(self.selectedTarget) end
    elseif pending == "notice" then method = self.openAssignmentNotice end
    local ok, reason = pcall(method, self)
    if not ok then self:reportError(reason) end
end

-- Punto nativo richiamato sia a piedi sia nel veicolo. Il target e' soltanto
-- questo menu: rimuovere una nostra vecchia azione non tocca le altre mod.
function SmartAutoFillMenu:registerInput(component, contextName)
    if component == nil or component.player == nil or component.player.isOwner ~= true or isMultiplayer() then return end
    if g_inputBinding == nil or InputAction == nil or InputAction.SAF_OPEN_MENU == nil then return end
    local binding = g_inputBinding
    local previous = binding:getContextName()
    local context = contextName or previous
    if context == nil then return end
    local changed = context ~= previous
    local ok, reason = pcall(function()
        if changed then binding:beginActionEventsModification(context) end
        local oldId = self.actionEvents[context]
        if oldId ~= nil and type(binding.removeActionEvent) == "function" then binding:removeActionEvent(oldId) end
        self.actionEvents[context] = nil
        local success, id = binding:registerActionEvent(InputAction.SAF_OPEN_MENU, self,
            self.onAction, false, true, false, true)
        if success == false or id == nil then return end
        self.actionEvents[context] = id
        if type(binding.setActionEventText) == "function" then
            local label = "Apri menu Smart AutoFill"
            if g_i18n ~= nil and type(g_i18n.getText) == "function" then
                label = g_i18n:getText("input_SAF_OPEN_MENU", self.modName)
            end
            binding:setActionEventText(id, label)
        end
        if type(binding.setActionEventTextVisibility) == "function" then binding:setActionEventTextVisibility(id, true) end
    end)
    -- Siamo dentro il registrar nativo: ripristiniamo il contesto esterno,
    -- senza terminare la sua transazione con endActionEventsModification.
    if changed then
        local restored, restoreReason = pcall(binding.beginActionEventsModification, binding, previous)
        if not restored then self:reportError(restoreReason) end
    end
    if not ok then self:reportError(reason) end
end

function SmartAutoFillMenu:loadMap()
    self.active = true
    self.session = self.session + 1
    self.pendingMenu, self.dialogOpen, self.lastError, self.selectedTarget = nil, false, nil, nil
    -- Le azioni possono essere registrate prima del loadMap di questo listener:
    -- conserviamo gli ID. L'hook e' installato prima che venga creato il player.
    addConsoleCommand("safMenu", "Apri il menu Smart AutoFill", "consoleMenu", self)
    print(PREFIX .. "Menu: Ctrl sinistro + Alt sinistro + F; comando modificabile nelle impostazioni.")
end

function SmartAutoFillMenu:deleteMap()
    self.active = false
    self.session = self.session + 1
    self.pendingMenu, self.dialogOpen, self.selectedTarget = nil, false, nil
    removeConsoleCommand("safMenu")
    if g_inputBinding ~= nil and type(g_inputBinding.removeActionEvent) == "function" then
        for _, id in pairs(self.actionEvents) do pcall(g_inputBinding.removeActionEvent, g_inputBinding, id) end
    end
    self.actionEvents = {}
end

if PlayerInputComponent ~= nil and type(PlayerInputComponent.registerGlobalPlayerActionEvents) == "function"
    and Utils ~= nil and type(Utils.appendedFunction) == "function" then
    PlayerInputComponent.registerGlobalPlayerActionEvents = Utils.appendedFunction(
        PlayerInputComponent.registerGlobalPlayerActionEvents, function(component, contextName)
            SmartAutoFillMenu:registerInput(component, contextName)
        end)
else
    SmartAutoFillMenu:reportError("hook globale dei comandi non disponibile; usare safMenu")
end

addModEventListener(SmartAutoFillMenu)
