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
- [ ] **HTTP(S) Archives**
  - [ ] Downloading `.zip` archives over HTTP(S)
  - [ ] Extracting archive files into dependency cache
- [x] **Local File System**
  - [x] Local path references (`path`)
- [x] **Premake Workspace Integration**
  - [x] Sandboxed inclusion of fetched `premake5.lua`
  - [x] Dynamic project lifting into host workspace
  - [x] Dependency caching (`.premake/fetch_cache/`)

---

## Key Goals & Motivation

* **Automated Dependency Management**: Declare external dependencies directly within Premake build scripts.
* **No In-Tree Vendoring**: Keep repository sizes lean without committing third-party source trees into your main project repository.
* **Submodule Alternative**: Avoid git submodule friction, detached HEAD states, and recursive sync headaches across different developer environments.
* **Seamless Workspace Integration**: Fetched dependencies containing a `premake5.lua` build script have their project definitions automatically lifted into the active workspace.

---

## Target Support

`premake-fetch` targets clean, lightweight support for the primary methods developers use to distribute C/C++ source dependencies:

* **Git Repositories**: Fetch repositories via HTTP(S) or SSH, with support for tracking specific branches, release tags, or exact commit hashes.
* **HTTP(S) Archives**: Download and extract archived source distributions (`.zip`, etc.) over secure HTTPS connections.
* **Local File System**: Reference local paths or sibling directories for local development and offline workflows.

---

## Non-Goals

To maintain a clean scope and lightweight core, `premake-fetch` intentionally excludes:

* **Non-Premake Build Systems**: `premake-fetch` will not attempt to wrap, convert, or build external projects using CMake, Meson, MSBuild, Autotools, or arbitrary custom build systems. External dependencies must provide a `premake5.lua` script to be integrated automatically into the workspace.
* **Universal Package Management**: It is not a replacement for full-fledged system package managers (such as `vcpkg`, `conan`, `apt`, or `vcpkg`). It does not intend to support every possible artifact host, binary registry, or proprietary source distribution protocol.

---

## Usage

### Loading the Module

To use `premake-fetch`, include `fetch.lua` prior to defining your workspace:

```lua
include "path/to/premake-fetch/fetch"
```

### Basic Example

Call `fetch()` inside a `workspace` scope:

```lua
include "path/to/premake-fetch/fetch"

workspace "MyApplication"
    configurations { "Debug", "Release" }
    architecture "x86_64"

    -- Fetch a dependency from a Git repository
    fetch("my-project", {
        git = {
            url = "https://github.com/example/my-project.git",
            branch = "main"
        }
    })

    project "MyApp"
        kind "ConsoleApp"
        language "C++"
        files { "src/**.cpp" }
        uses { "my-project" } -- Consume the my-project target
```

---

## Dependency Source Examples

### 1. Git Repository

Fetch from a remote Git repository by branch, tag, or commit:

```lua
-- Track a specific branch
fetch({
    name = "my-project",
    git = {
        url = "https://github.com/example/my-project.git",
        branch = "main"
    }
})

-- Track a specific tag
fetch({
    name = "my-project",
    git = {
        url = "https://github.com/example/my-project.git",
        tag = "v1.0.0"
    }
})

-- Track a specific commit
fetch({
    name = "my-project",
    git = {
        url = "https://github.com/example/my-project.git",
        commit = "<commit_sha>"
    }
})
```

### 2. HTTP(S) Archive File

Fetch and extract an archive (`.zip`) directly from a URL:

```lua
fetch({
    name = "my-project",
    url = {
        location = "https://my-project.com/my-project.zip"
    }
})
```

### 3. Local File System

Reference a local dependency directory on disk (useful during active multi-repository development):

```lua
fetch("my_local_lib", {
    path = "../my_local_lib"
})
```

---

## How It Works

1. **Cache Directory**: Dependencies are fetched into a `.premake/fetch_cache/<name>` directory located in your working directory.
2. **Syncing & Verification**:
   * For Git sources, `premake-fetch` checks the existing local repo SHA/ref against the declared target and performs clones, fetches, or checkouts as necessary.
3. **Workspace Project Lifting**:
   * If the fetched directory contains a `premake5.lua` script, `premake-fetch` executes it in a sandboxed context and automatically lifts its generated projects into the host `workspace`, ensuring build configuration settings and target rules flow through seamlessly.

---

## Contributing & Feedback

As this project is a proof of concept targeting integration into [premake-core](https://github.com/premake/premake-core), feedback, issue reports, and design discussions are highly welcomed!

## License

This project is licensed under the BSD 3-Clause License. See [LICENSE.txt](LICENSE.txt) for details.
