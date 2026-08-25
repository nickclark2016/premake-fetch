--
-- src/providers/path.lua
-- Local path source provider implementation.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Resolve and validate a local directory or direct script path source.
--
-- @param name string: Dependency name.
-- @param source table: Source descriptor with path/local field.
-- @param options table: Fetch options (e.g. script).
-- @param target_dir string: Destination cache directory.
-- @param caller_dir string: Directory of script that initiated fetch.
-- @return boolean, string: Success status and absolute script path, or false and error.
---
local function fetch_path_source(name, source, options, target_dir, caller_dir)
    local raw_path = source.path or source["local"]
    if type(raw_path) ~= "string" or raw_path:match("^%s*$") then
        return false, "Local path source for '" .. name .. "' must specify a valid path string"
    end

    -- Resolve relative path against calling script directory
    local resolved_path = raw_path
    if not path.isabsolute(resolved_path) then
        local base_dir = caller_dir or _SCRIPT_DIR or _WORKING_DIR
        resolved_path = path.getabsolute(path.join(base_dir, raw_path))
    end

    -- Verify path exists
    if not os.isdir(resolved_path) and not os.isfile(resolved_path) then
        return false, "Local path does not exist: " .. resolved_path
    end

    -- Resolve script file
    local script_file = resolved_path
    if os.isdir(resolved_path) then
        local script_name = options and options.script or "premake5.lua"
        script_file = path.join(resolved_path, script_name)
    end

    if not os.isfile(script_file) then
        return false, "Premake script not found at: " .. script_file
    end

    return true, script_file
end

m.fetch_path_source = fetch_path_source

m.register_provider("path", {
    match = function(source)
        return source.path ~= nil or source["local"] ~= nil
    end,
    normalize = function(source, options, caller_dir)
        local raw_path = source.path or source["local"]
        local resolved_path = raw_path
        if type(resolved_path) == "string" and not path.isabsolute(resolved_path) then
            local base_dir = caller_dir or _SCRIPT_DIR or _WORKING_DIR
            resolved_path = path.getabsolute(path.join(base_dir, raw_path))
        end
        local script_name = options and options.script or "premake5.lua"
        return {
            type = "path",
            resolved_path = resolved_path,
            script = script_name
        }
    end,
    equal = function(s1, s2)
        return s1.resolved_path == s2.resolved_path and s1.script == s2.script
    end,
    fetch = function(name, source, options, target_dir, caller_dir)
        return fetch_path_source(name, source, options, target_dir, caller_dir)
    end
})
