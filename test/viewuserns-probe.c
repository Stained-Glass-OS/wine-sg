/* test/viewuserns-gate.sh: what include/wine/sg_userns.h says about the user namespace this runs in. */
#define _GNU_SOURCE
#include "wine/sg_userns.h"

int main(void)
{
    puts( sg_userns_is_initial() ? "initial" : "not initial" );
    return 0;
}
