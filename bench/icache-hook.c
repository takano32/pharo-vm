/* Replaces a VM's own instruction-cache flush without rebuilding the VM (aarch64 only).
   libgcc's __aarch64_sync_cache_range is a local function of libPharoVMCore.so: nothing can interpose it, so this
   library overwrites its first instructions with a jump to sync_cache_range_hook() below. Preload it with
     ICACHE_AT=<address of __aarch64_sync_cache_range in the .so, hex; from nm>   (without it, nothing is done)
     ICACHE_MODE=all     flush every line, as the VM does (same loop as libgcc's)
                 one     flush the first line only. Correct only if one IC IVAU invalidates everything (the kernel's
                         workaround for erratum 1542419, which needs CTR_EL0.DIC = 1). On an Oracle A1 guest
                         DIC is 0 and a VM run this way crashes on stale instructions.
                 diff    compare the range with a copy of what was flushed before and flush the changed lines only:
                         what a VM that remembers its writes could reach (plus the cost of comparing)
                 audit   as all, and now and then compares the whole zone with the copy: a changed word that holds a
                         branch before and after, and that two checks in a row found unflushed, is a flush that
                         was forgotten (MISSED). At exit one more check.
     ICACHE_OUT=<file>   one line per flush at exit: f <us since 1970> <caller, offset in the .so> <start> <bytes>
                         <64-byte lines> <changed lines; diff and audit only>
   Build: gcc -O2 -shared -fPIC -o icache-hook.so icache-hook.c */
#define _GNU_SOURCE
#include <link.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

typedef unsigned long W;
#define EVENTS (1 << 20)
static struct { W when, caller, start, bytes, changed; } *events;
static W count, lines_total, changed_total, base;
static int mode;
static W zone_low, zone_high, missed;
static char *copy;
#define COPY_SIZE (80UL << 20)

