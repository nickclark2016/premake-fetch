--
-- src/providers/url.lua
-- URL / remote archive source provider implementation.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

local real_io_open = io.open


---
-- Extract and normalize URL and HTTP headers from source and options tables.
--
-- @param source table: Source descriptor with url and optional headers.
-- @param options table|nil: Optional fetch options with headers.
-- @return string|nil, table: Raw URL string and merged HTTP headers table.
---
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

---
-- Download a remote file to a local destination with fallback through built-in http, curl, and wget.
--
-- @param url string: Remote URL.
-- @param dest_path string: Destination file path.
-- @param options table|nil: Download options (headers, progress).
-- @return boolean, string|nil: Success status, or false and error message.
---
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

---
-- Check if a filename corresponds to a supported compressed archive format (.zip, .tar.gz, .tgz, .tar.bz2, .tbz2, .tar.xz, .txz, .tar).
--
-- @param filename string: The filename or URL.
-- @return boolean: True if the file extension represents a supported archive.
---
local function is_archive(filename)
    if not filename or type(filename) ~= "string" then
        return false
    end
    local f = filename:lower()
    if f:sub(-4) == ".zip" or
       f:sub(-7) == ".tar.gz" or f:sub(-4) == ".tgz" or
       f:sub(-8) == ".tar.bz2" or f:sub(-5) == ".tbz2" or
       f:sub(-7) == ".tar.xz" or f:sub(-4) == ".txz" or
       f:sub(-4) == ".tar" then
        return true
    end
    return false
end

---
-- Extract a downloaded archive into a destination directory.
-- Supports zip (Premake built-in, tar, PowerShell Expand-Archive, unzip) and tarballs (tar -xf).
--
-- @param archive_path string: Local path to archive file.
-- @param target_dir string: Destination directory path.
-- @param options table: Fetch options.
-- @return boolean, string|nil: Success status, or false and error message.
---
local function extract_archive(archive_path, target_dir, options)
    options = options or {}
    local filename = path.getname(archive_path):lower()

    if not os.isdir(target_dir) then
        os.mkdir(target_dir)
    end

    -- 1. ZIP Archives
    if filename:sub(-4) == ".zip" then
        -- Try built-in Premake zip
        if p.zip and p.zip.extract then
            local ok, err = pcall(p.zip.extract, archive_path, target_dir)
            if ok then return true, nil end
            if p.verbosef then
                p.verbosef("[fetch-url] Built-in zip.extract failed: %s; falling back to CLI extractor", tostring(err))
            end
        end

        -- Try tar -xf (Supported on Windows 10+ and all modern POSIX)
        if m.has_cli_tool("tar") then
            local cmd = string.format('tar -xf "%s" -C "%s"', archive_path, target_dir)
            local res = os.execute(cmd .. (os.ishost("windows") and " > NUL 2>&1" or " > /dev/null 2>&1"))
            if res == 0 or res == true then
                return true, nil
            end
        end

        -- Platform-specific fallbacks for .zip
        if os.ishost("windows") then
            local ps_cmd = string.format(
                'powershell -NoProfile -ExecutionPolicy Bypass -Command "Expand-Archive -LiteralPath \'%s\' -DestinationPath \'%s\' -Force"',
                path.translate(archive_path, "\\"), path.translate(target_dir, "\\")
            )
            local res = os.execute(ps_cmd .. " > NUL 2>&1")
            if res == 0 or res == true then
                return true, nil
            end
            error("Extraction failed: Unable to extract .zip archive. Neither Premake zip, 'tar', nor PowerShell is available.", 3)
        else
            if m.has_cli_tool("unzip") then
                local cmd = string.format('unzip -q "%s" -d "%s"', archive_path, target_dir)
                local res = os.execute(cmd .. " > /dev/null 2>&1")
                if res == 0 or res == true then
                    return true, nil
                end
            end
            error("Extraction failed: Unable to extract .zip archive. Neither 'tar' nor 'unzip' is available on PATH.", 3)
        end
    end

    -- 2. TAR Archives (.tar.gz, .tgz, .tar.bz2, .tbz2, .tar.xz, .txz, .tar)
    if filename:sub(-7) == ".tar.gz" or filename:sub(-4) == ".tgz" or
       filename:sub(-8) == ".tar.bz2" or filename:sub(-5) == ".tbz2" or
       filename:sub(-7) == ".tar.xz" or filename:sub(-4) == ".txz" or
       filename:sub(-4) == ".tar" then

        if m.has_cli_tool("tar") then
            local cmd = string.format('tar -xf "%s" -C "%s"', archive_path, target_dir)
            local res = os.execute(cmd .. (os.ishost("windows") and " > NUL 2>&1" or " > /dev/null 2>&1"))
            if res == 0 or res == true then
                return true, nil
            else
                return false, "tar extraction failed for: " .. archive_path
            end
        else
            error("Extraction failed: 'tar' utility is required to extract tarball archives but was not found on PATH.", 3)
        end
    end

    return false, "Unsupported archive format for file: " .. filename
