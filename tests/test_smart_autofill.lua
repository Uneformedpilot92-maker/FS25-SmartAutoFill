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

check("partenza disattivata e comandi registrati",function()
    reset()
    local t=newTrigger()
    tick(t)
    eq(t.started,0)
    eq(t.engineUpdates,1,"update nativo mantenuto")
    truth(consoleCommands.safType)
    truth(consoleCommands.safStatus)
end)
check("safType riconosce minuscole e rifiuta prodotti sconosciuti",function()
    reset();enable("wheat")
    eq(SmartAutoFill.preferredFillType,1)
    SmartAutoFill:consoleType("UNICORNS")
    eq(SmartAutoFill.preferredFillType,1)
end)
check("rimorchio sganciato carica senza interrogare motrice o giocatore",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    eq(t.started,1)
    eq(t.activationQueries,0,"nessuna dipendenza da attivazione manuale")
    eq(t.requiresActiveVehicle,true,"proprieta' nativa invariata")
    eq(t:getAllowsActivation(o),false,"metodo di attivazione manuale invariato")
    tick(t,100)
    eq(o.units[1].level,100)
    eq(s.stock[1],9900)
end)
check("container a terra usa la propria fill unit",function()
    reset();enable()
    local box=newObject({name="ITRunner Grain Container",modName="FS25_itRunnerPack"})
    box.groundContainer=true
    local t=newTrigger({object=box})
    tick(t,1)
    eq(t.currentFillableObject,box)
    eq(t.fillUnitIndex,1)
end)
check("rimorchio di altra mod con API native e' accettato",function()
    reset();enable()
    local trailer=newObject({modName="AltraMod"})
    local t=newTrigger({object=trailer})
    tick(t,1)
    eq(t.currentFillableObject,trailer)
end)
check("sorgente e rimorchio conservano i litri al limite di capacita'",function()
    reset();enable()
    local t,o,s=newTrigger({capacity=250,stock=1000})
    tick(t,1)
    tick(t,1000)
    eq(o.units[1].level,250)
    eq(s.stock[1],750)
    eq(o.units[1].level+s.stock[1],1000)
    tick(t,600)
    eq(t.isLoading,false)
    eq(t.started,1,"nessun riavvio del pieno")
end)
check("scorta esaurita ferma il riempimento senza creare prodotto",function()
    reset();enable()
    local t,o,s=newTrigger({capacity=1000,stock=120})
    tick(t,1);tick(t,600);tick(t,600)
    eq(o.units[1].level,120)
    eq(s.stock[1],0)
    eq(t.isLoading,false)
end)
check("sorgente vuota, pieno e materiale vietato non avviano",function()
    reset();enable()
    for _,opts in ipairs({{stock=0},{level=10000},{allows=false},{acceptsTool=false},
        {supported=false},{fillTypes={[1]=false,[2]=true}},{allowedFarm=false}}) do
        local t=newTrigger(opts)
        tick(t,600)
        eq(t.started,0)
    end
end)
check("nessun avvio fuori dal volume reale del trigger",function()
    reset();enable()
    local t=newTrigger({inRange=false})
    tick(t)
    eq(t.started,0)
end)
check("selezione dopo il posizionamento risveglia il trigger gia' conosciuto",function()
    reset()
    local t,o=newTrigger({inRange=false})
    enter(t,17,o,1)
    local before=t.wakes
    enable()
    truth(t.wakes>before,"il comando deve risvegliare il trigger occupato")
    tick(t,1)
    eq(t.started,1)
end)
check("scorta inizialmente vuota puo' diventare disponibile senza rientro",function()
    reset();enable()
    local t,o,s=newTrigger({stock=0})
    tick(t,1)
    eq(t.started,0)
    s.stock[1]=1000
    tick(t,600)
    eq(t.started,1)
end)
check("BuyingStation, fonti infinite e fonti non riconosciute sono escluse",function()
    reset();enable()
    for _,opts in ipairs({{isBuying=true},{infinite=true},{isLoadingStation=false}}) do
        local t=newTrigger(opts)
        tick(t)
        eq(t.started,0)
    end
end)
check("la fattoria viene letta dal destinatario sganciato",function()
    reset();enable()
    local t,o,s=newTrigger({farmId=4})
    tick(t,1)
    eq(t.started,1)
    eq(s.permissionFarm,4)
    eq(s.farmsAsked[#s.farmsAsked],4)
end)
check("un prodotto diverso gia' presente non viene mescolato",function()
    reset();enable()
    local t=newTrigger({level=1,fillType=FillType.BARLEY})
    tick(t)
    eq(t.started,0)
end)
check("un contenitore vuoto puo' conservare un vecchio indice prodotto",function()
    reset();enable()
    local t=newTrigger({level=0,fillType=FillType.BARLEY})
    tick(t,1)
    eq(t.started,1)
end)
check("nessun retry ogni frame dopo trasferimento nativo nullo",function()
    reset();enable()
    local t=newTrigger({zeroTransfer=true})
    tick(t,1)
    tick(t,1)
    for i=1,20 do tick(t,600) end
    eq(t.started,1)
end)
check("scorta consumata e rifornita riavvia senza uscire dal trigger",function()
    reset();enable()
    local t,o,s=newTrigger({stock=150,capacity=1000})
    tick(t,1);tick(t,600);tick(t,600)
    eq(s.stock[1],0)
    eq(o.units[1].level,150)
    eq(t.isLoading,false)
    s.stock[1]=700
    tick(t,600)
    eq(t.started,2)
    tick(t,100)
    eq(o.units[1].level,250)
    eq(s.stock[1],600)
    eq(o.units[1].level+s.stock[1],850,"conservazione anche dopo rifornimento")
end)
check("zero osservato durante il carico viene ricordato prima dell'update nativo",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    s.stock[1]=0
    tick(t,1)
    eq(t.isLoading,false)
    eq(s.transferCalls,0)
    -- Il rifornimento precede il prossimo polling da 500 ms. Lo zero e' stato
    -- comunque osservato dal controllo prima del trasferimento.
    s.stock[1]=1000
    tick(t,600)
    eq(t.started,2)
end)
check("rifornimento concede un solo tentativo se il trasferimento resta nullo",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    s.stock[1]=0;tick(t,600)
    s.stock[1]=1000;tick(t,600)
    eq(t.started,2)
    for i=1,10 do tick(t,600) end
    eq(t.started,2,"nessun loop finche' la sorgente resta pronta")
end)
check("stop manuale con scorte sempre positive non riarma l'automatismo",function()
    reset();enable()
    local t=newTrigger()
    tick(t,1)
    t:setIsLoading(false)
    for i=1,10 do tick(t,600) end
    eq(t.started,1)
    eq(t.isLoading,false)
end)
check("dati di scorta invalidi non equivalgono a sorgente esaurita",function()
    local invalid={0/0,math.huge,-math.huge,-1,"0",false}
    for _,value in ipairs(invalid) do
        reset();enable()
        local t,o,s=newTrigger({zeroTransfer=true})
        tick(t,1);tick(t,1)
        s.stock[1]=value
        local allowed,reason=SmartAutoFill.canFill(t,o,1,1)
        eq(allowed,false)
        eq(reason,"scorte_non_valide")
        tick(t,600)
        s.stock[1]=1000
        for i=1,3 do tick(t,600) end
        eq(t.started,1,"stock invalido non deve creare un permesso di retry")
    end
end)
check("zero poi dato invalido poi scorta positiva non riarma",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    s.stock[1]=0;tick(t,600)
    s.stock[1]=math.huge;tick(t,600)
    s.stock[1]=1000
    for i=1,3 do tick(t,600) end
    eq(t.started,1,"il dato invalido deve annullare il precedente zero osservato")
end)
check("prodotto cambiato non eredita il riarmo della vecchia selezione",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    s.stock[1]=0;tick(t,600)
    SmartAutoFill:consoleType("BARLEY")
    tick(t,600)
    eq(t.started,2)
    eq(t.selectedFillType,2)
    for i=1,6 do tick(t,600) end
    eq(t.started,2,"zero del frumento non deve riarmare l'orzo")
end)
check("riarmo per rifornimento indipendente per ciascuna fill unit",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    o.units[2]={capacity=2000,level=0,fillType=0}
    enter(t,18,o,2)
    for i=1,5 do tick(t,600) end
    eq(t.started,2)
    s.stock[1]=0;tick(t,600)
    s.stock[1]=1000
    for i=1,6 do tick(t,600) end
    eq(t.started,4,"un nuovo avvio per unita', senza ulteriori retry")
end)
check("due nodi della stessa unita' consentono un solo avvio dopo rifornimento",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    enter(t,18,o,1)
    tick(t,1);tick(t,1)
    s.stock[1]=0;tick(t,600)
    s.stock[1]=1000
    for i=1,8 do tick(t,600) end
    eq(t.started,2)
end)
check("carico manuale in corso resta attivo durante il recupero delle scorte",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    s.stock[1]=0;tick(t,600)
    s.stock[1]=1000
    s.zeroTransfer=false
    t:setIsLoading(true,o,1,2)
    tick(t,100)
    eq(t.started,2,"il secondo avvio e' solo quello manuale")
    eq(t.isLoading,true)
    eq(t.selectedFillType,2)
    SmartAutoFill:consoleOff()
    eq(t.isLoading,true,"safOff deve conservare la sessione manuale")
end)
check("prodotto assente dalla tabella scorte viene trattato come esaurito",function()
    reset();enable()
    local t,o,s=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    s.stock[1]=nil;tick(t,600)
    s.stock[1]=1000;tick(t,600)
    eq(t.started,2)
end)
check("uscita e rientro riarmano il tentativo",function()
    reset();enable()
    local t,o=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    leave(t,17)
    enter(t,17,o,1)
    tick(t,600)
    eq(t.started,2)
end)
check("ingresso duplicato non riarma una fill unit ancora presente",function()
    reset();enable()
    local t,o=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    enter(t,17,o,1)
    tick(t,600)
    eq(t.started,1)
end)
check("uscita di un nodo non riarma se un secondo nodo resta",function()
    reset();enable()
    local t,o=newTrigger({zeroTransfer=true})
    enter(t,18,o,1)
    tick(t,1);tick(t,1)
    leave(t,17)
    tick(t,600)
    eq(t.started,1)
    leave(t,18)
    enter(t,17,o,1)
    tick(t,600)
    eq(t.started,2)
end)
check("due fill unit dello stesso oggetto hanno tentativi indipendenti",function()
    reset();enable()
    local t,o=newTrigger({zeroTransfer=true})
    o.units[2]={capacity=2000,level=0,fillType=0}
    enter(t,18,o,2)
    tick(t,1);tick(t,600);tick(t,600);tick(t,600)
    eq(t.started,2)
end)
check("due destinatari nello stesso trigger vengono serviti",function()
    reset();enable()
    local t,a,s=newTrigger({capacity=100,stock=250})
    local b=newObject({capacity=100})
    enter(t,18,b,1)
    for i=1,8 do tick(t,600) end
    eq(a.units[1].level,100)
    eq(b.units[1].level,100)
    eq(s.stock[1],50)
end)
check("safOn permette un nuovo tentativo dopo arresto",function()
    reset();enable()
    local t=newTrigger({zeroTransfer=true})
    tick(t,1);tick(t,1)
    SmartAutoFill:consoleOn()
    tick(t,600)
    eq(t.started,2)
end)
check("safOff arresta subito solo i caricamenti automatici propri",function()
    reset();enable()
    local t=newTrigger()
    local manual,o=newTrigger()
    tick(t,1)
    manual:setIsLoading(true,o,1,1)
    tick(manual,1)
    SmartAutoFill:consoleOff()
    eq(t.isLoading,false)
    eq(manual.isLoading,true)
    tick(t,600)
    eq(t.started,1)
end)
check("cambio prodotto ferma il vecchio flusso prima di altri litri",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    SmartAutoFill:consoleType("BARLEY")
    tick(t,1)
    eq(s.stock[1],10000,"nessun altro litro di frumento")
    eq(o.units[1].level,0)
    tick(t,600)
    eq(t.selectedFillType,2)
end)
check("perdita permesso ferma prima dell'update nativo",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    s.allowedFarm=false
    tick(t,1)
    eq(s.transferCalls,0)
    eq(o.units[1].level,0)
    eq(t.isLoading,false)
end)
check("telone chiuso ferma prima dell'update nativo",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    o.acceptsTool=false
    tick(t,1)
    eq(s.transferCalls,0)
    eq(t.isLoading,false)
end)
check("uscita senza callback viene comunque rilevata prima del trasferimento",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    t.fillableObjects={}
    tick(t,1)
    eq(s.transferCalls,0)
    eq(t.isLoading,false)
end)
check("sorgente divenuta infinita non viene consumata automaticamente",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    t.hasInfiniteCapacity=true
    tick(t,1)
    eq(s.transferCalls,0)
    eq(t.isLoading,false)
end)
check("nessuna automazione sul client",function()
    reset();enable()
    local t=newTrigger({isServer=false})
    tick(t)
    eq(t.started,0)
    eq(t.engineUpdates,1)
end)
check("nessuna automazione in multiplayer anche se lo script viene caricato",function()
    reset(true)
    SmartAutoFill:consoleType("WHEAT")
    local t=newTrigger()
    tick(t)
    eq(t.started,0)
end)
check("host multiplayer riconosciuto tramite missionDynamicInfo nativo",function()
    reset()
    g_currentMission.missionDynamicInfo={isMultiplayer=true}
    SmartAutoFill:consoleType("WHEAT")
    local t=newTrigger()
    tick(t)
    eq(t.started,0)
end)
check("la mod non prende controllo di un flusso manuale gia' attivo",function()
    reset();enable()
    local t,o=newTrigger()
    t:setIsLoading(true,o,1,2)
    tick(t,1)
    eq(t.started,1)
    eq(t.selectedFillType,2)
    SmartAutoFill:consoleOff()
    eq(t.isLoading,true)
end)
check("altro sistema cambia il destinatario: la mod cede il trigger",function()
    reset();enable()
    local t=newTrigger()
    tick(t,1)
    local other=newObject()
    t:setIsLoading(true,other,1,1)
    tick(t,1)
    SmartAutoFill:consoleOff()
    eq(t.isLoading,true)
    eq(t.currentFillableObject,other)
end)
check("oggetto privo delle API native viene ignorato",function()
    reset();enable()
    local t=newTrigger({object={name="decorazione"}})
    tick(t)
    eq(t.started,0)
end)
check("API mancante sulla sorgente viene ignorata senza avvio",function()
    reset();enable()
    local t=newTrigger()
    t.source.addFillLevelToFillableObject=nil
    tick(t)
    eq(t.started,0)
end)
check("capacita' NaN, infinita o non numerica impedisce l'avvio",function()
    reset();enable()
    local invalid={0/0,math.huge,-math.huge,"5000",false}
    for _,value in ipairs(invalid) do
        local t,o=newTrigger()
        o.getFillUnitFreeCapacity=function() return value end
        tick(t,1)
        eq(t.started,0,"capacita' non finita o non numerica")
    end
    eq(SmartAutoFill.runtimeError,false,"dati invalidi ignorati senza errori")
end)
check("scorta NaN, infinita o non numerica impedisce l'avvio",function()
    reset();enable()
    local invalid={0/0,math.huge,-math.huge,"5000",false}
    for _,value in ipairs(invalid) do
        local t,o,s=newTrigger()
        s.stock[1]=value
        tick(t,1)
        eq(t.started,0,"scorta non finita o non numerica")
    end
    eq(SmartAutoFill.runtimeError,false,"dati invalidi ignorati senza errori")
end)
check("scorta diventata infinita arresta il flusso prima del trasferimento",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    s.stock[1]=math.huge
    tick(t,1)
    eq(t.isLoading,false)
    eq(s.transferCalls,0)
end)
check("capacita' diventata NaN arresta il flusso prima del trasferimento",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    o.getFillUnitFreeCapacity=function() return 0/0 end
    tick(t,1)
    eq(t.isLoading,false)
    eq(s.transferCalls,0)
end)
check("loadMap conserva lo stato di hook non installati",function()
    reset()
    SmartAutoFill.hooksInstalled=false
    installedListener:loadMap()
    local blocked=SmartAutoFill.runtimeError
    SmartAutoFill:consoleType("WHEAT")
    local enabled=SmartAutoFill.enabled
    -- Ripristiniamo lo stato reale anche se un'asserzione dovesse fallire.
    SmartAutoFill.hooksInstalled=true
    installedListener:loadMap()
    eq(blocked,true)
    eq(enabled,false)
    eq(SmartAutoFill.runtimeError,false)
end)
check("errore nella nostra API disabilita l'automatismo e ferma i propri flussi",function()
    reset();enable()
    local t,o,s=newTrigger()
    tick(t,1)
    o.getFillUnitFreeCapacity=function() error("API esterna inattesa") end
    tick(t,1)
    eq(SmartAutoFill.runtimeError,true)
    eq(SmartAutoFill.enabled,false)
    eq(t.isLoading,false)
    eq(s.transferCalls,0)
end)
check("un errore nativo non viene nascosto dal gestore della mod",function()
    reset();enable()
    local t=newTrigger()
    t.failNative=true
    local ok,reason=pcall(tick,t,1)
    eq(ok,false)
    truth(string.find(tostring(reason),"errore nativo",1,true))
end)
check("safScan produce diagnostica senza avviare un caricamento",function()
    reset();enable()
    local t=newTrigger({stock=0})
    tick(t,1)
    local result=SmartAutoFill:consoleScan()
    truth(type(result)=="string")
    eq(t.started,0)
end)
check("delete conserva il comportamento nativo",function()
    reset();enable()
    local t=newTrigger()
    tick(t,1)
    LoadTrigger.delete(t)
    eq(t.deleted,true)
end)
check("fine mappa rimuove i comandi e azzera la selezione al caricamento successivo",function()
    reset();enable()
    installedListener:deleteMap()
    eq(consoleCommands.safType,nil)
    installedListener:loadMap()
    eq(SmartAutoFill.enabled,false)
    eq(SmartAutoFill.preferredFillType,nil)
end)


local function unload(object,index,liters)
    return object:addFillUnitFillLevel(object.farmId,index,-liters,object:getFillUnitFillType(index))
end
local function advanceDelay(ms) SmartAutoFill:update(ms) end
local function fullParked()
    local t,o,source=newTrigger({capacity=1000,level=1000,fillType=1})
    tick(t,1)
    eq(t.started,0)
    return t,o,source
end
check("latte da LoadingStation finita conserva quantita' e capacita'",function()
    reset();enable("MILK")
    local t,o,source=newTrigger({capacity=5000})
    source.stock[4]=3000
    source.getSupportedFillTypes=function() return {[4]=true} end
    o.getFillUnitAllowsFillType=function(_,index,fillType) return index==1 and fillType==4 end
    tick(t,1)
    eq(t.selectedFillType,4);tick(t,1000)
    eq(o.units[1].level,1000);eq(source.stock[4],2000)
end)
check("latte incompatibile con il destinatario non viene caricato",function()
    reset();enable("MILK")
    local t=newTrigger();t.source.stock[4]=1000
    t.source.getSupportedFillTypes=function() return {[4]=true} end
    tick(t);eq(t.started,0)
end)
check("scarico di un mezzo pieno impedisce l'avvio immediato",function()
    reset();enable()
    local t,o=fullParked()
    eq(unload(o,1,1000),-1000)
    tick(t,600)
    eq(t.started,0);eq(o.units[1].level,0)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
end)
check("ripartenza esattamente dopo 60 secondi senza rientro",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000)
    advanceDelay(59999);tick(t,600);eq(t.started,0)
    advanceDelay(1);tick(t,1);eq(t.started,1)
end)
check("l'ultima quantita' scaricata fa ripartire il conteggio",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,100)
    advanceDelay(30000);unload(o,1,100)
    advanceDelay(59999);tick(t,600);eq(t.started,0)
    advanceDelay(1);tick(t,1);eq(t.started,1)
end)
check("scarico aperto blocca anche prima della prima quantita' trasferita",function()
    reset();enable()
    local t,o=newTrigger();o.dischargeState=1
    tick(t,1);eq(t.started,0)
    local allowed,reason=SmartAutoFill.canFill(t,o,1,1)
    eq(allowed,false);eq(reason,"scarico_in_corso")
end)
check("scarico ancora aperto non scade dopo un minuto",function()
    reset();enable()
    local t,o=fullParked();o.dischargeState=1;unload(o,1,1000)
    advanceDelay(120000);tick(t,600);eq(t.started,0)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
    o.dischargeState=0;advanceDelay(59999);tick(t,600);eq(t.started,0)
    advanceDelay(1);tick(t,1);eq(t.started,1)
end)
check("uscita e rientro non aggirano la pausa dopo scarico",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000)
    leave(t,17);enter(t,17,o,1);tick(t,600)
    eq(t.started,0)
