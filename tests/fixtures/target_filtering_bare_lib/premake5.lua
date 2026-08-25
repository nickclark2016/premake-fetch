project "BareFilterCore"
    kind "StaticLib"
    language "C++"
    links { "BareFilterHelper", "BareFilterTests" }

project "BareFilterHelper"
    kind "StaticLib"
    language "C++"

project "BareFilterTests"
    kind "ConsoleApp"
    language "C++"
    links { "BareFilterCore" }

return {
    version = "1.0.0"
}
