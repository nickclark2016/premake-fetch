--
-- tests/_tests.lua
-- Premake Fetch test suite runner entrypoint.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

require('fetch')


local function should_run_all_tests()
    if not _OPTIONS then
        return false
    end

    if _OPTIONS["test-all"] ~= nil then
        return true
    end

    -- If a slow test suite is explicitly targeted via --test-only
    local test_only = _OPTIONS["test-only"]
    if test_only and (
        test_only:find("fetch_git_sync", 1, true) or
        test_only:find("fetch_git_provider", 1, true) or
        test_only:find("fetch_url_provider", 1, true) or
        test_only:find("git_sync", 1, true) or
        test_only:find("git_prov", 1, true) or
        test_only:find("url_prov", 1, true)
    ) then
        return true
    end

    -- If a slow test suite is explicitly targeted via command line arguments
    if _ARGS then
        for _, arg in ipairs(_ARGS) do
            if arg:find("fetch_git_sync", 1, true) or
               arg:find("fetch_git_provider", 1, true) or
               arg:find("fetch_url_provider", 1, true) or
               arg:find("git_sync", 1, true) or
               arg:find("git_prov", 1, true) or
               arg:find("url_prov", 1, true) then
                return true
            end
        end
    end

    return false
end

local files = {
    "test_path_provider.lua",
    "test_api_signatures.lua",
    "test_sandbox.lua",
    "test_overrides.lua",
    "test_grouping.lua",
    "test_field_stripping.lua",
    "test_lifting_patterns.lua",
    "test_block_shielding.lua",
    "test_config_mapping.lua",
    "test_git_exec.lua",
    "test_diamond_dependencies.lua",
    "test_transitive_graph.lua",
    "test_target_filtering.lua",
    "test_url_downloader.lua",
    "test_integrity_checksums.lua",
    "test_archive_extractor.lua",
    "test_cli_controls.lua"
}

if should_run_all_tests() then
    table.insert(files, "test_git_sync.lua")
    table.insert(files, "test_git_provider.lua")
    table.insert(files, "test_url_provider.lua")
end

return files
