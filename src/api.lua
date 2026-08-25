--
-- src/api.lua
-- Premake Fetch module public DSL API, parameter validation & execution dispatcher.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Parse a comma, semicolon, or whitespace separated string or list of target strings.
--
-- @param input string|table|nil: Raw target list or string.
-- @return table|nil: Clean list of target strings, or nil if empty.
---
local function parse_target_list(input)
    if not input or input == "" or input == true then
        return nil
    end
    if type(input) == "table" then
        local result = {}
        for _, item in ipairs(input) do
            if type(item) == "string" then
                for sub in item:gmatch("[^,;%s]+") do
                    table.insert(result, sub)
                end
            end
        end
        return result
    end
    if type(input) == "string" then
        local result = {}
        for item in input:gmatch("[^,;%s]+") do
            table.insert(result, item)
        end
        return result
    end
    return { tostring(input) }
end

m.parse_target_list = parse_target_list

---
-- Check if offline mode is active via CLI options (--fetch-offline, --no-fetch) or option tables.
--
-- @param options table|nil: Optional fetch options.
-- @return boolean: True if offline mode is active.
---
function m.is_offline(options)
    if _OPTIONS then
        if _OPTIONS["fetch-offline"] ~= nil and _OPTIONS["fetch-offline"] ~= false then
            return true
        end
        if _OPTIONS["no-fetch"] ~= nil and _OPTIONS["no-fetch"] ~= false then
            return true
        end
    end
    if options and options.offline ~= nil then
        return options.offline == true
    end
    return m.offline == true
end

---
-- Check if force update is active for a dependency via CLI options (--fetch-update, --fetch-force) or options table.
--
-- @param name string: Dependency name.
-- @param options table|nil: Optional fetch options.
-- @return boolean: True if force update is enabled for this dependency.
---
function m.is_force_update(name, options)
    if _OPTIONS then
        local upd = _OPTIONS["fetch-update"]
        if upd == nil then
            upd = _OPTIONS["fetch-force"]
        end
        if upd ~= nil and upd ~= false then
            if upd == "" or upd == true or tostring(upd):lower() == "all" or upd == "*" then
                return true
            end
            local targets = parse_target_list(upd)
            if targets then
                for _, t in ipairs(targets) do
                    if t == name or t:lower() == "all" or t == "*" then
                        return true
                    end
                end
            end
        end
    end
    if options and (options.force == true or options.update == true) then
        return true
    end
    return false
end

---
-- Purge the local cache directories for specific dependencies or the entire root cache.
--
-- @param target_name string|table|nil: Dependency name(s) to purge, or nil/"all"/"*" to purge everything.
-- @param options table|nil: Optional fetch options containing custom cache_dir.
---
function m.clean_cache(target_name, options)
    local root_cache = m.get_cache_dir(nil, options)
    local targets = parse_target_list(target_name)

    if not targets or #targets == 0 then
        if os.isdir(root_cache) then
            local ok, err = m.force_rmdir(root_cache)
            if not ok then
                p.error("Failed to clean fetch cache directory: " .. root_cache .. "\n" .. tostring(err))
            end
        end
        if p.info then
            p.info("[fetch] Purged complete fetch cache: %s", root_cache)
        else
            print(string.format("[fetch] Purged complete fetch cache: %s", root_cache))
        end
    else
        for _, name in ipairs(targets) do
            if name:lower() == "all" or name == "*" then
                if os.isdir(root_cache) then
                    local ok, err = m.force_rmdir(root_cache)
                    if not ok then
                        p.error("Failed to clean fetch cache directory: " .. root_cache .. "\n" .. tostring(err))
                    end
                end
                if p.info then
                    p.info("[fetch] Purged complete fetch cache: %s", root_cache)
                else
                    print(string.format("[fetch] Purged complete fetch cache: %s", root_cache))
                end
            else
                local dep_cache = m.get_cache_dir(name, options)
                if os.isdir(dep_cache) then
                    local ok, err = m.force_rmdir(dep_cache)
                    if not ok then
                        p.error("Failed to clean cache for '" .. name .. "': " .. dep_cache .. "\n" .. tostring(err))
                    end
                end
                if p.info then
                    p.info("[fetch] Purged cache for dependency '%s': %s", name, dep_cache)
                else
                    print(string.format("[fetch] Purged cache for dependency '%s': %s", name, dep_cache))
                end
            end
        end
    end
end

