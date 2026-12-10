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
    setmetatable(class,{__index=super});class.superClass=function() return super end;class.class=function() return class end
    return {__index=class}
end
TabbedMenuFrameElement={}
function TabbedMenuFrameElement.new(_,mt) return setmetatable({},mt) end
function TabbedMenuFrameElement:onFrameOpen() end
function TabbedMenuFrameElement:onFrameClose() end
function TabbedMenuFrameElement:update(dt) self.nativeUpdates=(self.nativeUpdates or 0)+1 end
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
local loadCount,visible,dialogCount,saveCount,loaded=0,false,0,0,nil
local images={['base/photo.dds']=true,['mod/photo.dds']=true}
fileExists=function(path) return images[path]==true end
g_currentModName,g_currentModDirectory="FS25_SmartAutoFill","FS25_SmartAutoFill/"
g_languageShort="it"
g_gui={}
function g_gui:getIsGuiVisible() return visible end
function g_gui:getIsDialogVisible() return false end
function g_gui:loadGui(filename,name,controller,isFrame)
    loadCount=loadCount+1
    eq(filename,"FS25_SmartAutoFill/gui/SmartAutoFillPausePage.xml")
    eq(name,"SmartAutoFillPausePage");truth(isFrame)
    for _,id in ipairs(ids) do
        controller[id]=element()
        if id:find("Selector",1,true) then
            controller[id].leftButtonElement=element();controller[id].rightButtonElement=element()
        end
    end
    controller.titleText.text="Smart AutoFill"
    controller:onCreate();loaded=controller;return {}
end
local function newPauseMenu()
    local menu={frames={}, tabs={}, pagingElement={entries={}}}
    function menu:registerPage(frame, position, enabled)
        eq(self.frames[frame],nil);self.frames[frame]=enabled
    end
    function menu:unregisterPage(class)
        for frame in pairs(self.frames) do
            if frame:class()==class then
                self.frames[frame]=nil;self.tabs[frame]=nil
                return true
            end
        end
        return false
    end
    function menu:addPageTab(frame, file, uv, slice)
        if self.failTab then error("errore simulato di creazione scheda") end
        truth(self.frames[frame]);eq(file,"FS25_SmartAutoFill/gui/tabIcon.dds")
        local icon=g_overlayManager:getSliceInfoById(slice);truth(icon);eq(uv,icon.uvs)
        self.tabs[frame]=true
    end
    function menu.pagingElement:addElement(frame)
        self.entries[frame]={id=frame,title=""};frame.parent=self
    end
    function menu.pagingElement:removeElement(frame)
        self.entries[frame]=nil;frame.parent=nil
    end
    function menu.pagingElement:getPageById(id) return self.entries[id] end
    function menu.pagingElement:getPageIdByElement(frame) truth(self.entries[frame]);return frame end
    function menu.pagingElement:updateAbsolutePosition()
        if self.failLayout then error("errore simulato di posizionamento") end
    end
    function menu:updatePages()
        for frame,enabled in pairs(self.frames) do
            local page=self.pagingElement.entries[frame]
            truth(self.tabs[frame]);eq(page.title,"Smart AutoFill");page.enabled=enabled()
        end
    end
    function menu:goToPage(frame)
        truth(visible);truth(self.pagingElement.entries[frame].enabled)
        if self.currentPage then self.currentPage:onFrameClose() end
        self.currentPage=frame
        frame:onFrameOpen()
    end
    return menu
end
g_inGameMenu=newPauseMenu()
g_overlayManager={}
function g_overlayManager:getSliceInfoById(id)
    return self.safIcon and self.safIcon.id==id and self.safIcon or nil
end
function g_overlayManager:addTextureConfigFile(filename,prefix)
    eq(filename,"FS25_SmartAutoFill/gui/tabIcon.xml")
    self.safIcon={id=prefix .. ".saf_autofillPauseTab",filename="FS25_SmartAutoFill/gui/tabIcon.dds",
        uvs={0,0,0,1,1,0,1,1}}
