#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <wchar.h>
#include "Worker.h"

#ifdef PYTHON_HOST
#include <Python.h>
static int run(int argc, wchar_t **argv) {
    if (argc < 2 || wcscmp(argv[1], L"-I")) return 2;
    if (!LoadLibraryExW(L"C:\\Program Files\\Python313\\python313.dll", NULL,
                        LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32)) return 3;
    PyPreConfig pre;
    PyPreConfig_InitIsolatedConfig(&pre);
    pre.parse_argv = 1;
    pre.utf8_mode = -1;
    PyStatus early = Py_PreInitializeFromArgs(&pre, argc, argv);
    if (PyStatus_Exception(early)) return 4;
    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.parse_argv = 1;
    argv[0] = PYTHON_HOST;
    PyStatus status = PyConfig_SetString(&config, &config.executable, argv[0]);
    if (!PyStatus_Exception(status)) status = PyConfig_SetArgv(&config, argc, argv);
    if (!PyStatus_Exception(status)) status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) return PyStatus_IsExit(status) ? status.exitcode : 4;
    return Py_RunMain();
}
#else
#define PSROOT L"C:\\Program Files\\PowerShell\\7\\"
typedef int (__cdecl *HostMain)(int, const wchar_t **, const wchar_t *, const wchar_t *, const wchar_t *);
static int run(int argc, wchar_t **argv) {
    HMODULE runtime = LoadLibraryExW(PSROOT L"hostfxr.dll", NULL,
                         LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!runtime) return 3;
    HostMain start = (HostMain)GetProcAddress(runtime, "hostfxr_main_startupinfo");
    if (!start) return 4;
    argv[0] = PSROOT L"pwsh.exe";
    return start(argc, (const wchar_t **)argv, argv[0], PSROOT, PSROOT L"pwsh.dll");
}
#endif

#ifdef PYTHON_HOST
int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR command, int show)
#else
int main(void)
#endif
{
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv || argc < 2) return 2;
    int result = run(argc, argv);
    LocalFree(argv);
    return result;
}
