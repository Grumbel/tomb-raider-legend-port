// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

#include <winsock2.h>

#include "host-read.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    char *end;
    if (argc != 2) {
        fprintf(stderr, "usage: read-probe PORT\n");
        return 2;
    }
    unsigned long port = strtoul(argv[1], &end, 10);
    if (end == argv[1] || *end != '\0' || port == 0 || port > 65535) {
        fprintf(stderr, "expected a port in the range 1-65535\n");
        return 2;
    }

    WSADATA data;
    if (WSAStartup(MAKEWORD(2, 2), &data) != 0) {
        fprintf(stderr, "could not initialize Winsock\n");
        return 1;
    }

    char buffer[16];
    int count = tr7_read_from_host((unsigned short)port, 3, buffer, sizeof(buffer));
    int eof_count = tr7_read_from_host((unsigned short)port, 100, buffer, 1);
    WSACleanup();

    /* The fixture is exactly "TR7Linux filesystem\n". */
    if (count != 16 || memcmp(buffer, "Linux filesystem", 16) != 0 ||
        eof_count != 0) {
        fprintf(stderr, "host filesystem probe failed (%d, %d)\n", count, eof_count);
        return 1;
    }
    puts("Win32 probe read the expected bytes from the Linux filesystem host");
    return 0;
}