end
function g_gui:showGui(name)
    if name=="" then
        local current=g_inGameMenu.currentPage
        if current then current:onFrameClose();g_inGameMenu.currentPage=nil end
        visible=false
    else
        eq(name,"InGameMenu");visible=true;g_inGameMenu:updatePages()
    end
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
FocusManager = {setFocus = function(self, element) self.current = element end}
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
    if visible then g_gui:showGui("") end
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
check("ESC mostra la scheda prima di usare la scorciatoia",function()
    reset({object("A","a")});local count=loadCount
    manager:update();truth(loaded~=nil);eq(loadCount,count+1)
    g_gui:showGui("InGameMenu");g_inGameMenu:goToPage(loaded)
    truth(loaded.isOpen);eq(loaded.vehicleName.text,"A");eq(dialogCount,0)
end)
check("lascio la partita e la scheda si disabilita senza trattenere i mezzi",function()
    reset({object("A","a")});local s=open()
    g_gui:showGui("");manager:deleteMap();g_inGameMenu:updatePages()
    truth(not g_inGameMenu.pagingElement.entries[s].enabled);eq(#s.vehicles,0)
end)
check("un nuovo menu di pausa riceve la scheda una volta sola",function()
    reset({object("B","b")});g_inGameMenu=newPauseMenu();local count=loadCount
    manager:update();manager:update();eq(loadCount,count+1)
    eq(open().vehicleName.text,"B")
end)
check("registra icona e scheda anche quando durante update manca g_currentModName",function()
    reset({object("A","a")});g_inGameMenu=newPauseMenu()
    g_overlayManager.safIcon=nil
    local modName=g_currentModName;g_currentModName=nil
    manager:update();g_currentModName=modName
    truth(g_overlayManager:getSliceInfoById("smartAutoFillGui.saf_autofillPauseTab"))
    eq(open().vehicleName.text,"A")
end)
check("errore nel tab rimuove la registrazione incompleta e lascia aprire ESC",function()
    reset({});g_inGameMenu=newPauseMenu();g_inGameMenu.failTab=true
    manager:update()
    eq(next(g_inGameMenu.frames),nil);eq(next(g_inGameMenu.tabs),nil)
    g_gui:showGui("InGameMenu");truth(visible)
end)
check("un errore dopo l'inserimento rimuove anche la pagina dal menu",function()
    reset({});g_inGameMenu=newPauseMenu();g_inGameMenu.pagingElement.failLayout=true
    manager:update()
    eq(next(g_inGameMenu.frames),nil);eq(next(g_inGameMenu.pagingElement.entries),nil)
    g_gui:showGui("InGameMenu");truth(visible)
    g_gui:showGui("");g_inGameMenu=newPauseMenu()
end)
check("menu principale apre la schermata unica senza OptionDialog",function()
    reset({object("A","a")});local s=open();eq(dialogCount,0);eq(FocusManager.current,s.row1)
end)
check("elenco mezzi: intestazioni localizzate e una sola riga selezionata",function()
    reset({object("A","a"),object("B","b")});local s=open()
    eq(s.titleText.text,"Smart AutoFill")
    eq(s.listVehicleColumn.text,"Mezzo");eq(s.listProductColumn.text,"Prodotti")
    truth(s.rowSelection1.visible);eq(s.rowSelection2.visible,false)
    s:onRow2();eq(s.selectedIndex,2)
    eq(s.rowSelection1.visible,false);truth(s.rowSelection2.visible)
end)
check("sfondi autonomi e frecce sono inizializzati al caricamento",function()
    reset({object("A","a")});local s=open()
    eq(s.headerIcon.filename,"FS25_SmartAutoFill/gui/tabIcon.dds")
    eq(s.row1.filename,"FS25_SmartAutoFill/gui/white.dds")
    eq(s.rowDivider1.filename,"FS25_SmartAutoFill/gui/white.dds")
    eq(s.productSelector.leftButtonElement.text,"<");eq(s.productSelector.rightButtonElement.text,">")
end)
check("schede senza foto non accedono alle immagini del negozio",function()
    local original=g_storeManager.getItemByXMLFilename
    g_storeManager.getItemByXMLFilename=function() error("foto non devono essere richieste") end
    reset({object("A","a"),object("B","b")});local s=open();eq(#s.vehicles,2)
    eq(s.rowImage1,nil);eq(s.vehicleImage,nil);truth(has(s.rowCapacity1.text,"L"))
    g_storeManager.getItemByXMLFilename=original
end)
check("schede riportano i prodotti dei compartimenti e si aggiornano",function()
    local a=object("A","a");reset({a});local s=open()
    truth(has(s.rowProducts1.text,"Nessuno"));choose(s,"WHEAT");s:onApplyTarget()
    truth(has(s.rowProducts1.text,"Frumento"));eq(s.vehicleChoices.text,"Scelte specifiche: 1 / 1")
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
    s:onRow1();eq(s:getTarget().object,a);s:onRow2();eq(s:getTarget().object,b)
end)
check("compartimenti dello stesso oggetto sono una sola scheda",function()
    reset({object("A","a",nil,nil,2)});local s=open();eq(#s.vehicles,1);eq(#s.vehicles[1].units,2);eq(#s.unitSelector.texts,2)
end)
check("paginazione mostra sei righe, mantiene il mezzo e nasconde quelle vuote",function()
    local vehicles = {}
    for i = 1, 8 do vehicles[i] = object("Mezzo " .. i, tostring(i)) end
    reset(vehicles)
    local s = open()
    truth(s.previousButton.disabled)
    eq(s.nextButton.disabled, false)
    truth(s.row6.visible)
    truth(s.rowSelection1.visible)
    s:onRow6()
    eq(s.selectedIndex, 6)
    truth(s.rowSelection6.visible)
    eq(s.rowSelection1.visible, false)
    s:onNext()
    eq(s.page, 2)
    eq(s.selectedIndex, 6)
    truth(s.row2.visible)
    eq(s.row3.visible, false)
    eq(s.rowSelection6.visible, false)
    truth(s.nextButton.disabled)
    s:onRow2()
    eq(s.selectedIndex, 8)
    truth(s.rowSelection2.visible)
    s:onNext()
    eq(s.page, 2)
    s:onPrevious()
    eq(s.page, 1)
    eq(s.rowSelection2.visible, false)
end)
check("riselezionare la stessa riga conserva la scelta in corso",function()
    reset({object("A", "a")})
    local s = open()
    choose(s,"WHEAT")
    local product = s.productSelector:getState()
    s:onRow1()
    eq(s.targetDirty,true)
    eq(s.productSelector:getState(),product)
end)
check("mezzi di altre fattorie non sono configurabili",function()
    reset({object("A","a",nil,nil,nil,2)});local s=open();eq(#s.vehicles,0)
end)
check("elenco vuoto non avvia ne applica un prodotto a un mezzo",function()
    reset();local s=open();truth(s.applyButton.disabled);truth(s.unitSelector.disabled);truth(not s:onApplyTarget());eq(FocusManager.current,s.refreshButton)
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
    local a,b=object("A","a"),object("B","b");reset({a,b});local s=open();s:onRow2();choose(s,"BARLEY")
    truth(s:onApplyTarget());eq(SmartAutoFill:getAssignment(b,1).name,"BARLEY");eq(SmartAutoFill:getAssignment(a,1),nil)
    truth(SmartAutoFill.enabled)
end)
check("scelte latte liquame e sfuso coesistono nel menu",function()
    local a=object("A latte","a",nil,{[4]=true});local b=object("B liquame","b",nil,{[5]=true});local c=object("C sfuso","c")
    reset({a,b,c});local s=open();choose(s,"MILK");s:onApplyTarget();s:onRow2();choose(s,"LIQUIDMANURE");s:onApplyTarget()
    s:onRow3();choose(s,"WHEAT");s:onApplyTarget();eq(SmartAutoFill:countAssignments(),3)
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
    local a=object("A","a");reset({a});local s=open();choose(s,"WHEAT");g_gui:showGui("")
    eq(s.isOpen,false);eq(#s.vehicles,0);eq(SmartAutoFill:getAssignment(a,1),nil)
end)
check("riaprire riusa la GUI ma ricostruisce i dati della partita",function()
    reset({object("A","a")});local s=open();local count=loadCount;g_gui:showGui("")
    g_currentMission.vehicleSystem.vehicles={object("Nuovo","nuovo")};open();eq(loadCount,count);eq(s.vehicles[1].object.uniqueId,"nuovo")
end)
check("partita successiva non conserva schede della precedente",function()
    reset({object("A","a")});open();reset({object("B","b")});local s=open();eq(#s.vehicles,1);eq(s.vehicles[1].object.uniqueId,"b")
end)
check("GUI inglese usa etichette inglesi",function()
    reset();g_languageShort="en";local s=open();eq(s.fleetTitle.text,"Your fleet");eq(s.saveButton.text,"Apply and save choices")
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
