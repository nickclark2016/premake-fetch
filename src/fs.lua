--
-- src/fs.lua
-- Filesystem and URL normalization utilities
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

local function normalize_url(url)
    url = tostring(url or ""):match("^%s*(.-)%s*$") or ""
    url = url:gsub("\\", "/")
    url = url:gsub("/+$", "")
    if url:sub(-4):lower() == ".git" then
        url = url:sub(1, -5)
    end
    return url:lower()
end

local function force_rmdir(dir_path)
    if not dir_path or (not os.isdir(dir_path) and not os.isfile(dir_path)) then
        return true
    end

    -- Attempt 1: Standard Premake rmdir (succeeds if directory is empty or symlink)
    local ok, err = os.rmdir(dir_path)
    if ok or (not os.isdir(dir_path) and not os.isfile(dir_path)) then
        return true
    end

    -- Attempt 2: Platform-specific force removal with retries
    local is_win = os.ishost("windows")
    local win_path = is_win and path.translate(dir_path, "\\") or nil

    for attempt = 1, 5 do
        if is_win then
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

        -- Wait briefly for filesystem pending delete-on-close to settle
        local deadline = os.clock() + 0.2
        while (os.isdir(dir_path) or os.isfile(dir_path)) and os.clock() < deadline do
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

m.normalize_url = normalize_url
m.force_rmdir = force_rmdir
