--
-- src/overrides.lua
-- Solution folder grouping, configuration/platform matrix remapping & project overrides.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Normalize and compose hierarchical solution folder group path parts into a clean 'A/B/C' string.
--
-- @param ... string|nil: Variable list of group path components.
-- @return string|nil: Combined normalized group path, or nil if empty.
---
local function normalize_group_path(...)
    local parts = {}
    local n = select("#", ...)
    for i = 1, n do
        local part = select(i, ...)
        if type(part) == "string" and part:match("%S") and part ~= "*" then
            local cleaned = part:match("^%s*/*(.-)/*%s*$")
            if cleaned and cleaned ~= "" and cleaned ~= "*" then
                local subparts = {}
                for subpart in cleaned:gmatch("[^/]+") do
                    local trimmed = subpart:match("^%s*(.-)%s*$")
                    if trimmed and trimmed ~= "" and trimmed ~= "*" then
                        table.insert(subparts, trimmed)
                    end
                end
                if #subparts > 0 then
                    table.insert(parts, table.concat(subparts, "/"))
                end
            end
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "/")
end

---
-- Apply solution folder group overrides or ambient workspace group nesting to a project.
--
-- @param prj table: Premake project object.
-- @param options table|nil: Fetch options with group setting.
-- @param ambient_host_group string|nil: Active ambient group in host workspace.
---
local function apply_project_group(prj, options, ambient_host_group)
    local override_group = options and options.group
    local internal_group = prj._internal_group or prj.group

    if override_group == false then
        -- Explicitly opt-out of grouping
        prj.group = internal_group or ""
        return
    end

    local composed_group = normalize_group_path(ambient_host_group, override_group, internal_group)
    prj.group = composed_group or ""
end

---
-- Remap filter criteria words (e.g. 'configurations:Debug' -> 'configurations:Debug-x64') using a map table.
--
-- @param expr string: Raw filter term expression.
-- @param map_table table: Mapping table of host value to dependency values.
-- @param prefix string: Criteria category prefix ("configurations" | "platforms").
-- @return string: Remapped filter expression string.
---
local function remap_filter_string(expr, map_table, prefix)
    if not map_table or type(expr) ~= "string" then
        return expr
    end

    local words = expr:explode(" or ")
    local remapped_words = {}
    local active_prefix = nil

    for _, raw_word in ipairs(words) do
        local word = raw_word
        local not_prefix = ""
        if word:startswith("not ") then
            not_prefix = "not "
            word = word:sub(5)
        end

        local colon_idx = word:find(":", 1, true)
        local current_prefix = active_prefix
        local value = word

        if colon_idx then
            current_prefix = word:sub(1, colon_idx - 1)
            value = word:sub(colon_idx + 1)
            active_prefix = current_prefix
        end

        if current_prefix and current_prefix:lower() == prefix:lower() then
            local value_not = ""
            if value:startswith("not ") then
                value_not = "not "
                value = value:sub(5)
            end

            local mapped_value = value
            for host_val, dep_vals in pairs(map_table) do
                local dep_list = (type(dep_vals) == "table") and dep_vals or { dep_vals }
                local matched = false
                for _, dep_val in ipairs(dep_list) do
                    if type(dep_val) == "string" and dep_val:lower() == value:lower() then
                        mapped_value = host_val
                        matched = true
                        break
                    end
                end
                if matched then
                    break
                end
            end

            if colon_idx then
                table.insert(remapped_words, not_prefix .. current_prefix .. ":" .. value_not .. mapped_value)
            else
                table.insert(remapped_words, not_prefix .. value_not .. mapped_value)
            end
        else
            table.insert(remapped_words, raw_word)
        end
    end

    return table.concat(remapped_words, " or ")
end

---
-- Remap configuration and platform filter criteria on a Premake block.
--
-- @param block table: Premake configuration block.
-- @param config_map table|nil: Configurations mapping table.
-- @param platform_map table|nil: Platforms mapping table.
-- @return table: The block with remapped criteria terms.
---
local function remap_block_filters(block, config_map, platform_map)
    if not block then return block end
    if not config_map and not platform_map then return block end

    local filter_list = block._filters or (block._criteria and block._criteria.terms)
    if not filter_list or #filter_list == 0 then
        return block
    end

    local new_filters = {}
    local changed = false

    for _, filter_expr in ipairs(filter_list) do
        local expr = filter_expr
        if config_map then
            expr = remap_filter_string(expr, config_map, "configurations")
        end
        if platform_map then
            expr = remap_filter_string(expr, platform_map, "platforms")
        end
        if expr ~= filter_expr then
            changed = true
        end
        table.insert(new_filters, expr)
    end

    if changed or block._filters ~= nil then
        block._filters = new_filters
        local crit, err = p.criteria.new(new_filters)
        if crit then
            block._criteria = crit
        end
    end

    return block
end

---
-- Apply configuration and platform matrix mappings across all blocks of a project.
--
-- @param prj table: Premake project object.
-- @param options table|nil: Fetch options with config_map or platform_map.
---
local function apply_matrix_mapping(prj, options)
    local config_map = options and options.config_map
    local platform_map = options and options.platform_map

    if not config_map and not platform_map then
        return
    end

    local blocks = prj.blocks or {}
    for _, block in ipairs(blocks) do
        remap_block_filters(block, config_map, platform_map)
    end

    local usages = prj.usages or {}
    for _, usg in ipairs(usages) do
        for _, block in ipairs(usg.blocks or {}) do
            remap_block_filters(block, config_map, platform_map)
        end
    end
end

---
-- Apply user configuration overrides, tags, solution folders, matrix remappings,
-- warnings, and custom configuration callback functions to a lifted project.
--
-- @param prj table: Premake project object.
-- @param options table|nil: Fetch options.
-- @param dep_name string: Dependency name.
-- @param host_workspace table: Active host workspace object.
-- @param ambient_group string|nil: Host ambient solution group.
---
local function apply_project_overrides(prj, options, dep_name, host_workspace, ambient_group)
    -- 0. Mark project as fetched
    prj._is_fetched = true
    prj._fetch_options = options
    prj._noinherit = true

    -- Preserve original internal group before overriding
    if prj._internal_group == nil then
        prj._internal_group = (prj.group ~= "" and prj.group ~= nil) and prj.group or nil
    end

    -- 1. Tag project
    local current_tags = prj.tags or {}
    local tags_list = {}
    for _, tag in ipairs(current_tags) do
        table.insert(tags_list, tag)
    end
    if not table.contains(tags_list, "fetched") then
        table.insert(tags_list, "fetched")
    end
    local dep_tag = "dependency:" .. dep_name
    if not table.contains(tags_list, dep_tag) then
        table.insert(tags_list, dep_tag)
    end
    prj.tags = tags_list

    -- 2. Apply Solution Folder / Group
    apply_project_group(prj, options, ambient_group)

    -- 3. Apply Declarative Warnings
    if options and options.warnings then
        p.api.scope.current = prj
        warnings(options.warnings)
    end

    -- 4. Apply Configuration and Platform Remapping
    apply_matrix_mapping(prj, options)

    -- 5. Execute Custom Config Callback
    if options and type(options.config) == "function" then
        p.api.scope.current = prj
        options.config(prj)
    end

    -- Restore host workspace scope
    p.api._setContainer(host_workspace.class, host_workspace.name)
end

m.normalize_group_path = normalize_group_path
m.apply_project_group = apply_project_group
m.remap_filter_string = remap_filter_string
m.remap_block_filters = remap_block_filters
m.apply_matrix_mapping = apply_matrix_mapping
m.apply_project_overrides = apply_project_overrides
