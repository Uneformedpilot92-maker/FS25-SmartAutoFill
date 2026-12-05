-- Test comportamentali con un piccolo motore FS25 simulato.
-- Questi controlli NON certificano collisioni I3D, grafica o altre mod reali.
-- Il finto motore conserva i litri: il test verifica chi avvia il caricamento,
-- chi lo arresta e se un cambio di condizioni blocca il trasferimento in tempo.

local total, passed = 0, 0
local function eq(actual, expected, label)
    if actual ~= expected then
        error((label or "valore") .. ": atteso " .. tostring(expected)
            .. ", ottenuto " .. tostring(actual), 2)
    end
end
local function truth(value, label)
    if not value then error(label or "condizione falsa", 2) end
end
local function check(name, body)
    total = total + 1
    local ok, reason = pcall(body)
    if ok then
        passed = passed + 1
        print("OK " .. total .. " - " .. name)
    else
        print("FAIL " .. total .. " - " .. name .. ": " .. tostring(reason))
    end
end

FillType = {UNKNOWN=0, WHEAT=1, BARLEY=2, MAIZE=3, MILK=4, LIQUIDMANURE=5}
ToolType = {TRIGGER=7}
Dischargeable = {DISCHARGE_STATE_OFF=0, DISCHARGE_STATE_OBJECT=1}
FillUnit = {addFillUnitFillLevel=function(self, farm, index, delta, fillType)
    local unit=self.units[index]
    local old=unit.level
    unit.level=math.max(0,math.min(unit.capacity,unit.level+delta))
    return unit.level-old
end}
LoadingStation = {name="LoadingStation"}
BuyingStation = {name="BuyingStation"}
Utils = {appendedFunction=function(before, after)
    return function(...)
        local result = before(...)
        after(...)
        return result
    end
end}
local consoleCommands = {}
addConsoleCommand = function(name, description, callback, listener)
    consoleCommands[name] = {callback=callback,listener=listener}
end
removeConsoleCommand = function(name) consoleCommands[name] = nil end
addModEventListener = function(listener) installedListener=listener end
g_fillTypeManager = {getFillTypeIndexByName=function(_, name)
    return FillType[name]
end}
g_localPlayer = {getCurrentVehicle=function()
    error("L'automatismo non deve dipendere dal veicolo controllato")
end}

-- Queste sono le tre funzioni GIANTS che la mod estende.
LoadTrigger = {
    update=function(self, dt)
        self.engineUpdates=self.engineUpdates+1
        if self.failNative then error("errore nativo di prova") end
        if self.isServer and self.isLoading then
            local delta=self.source:addFillLevelToFillableObject(
                self.currentFillableObject,self.fillUnitIndex,self.selectedFillType,
                self.fillLitersPerMS*dt,self.dischargeInfo,ToolType.TRIGGER)
            if delta == nil or math.abs(delta)<0.0001 then self:setIsLoading(false) end
        end
    end,
    loadTriggerCallback=function(self, triggerId, otherId, onEnter, onLeave)
        if onEnter then
            self.fillableObjects[otherId]=self.callbackEntries[otherId]
        elseif onLeave then
            local previous=self.fillableObjects[otherId]
            self.fillableObjects[otherId]=nil
            -- La logica GIANTS puo' fermare l'oggetto quando esce un singolo
            -- nodo, anche se un secondo nodo della stessa fill unit resta.
            if previous and self.currentFillableObject==previous.object and self.isLoading then
                self:setIsLoading(false)
            end
        end
    end,
    delete=function(self) self.deleted=true end
}

dofile("FS25_SmartAutoFill/scripts/SmartAutoFillUnloadGuard.lua")
dofile("FS25_SmartAutoFill/scripts/SmartAutoFill.lua")

local function newObject(options)
    options=options or {}
    local object={
        units={}, isServer=true, farmId=options.farmId or 1, allows=options.allows~=false,
        acceptsTool=options.acceptsTool~=false, modName=options.modName,
        detached=options.detached~=false, name=options.name or "rimorchio"
    }
    object.units[1]={capacity=options.capacity or 10000,level=options.level or 0,
        fillType=options.fillType or FillType.UNKNOWN}
    function object:getRootVehicle()
        error("La selezione del rimorchio non deve interrogare la motrice")
    end
    function object:getFillUnitExists(index) return self.units[index] ~= nil end
    function object:getFillUnitSupportsFillType(index, fillType)
        local supported=self.supportedTypes or {[1]=true,[2]=true}
        return self.units[index] ~= nil and supported[fillType]==true
    end
    function object:getFillUnitSupportedFillTypes(index)
        return self.units[index] and (self.supportedTypes or {[1]=true,[2]=true}) or nil
    end
    object.addFillUnitFillLevel=FillUnit.addFillUnitFillLevel
    function object:getDischargeState() return self.dischargeState or 0 end
    function object:getCurrentDischargeNode() return {fillUnitIndex=self.dischargeUnit or 1} end
    function object:getOwnerFarmId() return self.farmId end
    function object:getName() return self.name end
    function object:getFillUnitAllowsFillType(index, fillType)
        return self.allows and self.units[index]~=nil and (fillType==1 or fillType==2)
    end
    function object:getFillUnitSupportsToolType(index, tool)
        return self.acceptsTool and self.units[index]~=nil and tool==ToolType.TRIGGER
    end
    function object:getFillUnitFreeCapacity(index)
        local unit=self.units[index]
        return unit and math.max(0,unit.capacity-unit.level) or 0
    end
    function object:getFillUnitFillType(index) return self.units[index].fillType end
    function object:getFillUnitFillLevel(index) return self.units[index].level end
    return object
