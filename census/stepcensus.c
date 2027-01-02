/* stepcensus: count, in the instructions a program really executes, the forms that processors are slow with.
   No hardware counter is needed, and every x86-64 machine gives the same numbers.

     stepcensus [-n instructions] [-w wait ms] [-t seconds at most] [-o report] -- command...

   The command runs at full speed until it prints a line that begins with CENSUS-START on its standard output.
   Then all its threads are stopped, and its main thread is stepped one instruction at a time (ptrace).
   For every instruction the tool looks at what it is, where it jumps, and which memory it reads and writes:

     branches    calls and returns against a return-address stack of 16 and of 32 entries (and one without end),
                 indirect jumps against a last-target table and against a table indexed with the path,
                 conditional jumps against gshare; jumps that cross or end on a 32-byte boundary (Intel's JCC
                 erratum); straight runs that cross a 64-byte line
     memory      loads that read what was just stored (how many instructions before, and whether the store
                 covers the load: if not, it cannot be forwarded), loads that alias an earlier store in their low
                 12 bits only, accesses that cross a line or a page, a TLB of 64 + 1536 entries with 4 KB pages and
                 as if all data lay in 2 MB pages, three cache levels (32 KB, 1 MB, 32 MB)
     arithmetic  64-bit divisions whose operands would fit in 32 bits, 10-byte moves of a constant
     fetching    where a 32-byte chunk is entered (each instruction of the report's "ran" lines ends with how often
                 fetching started at it): the cache of decoded instructions holds few starts for one chunk

   The report has totals for the whole run and for each mapping of the process (the JIT's code zone is the
   anonymous rwx mapping), and for every kind of event the instructions it happened at most often.
   Build: gcc -O2 -o stepcensus stepcensus.c -lcapstone */
#define _GNU_SOURCE
#include <capstone/capstone.h>
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <sys/ptrace.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <unistd.h>

enum { K_OTHER, K_JCC, K_JMP, K_JMPI, K_CALL, K_CALLI, K_RET };
enum { E_EXEC, E_RET16, E_RET32, E_RETINF, E_IND_LAST, E_IND_PATH, E_COND, E_JCC32, E_LINE64, E_SF_BLOCK, E_SF_NEAR, E_ALIAS4K,
       E_SPLIT_LINE, E_SPLIT_PAGE, E_DTLB4K, E_WALK4K, E_WALK2M, E_L1MISS, E_L2MISS, E_L3MISS, E_L2MISS_SEQ, E_DIV64, E_DIV64_NARROW, E_MOVABS,
       E_TAKEN, E_LOAD, E_STORE, E_IWALK4K, E_IWALK2M, E_L1IMISS, E_CALLS, E_RETS, E_INDS, E_CONDS, E_SWITCH, E_ENTRY, NEV };
static const char *evname[NEV] = { "instructions", "ret-mismatch-16", "ret-mismatch-32", "ret-mismatch-unbounded", "indirect-miss-last-target",
	"indirect-miss-path", "cond-miss-gshare", "jump-on-32-boundary", "run-crosses-64-line", "load-store-not-forwardable", "load-within-8-of-store",
	"load-4k-alias", "access-crosses-line", "access-crosses-page", "dtlb-l1-miss-4k", "dtlb-walk-4k", "dtlb-walk-2m", "l1d-miss", "l2-miss", "l3-miss",
	"l2-miss-sequential", "div64", "div64-fits-32", "mov-imm64", "taken-branches", "loads", "stores", "itlb-walk-4k", "itlb-walk-2m", "l1i-miss", "calls", "returns", "indirect-jumps-and-calls",
	"conditional-jumps", "enters-another-mapping", "enters-32-byte-chunk" };

typedef struct {
	uint64_t rip, target;
	int64_t disp[3];
	uint32_t n[NEV];
	uint16_t id;
	uint8_t len, kind, nmem, region, fusible, divsize, divreg;
	uint8_t base[3], index[3], scale[3], size[3], access[3], seg[3];
	char text[56];
} insn;

