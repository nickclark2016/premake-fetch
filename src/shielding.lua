--
-- src/shielding.lua
-- Premake reflection field classifier & engine overrides (filterBlocks, configset compile, shielding).
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Inspect a Premake field's registration, scope, container capability, and paths via Premake reflection.
-- Caches classification results for high performance.
--
-- @param field_name string: The Premake field name to classify.
-- @return table: Field classification metadata.
---
local function classify_field(field_name)
    if m._field_classification_cache[field_name] ~= nil then
        return m._field_classification_cache[field_name]
    end

    local f = p.field.get(field_name)
    if not f then
        -- Block metadata fields used internally by Premake
        local is_block_metadata = (field_name:sub(1, 1) == "_")
        local info = {
            is_registered = false,
            is_block_metadata = is_block_metadata,
            can_inherit_from_workspace = is_block_metadata,
            is_workspace_only = false,
            is_path_field = false,
        }
        m._field_classification_cache[field_name] = info
        return info
    end

    local scopes = f.scopes or { f.scope }
    local can_project = p.container.classCanContain(p.project, scopes)
    local is_config = table.contains(scopes, "config")
    local is_workspace_only = not can_project

    -- A workspace block property is inherited by member projects if it is a configuration/build setting
    local can_inherit = can_project and is_config

    local info = {
        is_registered = true,
        field = f,
        is_workspace_only = is_workspace_only,
        is_config = is_config,
        can_inherit_from_workspace = can_inherit,
        is_path_field = (f.paths == true),
    }

    m._field_classification_cache[field_name] = info
    return info
end

---
-- Sanitize an inherited workspace block by stripping workspace-only fields and attaching origin metadata.
--
-- @param block table: Raw workspace block.
-- @param prj table: Destination project object.
-- @return table: Sanitized inherited block.
---
local function sanitize_inherited_workspace_block(block, prj)
    local clean_block = {}

    for k, v in pairs(block) do
        local info = classify_field(k)

        if info.can_inherit_from_workspace then
            if type(v) == "table" then
                clean_block[k] = table.deepcopy(v)
            else
                clean_block[k] = v
            end
        end
    end

    clean_block._origin = prj
    clean_block._inherited_from_wks = true
    clean_block._is_fetched = true
    return clean_block
end

m.classify_field = classify_field
m.sanitize_inherited_workspace_block = sanitize_inherited_workspace_block

-- Hook Premake's oven filterBlocks using procedural reflection
p.oven = p.oven or {}

if not p.oven.filterBlocks then
    p.oven.filterBlocks = function(container, context)
        local blocks = {}
        local filter = (context and context.terms) or context or {}

        if container.parent and not container.noinherit then
            local parent_blocks = p.oven.filterBlocks(container.parent, context)
            for _, blk in ipairs(parent_blocks) do
                table.insert(blocks, blk)
            end
        end

        local cblocks = container.blocks or {}
        local abspath = filter.files
        local basedir

        for _, block in ipairs(cblocks) do
            if abspath and block._basedir and block._basedir ~= basedir then
                basedir = block._basedir
                filter.files = path.getrelative(basedir, abspath)
            end

            if not filter or not block._criteria or p.criteria.matches(block._criteria, filter) then
                table.insert(blocks, block)
            end
        end

        filter.files = abspath
        return blocks
    end
end

p.override(p.configset, "compile", function(base, cset, filter)
    if cset and cset._is_fetched and p.oven and p.oven.filterBlocks then
        local result = p.configset.new()
        result.blocks = p.oven.filterBlocks(cset, filter)
        result.compiled = true
        return result
    end
    return base(cset, filter)
end)

p.override(p.configset, "_fetchDirect", function(base, cset, field, filter, ctx, origin)
    if cset and (cset._noinherit or cset.noinherit or cset._is_fetched) then
        local old_parent = cset.parent
        cset.parent = nil
        local val = base(cset, field, filter, ctx, origin)
        cset.parent = old_parent
        return val
    end
    return base(cset, field, filter, ctx, origin)
end)

p.override(p.configset, "_fetchMerged", function(base, cset, field, filter, ctx, origin)
    if cset and (cset._noinherit or cset.noinherit or cset._is_fetched) then
        local old_parent = cset.parent
        cset.parent = nil
        local val = base(cset, field, filter, ctx, origin)
        cset.parent = old_parent
        return val
    end
    return base(cset, field, filter, ctx, origin)
end)

p.override(p.oven, "filterBlocks", function(base, container, context)
    local blocks = base(container, context)

    if not container or not container._is_fetched then
        return blocks
    end

    local raw_inherit = container._fetch_options and container._fetch_options.inherit
    local inherit_all = (raw_inherit == true)
    local inherit_opts = {}

    if type(raw_inherit) == "table" then
        for k, v in pairs(raw_inherit) do
            if type(k) == "number" and type(v) == "string" then
                inherit_opts[v] = true
            else
                inherit_opts[k] = (v == true)
            end
        end
    end

    local isolated_blocks = {}

    local function is_project_block(blk)
        if blk._origin == container then
            return true
        end
        if container._cfgset and blk._origin == container._cfgset then
            return true
        end
        if container.project and blk._origin == container.project then
            return true
        end
        if blk._origin and type(blk._origin) == "table" and blk._origin.name and container.name and blk._origin.name == container.name then
            return true
        end
        return false
    end

    local function is_global_block(blk)
        local root = p.api and p.api.rootContainer and p.api.rootContainer()
        if root and (blk._origin == root or blk._origin == p.api.scope.global) then
            return true
        end
        return false
    end

    for _, blk in ipairs(blocks) do
        -- If the block originated from the project itself, inherited from the dependency workspace, or is a Premake global system block, keep it
        if is_project_block(blk) or blk._inherited_from_wks or is_global_block(blk) then
            table.insert(isolated_blocks, blk)
        else
            -- Block originated from host workspace: filter out build settings via reflection unless opted in
            local sanitized_host_blk = {}
            local has_content = false

            for k, v in pairs(blk) do
                if k:sub(1, 1) == "_" then
                    if k == "_removes" and type(v) == "table" then
                        local sanitized_removes = {}
                        local has_removes = false
                        for rk, rv in pairs(v) do
                            local rf = p.field.get(rk)
                            local is_rem_build_setting = rf and rf.scopes and table.contains(rf.scopes, "config")
                            local should_strip_rem = is_rem_build_setting and not inherit_all and (inherit_opts[rk] ~= true)
                            if not should_strip_rem then
                                sanitized_removes[rk] = rv
                                has_removes = true
                            end
                        end
                        if has_removes then
                            sanitized_host_blk._removes = sanitized_removes
                            has_content = true
                        end
                    else
                        sanitized_host_blk[k] = v
                    end
                else
                    local f = p.field.get(k)
                    local is_build_setting = f and f.scopes and table.contains(f.scopes, "config")

                    local should_strip = is_build_setting
                    if should_strip and (inherit_all or inherit_opts[k] == true) then
                        should_strip = false
                    end

                    if not should_strip then
                        sanitized_host_blk[k] = v
                        has_content = true
                    end
                end
            end

            if has_content then
                table.insert(isolated_blocks, sanitized_host_blk)
            end
        end
    end

    return isolated_blocks
end)
