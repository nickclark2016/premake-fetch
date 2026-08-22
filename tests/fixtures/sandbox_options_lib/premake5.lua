exports.received_flag = fetch_options.flag
exports.received_val = fetch_options.value

-- Mutate fetch_options inside sandbox to test isolation
fetch_options.flag = false
fetch_options.new_field = "leak"

project "SandboxOptionsLib"
    kind "StaticLib"
    language "C++"
