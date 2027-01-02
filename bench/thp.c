
#include <sys/prctl.h>
#include <unistd.h>
#include <stdlib.h>
#include <stdio.h>
int main(int c, char **v) { if (prctl(41 /* PR_SET_THP_DISABLE */, atoi(v[1]), 0, 0, 0)) perror("prctl"); execv(v[2], v + 2); perror(v[2]); return 127; }