#define SLOTS (1u << 19)
static insn *table;
static unsigned used;
static csh cs;
static pid_t pid;

typedef struct { uint64_t lo, hi, base; char name[64]; uint64_t n[NEV]; } region;
static region regions[512];
static int nregions;

static void read_maps(void) {
	char path[64], line[512];
	snprintf(path, sizeof path, "/proc/%d/maps", pid);
	FILE *f = fopen(path, "r");
	while (f && fgets(line, sizeof line, f) && nregions < 511) {
		unsigned long lo, hi, off; char perms[8], file[256] = "";
		if (sscanf(line, "%lx-%lx %7s %lx %*s %*s %255s", &lo, &hi, perms, &off, file) < 4) continue;
		region *r = &regions[nregions++];
		r->lo = lo; r->hi = hi; r->base = lo - off;
		const char *b = strrchr(file, '/');
		if (!strcmp(perms, "rwxp") && !file[0]) strcpy(r->name, "jit");
		else snprintf(r->name, sizeof r->name, "%s", file[0] ? (b ? b + 1 : file) : "[anon]");
	}
	if (f) fclose(f);
	strcpy(regions[nregions].name, "?");
}
static int region_of(uint64_t a) {
	for (int i = 0; i < nregions; i++) if (a >= regions[i].lo && a < regions[i].hi) return i;
	return nregions;
}

static uint64_t reg_value(const struct user_regs_struct *r, unsigned reg, const insn *d) {
	switch (reg) {
	case X86_REG_RAX: return r->rax; case X86_REG_RBX: return r->rbx; case X86_REG_RCX: return r->rcx; case X86_REG_RDX: return r->rdx;
	case X86_REG_RSI: return r->rsi; case X86_REG_RDI: return r->rdi; case X86_REG_RBP: return r->rbp; case X86_REG_RSP: return r->rsp;
	case X86_REG_R8: return r->r8; case X86_REG_R9: return r->r9; case X86_REG_R10: return r->r10; case X86_REG_R11: return r->r11;
	case X86_REG_R12: return r->r12; case X86_REG_R13: return r->r13; case X86_REG_R14: return r->r14; case X86_REG_R15: return r->r15;
	case X86_REG_RIP: return d->rip + d->len;
	case X86_REG_EAX: return (uint32_t)r->rax; case X86_REG_EBX: return (uint32_t)r->rbx; case X86_REG_ECX: return (uint32_t)r->rcx;
	case X86_REG_EDX: return (uint32_t)r->rdx; case X86_REG_ESI: return (uint32_t)r->rsi; case X86_REG_EDI: return (uint32_t)r->rdi;
	case X86_REG_EBP: return (uint32_t)r->rbp; case X86_REG_ESP: return (uint32_t)r->rsp;
	case X86_REG_R8D: return (uint32_t)r->r8; case X86_REG_R9D: return (uint32_t)r->r9; case X86_REG_R10D: return (uint32_t)r->r10;
	case X86_REG_R11D: return (uint32_t)r->r11; case X86_REG_R12D: return (uint32_t)r->r12; case X86_REG_R13D: return (uint32_t)r->r13;
	case X86_REG_R14D: return (uint32_t)r->r14; case X86_REG_R15D: return (uint32_t)r->r15;
	default: return 0;
	}
}

