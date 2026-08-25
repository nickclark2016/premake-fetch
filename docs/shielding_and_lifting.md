# Shielding, Lifting & Sandboxing Architecture

One of the most complex challenges when integrating third-party Premake scripts is preventing build configuration leakage and resolving workspace hierarchy conflicts. `premake-fetch` provides an automated engine for lifting projects, sandboxing execution scopes, and shielding configurations.

---

## 1. Sandboxed Lua Execution

When a dependency's Premake script is executed, running it directly in Lua's global environment (`_G`) would cause side effects:
- Script variables pollute `_G`.
- Subsequent scripts could read or overwrite variables set by earlier scripts.
- The `include` directive could modify global directory stacks.

To solve this, `src/sandbox.lua` constructs a sandboxed environment for every fetched script:
1. **Isolated `_G` Table**: An `env` table is created where `env._G = env` and metatable `__index = _G`. Reads fall back to Premake globals, while writes are trapped inside `env`.
2. **Context Stacks**: `_SCRIPT` and `_SCRIPT_DIR` are isolated to the dependency folder during execution and restored on completion.
3. **Sandboxed `include()`**: Custom `include()` resolves relative paths within the dependency sandbox.
4. **Exports Table**: `env.exports` and any script return value (`return { ... }`) are finalized into the global dependency registry.

---

## 2. Workspace Project & Usage Lifting

External repositories usually define a standalone `workspace` so they can be generated and tested independently:

```lua
-- third_party/graphics_lib/premake5.lua
workspace "GraphicsLib"
    configurations { "Debug", "Release" }

    project "graphics_lib"
        kind "StaticLib"
        language "C"
        files { "src/**.c" }
```

When included in a host application workspace, having multiple independent workspaces would produce disjointed solution files. `src/lifting.lua` solves this automatically:

```mermaid
sequenceDiagram
    participant Host as Host Workspace ("EngineApp")
    participant Lifter as Lifting Engine
    participant Dep as Dependency Workspace ("GraphicsLib")

    Lifter->>Dep: Discover projects ("graphics_lib") and usages ("graphics_lib_usage")
    Lifter->>Host: Transfer usages (Host.usages["graphics_lib_usage"] = usage)
    Lifter->>Host: Transfer projects (Host.projects["graphics_lib"] = prj)
    Lifter->>Dep: Remove transient workspace "GraphicsLib" from global workspace table
    Lifter->>Host: Reactivate "EngineApp" container context
```

### Usage Lifting

If the dependency defines usage requirements via Premake usages (`usage "graphics_lib"`), these usages are lifted directly onto the host workspace so host projects can consume them via `uses { "graphics_lib" }`.

---

## 3. Configuration Shielding via Reflection

### The Problem

In standard Premake, any configuration setting declared at the `workspace` level (e.g. `warnings "Extra"`, `flags { "FatalWarnings" }`, `defines { "ENGINE_DEBUG" }`) is automatically inherited by **all** member projects.

When third-party libraries (which may not compile cleanly with strict compiler flags) are lifted into the host workspace, build errors often occur due to host compiler flags leaking into the dependency.

### The Solution

`premake-fetch` uses Premake's procedural reflection engine (`premake.field.get()`) to inspect every property in every configuration block:

1. **Field Classification**:
   ```lua
   local f = premake.field.get(field_name)
   local is_build_setting = f and f.scopes and table.contains(f.scopes, "config")
   ```
2. **Block Tagging**:
   - Blocks originating from the dependency script are marked with `_is_fetched = true` and `_inherited_from_wks = true`.
   - Host workspace blocks are identified as external origins.
3. **Engine Override (`p.oven.filterBlocks`)**:
   - When compiling configurations for a fetched project, host configuration blocks are dynamically inspected.
   - All host build settings (compiler flags, warning levels, macro definitions, include directories) are stripped out.
   - Container hierarchy properties (workspace location, project groupings) are preserved.
4. **Selective Inheritance (`inherit`)**:
   Developers can selectively opt in to inheriting specific host properties or all host properties:
   ```lua
   -- Opt in to inheriting host defines and includedirs
   fetch("my_lib", { path = "./vendor/my_lib" }, {
       inherit = { "defines", "includedirs" }
   })

   -- Opt in to inheriting all host workspace settings
   fetch("my_lib", { path = "./vendor/my_lib" }, {
       inherit = true
   })
   ```

---

## 4. Target Filtering & Additive Unions

Dependencies often contain auxiliary projects (samples, benchmarks, tests) that are not needed by the host project.

- **Filtering Options**:
  ```lua
  fetch("physics_lib", { git = "https://github.com/example-org/example-repo.git" }, {
      targets = { "physics_lib" },          -- Only lift the main library
      exclude = { "*unit_test*", "*demo*" } -- Exclude test and demo projects
  })
  ```
- **Link Pruning**: If an included project has internal links or dependencies (`links { "physics_tests" }`) to an excluded project, the dead link references are automatically pruned with a warning.
- **Additive Unions Across Consumers**: If Consumer A requests `targets = { "core" }` and later Consumer B requests `targets = { "core", "network" }`, the lifting engine additively lifts `"network"` and automatically restores previously pruned links without re-fetching or re-executing the dependency.

