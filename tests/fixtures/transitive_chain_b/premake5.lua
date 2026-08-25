local c_exp = fetch({ name = "transitive_chain_c", path = "../transitive_chain_c" })

exports.msg_b = "from_b"
exports.c_exports = c_exp

project "ChainBProj"
    kind "StaticLib"
    language "C++"
