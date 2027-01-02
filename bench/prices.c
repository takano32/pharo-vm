/* prices: what some things cost on this processor, in cycles.  No counter is needed: a cycle is taken from a
   chain of multiplications (three cycles each on x86-64) or of exclusive-ors (aarch64), and everything else is
   timed against that.

     gcc -O2 -o prices prices.c && ./prices

   One line each: name, cycles, and what the number means.
     cycle-ns            the length of a cycle (not from a chain of "add 1": newer Intel cores run several of those a cycle)
     call-ret            a call and its return, matched
     ret-miss-first      a function entered with a jump after its return address was pushed: its own return and
                         its caller's, which the return-address stack did not expect
     ret-miss            what every further level of callers adds (slope over call depth). Each function of the
                         chain has one caller only, so a processor that also remembers where a return went last
                         time guesses these right; in a program whose functions have several callers it cannot
     cond-miss           a conditional jump the predictor cannot know (random), against a predictable one
     indirect-miss       an indirect jump to one of two places at random, against always the same place
     div64, div32        a 64-bit signed and a 32-bit unsigned division of small numbers, one after the other
                         (each needs the result of the one before)
     store-load          a value stored and read back in a chain (the loop keeps its variable in memory)
     store-load-wide     two 4-byte stores read back as 8 bytes (cannot be forwarded)
     alias-4k            a load just after a store to another page at the same offset
     walk-4k, walk-2m    a read at a random place (which depends on the read before) in 512 MB, with 4 KB pages and (where the system gives them)
                         with 2 MB pages: the difference is what the page-table walks cost
     miss-serial         a read whose address comes from the read before (a chain through 256 MB)
     miss-8-at-once      the same reads, eight chains side by side: what prefetching ahead can reach
   x86-64 and aarch64. */
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>

static double now(void) { struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return t.tv_sec * 1e9 + t.tv_nsec; }
static double cycle_ns;
static uint64_t seed = 88172645463325252ull;
static inline uint64_t rnd(void) { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return seed; }

/* the smallest of several timings of f(n), in ns per iteration */
#define BEST(call, n) ({ double best = 1e30; for (int r = 0; r < 7; r++) { double t = now(); call; t = (now() - t) / (n); if (t < best) best = t; } best; })

#define X86_LEVEL(kind, n, below) ".globl p_" #kind #n "\n p_" #kind #n ":\n call p_" #kind #below "\n ret\n"
#define ARM_LEVEL(kind, n, below) ".globl p_" #kind #n "\n p_" #kind #n ":\n stp x29, x30, [sp, #-16]!\n bl p_" #kind #below "\n ldp x29, x30, [sp], #16\n ret\n"
#define LEVELS(L) L(m,1,0) L(m,2,1) L(m,3,2) L(m,4,3) L(m,5,4) L(m,6,5) L(m,7,6) L(m,8,7) L(m,9,8) L(m,10,9) L(m,11,10) L(m,12,11) \
                  L(s,1,0) L(s,2,1) L(s,3,2) L(s,4,3) L(s,5,4) L(s,6,5) L(s,7,6) L(s,8,7) L(s,9,8) L(s,10,9) L(s,11,10) L(s,12,11)
