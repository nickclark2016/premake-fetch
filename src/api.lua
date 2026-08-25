--
-- src/api.lua
-- Premake Fetch module public DSL API, parameter validation & execution dispatcher
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

function m.get_cache_dir()
    return path.join(_WORKING_DIR, ".premake", "fetch_cache")
end

function m._execute_fetch(name, source, options, caller_dir)
    local caller_name = (options and options._caller_name) or (#m._fetch_stack > 0 and m._fetch_stack[#m._fetch_stack]) or "host"
    local effective_options = m.cascade_parent_options(options)

    local CACHE_DIR = m.get_cache_dir()
    local target_dir = path.join(CACHE_DIR, name)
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
    registry = m.registry
}, {
    __call = function(self, ...)
        return fetch_fn(...)
    end
})