end)
check("cambio trigger non aggira la pausa del container",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000);leave(t,17)
    local other=newTrigger({object=o});tick(other,600)
    eq(other.started,0)
end)
check("due trigger non fanno scorrere due volte il tempo",function()
    reset();enable()
    local t,o=fullParked();local other=newTrigger({object=o})
    unload(o,1,1000);advanceDelay(30000)
    tick(t,30000);tick(other,30000)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),30)
    eq(t.started,0);eq(other.started,0)
end)
check("nuovo prodotto dal menu anticipa la ripartenza a scarico chiuso",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000)
    SmartAutoFill:consoleType("BARLEY");tick(t,1)
    eq(t.started,1);eq(t.selectedFillType,2)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),0)
end)
check("riavvio esplicito anticipa la pausa a scarico chiuso",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000)
    SmartAutoFill:consoleOn();tick(t,1);eq(t.started,1)
end)
check("riavvio esplicito non carica mentre lo scarico e' aperto",function()
    reset();enable()
    local t,o=fullParked();o.dischargeState=1;unload(o,1,1000)
    SmartAutoFill:consoleOn();tick(t,1);eq(t.started,0)
    o.dischargeState=0;SmartAutoFill:consoleOn();tick(t,1);eq(t.started,1)
end)
check("delta negativo richiesto ma rifiutato non avvia la pausa",function()
    reset();enable()
    local t,o=newTrigger({stock=0});tick(t,1)
    eq(unload(o,1,500),0)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),0)
