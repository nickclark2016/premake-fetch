--
-- src/filtering.lua
-- Target whitelist/blacklist filtering, link pruning & additive project union.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

local p = premake
local m = premake.modules.fetch

---
-- Check if a given string matches any pattern in a list (exact matches or glob wildcards * and ?).
--
-- @param str string: The string to test.
-- @param pattern_list string|table: Pattern or list of patterns.
-- @return boolean: True if matched.
---
local function matches_pattern_list(str, pattern_list)
    if not pattern_list or not str then return false end
    if type(pattern_list) ~= "table" then
        pattern_list = { pattern_list }
    end

    local lower_str = str:lower()

    for _, pat in ipairs(pattern_list) do
        if type(pat) == "string" and pat ~= "" then
            local lower_pat = pat:lower()

            if lower_str == lower_pat then
                return true
            end

            -- Convert glob (* and ?) into Lua pattern
            local lua_pattern = lower_pat:gsub("([%(%)%.%%%+%-%[%^%$])", "%%%1")
            lua_pattern = lua_pattern:gsub("%?", "."):gsub("%*", ".*")
            lua_pattern = "^" .. lua_pattern .. "$"

            if lower_str:match(lua_pattern) then
                return true
            end
        end
    end

    return false
end

---
-- Determine whether a project should be lifted into the host workspace based on targets and exclude options.
--
-- @param prj_name string: Project name.
-- @param options table|nil: Fetch options.
-- @return boolean: True if project passes whitelist and blacklist criteria.
---
local function should_lift_project(prj_name, options)
    if not options then return true end

    -- 1. Check blacklist (exclude)
    if options.exclude and matches_pattern_list(prj_name, options.exclude) then
        return false
    end

    -- 2. Check whitelist (targets)
    if options.targets then
        return matches_pattern_list(prj_name, options.targets)
    end

    return true
end

---
-- Warn if any target patterns specified in options failed to match any discovered projects.
--
-- @param dep_name string: Dependency name.
-- @param all_project_names table: List of all project names in the dependency.
-- @param options table|nil: Fetch options.
---
local function check_unmatched_targets(dep_name, all_project_names, options)
    if not options or not options.targets then return end
    local target_list = options.targets
    if type(target_list) ~= "table" then
        target_list = { target_list }
    end

    for _, pat in ipairs(target_list) do
        if type(pat) == "string" and pat ~= "" then
            local matched = false
            for _, prj_name in ipairs(all_project_names) do
                if matches_pattern_list(prj_name, pat) then
                    matched = true
                    break
                end
            end
            if not matched then
                p.warnOnce("fetch-unmatched-target-" .. dep_name .. "-" .. pat,
                    "[fetch] Target pattern '%s' did not match any project in dependency '%s'", pat, dep_name)
            end
        end
    end
end

---
-- Prune links, dependson, and uses references from surviving projects to any excluded projects.
--
-- @param surviving_projects table: Array of projects that are being lifted.
-- @param excluded_names table: Map of project name to boolean for excluded projects.
---
local function prune_excluded_project_links(surviving_projects, excluded_names)
    if not excluded_names or not next(excluded_names) then return end

    for _, prj in ipairs(surviving_projects) do
        if prj.blocks then
            for _, block in ipairs(prj.blocks) do
                -- Prune links
                if block.links and type(block.links) == "table" then
                    block._pruned_links = block._pruned_links or {}
                    for i = #block.links, 1, -1 do
                        local link_target = block.links[i]
                        local target_name = (type(link_target) == "string" and link_target) or (type(link_target) == "table" and link_target.name)
                        if target_name and excluded_names[target_name] then
                            p.warnOnce("fetch-pruned-link-" .. prj.name .. "-" .. target_name,
                                "[fetch] Pruned link '%s' from project '%s' (target was excluded by fetch target filtering)",
                                target_name, prj.name)
                            block._pruned_links[target_name] = true
                            table.remove(block.links, i)
                            block.links[target_name] = nil
                        end
                    end
                end

                -- Prune dependson
                if block.dependson and type(block.dependson) == "table" then
                    block._pruned_dependson = block._pruned_dependson or {}
                    for i = #block.dependson, 1, -1 do
                        local dep_target = block.dependson[i]
                        local target_name = (type(dep_target) == "string" and dep_target) or (type(dep_target) == "table" and dep_target.name)
                        if target_name and excluded_names[target_name] then
                            block._pruned_dependson[target_name] = true
                            table.remove(block.dependson, i)
                            block.dependson[target_name] = nil
                        end
                    end
                end

                -- Prune uses
                if block.uses and type(block.uses) == "table" then
                    block._pruned_uses = block._pruned_uses or {}
                    for i = #block.uses, 1, -1 do
                        local use_target = block.uses[i]
                        local target_name = (type(use_target) == "string" and use_target) or (type(use_target) == "table" and use_target.name)
                        if target_name and excluded_names[target_name] then
                            block._pruned_uses[target_name] = true
                            table.remove(block.uses, i)
                            block.uses[target_name] = nil
                        end
                    end
                end
            end
        end
    end