end

local function newSource(options)
    options=options or {}
    local source={stock={[1]=options.stock or 10000,[2]=options.barley or 10000},
        allowedFarm=options.allowedFarm~=false,supported=options.supported~=false,
        isBuying=options.isBuying==true,isLoadingStation=options.isLoadingStation~=false,
        transferCalls=0,transferred=0,zeroTransfer=options.zeroTransfer==true,farmsAsked={}}
    function source:isa(class)
        if class==BuyingStation then return self.isBuying end
        if class==LoadingStation then return self.isLoadingStation end
        return false
    end
    function source:getSupportedFillTypes() return {[1]=self.supported,[2]=true} end
    function source:getAllFillLevels(farmId)
        self.farmsAsked[#self.farmsAsked+1]=farmId
        return self.stock
    end
    function source:getIsFillAllowedToFarm(farmId)
        self.permissionFarm=farmId
        return self.allowedFarm
    end
    function source:addFillLevelToFillableObject(target,index,fillType,requested)
        self.transferCalls=self.transferCalls+1
        if self.zeroTransfer then return 0 end
        local unit=target.units[index]
        local amount=math.max(0,math.min(requested,self.stock[fillType] or 0,
            unit.capacity-unit.level))
        self.stock[fillType]=(self.stock[fillType] or 0)-amount
        unit.level=unit.level+amount
        if amount>0 then unit.fillType=fillType end
        self.transferred=self.transferred+amount
        return amount
    end
    return source
end

local function newTrigger(options)
    options=options or {}
    local object=options.object or newObject(options)
    local source=options.source or newSource(options)
    local trigger={isServer=options.isServer~=false,isClient=true,source=source,
        fillableObjects={},callbackEntries={},fillTypes=options.fillTypes,
        hasInfiniteCapacity=options.infinite==true,isLoading=false,
        engineUpdates=0,started=0,stopped=0,wakes=0,fillLitersPerMS=1,
        requiresActiveVehicle=true,activationQueries=0}
    function trigger:getAllowsActivation()
        self.activationQueries=self.activationQueries+1
        return false -- Rappresenta proprio il caso rimorchio senza motrice.
    end
    function trigger:farmIdForFillableObject(target) return target:getOwnerFarmId() end
    function trigger:raiseActive() self.wakes=self.wakes+1 end
    function trigger:setIsLoading(state,target,index,fillType)
        if state then
            self.started=self.started+1
            self.isLoading=true
            self.currentFillableObject=target
            self.fillUnitIndex=index
            self.selectedFillType=fillType
        else
            if self.isLoading then self.stopped=self.stopped+1 end
            self.isLoading=false
            self.currentFillableObject=nil
            self.selectedFillType=FillType.UNKNOWN
        end
    end
    if options.inRange~=false then
        trigger.fillableObjects[17]={object=object,fillUnitIndex=1}
        trigger.callbackEntries[17]=trigger.fillableObjects[17]
    end
    return trigger,object,source
end

local function reset(multiplayer)
    if installedListener then installedListener:deleteMap() end
    g_currentMission={missionInfo={isMultiplayer=multiplayer==true},
        getFarmId=function() return 1 end,
        getIsServer=function() return true end}
    installedListener:loadMap()
end
local function enable(name)
    SmartAutoFill:consoleType(name or "WHEAT")
    truth(SmartAutoFill.enabled,"safType deve attivare la mod")
end
local function tick(trigger,dt) LoadTrigger.update(trigger,dt or 600) end
local function enter(trigger,node,object,unit)
    trigger.callbackEntries[node]={object=object,fillUnitIndex=unit or 1}
    LoadTrigger.loadTriggerCallback(trigger,1,node,true,false,false,nil)
end
local function leave(trigger,node)
    LoadTrigger.loadTriggerCallback(trigger,1,node,false,true,false,nil)
end


return {object=newObject,trigger=newTrigger,source=newSource,tick=tick,enter=enter,leave=leave}
