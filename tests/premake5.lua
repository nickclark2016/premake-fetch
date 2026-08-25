--
-- tests/premake5.lua
-- Build validation test workspace definition.
-- Author Nick Clark
-- Copyright (c) 2026 Nick Clark and the Premake Project
--

include "../fetch"


workspace "fetch_tests"
    configurations { "Debug", "Release" }
    platforms { "x64", "x86" }
    defaultplatform "x64"
    location "build"
    targetdir "bin/%{cfg.buildcfg}-%{cfg.platform}"
    objdir "obj/%{cfg.buildcfg}-%{cfg.platform}"

    local mock = fetch("mock_lib", {
        path = "./fixtures/mock_lib"
    }, {
        group = "Vendor",
        warnings = "Off",
        config = function(prj)
            defines { "TEST_OVERRIDE=1" }
        end
    })

    local mock_c = fetch("mock_c_lib", {
        path = "./fixtures/mock_c_lib"
    }, {
        group = "Vendor",
        warnings = "Off"
    })

    -- Automated Assertions
    assert(_G.leaked_var == nil, "FAIL: Sandbox leaked global variable!")
    assert(mock ~= nil and mock.version == "1.0.0", "FAIL: Exports table not returned!")
    assert(mock.include_dir ~= nil, "FAIL: Exported include_dir is missing!")
    assert(premake.option.list["mock-feature"] ~= nil, "FAIL: newoption did not propagate!")
    assert(premake.modules.fetch.get("mock_lib") ~= nil, "FAIL: Registry lookup failed!")
    assert(mock_c ~= nil and mock_c.include_dir ~= nil, "FAIL: mock_c_lib fetch failed!")

    local found_prj = false
    local found_c_prj = false
    for _, prj in ipairs(premake.api.scope.current.projects) do
        if prj.name == "mock_lib" then
            found_prj = true
            assert(prj.group == "Vendor", "FAIL: Project group was not applied to mock_lib!")
        elseif prj.name == "mock_c_lib" then
            found_c_prj = true
            assert(prj.group == "Vendor", "FAIL: Project group was not applied to mock_c_lib!")
        end
    end
    assert(found_prj, "FAIL: mock_lib project was not lifted into workspace!")
    assert(found_c_prj, "FAIL: mock_c_lib project was not lifted into workspace!")

    print("\n=========================================")
    print(" [PASS] All premake-fetch Phase 1 unit tests passed!")
    print("=========================================\n")

    project "HostApp"
        kind "ConsoleApp"
        language "C++"
        cppdialect "C++17"
        files { "src/main.cpp" }
        includedirs { mock.include_dir, mock_c.include_dir }
        links { "mock_lib", "mock_c_lib" }

    project "HostCApp"
        kind "ConsoleApp"
        language "C"
        cdialect "C11"
        files { "src/main.c" }
        includedirs { mock_c.include_dir }
        links { "mock_c_lib" }