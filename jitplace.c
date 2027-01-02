/* jitplace: run the machine code the Pharo VM's JIT made for a loop, copied to addresses of our choosing, and time it.
 *
 * The loop's method and the method it calls (SmallInteger>>+) are position independent apart from the one call between
 * them, so they can be put anywhere, a byte at a time, without the VM: the place of the loop, the place of the callee,
 * the stack and the interpreter's variables are each moved on their own.
 *
 *   jitplace calib                              cycle time from a chain of multiplications (3 cycles each)
 *   jitplace probe                              can hardware counters be read here?
 *   jitplace grid <loop> <a0> <a1> <astep> <c0> <c1> <cstep> [iters reps]
 *                                               loop at LOOP_BASE+a, callee at CALLEE_BASE+c: ns and cycles a pass
 *   jitplace stack <loop> <a> <c> <s0> <s1> <sstep> [iters reps]      the same code, stack pointer moved down by s bytes
 *   jitplace vars <loop> <a> <c> <v0> <v1> <vstep> [iters reps]       the interpreter's variables moved by v bytes
 *   jitplace profile <loop> <a> <c> <seconds>   where the program counter is when a timer fires
 *   jitplace count <loop> <a> <c> <iters> <event=hex,...>             raw hardware events a pass (if they can be read)
 * <loop> is compiled (sum := sum + (i bitAnd: 255)) or empty (sum := sum + i).
 *
 * Switches, as environment variables:
 *   JITPLACE_ENTRY=direct   do not run the method's first instructions: build its frame here and jump to the loop's head
 *   JITPLACE_BEAT_US=2000   like the VM's heartbeat: every so often the loop finds the stack limit changed and calls out
 *   JITPLACE_SLED=1         that call-out also runs through 2048 other 32-byte blocks of code (empties the cache of decoded instructions)
 *   JITPLACE_NOHUGE=1       ask for 4 KB pages under the code
 *   JITPLACE_JCC=1          use the copies padded so that no jump of the pass crosses or ends on a 32-byte boundary
 *                           (what an assembler does for Intel's JCC erratum); =2 pads only the callee, =3 only the loop
 *   JITPLACE_CPU=n          the processor to stay on (default 0; -1: anywhere)
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/perf_event.h>
#include <sched.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>
#include <x86intrin.h>
#include "blobs.h"

#define ZONE_AT 0x320000000UL          /* where the VM puts its code zone */
#define ZONE_SIZE (8UL << 20)
#define LOOP_BASE 0x120000UL           /* about where the loop's method lands in the VM, a multiple of 4096 */
#define CALLEE_BASE 0x53000UL          /* about where SmallInteger>>+ lands */
#define STACK_SIZE (1UL << 20)

static unsigned char *zone, *vars, *stack;
long run_jit(void *entry, long arg, void *sp, void *varbase);
void *saved_sp;