end

---
-- Detect and flatten a single top-level directory inside an extracted archive
-- (e.g. promoting 'repo-main/...' directly to the dependency root).
--
-- @param target_dir string: Extracted directory path.
-- @param options table: Fetch options.
---
local function flatten_single_root_directory(target_dir, options)
    if options and options.strip_components == 0 then
        return
    end

    -- Inspect immediate children of target_dir
    local entries = os.matchdirs(path.join(target_dir, "*"))
    local files = os.matchfiles(path.join(target_dir, "*"))

    -- If exactly 1 directory and 0 root files, promote contents
    if #entries == 1 and #files == 0 then
        local root_subdir = entries[1]
        if p.verbosef then
            p.verbosef("[fetch-url] Auto-flattening enclosing root directory: %s", path.getname(root_subdir))
        end

        local sub_files_combined = {}
        local seen_files = {}
        local patterns = {
            path.join(root_subdir, "**/*"),
            path.join(root_subdir, "*"),
            path.join(root_subdir, "**")
        }
        for _, pat in ipairs(patterns) do
            local matched = os.matchfiles(pat)
            if matched then
                for _, f in ipairs(matched) do
                    if not seen_files[f] then
                        seen_files[f] = true
                        table.insert(sub_files_combined, f)
                    end
                end
            end
        end

        for _, src_file in ipairs(sub_files_combined) do
            local rel = path.getrelative(root_subdir, src_file)
            local dst_file = path.join(target_dir, rel)
            local parent_dir = path.getdirectory(dst_file)
            if parent_dir and parent_dir ~= "" and not os.isdir(parent_dir) then
                os.mkdir(parent_dir)
            end
            local ok = os.rename(src_file, dst_file)
            if not ok then
                os.copyfile(src_file, dst_file)
                os.remove(src_file)
            end
        end

        -- Clean up original enclosing folder
        m.force_rmdir(root_subdir)
    end
end

---
-- Read the metadata cache stamp file (.fetch_stamp) for an extracted URL dependency.
--
-- @param target_dir string: Dependency directory path.
-- @return table|nil: Stamp metadata table if valid, or nil.
---
local function read_fetch_stamp(target_dir)
    local stamp_file = path.join(target_dir, ".fetch_stamp")
    if not os.isfile(stamp_file) then return nil end

    local chunk = loadfile(stamp_file)
    if chunk then
        local ok, data = pcall(chunk)
        if ok and type(data) == "table" then
            return data
        end
    end
    return nil
end

---
-- Write the metadata cache stamp file (.fetch_stamp) after successful download and extraction.
--
-- @param target_dir string: Dependency directory path.
-- @param data table: Metadata fields to serialize.
---
local function write_fetch_stamp(target_dir, data)
    local stamp_file = path.join(target_dir, ".fetch_stamp")
    local open_fn = real_io_open or io.open
    local f = open_fn(stamp_file, "w")
    if f and f.write then
        f:write("return {\n")
        for k, v in pairs(data) do
            f:write(string.format('  ["%s"] = "%s",\n', tostring(k), tostring(v):gsub('"', '\\"')))
        end
        f:write("}\n")
        f:close()
    end
end