end)
check("diminuzione diretta di una mod viene osservata prima di altro carico",function()
    reset();enable()
    local t,o,source=newTrigger();tick(t,1);tick(t,1000)
    eq(source.transferCalls,1);o.units[1].level=100
    tick(t,1)
    eq(source.transferCalls,1);eq(t.isLoading,false)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
end)
check("solo il compartimento scaricato entra in pausa",function()
    reset();enable()
    local t,o=fullParked()
    o.units[2]={capacity=1000,level=0,fillType=0}
    enter(t,18,o,2);tick(t,1);eq(t.fillUnitIndex,2)
    unload(o,1,1000);tick(t,1)
    eq(t.isLoading,true);eq(t.fillUnitIndex,2)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,2),0)
end)
check("la pausa non ferma un carico manuale",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000)
    t:setIsLoading(true,o,1,1);tick(t,100)
    eq(t.isLoading,true);eq(o.units[1].level,100)
end)
check("autofill disattivato non riparte alla scadenza",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000);SmartAutoFill:consoleOff()
    advanceDelay(60000);tick(t,600);eq(t.started,0)
end)
check("alla scadenza con sorgente vuota non crea quantita'",function()
    reset();enable()
    local t,o,source=fullParked();unload(o,1,1000);source.stock[1]=0
    advanceDelay(60000);tick(t,600);eq(t.started,0);eq(o.units[1].level,0)
    source.stock[1]=500;tick(t,600);eq(t.started,1)
end)
check("dopo la pausa un trasferimento nullo non crea tentativi continui",function()
    reset();enable()
    local t,o,source=fullParked();unload(o,1,1000);source.zeroTransfer=true
    advanceDelay(60000);tick(t,1);eq(t.started,1)
    tick(t,600);tick(t,600);tick(t,600);eq(t.started,1)
end)
check("fine partita cancella i timer di scarico",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,1000)
    installedListener:deleteMap();installedListener:loadMap()
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),0)
    eq(SmartAutoFillUnloadGuard.nowMs,0)
