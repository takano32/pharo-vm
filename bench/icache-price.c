/* What one instruction-cache flush costs on this processor: __clear_cache over ranges of several sizes,
   in nanoseconds per call and per 64-byte line (thread CPU time, the least of 7 runs); before that, what the
   processor tells programs about it (CTR_EL0: DIC = 1 means that no IC IVAU is needed, IDC = 1 that no DC CVAU is). */
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <time.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return t.tv_sec * 1e9 + t.tv_nsec; }
int main(void) {
	size_t sizes[] = {64, 4096, 65536, 1310720, 16777216};
	char *zone = mmap(0, 16777216, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	for (size_t i = 0; i < 16777216; i += 4096) zone[i] = 1;
#if defined(__aarch64__)
	unsigned long ctr;
	__asm__("mrs %0, ctr_el0" : "=r"(ctr));
	printf("CTR_EL0 %lx: IDC %lu DIC %lu, instruction line %lu bytes\n", ctr, ctr >> 28 & 1, ctr >> 29 & 1, 4UL << (ctr & 15));
#endif
	for (int s = 0; s < 5; s++) {
		int calls = sizes[s] <= 65536 ? 2000 : sizes[s] <= 1310720 ? 20 : 3;
		double best = 1e30;
		for (int run = 0; run < 7; run++) {
			double start = now();
			for (int k = 0; k < calls; k++) __builtin___clear_cache(zone, zone + sizes[s]);
			double each = (now() - start) / calls;
			if (each < best) best = each;
		}
		printf("%9zu bytes: %12.0f ns per call, %7.1f ns per line\n", sizes[s], best, best / (sizes[s] / 64));
	}
	return 0;
}
