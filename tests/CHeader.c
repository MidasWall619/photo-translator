/* Proves pt.h is plain C, as Swift and the NDK will see it. */
#include "pt/pt.h"

int pt_header_is_c(void) {
    pt_line line = {"Hola", 1.0f, {0, 0, 10, 10}};
    char* json = pt_group_lines(&line, 1);
    int ok = json != NULL;
    pt_free(json);
    return ok;
}