static int is_branch(unsigned i) {   /* B, BL, B.cond, CBZ/CBNZ, TBZ/TBNZ */
	return (i & 0x7c000000) == 0x14000000 || (i & 0xff000010) == 0x54000000 || (i & 0x7c000000) == 0x34000000;
}
static void clean(W from, W to) { for (W p = from & ~63UL; p < to; p += 64) __asm__ volatile("dc cvau, %0" :: "r"(p)); }
static void invalidate(W from, W to) { for (W p = from & ~63UL; p < to; p += 64) __asm__ volatile("ic ivau, %0" :: "r"(p)); }
#define DSB __asm__ volatile("dsb ish")
/* The code zone is the run of memory the flushes touch; its copy is filled as they arrive. */
static int inside(W from, W to) {
	if (!zone_low) { zone_low = from & ~0xfffffUL; zone_high = zone_low; copy = mmap(0, COPY_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0); }
	if (from >= zone_low && to <= zone_low + COPY_SIZE) return 1;
	fprintf(stderr, "icache-hook: flush outside the copy\n");
	return 0;
}
static W flush_changed(W from, W to, int invalidate_all) {
	W changed = 0, start = from & ~63UL, end = (to + 63) & ~63UL;
	clean(start, end); DSB;
	if (invalidate_all) invalidate(start, end);
	for (W line = start; line < end; line += 64) {
		char *old = copy + (line - zone_low);
		if (line >= zone_high || memcmp((char *)line, old, 64)) {
			changed++;
			if (!invalidate_all) invalidate(line, line + 64);
			memcpy(old, (char *)line, 64);
		}
	}
	if (end > zone_high) zone_high = end;
	DSB; __asm__ volatile("isb");
	return changed;
}
#define SUSPECTS 65536
static W suspects[SUSPECTS], suspect_count;
static void check(void) {
	static W fresh[SUSPECTS];
	W n = 0, k = 0;
	for (W line = zone_low; line < zone_high; line += 64) {
		if (!memcmp((char *)line, copy + (line - zone_low), 64)) continue;
		for (W p = line; p < line + 64; p += 4) {
			unsigned is = *(unsigned *)p, was = *(unsigned *)(copy + (p - zone_low));
			if (is == was || !is_branch(is) || !is_branch(was)) continue;
			while (k < suspect_count && suspects[k] < p) k++;
			if (k < suspect_count && suspects[k] == p && missed++ < 20)
				fprintf(stderr, "icache-hook: MISSED at flush %lu: %lx was %08x now %08x\n", count, p, was, is);
			if (n < SUSPECTS) fresh[n++] = p;
		}
	}
	memcpy(suspects, fresh, n * sizeof *fresh);
	suspect_count = n;
}
static void sync_cache_range_hook(W from, W to) {
	W caller = (W)__builtin_return_address(0), changed = 0;
	W lines = to > from ? ((to + 63) >> 6) - (from >> 6) : 0;
	struct timespec now;
	if (lines && mode >= 2 && inside(from, to)) {
		changed = flush_changed(from, to, mode == 2);
		if (mode == 2 && count % 64 == 0) check();
	} else if (lines) {
		if (mode == 1) to = from + 1;
		clean(from, to); DSB; invalidate(from, to); DSB; __asm__ volatile("isb");
	}
	if (events && count < EVENTS) {
		clock_gettime(CLOCK_REALTIME, &now);
		events[count].when = now.tv_sec * 1000000UL + now.tv_nsec / 1000;
		events[count].caller = caller - base; events[count].start = from; events[count].bytes = to - from; events[count].changed = changed;
	}
	count++; lines_total += lines; changed_total += changed;
}
static void dump(void) {
	FILE *out = count && getenv("ICACHE_OUT") ? fopen(getenv("ICACHE_OUT"), "w") : 0;
	if (!count) return;
	if (mode == 2) { check(); check(); }
	fprintf(stderr, "icache-hook: mode %s flushes %lu lines %lu changed %lu missed %lu\n", getenv("ICACHE_MODE"), count, lines_total, changed_total, missed);
	if (!out) return;
	for (W i = 0; i < count && i < EVENTS; i++)
		fprintf(out, "f %lu %lx %lx %lu %lu %lu\n", events[i].when, events[i].caller, events[i].start, events[i].bytes,
			((events[i].start + events[i].bytes + 63) >> 6) - (events[i].start >> 6), events[i].changed);
	fclose(out);
}
static int find(struct dl_phdr_info *info, size_t size, void *unused) {
	if (info->dlpi_name && strstr(info->dlpi_name, "libPharoVMCore.so")) { base = info->dlpi_addr; return 1; }
	return 0;
}
__attribute__((constructor)) static void start(void) {
	const char *at = getenv("ICACHE_AT"), *m = getenv("ICACHE_MODE");
	if (!at || !m || !dl_iterate_phdr(find, 0)) return;   /* nice, timeout, env: no VM inside */
	mode = !strcmp(m, "one") ? 1 : !strcmp(m, "audit") ? 2 : !strcmp(m, "diff") ? 3 : 0;
	if (getenv("ICACHE_OUT")) events = mmap(0, EVENTS * sizeof *events, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
	W target = base + strtoul(at, 0, 16), page = sysconf(_SC_PAGESIZE), low = target & ~(page - 1);
	unsigned jump[6] = {0xd503245f /* bti c */, 0x58000050 /* ldr x16, .+8 */, 0xd61f0200 /* br x16 */};
	W to = (W)sync_cache_range_hook;
	if (mprotect((void *)low, 2 * page, PROT_READ | PROT_WRITE | PROT_EXEC)) { perror("icache-hook: mprotect"); _exit(99); }
	memcpy(&jump[3], &to, 8);
	memcpy((void *)target, jump, 20);
	__builtin___clear_cache((char *)target, (char *)target + 20);
	mprotect((void *)low, 2 * page, PROT_READ | PROT_EXEC);
	atexit(dump);
}