static insn *lookup(uint64_t rip) {
	unsigned i = (unsigned)((rip * 0x9E3779B97F4A7C15ull) >> 45) & (SLOTS - 1);
	for (;; i = (i + 1) & (SLOTS - 1)) {
		if (table[i].rip == rip) return &table[i];
		if (!table[i].rip) break;
	}
	if (used > SLOTS * 3 / 4) { fprintf(stderr, "stepcensus: too many different instructions\n"); exit(3); }
	insn *d = &table[i];
	uint8_t bytes[16]; memset(bytes, 0x90, sizeof bytes);
	struct iovec local = { bytes, sizeof bytes }, remote = { (void *)rip, sizeof bytes };
	if (process_vm_readv(pid, &local, 1, &remote, 1, 0) <= 0) {   /* the 16 bytes may run past the mapping's end */
		remote.iov_len = local.iov_len = 4096 - (rip & 4095) < 16 ? 4096 - (rip & 4095) : 16;
		process_vm_readv(pid, &local, 1, &remote, 1, 0);
	}
	used++; d->rip = rip; d->len = 1; d->region = region_of(rip);
	cs_insn *in;
	if (cs_disasm(cs, bytes, sizeof bytes, rip, 1, &in) != 1) { strcpy(d->text, "(undecoded)"); return d; }
	cs_x86 *x = &in->detail->x86;
	d->len = in->size; d->id = in->id;
	snprintf(d->text, sizeof d->text, "%s %s", in->mnemonic, in->op_str);
	int group_jump = 0, group_call = 0, group_ret = 0;
	for (int g = 0; g < in->detail->groups_count; g++) {
		if (in->detail->groups[g] == X86_GRP_JUMP) group_jump = 1;
		if (in->detail->groups[g] == X86_GRP_CALL) group_call = 1;
		if (in->detail->groups[g] == X86_GRP_RET) group_ret = 1;
	}
	int direct = x->op_count == 1 && x->operands[0].type == X86_OP_IMM;
	if (direct) d->target = x->operands[0].imm;
	if (group_ret && in->id != X86_INS_IRETQ && in->id != X86_INS_IRET && in->id != X86_INS_IRETD) d->kind = K_RET;
	else if (group_call) d->kind = direct ? K_CALL : K_CALLI;
	else if (group_jump) d->kind = in->id == X86_INS_JMP ? (direct ? K_JMP : K_JMPI) : K_JCC;
	switch (in->id) {   /* what fuses with a following conditional jump */
	case X86_INS_CMP: case X86_INS_TEST: case X86_INS_AND: case X86_INS_ADD: case X86_INS_SUB: case X86_INS_INC: case X86_INS_DEC: d->fusible = 1;
	}
	if ((in->id == X86_INS_DIV || in->id == X86_INS_IDIV) && x->op_count >= 1) {
		d->divsize = x->operands[0].size | (in->id == X86_INS_IDIV ? 0x80 : 0);
		if (x->operands[0].type == X86_OP_REG) d->divreg = x->operands[0].reg;
	}
	if (in->id == X86_INS_MOVABS && in->size == 10) d->divsize = 0x40;   /* marks mov r64, imm64 */
	/* a plain move (mov, movdqa, vmovups, ...) only writes its first operand and only reads its second;
	   the string moves have memory on both sides and say themselves which is which */
	int memory_operands = 0;
	for (int o = 0; o < x->op_count; o++) memory_operands += x->operands[o].type == X86_OP_MEM;
	int plain_move = memory_operands == 1 && (!strncmp(in->mnemonic, "mov", 3) || !strncmp(in->mnemonic, "vmov", 4));
	if (in->id != X86_INS_LEA && in->id != X86_INS_NOP && strncmp(in->mnemonic, "prefetch", 8))
		for (int o = 0; o < x->op_count && d->nmem < 3; o++) {
			cs_x86_op *op = &x->operands[o];
			if (op->type != X86_OP_MEM) continue;
			int m = d->nmem++;
			d->base[m] = op->mem.base; d->index[m] = op->mem.index; d->scale[m] = op->mem.scale; d->disp[m] = op->mem.disp;
			d->seg[m] = op->mem.segment; d->size[m] = op->size; d->access[m] = op->access & 3;
			if (plain_move) d->access[m] = o == 0 ? 2 : 1;
			else if (!d->access[m]) d->access[m] = o == 0 && in->id != X86_INS_CMP && in->id != X86_INS_TEST ? 3 : 1;
			if (d->kind == K_CALLI || d->kind == K_JMPI) d->access[m] = 1;
		}
	cs_free(in, 1);
	return d;
}

/* ---- the models ---- */
#define RASN 3
static const int ras_depth[RASN] = { 16, 32, 1 << 16 };
static uint64_t ras[RASN][1 << 16]; static int ras_top[RASN]; static long ras_fill;
static uint64_t last_target[4096], path_target[1 << 16], path; static uint8_t gshare[1 << 16]; static uint32_t history;

