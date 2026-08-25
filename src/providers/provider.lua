--
-- src/providers/provider.lua
-- Pluggable source provider registry & dispatcher.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

m._providers = m._providers or {}

---
-- Register a source provider implementation (e.g. git, path, url, or custom).
--
-- @param source_type string: Provider identifier.
-- @param provider_def table: Table containing match, normalize, equal, and fetch functions.
---
local function register_provider(source_type, provider_def)
    m._providers[source_type] = provider_def
end

---
-- Determine the source provider type from a source definition table.
-- Returns "git", "path", "url", custom registered type, or nil if unrecognized.
--
-- @param source table: The source specification.
-- @return string|nil: The matched provider type string.
---
local function determine_source_type(source)
    if source.git ~= nil then
        return "git"
    elseif source.path ~= nil or source["local"] ~= nil then
        return "path"
    elseif source.url ~= nil then
        return "url"
    else
        for stype, pdef in pairs(m._providers) do
            if pdef.match and pdef.match(source) then
                return stype
            end
        end
        return nil
    end
end

---
-- Normalize a raw source table using the matching provider's normalize routine.
--
-- @param source table: Raw source descriptor.
-- @param options table: Fetch options.
-- @param caller_dir string: Absolute path of calling script directory.
-- @return table: Normalized source descriptor.
---
local function normalize_source(source, options, caller_dir)
    local src_type = determine_source_type(source)
    local provider = m._providers[src_type]
    if provider and provider.normalize then
        return provider.normalize(source, options, caller_dir)
    end
    return { type = src_type or "unknown" }
end

---
-- Compare two normalized source descriptors for exact semantic equivalence.
--
-- @param s1 table: First normalized source descriptor.
-- @param s2 table: Second normalized source descriptor.
-- @return boolean: True if both sources represent the identical dependency location.
---
local function sources_equal(s1, s2)
    if not s1 or not s2 or s1.type ~= s2.type then
        return false
    end
    local provider = m._providers[s1.type]
    if provider and provider.equal then
        return provider.equal(s1, s2)
    end
    return false
end

---
-- Dispatch a fetch request to the appropriate registered source provider.
--
-- @param name string: Dependency name.
-- @param source table: Raw source descriptor.
-- @param options table: Fetch options.
-- @param target_dir string: Destination cache directory.
-- @param caller_dir string: Caller script directory.
-- @return boolean, string: Success status and script file path or error message.
---
local function fetch_sources(name, source, options, target_dir, caller_dir)
    local source_type = determine_source_type(source)
    local provider = m._providers[source_type]
    if not provider or not provider.fetch then
        return false, "Unsupported source type for fetch: " .. tostring(source_type)
    end

    return provider.fetch(name, source, options, target_dir, caller_dir)
end

m.register_provider = register_provider
m.determine_source_type = determine_source_type
m.normalize_source = normalize_source
m.sources_equal = sources_equal
m.fetch_sources = fetch_sources

