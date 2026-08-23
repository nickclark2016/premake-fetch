project "UsageProviderLib"
    kind "StaticLib"
    language "C++"

    usage "PUBLIC"
        defines { "PROVIDER_PUBLIC_DEF" }
        includedirs { "include" }

    usage "ExportedCustomUsage"
        defines { "EXPORTED_CUSTOM_DEF" }
        includedirs { "custom_include" }
