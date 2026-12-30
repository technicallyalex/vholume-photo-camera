#include <windows.h>
#include <string>
#include <string_view>

// The Lua entry point takes no stack arguments. This keeps the launcher
// independent of the Lua build embedded in UE4SS.
extern "C" IMAGE_DOS_HEADER __ImageBase;

namespace {
bool encoded(std::wstring_view value) {
    return !value.empty() && value.size() % 4 == 0 &&
        value.find_first_not_of(L"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=") ==
        std::wstring_view::npos;
}

bool launch() {
    wchar_t path[32768];
    auto length = GetModuleFileNameW(reinterpret_cast<HMODULE>(&__ImageBase), path, ARRAYSIZE(path));
    if (!length || length >= ARRAYSIZE(path)) return false;
    std::wstring directory(path, length);
    directory.resize(directory.find_last_of(L'\\') + 1);
    const auto request = directory + L"PhotoFolder.request";
    HANDLE file = CreateFileW(request.c_str(), GENERIC_READ, 0, nullptr, OPEN_EXISTING,
                              FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    char data[32768];
    DWORD count = 0;
    bool read = ReadFile(file, data, sizeof(data), &count, nullptr);
    CloseHandle(file);
    if (!read || !count || count >= sizeof(data)) return false;
    std::wstring input(data, data + count);
    auto first = input.find(L'\n');
    if (first == input.npos) return false;
    auto action = input.substr(0, first);
    auto second = input.find(L'\n', first + 1);
    auto initial = input.substr(first + 1, second - first - 1);
    if (!encoded(initial)) return false;
    const bool prepare = action == L"Prepare";
    if (!prepare && action != L"Choose" && action != L"List" && action != L"Open") return false;
    if (prepare != (second == input.npos)) return false;

    wchar_t system[MAX_PATH];
    length = GetSystemDirectoryW(system, ARRAYSIZE(system));
    if (!length || length >= ARRAYSIZE(system)) return false;
    const auto exe = std::wstring(system) + L"\\WindowsPowerShell\\v1.0\\powershell.exe";
    std::wstring command = L"\"" + exe + L"\" -NoLogo -NoProfile -STA -WindowStyle Hidden "
        L"-ExecutionPolicy Bypass -File \"" + directory + L"Photo-Folder.ps1\" -Action " +
        action + L" -InitialPathBase64 " + initial;
    if (!prepare) {
        auto result = input.substr(second + 1);
        if (!encoded(result)) return false;
        command += L" -ResultPathBase64 " + result;
    }
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW,
                        nullptr, nullptr, &startup, &process)) return false;
    CloseHandle(process.hThread);
    if (prepare) {
        DWORD exitCode = 1;
        WaitForSingleObject(process.hProcess, 10000);
        GetExitCodeProcess(process.hProcess, &exitCode);
        CloseHandle(process.hProcess);
        if (exitCode != 0) return false;
    } else {
        CloseHandle(process.hProcess);
    }
    return DeleteFileW(request.c_str()) != 0;
}
}

extern "C" __declspec(dllexport) int luaopen_PhotoFolder(void*) noexcept {
    try { launch(); } catch (...) { /* Leave the request for Lua to report failure. */ }
    return 0;
}