---
-- Internal fetch executor: handles option cascading, cache paths, source normalization,
-- diamond deduplication, SemVer conflict resolution, provider download, and sandboxed inclusion.
--
-- @param name string: Dependency name.
-- @param source table: Source descriptor.
-- @param options table: Fetch options.
-- @param caller_dir string: Directory of script calling fetch.
-- @return table: Dependency exported symbol table.
---
function m._execute_fetch(name, source, options, caller_dir)
    local caller_name = (options and options._caller_name) or (#m._fetch_stack > 0 and m._fetch_stack[#m._fetch_stack]) or "host"
    local effective_options = m.cascade_parent_options(options)

    if m.is_offline(effective_options) and m.is_force_update(name, effective_options) then
        error(string.format("Conflicting fetch options: Cannot force update dependency '%s' while offline mode is active.", name), 0)
    end

    if _OPTIONS and _OPTIONS["fetch-clean"] ~= nil then
        local clean_val = _OPTIONS["fetch-clean"]
        if clean_val == "" or clean_val == true or tostring(clean_val):lower() == "all" or clean_val == "*" then
            if not m._root_cache_cleaned then
                m.clean_cache(nil, effective_options)
                m._root_cache_cleaned = true
            end
        else
            local targets = parse_target_list(clean_val)
            if targets then
                for _, t in ipairs(targets) do
                    if t == name then
                        m.clean_cache(name, effective_options)
                        break
                    elseif t:lower() == "all" or t == "*" then
                        if not m._root_cache_cleaned then
                            m.clean_cache(nil, effective_options)
                            m._root_cache_cleaned = true
                        end
                        break
                    end
                end
            end
        end
    end

    local target_dir = m.get_cache_dir(name, effective_options)
    local cache_parent = path.getdirectory(target_dir)
    if not os.isdir(cache_parent) then
        os.mkdir(cache_parent)
    end
    local effective_caller_dir = effective_options.caller_dir or caller_dir or _WORKING_DIR

    local norm_source = m.normalize_source(source, effective_options, effective_caller_dir)
    m.record_graph_node(name, norm_source, caller_name)

    if m._sources[name] ~= nil then
        if m.sources_equal(m._sources[name], norm_source) then
            p.warnOnce("fetch-duplicate-" .. name, "Dependency '%s' has already been fetched; reusing cached exports", name)
            m.apply_additive_targets(name, effective_options)
            return m.registry[name]
        else
            local res = m.resolve_semver_conflict(name, m._sources[name], norm_source, effective_options, caller_name)
            m.apply_additive_targets(name, effective_options)
            return res
        end
    end

    m.push_fetch_stack(name, effective_options)

    local success, exports_or_err = pcall(function()
        local fetched, script_file_or_err = m.fetch_sources(name, source, effective_options, target_dir, effective_caller_dir)
        if not fetched then
            error("Failed to fetch source: " .. name .. ": " .. script_file_or_err, 0)
        end

        local dependency_file = script_file_or_err
        if dependency_file and os.isfile(dependency_file) then
            local dep_dir = path.getdirectory(dependency_file)
            local exports = m.sandboxed_include(name, dependency_file, dep_dir, effective_options, p.api.scope.current)
            m._sources[name] = norm_source

            if m.graph[name] then
                m.graph[name].exports = exports
            end

            return exports
        end
    end)

    m.pop_fetch_stack()

    if not success then
        error(exports_or_err, 0)
    end

    return exports_or_err
end

---
-- Public fetch() DSL entrypoint. Fetches, sandboxes, isolates, and lifts remote or local dependencies
-- into the active Premake workspace context.
--
-- Signature 1: fetch(name, source, [options])
--   fetch("graphics_lib", { git = "https://github.com/example-org/example-repo.git", tag = "v1.2.0" }, { group = "ThirdParty" })
--
-- Signature 2: fetch({ name = "...", git = "...", ... })
--   fetch({ name = "compression_lib", path = "./vendor/compression_lib", targets = { "compression_lib" } })
--

-- @param name_or_args string|table: Dependency name string or combined configuration table.
-- @param source table|nil: Source specification (git, path/local, url).
-- @param options table|nil: Configuration options (targets, exclude, group, inherit, config_map, warnings, etc.).
-- @return table: The dependency's exported symbols/modules table.
---
local function fetch_fn(name_or_args, source, options)
    local caller_dir = _SCRIPT_DIR

    local in_workspace = p.api.scope.current and p.api.scope.current.class == p.workspace
    if not in_workspace then
        error("fetch() can only be called from a workspace context", 2)
    end

    local dep_name
    local dep_source
    local dep_options

    if type(name_or_args) == "table" then
        local args = name_or_args
        dep_name = args.name
        if type(dep_name) ~= "string" or dep_name:match("^%s*$") then
            error("fetch({ ... }) requires a valid 'name' string field", 2)
        end

        dep_source = {}
        dep_options = {}

        for k, v in pairs(args) do
            if k == "git" or k == "path" or k == "local" or k == "url" then
                dep_source[k] = v
            elseif k ~= "name" then
                dep_options[k] = v
            end
        end

        if type(source) == "table" then
            for k, v in pairs(source) do
                dep_options[k] = v
            end
        end
    elseif type(name_or_args) == "string" then
        dep_name = name_or_args
        if dep_name:match("^%s*$") then
            error("fetch() name cannot be empty", 2)
        end

        if type(source) ~= "table" then
            error("fetch('" .. dep_name .. "') requires a source table as second argument", 2)
        end

        dep_source = source
        dep_options = options or {}
        if type(dep_options) ~= "table" then
            error("fetch('" .. dep_name .. "') options must be a table if provided", 2)
        end
    else
        error("fetch() first argument must be a string (dependency name) or a configuration table", 2)
    end

    return m._execute_fetch(dep_name, dep_source, dep_options, caller_dir)
end

_G.fetch = setmetatable({
    get = m.get,
    graph = m.get_graph,
    clean_cache = m.clean_cache,
    get_cache_dir = m.get_cache_dir,
    get_cache_root = m.get_cache_root,
    is_offline = m.is_offline,
    is_force_update = m.is_force_update,
    reset = m.reset
}, {
    __call = function(self, ...)
        return fetch_fn(...)
    end,
    __index = function(self, key)
        if key == "registry" then
            return m.registry
        end
        return m[key]
    end
})

