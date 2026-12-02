#define main dwlb_status_main
#include "../dwlb-status/dwlb-status.c"
#undef main

#include <assert.h>

int main(void) {
    assert(strcmp(battery_icon(0), "🪫") == 0);
    assert(strcmp(battery_icon(20), "🪫") == 0);
    assert(strcmp(battery_icon(21), "🔋") == 0);
    assert(strcmp(battery_icon(50), "🔋") == 0);
    assert(strcmp(battery_icon(100), "🔋") == 0);
    return 0;
}
