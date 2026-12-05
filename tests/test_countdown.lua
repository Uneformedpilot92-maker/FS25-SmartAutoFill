-- Nessuna grafica reale: catturiamo le chiamate renderText e usiamo il timer
-- vero della mod sopra un piccolo motore fittizio. Non si modificano partite.
local native=dofile("tests/fixtures/native_core.lua")
local total,passed=0,0
local function eq(a,b) if a~=b then error("atteso "..tostring(b)..", ottenuto "..tostring(a),2) end end
local function truth(a) if not a then error("condizione falsa",2) end end
local function check(name,fn)
    total=total+1;local ok,reason=pcall(fn)
    if ok then passed=passed+1;print("OK HUD "..total.." - "..name)
    else print("FAIL HUD "..total.." - "..name..": "..tostring(reason)) end
end
VehiclePropertyState={OWNED=17,LEASED=18,MISSION=19}
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillFleet.lua")
RenderText={ALIGN_LEFT=1,ALIGN_RIGHT=2}
g_screenWidth,g_screenHeight=1920,1080
local draws,order,ui,alignment,color,bold,failRender,nativeCalls={}, {}, {}, 1, {1,1,1,1}, false,false,0
setTextAlignment=function(value) alignment=value end
setTextColor=function(r,g,b,a) color={r,g,b,a} end
setTextBold=function(value) bold=value end
renderText=function(x,y,size,caption)
    if failRender then error("errore grafico simulato") end
    order[#order+1]="text";draws[#draws+1]={x=x,y=y,size=size,caption=caption,alignment=alignment,color=color,bold=bold}
end
SpeedMeterDisplay={draw=function(display)
    nativeCalls=nativeCalls+1;order[#order+1]="native"
    if display.failNative then error("errore tachimetro nativo") end
    return 55
end}
g_gui={getIsGuiVisible=function() return ui.gui==true end,getIsDialogVisible=function() return ui.dialog==true end}
dofile("FS25_SmartAutoFill/scripts/SmartAutoFillCountdown.lua")
local indicator=SmartAutoFillCountdown
local function object(farm)
    local o=native.object({farmId=farm});o.propertyState=VehiclePropertyState.OWNED;o.spec_trailer={}
    return o
end
local function reset()
    SmartAutoFill:deleteMap();indicator:deleteMap()
    g_currentMission={missionInfo={isMultiplayer=false},getFarmId=function() return 1 end}
    SmartAutoFill:loadMap();indicator:loadMap();g_languageShort="it"
    draws,order,ui={}, {}, {};failRender=false;nativeCalls=0;alignment=1;color={1,1,1,1};bold=false
end
local function paused(o,seconds)
    truth(SmartAutoFill:setAssignment(o,1,"WHEAT"))
    SmartAutoFillUnloadGuard:track(o,1);SmartAutoFillUnloadGuard:markUnload(o,1)
    SmartAutoFillUnloadGuard.units[o][1].untilMs=SmartAutoFillUnloadGuard.nowMs+(seconds or 60)*1000
    return o
end
local function meter()
    local d={vehicle={},isVehicleDrawSafe=true,speedBg={y=0.04,height=232/1080},visible=true}
    function d:getPosition() return 0.97,0.04 end
    function d:getVisible() return self.visible end
    function d:scalePixelValuesToScreenVector(x,y) return x/1920,y/1080 end
    return d
end
check("hook conserva il disegno nativo e aggiunge una sola riga con ombra",function()
    reset();paused(object());eq(SpeedMeterDisplay.draw(meter()),55);eq(nativeCalls,1);eq(#draws,2)
    eq(order[1],"native");eq(draws[2].caption,"AutoFill 60 s");eq(draws[2].alignment,RenderText.ALIGN_RIGHT)
end)
check("il testo e sopra il tachimetro e usa la sua scala",function()
    reset();paused(object(),42);local d=meter();SpeedMeterDisplay.draw(d)
    local t=draws[2];eq(t.x,0.97);truth(t.y>d.speedBg.y+d.speedBg.height);eq(t.size,16/1080)
    eq(t.color[4],0.85);eq(t.bold,false)
end)
check("countdown 60 a 59 usa il timer reale senza un secondo orologio",function()
    reset();local o=paused(object());SmartAutoFill:update(1000);SpeedMeterDisplay.draw(meter())
    eq(draws[2].caption,"AutoFill 59 s");eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),59)
end)
check("disegnare piu volte non cambia tempo pausa o pending",function()
    reset();local o=paused(object(),37);local guard=SmartAutoFillUnloadGuard;local state=guard.units[o][1]
    local untilMs,nowMs,pending=state.untilMs,guard.nowMs,state.pending
    for i=1,8 do SpeedMeterDisplay.draw(meter()) end
    eq(state.untilMs,untilMs);eq(guard.nowMs,nowMs);eq(state.pending,pending)
end)
check("a zero l'indicatore scompare",function()
    reset();paused(object());SmartAutoFill:update(60000);SpeedMeterDisplay.draw(meter());eq(#draws,0)
end)
check("durante scarico aperto mostra lo stato senza promettere una scadenza",function()
    reset();local o=paused(object());o.dischargeState=1;SpeedMeterDisplay.draw(meter())
    eq(draws[2].caption,"AutoFill: scarico")
end)
check("piu compartimenti in pausa mostrano massimo e numero",function()
    reset();paused(object(),20);paused(object(),48);SpeedMeterDisplay.draw(meter())
    eq(draws[2].caption,"AutoFill max 48 s (2)")
end)
check("il container a terra non richiede la motrice controllata",function()
    reset();local o=object();o.spec_trailer=nil;o.spec_hookLiftContainer={};o.groundContainer=true
    paused(o,31);SpeedMeterDisplay.draw(meter());eq(draws[2].caption,"AutoFill 31 s")
end)
check("non mostra pause di trattori leasing o altre fattorie",function()
    reset();local a=paused(object(),50);a.spec_motorized={}
    local b=paused(object(),40);b.propertyState=VehiclePropertyState.LEASED
    local c=object(2);SmartAutoFillUnloadGuard:track(c,1);SmartAutoFillUnloadGuard:markUnload(c,1)
    SpeedMeterDisplay.draw(meter());eq(#draws,0)
end)
check("unita senza prodotto o con prodotto non supportato sono escluse",function()
    reset();local o=paused(object());SmartAutoFill.assignments[o]=nil;SpeedMeterDisplay.draw(meter());eq(#draws,0)
    SmartAutoFill.preferredFillType=4;SpeedMeterDisplay.draw(meter());eq(#draws,0)
end)
check("autofill fermo non mostra il countdown ma conserva la pausa",function()
    reset();local o=paused(object(),30);SmartAutoFill:consoleOff();SpeedMeterDisplay.draw(meter())
    eq(#draws,0);eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),30)
end)
check("menu e dialoghi nascondono l'indicatore",function()
    reset();paused(object());ui.gui=true;SpeedMeterDisplay.draw(meter());eq(#draws,0)
    ui.gui=false;ui.dialog=true;SpeedMeterDisplay.draw(meter());eq(#draws,0)
end)
check("tachimetro nascosto o non pronto non disegna testo",function()
    reset();paused(object());local d=meter();d.visible=false;SpeedMeterDisplay.draw(d);eq(#draws,0)
    d.visible=true;d.isVehicleDrawSafe=false;SpeedMeterDisplay.draw(d);eq(#draws,0)
end)
check("a piedi non aggiunge un pannello",function()
    reset();paused(object());local d=meter();d.vehicle=nil;SpeedMeterDisplay.draw(d);eq(#draws,0)
end)
check("coordinate non finite vengono ignorate",function()
    reset();paused(object());local d=meter();d.speedBg.y=0/0;SpeedMeterDisplay.draw(d);eq(#draws,0);eq(indicator.failed,false)
end)
check("cambi di scala restano nei limiti dello schermo",function()
    reset();paused(object());local d=meter();d.speedBg.y=0.96
    function d:scalePixelValuesToScreenVector() return 0,2 end
    SpeedMeterDisplay.draw(d);truth(draws[2].y+draws[2].size<=0.97);truth(draws[2].size<=0.024)
end)
check("ripristina i normali colori e allineamento dopo il testo",function()
    reset();paused(object());SpeedMeterDisplay.draw(meter());eq(alignment,RenderText.ALIGN_LEFT);eq(color[4],1)
end)
check("errore grafico disabilita solo l'indicatore e non il carico",function()
    reset();local o=paused(object(),30);failRender=true;SpeedMeterDisplay.draw(meter())
    truth(indicator.failed);truth(SmartAutoFill.enabled);eq(SmartAutoFillUnloadGuard:remainingSeconds(o,1),30)
    failRender=false;SpeedMeterDisplay.draw(meter());eq(nativeCalls,2);eq(#draws,0)
end)
check("errore nativo non viene nascosto dall'hook HUD",function()
    reset();paused(object());local d=meter();d.failNative=true;truth(not pcall(SpeedMeterDisplay.draw,d))
    eq(indicator.failed,false)
end)
check("cambio partita disattiva il vecchio indicatore",function()
    reset();paused(object());indicator:deleteMap();SpeedMeterDisplay.draw(meter());eq(#draws,0)
end)
check("stato scarico inglese e tradotto",function()
    reset();g_languageShort="en";local o=paused(object());o.dischargeState=1;SpeedMeterDisplay.draw(meter())
    eq(draws[2].caption,"AutoFill: unloading")
end)
print(string.format("RISULTATO HUD: %d/%d test simulati superati.",passed,total))
if passed~=total then error("test countdown falliti") end
