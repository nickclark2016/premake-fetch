--
-- src/sandbox.lua
-- Sandboxed Lua script execution, scope isolation & export finalization.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Execute a Lua script file within a custom sandboxed environment table.
-- Compatible across Lua 5.1 (setfenv) and Lua 5.2/5.3 (loadfile env).
--
-- @param script_path string: Absolute path to script file.
-- @param env table: Sandbox environment table.
-- @return any, string|nil: Script return value, or nil and error message.
---
local function run_script_in_env(script_path, env)
    if not os.isfile(script_path) then
        return nil, "File not found: " .. script_path
    end

    local chunk, err
    if _VERSION == "Lua 5.1" or setfenv then
        chunk, err = loadfile(script_path)
        if not chunk then return nil, err end
        setfenv(chunk, env)
    else
        -- Lua 5.2+ / 5.3+
        chunk, err = loadfile(script_path, "bt", env)
        if not chunk then return nil, err end
    end

    local returns = { pcall(chunk) }
    local success = table.remove(returns, 1)
    if not success then
        return nil, returns[1]
    end

    -- Workaround for Premake's chunk_wrapper stack behavior when env is passed:
    -- In some Premake builds, chunk_wrapper leaves the compiled function on the stack.
    local result
    if #returns > 1 and type(returns[1]) == "function" then
        result = returns[2]
    elseif #returns == 1 and type(returns[1]) == "function" and (returns[1] == chunk or (debug and debug.getinfo and debug.getinfo(returns[1], "S") and debug.getinfo(returns[1], "S").source:find(path.getname(script_path), 1, true))) then
        result = nil
    else
        result = returns[1]
    end

    return result, nil
end

---
-- Merge script return values and exports into final registry entry for a dependency.
--
-- @param dep_name string: Dependency name.
-- @param exports table: Sandbox exports table.
-- @param script_return_val any: Return value from executing dependency script.
-- @return table: Final combined exports table.
---
local function finalize_exports(dep_name, exports, script_return_val)
    local final_exports = exports or {}

    if type(script_return_val) == "table" then
        for k, v in pairs(script_return_val) do
            final_exports[k] = v
        end
    end

    -- Store in registry for cross-dependency lookup
    m.registry[dep_name] = final_exports

    return final_exports
end

---
-- Construct an isolated sandbox execution environment for a fetched dependency.
-- Provides isolated _G, exports, fetch_options, _SCRIPT, _SCRIPT_DIR, and sandboxed include().
--
-- @param dep_name string: Dependency name.
-- @param dep_dir string: Dependency directory path.
-- @param script_file string|nil: Premake script path.
-- @param options table|nil: Fetch options.
-- @param host_workspace table: Active host workspace object.
-- @return table, table: Sandboxed env table and exports table.
---
local function create_sandbox_env(dep_name, dep_dir, script_file, options, host_workspace)
    local env = {}
    local exports = {}

    local fetch_opts = {}
    if type(options) == "table" then
        for k, v in pairs(options) do
            fetch_opts[k] = v
        end
    end

    env.exports = exports
    env.fetch_options = fetch_opts
    env._SCRIPT_DIR = dep_dir
    env._SCRIPT = script_file or path.join(dep_dir, "premake5.lua")
    env._G = env

    -- Sandboxed include wrapper
    env.include = function(file)
        local target = file
        if not path.isabsolute(target) then
            target = path.join(env._SCRIPT_DIR, file)
        end

        if os.isdir(target) then
            target = path.join(target, "premake5.lua")
        elseif path.getextension(target) == "" then
            target = target .. ".lua"
        end

        local prev_dir = env._SCRIPT_DIR
        local prev_script = env._SCRIPT
        local prev_global_dir = _G._SCRIPT_DIR
        local prev_global_script = _G._SCRIPT

        env._SCRIPT = target
        env._SCRIPT_DIR = path.getdirectory(target)
        _G._SCRIPT = target
        _G._SCRIPT_DIR = path.getdirectory(target)

        local result, err = run_script_in_env(target, env)

        env._SCRIPT_DIR = prev_dir
        env._SCRIPT = prev_script
        _G._SCRIPT_DIR = prev_global_dir
        _G._SCRIPT = prev_global_script

        if err then
            error("Error including '" .. file .. "' in sandbox: " .. tostring(err), 2)
        end
        return result
    end

    setmetatable(env, {
        __index = _G,
        __newindex = function(t, k, v)
            rawset(t, k, v)
        end
    })

    return env, exports
end

m.run_script_in_env = run_script_in_env
m.finalize_exports = finalize_exports
m.create_sandbox_env = create_sandbox_env
