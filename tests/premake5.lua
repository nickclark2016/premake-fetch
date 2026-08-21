include "../fetch"

workspace "fetch_tests"
    configurations { "Debug", "Release" }
    location "build"

    fetch(
        "tempest",
        {
            ["git"] = {
                ["url"] = "git@github.com:nickclark2016/tempest.git",
                ["branch"] = "main"
            }
        }
    )