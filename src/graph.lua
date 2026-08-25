--
-- src/graph.lua
-- Dependency DAG tracking, fetch stacks, cycle detection & option cascading.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Retrieve the cached exports table of a previously fetched dependency.
--
-- @param name string: Dependency name.
-- @return table|nil: Exports table or nil if not yet fetched.
---
function m.get(name)
    if type(name) ~= "string" then return nil end
    return m.registry[name]
end

---
-- Retrieve the global dependency DAG graph node registry.
--
-- @return table: Map of dependency name to graph node information.
---
function m.get_graph()
    return m.graph
end

---
-- Reset all internal premake-fetch module state, caches, registries, and stacks.
-- Primarily used during unit tests and build reinitialization.
---
function m.reset()
    m.registry = {}
    m._sources = {}
    m.graph = {}
    m._fetch_stack = {}
    m._options_stack = {}
    m._field_classification_cache = {}
    m._dependency_projects = {}
    m._tool_cache = {}
    m.version_policy = "semver"
    m.offline = nil
    m.cache_dir = nil
    m._root_cache_cleaned = nil
end

---
-- Cascade inheritable configuration options (warnings, version_policy, inherit, group)
-- from a parent dependency fetch to child transitive dependencies.
--
-- @param child_options table|nil: Options explicitly provided for the child fetch.
-- @return table: Effective merged options table.
---
local function cascade_parent_options(child_options)
    local parent_options = m._options_stack[#m._options_stack]
    if not parent_options then
        return child_options or {}
    end

    local cascaded = {}
    -- Copy parent cascaded fields
    if parent_options.warnings ~= nil then
        cascaded.warnings = parent_options.warnings
    end
    if parent_options.version_policy ~= nil then
        cascaded.version_policy = parent_options.version_policy
    end
    if parent_options.inherit ~= nil then
        if type(parent_options.inherit) == "table" then
            cascaded.inherit = table.deepcopy(parent_options.inherit)
        else
            cascaded.inherit = parent_options.inherit
        end
    end

    -- Solution group inheritance / composition
    if parent_options.group ~= nil then
        if child_options and child_options.group == false then
            cascaded.group = false
        elseif child_options and child_options.group then
            local norm_fn = m.normalize_group_path
            if norm_fn then
                cascaded.group = norm_fn(parent_options.group, child_options.group)
            else
                cascaded.group = parent_options.group .. "/" .. child_options.group
            end
        else
            cascaded.group = parent_options.group
        end
    end

    -- Apply explicit child overrides
    if child_options then
        for k, v in pairs(child_options) do
            if k == "inherit" and type(cascaded.inherit) == "table" and type(v) == "table" then
                for inh_k, inh_v in pairs(v) do
                    cascaded.inherit[inh_k] = inh_v
                end
            elseif k == "group" then
                if not parent_options.group then
                    cascaded.group = v
                end
            else
                cascaded[k] = v
            end
        end
    end

    return cascaded
end

---
-- Push a dependency onto the active fetch stack and detect cyclic dependencies.
-- Raises an error with the complete dependency cycle path if a loop is detected.
--
-- @param name string: Dependency name.
-- @param effective_options table: Effective options table for the dependency.
---
local function push_fetch_stack(name, effective_options)
    local idx = table.indexof(m._fetch_stack, name)
    if idx then
        local cycle = {}
        for i = idx, #m._fetch_stack do
            table.insert(cycle, m._fetch_stack[i])
        end
        table.insert(cycle, name)
        error("Cyclic dependency detected in fetch():\n  " .. table.concat(cycle, " -> "), 0)
    end
    table.insert(m._fetch_stack, name)
    table.insert(m._options_stack, effective_options or {})
end

---
-- Pop the top dependency and options from the active fetch stack upon completion or unwind.
---
local function pop_fetch_stack()
    table.remove(m._fetch_stack)
    table.remove(m._options_stack)
end

---
-- Record or update a dependency node within the global dependency DAG graph.
-- Tracks source descriptor, callers (requested_by), and outgoing sub-dependencies.
--
-- @param name string: Dependency name.
-- @param norm_source table: Normalized source descriptor.
-- @param caller_name string: Requesting dependency or workspace name.
-- @return table: The recorded graph node table.
---
local function record_graph_node(name, norm_source, caller_name)
    if not m.graph[name] then
        m.graph[name] = {
            name = name,
            source = norm_source,
            requested_by = {},
            dependencies = {},
            exports = {},
            lifted_projects = {}
        }
    else
        if norm_source and not m.graph[name].source then
            m.graph[name].source = norm_source
        end
    end

    local node = m.graph[name]
    if caller_name and not table.contains(node.requested_by, caller_name) then
        table.insert(node.requested_by, caller_name)
    end

    local parent = m._fetch_stack[#m._fetch_stack]
    if parent and parent ~= name and m.graph[parent] then
        if not table.contains(m.graph[parent].dependencies, name) then
            table.insert(m.graph[parent].dependencies, name)
        end
    end

    return node
end

m.cascade_parent_options = cascade_parent_options
m.push_fetch_stack = push_fetch_stack
m.pop_fetch_stack = pop_fetch_stack
m.record_graph_node = record_graph_node
