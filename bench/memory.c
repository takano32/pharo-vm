/* Preload it into the VM and set MEMORY_OUT=<file>: at exit it writes the memory the process has (/proc/self/status) and
   how much of the code zone (the anonymous mapping that can be executed) is resident.
   Build: gcc -O2 -shared -fPIC -o memory.so memory.c */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
static void dump(void) {
	char exe[512] = "", line[512];
	const char *path = getenv("MEMORY_OUT");
	if (!path || readlink("/proc/self/exe", exe, sizeof exe - 1) < 0 || !strstr(exe, "/pharo")) return;   /* not timeout, env */
	FILE *out = fopen(path, "w"), *f = fopen("/proc/self/status", "r");
	if (!out || !f) return;
	while (fgets(line, sizeof line, f)) if (!strncmp(line, "VmRSS", 5) || !strncmp(line, "VmHWM", 5) || !strncmp(line, "RssAnon", 7)) fputs(line, out);
	fclose(f);
	int zone = 0;
	if (!(f = fopen("/proc/self/smaps", "r"))) return;
	while (fgets(line, sizeof line, f)) {
		char perms[8] = ""; unsigned long start, end, inode = 1;
		if (sscanf(line, "%lx-%lx %7s %*s %*s %lu", &start, &end, perms, &inode) == 4) zone = !strcmp(perms, "rwxp") && inode == 0 && (end - start) > 1000000 ? (fprintf(out, "ZoneSize: %lu kB\n", (end - start) / 1024), 1) : 0;
		else if (zone && !strncmp(line, "Rss:", 4)) fprintf(out, "Zone%s", line);
	}
	fclose(f); fclose(out);
}
__attribute__((constructor)) static void start(void) { atexit(dump); }