#if defined(__x86_64__)
__asm__(
".text\n"
".globl p_adds\n p_adds:\n"                      /* rdi times 64 multiplications in a chain: 3 cycles each on every x86-64 core of the last fifteen years */
" mov $1, %ecx\n1: .rept 64\n imul %rcx, %rax\n .endr\n dec %rdi\n jnz 1b\n ret\n"
".globl p_leaf\n p_leaf:\n ret\n"
/* Two chains of twelve functions, each calling the one below it, so that every level returns to an address of
   its own (with one recursive function all levels would return to the same place, and a return-address stack
   that is off by one would still guess right). The innermost of one chain calls p_leaf; the innermost of the
   other pushes the return address and jumps. */
".globl p_m0\n p_m0:\n call p_leaf\n ret\n"
".globl p_s0\n p_s0:\n lea 3f(%rip), %rax\n push %rax\n jmp p_leaf\n3: ret\n"
LEVELS(X86_LEVEL)
".globl p_div64\n p_div64:\n"                    /* rdi times: rax = rax / rsi + rdx(constant), 64-bit signed */
" mov %rdx, %rcx\n mov $1000000, %rax\n1: cqto\n idiv %rsi\n add %rcx, %rax\n dec %rdi\n jnz 1b\n ret\n"
".globl p_div32\n p_div32:\n"                    /* the same with a 32-bit unsigned divide */
" mov %rdx, %rcx\n mov $1000000, %rax\n1: xor %edx, %edx\n div %esi\n add %rcx, %rax\n dec %rdi\n jnz 1b\n ret\n"
".globl p_store_load\n p_store_load:\n"          /* rdi times: store rax, load it back, add 1 */
"1: mov %rax, -8(%rsp)\n mov -8(%rsp), %rax\n add $1, %rax\n dec %rdi\n jnz 1b\n ret\n"
".globl p_store_load_wide\n p_store_load_wide:\n"/* two 4-byte stores, one 8-byte load */
"1: mov %eax, -8(%rsp)\n mov %eax, -4(%rsp)\n mov -8(%rsp), %rax\n add $1, %rax\n dec %rdi\n jnz 1b\n ret\n"
".globl p_alias\n p_alias:\n"                    /* rdi times: store to (rsi), load from (rdx), the load feeds the next store's value */
"1: mov %rax, (%rsi)\n mov (%rdx), %rax\n add $1, %rax\n dec %rdi\n jnz 1b\n ret\n"
".globl p_indirect\n p_indirect:\n"              /* rdi times: jump through a table entry chosen by the bytes at rsi */
"1: movzbl (%rsi,%rdi), %eax\n lea 4f(%rip), %rcx\n movslq (%rcx,%rax,4), %rax\n add %rcx, %rax\n jmp *%rax\n"
"2: nop\n jmp 5f\n3: nop\n nop\n jmp 5f\n"
"5: dec %rdi\n jnz 1b\n ret\n"
".p2align 2\n4: .long 2b - 4b, 3b - 4b\n"
);
#elif defined(__aarch64__)
__asm__(
".text\n"
".globl p_adds\n p_adds:\n"                      /* x0 times 64 exclusive-ors with a register in a chain: 1 cycle each */
" mov x2, #5\n1: .rept 64\n eor x1, x1, x2\n .endr\n subs x0, x0, #1\n b.ne 1b\n ret\n"
".globl p_leaf\n p_leaf:\n ret\n"
".globl p_m0\n p_m0:\n stp x29, x30, [sp, #-16]!\n bl p_leaf\n ldp x29, x30, [sp], #16\n ret\n"
".globl p_s0\n p_s0:\n stp x29, x30, [sp, #-16]!\n adr x30, 3f\n b p_leaf\n3: ldp x29, x30, [sp], #16\n ret\n"
LEVELS(ARM_LEVEL)
".globl p_div64\n p_div64:\n"
" mov x3, #16960\n movk x3, #15, lsl #16\n1: sdiv x3, x3, x1\n add x3, x3, x2\n subs x0, x0, #1\n b.ne 1b\n ret\n"
".globl p_div32\n p_div32:\n"
" mov x3, #16960\n movk x3, #15, lsl #16\n1: udiv w3, w3, w1\n add x3, x3, x2\n subs x0, x0, #1\n b.ne 1b\n ret\n"
".globl p_store_load\n p_store_load:\n"
" sub sp, sp, #16\n1: str x1, [sp]\n ldr x1, [sp]\n add x1, x1, #1\n subs x0, x0, #1\n b.ne 1b\n add sp, sp, #16\n ret\n"
".globl p_store_load_wide\n p_store_load_wide:\n"
" sub sp, sp, #16\n1: str w1, [sp]\n str w1, [sp, #4]\n ldr x1, [sp]\n add x1, x1, #1\n subs x0, x0, #1\n b.ne 1b\n add sp, sp, #16\n ret\n"
".globl p_alias\n p_alias:\n"
"1: str x3, [x1]\n ldr x3, [x2]\n add x3, x3, #1\n subs x0, x0, #1\n b.ne 1b\n ret\n"
".globl p_indirect\n p_indirect:\n"
"1: ldrb w2, [x1, x0]\n adr x3, 4f\n ldrsw x2, [x3, x2, lsl #2]\n add x2, x3, x2\n br x2\n"
"2: nop\n b 5f\n3: nop\n nop\n b 5f\n"
"5: subs x0, x0, #1\n b.ne 1b\n ret\n"
".p2align 2\n4: .word 2b - 4b, 3b - 4b\n"
);
#else
#error "x86-64 or aarch64"
#endif
void p_adds(long n);
#define DECLARE(n) void p_m##n(void); void p_s##n(void);
DECLARE(0) DECLARE(1) DECLARE(2) DECLARE(3) DECLARE(4) DECLARE(5) DECLARE(6) DECLARE(7) DECLARE(8) DECLARE(9) DECLARE(10) DECLARE(11) DECLARE(12)
static void (*const p_matched[13])(void) = { p_m0, p_m1, p_m2, p_m3, p_m4, p_m5, p_m6, p_m7, p_m8, p_m9, p_m10, p_m11, p_m12 };
static void (*const p_sideways[13])(void) = { p_s0, p_s1, p_s2, p_s3, p_s4, p_s5, p_s6, p_s7, p_s8, p_s9, p_s10, p_s11, p_s12 };
long p_div64(long n, long divisor, long plus); long p_div32(long n, long divisor, long plus);
void p_store_load(long n); void p_store_load_wide(long n); void p_alias(long n, void *store, void *load); void p_indirect(long n, const unsigned char *which);

