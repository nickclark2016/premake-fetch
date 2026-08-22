newoption {
    trigger = "mock-feature",
    description = "Mock option for testing"
}

leaked_var = "LEAKED_VALUE"

exports.include_dir = path.join(_SCRIPT_DIR, "include")

project "mock_lib"
    kind "StaticLib"
    language "C++"
    warnings "Extra"
    includedirs { "include" }
    files { "src/**.cpp", "include/**.h" }

return {
    version = "1.0.0"
}
