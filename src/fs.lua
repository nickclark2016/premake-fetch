--
-- src/fs.lua
-- Filesystem and URL normalization utilities.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Normalize a repository or download URL by trimming whitespace,
-- standardizing slashes, stripping trailing slashes, and removing '.git' extensions.
--
-- @param url string: The raw input URL.
-- @return string: The normalized lowercase URL.
---
local function normalize_url(url)
    url = tostring(url or ""):match("^%s*(.-)%s*$") or ""
    url = url:gsub("\\", "/")
    url = url:gsub("/+$", "")
    if url:sub(-4):lower() == ".git" then
        url = url:sub(1, -5)
    end
    return url:lower()
end

---
-- Forcefully remove a directory tree, handling read-only/hidden files and Windows file locks.
--
-- @param dir_path string: The filesystem path to delete.
-- @return boolean, string|nil: True if successfully removed, or false and error message.
---
local function force_rmdir(dir_path)
    if not dir_path or (not os.isdir(dir_path) and not os.isfile(dir_path)) then
        return true
    end

    -- Attempt 1: Standard Premake directory removal
    local ok, err = os.rmdir(dir_path)
    if ok or (not os.isdir(dir_path) and not os.isfile(dir_path)) then
        return true
    end

    -- Attempt 2: Platform-specific force removal with retries
    -- Note: Always check the actual host OS (os.host()) for system shell command execution
    local host_is_win = (os.host() == "windows")
    local win_path = host_is_win and path.translate(dir_path, "\\") or nil

    for attempt = 1, 5 do
        if host_is_win then
            -- Strip read-only, hidden, and system attributes from all files, subdirectories, and .git folders
            os.execute(string.format('attrib -r -s -h "%s\\*" /s /d > NUL 2>&1', win_path))
            os.execute(string.format('attrib -r -s -h "%s" > NUL 2>&1', win_path))
            -- Force remove directory tree
            os.execute(string.format('cmd /c rmdir /s /q "%s" > NUL 2>&1', win_path))
        else
            os.execute(string.format('rm -rf "%s" > /dev/null 2>&1', dir_path))
        end

        if not os.isdir(dir_path) and not os.isfile(dir_path) then
            return true
        end

        -- Settle pending delete-on-close handles
        if attempt < 5 then
            if host_is_win then
                os.execute("ping -n 1 -w 100 127.0.0.1 > NUL 2>&1")
            else
                os.execute("sleep 0.05 > /dev/null 2>&1 || true")
            end
        end

        if not os.isdir(dir_path) and not os.isfile(dir_path) then
            return true
        end
    end

    if os.isdir(dir_path) or os.isfile(dir_path) then
        return false, "Failed to remove locked directory: " .. dir_path
    end

    return true
end


---
-- Probe system PATH for an executable tool and cache the lookup result.
--
-- @param tool_name string: The binary executable name to check.
-- @return boolean: True if executable is present in PATH.
---
local function has_cli_tool(tool_name)
    if not tool_name or type(tool_name) ~= "string" or tool_name:match("^%s*$") then
        return false
    end
    if m._tool_cache[tool_name] ~= nil then
        return m._tool_cache[tool_name]
    end
    local check_cmd = os.ishost("windows")
        and ("where " .. tool_name .. " > NUL 2>&1")
        or ("which " .. tool_name .. " > /dev/null 2>&1")
    local res = os.execute(check_cmd)
    local available = (res == 0 or res == true)
    m._tool_cache[tool_name] = available
    return available
end

---
-- Compute cryptographic hash for a given file on disk.
-- Supports SHA256, SHA1, and MD5 algorithms across Windows and POSIX.
--
-- @param file_path string: Absolute path to target file.
-- @param algorithm string|nil: Algorithm name ("SHA256" | "SHA1" | "MD5", defaults to "SHA256").
-- @return string|nil, string|nil: Hex hash string, or nil and error message.
---
local function compute_file_hash(file_path, algorithm)
    algorithm = (algorithm or "sha256"):upper()

    if not file_path or not os.isfile(file_path) then
        return nil, "File not found for hash calculation: " .. tostring(file_path)
    end

    local hash_str = nil

    if os.ishost("windows") then
        local win_file = path.translate(file_path, "\\")
        local cmd = string.format('certutil -hashfile "%s" %s', win_file, algorithm)
        local out = os.outputof(cmd)
        if out then
            for line in out:gmatch("[^\r\n]+") do
                local clean = line:gsub("%s+", "")
                if #clean >= 32 and clean:match("^%x+$") and not line:find("CertUtil", 1, true) and not line:find("hash", 1, true) then
                    hash_str = clean:lower()
                    break
                end
            end
        end
    else
        local tool_map = {
            ["SHA256"] = "sha256sum",
            ["SHA1"] = "sha1sum",
            ["MD5"] = "md5sum"
        }
        local tool = tool_map[algorithm] or "sha256sum"
        local cmd = string.format('%s "%s"', tool, file_path)
        local out = os.outputof(cmd)
        if out then
            hash_str = out:match("^(%x+)")
            if hash_str then hash_str = hash_str:lower() end
        end
        if not hash_str then
            -- Fallback to shasum / md5
            if algorithm == "SHA256" or algorithm == "SHA1" then
                local flag = (algorithm == "SHA1") and "1" or "256"
                local shasum_cmd = string.format('shasum -a %s "%s"', flag, file_path)
                local shasum_out = os.outputof(shasum_cmd)
                if shasum_out then
                    hash_str = shasum_out:match("^(%x+)")
                    if hash_str then hash_str = hash_str:lower() end
                end
            elseif algorithm == "MD5" then
                local md5_cmd = string.format('md5 "%s"', file_path)
                local md5_out = os.outputof(md5_cmd)
                if md5_out then
                    hash_str = md5_out:match("([%x]+)%s*$") or md5_out:match("^(%x+)")
                    if hash_str then hash_str = hash_str:lower() end
                end
            end
        end
    end

    if not hash_str then
        return nil, "Failed to compute " .. algorithm .. " hash for: " .. file_path
    end

    return hash_str, nil
