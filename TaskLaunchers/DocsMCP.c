// Build with Build-DocsMCP.ps1. Run as the interactive Docs user.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

static BOOL same_runtime(const wchar_t *source, const wchar_t *cache) {
    static unsigned char left[65536], right[65536];
    FILE *a = NULL, *b = NULL;
    _wfopen_s(&a, source, L"rb");
    _wfopen_s(&b, cache, L"rb");
    BOOL same = FALSE;
    if (a && b) {
        size_t n;
        do {
            n = fread(left, 1, sizeof(left), a);
            if (n != fread(right, 1, sizeof(right), b) || memcmp(left, right, n)) break;
            if (!n) same = feof(a) && feof(b) && !ferror(a) && !ferror(b);
        } while (n);
    }
    if (a) fclose(a);
    if (b) fclose(b);
    return same;
}

// Keep the installed Node image intact. Never run an unverified cached executable.
static BOOL prepare_runtime(const wchar_t *node, const wchar_t *server, const wchar_t *temp) {
    if (same_runtime(node, server)) return TRUE;
    // The exclusive log handle serializes launches. A crash can leave this staging file.
    DeleteFileW(temp);
    if (!CopyFileW(node, temp, TRUE)) return FALSE;
    if (same_runtime(node, temp) && MoveFileExW(temp, server, MOVEFILE_REPLACE_EXISTING)) return TRUE;
    DeleteFileW(temp);
    return FALSE;
}

static void report(HANDLE log, const char *event, DWORD code) {
    char line[160];
    SYSTEMTIME t;
    GetSystemTime(&t);
    int n = sprintf_s(line, sizeof(line), "%04u-%02u-%02uT%02u:%02u:%02uZ Docs MCP %s (%lu)\r\n",
        t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, event, code);
    DWORD written;
    if (n > 0) WriteFile(log, line, (DWORD)n, &written, NULL);
}

static BOOL launch(const wchar_t *exe, const wchar_t *entry, STARTUPINFOW *si, PROCESS_INFORMATION *pi) {
    wchar_t command[1600];
    swprintf_s(command, 1600, L"\"%ls\" \"%ls\" server --protocol http --host 127.0.0.1 --port 6280 --no-telemetry --no-logo", exe, entry);
    return CreateProcessW(exe, command, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, si, pi);
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR args, int show) {
    if (*args || IsUserAnAdmin()) return 2;
    wchar_t local[MAX_PATH], roaming[MAX_PATH], folder[512], entry[512], node[512];
    if (FAILED(SHGetFolderPathW(NULL, CSIDL_LOCAL_APPDATA, NULL, 0, local)) ||
        FAILED(SHGetFolderPathW(NULL, CSIDL_APPDATA, NULL, 0, roaming)) ||
        FAILED(SHGetFolderPathW(NULL, CSIDL_PROGRAM_FILES, NULL, 0, node))) return 3;
    wcscat_s(node, 512, L"\\nodejs\\node.exe");
    swprintf_s(entry, 512, L"%ls\\npm\\node_modules\\@arabold\\docs-mcp-server\\dist\\index.js", roaming);
    swprintf_s(folder, 512, L"%ls\\DocsMcpServer\\background", local);
    SHCreateDirectoryExW(NULL, folder, NULL);

    wchar_t file[640], old[640], server[640], temp[640];
    swprintf_s(file, 640, L"%ls\\service.log", folder);
    swprintf_s(old, 640, L"%ls\\service.previous.log", folder);
    swprintf_s(server, 640, L"%ls\\DocsMCP.Server.exe", folder);
    swprintf_s(temp, 640, L"%ls\\DocsMCP.Server.new", folder);
    WIN32_FILE_ATTRIBUTE_DATA info;
    if (GetFileAttributesExW(file, GetFileExInfoStandard, &info) &&
        (info.nFileSizeHigh || info.nFileSizeLow >= 4*1024*1024))
        MoveFileExW(file, old, MOVEFILE_REPLACE_EXISTING);
    SECURITY_ATTRIBUTES sa = {sizeof(sa), NULL, TRUE};
    HANDLE log = CreateFileW(file, FILE_APPEND_DATA, FILE_SHARE_READ, &sa, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (log == INVALID_HANDLE_VALUE) return 4;

    // The scheduler owns this host. Its crash or termination must also release the port.
    HANDLE job = CreateJobObjectW(NULL, NULL);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {0};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits)) ||
        !AssignProcessToJobObject(job, GetCurrentProcess())) {
        report(log, "job setup failed", GetLastError());
        return 5;
    }

    BOOL cached = prepare_runtime(node, server, temp);
    if (!cached) report(log, "using installed Node", GetLastError());
    STARTUPINFOW si = {sizeof(si)};
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, NULL);
    si.hStdOutput = si.hStdError = log;
    PROCESS_INFORMATION pi;
    if (si.hStdInput == INVALID_HANDLE_VALUE) {
        report(log, "input unavailable", GetLastError());
        return 6;
    }
    if (!cached || !launch(server, entry, &si, &pi)) {
        if (cached) report(log, "named runtime unavailable, using installed Node", GetLastError());
        if (!launch(node, entry, &si, &pi)) {
            report(log, "start failed", GetLastError());
            return 6;
        }
    }
    CloseHandle(pi.hThread);
    report(log, "started PID", pi.dwProcessId);
    DWORD code = 1;
    if (WaitForSingleObject(pi.hProcess, INFINITE) == WAIT_OBJECT_0)
        GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess);
    report(log, "unexpected server exit", code);
    CloseHandle(log);
    return code ? (int)code : 1;
}
