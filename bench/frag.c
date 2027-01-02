/* Cut the free memory into small pieces: take <percent> of what is available in 4 KB pages, give every second page
 * back, say so, and hold the rest until killed.  No free piece is then large enough for a huge page until the kernel
 * moves pages together. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
int main(int argc, char **argv) {
  char line[200]; long kb = 0; FILE *f = fopen("/proc/meminfo", "r");
  while (fgets(line, sizeof line, f)) if (sscanf(line, "MemAvailable: %ld", &kb) == 1) break;
  size_t page = getpagesize(), size = (size_t)kb * 1024 / 100 * atoi(argv[1]) / page * page;
  char *p = mmap(0, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (p == MAP_FAILED) { perror("mmap"); return 1; }
  madvise(p, size, MADV_NOHUGEPAGE);
  for (size_t i = 0; i < size; i += page) p[i] = 1;
  for (size_t i = 0; i < size; i += 2 * page) madvise(p + i, page, MADV_DONTNEED);
  printf("ready %zu MB\n", size >> 20); fflush(stdout);
  pause(); return 0;
}