end)
check("il riassunto delle pause conta le unita' e il tempo massimo",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,100)
    local count,maximum=SmartAutoFill:getPauseSummary()
    eq(count,1);eq(maximum,60)
    advanceDelay(13000);count,maximum=SmartAutoFill:getPauseSummary()
    eq(count,1);eq(maximum,47)
end)


check("aprire lo scarico ferma un autofill gia' avviato prima di altri litri",function()
    reset();enable()
    local t,o,source=newTrigger();tick(t,1)
    o.dischargeState=1;tick(t,1000)
    eq(t.isLoading,false);eq(source.transferCalls,0)
end)
check("rifornire il silo non aggira la pausa dopo avere scaricato",function()
    reset();enable()
    local t,o,source=newTrigger({capacity=1000,stock=100})
    tick(t,1);tick(t,100);tick(t,1)
    eq(t.started,1);eq(source.stock[1],0);eq(t.isLoading,false)
    unload(o,1,100);source.stock[1]=1000;tick(t,600)
    eq(t.started,1)
    advanceDelay(60000);tick(t,1);eq(t.started,2)
end)
check("velocita' del tempo di gioco non accelera i 60 secondi",function()
    reset();enable()
    g_currentMission.getEffectiveTimeScale=function() return 9999 end
    local t,o=fullParked();unload(o,1,1000)
    advanceDelay(1000);tick(t,600)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),59);eq(t.started,0)
