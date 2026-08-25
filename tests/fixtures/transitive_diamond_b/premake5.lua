local shared = fetch({ name = "transitive_diamond_shared", path = "../transitive_diamond_shared" })

exports.shared_from_b = shared

project "DiamondBProj"
    kind "StaticLib"
    language "C++"