typedef struct { uint64_t tag[16]; uint32_t age[16]; } set16;
typedef struct { set16 *sets; unsigned nsets, ways; uint32_t clock; } cache;
static cache mk(unsigned nsets, unsigned ways) { cache c = { calloc(nsets, sizeof(set16)), nsets, ways, 0 }; return c; }
static int touch(cache *c, uint64_t key) {   /* 1 if it was there */
	set16 *s = &c->sets[key % c->nsets]; unsigned victim = 0; key++;
	c->clock++;
	for (unsigned w = 0; w < c->ways; w++) {
		if (s->tag[w] == key) { s->age[w] = c->clock; return 1; }
		if (s->age[w] < s->age[victim]) victim = w;
	}
	s->tag[victim] = key; s->age[victim] = c->clock; return 0;
}
static cache dtlb4k, stlb4k, dtlb2m, stlb2m, itlb4k, istlb4k, itlb2m, l1d, l2, l3, l1i;
static uint64_t recent_miss[32]; static unsigned recent_at;

#define STORES 64
static struct { uint64_t addr, seq; uint8_t size; } stores[STORES]; static unsigned store_at;
static uint64_t seq, total[NEV], distance[10];
static insn *prev; static int prev_taken;

static void count(insn *d, int e) { d->n[e]++; total[e]++; regions[d->region].n[e]++; }

static void data_access(insn *d, uint64_t a, unsigned size, int write) {
	if (!size) size = 8;
	if ((a & 63) + size > 64) count(d, E_SPLIT_LINE);
	if ((a & 4095) + size > 4096) count(d, E_SPLIT_PAGE);
	if (!touch(&dtlb4k, a >> 12)) { count(d, E_DTLB4K); if (!touch(&stlb4k, a >> 12)) count(d, E_WALK4K); }
	if (!touch(&dtlb2m, a >> 21)) { if (!touch(&stlb2m, a >> 21)) count(d, E_WALK2M); }
	uint64_t line = a >> 6;
	if (!touch(&l1d, line)) {
		count(d, E_L1MISS);
		if (!touch(&l2, line)) {
			int sequential = 0;
			for (unsigned i = 0; i < 32; i++) if (line - recent_miss[i] - 1 < 2) sequential = 1;
			recent_miss[recent_at++ & 31] = line;
			count(d, sequential ? E_L2MISS_SEQ : E_L2MISS);
			if (!touch(&l3, line) && !sequential) count(d, E_L3MISS);
		}
	}
	if (write) {
		count(d, E_STORE);
		stores[store_at & (STORES - 1)].addr = a; stores[store_at & (STORES - 1)].size = size; stores[store_at & (STORES - 1)].seq = seq; store_at++;
		return;
	}
	count(d, E_LOAD);
	int aliased = 0;
	for (unsigned k = 1; k <= STORES; k++) {
		unsigned i = (store_at - k) & (STORES - 1);
		if (!stores[i].size || seq - stores[i].seq > 100) break;
		uint64_t s = stores[i].addr; unsigned n = stores[i].size;
		if (s < a + size && a < s + n) {                       /* the newest store that overlaps the load */
			if (s <= a && a + size <= s + n) {
				uint64_t back = seq - stores[i].seq;
				distance[back < 9 ? back : 9]++;
				if (back <= 8) count(d, E_SF_NEAR);
			} else count(d, E_SF_BLOCK);
			return;
		}
		if (seq - stores[i].seq <= 40 && ((s ^ a) >> 12) && ((s & 4095) < (a & 4095) + size && (a & 4095) < (s & 4095) + n)) aliased = 1;
	}
	if (aliased) count(d, E_ALIAS4K);
}