end)
check("il nodo di scarico attivo protegge solo il suo compartimento",function()
    reset();enable()
    local t,o=fullParked()
    o.units[2]={capacity=1000,level=0,fillType=0}
    o.dischargeState=1;o.dischargeUnit=1
    enter(t,18,o,2);tick(t,1)
    eq(t.isLoading,true);eq(t.fillUnitIndex,2)
end)
check("riavviare dopo eliminazione del mezzo non legge API eliminate",function()
    reset();enable()
    local t,o=fullParked();unload(o,1,100)
    o.isDeleted=true;o.getDischargeState=function() error("oggetto eliminato") end
    SmartAutoFill:consoleOn()
    eq(SmartAutoFill.runtimeError,false)
end)


check("scarico subito dopo l'ingresso e prima del primo update viene protetto",function()
    reset();enable()
    local t,o=newTrigger({capacity=1000,level=1000,fillType=1})
    enter(t,17,o,1)
    unload(o,1,1000)
    tick(t,1);eq(t.started,0)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
end)


local function specificScenario(fillType, name)
    local t,o,source=newTrigger({name=name,capacity=5000})
    o.supportedTypes={[fillType]=true}
    o.getFillUnitAllowsFillType=function(_,index,candidate) return index==1 and candidate==fillType end
    source.stock[fillType]=4000
    source.getSupportedFillTypes=function() return {[fillType]=true} end
    return t,o,source
