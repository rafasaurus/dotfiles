#define main dwlb_status_main
#include "../dwlb-status/dwlb-status.c"
#undef main

#include <assert.h>

int main(void) {
    assert(strcmp(battery_icon(0), "") == 0);
    assert(strcmp(battery_icon(12), "") == 0);
    assert(strcmp(battery_icon(13), "") == 0);
    assert(strcmp(battery_icon(37), "") == 0);
    assert(strcmp(battery_icon(38), "") == 0);
    assert(strcmp(battery_icon(50), "") == 0);
    assert(strcmp(battery_icon(62), "") == 0);
    assert(strcmp(battery_icon(63), "") == 0);
    assert(strcmp(battery_icon(87), "") == 0);
    assert(strcmp(battery_icon(88), "") == 0);
    assert(strcmp(battery_icon(100), "") == 0);
    return 0;
}