static void step(insn *d, const struct user_regs_struct *r) {
	seq++;
	count(d, E_EXEC);
	uint64_t page = d->rip >> 12;
	if (!touch(&itlb4k, page) && !touch(&istlb4k, page)) count(d, E_IWALK4K);
	if (!touch(&itlb2m, d->rip >> 21)) count(d, E_IWALK2M);
	if (!touch(&l1i, d->rip >> 6)) count(d, E_L1IMISS);
	if (((d->rip + d->len - 1) >> 6) != (d->rip >> 6)) touch(&l1i, (d->rip + d->len - 1) >> 6);
	/* a straight run that goes on into the next 64-byte line (the instruction lies across the boundary or starts the next line) */
	static uint64_t fetched_line;
	uint64_t end_line = (d->rip + d->len - 1) >> 6;
	if (prev && !prev_taken ? end_line != fetched_line : end_line != (d->rip >> 6)) count(d, E_LINE64);
	fetched_line = end_line;
	if (prev && prev->region != d->region) count(d, E_SWITCH);
	/* where fetching starts anew in a 32-byte chunk: after a taken jump, or running on from the chunk before.
	   The cache of decoded instructions keeps few such starts for one chunk (three ways on Skylake). */
	if (!prev || prev_taken || (d->rip >> 5) != (prev->rip >> 5)) count(d, E_ENTRY);
	if (d->kind != K_OTHER) {
		uint64_t first = d->rip, last = d->rip + d->len - 1;
		if (d->kind == K_JCC && prev && prev->fusible && prev->rip + prev->len == d->rip) first = prev->rip;   /* a fused pair counts as one */
		if ((first >> 5) != (last >> 5) || (last & 31) == 31) count(d, E_JCC32);
	}
	for (int m = 0; m < d->nmem; m++) {
		uint64_t a = d->disp[m] + reg_value(r, d->base[m], d) + reg_value(r, d->index[m], d) * (d->scale[m] ? d->scale[m] : 1);
		if (d->seg[m] == X86_REG_FS) a += r->fs_base; else if (d->seg[m] == X86_REG_GS) a += r->gs_base;
		if (d->id == X86_INS_POP || d->id == X86_INS_PUSH) { data_access(d, a, d->size[m], d->id == X86_INS_POP); continue; }   /* the stack's side is below */
		if (d->access[m] & 1) data_access(d, a, d->size[m], 0);
		if (d->access[m] & 2) data_access(d, a, d->size[m], 1);
	}
	switch (d->id) {
	case X86_INS_PUSH: case X86_INS_PUSHFQ: data_access(d, r->rsp - 8, 8, 1); break;
	case X86_INS_POP: case X86_INS_POPFQ: data_access(d, r->rsp, 8, 0); break;
	case X86_INS_LEAVE: data_access(d, r->rbp, 8, 0); break;
	}
	if (d->kind == K_CALL || d->kind == K_CALLI) data_access(d, r->rsp - 8, 8, 1);
	if (d->kind == K_RET) data_access(d, r->rsp, 8, 0);
	if (d->divsize == 0x40) count(d, E_MOVABS);
	else if ((d->divsize & 0x3f) == 8) {
		count(d, E_DIV64);
		uint64_t divisor = d->divreg ? reg_value(r, d->divreg, d) : 1;   /* a divisor in memory is not looked at */
		int narrow = d->divsize & 0x80
			? (int64_t)r->rax == (int32_t)r->rax && r->rdx == ((int64_t)r->rax < 0 ? ~0ull : 0) && (int64_t)divisor == (int32_t)divisor
			: r->rdx == 0 && r->rax <= 0xffffffffull && divisor <= 0xffffffffull;
		if (narrow) count(d, E_DIV64_NARROW);
	}
}

