local shared = fetch({ name = "transitive_diamond_shared", path = "../transitive_diamond_shared" })

exports.shared_from_a = shared

project "DiamondAProj"
    kind "StaticLib"
    language "C++"
