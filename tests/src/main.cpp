#include <iostream>
#include <cstdlib>
#include <cstring>
#include "mock_lib.h"
#include "mock_c_lib.h"

int main() {
    std::cout << "[HostApp] Testing mock_lib and mock_c_lib integration...\n";

    // Test C++ mock_lib
    int sum = mock_lib_add(40, 2);
    if (sum != 42) {
        std::cerr << "[HostApp] FAIL: mock_lib_add(40, 2) returned " << sum << ", expected 42\n";
        return 1;
    }

    const char* status = mock_lib_status();
    if (std::strcmp(status, "TEST_OVERRIDE_ENABLED") != 0) {
        std::cerr << "[HostApp] FAIL: mock_lib_status() returned " << status << ", expected TEST_OVERRIDE_ENABLED\n";
        return 2;
    }

    // Test C mock_c_lib
    int product = mock_c_multiply(6, 7);
    if (product != 42) {
        std::cerr << "[HostApp] FAIL: mock_c_multiply(6, 7) returned " << product << ", expected 42\n";
        return 3;
    }

    std::cout << "[HostApp] PASS: All C++ and C integration assertions passed.\n";
    return 0;
}