end
check("tre prodotti in parallelo senza scelta generale",function()
    reset()
    local milk,mo,ms=specificScenario(4,"cisterna latte")
    local slurry,so,ss=specificScenario(5,"cisterna liquami")
    local wheat,wo,ws=specificScenario(1,"rimorchio frumento")
    truth(SmartAutoFill:setAssignment(mo,1,"MILK"))
    truth(SmartAutoFill:setAssignment(so,1,"LIQUIDMANURE"))
    truth(SmartAutoFill:setAssignment(wo,1,"WHEAT"))
    eq(SmartAutoFill.preferredFillType,nil)
    tick(milk,1);tick(slurry,1);tick(wheat,1)
    eq(milk.selectedFillType,4);eq(slurry.selectedFillType,5);eq(wheat.selectedFillType,1)
    tick(milk,1000);tick(slurry,1000);tick(wheat,1000)
    eq(mo.units[1].level,1000);eq(so.units[1].level,1000);eq(wo.units[1].level,1000)
    eq(ms.stock[4],3000);eq(ss.stock[5],3000);eq(ws.stock[1],3000)
end)
check("cambiare un'assegnazione non ferma le altre sessioni",function()
    reset()
    local milk,mo=specificScenario(4,"latte");local wheat,wo=specificScenario(1,"frumento")
    truth(SmartAutoFill:setAssignment(mo,1,"MILK"));truth(SmartAutoFill:setAssignment(wo,1,"WHEAT"))
    tick(milk,1);tick(wheat,1)
    local previousToken=milk.safState.managed.revision
    wo.supportedTypes={[1]=true,[2]=true}
    wo.getFillUnitAllowsFillType=function(_,index,ft) return index==1 and (ft==1 or ft==2) end
    wheat.source.getSupportedFillTypes=function() return {[1]=true,[2]=true} end
    truth(SmartAutoFill:setAssignment(wo,1,"BARLEY"))
    eq(milk.isLoading,true);eq(milk.stopped,0);eq(milk.safState.managed.revision,previousToken)
    tick(wheat,1);eq(wheat.selectedFillType,2)
end)
check("scelta generale conserva assegnazioni e carichi specifici",function()
    reset()
    local milk,mo=specificScenario(4,"latte")
    truth(SmartAutoFill:setAssignment(mo,1,"MILK"));tick(milk,1)
    SmartAutoFill:consoleType("WHEAT")
    eq(milk.isLoading,true);eq(milk.stopped,0)
    local ft=SmartAutoFill:getSelection(mo,1);eq(ft,4)
    local t=newTrigger();tick(t,1);eq(t.selectedFillType,1)
end)
check("due compartimenti dello stesso mezzo hanno prodotti distinti",function()
    reset()
    local t,o=newTrigger()
    o.units[2]={capacity=10000,level=0,fillType=0}
    truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));truth(SmartAutoFill:setAssignment(o,2,"BARLEY"))
    local ft=SmartAutoFill:getSelection(o,1);eq(ft,1)
    ft=SmartAutoFill:getSelection(o,2);eq(ft,2)
    local second=newTrigger({object=o,inRange=false})
    enter(second,18,o,2)
    tick(t,1);tick(second,1)
    eq(t.selectedFillType,1);eq(second.selectedFillType,2)