static void resolve(insn *d, uint64_t next) {   /* the instruction before went to next */
	int taken = next != d->rip + d->len;
	prev_taken = d->kind != K_OTHER && taken;
	if (d->kind == K_OTHER) return;
	if (prev_taken) count(d, E_TAKEN);
	if (d->kind == K_JCC) {
		count(d, E_CONDS);
		unsigned i = ((d->rip >> 1) ^ history) & 0xffff;
		if ((gshare[i] >= 2) != taken) count(d, E_COND);
		if (taken && gshare[i] < 3) gshare[i]++; else if (!taken && gshare[i] > 0) gshare[i]--;
		history = (history << 1 | taken) & 0xffff;
		return;
	}
	if (d->kind == K_CALL || d->kind == K_CALLI) {
		for (int k = 0; k < RASN; k++) { ras_top[k] = (ras_top[k] + 1) % ras_depth[k]; ras[k][ras_top[k]] = d->rip + d->len; }
		ras_fill++; count(d, E_CALLS);
	}
	if (d->kind == K_RET) {
		count(d, E_RETS);
		for (int k = 0; k < RASN; k++) {
			uint64_t guess = ras[k][ras_top[k]]; ras_top[k] = (ras_top[k] + ras_depth[k] - 1) % ras_depth[k];
			if (k == 2) { if (ras_fill > 0 && guess != next) count(d, E_RETINF); }
			else if (guess != next) count(d, k ? E_RET32 : E_RET16);
		}
		if (ras_fill > 0) ras_fill--;
	}
	if (d->kind == K_JMPI || d->kind == K_CALLI) {
		unsigned i = (d->rip >> 1) & 4095, j = ((d->rip >> 1) ^ path) & 0xffff;
		count(d, E_INDS);
		if (last_target[i] != next) count(d, E_IND_LAST);
		if (path_target[j] != next) count(d, E_IND_PATH);
		last_target[i] = next; path_target[j] = next;
	}
	if (prev_taken && d->kind != K_JMP && d->kind != K_CALL) path = (path << 3) ^ (next >> 2);
	else if (prev_taken) path = (path << 1) ^ (next >> 4);
}

static volatile int timed_out;
static void on_alarm(int s) { (void)s; timed_out = 1; }
static int by_event;
static int compare(const void *a, const void *b) {
	uint32_t x = (*(insn *const *)a)->n[by_event], y = (*(insn *const *)b)->n[by_event];
	return x < y ? 1 : x > y ? -1 : 0;
}

