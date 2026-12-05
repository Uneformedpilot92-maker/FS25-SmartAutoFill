-- Test del controller con GUI nativa simulata. Non verificano il rendering FS25.
local native=dofile("tests/fixtures/native_core.lua")
local total,passed=0,0
local function eq(a,b) if a~=b then error("atteso "..tostring(b)..", ottenuto "..tostring(a),2) end end
local function truth(a) if not a then error("condizione falsa",2) end end
local function has(a,b) return type(a)=="string" and a:find(b,1,true)~=nil end
local function check(name,fn)
    total=total+1;local ok,reason=pcall(fn)
    if ok then passed=passed+1;print("OK FLEET "..total.." - "..name)
    else print("FAIL FLEET "..total.." - "..name..": "..tostring(reason)) end
end
function Class(class,super)
    setmetatable(class,{__index=super});class.superClass=function() return super end
    return {__index=class}
end
ScreenElement={}
function ScreenElement.new(_,mt) return setmetatable({isOpen=false},mt) end
function ScreenElement:onOpen() self.isOpen=true end
function ScreenElement:onClose() self.isOpen=false end
function ScreenElement:update(dt) self.nativeUpdates=(self.nativeUpdates or 0)+1 end
local function element()
    local e={state=1,visible=true,texts={}}
    function e:setText(v) self.text=v end
    function e:setTexts(v) self.texts=v end
    function e:setState(v,force) truth(force~=true);self.state=math.max(1,math.min(#self.texts,v)) end
    function e:getState() return self.state end
    function e:setVisible(v) self.visible=v end
    function e:setDisabled(v) self.disabled=v end
    function e:setImageFilename(v) self.filename=v end
    return e
end
local ids=dofile("tests/fixtures/fleet_controls.lua")
local loadCount,showCount,visible,dialogCount,saveCount,loaded=0,0,false,0,0,nil
local images={['base/photo.dds']=true,['mod/photo.dds']=true}
fileExists=function(path) return images[path]==true end
g_currentModName,g_currentModDirectory="FS25_SmartAutoFill","FS25_SmartAutoFill/"
g_languageShort="it"
g_gui={}
function g_gui:getIsGuiVisible() return visible end
function g_gui:getIsDialogVisible() return false end
function g_gui:loadGui(filename,name,controller)
    loadCount=loadCount+1;truth(has(filename,"gui/SmartAutoFillScreen.xml"))
    for _,id in ipairs(ids) do
        controller[id]=element()
        if id:find("Selector",1,true) then
            controller[id].leftButtonElement=element();controller[id].rightButtonElement=element()
        end
    end
    controller:onCreate();loaded=controller;return {}
end
function g_gui:showGui(name)
    showCount=showCount+1
    if name=="" then if loaded then loaded:onClose() end;visible=false
    else visible=true;loaded:onOpen() end
end
OptionDialog={show=function() dialogCount=dialogCount+1 end}
PlayerInputComponent={registerGlobalPlayerActionEvents=function() end}
InputAction={SAF_OPEN_MENU=99}
g_i18n={hasText=function() return false end}
local descriptors={
    [1]={index=1,name="WHEAT",title="Frumento"},[2]={index=2,name="BARLEY",title="Orzo"},
    [4]={index=4,name="MILK",title="Latte"},[5]={index=5,name="LIQUIDMANURE",title="Liquame"}
}
function g_fillTypeManager:getFillTypes() return descriptors end
function g_fillTypeManager:getIsFillTypeInCategory(index,category) return category=="BULK" and (index==1 or index==2) end
function g_fillTypeManager:getFillTypeTitleByIndex(index) return descriptors[index] and descriptors[index].title end
g_storeManager={getItemByXMLFilename=function(_,filename)
    if filename=="base/model.xml" then return {imageFilename="base/photo.dds"} end
    if filename=="mod/model.xml" then return {imageFilename="mod/photo.dds"} end
    if filename=="missing/model.xml" then return {imageFilename="missing/photo.dds"} end
end}
SmartAutoFillSettings={active=true,dirty=false,blocked=false}
function SmartAutoFillSettings:ensureLoaded() self.loadCalls=(self.loadCalls or 0)+1;return true end
function SmartAutoFillSettings:identity(object) return object and object.uniqueId end
function SmartAutoFillSettings:save()
    saveCount=saveCount+1
    self.savedDefault=SmartAutoFill.preferredName;self.savedAssignments=SmartAutoFill:countAssignments()
    if self.fail then return false,"Errore di scrittura simulato" end
    self.dirty=false;return true,"Impostazioni salvate per questa partita."
end
VehiclePropertyState={OWNED=17,LEASED=18,MISSION=19}
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillFleet.lua")
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillMenu.lua")
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillScreen.lua")
local manager=SmartAutoFillScreenManager
local function object(name,id,model,products,numUnits,farm)
    local o=native.object({name=name,farmId=farm});o.uniqueId=id;o.configFileName=model or "base/model.xml"
    o.supportedTypes=products or {[1]=true,[2]=true}
    o.propertyState=VehiclePropertyState.OWNED;o.spec_trailer={}
    for i=2,numUnits or 1 do o.units[i]={capacity=5000,level=0,fillType=0} end
    function o:getFillUnits() return self.units end
    function o:getFillUnitCapacity(i) return self.units[i].capacity end
    function o:getFillUnitExactFillRootNode(i) return 100+i end
    return o
end
local function reset(vehicles)
    if loaded and loaded.isOpen then loaded:onClickBack() end
    SmartAutoFill:deleteMap();SmartAutoFillMenu:deleteMap();manager:deleteMap()
    g_currentMission={vehicleSystem={vehicles=vehicles or {}},missionInfo={isMultiplayer=false},
        getFarmId=function() return 1 end,getAllowsGuiDisplay=function() return true end}
    g_localPlayer={inputComponent={locked=false}}
    g_languageShort="it";SmartAutoFill:loadMap();SmartAutoFillMenu:loadMap();manager:loadMap()
    saveCount,dialogCount=0,0;SmartAutoFillSettings.dirty,SmartAutoFillSettings.blocked,SmartAutoFillSettings.fail=false,false,false
end
local function open() truth(SmartAutoFillMenu:openMenu());truth(loaded.isOpen);return loaded end
local function choose(screen,name,isDefault)
    local products=isDefault and screen.defaultProducts or screen.products
    local selector=isDefault and screen.defaultSelector or screen.productSelector
    for i,p in ipairs(products) do
        if p.name==name then selector:setState(i+1);if isDefault then screen:onDefaultChanged() else screen:onProductChanged() end;return end
    end
    error("prodotto non disponibile "..name)
end
check("menu principale apre la schermata unica senza OptionDialog",function()
    reset({object("A","a")});open();eq(dialogCount,0)
end)
check("sfondi autonomi e frecce sono inizializzati al caricamento",function()
    reset({object("A","a")});local s=open()
    eq(s.panelBackground.filename,"FS25_SmartAutoFill/gui/white.dds")
    eq(s.card1.filename,"FS25_SmartAutoFill/gui/white.dds")
    eq(s.productSelector.leftButtonElement.text,"<");eq(s.productSelector.rightButtonElement.text,">")
end)
check("schede senza foto non accedono alle immagini del negozio",function()
    local original=g_storeManager.getItemByXMLFilename
    g_storeManager.getItemByXMLFilename=function() error("foto non devono essere richieste") end
    reset({object("A","a"),object("B","b")});local s=open();eq(#s.vehicles,2)
    eq(s.cardImage1,nil);eq(s.vehicleImage,nil);truth(has(s.cardCapacity1.text,"L"))
    g_storeManager.getItemByXMLFilename=original
end)
check("schede riportano i prodotti dei compartimenti e si aggiornano",function()
    local a=object("A","a");reset({a});local s=open()
    truth(has(s.cardProducts1.text,"Nessuno"));choose(s,"WHEAT");s:onApplyTarget()
    truth(has(s.cardProducts1.text,"Frumento"));eq(s.vehicleChoices.text,"Scelte specifiche: 1 / 1")
end)
check("modello assente dal negozio conserva la scheda configurabile",function()
    reset({object("A","a","unknown/model.xml")});local s=open();eq(#s.vehicles,1);eq(s.applyButton.disabled,false)
end)
check("container a terra e rimorchio sganciato non interrogano motrice",function()
    local a,b=object("A","a"),object("B","b");a.groundContainer=true;b.detached=true
    reset({a,b});local s=open();eq(#s.vehicles,2);eq(s.vehicles[1].object,a)
end)
check("due mezzi identici restano due schede con identita distinte",function()
    local a,b=object("Uguale","a"),object("Uguale","b");reset({a,b});local s=open();eq(#s.vehicles,2)
    s:onCard1();eq(s.vehicleId.text,"ID: a");s:onCard2();eq(s.vehicleId.text,"ID: b")
end)
check("compartimenti dello stesso oggetto sono una sola scheda",function()
    reset({object("A","a",nil,nil,2)});local s=open();eq(#s.vehicles,1);eq(#s.vehicles[1].units,2);eq(#s.unitSelector.texts,2)
end)
check("paginazione gestisce piu di quattro mezzi e i limiti",function()
    local v={};for i=1,6 do v[i]=object("Mezzo "..i,tostring(i)) end;reset(v);local s=open()
    truth(s.previousButton.disabled);eq(s.nextButton.disabled,false);s:onNext();eq(s.page,2)
    eq(s.card1.visible,true);eq(s.card3.visible,false);truth(s.nextButton.disabled)
    s:onCard2();eq(s.selectedIndex,6);s:onNext();eq(s.page,2);s:onPrevious();eq(s.page,1)
end)
check("mezzi di altre fattorie non sono configurabili",function()
    reset({object("A","a",nil,nil,nil,2)});local s=open();eq(#s.vehicles,0)
end)
check("elenco vuoto non avvia ne applica un prodotto a un mezzo",function()
    reset();local s=open();truth(s.applyButton.disabled);truth(s.unitSelector.disabled);truth(not s:onApplyTarget())
    s:onStart();eq(SmartAutoFill.enabled,false)
end)
check("cisterna latte propone solo prodotti supportati",function()
    reset({object("Latte","a",nil,{[4]=true})});local s=open();eq(#s.products,1);eq(s.products[1].name,"MILK")
end)
check("spostare le frecce non avvia prima di Applica",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT")
    eq(SmartAutoFill:getAssignment(a,1),nil);eq(SmartAutoFill.enabled,false);truth(s.targetDirty)
end)
check("Applica assegna solo il mezzo scelto e lo attiva",function()
    local a,b=object("A","a"),object("B","b");reset({a,b});local s=open();s:onCard2();choose(s,"BARLEY")
    truth(s:onApplyTarget());eq(SmartAutoFill:getAssignment(b,1).name,"BARLEY");eq(SmartAutoFill:getAssignment(a,1),nil)
    truth(SmartAutoFill.enabled)
end)
check("scelte latte liquame e sfuso coesistono nel menu",function()
    local a=object("A latte","a",nil,{[4]=true});local b=object("B liquame","b",nil,{[5]=true});local c=object("C sfuso","c")
    reset({a,b,c});local s=open();choose(s,"MILK");s:onApplyTarget();s:onCard2();choose(s,"LIQUIDMANURE");s:onApplyTarget()
    s:onCard3();choose(s,"WHEAT");s:onApplyTarget();eq(SmartAutoFill:countAssignments(),3)
    eq(SmartAutoFill:getAssignment(a,1).name,"MILK");eq(SmartAutoFill:getAssignment(b,1).name,"LIQUIDMANURE")
end)
check("cambiare compartimento indirizza il proprio indice",function()
    local a=object("A","a",nil,nil,2);reset({a});local s=open();s:onUnitChanged(2);choose(s,"BARLEY");s:onApplyTarget()
    eq(SmartAutoFill:getAssignment(a,1),nil);eq(SmartAutoFill:getAssignment(a,2).name,"BARLEY")
end)
check("salvare conferma i draft di prodotto specifico e predefinito",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");choose(s,"BARLEY",true)
    truth(s:onSave());eq(saveCount,1);eq(SmartAutoFillSettings.savedDefault,"BARLEY");eq(SmartAutoFillSettings.savedAssignments,1)
end)
check("salvare senza draft non attiva un automatismo fermo",function()
    reset({object("A","a")});local s=open();truth(s:onSave());eq(SmartAutoFill.enabled,false)
end)
check("errore di scrittura e mostrato nello stesso menu",function()
    reset();local s=open();SmartAutoFillSettings.fail=true;truth(not s:onSave());truth(has(s.messageText.text,"Errore"));truth(s.isOpen)
end)
check("torna al predefinito rimuove solo la scelta del compartimento",function()
    local a,b=object("A","a"),object("B","b");reset({a,b});SmartAutoFill:setAssignment(a,1,"WHEAT");SmartAutoFill:setAssignment(b,1,"BARLEY")
    local s=open();s.productSelector:setState(1);truth(s:onApplyTarget());eq(SmartAutoFill:getAssignment(a,1),nil)
    eq(SmartAutoFill:getAssignment(b,1).name,"BARLEY")
end)
check("nessun predefinito permette solo assegnazioni specifiche",function()
    local a=object("A","a");reset({a});SmartAutoFill:setAssignment(a,1,"WHEAT");SmartAutoFill:consoleType("BARLEY")
    local s=open();s.defaultSelector:setState(1);s:onApplyDefault();eq(SmartAutoFill.preferredName,nil)
    eq(SmartAutoFill:getAssignment(a,1).name,"WHEAT")
end)
check("Attiva applica prima le selezioni correnti",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");s:onStart();truth(SmartAutoFill.enabled)
    eq(SmartAutoFill:getAssignment(a,1).name,"WHEAT")
end)
check("Disattiva ferma il master conservando le assegnazioni",function()
    local a=object("A","a");reset({a});SmartAutoFill:setAssignment(a,1,"WHEAT");local s=open();s:onStop()
    eq(SmartAutoFill.enabled,false);eq(SmartAutoFill:getAssignment(a,1).name,"WHEAT")
end)
check("stato aggiornato non perde le selezioni in corso",function()
    reset({object("A","a")});local s=open();choose(s,"BARLEY");local state=s.productSelector:getState();s:update(600)
    eq(s.productSelector:getState(),state);truth(s.targetDirty);truth(s.nativeUpdates>0)
end)
check("mezzo venduto mentre il menu e aperto non riceve assegnazioni",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");a.isDeleted=true
    truth(not s:onApplyTarget());eq(SmartAutoFill:countAssignments(),0)
end)
check("aggiornare elenco elimina mezzi venduti e draft",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");a.isDeleted=true;s:onRefresh()
    eq(#s.vehicles,0);eq(s.targetDirty,false)
end)
check("chiudere scarta draft non applicati e libera riferimenti",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");s:onClickBack()
    eq(s.isOpen,false);eq(#s.vehicles,0);eq(SmartAutoFill:getAssignment(a,1),nil)
end)
check("riaprire riusa la GUI ma ricostruisce i dati della partita",function()
    reset({object("A","a")});local s=open();local count=loadCount;s:onClickBack()
    g_currentMission.vehicleSystem.vehicles={object("Nuovo","nuovo")};open();eq(loadCount,count);eq(s.vehicles[1].id,"nuovo")
end)
check("partita successiva non conserva schede della precedente",function()
    reset({object("A","a")});open();reset({object("B","b")});local s=open();eq(#s.vehicles,1);eq(s.vehicles[1].id,"b")
end)
check("GUI inglese usa etichette inglesi",function()
    reset();g_languageShort="en";local s=open();truth(has(s.titleText.text,"YOUR FLEET"));eq(s.saveButton.text,"Apply and save choices")
end)
check("stato di errore protegge applicazione specifica",function()
    reset({object("A","a")});SmartAutoFill.runtimeError=true;local s=open();truth(s.applyButton.disabled)
end)
check("trattori camion e mietitrebbie non compaiono anche se hanno fill unit",function()
    local a,b,c=object("Trattore","a"),object("Camion","b"),object("Mietitrebbia","c")
    a.spec_motorized={};b.spec_motorized={};c.spec_motorized={};c.spec_combine={}
    reset({a,b,c});eq(#open().vehicles,0)
end)
check("leasing e mezzi missione sono esclusi anche della stessa fattoria",function()
    local a,b,c=object("Leasing","a"),object("Missione","b"),object("Acquistato","c")
    a.propertyState=VehiclePropertyState.LEASED;b.propertyState=VehiclePropertyState.MISSION
    reset({a,b,c});local s=open();eq(#s.vehicles,1);eq(s.vehicles[1].object,c)
end)
check("seminatrici e pale non diventano rimorchi per avere capacita",function()
    local a,b=object("Seminatrice","a"),object("Pala","b")
    a.spec_sowingMachine={};b.spec_shovel={};reset({a,b});eq(#open().vehicles,0)
end)
check("container hooklift a terra senza spec_trailer resta visibile",function()
    local a=object("Container","a");a.spec_trailer=nil;a.spec_hookLiftContainer={}
    reset({a});eq(#open().vehicles,1)
end)
check("cisterna senza Trailer riconosciuta dalla categoria senza caricare foto",function()
    local a=object("Cisterna mod","a","tank/model.xml",{[4]=true});a.spec_trailer=nil
    local original=g_storeManager.getItemByXMLFilename
    g_storeManager.getItemByXMLFilename=function(_,filename)
        if filename=="tank/model.xml" then return {categoryNames={"BARRELS"},imageFilename="NON_LEGGERE"} end
        return original(g_storeManager,filename)
    end
    reset({a});local s=open();eq(#s.vehicles,1);eq(s.vehicles[1].image,nil)
    g_storeManager.getItemByXMLFilename=original
end)
check("stato proprieta sconosciuto non viene considerato acquisto",function()
    local a=object("Sconosciuto","a");a.propertyState=nil;reset({a});eq(#open().vehicles,0)
end)
check("getter proprieta prevale sul vecchio campo",function()
    local a=object("Ceduto","a");function a:getPropertyState() return VehiclePropertyState.LEASED end
    reset({a});eq(#open().vehicles,0)
end)
check("diventare in leasing a menu aperto impedisce una nuova scelta",function()
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");a.propertyState=VehiclePropertyState.LEASED
    truth(not s:onApplyTarget());eq(SmartAutoFill:getAssignment(a,1),nil)
end)
print(string.format("RISULTATO FLEET: %d/%d test simulati superati.",passed,total))
if passed~=total then error("test schermata falliti") end
