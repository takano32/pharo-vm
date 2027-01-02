/* A sampling profiler that keeps the time of every sample, so that one run can be cut into phases afterwards.
   Preload it (LD_PRELOAD) and set PCTIME_OUT=<file>. A timer on the process's CPU time interrupts it every
   PCTIME_US microseconds (default 250); the handler notes the wall clock (CLOCK_REALTIME, in microseconds), the
   program counter and the CPU time the process has used so far. At exit the executable mappings and all samples
   are written:
     map <a line of /proc/self/maps that can be executed>
     samples <count> dropped <count> handler ours|replaced timer <microseconds> us
     s <microseconds since 1970> <program counter, hex> <CPU microseconds of the process>
   The program prints the wall clock at the start of each phase; the reader puts the two together.
   The kernel looks at the timer only at its own tick (1 ms with HZ=1000, 4 ms with HZ=250), so a shorter interval
   does not give more samples: the CPU time of a phase is taken from the third column, not from the count.
   Sampling starts PCTIME_DELAY_MS after the start of the program (default 0).
   Build: gcc -O2 -shared -fPIC -o pctime.so pctime.c */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>

#define SLOTS (1 << 21)
static unsigned long times[SLOTS];
static unsigned long addresses[SLOTS];
static unsigned long cpu[SLOTS];
static unsigned long total, dropped;

static void sample(int signal_number, siginfo_t *info, void *context) {
	ucontext_t *uc = context;
#if defined(__x86_64__)
	unsigned long pc = uc->uc_mcontext.gregs[REG_RIP];
#else
	unsigned long pc = uc->uc_mcontext.pc;
#endif
	struct timespec now, used;
	if (total >= SLOTS) { dropped++; return; }
	clock_gettime(CLOCK_REALTIME, &now);
	clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &used);
	times[total] = (unsigned long)now.tv_sec * 1000000UL + now.tv_nsec / 1000;
	addresses[total] = pc;
	cpu[total] = (unsigned long)used.tv_sec * 1000000UL + used.tv_nsec / 1000;
	total++;
}

static void dump(void) {
	const char *path = getenv("PCTIME_OUT");
	struct itimerval off = {{0, 0}, {0, 0}}, was;
	setitimer(ITIMER_PROF, &off, &was);
	/* A wrapper such as timeout or nice loads this library too and exits after the program it wraps:
	   without the threshold its few samples would replace the program's file. */
	FILE *out = path && total >= 20 ? fopen(path, "w") : 0;
	if (!out) return;
	char line[512];
	FILE *maps = fopen("/proc/self/maps", "r");
	while (maps && fgets(line, sizeof line, maps)) {
		char perms[8] = "";
		sscanf(line, "%*s %7s", perms);
		if (strchr(perms, 'x')) fprintf(out, "map %s", line);
	}
	if (maps) fclose(maps);
	struct sigaction now;
	sigaction(SIGPROF, 0, &now);
	fprintf(out, "samples %lu dropped %lu handler %s timer %ld us\n", total, dropped, now.sa_sigaction == sample ? "ours" : "replaced", (long)was.it_interval.tv_usec);
	for (unsigned long i = 0; i < total; i++) fprintf(out, "s %lu %lx %lu\n", times[i], addresses[i], cpu[i]);
	fclose(out);
}

/* The program may block signals in its threads; SIGPROF stays deliverable. */
static const sigset_t *without_prof(int how, const sigset_t *set, sigset_t *copy) {
	if (!set || how == SIG_UNBLOCK) return set;
	*copy = *set;
	sigdelset(copy, SIGPROF);
	return copy;
}
int pthread_sigmask(int how, const sigset_t *set, sigset_t *old) {
	static int (*real)(int, const sigset_t *, sigset_t *);
	sigset_t copy;
	if (!real) real = dlsym(RTLD_NEXT, "pthread_sigmask");
	return real(how, without_prof(how, set, &copy), old);
}
int sigprocmask(int how, const sigset_t *set, sigset_t *old) {
	static int (*real)(int, const sigset_t *, sigset_t *);
	sigset_t copy;
	if (!real) real = dlsym(RTLD_NEXT, "sigprocmask");
	return real(how, without_prof(how, set, &copy), old);
}

static void arm_now(void) {
	struct sigaction action;
	memset(&action, 0, sizeof action);
	action.sa_sigaction = sample;
	action.sa_flags = SA_SIGINFO | SA_RESTART;
	sigaction(SIGPROF, &action, 0);
	long us = getenv("PCTIME_US") ? atol(getenv("PCTIME_US")) : 250;
	struct itimerval every = {{0, us}, {0, us}};
	setitimer(ITIMER_PROF, &every, 0);
}

static void *arm_later(void *delay) {
	usleep((long)delay * 1000);
	arm_now();
	return 0;
}

__attribute__((constructor)) static void start(void) {
	pthread_t thread;
	if (!getenv("PCTIME_OUT")) return;
	atexit(dump);
	long delay = getenv("PCTIME_DELAY_MS") ? atol(getenv("PCTIME_DELAY_MS")) : 0;
	if (delay > 0) pthread_create(&thread, 0, arm_later, (void *)delay);
	else arm_now();
}