int main(int argc, char **argv) {
	long limit = 5000000, wait_ms = 100, seconds = 900; const char *report = 0; int a = 1;
	for (; a < argc && strcmp(argv[a], "--"); a++) {
		if (!strcmp(argv[a], "-n")) limit = atol(argv[++a]);
		else if (!strcmp(argv[a], "-w")) wait_ms = atol(argv[++a]);
		else if (!strcmp(argv[a], "-o")) report = argv[++a];
		else if (!strcmp(argv[a], "-t")) seconds = atol(argv[++a]);
	}
	if (a >= argc - 1) { fprintf(stderr, "usage: stepcensus [-n instructions] [-w wait ms] [-o report] -- command...\n"); return 2; }
	int fds[2];
	if (pipe(fds)) return 2;
	pid = fork();
	if (!pid) { dup2(fds[1], 1); close(fds[0]); close(fds[1]); execvp(argv[a + 1], argv + a + 1); perror("exec"); _exit(127); }
	close(fds[1]);
	FILE *in = fdopen(fds[0], "r"); char line[4096]; int started = 0;
	while (fgets(line, sizeof line, in)) { fputs(line, stdout); fflush(stdout); if (!strncmp(line, "CENSUS-START", 12)) { started = 1; break; } }
	if (!started) { fprintf(stderr, "stepcensus: the command ended without CENSUS-START\n"); return 1; }
	usleep(wait_ms * 1000);
	/* stop every thread; only the main one is stepped */
	char dir[64]; snprintf(dir, sizeof dir, "/proc/%d/task", pid);
	DIR *tasks = opendir(dir); struct dirent *e; int threads = 0;
	while (tasks && (e = readdir(tasks))) {
		pid_t tid = atoi(e->d_name);
		if (tid <= 0) continue;
		if (ptrace(PTRACE_SEIZE, tid, 0, 0) || ptrace(PTRACE_INTERRUPT, tid, 0, 0)) { perror("seize"); continue; }
		int st; waitpid(tid, &st, __WALL); threads++;
	}
	if (tasks) closedir(tasks);
	read_maps();
	table = calloc(SLOTS, sizeof(insn));
	if (cs_open(CS_ARCH_X86, CS_MODE_64, &cs) != CS_ERR_OK) return 2;
	cs_option(cs, CS_OPT_DETAIL, CS_OPT_ON);
	dtlb4k = mk(16, 4); stlb4k = mk(128, 12); dtlb2m = mk(8, 4); stlb2m = mk(128, 12); itlb4k = mk(8, 8); istlb4k = mk(128, 12); itlb2m = mk(1, 8);
	l1d = mk(64, 8); l2 = mk(1024, 16); l3 = mk(32768, 16); l1i = mk(64, 8);
	struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_handler = on_alarm; sigaction(SIGALRM, &sa, 0); alarm(seconds);
	struct user_regs_struct r; long done = 0; int sig = 0, st;
	insn *before = 0;
	for (; done < limit && !timed_out; done++) {
		if (ptrace(PTRACE_GETREGS, pid, 0, &r)) { perror("getregs"); break; }
		if (before) resolve(before, r.rip);
		insn *d = lookup(r.rip);
		step(d, &r);
		prev = d; before = d;
		if (ptrace(PTRACE_SINGLESTEP, pid, 0, sig)) { perror("singlestep"); break; }
		if (waitpid(pid, &st, __WALL) < 0 || !WIFSTOPPED(st)) break;
		sig = WSTOPSIG(st) == SIGTRAP ? 0 : WSTOPSIG(st);
	}
	kill(pid, SIGKILL);
	FILE *out = report ? fopen(report, "w") : stdout;
	fprintf(out, "stepped\t%ld\tthreads\t%d\tdifferent-instructions\t%u\ttimed-out\t%d\n", done, threads, used, timed_out);
	for (int e2 = 0; e2 < NEV; e2++) fprintf(out, "total\t%s\t%llu\t%.3f\n", evname[e2], (unsigned long long)total[e2], 1000.0 * total[e2] / (done ? done : 1));
	for (int k = 0; k < 10; k++) fprintf(out, "store-to-load\t%d%s\t%llu\n", k, k == 9 ? "+" : "", (unsigned long long)distance[k]);
	for (int i = 0; i <= nregions; i++) {
		if (!regions[i].n[E_EXEC]) continue;
		fprintf(out, "region\t%s\t%llx", regions[i].name, (unsigned long long)regions[i].base);
		for (int e2 = 0; e2 < NEV; e2++) fprintf(out, "\t%llu", (unsigned long long)regions[i].n[e2]);
		fprintf(out, "\n");
	}
	fprintf(out, "columns\tname\tbase"); for (int e2 = 0; e2 < NEV; e2++) fprintf(out, "\t%s", evname[e2]); fprintf(out, "\n");
	insn **all = malloc(sizeof(insn *) * (used + 1)); unsigned n = 0;
	for (unsigned i = 0; i < SLOTS; i++) if (table[i].rip) all[n++] = &table[i];
	for (by_event = 0; by_event < NEV; by_event++) {
		if (by_event == E_LOAD || by_event == E_STORE) continue;
		qsort(all, n, sizeof *all, compare);
		for (unsigned i = 0; i < 40 && i < n && all[i]->n[by_event]; i++) {
			insn *d = all[i]; region *g = &regions[d->region];
			fprintf(out, "top\t%s\t%u\t%u\t%s+%llx\t%llx\t%s\n", evname[by_event], d->n[by_event], d->n[E_EXEC], g->name,
				(unsigned long long)(d->rip - g->base), (unsigned long long)d->rip, d->text);
		}
	}
	/* every instruction that ran, for reading the code in order and for adding up functions */
	for (unsigned i = 0; i < n; i++) {
		insn *d = all[i]; region *g = &regions[d->region];
		fprintf(out, "ran\t%s+%llx\t%llx\t%u\t%u\t%u\t%u\t%s\t%u\n", g->name, (unsigned long long)(d->rip - g->base), (unsigned long long)d->rip, d->len,
			d->n[E_EXEC], d->n[E_LOAD], d->n[E_STORE], d->text, d->n[E_ENTRY]);
	}
	if (report) fclose(out);
	return 0;
}
