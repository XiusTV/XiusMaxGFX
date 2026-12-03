local addonName, ns = ...
local NS = ns

--[[
    Fog / view-distance preset helpers (Forever 16001).
    When horizonStart >= farclip, zone transitions disable horizon fog blending
    and distant terrain washes out. Keep horizonStart strictly below farclip.
]]

NS.Fog = NS.Fog or {}
local Fog = NS.Fog

-- Cap horizon fog start at this fraction of farclip (never reach equality).
Fog.MAX_RATIO = 0.40
-- Minimum gap between farclip and horizonStart (yards).
Fog.MIN_GAP = 40
-- Debounce for ZONE_CHANGED_NEW_AREA fog re-sync (seconds).
Fog.ZONE_DEBOUNCE = 0.25

Fog.NAMES = Fog.NAMES or {
    "farclip",
    "RAIDfarclip",
    "horizonClip",
    "RAIDhorizonClip",
    "horizonStart",
    "RAIDhorizonStart",
}

Fog.START_NAMES = Fog.START_NAMES or {
    horizonStart = "farclip",
    RAIDhorizonStart = "RAIDfarclip",
}

-- horizonStart must stay below farclip so WoW keeps atmospheric haze.
function NS.SafeHorizonStart(farclip, horizonStart)
    farclip = tonumber(farclip)
    horizonStart = tonumber(horizonStart)
    if not farclip or farclip <= 0 then
        return horizonStart
    end
    if not horizonStart then
        return nil
    end
    local gap = Fog.MIN_GAP
    local ratioCap = farclip * (Fog.MAX_RATIO or 0.40)
    local gapCap = farclip - gap
    if gapCap < gap then
        gapCap = farclip * 0.5
    end
    local maxStart = ratioCap
    if gapCap < maxStart then
        maxStart = gapCap
    end
    if maxStart < 1 then
        maxStart = 1
    end
    if horizonStart > maxStart then
        return math.floor(maxStart + 0.5)
    end
    return horizonStart
end

-- Clamp a single fog-related write against its companion farclip (live or provided).
function NS.SanitizeFogCVar(name, value, farclipHint)
    if type(name) ~= "string" then
        return value
    end
    local companion = Fog.START_NAMES[name]
    if not companion then
        return value
    end
    local farclip = tonumber(farclipHint)
    if not farclip and NS.GetCVarNumber then
        farclip = NS.GetCVarNumber(companion, nil)
    end
    if not farclip then
        local menu = NS.MENU_GRAPHICS
        local db = NS.db
        local row = menu and db and (menu[db.profile] or menu[db.baseProfile] or menu.ultimate)
        farclip = row and tonumber(row[companion])
    end
    local safe = NS.SafeHorizonStart(farclip, value)
    if safe == nil then
        return value
    end
    return safe
end

-- Rewrite horizonStart / RAIDhorizonStart inside a preset or feature bundle table.
function NS.SanitizeFogBundle(bundle)
    if type(bundle) ~= "table" then
        return bundle
    end
    if bundle.horizonStart ~= nil and bundle.farclip ~= nil then
        bundle.horizonStart = NS.SafeHorizonStart(bundle.farclip, bundle.horizonStart)
    end
    if bundle.RAIDhorizonStart ~= nil then
        local raidFar = bundle.RAIDfarclip or bundle.farclip
        bundle.RAIDhorizonStart = NS.SafeHorizonStart(raidFar, bundle.RAIDhorizonStart)
    end
    return bundle
end

function NS.SanitizeAllFogPresets()
    local menus = NS.MENU_GRAPHICS
    if type(menus) == "table" then
        for _, bundle in pairs(menus) do
            NS.SanitizeFogBundle(bundle)
        end
    end
    local features = NS.FEATURES
    if type(features) == "table" then
        for i = 1, #features do
            local feature = features[i]
            if feature then
                NS.SanitizeFogBundle(feature.ultimate)
                NS.SanitizeFogBundle(feature.balance)
                NS.SanitizeFogBundle(feature.low)
                NS.SanitizeFogBundle(feature.off)
                if type(feature.offByBase) == "table" then
                    for _, bundle in pairs(feature.offByBase) do
                        NS.SanitizeFogBundle(bundle)
                    end
                end
            end
        end
    end
    if type(NS.FALLBACK_CVARS) == "table" then
        NS.SanitizeFogBundle(NS.FALLBACK_CVARS)
    end
end

local function CopyFogFields(dst, src)
    if type(src) ~= "table" then
        return
    end
    local names = Fog.NAMES
    for i = 1, #names do
        local key = names[i]
        if src[key] ~= nil then
            dst[key] = src[key]
        end
    end
end

-- Active preset / feature targets for farclip + horizon fog CVars.
function NS.GetActiveFogTargets()
    local db = NS.db
    local out = {}
    if not db then
        return out
    end
    local menus = NS.MENU_GRAPHICS
    local profile = db.profile
    local baseName = db.baseProfile
    if profile == "custom" then
        baseName = (NS.VALID_BASE_PROFILES and NS.VALID_BASE_PROFILES[baseName] and baseName) or "ultimate"
        CopyFogFields(out, menus and menus[baseName])
        if type(db.customCVars) == "table" then
            CopyFogFields(out, db.customCVars)
        end
    else
        CopyFogFields(out, menus and (menus[profile] or menus.ultimate))
    end
    if NS.GetFeatureIntensity and NS.FEATURE_BY_KEY then
        local feature = NS.FEATURE_BY_KEY.maxViewDistance
        local intensity = NS.GetFeatureIntensity("maxViewDistance")
        if feature and intensity and intensity ~= "off" then
            local bundle = feature[intensity] or feature.ultimate
            CopyFogFields(out, bundle)
        elseif feature and intensity == "off" then
            local offBundle = (NS.GetFeatureOffBundle and NS.GetFeatureOffBundle(feature)) or feature.off
            CopyFogFields(out, offBundle)
        end
    end
    NS.SanitizeFogBundle(out)
    return out
end

-- True when any fog CVar name is in this set (for CVAR_UPDATE hooks if needed).
function NS.IsFogDistanceCVar(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    local names = Fog.NAMES
    for i = 1, #names do
        if names[i] == name then
            return true
        end
    end
    local lower = string.lower(name)
    for i = 1, #names do
        if string.lower(names[i]) == lower then
            return true
        end
    end
    return false
end

-- Clamp Config.lua preset tables as soon as this file loads.
NS.SanitizeAllFogPresets()
