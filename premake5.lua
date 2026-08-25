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

local function find_msbuild()
    if os.host() ~= "windows" then return nil end

    local vswhere = find_vswhere()
    if vswhere then
        local vswhere_cmd = string.format('""%s" -latest -prerelease -requires Microsoft.Component.MSBuild -find MSBuild\\**\\Bin\\MSBuild.exe"', vswhere)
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
        local msbuild = find_msbuild()
        if not msbuild then
            error("MSBuild not found on system. Please ensure Visual Studio or Build Tools are installed.")
        end

        local tests_dir = path.getabsolute(path.join(_WORKING_DIR, "tests"))

        print("\n=========================================")
        print(" Step 1: Generating project files...")
        print("=========================================\n")
        local premake_cmd = string.format('""%s" --file="%s" vs2022"', "premake5", path.join(tests_dir, "premake5.lua"))
        local premake_ok = os.execute(premake_cmd)
        if not premake_ok then
            error("Failed to generate project files using tests/premake5.lua")
        end

        print("\n=========================================")
        print(" Step 2: Building solution with MSBuild...")
        print("=========================================\n")
        local sln_path = path.join(tests_dir, "build", "fetch_tests.sln")
        local build_cmd = string.format('""%s" "%s" /p:Configuration=Debug /p:Platform=x64 /v:m"', msbuild, sln_path)
        local build_ok = os.execute(build_cmd)
        if not build_ok then
            error("MSBuild failed to build " .. sln_path)
        end

        print("\n=========================================")
        print(" Step 3: Running compiled test binaries...")
        print("=========================================\n")

        local host_app_exe = path.join(tests_dir, "bin", "Debug-x64", "HostApp.exe")
        local host_app_out = os.outputof(string.format('""%s""', host_app_exe))
        print(host_app_out)
        if not host_app_out or not string.find(host_app_out, "PASS: All C++ and C integration assertions passed", 1, true) then
            error("HostApp execution failed assertions")
        end

        local host_c_app_exe = path.join(tests_dir, "bin", "Debug-x64", "HostCApp.exe")
        local host_c_app_out = os.outputof(string.format('""%s""', host_c_app_exe))
        print(host_c_app_out)
        if not host_c_app_out or not string.find(host_c_app_out, "PASS: Pure C integration assertions passed", 1, true) then
            error("HostCApp execution failed assertions")
        end

        print("\n=========================================")
        print(" [PASS] Build validation succeeded!")
        print("=========================================\n")
    end
}
