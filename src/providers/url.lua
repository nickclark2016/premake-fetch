--
-- src/providers/url.lua
-- URL / remote archive provider stub
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

local function extract_url_info(source, options)
    options = options or {}
    local raw_url
    local merged_headers = {}

    if type(source.url) == "table" then
        raw_url = source.url.url
        if type(source.url.headers) == "table" then
            for k, v in pairs(source.url.headers) do
                merged_headers[k] = v
            end
        end
    elseif type(source.url) == "string" then
        raw_url = source.url
    end

    if type(source.headers) == "table" then
        for k, v in pairs(source.headers) do
            merged_headers[k] = v
        end
    end

    if type(options.headers) == "table" then
        for k, v in pairs(options.headers) do
            merged_headers[k] = v
        end
    end

    return raw_url, merged_headers
end

local function download_file(url, dest_path, options)
    options = options or {}
    local headers = options.headers or {}

    -- Ensure destination parent directory exists
    local parent_dir = path.getdirectory(dest_path)
    if parent_dir and parent_dir ~= "" and not os.isdir(parent_dir) then
        os.mkdir(parent_dir)
    end

    -- 1. Try Premake built-in http.download
    if p.http and p.http.download then
        local http_opts = {
            headers = headers,
            progress = options.progress
        }
        local ok, result = pcall(p.http.download, url, dest_path, http_opts)
        if ok and (result == "OK" or result == 200 or os.isfile(dest_path)) then
            return true, nil
        end
        if p.verbosef then
            p.verbosef("[fetch-url] Built-in http.download failed or returned %s; trying platform fallback", tostring(result))
        end
    end

    -- 2. Platform Fallback
    local protocol = (url:match("^([%a%d]+)://") or ""):lower()

    if os.ishost("windows") then
        -- Windows: Fall back to curl
        if m.has_cli_tool("curl") then
            local header_args = ""
            for k, v in pairs(headers) do
                local escaped_val = tostring(v):gsub('"', '\\"')
                header_args = header_args .. string.format(' -H "%s: %s"', k, escaped_val)
            end
            local win_dest = path.translate(dest_path, "\\")
            local cmd = string.format('curl -fSL%s -o "%s" "%s"', header_args, win_dest, url)
            local res = os.execute(cmd .. " > NUL 2>&1")
            if (res == 0 or res == true) and os.isfile(dest_path) then
                return true, nil
            else
                return false, "curl download failed for URL: " .. url
            end
        else
            error("Download failed: Built-in http.download is unavailable and 'curl' was not found on Windows PATH.", 3)
        end
    else
        -- Linux / POSIX: Check for wget on http/https/ftp, else curl
        if (protocol == "http" or protocol == "https" or protocol == "ftp") and m.has_cli_tool("wget") then
            local header_args = ""
            for k, v in pairs(headers) do
                local escaped_val = tostring(v):gsub('"', '\\"')
                header_args = header_args .. string.format(' --header="%s: %s"', k, escaped_val)
            end
            local cmd = string.format('wget -q%s -O "%s" "%s"', header_args, dest_path, url)
            local res = os.execute(cmd .. " > /dev/null 2>&1")
            if (res == 0 or res == true) and os.isfile(dest_path) then
                return true, nil
            end
        end

        -- Fall back to curl on POSIX
        if m.has_cli_tool("curl") then
            local header_args = ""
            for k, v in pairs(headers) do
                local escaped_val = tostring(v):gsub('"', '\\"')
                header_args = header_args .. string.format(' -H "%s: %s"', k, escaped_val)
            end
            local cmd = string.format('curl -fSL%s -o "%s" "%s"', header_args, dest_path, url)
            local res = os.execute(cmd .. " > /dev/null 2>&1")
            if (res == 0 or res == true) and os.isfile(dest_path) then
                return true, nil
            else
                return false, "curl download failed for URL: " .. url
            end
        else
            error("Download failed: Neither 'wget' nor 'curl' was found on POSIX PATH.", 3)
        end
    end
end

local function fetch_url_source(name, source, options, target_dir)
    options = options or {}
    local raw_url, headers = extract_url_info(source, options)

    if not raw_url or type(raw_url) ~= "string" or raw_url:match("^%s*$") then
        return false, "URL source for '" .. name .. "' must specify a valid URL string"
    end

    -- Create target / cache directory
    local cache_created, cache_create_err = os.mkdir(target_dir)
    if not cache_created and cache_create_err and not os.isdir(target_dir) then
        return false, "Failed to create fetch cache directory: " .. cache_create_err
    end

    -- Determine download filename from URL
    local clean_url = raw_url:gsub("%?.*$", ""):gsub("#.*$", "")
    local filename = path.getname(clean_url)
    if not filename or filename == "" then
        filename = name .. ".download"
    end

    local dest_path = path.join(target_dir, filename)

    -- Download file
    local ok, err = download_file(raw_url, dest_path, {
        headers = headers,
        progress = options.progress
    })

    if not ok then
        return false, err or ("Failed to download URL: " .. raw_url)
    end

    -- Verify checksum integrity
    local verified, verify_err = m.verify_file_checksum(dest_path, source, options)
    if not verified then
        return false, verify_err or "Checksum verification failed"
    end

    -- If the downloaded file is directly a premake/lua script or options.script specified
    local script_name = options.script or "premake5.lua"
    local script_file = path.join(target_dir, script_name)

    if os.isfile(script_file) then
        return true, script_file
    elseif os.isfile(dest_path) and (dest_path:sub(-4):lower() == ".lua") then
        return true, dest_path
    end

    return true, dest_path
end

m.download_file = download_file
m.fetch_url_source = fetch_url_source
m.extract_url_info = extract_url_info

m.register_provider("url", {
    match = function(source)
        return source.url ~= nil
    end,
    normalize = function(source, options, caller_dir)
        local raw_url, headers = extract_url_info(source, options)
        local script_name = options and options.script or "premake5.lua"
        local sha256 = source.sha256 or (type(source.url) == "table" and source.url.sha256) or (options and options.sha256)
        local sha1 = source.sha1 or (type(source.url) == "table" and source.url.sha1) or (options and options.sha1)
        local md5 = source.md5 or (type(source.url) == "table" and source.url.md5) or (options and options.md5)

        if sha256 and type(sha256) == "string" then sha256 = sha256:lower():gsub("%s+", "") end
        if sha1 and type(sha1) == "string" then sha1 = sha1:lower():gsub("%s+", "") end
        if md5 and type(md5) == "string" then md5 = md5:lower():gsub("%s+", "") end

        return {
            type = "url",
            url = m.normalize_url(raw_url),
            headers = headers,
            script = script_name,
            sha256 = sha256,
            sha1 = sha1,
            md5 = md5
        }
    end,
    equal = function(s1, s2)
        if s1.url ~= s2.url or s1.script ~= s2.script or s1.sha256 ~= s2.sha256 or s1.sha1 ~= s2.sha1 or s1.md5 ~= s2.md5 then
            return false
        end
        local h1 = s1.headers or {}
        local h2 = s2.headers or {}
        for k, v in pairs(h1) do
            if h2[k] ~= v then return false end
        end
        for k, v in pairs(h2) do
            if h1[k] ~= v then return false end
        end
        return true
    end,
    fetch = function(name, source, options, target_dir, caller_dir)
        return fetch_url_source(name, source, options, target_dir)
    end
})
