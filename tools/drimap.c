// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>
// SPDX-License-Identifier: MIT
//
// LD_PRELOAD tracer for GPU buffer mappings (/dev/dri) in winrun32.
//
// VR immersive sessions have run the 32-bit address space full of
// /dev/dri mappings (42,000 after 70 s) and then crashed in RADV. This
// prints the live mappings per length every 5 s, and a backtrace for each
// length the first time it passes 200 live mappings, which names the
// caller that keeps them. (That leak was a GL error the game left
// pending for vrclient; see clearGlErrors in src/wins_xr.zig.)
//
//   nix shell nixpkgs#pkgsi686Linux.gcc -c \
//     gcc -O1 -fPIC -shared -o libdrimap.so tools/drimap.c -ldl -lpthread
//   LD_PRELOAD=$PWD/libdrimap.so "$(nix build --no-link --print-out-paths \
//     .#with-menu-hook)/bin/tomb-raider-legend-with-menu-hook" --vr-immersive \
//     2>&1 | tee drimap.log
//
// The 64-bit launcher tools print "wrong ELF class" for the preload; that
// is harmless. Resolve winrun32 frames with addr2line -f -e
// "$(nix build --no-link --print-out-paths .#winrun32)/bin/winrun32".
#define _GNU_SOURCE
#include <dlfcn.h>
#include <execinfo.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <time.h>
#include <unistd.h>

static void *(*real_mmap64)(void *, size_t, int, int, int, off64_t);
static void *(*real_mmap)(void *, size_t, int, int, int, off_t);
static int (*real_munmap)(void *, size_t);
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

// Live mappings: page number -> length. Open addressing, 1M slots.
#define SLOTS (1u << 20)
static uint32_t slot_page[SLOTS];
static uint32_t slot_len[SLOTS];

// Per-length statistics.
#define LENS 64
static uint32_t len_val[LENS], len_live[LENS], len_total[LENS], len_traced[LENS];
static unsigned long total_maps;
static time_t last_report;

static int is_dri(int fd) {
    struct stat st;
    return fd >= 0 && fstat(fd, &st) == 0 && S_ISCHR(st.st_mode) && major(st.st_rdev) == 226;
}

static int len_index(uint32_t len) {
    for (int i = 0; i < LENS; i++) {
        if (len_val[i] == len) return i;
        if (len_val[i] == 0) { len_val[i] = len; return i; }
    }
    return LENS - 1;
}

static void report(void) {
    unsigned long live = 0, bytes = 0;
    for (int i = 0; i < LENS && len_val[i]; i++) { live += len_live[i]; bytes += (unsigned long)len_live[i] * len_val[i]; }
    fprintf(stderr, "[drimap] %lu maps so far; live %lu mappings, %lu KiB:", total_maps, live, bytes / 1024);
    for (int i = 0; i < LENS && len_val[i]; i++)
        if (len_live[i] >= 20) fprintf(stderr, " 0x%x x%u", len_val[i], len_live[i]);
    fprintf(stderr, "\n");
}

static void note_map(void *addr, size_t len) {
    uint32_t page = (uint32_t)(uintptr_t)addr >> 12;
    pthread_mutex_lock(&lock);
    total_maps++;
    for (uint32_t h = (page * 2654435761u) & (SLOTS - 1);; h = (h + 1) & (SLOTS - 1)) {
        if (slot_page[h] == 0 || slot_page[h] == page) { slot_page[h] = page; slot_len[h] = (uint32_t)len; break; }
    }
    int i = len_index((uint32_t)len);
    len_live[i]++;
    len_total[i]++;
    int trace = len_live[i] >= 200 && !len_traced[i];
    if (trace) len_traced[i] = 1;
    time_t now = time(0);
    if (now - last_report >= 5) { last_report = now; report(); }
    pthread_mutex_unlock(&lock);
    if (trace) {
        void *bt[64];
        int k = backtrace(bt, 64);
        fprintf(stderr, "[drimap] 200 live mappings of 0x%zx, tid %d; this one from:\n", len, gettid());
        backtrace_symbols_fd(bt, k, 2);
    }
}

static void note_unmap(void *addr, size_t len) {
    uint32_t lo = (uint32_t)(uintptr_t)addr >> 12;
    uint32_t hi = (uint32_t)(((uintptr_t)addr + len + 4095) >> 12);
    pthread_mutex_lock(&lock);
    // Mappings are unmapped whole in practice; look up the start page only.
    (void)hi;
    uint32_t h = (lo * 2654435761u) & (SLOTS - 1);
    for (; slot_page[h]; h = (h + 1) & (SLOTS - 1)) {
        if (slot_page[h] == lo) {
            int i = len_index(slot_len[h]);
            if (len_live[i]) len_live[i]--;
            // Backward-shift delete keeps the probe chains intact.
            uint32_t j = h;
            for (;;) {
                j = (j + 1) & (SLOTS - 1);
                if (!slot_page[j]) break;
                uint32_t home = (slot_page[j] * 2654435761u) & (SLOTS - 1);
                if (((j - home) & (SLOTS - 1)) >= ((j - h) & (SLOTS - 1))) {
                    slot_page[h] = slot_page[j];
                    slot_len[h] = slot_len[j];
                    h = j;
                }
            }
            slot_page[h] = 0;
            break;
        }
    }
    pthread_mutex_unlock(&lock);
}

void *mmap64(void *a, size_t l, int p, int f, int fd, off64_t o) {
    if (!real_mmap64) real_mmap64 = dlsym(RTLD_NEXT, "mmap64");
    void *r = real_mmap64(a, l, p, f, fd, o);
    if (r != MAP_FAILED && is_dri(fd)) note_map(r, l);
    return r;
}

void *mmap(void *a, size_t l, int p, int f, int fd, off_t o) {
    if (!real_mmap) real_mmap = dlsym(RTLD_NEXT, "mmap");
    void *r = real_mmap(a, l, p, f, fd, o);
    if (r != MAP_FAILED && is_dri(fd)) note_map(r, l);
    return r;
}

int munmap(void *a, size_t l) {
    if (!real_munmap) real_munmap = dlsym(RTLD_NEXT, "munmap");
    int r = real_munmap(a, l);
    if (r == 0) note_unmap(a, l);
    return r;
}
