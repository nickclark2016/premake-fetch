#include <stdio.h>
#include <string.h>
#include "mock_c_lib.h"

int main(void) {
    printf("[HostCApp] Testing mock_c_lib integration in pure C...\n");

    int product = mock_c_multiply(8, 9);
    if (product != 72) {
        fprintf(stderr, "[HostCApp] FAIL: mock_c_multiply(8, 9) returned %d, expected 72\n", product);
        return 1;
    }

    const char* version = mock_c_version();
    if (strcmp(version, "mock_c_lib 1.0") != 0) {
        fprintf(stderr, "[HostCApp] FAIL: mock_c_version() returned %s, expected 'mock_c_lib 1.0'\n", version);
        return 2;
    }

    printf("[HostCApp] PASS: Pure C integration assertions passed.\n");
    return 0;
}