end)
check("un mezzo non configurato usa il predefinito",function()
    reset();enable("BARLEY")
    local t,o=newTrigger();tick(t,1)
    eq(t.selectedFillType,2);eq(SmartAutoFill:getAssignment(o,1),nil)
end)
check("modalita' solo assegnazioni lascia fermi gli altri mezzi",function()
    reset();enable("WHEAT")
    local milk,mo=specificScenario(4,"latte")
    truth(SmartAutoFill:setAssignment(mo,1,"MILK"));SmartAutoFill:clearDefaultProduct()
    local unassigned=newTrigger();tick(unassigned,1);tick(milk,1)
    eq(unassigned.started,0);eq(milk.selectedFillType,4)
end)
check("rimuovere un'assegnazione torna al predefinito senza toccare gli altri",function()
    reset();enable("BARLEY")
    local t,o=newTrigger();truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));tick(t,1)
    truth(SmartAutoFill:clearAssignment(o,1));tick(t,1)
    eq(t.selectedFillType,2);eq(SmartAutoFill:getAssignment(o,1),nil)
end)
check("rimuovere un'assegnazione senza predefinito ferma solo quella unita'",function()
    reset()
    local t,o=newTrigger();truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));tick(t,1)
    truth(SmartAutoFill:clearAssignment(o,1));tick(t,1)
    eq(t.isLoading,false);eq(t.started,1)
end)
check("disattivazione e riavvio globali funzionano con sole assegnazioni",function()
    reset()
    local t,o=newTrigger();truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));tick(t,1)
    SmartAutoFill:consoleOff();eq(t.isLoading,false)
    SmartAutoFill:consoleOn();tick(t,1)
    eq(t.started,2);eq(t.selectedFillType,1)
