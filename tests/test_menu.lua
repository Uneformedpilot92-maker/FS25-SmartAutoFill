-- Test del menu Smart AutoFill con dialoghi e comandi di gioco simulati.
-- Il motore grafico, il mouse e il sistema di binding reali richiedono FS25.
-- I comandi del nucleo sono sostituiti da contatori per verificare che il menu
-- li richiami senza cambiare direttamente la logica di caricamento.
local count,passed=0,0
local function eq(actual,expected,label)
    if actual~=expected then
        error((label or "valore")..": atteso "..tostring(expected)..", ottenuto "..tostring(actual),2)
    end
end
local function truth(value,label) if not value then error(label or "condizione falsa",2) end end
local function contains(text,fragment)
    return type(text)=="string" and string.find(text,fragment,1,true)~=nil
end
local function check(name,fn)
    count=count+1
    local ok,reason=pcall(fn)
    if ok then
        passed=passed+1
        print("OK MENU "..count.." - "..name)
    else print("FAIL MENU "..count.." - "..name..": "..tostring(reason)) end
end
FillType={UNKNOWN=0,WHEAT=1,BARLEY=2,MOD_OATS=3,MILK=4}
InputAction={SAF_OPEN_MENU=101}
Utils={appendedFunction=function(before,after)
    return function(...)
        local result=before(...)
        after(...)
        return result
    end
end}
local listeners,commands,dialogs,ui,coreCalls,inputEvents,warnings={},{},{},{},{},{},{}
local originalDescriptors={
    [0]={index=0,name="UNKNOWN",title="Sconosciuto"},
    [1]={index=1,name="WHEAT",title="Frumento"},
    [2]={index=2,name="BARLEY",title="Orzo"},
    [3]={index=3,name="MOD_OATS",title="Avena mod"},
    [4]={index=4,name="MILK",title="Latte"},
    [5]={index=5,name="PHYSICAL_PALLET",title="Pallet fisico"}
}
g_fillTypeManager={fillTypes=originalDescriptors,bulk={[0]=true,[1]=true,[2]=true,[3]=true}}
function g_fillTypeManager:getFillTypes() return self.fillTypes end
function g_fillTypeManager:getIsFillTypeInCategory(index,category)
    if category=="BULK" then return self.bulk[index]==true end
    if category=="LIQUIDFOOD" then return index==4 or (self.liquidFoods and self.liquidFoods[index])==true end
    if category=="SLURRYTANK" then return (self.slurry and self.slurry[index])==true end
    error("categoria inattesa "..tostring(category))
end
function g_fillTypeManager:getFillTypeIndexByName(name)
    for index,descriptor in pairs(self.fillTypes) do if descriptor.name==name then return index end end
end
function g_fillTypeManager:getFillTypeTitleByIndex(index)
    local descriptor=self.fillTypes[index]
    return descriptor and (descriptor.title or descriptor.name)