---
-- Fetch, download, verify checksum, and extract a remote URL / archive dependency.
--
-- @param name string: Dependency name.
-- @param source table: URL source descriptor.
-- @param options table: Fetch options.
-- @param target_dir string: Destination cache directory.
-- @return boolean, string: Success status and script file path or error message.
---
local function fetch_url_source(name, source, options, target_dir)
    options = options or {}
    local raw_url, headers = m.extract_url_info(source, options)

    if not raw_url or type(raw_url) ~= "string" or raw_url:match("^%s*$") then
        return false, "URL source for '" .. name .. "' must specify a valid URL string"
    end

    local is_offline = m.is_offline(options)
    local is_force = m.is_force_update(name, options)

    local expected_sha256 = source.sha256 or (type(source.url) == "table" and source.url.sha256) or (options and options.sha256)
    local expected_sha1 = source.sha1 or (type(source.url) == "table" and source.url.sha1) or (options and options.sha1)
    local expected_md5 = source.md5 or (type(source.url) == "table" and source.url.md5) or (options and options.md5)

    if expected_sha256 and type(expected_sha256) == "string" then expected_sha256 = expected_sha256:lower():gsub("%s+", "") end
    if expected_sha1 and type(expected_sha1) == "string" then expected_sha1 = expected_sha1:lower():gsub("%s+", "") end
    if expected_md5 and type(expected_md5) == "string" then expected_md5 = expected_md5:lower():gsub("%s+", "") end

    local script_name = options.script or "premake5.lua"
    local script_file = path.join(target_dir, script_name)

    -- Determine download filename and archive type
    local clean_url = raw_url:gsub("%?.*$", ""):gsub("#.*$", "")
    local filename = path.getname(clean_url)
    if not filename or filename == "" then
        filename = name .. ".zip"
    end

    local dest_path = path.join(target_dir, filename)
    local is_arch = m.is_archive(filename)

    -- Step 1: Check existing cache stamp (unless force update is requested)
    if not is_force then
        local stamp = read_fetch_stamp(target_dir)
        if stamp and (stamp.url == raw_url or stamp.url == m.normalize_url(raw_url)) then
            local file_present = os.isfile(script_file) or (not is_arch and os.isfile(dest_path)) or (is_arch and os.isdir(target_dir))
            if file_present then
                local checksums_match = true
                if expected_sha256 and expected_sha256 ~= "" and stamp.sha256 ~= expected_sha256 then
                    checksums_match = false
                end
                if expected_sha1 and expected_sha1 ~= "" and stamp.sha1 ~= expected_sha1 then
                    checksums_match = false
                end
                if expected_md5 and expected_md5 ~= "" and stamp.md5 ~= expected_md5 then
                    checksums_match = false
                end

                if checksums_match then
                    if p.verbosef then
                        p.verbosef("[fetch-url] Cache stamp valid for '%s'; reusing extracted files", name)
                    end
                    if os.isfile(script_file) then
                        return true, script_file
                    elseif not is_arch and os.isfile(dest_path) then
                        return true, dest_path
                    else
                        return true, target_dir
                    end
                end
            end
        end
    end

    if is_offline then
        return false, string.format("Offline mode active: dependency '%s' is not cached locally.", name)
    end

    -- Stamp invalid or missing: clean target directory for fresh extraction
    m.force_rmdir(target_dir)
    local cache_created, cache_create_err = os.mkdir(target_dir)
    if not cache_created and cache_create_err and not os.isdir(target_dir) then
        return false, "Failed to create fetch cache directory: " .. cache_create_err
    end

    -- Step 2: Download file to target directory
    if p.info then
        p.info("[fetch-url] Downloading '%s' from %s...", name, raw_url)
    end

    local dl_ok, dl_err = m.download_file(raw_url, dest_path, {
        headers = headers,
        progress = options.progress
    })

    if not dl_ok then
        m.force_rmdir(target_dir)
        return false, dl_err or ("Failed to download archive for '" .. name .. "': " .. raw_url)
    end

    -- Step 3: Verify integrity checksum
    local verified, verify_err = m.verify_file_checksum(dest_path, source, options)
    if not verified then
        m.force_rmdir(target_dir)
        return false, verify_err or "Checksum verification failed"
    end

    -- Step 4: Extract Archive if needed
    if is_arch then
        if p.info then
            p.info("[fetch-url] Extracting archive for '%s'...", name)
        end
        local extract_ok, extract_err = m.extract_archive(dest_path, target_dir, options)
        os.remove(dest_path) -- Clean up downloaded archive after extraction

        if not extract_ok then
            m.force_rmdir(target_dir)
            return false, extract_err or ("Failed to extract archive: " .. dest_path)
        end

        -- Step 5: Auto-flatten single root directory
        m.flatten_single_root_directory(target_dir, options)
    end

    -- Step 6: Write Stamp
    write_fetch_stamp(target_dir, {
        url = raw_url,
        sha256 = expected_sha256 or "",
        sha1 = expected_sha1 or "",
        md5 = expected_md5 or "",
        timestamp = os.time()
    })

    -- Step 7: Resolve script entry point
    if os.isfile(script_file) then
        return true, script_file
    elseif not is_arch and os.isfile(dest_path) then
        return true, dest_path
    end

    return true, target_dir
end

m.read_fetch_stamp = read_fetch_stamp
m.write_fetch_stamp = write_fetch_stamp
m.download_file = download_file
m.fetch_url_source = fetch_url_source
m.extract_url_info = extract_url_info
m.is_archive = is_archive
m.extract_archive = extract_archive
m.flatten_single_root_directory = flatten_single_root_directory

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