static void line(const char *name, double cycles, const char *what) { printf("%s\t%.2f\t%s\n", name, cycles, what); fflush(stdout); }

static long __attribute__((noinline)) conditional(const unsigned char *bits, long n) {
	long sum = 0;
	for (long i = 0; i < n; i++) { if (bits[i]) { __asm__ volatile("nop"); sum += i; } else { __asm__ volatile("nop\nnop"); sum ^= i; } }   /* the nops keep it a jump */
	return sum;
}

static size_t megabytes = 512;      /* PRICES_MB makes the two large areas smaller (a quarter and an eighth of it) */
static double walk(int huge, double *got_huge) {
	size_t size = megabytes << 20; long n = 2000000;
	char *m = mmap(0, size + (2 << 20), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	if (m == MAP_FAILED) return -1;
	char *base = (char *)(((uintptr_t)m + (2 << 20) - 1) & ~((uintptr_t)(2 << 20) - 1));
	madvise(base, size, huge ? MADV_HUGEPAGE : MADV_NOHUGEPAGE);
	for (size_t i = 0; i < size; i += 4096) base[i] = 1;
	if (got_huge) {      /* how much of it the system really put in huge pages */
		FILE *f = fopen("/proc/self/smaps", "r"); char text[256], perms[8]; unsigned long lo, hi, kb; int inside = 0; *got_huge = 0;
		while (f && fgets(text, sizeof text, f)) {
			if (sscanf(text, "%lx-%lx %7s", &lo, &hi, perms) == 3 && (perms[0] == 'r' || perms[0] == '-')) inside = lo <= (unsigned long)base && (unsigned long)base < hi;
			else if (inside && sscanf(text, "AnonHugePages: %lu kB", &kb) == 1) *got_huge += kb / 1024.0;
		}
		if (f) fclose(f);
	}
	uint64_t sum = 0; double best = 1e30;
	for (int r = 0; r < 5; r++) {
		uint64_t x = 88172645463325252ull + r; double t = now();
		for (long i = 0; i < n; i++) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; x += base[(x % (size / 64)) * 64]; }   /* each place depends on the read before */
		sum += x;
		t = (now() - t) / n; if (t < best) best = t;
	}
	__asm__ volatile("" : : "r"(sum));
	munmap(m, size + (2 << 20));
	return best / cycle_ns;
}