__asm__(".text\n"
        ".globl run_jit, run_direct, calib_mul, calib_rot\n"
        ".type run_jit,@function\n"
        "run_jit:\n"
        "  push %rbx\n  push %rbp\n  push %r12\n  push %r13\n  push %r14\n  push %r15\n"
        "  mov %rsp, saved_sp(%rip)\n"
        "  mov %rdi, %rax\n"             /* the entry */
        "  mov %rdx, %rsp\n"             /* the stack the loop runs on */
        "  mov %rcx, %rbx\n"             /* the interpreter's variables */
        "  mov %rsi, %rdi\n"             /* the argument, a SmallInteger */
        "  movabs $0x10000000010, %rdx\n" /* the receiver: the loops never look at it */
        "  call *%rax\n"
        "  mov saved_sp(%rip), %rsp\n"
        "  mov %rdx, %rax\n"             /* the answer */
        "  pop %r15\n  pop %r14\n  pop %r13\n  pop %r12\n  pop %rbp\n  pop %rbx\n"
        "  ret\n"
        ".type run_direct,@function\n"
        "run_direct:\n"                  /* the same, entering at the loop's head with the frame the method would have built */
        "  push %rbx\n  push %rbp\n  push %r12\n  push %r13\n  push %r14\n  push %r15\n"
        "  mov %rsp, saved_sp(%rip)\n"
        "  mov %rdi, %rax\n"
        "  mov %rdx, %rsp\n"
        "  mov %rcx, %rbx\n"
        "  movabs $0x10000000010, %r8\n"
        "  mov %r8, -8(%rsp)\n"          /* the receiver */
        "  mov %rsi, -16(%rsp)\n"        /* the argument */
        "  lea 1f(%rip), %r9\n"
        "  mov %r9, -24(%rsp)\n"         /* where the method returns to */
        "  mov %rbp, -32(%rsp)\n"
        "  lea -32(%rsp), %rbp\n"
        "  movq $0, -8(%rbp)\n"          /* method and context: not looked at */
        "  movq $0, -16(%rbp)\n"
        "  mov %r8, -24(%rbp)\n"
        "  movq $1, -32(%rbp)\n"         /* sum := 0 */
        "  movq $9, -40(%rbp)\n"         /* i := 1 */
        "  movq $9, -48(%rbp)\n"
        "  lea -48(%rbp), %rsp\n"
        "  jmp *%rax\n"
        "1: mov saved_sp(%rip), %rsp\n"
        "  mov %rdx, %rax\n"
        "  pop %r15\n  pop %r14\n  pop %r13\n  pop %r12\n  pop %rbp\n  pop %rbx\n"
        "  ret\n"
        ".type calib_mul,@function\n"
        "calib_mul:\n"                   /* 8 multiplications in a chain a pass */
        "  mov $1, %eax\n"
        "1: imul %rax, %rax\n imul %rax, %rax\n imul %rax, %rax\n imul %rax, %rax\n"
        "  imul %rax, %rax\n imul %rax, %rax\n imul %rax, %rax\n imul %rax, %rax\n"
        "  dec %rdi\n  jnz 1b\n  ret\n"
        ".globl fp_nops, fp_lea, fp_popcnt, fp_store, fp_jumps\n"
        "fp_nops:\n1:\n .rept 240\n nop\n .endr\n dec %rdi\n jnz 1b\n ret\n"
        "fp_lea:\n mov $1, %eax\n1:\n .rept 16\n lea 1(%rax,%rax,2), %rax\n .endr\n dec %rdi\n jnz 1b\n ret\n"
        "fp_popcnt:\n mov $5, %ecx\n1:\n .rept 16\n popcnt %rcx, %rax\n .endr\n dec %rdi\n jnz 1b\n ret\n"
        "fp_store:\n mov $1, %eax\n1:\n .rept 8\n mov %rax, -8(%rsp)\n mov -8(%rsp), %rax\n .endr\n dec %rdi\n jnz 1b\n ret\n"
        "fp_jumps:\n1:\n .rept 32\n jmp 2f\n2:\n .endr\n dec %rdi\n jnz 1b\n ret\n"
        ".type calib_rot,@function\n"
        "calib_rot:\n"                   /* 16 one-cycle steps in a chain a pass */
        "  mov $1, %eax\n"
        "1: rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n"
        "  rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n rol $3, %rax\n"
        "  dec %rdi\n  jnz 1b\n  ret\n");
long run_direct(void *head, long arg, void *sp, void *varbase);
long calib_mul(long n);
long fp_nops(long n);      /* 240 one-byte nops a pass: cycles a pass = 240 / how many the processor takes in a cycle */
long fp_lea(long n);       /* 16 three-part lea in a chain */
long fp_popcnt(long n);    /* 16 popcnt whose result register is never read: a chain only if popcnt depends on its destination */
long fp_store(long n);     /* 8 times store, load back */
long fp_jumps(long n);     /* 32 jumps to the next instruction */
long calib_rot(long n);

