exports.include_dir = path.join(_SCRIPT_DIR, "include")

project "mock_c_lib"
    kind "StaticLib"
    language "C"
    cdialect "C11"
    warnings "Extra"
    includedirs { "include" }
    files { "src/**.c", "include/**.h" }

return {
    version = "1.0.0"
}