end)
check("prodotto incompatibile non modifica l'assegnazione precedente",function()
    reset()
    local t,o=specificScenario(4,"latte");truth(SmartAutoFill:setAssignment(o,1,"MILK"))
    local before=SmartAutoFill:getAssignment(o,1)
    eq(SmartAutoFill:setAssignment(o,1,"WHEAT"),false)
    eq(SmartAutoFill:getAssignment(o,1),before)
end)
check("prodotti sconosciuti e unita' inesistenti sono rifiutati",function()
    reset()
    local t,o=newTrigger()
    eq(SmartAutoFill:setAssignment(o,1,"UNICORN"),false)
    eq(SmartAutoFill:setAssignment(o,99,"WHEAT"),false)
    eq(SmartAutoFill:countAssignments(),0)
end)
check("non si assegna il prodotto a un mezzo di un'altra fattoria",function()
    reset()
    local t,o=newTrigger({farmId=2})
    eq(SmartAutoFill:setAssignment(o,1,"WHEAT"),false)
end)
check("cambiare un mezzo non cancella la pausa di un altro",function()
    reset()
    local t,o=newTrigger({capacity=1000,level=1000,fillType=1});tick(t,1);unload(o,1,1000)
    local second,other=newTrigger()
    truth(SmartAutoFill:setAssignment(other,1,"BARLEY"))
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
end)
check("assegnare un prodotto anticipa soltanto la pausa della sua unita'",function()
    reset()
    local a,ao=newTrigger({capacity=1000,level=1000,fillType=1})
    local b,bo=newTrigger({capacity=1000,level=1000,fillType=1})
    tick(a,1);tick(b,1);unload(ao,1,1000);unload(bo,1,1000)
    truth(SmartAutoFill:setAssignment(ao,1,"BARLEY"))
    eq(SmartAutoFillUnloadGuard:remainingSeconds(ao,1),0)
    eq(SmartAutoFillUnloadGuard:remainingSeconds(bo,1),60)
end)
check("cambiare il predefinito conserva la pausa di un'assegnazione specifica",function()
    reset()
    local t,o=newTrigger({capacity=1000,level=1000,fillType=1})
    truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));tick(t,1);unload(o,1,1000)
    SmartAutoFill:consoleType("BARLEY")
    eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),60)
end)
check("l'assegnazione non supera il blocco di scarico attivo",function()
    reset()
    local t,o=newTrigger();o.dischargeState=1
    truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));tick(t,1);eq(t.started,0)
end)
check("rifornimento riparte col prodotto specifico e non col predefinito",function()
    reset();enable("BARLEY")
    local t,o,source=specificScenario(4,"latte")
    truth(SmartAutoFill:setAssignment(o,1,"MILK"));tick(t,1)
    source.stock[4]=0;tick(t,600);eq(t.isLoading,false)
    source.stock[4]=1000;tick(t,600)
    eq(t.started,2);eq(t.selectedFillType,4)
end)
check("la nuova selezione non mescola residui gia' presenti",function()
    reset()
    local t,o=newTrigger({level=100,fillType=1})
    truth(SmartAutoFill:setAssignment(o,1,"BARLEY"));tick(t,1)
    eq(t.started,0);eq(o.units[1].level,100)
end)
check("la singola assegnazione non acquisisce un caricamento manuale",function()
    reset()
    local t,o=newTrigger();t:setIsLoading(true,o,1,2)
    truth(SmartAutoFill:setAssignment(o,1,"WHEAT"))
    eq(t.isLoading,true);eq(t.selectedFillType,2)
end)
check("l'assegnazione segue il container anche cambiando trigger",function()
    reset()
    local t,o,source=specificScenario(4,"container latte")
    truth(SmartAutoFill:setAssignment(o,1,"MILK"));tick(t,1);leave(t,17)
    local second=newTrigger({object=o,source=source});tick(second,1)
    eq(second.selectedFillType,4)
end)
check("assegnazioni eliminate al cambio partita e ignorate su mezzi cancellati",function()
    reset()
    local t,o=newTrigger();truth(SmartAutoFill:setAssignment(o,1,"WHEAT"))
    o.isDeleted=true;eq(SmartAutoFill:countAssignments(),0);eq(SmartAutoFill:getAssignment(o,1),nil)
    installedListener:deleteMap();installedListener:loadMap()
    eq(SmartAutoFill:countAssignments(),0);eq(SmartAutoFill:hasSelection(),false)
end)
check("lo stesso trigger serve in sequenza materiali assegnati diversi",function()
    reset()
    local t,o,source=newTrigger({capacity=1000})
    local other=newObject({capacity=1000})
    enter(t,18,other,1)
    truth(SmartAutoFill:setAssignment(o,1,"WHEAT"));truth(SmartAutoFill:setAssignment(other,1,"BARLEY"))
    tick(t,1)
    for i=1,8 do tick(t,600) end
    eq(o.units[1].level,1000);eq(other.units[1].level,1000)
    eq(o.units[1].fillType,1);eq(other.units[1].fillType,2)
end)


check("configurare da spento risveglia anche gli altri mezzi gia' assegnati",function()
    reset()
    local first,a=newTrigger();truth(SmartAutoFill:setAssignment(a,1,"WHEAT"));tick(first,1)
    SmartAutoFill:consoleOff()
    local previous=first.wakes
    local second,b=newTrigger();truth(SmartAutoFill:setAssignment(b,1,"BARLEY"))
    truth(first.wakes>previous)
    tick(first,1);tick(second,1)
    eq(first.selectedFillType,1);eq(second.selectedFillType,2)
end)

print("RISULTATO: " .. passed .. "/" .. total .. " test simulati superati.")
if passed~=total then error("Sono falliti " .. (total-passed) .. " test.") end
