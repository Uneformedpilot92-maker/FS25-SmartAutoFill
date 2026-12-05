-- Indicatore discreto: una riga sopra il tachimetro nativo, solo durante
-- l'attesa. Legge il timer esistente, senza avanzarlo, azzerarlo o riarmarlo.
SmartAutoFillCountdown = {active = false, failed = false, hookInstalled = false}
local Indicator = SmartAutoFillCountdown
local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
function Indicator:getSummary()
    local guard, mod = SmartAutoFillUnloadGuard, SmartAutoFill
    if not self.active or self.failed or guard == nil or not guard.active or mod == nil
        or not mod.enabled or mod.runtimeError then return 0, 0, false end
    local maximum, count, unloading = 0, 0, false
    for object, units in pairs(guard.units) do
        if SmartAutoFillFleet:isOwnedTransport(object) then
            for index in pairs(units) do
                local fillType = mod:getSelection(object, index)
                if fillType ~= nil and mod:canConfigureUnit(object, index)
                    and mod:unitSupportsProduct(object, index, fillType) then
                    local seconds = guard:remainingSeconds(object, index)
                    if seconds > 0 then
                        count = count + 1
                        maximum = math.max(maximum, seconds)
                        unloading = unloading or guard:isDischarging(object, index)
                    end
                end
            end
        end
    end
    -- Più pause indipendenti: max indica quando termina l'ultima attesa.
    -- Non associamo il timer di un container a terra alla motrice controllata.
    return maximum, count, unloading
end
function Indicator:formatCaption(seconds, count, unloading)
    local english = g_languageShort == "en"
    local label
    if unloading then label = english and "AutoFill: unloading" or "AutoFill: scarico"
    elseif count > 1 then label = "AutoFill max " .. tostring(seconds) .. " s"
    else label = "AutoFill " .. tostring(seconds) .. " s" end
    if count > 1 then label = label .. " (" .. tostring(count) .. ")" end
    return label
end
function Indicator:draw(display)
    if not self.active or self.failed or display == nil or display.vehicle == nil
        or display.isVehicleDrawSafe ~= true then return end
    if type(display.getVisible) == "function" and not display:getVisible() then return end
    if g_gui ~= nil and type(g_gui.getIsGuiVisible) == "function" and g_gui:getIsGuiVisible() then return end
    if g_gui ~= nil and type(g_gui.getIsDialogVisible) == "function" and g_gui:getIsDialogVisible() then return end
    local seconds, count, unloading = self:getSummary()
    if count == 0 then return end
    local background = display.speedBg
    if background == nil or type(display.getPosition) ~= "function"
        or not finite(background.y) or not finite(background.height) then return end
    local x = display:getPosition()
    if not finite(x) then return end
    local size, gap = 16 / 1080, 5 / 1080
    if type(display.scalePixelValuesToScreenVector) == "function" then
        local _, scaledSize = display:scalePixelValuesToScreenVector(0, 16)
        local _, scaledGap = display:scalePixelValuesToScreenVector(0, 5)
        if finite(scaledSize) and scaledSize > 0 then size = scaledSize end
        if finite(scaledGap) and scaledGap >= 0 then gap = scaledGap end
    end
    size = math.max(0.01, math.min(size, 0.024))
    x = math.max(0.1, math.min(x, 0.99))
    local y = math.max(0.02, math.min(background.y + background.height + gap, 0.97 - size))
    local caption = self:formatCaption(seconds, count, unloading)
    local pixelX = 1 / math.max(1, g_screenWidth or 1920)
    local pixelY = 1 / math.max(1, g_screenHeight or 1080)
    -- Ombra di un pixel, nessun riquadro o animazione. Il punto di ancoraggio
    -- segue il tachimetro nativo e quindi la scala HUD impostata dal giocatore.
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextBold(false)
    setTextColor(0, 0, 0, 0.55)
    renderText(x + pixelX, y - pixelY, size, caption)
    setTextColor(1, 1, 1, 0.85)
    renderText(x, y, size, caption)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(1, 1, 1, 1)
end
function Indicator:loadMap() self.active, self.failed = true, false end
function Indicator:deleteMap() self.active, self.failed = false, false end
if SpeedMeterDisplay ~= nil and type(SpeedMeterDisplay.draw) == "function"
    and Utils ~= nil and type(Utils.appendedFunction) == "function" then
    SpeedMeterDisplay.draw = Utils.appendedFunction(SpeedMeterDisplay.draw, function(display)
        local ok, reason = pcall(Indicator.draw, Indicator, display)
        if not ok and not Indicator.failed then
            Indicator.failed = true
            -- Un errore grafico non disattiva il caricamento e i suoi timer.
            if type(setTextAlignment) == "function" and RenderText ~= nil then setTextAlignment(RenderText.ALIGN_LEFT) end
            if type(setTextColor) == "function" then setTextColor(1, 1, 1, 1) end
            print("[SmartAutoFill HUD] Indicatore disattivato: " .. tostring(reason))
        end
    end)
    Indicator.hookInstalled = true
else
    print("[SmartAutoFill HUD] Tachimetro nativo non disponibile: indicatore non installato.")
end
addModEventListener(Indicator)
