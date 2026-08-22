#include "mock_c_lib.h"

int mock_c_multiply(int a, int b) {
    return a * b;
}

const char* mock_c_version(void) {
    return "mock_c_lib 1.0";
}
