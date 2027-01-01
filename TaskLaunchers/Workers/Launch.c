#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#include "Worker.h"

// Task Scheduler starts only the GUI launcher. PowerShell needs console semantics
// but must never allocate a visible window.
int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR arguments, int show) {
    wchar_t path[MAX_PATH], command[32768];
    DWORD n = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (!n || n >= MAX_PATH || !*arguments) return 2;
    wchar_t *leaf = wcsrchr(path, L'\\');
    if (!leaf || wcscpy_s(leaf + 1, MAX_PATH - (leaf + 1 - path), ENGINE)) return 2;
    if (swprintf_s(command, 32768, L"\"%ls\" %ls", path, arguments) < 0) return 2;
#ifdef SUPERVISE_TREE
    // Assign before spawning so task cancellation also closes the controller job.
    HANDLE job = CreateJobObjectW(NULL, NULL);
    if (!job) return GetLastError();
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits)) ||
        !AssignProcessToJobObject(job, GetCurrentProcess())) return GetLastError();
    // The non-inheritable handle lives until this launcher exits.
#endif
    STARTUPINFOW startup = { sizeof(startup) };
    PROCESS_INFORMATION process;
    if (!CreateProcessW(path, command, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &startup, &process))
        return GetLastError();
    CloseHandle(process.hThread);
    DWORD result = 1;
    if (WaitForSingleObject(process.hProcess, INFINITE) == WAIT_OBJECT_0)
        GetExitCodeProcess(process.hProcess, &result);
    CloseHandle(process.hProcess);
    return (int)result;
}
