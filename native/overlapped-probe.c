// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

#include <windows.h>

/* Run against a file named overlapped-fixture.bin containing ABCDEF. */
void WINAPI probe(void)
{
    HANDLE file = CreateFileA("overlapped-fixture.bin", GENERIC_READ,
                              FILE_SHARE_READ, NULL, OPEN_EXISTING,
                              FILE_FLAG_OVERLAPPED, NULL);
    if (file == INVALID_HANDLE_VALUE)
        ExitProcess(1);

    OVERLAPPED operation = {0};
    operation.Offset = 3;
    char bytes[2];
    DWORD count = 0;
    if (!ReadFile(file, bytes, sizeof(bytes), NULL, &operation) ||
        !GetOverlappedResult(file, &operation, &count, TRUE) ||
        count != 2 || bytes[0] != 'D' || bytes[1] != 'E')
        ExitProcess(2);

    if (SetFilePointer(file, 0, NULL, FILE_CURRENT) != 0)
        ExitProcess(3);

    operation.Offset = 6;
    if (ReadFile(file, bytes, sizeof(bytes), NULL, &operation) ||
        GetLastError() != ERROR_HANDLE_EOF ||
        GetOverlappedResult(file, &operation, &count, TRUE) ||
        count != 0)
        ExitProcess(4);

    CloseHandle(file);
    ExitProcess(0);
}
