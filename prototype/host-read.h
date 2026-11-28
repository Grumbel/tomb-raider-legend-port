// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

#ifndef TR7_HOST_READ_H
#define TR7_HOST_READ_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Winsock must be initialized. Returns bytes read, or -1 on failure. */
int tr7_read_from_host(uint16_t port, uint32_t offset,
                       char *buffer, uint32_t size);

#ifdef __cplusplus
}
#endif

#endif
