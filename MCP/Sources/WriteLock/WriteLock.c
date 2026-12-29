#include "WriteLock.h"
#include <sandbox.h>
#include <stddef.h>

// `sandbox_init` ist als veraltet markiert und für Swift nicht sichtbar. Eine
// Alternative ohne signiertes App-Bundle bietet macOS nicht. Das fertige Profil
// "no-write" beendet Prozesse unter macOS 27, daher die ausgeschriebene Regel.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static const char *profile =
    "(version 1)"
    "(allow default)"
    "(deny file-write*)"
    "(deny network*)"
    "(deny process-exec*)";

int enable_write_lock(void) {
    char *error = NULL;
    int result = sandbox_init(profile, 0, &error);
    if (error) sandbox_free_error(error);
    return result;
}
