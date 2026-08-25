--
-- src/providers/url.lua
-- URL / remote archive provider stub
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

local function fetch_url_source(name, source, options, target_dir)
    return false, "URL source type is not yet implemented"
end

m.fetch_url_source = fetch_url_source

m.register_provider("url", {
    match = function(source)
        return source.url ~= nil
    end,
    normalize = function(source, options, caller_dir)
        return {
            type = "url",
            url = source.url
        }
    end,
    equal = function(s1, s2)
        return s1.url == s2.url
    end,
    fetch = function(name, source, options, target_dir, caller_dir)
        return fetch_url_source(name, source, options, target_dir)
    end
})