static double now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC_RAW, &t); return t.tv_sec * 1e9 + t.tv_nsec; }
static double cycle_ns;                  /* from calib */

struct loop { const char *name; const unsigned char *code; int size, call, head, check; const unsigned char (*jcc)[JCC_MAX]; const int (*jcc_at)[5]; } LOOPS[] = {
    {"compiled", COMPILED, sizeof COMPILED, COMPILED_CALL, COMPILED_HEAD, COMPILED_CHECK, COMPILED_JCC, COMPILED_JCC_AT},
    {"empty", EMPTY, sizeof EMPTY, EMPTY_CALL, EMPTY_HEAD, EMPTY_CHECK, EMPTY_JCC, EMPTY_JCC_AT}};
static struct loop *loop_named(const char *n) { for (unsigned i = 0; i < 2; i++) if (!strcmp(n, LOOPS[i].name)) return &LOOPS[i]; fprintf(stderr, "no loop %s\n", n); exit(2); }

#define STUB_AT 0x1000UL               /* what the loop calls when the stack limit has changed: puts it back, answers */
#define SLED_AT 0x400000UL
static int direct, sled; static long beat_us;
static void stubs(void) {
    unsigned char *p = zone + STUB_AT;
    static const unsigned char reset[] = {0x48, 0xc7, 0x83, 0x08, 0xff, 0xff, 0xff, 0, 0, 0, 0};   /* mov qword ptr [rbx-0xf8], 0 */
    memcpy(p, reset, sizeof reset); p += sizeof reset;
    if (sled) { int32_t rel = (int32_t)((zone + SLED_AT) - (p + 5)); *p++ = 0xe8; memcpy(p, &rel, 4); p += 4; }
    *p = 0xc3;
    for (int i = 0; i < 2048; i++) { unsigned char *w = zone + SLED_AT + 32 * i; if (i < 2047) { w[0] = 0xeb; w[1] = 30; } else w[0] = 0xc3; }
}
static unsigned char *cur_loop, *cur_callee; static int cur_loop_size, cur_callee_size, cur_head, cur_check, cur_entry, jcc;
static void place(struct loop *l, long a, long c) {
    if (cur_loop) memset(cur_loop, 0xcc, cur_loop_size);
    if (cur_callee) memset(cur_callee, 0xcc, cur_callee_size);
    cur_loop = zone + LOOP_BASE + a; cur_callee = zone + CALLEE_BASE + c;
    const unsigned char *code = l->code, *callee = PLUS; int call = l->call;
    cur_loop_size = l->size; cur_callee_size = sizeof PLUS; cur_head = l->head; cur_check = l->check; cur_entry = NO_CHECK;
    if (jcc == 1 || jcc == 3) { int r = (LOOP_BASE + a) % 32; code = l->jcc[r]; cur_loop_size = l->jcc_at[r][0]; cur_entry = l->jcc_at[r][1]; cur_head = l->jcc_at[r][2]; call = l->jcc_at[r][3]; cur_check = l->jcc_at[r][4]; }
    if (jcc == 1 || jcc == 2) { int r = (CALLEE_BASE + c) % 32; callee = PLUS_JCC[r]; cur_callee_size = PLUS_JCC_SIZE[r]; }
    memcpy(cur_loop, code, cur_loop_size); memcpy(cur_callee, callee, cur_callee_size);
    int32_t rel = (int32_t)((cur_callee + ENTRY) - (cur_loop + call + 5));
    if (cur_loop[call] != 0xe8) { fprintf(stderr, "no call at %d\n", call); exit(2); }
    memcpy(cur_loop + call + 1, &rel, 4);
    if (cur_loop[cur_check] != 0xe8) { fprintf(stderr, "no call at %d\n", cur_check); exit(2); }
    rel = (int32_t)((zone + STUB_AT) - (cur_loop + cur_check + 5)); memcpy(cur_loop + cur_check + 1, &rel, 4);
}
static long expected(struct loop *l, long n) {
    long s = 0;
    if (l->code == COMPILED) for (long i = 1; i <= n; i++) s += i & 255; else s = n * (n + 1) / 2;
    return s << 3 | 1;
}
static long sp_down, vars_off;           /* how far the stack pointer and the variables are moved */
static long run(long n) {
    unsigned char *vb = vars + 0x8000 + vars_off, *sp = stack + STACK_SIZE - 4096 - sp_down;
    *(volatile long *)(vb - 0xf8) = 0;     /* the stack limit */
    return direct ? run_direct(cur_loop + cur_head, n << 3 | 1, sp, vb) : run_jit(cur_loop + cur_entry, n << 3 | 1, sp, vb);
}
/* the heartbeat: while the loop runs, make its next test of the stack limit fail */
static void on_beat(int s, siginfo_t *si, void *u) {
    (void)s; (void)si; unsigned long pc = ((ucontext_t *)u)->uc_mcontext.gregs[REG_RIP];
    int in_loop = pc >= (unsigned long)cur_loop + cur_head && pc < (unsigned long)cur_loop + cur_check;
    int in_callee = pc >= (unsigned long)cur_callee + ENTRY && pc < (unsigned long)cur_callee + 0x70;
    if (in_loop || in_callee) *(volatile long *)(vars + 0x8000 + vars_off - 0xf8) = -1;
}
static void start_beat(void) {
    static char alt[65536]; stack_t ss = {.ss_sp = alt, .ss_size = sizeof alt}; sigaltstack(&ss, NULL);
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_sigaction = on_beat; sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESTART; sigaction(SIGALRM, &sa, NULL);
    timer_t t; struct sigevent ev; memset(&ev, 0, sizeof ev); ev.sigev_notify = SIGEV_SIGNAL; ev.sigev_signo = SIGALRM;
    if (timer_create(CLOCK_MONOTONIC, &ev, &t)) { perror("timer_create"); exit(1); }
    struct itimerspec its = {{beat_us / 1000000, beat_us % 1000000 * 1000}, {beat_us / 1000000, beat_us % 1000000 * 1000}}; timer_settime(t, 0, &its, NULL);
}
static int cmp_d(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return (x > y) - (x < y); }
/* smallest and median time of a pass, in ns */
static void measure(struct loop *l, long iters, int reps, double *best, double *median) {
    double t[64]; long want = expected(l, iters);
    if (run(iters) != want) { fprintf(stderr, "wrong answer\n"); exit(3); }
    for (int r = 0; r < reps; r++) { double a = now_ns(); run(iters); t[r] = (now_ns() - a) / iters; }
    qsort(t, reps, sizeof *t, cmp_d); *best = t[0]; *median = t[reps / 2];
}
static double calibrate(int show) {
    double best = 1e9, rot = 1e9;
    for (int r = 0; r < 15; r++) { double a = now_ns(); calib_mul(2000000); double d = (now_ns() - a) / 2000000 / 24; if (d < best) best = d; }
    for (int r = 0; r < 15; r++) { double a = now_ns(); calib_rot(2000000); double d = (now_ns() - a) / 2000000 / 16; if (d < rot) rot = d; }
    uint64_t t0 = __rdtsc(); double a = now_ns(); while (now_ns() - a < 2e7); double tsc = (__rdtsc() - t0) / (now_ns() - a);
    if (show) printf("calib\tcycle_ns_mul\t%.4f\tcycle_ns_rot\t%.4f\tGHz\t%.3f\ttsc_GHz\t%.3f\n", best, rot, 1 / best, tsc);
    return best;
}

