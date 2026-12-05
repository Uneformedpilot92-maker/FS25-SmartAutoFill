-- XML e filesystem SOLO in memoria: questi test non toccano salvataggi FS25.
local native = dofile("tests/fixtures/native_core.lua")
local total, passed = 0, 0
local function eq(a,b) if a~=b then error("atteso "..tostring(b)..", ottenuto "..tostring(a),2) end end
local function truth(a) if not a then error("condizione falsa",2) end end
local function check(name,fn)
    total=total+1;local ok,reason=pcall(fn)
    if ok then passed=passed+1;print("OK SETTINGS "..total.." - "..name)
    else print("FAIL SETTINGS "..total.." - "..name..": "..tostring(reason)) end
end
local function clone(value)
    if type(value)~="table" then return value end
    local copy={};for k,v in pairs(value) do copy[k]=clone(v) end;return copy
end
local files, calls, failLoad, failCreate, failSave, closes = {}, {}, false, false, false, 0
fileExists=function(path) return files[path]~=nil end
XMLFile={}
local function xmlObject(path,data)
    local xml={path=path,data=clone(data)}
    function xml:getString(k) local v=self.data[k];return type(v)=="string" and v or nil end
    function xml:getInt(k) local v=self.data[k];return type(v)=="number" and v%1==0 and v or nil end
    function xml:setString(k,v) eq(type(v),"string");self.data[k]=v end
    function xml:setInt(k,v) eq(type(v),"number");eq(v%1,0);self.data[k]=v end
    function xml:iterate(prefix,fn)
        local i=0
        while self.data[prefix.."("..i..")#vehicleId"]~=nil do fn(i,prefix.."("..i..")");i=i+1 end
    end
    function xml:delete() closes=closes+1 end
    function xml:save()
        if failSave then return false end
        files[self.path]=clone(self.data);calls[#calls+1]=self.path;return true
    end
    return xml
end
function XMLFile.load(_,path) if failLoad then return nil end;return xmlObject(path,files[path]) end
function XMLFile.create(_,path,root) if failCreate then return nil end;eq(root,"smartAutoFill");return xmlObject(path,{}) end
Mission00={onStartMission=function(self) self.nativeStarts=(self.nativeStarts or 0)+1 end}
FSCareerMissionInfo={saveToXMLFile=function(self) self.nativeSaves=(self.nativeSaves or 0)+1 end}
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillSettings.lua")
local settings=SmartAutoFillSettings
local function object(id,options)
    local o=native.object(options);o.uniqueId=id;o.configFileName="mods/tank/model.xml"
    function o:getUniqueId() return self.uniqueId end
    return o
end
local function reset(vehicles,path,keepFiles)
    SmartAutoFill:deleteMap();settings:deleteMap()
    if not keepFiles then files={} end
    calls={};failLoad,failCreate,failSave=false,false,false;closes=0
    g_currentMission={missionInfo={savegameDirectory=path or "savegame20",isMultiplayer=false,isValid=true},
        vehicleSystem={vehicles=vehicles or {}},getFarmId=function() return 1 end}
    SmartAutoFill:loadMap();settings:loadMap()
end
local function start() Mission00.onStartMission(g_currentMission);settings:update(1) end
local function row(data,i,id,unit,product,model,farm)
    local k="smartAutoFill.assignment("..i..")"
    data[k.."#vehicleId"],data[k.."#unit"],data[k.."#product"]=id,unit,product
    data[k.."#model"],data[k.."#farmId"]=model or "mods/tank/model.xml",farm or 1
end
local function put(data) files[settings:getPath()]=data end
local function roundtrip()
    local a,b=object("id-a"),object("id-b")
    a.supportedTypes={[1]=true,[4]=true};b.supportedTypes={[1]=true,[5]=true}
    reset({a,b});start();SmartAutoFill:consoleType("WHEAT")
    truth(SmartAutoFill:setAssignment(a,1,"MILK"));truth(SmartAutoFill:setAssignment(b,1,"LIQUIDMANURE"))
    truth(settings:save());return a,b
end
check("partita nuova parte ferma e senza impostazioni",function()
    reset();start();truth(settings.restored);eq(SmartAutoFill.enabled,false);eq(SmartAutoFill:countAssignments(),0)
end)
check("XML contiene nomi prodotti, UUID, modello, fattoria e compartimento",function()
    roundtrip();local data=files[settings:getPath()]
    eq(data["smartAutoFill#format"],1);eq(data["smartAutoFill#defaultProduct"],"WHEAT")
    eq(data["smartAutoFill.assignment(0)#vehicleId"],"id-a")
    eq(data["smartAutoFill.assignment(0)#product"],"MILK")
    eq(data["smartAutoFill.assignment(1)#product"],"LIQUIDMANURE")
    eq(data["smartAutoFill.assignment(1)#unit"],1);eq(data["smartAutoFill#enabled"],nil)
end)
check("ricaricamento distingue due cisterne dello stesso nome e riparte OFF",function()
    roundtrip();local a,b=object("id-a"),object("id-b");a.supportedTypes={[4]=true};b.supportedTypes={[5]=true}
    reset({b,a},nil,true);start();eq(SmartAutoFill:getAssignment(a,1).name,"MILK")
    eq(SmartAutoFill:getAssignment(b,1).name,"LIQUIDMANURE");eq(SmartAutoFill.preferredName,"WHEAT");eq(SmartAutoFill.enabled,false)
end)
check("indici FillType modificati vengono risolti dai nomi",function()
    roundtrip();local a=object("id-a");a.supportedTypes={[44]=true}
    local original=g_fillTypeManager.getFillTypeIndexByName
    g_fillTypeManager.getFillTypeIndexByName=function(self,name) if name=="MILK" then return 44 end;return original(self,name) end
    reset({a},nil,true);start();eq(SmartAutoFill:getAssignment(a,1).fillType,44)
    g_fillTypeManager.getFillTypeIndexByName=original
end)
check("un rimorchio comprato uguale non eredita le scelte del venduto",function()
    roundtrip();reset({object("nuovo-id")},nil,true);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("stesso UUID con modello diverso viene ignorato",function()
    roundtrip();local a=object("id-a");a.configFileName="mods/other.xml"
    reset({a},nil,true);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("cambio proprietario esclude la scelta salvata",function()
    roundtrip();local a=object("id-a",{farmId=2});a.supportedTypes={[4]=true}
    reset({a},nil,true);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("prodotto mancante o incompatibile non viene applicato",function()
    local a=object("a");reset({a});local data={["smartAutoFill#format"]=1}
    row(data,0,"a",1,"UNICORN");row(data,1,"a",2,"MILK");put(data);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("compartimento eliminato viene ignorato",function()
    local a=object("a");reset({a});local data={["smartAutoFill#format"]=1};row(data,0,"a",9,"WHEAT");put(data);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("duplicati di UUID nel mondo non sono assegnati",function()
    local a,b=object("a"),object("a");reset({a,b});local data={["smartAutoFill#format"]=1}
    row(data,0,"a",1,"WHEAT");put(data);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("due righe per la stessa unita non hanno un vincitore arbitrario",function()
    local a=object("a");reset({a});local data={["smartAutoFill#format"]=1}
    row(data,0,"a",1,"WHEAT");row(data,1,"a",1,"BARLEY");put(data);start();eq(SmartAutoFill:countAssignments(),0)
end)
check("piu compartimenti dello stesso mezzo restano distinti",function()
    local a=object("a");a.units[2]={capacity=4000,level=0,fillType=0};reset({a})
    local data={["smartAutoFill#format"]=1};row(data,0,"a",1,"WHEAT");row(data,1,"a",2,"BARLEY");put(data);start()
    eq(SmartAutoFill:getAssignment(a,1).name,"WHEAT");eq(SmartAutoFill:getAssignment(a,2).name,"BARLEY")
end)
check("file XML illeggibile viene protetto senza sovrascriverlo",function()
    reset();put({original=true});failLoad=true;start();truth(settings.blocked)
    truth(not settings:save());eq(#calls,0);truth(files[settings:getPath()].original)
end)
check("formato futuro e vecchio senza versione vengono protetti",function()
    for _,data in ipairs({{["smartAutoFill#format"]=99},{}}) do
        reset();put(data);start();truth(settings.blocked);truth(not settings:save());eq(#calls,0)
    end
end)
check("API XML mancante protegge un file esistente",function()
    reset();put({["smartAutoFill#format"]=1});local saved=XMLFile;XMLFile=nil;start();XMLFile=saved
    truth(settings.blocked);eq(#calls,0)
end)
check("errore XML chiude comunque il documento",function()
    reset();put({["smartAutoFill#format"]=99});start();eq(closes,1)
end)
check("impostazioni di altre partite restano separate",function()
    roundtrip();reset({},"savegame21",true);start();eq(SmartAutoFill.preferredName,nil);eq(SmartAutoFill:countAssignments(),0)
end)
check("nuova carriera nello stesso slot non eredita il vecchio predefinito",function()
    roundtrip();reset({},nil,true);g_currentMission.missionInfo.isValid=false;start()
    eq(SmartAutoFill.preferredName,nil);eq(SmartAutoFill:countAssignments(),0)
    eq(#calls,0);truth(not settings:save())
    g_currentMission.missionInfo.isValid=true;FSCareerMissionInfo.saveToXMLFile(g_currentMission.missionInfo)
    eq(files[settings:getPath()]["smartAutoFill#defaultProduct"],nil)
end)
check("il primo comando ripristina prima le scelte e poi modifica il predefinito",function()
    roundtrip();local a=object("id-a");a.supportedTypes={[4]=true};reset({a},nil,true)
    SmartAutoFill:consoleType("BARLEY");truth(settings.restored);eq(SmartAutoFill:getAssignment(a,1).name,"MILK")
    eq(SmartAutoFill.preferredName,"BARLEY");start();eq(SmartAutoFill.preferredName,"BARLEY")
end)
check("safOn puo attivare scelte ripristinate senza predefinito",function()
    local a=object("a");reset({a});local data={["smartAutoFill#format"]=1};row(data,0,"a",1,"WHEAT");put(data)
    SmartAutoFill:consoleOn();truth(SmartAutoFill.enabled);eq(SmartAutoFill.preferredName,nil)
end)
check("normale salvataggio conserva la chiamata nativa e salva le preferenze",function()
    reset();start();SmartAutoFill:consoleType("WHEAT");FSCareerMissionInfo.saveToXMLFile(g_currentMission.missionInfo)
    eq(g_currentMission.missionInfo.nativeSaves,1);eq(#calls,1);eq(settings.dirty,false)
end)
check("salvataggio prima dell'avvio non scrive preferenze parziali",function()
    reset();FSCareerMissionInfo.saveToXMLFile(g_currentMission.missionInfo);eq(#calls,0)
end)
check("missionInfo non valida non salva le scelte dopo il tentativo nativo",function()
    reset();start();g_currentMission.missionInfo.isValid=false
    FSCareerMissionInfo.saveToXMLFile(g_currentMission.missionInfo)
    eq(#calls,0);eq(g_currentMission.missionInfo.nativeSaves,1);truth(not settings:save())
end)
check("salvataggio di un'altra missionInfo non viene intercettato",function()
    reset();start();FSCareerMissionInfo.saveToXMLFile({savegameDirectory="altro"});eq(#calls,0)
end)
check("uscire senza salvare non scrive il file",function()
    reset();start();SmartAutoFill:consoleType("WHEAT");settings:deleteMap();eq(#calls,0)
end)
check("nuova carriera richiede una cartella di salvataggio",function()
    reset();g_currentMission.missionInfo.savegameDirectory=nil;start();truth(not settings:save());eq(#calls,0)
    g_currentMission.missionInfo.savegameDirectory="savegameNuovo";truth(settings:save());eq(#calls,1)
end)
check("errore di creazione o scrittura lascia la scelta da salvare",function()
    reset();start();SmartAutoFill:consoleType("WHEAT");failCreate=true;truth(not settings:save());truth(settings.dirty)
    failCreate=false;failSave=true;truth(not settings:save());truth(settings.dirty);eq(#calls,0)
end)
check("mezzo senza UUID rimane valido in sessione ma non e associato per nome",function()
    local a=object(nil);reset({a});start();truth(SmartAutoFill:setAssignment(a,1,"WHEAT"));truth(settings:save())
    eq(files[settings:getPath()]["smartAutoFill.assignment(0)#vehicleId"],nil);truth(settings.dirty)
end)
check("un comando rifiutato non segnala scelte nuove da salvare",function()
    local a=object("a");reset({a});start()
    SmartAutoFill:consoleType("UNICORN");eq(settings.dirty,false)
    truth(not SmartAutoFill:setAssignment(a,1,"MILK"));eq(settings.dirty,false)
end)
check("il salvataggio non cambia stato attivo o pause",function()
    local a=object("a");reset({a});start();SmartAutoFill:setAssignment(a,1,"WHEAT")
    SmartAutoFillUnloadGuard:observe(a,1);a.units[1].level=100;SmartAutoFillUnloadGuard:observe(a,1)
    a.units[1].level=0;SmartAutoFillUnloadGuard:observe(a,1)
    local seconds=SmartAutoFillUnloadGuard:remainingSeconds(a,1)
    truth(settings:save());truth(SmartAutoFill.enabled);eq(SmartAutoFillUnloadGuard:remainingSeconds(a,1),seconds)
end)
check("ripristino delle scelte non carica prima dell'attivazione",function()
    local a=object("a");reset({a});local t=native.trigger({object=a})
    local data={["smartAutoFill#format"]=1};row(data,0,"a",1,"WHEAT");put(data);start()
    native.tick(t,1);eq(t.started,0);SmartAutoFill:consoleOn();native.tick(t,1);eq(t.started,1)
end)
check("master e temporizzatori non compaiono nel file",function()
    roundtrip();for k in pairs(files[settings:getPath()]) do
        truth(not string.find(k,"enabled",1,true));truth(not string.find(k,"pause",1,true));truth(not string.find(k,"untilMs",1,true))
    end
end)
check("multiplayer non ripristina e non salva preferenze",function()
    reset();g_currentMission.missionInfo.isMultiplayer=true;settings:loadMap();start()
    eq(settings.active,false);truth(not settings:save());eq(#calls,0)
end)
print(string.format("RISULTATO SETTINGS: %d/%d test simulati superati.",passed,total))
if passed~=total then error("test impostazioni falliti") end
