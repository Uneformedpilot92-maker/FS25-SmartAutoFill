-- Filtro della lista, separato dal caricamento: una fill unit da sola non
-- identifica un rimorchio (anche un trattore possiede serbatoi Diesel/AdBlue).
SmartAutoFillFleet = {}
local CATEGORIES = {
    TRAILERS=true, AUGERWAGONS=true, TRAILERSCHANGINGSYSTEM=true,
    BARRELS=true, WATERTANKS=true, WATERTRAILERS=true, FUELTRAILERS=true,
    SLURRYTANKS=true, SLURRYTANKSSTORAGE=true
}
function SmartAutoFillFleet:isOwnedTransport(object)
    local mission = g_currentMission
    if object == nil or object.isDeleted or object.isDeleting or mission == nil
        or type(mission.getFarmId) ~= "function" or type(object.getOwnerFarmId) ~= "function"
        or object:getOwnerFarmId() ~= mission:getFarmId() then return false end
    -- Stessa fattoria non significa acquisto: i mezzi in leasing/missione
    -- hanno uno stato di proprieta distinto. Non indoviniamo stati sconosciuti.
    if VehiclePropertyState == nil or VehiclePropertyState.OWNED == nil then return false end
    local property = object.propertyState
    if type(object.getPropertyState) == "function" then property = object:getPropertyState() end
    if property ~= VehiclePropertyState.OWNED then return false end
    if object.spec_motorized ~= nil or object.spec_locomotive ~= nil then return false end
    -- Escludiamo attrezzi di lavoro e contenitori di consumo che possono avere
    -- categorie generiche. Un container hooklift conserva la propria identita.
    if object.spec_hookLiftContainer ~= nil then return true end
    if object.spec_sowingMachine ~= nil or object.spec_planter ~= nil or object.spec_combine ~= nil
        or object.spec_baler ~= nil or object.spec_shovel ~= nil or object.spec_treePlanter ~= nil then return false end
    if object.spec_trailer ~= nil or object.spec_waterTrailer ~= nil or object.spec_fuelTrailer ~= nil
        or object.spec_manureBarrel ~= nil then return true end
    -- Alcune cisterne non hanno la specializzazione Trailer. Le riconosciamo
    -- dalle categorie native dell'articolo, senza leggere/caricare fotografie.
    local item
    if g_storeManager ~= nil and type(g_storeManager.getItemByXMLFilename) == "function"
        and type(object.configFileName) == "string" then
        item = g_storeManager:getItemByXMLFilename(object.configFileName)
    end
    for _, category in ipairs(item and item.categoryNames or {}) do
        if type(category) == "string" and CATEGORIES[string.upper(category)] then return true end
    end
    local category = item and item.categoryName
    return type(category) == "string" and CATEGORIES[string.upper(category)] == true
end
function SmartAutoFillFleet:isUnitListed(object, index)
    return self:isOwnedTransport(object) and SmartAutoFill:canConfigureUnit(object, index)
end