/* ---- hardware counters, where the kernel lets a program read them ---- */
static int perf_open(uint32_t type, uint64_t config) {
    struct perf_event_attr a; memset(&a, 0, sizeof a); a.type = type; a.size = sizeof a; a.config = config; a.disabled = 1; a.exclude_kernel = 1; a.exclude_hv = 1;
    return syscall(SYS_perf_event_open, &a, 0, -1, -1, 0);
}
static sigjmp_buf jb; static void on_fault(int s) { siglongjmp(jb, s); }
static void probe(void) {
    int fd = perf_open(PERF_TYPE_HARDWARE, PERF_COUNT_HW_CPU_CYCLES); printf("probe\tperf cycles\t%s\n", fd < 0 ? strerror(errno) : "yes"); if (fd >= 0) close(fd);
    fd = perf_open(PERF_TYPE_SOFTWARE, PERF_COUNT_SW_TASK_CLOCK); printf("probe\tperf task-clock\t%s\n", fd < 0 ? strerror(errno) : "yes"); if (fd >= 0) close(fd);
    fd = perf_open(PERF_TYPE_RAW, 0x00c4); printf("probe\tperf raw c4 (branches)\t%s\n", fd < 0 ? strerror(errno) : "yes"); if (fd >= 0) close(fd);
    signal(SIGSEGV, on_fault); signal(SIGILL, on_fault);
    if (!sigsetjmp(jb, 1)) { unsigned long long v = __rdpmc(0); printf("probe\trdpmc(0)\tyes %llu\n", v); } else printf("probe\trdpmc(0)\tfault\n");
    if (!sigsetjmp(jb, 1)) { unsigned long long v = __rdpmc(1 << 30); printf("probe\trdpmc(fixed 0)\tyes %llu\n", v); } else printf("probe\trdpmc(fixed 0)\tfault\n");
    signal(SIGSEGV, SIG_DFL); signal(SIGILL, SIG_DFL);
    fd = open("/dev/cpu/0/msr", O_RDONLY); printf("probe\t/dev/cpu/0/msr\t%s\n", fd < 0 ? strerror(errno) : "opens");
    if (fd >= 0) { uint64_t v; ssize_t k = pread(fd, &v, 8, 0x186); printf("probe\tmsr 0x186\t%s\n", k == 8 ? "reads" : strerror(errno)); close(fd); }
    unsigned a, b, c, d; __asm__("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(0xa), "c"(0));
    printf("probe\tcpuid 0xa\tversion %u counters %u width %u fixed %u\n", a & 0xff, (a >> 8) & 0xff, (a >> 16) & 0xff, d & 0x1f);
    fd = open("/sys/bus/event_source/devices/cpu/type", O_RDONLY); printf("probe\tsysfs cpu pmu\t%s\n", fd < 0 ? strerror(errno) : "there"); if (fd >= 0) close(fd);
    /* which processor is this really? Instructions the listed model does or does not have, tried and caught. */
    static unsigned char line[128] __attribute__((aligned(64)));
    struct { const char *name; unsigned char code[12]; int len; } tries[] = {
        {"clflushopt (Skylake on, Zen on)", {0x66, 0x0f, 0xae, 0x38}, 4}, {"clwb (Skylake-SP on, Zen 2 on)", {0x66, 0x0f, 0xae, 0x30}, 4},
        {"sha256rnds2 (Ice Lake on, Zen on)", {0x0f, 0x38, 0xcb, 0xca}, 4}, {"gf2p8mulb (Ice Lake on, Zen 4 on)", {0x66, 0x0f, 0x38, 0xcf, 0xca}, 5},
        {"vaesenc ymm (Ice Lake on, Zen 3 on)", {0xc4, 0xe2, 0x7d, 0xdc, 0xc0}, 5}, {"rdpid (Ice Lake on, Zen 2 on)", {0xf3, 0x0f, 0xc7, 0xf9}, 4},
        {"vpxord zmm (AVX-512)", {0x62, 0xf1, 0x7d, 0x48, 0xef, 0xc0}, 6}, {"serialize (Sapphire Rapids on)", {0x0f, 0x01, 0xe8}, 3},
        {"movdiri (Sapphire Rapids on, Zen 5)", {0x0f, 0x38, 0xf9, 0x08}, 4}, {"xbegin (Intel TSX)", {0xc7, 0xf8, 0x03, 0, 0, 0, 0x0f, 0x01, 0xd5}, 9},
        {"clzero (AMD Zen only)", {0x0f, 0x01, 0xfc}, 3}, {"rdpru (AMD Zen 2 on)", {0x31, 0xc9, 0x0f, 0x01, 0xfd}, 5}, {"extrq (AMD SSE4a)", {0x66, 0x0f, 0x78, 0xc0, 0, 0}, 6}};
    unsigned char *x = mmap(NULL, 4096, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    signal(SIGSEGV, on_fault); signal(SIGILL, on_fault);
    for (volatile unsigned i = 0; i < sizeof tries / sizeof *tries; i++) {
        x[0] = 0x48; x[1] = 0x89; x[2] = 0xf8;                   /* mov rax, rdi: the instructions that take an address use [rax] */
        memcpy(x + 3, tries[i].code, tries[i].len); x[3 + tries[i].len] = 0xc3;
        int sig = sigsetjmp(jb, 1);
        if (!sig) { ((void (*)(void *, long, long, long))x)(line, 0, 0, 0); __asm__ volatile("" ::: "rax", "rcx", "rdx", "xmm0", "xmm1"); printf("probe\thas %s\tyes\n", tries[i].name); }
        else printf("probe\thas %s\tno (signal %d)\n", tries[i].name, sig);
    }
    signal(SIGSEGV, SIG_DFL); signal(SIGILL, SIG_DFL);
    { unsigned lo, hi; __asm__("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0)); printf("probe\txcr0\t%#x\n", lo); }
    struct { const char *name; long (*f)(long); double per; } fp[] = {{"240 nops (60 = 4 a cycle, 48 = 5, 40 = 6, 30 = 8)", fp_nops, 1}, {"three-part lea (3 before Ice Lake, 1 from Ice Lake, 2 on Zen)", fp_lea, 16},
        {"popcnt on an unrelated register (3 = depends on its destination: before Ice Lake; under 1 otherwise)", fp_popcnt, 16}, {"store and load back (4 to 5 without memory renaming)", fp_store, 8}, {"jump to the next instruction (cycles each)", fp_jumps, 32}};
    for (unsigned i = 0; i < sizeof fp / sizeof *fp; i++) {
        double best = 1e9; for (int r = 0; r < 9; r++) { double a0 = now_ns(); fp[i].f(300000); double d = (now_ns() - a0) / 300000 / fp[i].per / cycle_ns; if (d < best) best = d; }
        printf("probe\tcycles: %s\t%.2f\n", fp[i].name, best);
    }
    FILE *f = fopen("/proc/sys/kernel/perf_event_paranoid", "r"); int p = 99; if (f) { if (fscanf(f, "%d", &p) != 1) p = 99; fclose(f); } printf("probe\tperf_event_paranoid\t%d\n", p);
}
static void count(struct loop *l, long a, long c, long iters, char *spec) {
    place(l, a, c); run(iters);
    char *names[32]; int fds[32], n = 0;
    for (char *t = strtok(spec, ","); t && n < 32; t = strtok(NULL, ",")) {
        char *eq = strchr(t, '='); if (!eq) continue; *eq = 0;
        fds[n] = perf_open(PERF_TYPE_RAW, strtoull(eq + 1, NULL, 16)); names[n] = t;
        if (fds[n] < 0) printf("count\t%s\t%ld\t%ld\t%s\t%s\n", l->name, a, c, t, strerror(errno)); else n++;
    }
    for (int i = 0; i < n; i += 4) {      /* four at a time: the processor has few counters */
        for (int k = i; k < n && k < i + 4; k++) { ioctl(fds[k], PERF_EVENT_IOC_RESET, 0); ioctl(fds[k], PERF_EVENT_IOC_ENABLE, 0); }
        run(iters);
        for (int k = i; k < n && k < i + 4; k++) { ioctl(fds[k], PERF_EVENT_IOC_DISABLE, 0); uint64_t v = 0; if (read(fds[k], &v, 8) != 8) v = 0; printf("count\t%s\t%ld\t%ld\t%s\t%.4f\n", l->name, a, c, names[k], (double)v / iters); }
    }
}

/* ---- where the program counter is when a timer fires ---- */
static volatile long hist_loop[1024], hist_callee[256], hist_other;
static void on_prof(int s, siginfo_t *si, void *u) {
    (void)s; (void)si; unsigned long pc = ((ucontext_t *)u)->uc_mcontext.gregs[REG_RIP];
    if (pc >= (unsigned long)cur_loop && pc < (unsigned long)cur_loop + cur_loop_size) hist_loop[pc - (unsigned long)cur_loop]++;
    else if (pc >= (unsigned long)cur_callee && pc < (unsigned long)cur_callee + cur_callee_size) hist_callee[pc - (unsigned long)cur_callee]++;
    else hist_other++;
}
static void profile(struct loop *l, long a, long c, double seconds) {
    place(l, a, c); double best, med; measure(l, 200000, 9, &best, &med);
    static char alt[65536]; stack_t ss = {.ss_sp = alt, .ss_size = sizeof alt}; sigaltstack(&ss, NULL);
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_sigaction = on_prof; sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESTART; sigaction(SIGPROF, &sa, NULL);
    memset((void *)hist_loop, 0, sizeof hist_loop); memset((void *)hist_callee, 0, sizeof hist_callee); hist_other = 0;
    timer_t t; struct sigevent ev; memset(&ev, 0, sizeof ev); ev.sigev_notify = SIGEV_SIGNAL; ev.sigev_signo = SIGPROF;
    if (timer_create(CLOCK_MONOTONIC, &ev, &t)) { perror("timer_create"); return; }
    struct itimerspec its = {{0, 97003}, {0, 97003}}; timer_settime(t, 0, &its, NULL);   /* a period that is no multiple of the loop's */
    double end = now_ns() + seconds * 1e9; while (now_ns() < end) run(200000);
    struct itimerspec off = {{0, 0}, {0, 0}}; timer_settime(t, 0, &off, NULL); timer_delete(t);
    long total = hist_other; for (int i = 0; i < 1024; i++) total += hist_loop[i]; for (int i = 0; i < 256; i++) total += hist_callee[i];
    printf("profile\t%s\t%ld\t%ld\tns\t%.4f\tcycles\t%.3f\tsamples\t%ld\tother\t%ld\n", l->name, a, c, best, best / cycle_ns, total, (long)hist_other);
    for (int i = 0; i < 1024; i++) if (hist_loop[i]) printf("pc\t%s\t%ld\t%ld\tloop\t%#x\t%ld\t%.4f\n", l->name, a, c, i, (long)hist_loop[i], (double)hist_loop[i] / total * best / cycle_ns);
    for (int i = 0; i < 256; i++) if (hist_callee[i]) printf("pc\t%s\t%ld\t%ld\tplus\t%#x\t%ld\t%.4f\n", l->name, a, c, i, (long)hist_callee[i], (double)hist_callee[i] / total * best / cycle_ns);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    int cpu = getenv("JITPLACE_CPU") ? atoi(getenv("JITPLACE_CPU")) : 0;
    if (cpu >= 0) { cpu_set_t set; CPU_ZERO(&set); CPU_SET(cpu, &set); sched_setaffinity(0, sizeof set, &set); }
    direct = getenv("JITPLACE_ENTRY") && !strcmp(getenv("JITPLACE_ENTRY"), "direct"); sled = getenv("JITPLACE_SLED") && atoi(getenv("JITPLACE_SLED"));
    beat_us = getenv("JITPLACE_BEAT_US") ? atol(getenv("JITPLACE_BEAT_US")) : 0; jcc = getenv("JITPLACE_JCC") ? atoi(getenv("JITPLACE_JCC")) : 0;
    zone = mmap((void *)ZONE_AT, ZONE_SIZE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (zone == MAP_FAILED) zone = mmap(NULL, ZONE_SIZE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    vars = mmap(NULL, 0x10000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    stack = mmap(NULL, STACK_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (zone == MAP_FAILED || vars == MAP_FAILED || stack == MAP_FAILED) { perror("mmap"); return 1; }
    if (getenv("JITPLACE_NOHUGE") && atoi(getenv("JITPLACE_NOHUGE"))) madvise(zone, ZONE_SIZE, MADV_NOHUGEPAGE);
    memset(zone, 0xcc, ZONE_SIZE); memset(stack, 0, STACK_SIZE); stubs();
    if (argc < 2) { fprintf(stderr, "see the head of jitplace.c\n"); return 2; }
    cycle_ns = calibrate(!strcmp(argv[1], "calib"));
    if (!strcmp(argv[1], "calib")) {
        printf("where\tzone\t%p\tvars\t%p\tstack top\t%p\n", (void *)zone, (void *)vars, (void *)(stack + STACK_SIZE - 4096));
        if (argc > 2) { char cmd[200]; snprintf(cmd, sizeof cmd, "grep -A 24 '^%lx-' /proc/%d/smaps | grep -E '^%lx-|AnonHugePages|^Rss' | tr '\n' ' '; echo", (unsigned long)zone, getpid(), (unsigned long)zone); if (system(cmd)) return 1; }
        return 0;
    }
    if (!strcmp(argv[1], "probe")) { probe(); return 0; }
    struct loop *l = loop_named(argv[2]);
    if (beat_us) start_beat();
    if (!strcmp(argv[1], "grid") && argc >= 9) {
        long a0 = atol(argv[3]), a1 = atol(argv[4]), as = atol(argv[5]), c0 = atol(argv[6]), c1 = atol(argv[7]), cs = atol(argv[8]);
        long iters = argc > 9 ? atol(argv[9]) : 100000; int reps = argc > 10 ? atoi(argv[10]) : 9;
        for (long a = a0; a <= a1; a += as) for (long c = c0; c <= c1; c += cs) {
            double best, med; place(l, a, c); measure(l, iters, reps, &best, &med);
            printf("grid\t%s\t%ld\t%ld\t%.4f\t%.4f\t%.3f\n", l->name, a, c, best, med, best / cycle_ns);
        }
    } else if ((!strcmp(argv[1], "stack") || !strcmp(argv[1], "vars")) && argc >= 8) {
        long a = atol(argv[3]), c = atol(argv[4]), s0 = atol(argv[5]), s1 = atol(argv[6]), ss = atol(argv[7]);
        long iters = argc > 8 ? atol(argv[8]) : 100000; int reps = argc > 9 ? atoi(argv[9]) : 9;
        place(l, a, c);
        for (long s = s0; s <= s1; s += ss) {
            double best, med; if (argv[1][0] == 's') sp_down = s; else vars_off = s;
            measure(l, iters, reps, &best, &med);
            printf("%s\t%s\t%ld\t%ld\t%ld\t%.4f\t%.4f\t%.3f\n", argv[1], l->name, a, c, s, best, med, best / cycle_ns);
        }
    } else if (!strcmp(argv[1], "profile") && argc >= 6) profile(l, atol(argv[3]), atol(argv[4]), atof(argv[5]));
    else if (!strcmp(argv[1], "count") && argc >= 7) count(l, atol(argv[3]), atol(argv[4]), atol(argv[5]), argv[6]);
    else { fprintf(stderr, "see the head of jitplace.c\n"); return 2; }
    return 0;
}