end

---
-- Restore previously pruned links, dependson, and uses when a target is additively lifted.
--
-- @param surviving_projects table: Array of all currently lifted projects.
-- @param newly_lifted_names table: Map of newly lifted project names.
---
local function restore_lifted_project_links(surviving_projects, newly_lifted_names)
    if not newly_lifted_names or not next(newly_lifted_names) then return end

    for _, prj in ipairs(surviving_projects) do
        if prj.blocks then
            for _, block in ipairs(prj.blocks) do
                -- Restore links
                if block._pruned_links then
                    for name in pairs(newly_lifted_names) do
                        if block._pruned_links[name] then
                            block.links = block.links or {}
                            if not table.contains(block.links, name) then
                                table.insert(block.links, name)
                                block.links[name] = name
                            end
                            block._pruned_links[name] = nil
                        end
                    end
                end

                -- Restore dependson
                if block._pruned_dependson then
                    for name in pairs(newly_lifted_names) do
                        if block._pruned_dependson[name] then
                            block.dependson = block.dependson or {}
                            if not table.contains(block.dependson, name) then
                                table.insert(block.dependson, name)
                                block.dependson[name] = name
                            end
                            block._pruned_dependson[name] = nil
                        end
                    end
                end

                -- Restore uses
                if block._pruned_uses then
                    for name in pairs(newly_lifted_names) do
                        if block._pruned_uses[name] then
                            block.uses = block.uses or {}
                            if not table.contains(block.uses, name) then
                                table.insert(block.uses, name)
                                block.uses[name] = name
                            end
                            block._pruned_uses[name] = nil
                        end
                    end
                end
            end
        end
    end
end

---
-- Additively lift additional projects into the host workspace when a subsequent fetch call
-- requests targets that were excluded during earlier fetch calls.
--
-- @param name string: Dependency name.
-- @param options table: Fetch options with targets/exclude specifications.
---
local function apply_additive_targets(name, options)
    local dep_state = m._dependency_projects and m._dependency_projects[name]
    if not dep_state or not options then return end

    local newly_lifted_projects = {}
    local newly_lifted_names = {}

    -- Check for unmatched target patterns in secondary fetch
    check_unmatched_targets(name, dep_state.all_project_names, options)

    for _, item in ipairs(dep_state.candidate_projects) do
        local prj = item.prj
        -- If project was not previously lifted, check if the new options want to lift it
        if not dep_state.lifted_names[prj.name] then
            if should_lift_project(prj.name, options) then
                local host_workspace = dep_state.host_workspace
                local projects = host_workspace.projects
                table.insert(projects, prj)
                projects[prj.name] = prj

                if not item.is_bare then
                    local translated_blocks = {}
                    for _, block in ipairs(item.workspace_blocks) do
                        local clean_block = m.sanitize_inherited_workspace_block(block, prj)
                        table.insert(translated_blocks, clean_block)
                    end
                    prj.blocks = table.join(translated_blocks, prj.blocks)
                    prj.workspace = host_workspace
                end

                m.apply_project_overrides(prj, options, name, host_workspace, dep_state.ambient_group)

                table.insert(dep_state.lifted_projects, prj)
                dep_state.lifted_names[prj.name] = true
                dep_state.excluded_names[prj.name] = nil

                table.insert(newly_lifted_projects, prj)
                newly_lifted_names[prj.name] = true

                if p.verbosef then
                    p.verbosef("[fetch] Additively lifted project '%s' for dependency '%s'", prj.name, name)
                end
            end
        end
    end

    if #newly_lifted_projects > 0 then
        -- 1. Restore links/dependson/uses pointing to newly lifted projects across ALL lifted projects
        restore_lifted_project_links(dep_state.lifted_projects, newly_lifted_names)

        -- 2. Prune links from the newly lifted projects to any STILL excluded projects
        prune_excluded_project_links(newly_lifted_projects, dep_state.excluded_names)

        -- 3. Update m.graph
        if m.graph and m.graph[name] then
            m.graph[name].lifted_projects = {}
            for _, prj in ipairs(dep_state.lifted_projects) do
                table.insert(m.graph[name].lifted_projects, prj.name)
            end
        end
    end
end

m.matches_pattern_list = matches_pattern_list
m.should_lift_project = should_lift_project
m.check_unmatched_targets = check_unmatched_targets
m.prune_excluded_project_links = prune_excluded_project_links
m.restore_lifted_project_links = restore_lifted_project_links
m.apply_additive_targets = apply_additive_targets