end
function g_fillTypeManager:getFillTypeByIndex(index) return self.fillTypes[index] end
SmartAutoFill={VERSION="0.6.0.0",enabled=false,hooksInstalled=true,runtimeError=false}
function SmartAutoFill:consoleType(name)
    coreCalls[#coreCalls+1]={action="type",name=name}
    self.preferredName=name
    self.preferredFillType=g_fillTypeManager:getFillTypeIndexByName(name)
    self.enabled=true
    return "Materiale="..name
end
function SmartAutoFill:consoleOn()
    coreCalls[#coreCalls+1]={action="on"}
    if self:hasSelection() then self.enabled=true end
    return "ON"
end
function SmartAutoFill:consoleOff()
    coreCalls[#coreCalls+1]={action="off"}
    self.enabled=false
    return "OFF"
end
function SmartAutoFill:getAssignment(object,index)
    return self.assignments[object] and self.assignments[object][index] or nil
end
function SmartAutoFill:getSelection(object,index)
    local a=self:getAssignment(object,index)
    if a then return a.fillType,a.name,a end
    return self.preferredFillType,self.preferredName
end
function SmartAutoFill:countAssignments()
    local n=0;for object,units in pairs(self.assignments) do
        if not object.isDeleted then for _ in pairs(units) do n=n+1 end end
    end;return n
end
function SmartAutoFill:hasSelection() return self.preferredFillType~=nil or self:countAssignments()>0 end
function SmartAutoFill:canConfigureUnit(object,index)
    return object~=nil and not object.isDeleted and object.farmId==1 and object.units[index]~=nil
end
function SmartAutoFill:unitSupportsProduct(object,index,fillType)
    return object.supported[index] and object.supported[index][fillType]==true or false
end
function SmartAutoFill:setAssignment(object,index,name)
    local ft=g_fillTypeManager:getFillTypeIndexByName(name)
    if not self:canConfigureUnit(object,index) or not self:unitSupportsProduct(object,index,ft) then return false end
    coreCalls[#coreCalls+1]={action="assign",object=object,index=index,name=name}
    self.assignments[object]=self.assignments[object] or {}
    self.assignments[object][index]={fillType=ft,name=name};self.enabled=true;return true
end
function SmartAutoFill:clearAssignment(object,index)
    if not self:canConfigureUnit(object,index) then return false end
    coreCalls[#coreCalls+1]={action="clear",object=object,index=index}
    if self.assignments[object] then self.assignments[object][index]=nil end
    return true
end
function SmartAutoFill:clearDefaultProduct()
    coreCalls[#coreCalls+1]={action="clearDefault"}
    self.preferredFillType,self.preferredName=nil,nil;return true
end
function SmartAutoFill.isInTrigger(trigger,object,index)
    for _,entry in pairs(trigger.fillableObjects or {}) do
        if entry.object==object and entry.fillUnitIndex==index then return true end
    end;return false
end
function SmartAutoFill:consoleStatus()
    return "Stato="..(self.enabled and "ON" or "OFF").."; materiale="..(self.preferredName or "nessuno")
end
addModEventListener=function(listener) listeners[#listeners+1]=listener end
addConsoleCommand=function(name,description,callback,listener)
    commands[name]={callback=callback,listener=listener}
end
removeConsoleCommand=function(name) commands[name]=nil end
g_i18n={getText=function(_,key) return key end,hasText=function() return false end}
Logging={warning=function(message) warnings[#warnings+1]=message end,
    error=function(message) warnings[#warnings+1]=message end,info=function() end}
g_currentModName="FS25_SmartAutoFill"
g_currentModDirectory="./FS25_SmartAutoFill/"
g_gui={getIsGuiVisible=function() return ui.guiVisible==true end,
    getIsDialogVisible=function() return ui.dialogVisible==true end}
OptionDialog={show=function(callback,title,text,options)
    eq(type(callback),"function","OptionDialog callback al primo argomento")
    eq(type(title),"string")
    eq(type(text),"string")
    eq(type(options),"table")
    dialogs[#dialogs+1]={callback=callback,title=title,text=text,options=options}
    ui.guiVisible=true
    ui.dialogVisible=true
end}
InfoDialog={show=function(text) warnings[#warnings+1]=text end}
local nextInputId=0
local inputContext="PREVIOUS_CONTEXT"
g_inputBinding={}
function g_inputBinding:getContextName() return inputContext end
function g_inputBinding:setContext(name)
    inputContext=name
    return true
end
function g_inputBinding:beginActionEventsModification(name)
    self.beforeContext=inputContext
    if name~=nil then inputContext=name end
end
function g_inputBinding:endActionEventsModification()
    if self.beforeContext then inputContext=self.beforeContext;self.beforeContext=nil end
end
function g_inputBinding:registerActionEvent(action,target,callback,triggerUp,triggerDown,triggerAlways,startActive)
    eq(action,InputAction.SAF_OPEN_MENU)
    nextInputId=nextInputId+1
    inputEvents[#inputEvents+1]={id=nextInputId,action=action,target=target,callback=callback,
        context=inputContext,triggerDown=triggerDown,active=startActive}
    return true,nextInputId
end
function g_inputBinding:removeActionEvent(id)
    self.removedIds=self.removedIds or {}
    self.removedIds[#self.removedIds+1]=id
    for index=#inputEvents,1,-1 do
        if inputEvents[index].id==id then table.remove(inputEvents,index) end
    end
end
function g_inputBinding:removeActionEventsByTarget(target)
    self.removedTarget=target
    for index=#inputEvents,1,-1 do
        if inputEvents[index].target==target then table.remove(inputEvents,index) end
    end
end
function g_inputBinding:setActionEventText() end
function g_inputBinding:setActionEventTextVisibility() end
function g_inputBinding:setActionEventTextPriority() end
function g_inputBinding:setActionEventActive() end
PlayerInputComponent={INPUT_CONTEXT_NAME="PLAYER",registerGlobalPlayerActionEvents=function(self)
    self.nativeRegistrations=(self.nativeRegistrations or 0)+1
end}

-- Il modulo deve poter essere caricato senza accedere a un giocatore gia' pronto.
g_currentMission=nil
g_localPlayer=nil
VehiclePropertyState={OWNED=17,LEASED=18,MISSION=19}
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillFleet.lua")
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillMenu.lua")
local menu=SmartAutoFillMenu
local function reset()
    if menu then menu:deleteMap() end
    commands,dialogs,coreCalls,inputEvents,warnings={},{},{},{},{}
    ui={guiVisible=false,dialogVisible=false,allowsGui=true}
    inputContext="PREVIOUS_CONTEXT"
    g_inputBinding.removedTarget=nil
    g_inputBinding.removedIds={}
    nextInputId=0
    g_fillTypeManager.fillTypes=originalDescriptors
    g_fillTypeManager.bulk={[0]=true,[1]=true,[2]=true,[3]=true}
    g_fillTypeManager.liquidFoods=nil
    g_fillTypeManager.slurry=nil
    SmartAutoFill.assignments={};SmartAutoFill.triggers={}
    SmartAutoFill.enabled=false
    SmartAutoFill.runtimeError=false
    SmartAutoFill.preferredName=nil
    SmartAutoFill.preferredFillType=nil
    local player={isOwner=true}
    local input={player=player}
    player.inputComponent=input
    g_localPlayer=player
    g_currentMission={missionInfo={isMultiplayer=false},missionDynamicInfo={isMultiplayer=false},
        vehicleSystem={vehicles={}},getFarmId=function() return 1 end,
        getAllowsGuiDisplay=function() return ui.allowsGui end,
        showBlinkingWarning=function(_,text) warnings[#warnings+1]=text end}
    menu:loadMap()
    return input
end
local function choose(index)
    local dialog=dialogs[#dialogs]
    truth(dialog,"dialogo aperto")
    -- Il callback parte prima che OptionDialog abbia chiuso il proprio modal.
    -- Aprire un altro dialogo qui potrebbe farlo chiudere dal cleanup nativo.
    dialog.callback(index)
    ui.guiVisible=false
    ui.dialogVisible=false
end
local function advance() menu:update(16) end
local function selectedProductOption(dialog,title)
    for index,text in ipairs(dialog.options) do
        if contains(text,title) then return index,text end
    end
end
check("registrazione del listener e del comando di emergenza",function()
    reset()
    truth(menu~=nil)
    truth(#listeners>=1)
    truth(commands.safMenu)
end)
check("lista dei prodotti sfusi localizzata, ordinata e aperta alle mod",function()
    reset()
    local products=menu:buildProducts()
    eq(#products,4)
    eq(products[1].name,"MOD_OATS")
    eq(products[1].title,"Avena mod")
    eq(products[2].name,"WHEAT")
    eq(products[3].name,"MILK")
    eq(products[4].name,"BARLEY")
    eq(#coreCalls,0)
end)
check("menu principale ha cinque azioni e mostra il prodotto attuale",function()
    reset()
    SmartAutoFill.preferredName="WHEAT"
    SmartAutoFill.preferredFillType=1
    SmartAutoFill.enabled=true
    menu:openMenu()
    eq(#dialogs,1)
    eq(#dialogs[1].options,5)
    truth(contains(dialogs[1].text,"Frumento") or contains(dialogs[1].text,"WHEAT"))
    eq(#coreCalls,0)
end)
check("scelta prodotto viene accodata senza annidare dialoghi",function()
    reset()
    menu:openMenu()
    choose(1)
    eq(#dialogs,1)
    eq(menu.pendingMenu,"products")
    advance()
    eq(#dialogs,2)
    eq(#dialogs[2].options,4)
end)
check("mouse sceglie il prodotto tramite il comando originale",function()
    reset()
    menu:openProductMenu()
    local index=selectedProductOption(dialogs[1],"Frumento")
    truth(index)
    choose(index)
    eq(#coreCalls,1)
    eq(coreCalls[1].action,"type")
    eq(coreCalls[1].name,"WHEAT")
    eq(SmartAutoFill.enabled,true)
    eq(SmartAutoFill.preferredFillType,1)
end)
check("il prodotto selezionato e' indicato nella lista",function()
    reset()
    SmartAutoFill.preferredName="WHEAT"
    SmartAutoFill.preferredFillType=1
    menu:openProductMenu()
    local index,text=selectedProductOption(dialogs[1],"Frumento")
    truth(index)
    truth(text~="Frumento","la voce corrente deve essere riconoscibile")
end)
check("attivazione senza prodotto apre la scelta nel frame successivo",function()
    reset()
    menu:openMenu();choose(2)
    eq(#coreCalls,0)
    eq(menu.pendingMenu,"products")
    eq(#dialogs,1)
    advance()
    eq(#dialogs,2)
end)
check("attivazione con prodotto usa consoleOn",function()
    reset()
    SmartAutoFill.preferredName="WHEAT"
    SmartAutoFill.preferredFillType=1
    menu:openMenu();choose(2)
    eq(#coreCalls,1)
    eq(coreCalls[1].action,"on")
    eq(SmartAutoFill.enabled,true)
end)
check("arresto richiama consoleOff",function()
    reset()
    SmartAutoFill.enabled=true
    menu:openMenu();choose(3)
    eq(#coreCalls,1)
    eq(coreCalls[1].action,"off")
    eq(SmartAutoFill.enabled,false)
end)
check("annulla nel menu principale non cambia le impostazioni",function()
    reset()
    SmartAutoFill.enabled=true
    menu:openMenu();choose(nil);advance()
    eq(#coreCalls,0)
    eq(SmartAutoFill.enabled,true)
end)
check("annulla nella lista prodotti non sceglie un materiale",function()
    reset()
    menu:openProductMenu();choose(0);advance()
    eq(#coreCalls,0)
    eq(SmartAutoFill.preferredFillType,nil)
end)
check("indice fuori intervallo non richiama comandi del nucleo",function()
    reset()
    menu:openProductMenu();choose(999);advance()
    eq(#coreCalls,0)
    reset()
    menu:openMenu();choose(-1);advance()
    eq(#coreCalls,0)
end)
check("tasto ripetuto non apre un secondo modal",function()
    reset()
    menu:onAction(InputAction.SAF_OPEN_MENU,1)
    eq(#dialogs,1)
    menu:onAction(InputAction.SAF_OPEN_MENU,1)
    eq(#dialogs,1)
end)
check("rilascio del tasto non apre il menu",function()
    reset()
    menu:onAction(InputAction.SAF_OPEN_MENU,0)
    eq(#dialogs,0)
end)
check("altra GUI aperta impedisce l'apertura del menu",function()
    reset()
    ui.guiVisible=true
    menu:openMenu()
    eq(#dialogs,0)
end)
check("altro dialogo aperto impedisce l'apertura del menu",function()
    reset()
    ui.dialogVisible=true
    menu:openMenu()
    eq(#dialogs,0)
end)
check("chat o console riconosciute da getAllowsGuiDisplay bloccano il menu",function()
    reset()
    ui.allowsGui=false
    menu:openMenu()
    eq(#dialogs,0)
end)
check("dialogo accodato aspetta che la GUI torni disponibile",function()
    reset()
    menu:openMenu();choose(1)
    ui.guiVisible=true
    advance()
    eq(#dialogs,1)
    ui.guiVisible=false
    advance()
    eq(#dialogs,2)
end)
check("host multiplayer non puo' aprire il menu",function()
    reset()
    g_currentMission.missionDynamicInfo.isMultiplayer=true
    menu:openMenu()
    eq(#dialogs,0)
    eq(#coreCalls,0)
end)
check("OptionDialog assente non disabilita il nucleo",function()
    reset()
    SmartAutoFill.enabled=true
    local saved=OptionDialog
    OptionDialog=nil
    local ok=pcall(menu.openMenu,menu)
    OptionDialog=saved
    truth(ok)
    eq(SmartAutoFill.enabled,true)
    eq(SmartAutoFill.runtimeError,false)
    eq(#coreCalls,0)
end)
check("categoria BULK vuota non produce una scelta inventata",function()
    reset()
    g_fillTypeManager.bulk={}
    g_fillTypeManager.fillTypes={}
    menu:openProductMenu()
    eq(#coreCalls,0)
    eq(#dialogs,1)
    eq(#dialogs[1].options,1,"la lista vuota offre soltanto Chiudi")
    choose(1)
    eq(#coreCalls,0)
end)
check("callback di una vecchia mappa viene ignorato",function()
    reset()
    menu:openProductMenu()
    local oldDialog=dialogs[1]
    local index=selectedProductOption(oldDialog,"Frumento")
    menu:deleteMap()
    menu:loadMap()
    oldDialog.callback(index)
    eq(#coreCalls,0)
    eq(SmartAutoFill.preferredFillType,nil)
end)
check("deleteMap cancella transizioni in attesa e comandi",function()
    reset()
    menu:openMenu();choose(1)
    menu:deleteMap()
    advance()
    eq(#dialogs,1)
    eq(menu.pendingMenu,nil)
    eq(commands.safMenu,nil)
end)
check("binding ripristina il contesto di input precedente",function()
    local input=reset()
    inputContext="PAUSE_CONTEXT"
    menu:registerInput(input,"PLAYER")
    eq(inputContext,"PAUSE_CONTEXT")
    truth(#inputEvents>=1)
    local event=inputEvents[#inputEvents]
    eq(event.action,InputAction.SAF_OPEN_MENU)
    eq(event.target,menu)
    eq(event.context,"PLAYER")
end)
check("fine mappa rimuove soltanto gli eventi posseduti dal menu",function()
    local input=reset()
    menu:registerInput(input,"PLAYER")
    local other={}
    inputEvents[#inputEvents+1]={target=other,action=999}
    menu:deleteMap()
    truth(#g_inputBinding.removedIds>0)
    eq(#inputEvents,1)
    eq(inputEvents[1].target,other)
end)
check("hook di registrazione preserva il metodo nativo e ignora giocatori remoti",function()
    reset()
    local remote={player={isOwner=false}}
    local before=#inputEvents
    PlayerInputComponent.registerGlobalPlayerActionEvents(remote,"PLAYER")
    eq(remote.nativeRegistrations,1)
    eq(#inputEvents,before)
    local localInput={player=g_localPlayer}
    PlayerInputComponent.registerGlobalPlayerActionEvents(localInput,"PLAYER")
    eq(localInput.nativeRegistrations,1)
    truth(#inputEvents>before)
end)
check("console safMenu accoda l'apertura fino alla chiusura della console",function()
    reset()
    ui.allowsGui=false
    menu:consoleMenu()
    eq(#dialogs,0)
    eq(menu.pendingMenu,"main")
    advance()
    eq(#dialogs,0)
    ui.allowsGui=true
    advance()
    eq(#dialogs,1)
end)
check("input del giocatore bloccato non apre il menu",function()
    reset()
    g_localPlayer.inputComponent.locked=true
    menu:onAction(InputAction.SAF_OPEN_MENU,1)
    eq(#dialogs,0)
end)
check("errore del nucleo consente solo chiusura senza attivazioni",function()
    reset()
    SmartAutoFill.runtimeError=true
    menu:openMenu()
    eq(#dialogs,1)
    eq(#dialogs[1].options,1)
    choose(1)
    eq(#coreCalls,0)
    eq(SmartAutoFill.runtimeError,true)
end)
check("binding registrato separatamente nei contesti a piedi e su veicolo",function()
    local input=reset()
    menu:registerInput(input,"PLAYER")
    menu:registerInput(input,"VEHICLE")
    local contexts={}
    for _,event in ipairs(inputEvents) do contexts[event.context]=true end
    truth(contexts.PLAYER)
    truth(contexts.VEHICLE)
    eq(inputContext,"PREVIOUS_CONTEXT")
end)
check("ricreare lo stesso contesto sostituisce l'evento senza duplicarlo",function()
    local input=reset()
    menu:registerInput(input,"PLAYER")
    local before=#inputEvents
    menu:registerInput(input,"PLAYER")
    eq(#inputEvents,before)
    truth(#g_inputBinding.removedIds>0)
end)
check("catalogo modificato durante la scelta conserva il prodotto mostrato",function()
    reset()
    menu:openProductMenu()
    local index=selectedProductOption(dialogs[1],"Frumento")
    local changed={}
    for key,value in pairs(originalDescriptors) do changed[key]=value end
    changed[6]={index=6,name="MOD_AMARANTH",title="Amaranto mod"}
    g_fillTypeManager.fillTypes=changed
    g_fillTypeManager.bulk[6]=true
    choose(index)
    eq(#coreCalls,1)
    eq(coreCalls[1].name,"WHEAT","si conferma il prodotto visibile all'apertura")
end)
check("errore del binding ripristina il contesto senza disabilitare il nucleo",function()
    local input=reset()
    inputContext="SETTINGS_CONTEXT"
    local saved=g_inputBinding.registerActionEvent
    g_inputBinding.registerActionEvent=function() error("errore binding simulato") end
    local ok=pcall(menu.registerInput,menu,input,"PLAYER")
    g_inputBinding.registerActionEvent=saved
    truth(ok)
    eq(inputContext,"SETTINGS_CONTEXT")
    eq(SmartAutoFill.runtimeError,false)
end)

check("latte selezionabile dal menu e passato al nucleo",function()
    reset();menu:openProductMenu()
    local index=selectedProductOption(dialogs[1],"Latte")
    truth(index)
    choose(index)
    eq(coreCalls[1].action,"type");eq(coreCalls[1].name,"MILK")
    eq(SmartAutoFill.enabled,true)
end)
check("liquido mod nella categoria LIQUIDFOOD incluso senza elenco di nomi",function()
    reset()
    local changed={};for k,v in pairs(originalDescriptors) do changed[k]=v end
    changed[7]={index=7,name="MOD_JUICE",title="Succo mod"}
    g_fillTypeManager.fillTypes=changed;g_fillTypeManager.liquidFoods={[7]=true}
    local found=false
    for _,p in ipairs(menu:buildProducts()) do if p.name=="MOD_JUICE" then found=true end end
    truth(found)
end)
check("acqua e gasolio inclusi mentre pallet fisici restano esclusi",function()
    reset()
    local changed={};for k,v in pairs(originalDescriptors) do changed[k]=v end
    changed[7]={index=7,name="WATER",title="Acqua"}
    changed[8]={index=8,name="DIESEL",title="Gasolio"}
    g_fillTypeManager.fillTypes=changed
    local found={};for _,p in ipairs(menu:buildProducts()) do found[p.name]=true end
    truth(found.WATER);truth(found.DIESEL);eq(found.PHYSICAL_PALLET,nil)
end)
check("liquido mod nella categoria SLURRYTANK incluso",function()
    reset()
    local changed={};for k,v in pairs(originalDescriptors) do changed[k]=v end
    changed[7]={index=7,name="MOD_SLURRY",title="Liquame mod"}
    g_fillTypeManager.fillTypes=changed;g_fillTypeManager.slurry={[7]=true}
    local found=false
    for _,p in ipairs(menu:buildProducts()) do if p.name=="MOD_SLURRY" then found=true end end
    truth(found)
end)
check("menu mostra 60 secondi e unita' ancora in pausa",function()
    reset()
    SmartAutoFill.getPauseSummary=function() return 2,47 end
    menu:openMenu()
    truth(contains(dialogs[1].text,"60"));truth(contains(dialogs[1].text,"47"))
    SmartAutoFill.getPauseSummary=nil
end)


local nodes,nextNode={},100
getWorldTranslation=function(node) return unpack(nodes[node] or {0,0,0}) end
entityExists=function(node) return nodes[node]~=nil end
local function targetObject(name,supported,farm,x)
    local o={name=name,supported=supported,units={},farmId=farm or 1,nodes={},propertyState=VehiclePropertyState.OWNED,spec_trailer={}}
    for index in pairs(supported) do
        nextNode=nextNode+1;o.nodes[index]=nextNode;nodes[nextNode]={x or 0,1,0}
        o.units[index]={fillUnitIndex=index,capacity=10000}
    end
    function o:getName() return self.name end
    function o:getOwnerFarmId() return self.farmId end
    function o:getFillUnits() return self.units end
    function o:getFillUnitCapacity(index) return self.units[index].capacity end
    function o:getFillUnitExactFillRootNode(index) return self.nodes[index] end
    return o
end
local function addSlurryCatalog()
    local changed={};for k,v in pairs(originalDescriptors) do changed[k]=v end
    changed[6]={index=6,name="LIQUIDMANURE",title="Liquame"};g_fillTypeManager.fillTypes=changed
end
local function chooseTarget(name)
    local d=dialogs[#dialogs]
    for index,label in ipairs(d.options) do if contains(label,name) then choose(index);return end end
    error("mezzo non trovato "..name)
end
check("menu raggiunge elenco mezzi senza annidare finestre",function()
    reset()
    local o=targetObject("Cisterna latte",{[1]={[4]=true}})
    g_currentMission.vehicleSystem.vehicles={o}
    menu:openMenu();choose(4);eq(#dialogs,1);eq(menu.pendingMenu,"targets")
    advance();eq(#dialogs,2);truth(contains(dialogs[2].options[1],"Cisterna latte"))
end)
check("scelta specifica latte chiama il nucleo col mezzo e compartimento corretti",function()
    reset()
    local o=targetObject("Cisterna latte",{[1]={[4]=true}})
    g_currentMission.vehicleSystem.vehicles={o}
    menu:openTargetsMenu();chooseTarget("Cisterna latte");advance()
    choose(1);advance()
    eq(#dialogs[#dialogs].options,1);truth(contains(dialogs[#dialogs].options[1],"Latte"))
    choose(1)
    eq(coreCalls[#coreCalls].action,"assign");eq(coreCalls[#coreCalls].object,o)
    eq(coreCalls[#coreCalls].index,1);eq(coreCalls[#coreCalls].name,"MILK")
    eq(menu.pendingMenu,"targetOptions")
end)
check("menu configura latte liquami e sfuso senza alterare la scelta generale",function()
    reset();addSlurryCatalog()
    local milk=targetObject("Latte",{[1]={[4]=true}})
    local slurry=targetObject("Liquami",{[1]={[6]=true}})
    local wheat=targetObject("Sfuso",{[1]={[1]=true}})
    SmartAutoFill.preferredFillType=2;SmartAutoFill.preferredName="BARLEY"
    for _,o in ipairs({milk,slurry,wheat}) do
        local target={object=o,unitIndex=1,name=o.name}
        menu.selectedTarget=target;menu:openProductMenu(target);choose(1)
    end
    eq(SmartAutoFill:getSelection(milk,1),4)
    eq(SmartAutoFill:getSelection(slurry,1),6)
    eq(SmartAutoFill:getSelection(wheat,1),1)
    eq(SmartAutoFill.preferredFillType,2)
end)
check("elenco comprende solo unita' compatibili della fattoria corrente",function()
    reset()
    local owned=targetObject("Mio",{[1]={[1]=true}})
    local foreign=targetObject("Altra fattoria",{[1]={[4]=true}},2)
    local incompatible=targetObject("Senza prodotti",{[1]={[99]=true}})
    local fuelWithoutExact=targetObject("Motore senza nodo",{[1]={[4]=true}});fuelWithoutExact.nodes={}
    g_currentMission.vehicleSystem.vehicles={owned,foreign,incompatible,fuelWithoutExact}
    local list=menu:buildTargets();eq(#list,1);eq(list[1].object,owned)
end)
check("container gia' noto ai trigger viene incluso anche fuori dal registro veicoli",function()
    reset()
    local o=targetObject("Container a terra",{[1]={[1]=true}});o.nodes={}
    local t={fillableObjects={[17]={object=o,fillUnitIndex=1}}}
    SmartAutoFill.triggers[t]=true
    local list=menu:buildTargets();eq(#list,1);eq(list[1].object,o)
end)
check("due nodi e registro veicoli non duplicano una stessa unita'",function()
    reset()
    local o=targetObject("Container",{[1]={[1]=true}})
    g_currentMission.vehicleSystem.vehicles={o,o}
    SmartAutoFill.triggers[{fillableObjects={[1]={object=o,fillUnitIndex=1},[2]={object=o,fillUnitIndex=1}}}]=true
    eq(#menu:buildTargets(),1)
end)
check("piu' compartimenti sono righe separate con prodotti filtrati",function()
    reset();addSlurryCatalog()
    local o=targetObject("Cisterna doppia",{[1]={[4]=true},[2]={[6]=true}})
    g_currentMission.vehicleSystem.vehicles={o}
    local list=menu:buildTargets();eq(#list,2)
    eq(menu:buildProducts(list[1])[1].name,"MILK")
    eq(menu:buildProducts(list[2])[1].name,"LIQUIDMANURE")
end)
check("i mezzi vicini appaiono prima se sono disponibili le coordinate",function()
    reset()
    g_localPlayer.getPosition=function() return 0,0,0 end
    local far=targetObject("A lontano",{[1]={[1]=true}},1,200)
    local near=targetObject("Z vicino",{[1]={[1]=true}},1,5)
    g_currentMission.vehicleSystem.vehicles={far,near}
    local list=menu:buildTargets();eq(list[1].object,near);eq(list[1].distance,5)
end)
check("annullare il prodotto specifico non modifica nessuna scelta",function()
    reset()
    local o=targetObject("Cisterna",{[1]={[4]=true}})
    menu:openProductMenu({object=o,unitIndex=1,name=o.name});choose(0)
    eq(#coreCalls,0);eq(SmartAutoFill:getAssignment(o,1),nil)
end)
check("mezzo eliminato mentre si sceglie non riceve un'assegnazione",function()
    reset()
    local o=targetObject("Cisterna",{[1]={[4]=true}})
    menu:openProductMenu({object=o,unitIndex=1,name=o.name})
    o.isDeleted=true;choose(1)
    eq(#coreCalls,0);eq(menu.pendingMenu,"notice")
end)
check("cambio del riferimento selezionato non altera il destinatario del dialogo aperto",function()
    reset()
    local a=targetObject("Prima",{[1]={[4]=true}})
    local b=targetObject("Seconda",{[1]={[4]=true}})
    menu:openProductMenu({object=a,unitIndex=1,name=a.name})
    menu.selectedTarget={object=b,unitIndex=1,name=b.name}
    choose(1)
    eq(coreCalls[#coreCalls].object,a);eq(SmartAutoFill:getAssignment(b,1),nil)
end)
check("usa predefinito rimuove solo l'assegnazione del bersaglio",function()
    reset()
    local a=targetObject("Prima",{[1]={[4]=true}})
    local b=targetObject("Seconda",{[1]={[4]=true}})
    SmartAutoFill:setAssignment(a,1,"MILK");SmartAutoFill:setAssignment(b,1,"MILK")
    menu.selectedTarget={object=a,unitIndex=1,name=a.name};menu:openTargetMenu();choose(2)
    eq(SmartAutoFill:getAssignment(a,1),nil);truth(SmartAutoFill:getAssignment(b,1))
end)
check("solo assegnazioni elimina il predefinito ma conserva i prodotti specifici",function()
    reset()
    local o=targetObject("Latte",{[1]={[4]=true}});SmartAutoFill:setAssignment(o,1,"MILK")
    SmartAutoFill.preferredFillType=1;SmartAutoFill.preferredName="WHEAT"
    menu:openMenu();choose(5)
    eq(SmartAutoFill.preferredFillType,nil);eq(SmartAutoFill:getSelection(o,1),4)
end)
check("attiva con sole assegnazioni non richiede un prodotto generale",function()
    reset()
    local o=targetObject("Latte",{[1]={[4]=true}});SmartAutoFill:setAssignment(o,1,"MILK")
    SmartAutoFill:consoleOff();menu:openMenu();choose(2)
    eq(SmartAutoFill.enabled,true);eq(menu.pendingMenu,"main")
    eq(coreCalls[#coreCalls].action,"on")
end)
check("elenco vuoto offre una chiusura senza cambiare stato",function()
    reset();menu:openTargetsMenu()
    eq(#dialogs[1].options,1);choose(1);eq(#coreCalls,0)
end)
check("la chiusura della mappa libera il riferimento al mezzo selezionato",function()
    reset()
    menu.selectedTarget={object=targetObject("Latte",{[1]={[4]=true}}),unitIndex=1}
    menu:deleteMap();eq(menu.selectedTarget,nil)
end)

print("RISULTATO MENU: "..passed.."/"..count.." test simulati superati.")
if passed~=count then error("Sono falliti "..(count-passed).." test del menu.") end
