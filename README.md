# premake-fetch

`premake-fetch` is a module for [Premake](https://premake.github.io/) that enables build scripts to dynamically declare and fetch external dependencies during the project generation phase.

Instead of requiring developers to manually vendor third-party libraries in-tree or manage complex Git submodules, `premake-fetch` automatically retrieves external sources and incorporates their Premake project definitions directly into your workspace.

> [!NOTE]
> This repository serves as a **proof of concept (PoC)** to validate API design, user experience, and dependency resolution behavior before proposing this functionality for integration directly into [premake/premake-core](https://github.com/premake/premake-core).

---

## Progress Checklist

- [x] **Git Repositories**
  - [x] Cloning remote Git repositories
  - [x] Branch tracking (`branch`)
  - [x] Tag tracking (`tag`)
  - [x] Commit SHA pinning (`commit`)
- [x] **Local File System**
  - [x] Local directory path references (`path` / `local`)
  - [x] Direct Lua script file targeting
  - [x] Custom script selection (`script = "custom.lua"`)
- [ ] **HTTP(S) Archives**
  - [ ] Downloading `.zip` archives over HTTP(S)
  - [ ] Extracting archive files into dependency cache
- [x] **Premake Workspace Integration**
  - [x] Sandboxed inclusion of fetched `premake5.lua`
  - [x] Global namespace isolation (traps accidental global variable leaks)
  - [x] Dynamic project lifting into host workspace (with workspace-property filtering)
  - [x] Dependency caching (`.premake/fetch_cache/`)
  - [x] Deduplication of identical dependencies across projects
- [x] **Exports & Registry System**
  - [x] Dependency `exports` table and script return values
  - [x] Global registry lookup via `fetch.get(name)` / `premake.modules.fetch.get(name)`
  - [x] Cross-dependency export consumption
  - [x] Host option pass-through (`fetch_options`)
- [x] **Configuration Overrides**
  - [x] Solution folder / group assignment (`group`)
  - [x] Declarative compiler warning overrides (`warnings`)
  - [x] Custom project configuration callbacks (`config = function(prj) ... end`)
  - [x] Automatic project tagging (`fetched`, `dependency:<name>`)
- [x] **Test & Validation Suite**
  - [x] Unit test suite (`premake5 test`)
  - [x] End-to-end build & execution validation (`premake5 validate-build`)

---

## Key Goals & Motivation

* **Automated Dependency Management**: Declare external dependencies directly within Premake build scripts.
* **No In-Tree Vendoring**: Keep repository sizes lean without committing third-party source trees into your main project repository.
* **Submodule Alternative**: Avoid git submodule friction, detached HEAD states, and recursive sync headaches across different developer environments.
* **Seamless Workspace Integration**: Fetched dependencies containing a `premake5.lua` script have their project definitions automatically lifted into the active host workspace.
* **Sandboxed & Safe**: Dependencies execute within an isolated environment, preventing accidental global variable pollution while preserving options and API registrations.
* **Declarative Customization**: Easily organize dependencies into IDE solution folders, disable vendor warnings, or inject build settings without modifying upstream scripts.

---

## Target Support

`premake-fetch` targets clean, lightweight support for the primary methods developers use to distribute C/C++ source dependencies:

* **Git Repositories**: Fetch repositories via HTTP(S) or SSH, with support for tracking specific branches, release tags, or exact commit hashes.
* **Local File System**: Reference local paths, sibling directories, or specific `.lua` scripts for rapid local development and offline workflows.
* **HTTP(S) Archives** *(Planned)*: Download and extract archived source distributions (`.zip`, etc.) over secure HTTPS connections.

---

## Non-Goals

To maintain a clean scope and lightweight core, `premake-fetch` intentionally excludes:

* **Non-Premake Build Systems**: `premake-fetch` will not attempt to wrap, convert, or build external projects using CMake, Meson, MSBuild, Autotools, or arbitrary custom build systems. External dependencies must provide a Premake script (`premake5.lua` or custom) to be integrated automatically into the workspace.
* **Universal Package Management**: It is not a replacement for full-fledged system package managers (such as `vcpkg`, `conan`, `apt`, or `brew`). It does not intend to support every possible artifact host, binary registry, or proprietary source distribution protocol.

---

## Installation & Setup

Include or require the module in your root `premake5.lua`:

```lua
-- When vendored or included directly:
include "path/to/premake-fetch/fetch"

-- Or when installed as a Premake module:
require "fetch"
```

---

## Quickstart Example

Call `fetch()` inside a `workspace` scope to pull in dependencies and consume their exported metadata and lifted project targets:

```lua
include "path/to/premake-fetch/fetch"

workspace "MyApplication"
    configurations { "Debug", "Release" }
    architecture "x86_64"

    -- Fetch a dependency from Git with options
    local fmt = fetch("fmt", {
            git = {
                url = "https://github.com/fmtlib/fmt.git",
                tag = "10.2.1"
            }
        }, {
            group = "Vendor",     -- Place in IDE folder "Vendor"
            warnings = "Off"      -- Suppress warnings in vendor code
        })

    project "MyApp"
        kind "ConsoleApp"
        language "C++"
        cppdialect "C++20"
        files { "src/**.cpp" }
        
        -- Use exported include directory and link against the lifted project
        includedirs { fmt.include_dir }
        links { "fmt" }
```

---

## API & Usage Syntax

`premake-fetch` supports two flexible calling conventions:

### 1. Multi-Argument Syntax (`name`, `source`, `[options]`)

```lua
local dep = fetch("my-lib", {
        git = { url = "https://github.com/example/my-lib.git", branch = "main" }
    }, {
        group = "Vendor",
        warnings = "Off"
    })
```

### 2. Single-Table Configuration Syntax

```lua
local dep = fetch({
        name = "my-lib",
        git = {
            url = "https://github.com/example/my-lib.git",
            branch = "main"
        },
        group = "Vendor",
        warnings = "Off"
    })
```

---

## Dependency Sources

### 1. Git Repositories

Fetch from a remote Git repository by branch, tag, or specific commit:

```lua
-- Track a specific branch
fetch("lib_branch", {
        git = {
            url = "https://github.com/example/my-project.git",
            branch = "main"
        }
    })

-- Pin to a release tag
fetch("lib_tag", {
        git = {
            url = "https://github.com/example/my-project.git",
            tag = "v1.2.0"
        }
    })

-- Pin to an exact commit SHA
fetch("lib_commit", {
        git = {
            url = "https://github.com/example/my-project.git",
            commit = "a1b2c3d4e5f678901234567890abcdef12345678"
        }
    })
```

### 2. Local File System

Reference a local dependency on disk (ideal for monorepos, sibling directories, or offline development):

```lua
-- Directory containing premake5.lua (relative to calling script)
fetch("my_local_lib", {
        path = "../my_local_lib"
    })

-- Using 'local' key alias
fetch("my_local_lib", {
        ["local"] = "../my_local_lib"
    })

-- Targeting a custom Premake script inside the directory
fetch("custom_script_lib", {
        path = "../my_local_lib"
    }, {
        script = "custom_build.lua"
    })

-- Directly referencing a standalone script file
fetch("direct_file_lib", {
        path = "../scripts/standalone_project.lua"
    })
```

### 3. HTTP(S) Archives *(Planned)*

```lua
fetch("my-project", {
        url = "https://example.com/releases/my-project-1.0.0.zip"
    })
```

---

## Configuration Overrides

`premake-fetch` gives the host workspace full control over how fetched projects are configured and organized:

| Option | Type | Description |
| :--- | :--- | :--- |
| `group` | `string` | Sets the IDE solution folder/group for the dependency's projects (e.g. `"Vendor"` or `"ThirdParty/Graphics"`). |
| `warnings` | `string` | Sets compiler warning level for the fetched projects (e.g. `"Off"`, `"Extra"`, `"Default"`). |
| `script` | `string` | Specifies an alternate build script filename (defaults to `"premake5.lua"`). |
| `config` | `function(prj)` | Custom callback executed with the project active in scope, allowing arbitrary Premake API calls. |

### Example: Using Overrides and Config Callbacks

```lua
fetch("vendor_lib", {
        path = "./vendor/vendor_lib"
    }, {
        group = "ThirdParty/Libs",
        warnings = "Off",
        config = function(prj)
            defines { "VENDOR_CUSTOM_FLAG=1", "DISABLE_UNNEEDED_FEATURE" }
            includedirs { "custom/extra/includes" }
        end
    })
```

### Project Tagging & Filtering

Every project lifted by `premake-fetch` is automatically assigned the following tags in `prj.tags`:
* `"fetched"`
* `"dependency:<name>"` (e.g. `"dependency:fmt"`)

You can apply Premake filters targeting all fetched dependencies or specific ones:

```lua
filter { "tags:fetched" }
    fatalwarnings "All"
filter {}
```

---

## Exports & Registry System

Dependencies can share include paths, compiler flags, and metadata with the host script or other dependencies.

### In the Dependency (`premake5.lua`):

A fetched script can populate the sandboxed `exports` table or return a table:

```lua
-- Method A: Assigning to exports
exports.include_dir = path.join(_SCRIPT_DIR, "include")
exports.version = "2.4.0"

-- Method B: Returning a table
return {
    include_dir = path.join(_SCRIPT_DIR, "include"),
    version = "2.4.0"
}
```

### In the Host Script / Consumers:

```lua
-- 1. Direct return from fetch()
local my_dep = fetch("my_dep", {
        path = "./vendor/my_dep"
    })
print("Fetched version: " .. my_dep.version)

project "MyApp"
    includedirs { my_dep.include_dir }

-- 2. Global registry lookup (available across any script)
local dep_exports = fetch.get("my_dep")
-- (or via premake.modules.fetch.get("my_dep"))
```

### Sandboxing & Option Pass-Through

* **Global Isolation**: Accidental global variable assignments within fetched scripts are trapped in the sandbox and will not leak into the host environment.
* **Option Access**: Custom options passed to `fetch(..., { my_flag = true })` are accessible inside the dependency script via the global table `fetch_options`.
* **API Registration**: Premake registrations such as `newoption` or custom actions defined in dependencies safely propagate to Premake's global registry.

---

## Running Tests

`premake-fetch` includes comprehensive unit tests and end-to-end compiler/linker validation suites.

### 1. Unit Tests

Run the full suite of unit tests verifying API signatures, sandboxing, overrides, and path providers:

```bash
premake5 test
```

### 2. End-to-End Build Validation

Generate project files, compile test fixtures with MSBuild, and execute the resulting C and C++ test binaries:

```bash
premake5 validate-build
```

---

## Contributing & Feedback

As this project is a proof of concept targeting integration into [premake-core](https://github.com/premake/premake-core), feedback, issue reports, and design discussions are highly welcomed!

## License

This project is licensed under the BSD 3-Clause License. See [LICENSE.txt](LICENSE.txt) for details.

