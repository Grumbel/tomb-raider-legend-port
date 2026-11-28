// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

#include <winsock2.h>

#include "host-read.h"

#include <string.h>

#define MAX_READ (64 * 1024)

static int receive_all(SOCKET connection, void *buffer, int size)
{
    char *cursor = buffer;
    while (size > 0) {
        int count = recv(connection, cursor, size, 0);
        if (count <= 0)
            return 0;
        cursor += count;
        size -= count;
    }
    return 1;
}

static int send_all(SOCKET connection, const void *buffer, int size)
{
    const char *cursor = buffer;
    while (size > 0) {
        int count = send(connection, cursor, size, 0);
        if (count <= 0)
            return 0;
        cursor += count;
        size -= count;
    }
    return 1;
}

/* The wire fields use little endian, matching the i386 guest. */
int tr7_read_from_host(uint16_t port, uint32_t offset,
                       char *buffer, uint32_t size)
{
    if (size > MAX_READ)
        return -1;

    SOCKET connection = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (connection == INVALID_SOCKET)
        return -1;

    struct sockaddr_in endpoint = {0};
    endpoint.sin_family = AF_INET;
    endpoint.sin_port = htons(port);
    endpoint.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    DWORD timeout_ms = 5000;
    uint32_t request[] = {offset, size};
    unsigned char response[5];
    int result = -1;

    if (setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO,
                   (const char *)&timeout_ms, sizeof(timeout_ms)) == 0 &&
        setsockopt(connection, SOL_SOCKET, SO_SNDTIMEO,
                   (const char *)&timeout_ms, sizeof(timeout_ms)) == 0 &&
        connect(connection, (const struct sockaddr *)&endpoint,
                sizeof(endpoint)) == 0 &&
        send_all(connection, request, sizeof(request)) &&
        receive_all(connection, response, sizeof(response)) &&
        response[0] == 0) {
        uint32_t count;
        memcpy(&count, response + 1, sizeof(count));
        if (count <= size && receive_all(connection, buffer, (int)count))
            result = (int)count;
    }

    closesocket(connection);
    return result;
}