end

---
-- Verify integrity checksum of a downloaded file against expected hash in source/options.
--
-- @param file_path string: Downloaded file path.
-- @param source table: Dependency source descriptor.
-- @param options table: Fetch options.
-- @return boolean, string|nil: True if valid or ignored, or false and error message.
---
local function verify_file_checksum(file_path, source, options)
    options = options or {}
    source = source or {}

    local expected_hash = source.sha256 or (type(source.url) == "table" and source.url.sha256) or
                          options.sha256
    local algorithm = "sha256"

    if not expected_hash then
        expected_hash = source.sha1 or (type(source.url) == "table" and source.url.sha1) or
                        options.sha1
        if expected_hash then algorithm = "sha1" end
    end

    if not expected_hash then
        expected_hash = source.md5 or (type(source.url) == "table" and source.url.md5) or
                        options.md5
        if expected_hash then algorithm = "md5" end
    end

    if not expected_hash then
        return true, nil -- No checksum specified
    end

    if type(expected_hash) ~= "string" or expected_hash:match("^%s*$") then
        return true, nil
    end

    expected_hash = expected_hash:lower():gsub("%s+", "")
    local actual_hash, hash_err = compute_file_hash(file_path, algorithm)

    if not actual_hash then
        if options.ignore_checksum then
            p.warnOnce("fetch-checksum-failed-" .. file_path,
                "[fetch-url] Could not compute %s checksum for %s: %s. Ignored due to ignore_checksum = true.",
                algorithm:upper(), path.getname(file_path), hash_err or "unknown error")
            return true, nil
        else
            error(string.format(
                "Integrity validation failed for downloaded archive:\n" ..
                "  File: %s\n" ..
                "  Algorithm: %s\n" ..
                "  Error: %s\n" ..
                "  -> Pass options = { ignore_checksum = true } to bypass.",
                path.getname(file_path), algorithm:upper(), hash_err or "Unknown calculation error"
            ), 3)
        end
    end

    if actual_hash ~= expected_hash then
        if options.ignore_checksum then
            p.warnOnce("fetch-checksum-mismatch-" .. file_path,
                "[fetch-url] Checksum mismatch for %s (Expected: %s, Actual: %s). Ignored due to ignore_checksum = true.",
                path.getname(file_path), expected_hash, actual_hash)
            return true, nil
        else
            -- Delete corrupt file to allow clean re-download on next attempt
            os.remove(file_path)
            error(string.format(
                "Integrity validation failed for downloaded archive:\n" ..
                "  File: %s\n" ..
                "  Algorithm: %s\n" ..
                "  Expected:  %s\n" ..
                "  Actual:    %s\n" ..
                "  -> Corrupt file removed. Pass options = { ignore_checksum = true } to bypass.",
                path.getname(file_path), algorithm:upper(), expected_hash, actual_hash
            ), 3)
        end
    end

    p.info("[fetch-url] Verified %s integrity (%s: %s)", path.getname(file_path), algorithm:upper(), actual_hash:sub(1, 10))
    return true, nil
end

---
-- Resolve the global or overridden fetch cache root directory.
-- Priority: options.cache_dir > m.cache_dir > PREMAKE_FETCH_CACHE_DIR > PREMAKE_CACHE_DIR > .premake/fetch_cache
--
-- @param options table|nil: Optional per-call options.
-- @return string: Absolute path to cache root directory.
---
local function get_cache_root(options)
    -- 1. Per-call option override
    if options and options.cache_dir and type(options.cache_dir) == "string" and options.cache_dir ~= "" then
        return path.getabsolute(options.cache_dir)
    end

    -- 2. Global module setting
    if m.cache_dir and type(m.cache_dir) == "string" and m.cache_dir ~= "" then
        return path.getabsolute(m.cache_dir)
    end

    -- 3. Environment variables
    local env_cache = os.getenv("PREMAKE_FETCH_CACHE_DIR")
    if not env_cache or env_cache == "" then
        env_cache = os.getenv("PREMAKE_CACHE_DIR")
    end
    if env_cache and env_cache ~= "" then
        return path.getabsolute(env_cache)
    end

    -- 4. Default: .premake/fetch_cache in project working directory
    return path.getabsolute(path.join(_WORKING_DIR or ".", ".premake", "fetch_cache"))
end

---
-- Resolve the cache directory for a specific dependency or the cache root.
--
-- @param name string|nil: Dependency name, or nil/"all"/"*" for cache root.
-- @param options table|nil: Optional fetch options.
-- @return string: Absolute path to dependency cache directory.
---
local function get_cache_dir(name, options)
    local root = get_cache_root(options)
    if name and name ~= "" and name ~= true and name ~= "all" and name ~= "*" then
        return path.join(root, name)
    end
    return root
end

m._tool_cache = m._tool_cache or {}
m.normalize_url = normalize_url
m.force_rmdir = force_rmdir
m.has_cli_tool = has_cli_tool
m.compute_file_hash = compute_file_hash
m.verify_file_checksum = verify_file_checksum
m.get_cache_root = get_cache_root
m.get_cache_dir = get_cache_dir

