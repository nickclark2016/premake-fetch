--
-- src/lifting.lua
-- Workspace project extraction, usage lifting & sandboxed inclusion workflow.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Lift workspace usages (usage projects) from a dependency workspace into the host workspace.
--
-- @param source_wks table: Dependency workspace object.
-- @param target_wks table: Host workspace object.
-- @param options table|nil: Fetch options (optional, used for config_map/platform_map remapping).
---
local function lift_workspace_usages(source_wks, target_wks, options)
    if not source_wks.usages then return end
    target_wks.usages = target_wks.usages or {}

    local config_map = options and options.config_map
    local platform_map = options and options.platform_map

    for _, usg in ipairs(source_wks.usages) do
        table.insert(target_wks.usages, usg)
        if target_wks.usages[usg.name] ~= nil then
            p.warnOnce("fetch-usage-collision-" .. usg.name, "Workspace usage '%s' from '%s' collided with existing usage; host usage retained", usg.name, source_wks.name)
        else
            target_wks.usages[usg.name] = usg
            if config_map or platform_map then
                for _, block in ipairs(usg.blocks or {}) do
                    m.remap_block_filters(block, config_map, platform_map)
                end
            end
        end
        usg.workspace = target_wks
    end
end

---
-- Execute a dependency Premake script within an isolated sandbox environment,
-- extract projects and usages, apply target filtering, promote them into the host workspace,
-- and apply configuration shielding and overrides.
--
-- @param name string: Dependency name.
-- @param script_file string: Absolute path to dependency premake5.lua.
-- @param dep_dir string: Dependency directory path.
-- @param options table: Fetch options.
-- @param host_workspace table: Active host workspace object.
-- @return table: Final exports table for the dependency.
---
local function sandboxed_include(name, script_file, dep_dir, options, host_workspace)
    -- Capture ambient host group before sandbox execution
    local ambient_group_obj = p.api.scope.group
    local ambient_group = (ambient_group_obj and ambient_group_obj.name) or (type(ambient_group_obj) == "string" and ambient_group_obj) or nil

    -- Determine what the existing workspaces, projects, and usages are
    local existing_workspaces = {}
    for wks in p.global.eachWorkspace() do
        existing_workspaces[wks.name] = wks
    end

    local existing_projects = {}
    for _, prj in ipairs(host_workspace.projects) do
        existing_projects[prj.name] = prj
    end

    local existing_usages = {}
    if host_workspace.usages then
        for _, usg in ipairs(host_workspace.usages) do
            existing_usages[usg.name] = usg
        end
    end

    local env, exports = m.create_sandbox_env(name, dep_dir, script_file, options, host_workspace)

    local prev_global_dir = _G._SCRIPT_DIR
    local prev_global_script = _G._SCRIPT
    _G._SCRIPT = script_file
    _G._SCRIPT_DIR = dep_dir

    -- Temporarily clear active group scope during sandbox execution so dependency projects only capture explicitly declared internal groups
    p.api.scope.group = nil

    local result, err = m.run_script_in_env(script_file, env)

    _G._SCRIPT_DIR = prev_global_dir
    _G._SCRIPT = prev_global_script

    if err then
        p.api.scope.group = ambient_group_obj
        error("Error executing dependency script '" .. script_file .. "': " .. tostring(err), 2)
    end

    -- If the current workspace is now different than host_workspace, then we know it was created by the included file.
    -- The projects in these workspaces need to be moved to the host_workspace, and the workspace itself can be removed.
    -- If the current workspace is the same as the host_workspace, then we know the included file just added projects to the existing workspace, and no further action is necessary.
    local new_workspaces = {}
    for wks in p.global.eachWorkspace() do
        if existing_workspaces[wks.name] == nil then
            new_workspaces[wks.name] = wks
        end
    end

    local candidate_projects = {}
    local all_project_names = {}
    local lifted_projects = {}
    local excluded_project_names = {}

    -- Step 1: Discover all projects from newly created workspaces
    for _, wks in pairs(new_workspaces) do
        if p.verbosef then
            p.verbosef("[fetch] Lifting projects from workspace %s into workspace %s", wks.name, host_workspace.name)
        end
        lift_workspace_usages(wks, host_workspace, options)

        local workspace_blocks = wks.blocks
        for _, prj in ipairs(wks.projects) do
            table.insert(candidate_projects, {
                prj = prj,
                workspace_blocks = workspace_blocks,
                is_bare = false
            })
            table.insert(all_project_names, prj.name)
        end
    end

    -- Step 2: Also discover bare projects added directly to host_workspace
    for i = #host_workspace.projects, 1, -1 do
        local prj = host_workspace.projects[i]
        if existing_projects[prj.name] == nil and not prj._is_fetched then
            local is_wks_prj = false
            for _, c in ipairs(candidate_projects) do
                if c.prj == prj then is_wks_prj = true; break end
            end
            if not is_wks_prj then
                table.insert(candidate_projects, {
                    prj = prj,
                    workspace_blocks = {},
                    is_bare = true
                })
                table.insert(all_project_names, prj.name)
            end
        end
    end

    -- Check for unmatched target patterns
    m.check_unmatched_targets(name, all_project_names, options)

    -- Step 3: Evaluate target filtering and lift matching projects
    for _, item in ipairs(candidate_projects) do
        local prj = item.prj
        if m.should_lift_project(prj.name, options) then
            if not item.is_bare then
                local projects = host_workspace.projects
                table.insert(projects, prj)
                projects[prj.name] = prj

                local translated_blocks = {}
                for _, block in ipairs(item.workspace_blocks) do
                    local clean_block = m.sanitize_inherited_workspace_block(block, prj)
                    table.insert(translated_blocks, clean_block)
                end
                prj.blocks = table.join(translated_blocks, prj.blocks)
                prj.workspace = host_workspace
            end

            table.insert(lifted_projects, prj)
        else
            excluded_project_names[prj.name] = true
            if p.verbosef then
                p.verbosef("[fetch] Excluding project '%s' from dependency '%s' based on target filtering", prj.name, name)
            end
            if item.is_bare then
                local idx = table.indexof(host_workspace.projects, prj)
                if idx then
                    table.remove(host_workspace.projects, idx)
                end
                host_workspace.projects[prj.name] = nil
            end
        end
    end

    -- Step 4: Apply overrides to all lifted projects
    for _, prj in ipairs(lifted_projects) do
        m.apply_project_overrides(prj, options, name, host_workspace, ambient_group)
    end

    -- Step 5: Prune links/dependson/uses to excluded projects from surviving projects
    m.prune_excluded_project_links(lifted_projects, excluded_project_names)

    -- Step 6: Remove the new workspace(s) from the global list of workspaces
    local root = p.api.rootContainer()
    local global_workspaces = root.workspaces
    for _, wks in pairs(new_workspaces) do
        if p.verbosef then
            p.verbosef("[fetch] Removing workspace %s from global list of workspaces", wks.name)
        end
        local idx = table.indexof(global_workspaces, wks)
        if idx then
            table.remove(global_workspaces, idx)
        end
        global_workspaces[wks.name] = nil
    end

    -- Step 7: Reactivate the original container and restore host group scope
    p.api._setContainer(host_workspace.class, host_workspace.name)
    p.api.scope.group = ambient_group_obj

    local script_exports = env.exports or exports
    local final_exports = m.finalize_exports(name, script_exports, result)

    local lifted_names = {}
    for _, prj in ipairs(lifted_projects) do
        lifted_names[prj.name] = true
    end

    -- Cache dependency project state for additive union
    m._dependency_projects[name] = {
        candidate_projects = candidate_projects,
        all_project_names = all_project_names,
        lifted_projects = lifted_projects,
        lifted_names = lifted_names,
        excluded_names = excluded_project_names,
        host_workspace = host_workspace,
        dep_dir = dep_dir,
        ambient_group = ambient_group,
        options = options
    }

    if m.graph and m.graph[name] then
        m.graph[name].lifted_projects = {}
        for _, prj in ipairs(lifted_projects) do
            table.insert(m.graph[name].lifted_projects, prj.name)
        end
        m.graph[name].exports = final_exports
    end

    return final_exports
end

m.lift_workspace_usages = lift_workspace_usages
m.sandboxed_include = sandboxed_include
