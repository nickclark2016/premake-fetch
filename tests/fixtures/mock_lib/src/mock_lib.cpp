#include "mock_lib.h"

int mock_lib_add(int a, int b) {
    return a + b;
}

const char* mock_lib_status() {
#ifdef TEST_OVERRIDE
    return "TEST_OVERRIDE_ENABLED";
#else
    return "TEST_OVERRIDE_DISABLED";
#endif
}
