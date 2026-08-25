--
-- premake5.lua
-- Premake module build script and test/validation actions.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

require('fetch')


newaction {
    trigger = "test",
    description = "Run the tests",
    execute = function()
        test = require "self-test"
        premake.action.call("self-test")
    end
}

newoption {
    trigger = "test-all",
    description = "Run all unit tests, including slower network and I/O"
}

newoption {
    trigger = "test-only",
    value = "suite[.test]",
    description = "When testing, run only the specified suite or test"
}

newoption {
    trigger = "action",
    value = "NAME",
    description = "Premake generator action to use for validate-build (e.g., vs2022, vs2026, ninja, gmake2)"
}

local function find_vswhere()
    local program_files_x86 = os.getenv("ProgramFiles(x86)") or "C:\\Program Files (x86)"
    local program_files = os.getenv("ProgramFiles") or "C:\\Program Files"

    local candidates = {
        path.join(program_files_x86, "Microsoft Visual Studio/Installer/vswhere.exe"),
        path.join(program_files, "Microsoft Visual Studio/Installer/vswhere.exe"),
    }

    for _, cand in ipairs(candidates) do
        if os.isfile(cand) then
            return cand
        end
    end

    local path_search = os.outputof("where.exe vswhere.exe 2>nul")
    if path_search and #path_search > 0 then
        local first_line = path_search:match("([^\r\n]+)")
        if first_line and os.isfile(first_line) then
            return first_line
        end
    end

    return nil
end

local function find_msbuild(vs_action)
    if os.host() ~= "windows" then return nil end

    local vswhere = find_vswhere()
    if vswhere then
        local version_filter = ""
        if vs_action == "vs2026" then
            version_filter = '-version "[18.0,19.0)"'
        elseif vs_action == "vs2022" then
            version_filter = '-version "[17.0,18.0)"'
        elseif vs_action == "vs2019" then
            version_filter = '-version "[16.0,17.0)"'
        end

        local vswhere_cmd = string.format('""%s" -latest -prerelease %s -requires Microsoft.Component.MSBuild -find MSBuild\\**\\Bin\\MSBuild.exe"', vswhere, version_filter)
        local msbuild_out = os.outputof(vswhere_cmd)
        if msbuild_out and #msbuild_out > 0 then
            for line in msbuild_out:gmatch("([^\r\n]+)") do
                line = line:match("^%s*(.-)%s*$")
                if os.isfile(line) then
                    return line
                end
            end
        end
    end

    local path_search = os.outputof("where.exe msbuild 2>nul")
    if path_search and #path_search > 0 then
        for line in path_search:gmatch("([^\r\n]+)") do
            line = line:match("^%s*(.-)%s*$")
            if os.isfile(line) then
                return line
            end
        end
    end

    return nil
end

newaction {
    trigger = "validate-build",
    description = "Build and execute test fixtures to validate compiler and linker integration",
    execute = function()
        local target_action = (_OPTIONS and (_OPTIONS["action"] or _OPTIONS["vs"] or _OPTIONS["msdev"])) or (os.host() == "windows" and "vs2022" or "gmake2")

        local act = premake.action.get(target_action)
        if not act then
            local available = {}
            for a in premake.action.each() do
                table.insert(available, a.trigger)
            end
            table.sort(available)
            error(string.format("Action '%s' is not a registered Premake generator action.\nRegistered actions: %s", target_action, table.concat(available, ", ")))
        end

        local tests_dir = path.getabsolute(path.join(_WORKING_DIR, "tests"))

        print("\n=========================================")
        print(string.format(" Step 1: Generating project files (%s)...", target_action))
        print("=========================================\n")
        local premake_cmd = string.format('""%s" --file="%s" %s"', "premake5", path.join(tests_dir, "premake5.lua"), target_action)
        local premake_ok = os.execute(premake_cmd)
        if not premake_ok then
            error("Failed to generate project files using tests/premake5.lua (" .. target_action .. ")")
        end

        print("\n=========================================")
        print(string.format(" Step 2: Building solution/projects (%s)...", target_action))
        print("=========================================\n")

        if target_action:startswith("vs") then
            local msbuild = find_msbuild(target_action) or find_msbuild(nil)
            if not msbuild then
                error("MSBuild not found on system. Please ensure Visual Studio or Build Tools are installed.")
            end

            local sln_path = path.join(tests_dir, "build", "fetch_tests.slnx")
            if not os.isfile(sln_path) then
                sln_path = path.join(tests_dir, "build", "fetch_tests.sln")
            end
            local build_cmd = string.format('""%s" "%s" /p:Configuration=Debug /p:Platform=x64 /v:m"', msbuild, sln_path)
            local build_ok = os.execute(build_cmd)
            if not build_ok then
                error("MSBuild failed to build " .. sln_path)
            end
        elseif target_action == "ninja" then
            local build_dir = path.join(tests_dir, "build")
            local ninja_cmd = string.format('ninja -C "%s"', build_dir)
            local build_ok = os.execute(ninja_cmd)
            if not build_ok then
                error("Ninja build failed in " .. build_dir)
            end
        elseif target_action:startswith("gmake") then
            local build_dir = path.join(tests_dir, "build")
            local make_cmd = string.format('make -C "%s" config=debug_x64', build_dir)
            local build_ok = os.execute(make_cmd)
            if not build_ok then
                error("Make build failed in " .. build_dir)
            end
        else
            error("validate-build does not yet have an automated compiler driver for action: " .. target_action)
        end

        print("\n=========================================")
        print(" Step 3: Running compiled test binaries...")
        print("=========================================\n")

        local host_app_exe = path.join(tests_dir, "bin", "Debug-x64", "HostApp.exe")
        if not os.isfile(host_app_exe) then
            host_app_exe = path.join(tests_dir, "bin", "Debug-x64", "HostApp")
        end
        local host_app_out = os.outputof(string.format('""%s""', host_app_exe))
        print(host_app_out)
        if not host_app_out or not string.find(host_app_out, "PASS: All C++ and C integration assertions passed", 1, true) then
            error("HostApp execution failed assertions")
        end

        local host_c_app_exe = path.join(tests_dir, "bin", "Debug-x64", "HostCApp.exe")
        if not os.isfile(host_c_app_exe) then
            host_c_app_exe = path.join(tests_dir, "bin", "Debug-x64", "HostCApp")
        end
        local host_c_app_out = os.outputof(string.format('""%s""', host_c_app_exe))
        print(host_c_app_out)
        if not host_c_app_out or not string.find(host_c_app_out, "PASS: Pure C integration assertions passed", 1, true) then
            error("HostCApp execution failed assertions")
        end

        print("\n=========================================")
        print(string.format(" [PASS] Build validation (%s) succeeded!", target_action))
        print("=========================================\n")
    end
}