int main(void) {
	long n = 20000000;
	if (getenv("PRICES_MB")) megabytes = atol(getenv("PRICES_MB"));
	/* A chain of "add 1" would not do: Golden Cove and later run several of those in one cycle. */
#if defined(__x86_64__)
	cycle_ns = BEST(p_adds(n / 64), n) / 3;
#else
	cycle_ns = BEST(p_adds(n / 64), n);
#endif
	printf("cycle-ns\t%.4f\ta cycle, from a chain of multiplications (x86-64, 3 cycles each) or of exclusive-ors (aarch64) (%.2f GHz)\n", cycle_ns, 1 / cycle_ns);
	double matched[5], sideways[5]; int depth[5] = { 0, 2, 4, 8, 12 }; long calls = 2000000;
	for (int d = 0; d < 5; d++) {
		void (*m)(void) = p_matched[depth[d]], (*s)(void) = p_sideways[depth[d]];
		matched[d] = BEST(({ for (long i = 0; i < calls; i++) m(); }), calls) / cycle_ns;
		sideways[d] = BEST(({ for (long i = 0; i < calls; i++) s(); }), calls) / cycle_ns;
		printf("chain\t%d\t%.2f\t%.2f\tdepth, cycles matched, cycles with the innermost entered by a jump\n", depth[d], matched[d], sideways[d]);
	}
	line("call-ret", (matched[4] - matched[0]) / 12, "a call and its return, matched (slope over depth)");
	line("ret-miss", ((sideways[4] - matched[4]) - (sideways[0] - matched[0])) / 12, "each further return above a jump-entered function (slope over depth)");
	line("ret-miss-first", sideways[0] - matched[0], "the jump-entered function itself at depth 0 (its return and its caller's)");
	{
		long m = 4000000; unsigned char *bits = malloc(m), *same = calloc(m, 1);
		for (long i = 0; i < m; i++) bits[i] = rnd() >> 40 & 1;
		double random = BEST(conditional(bits, m), m) / cycle_ns, steady = BEST(conditional(same, m), m) / cycle_ns;
		line("cond-miss", (random - steady) * 2, "a conditional jump guessed wrong (half of the random ones are)");
		random = BEST(p_indirect(m - 1, bits), m) / cycle_ns; steady = BEST(p_indirect(m - 1, same), m) / cycle_ns;
		line("indirect-miss", (random - steady) * 2, "an indirect jump guessed wrong (half of the random ones are)");
		free(bits); free(same);
	}
	line("div64", BEST(p_div64(n / 4, 7, 1000000), n / 4) / cycle_ns - 1, "64-bit signed divide of a small number (chain, the add taken off)");
	line("div32", BEST(p_div32(n / 4, 7, 1000000), n / 4) / cycle_ns - 1, "32-bit unsigned divide of the same");
	line("store-load", BEST(p_store_load(n), n) / cycle_ns - 1, "store and read back (chain, the add taken off)");
	line("store-load-wide", BEST(p_store_load_wide(n / 4), n / 4) / cycle_ns - 1, "two 4-byte stores read as 8 bytes");
	{
		char *m = mmap(0, 1 << 16, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
		double same = BEST(p_alias(n, m + 64, m + 64), n) / cycle_ns, apart = BEST(p_alias(n, m + 64, m + 2048), n) / cycle_ns, alias = BEST(p_alias(n, m + 64, m + 64 + 4096), n) / cycle_ns;
		line("alias-same", same - 1, "load from the address just stored to");
		line("alias-apart", apart - 1, "load from another address");
		line("alias-4k", alias - 1, "load from 4096 bytes beyond the address just stored to");
	}
	{
		double huge_mb = 0, small = walk(0, 0), big = walk(1, &huge_mb);
		printf("walk-4k\t%.2f\ta read at a random place that depends on the read before, in %zu MB, 4 KB pages\n", small, megabytes);
		printf("walk-2m\t%.2f\tthe same asking for 2 MB pages (%.0f MB of %zu got them)\n", big, huge_mb, megabytes);
	}
	{
		size_t count = (megabytes / 2 << 20) / 64; uint32_t *next = malloc(count * sizeof *next); char *heap = mmap(0, count * 64, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
		madvise(heap, count * 64, MADV_HUGEPAGE);
		for (size_t i = 0; i < count; i++) next[i] = i;
		for (size_t i = count - 1; i > 0; i--) { size_t j = rnd() % i; uint32_t t = next[i]; next[i] = next[j]; next[j] = t; }   /* one cycle through all */
		for (size_t i = 0; i < count; i++) *(uint32_t *)(heap + (size_t)i * 64) = next[i];
		free(next);
		long steps = 3000000; uint32_t at = 0; double t = now();
		for (long i = 0; i < steps; i++) at = *(uint32_t *)(heap + (size_t)at * 64);
		double serial = (now() - t) / steps / cycle_ns;
		uint32_t a[8]; for (int k = 0; k < 8; k++) a[k] = rnd() % count;
		t = now();
		for (long i = 0; i < steps / 8; i++) for (int k = 0; k < 8; k++) a[k] = *(uint32_t *)(heap + (size_t)a[k] * 64);
		double together = (now() - t) / (steps / 8 * 8) / cycle_ns;
		__asm__ volatile("" : : "r"(at), "r"(a[0]));
		line("miss-serial", serial, "a read whose address comes from the read before, in half of that area");
		line("miss-8-at-once", together, "the same reads, eight chains side by side");
	}
	return 0;
}
