/* test/viewdefender-gate.sh: a program that says it ran (writes "ran" to the file named). */
#include <stdio.h>

int main( int argc, char **argv )
{
    FILE *f = argc > 1 ? fopen( argv[1], "w" ) : NULL;

    if (!f) return 1;
    fputs( "ran\n", f );
    fclose( f );
    return 0;
}
