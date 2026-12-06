// Purpose: Extracts the protected Tray add-on payload and starts its graphical installer.
// Approach: Writes embedded resources to a secured temporary directory, launches PowerShell, and cleans up.
#include <Windows.h>
#include <ShlObj.h>
#include <shellapi.h>
#include <sddl.h>

#include <filesystem>
#include <fstream>
#include <initializer_list>
#include <string>
#include <system_error>
#include <vector>

#include "PowerShellHostSelector.h"
#include "resource.h"

namespace
{
    struct PayloadFile
    {
        int resourceId;
        const wchar_t* relativePath;
        bool addUtf8Bom;
    };

    std::wstring GetLastErrorMessage(DWORD error)
    {
        wchar_t* message = nullptr;
        const DWORD length = FormatMessageW(
            FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
                FORMAT_MESSAGE_IGNORE_INSERTS,
            nullptr, error, 0, reinterpret_cast<wchar_t*>(&message), 0, nullptr);
        std::wstring result = length && message ? message : L"Unknown error";
        if (message)
            LocalFree(message);
        return result;
    }

    std::filesystem::path CreateTemporaryDirectory()
    {
        wchar_t* programData = nullptr;
        const HRESULT folderResult = SHGetKnownFolderPath(
            FOLDERID_ProgramData, KF_FLAG_DEFAULT, nullptr, &programData);
        if (FAILED(folderResult))
            throw std::system_error(folderResult, std::system_category());
        const std::filesystem::path programDataPath(programData);
        CoTaskMemFree(programData);

        GUID identifier = {};
        if (FAILED(CoCreateGuid(&identifier)))
            throw std::runtime_error("A secure temporary directory name could not be created.");
        wchar_t identifierText[40] = {};
        if (StringFromGUID2(identifier, identifierText, ARRAYSIZE(identifierText)) == 0)
            throw std::runtime_error("A secure temporary directory name could not be formatted.");

        PSECURITY_DESCRIPTOR descriptor = nullptr;
        if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
            L"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)", SDDL_REVISION_1, &descriptor, nullptr))
        {
            throw std::system_error(GetLastError(), std::system_category());
        }
        SECURITY_ATTRIBUTES security = {};
        security.nLength = sizeof(security);
        security.lpSecurityDescriptor = descriptor;
        const std::filesystem::path directory =
            programDataPath / (L"xucRun-Tray-Installer-" + std::wstring(identifierText));
        const BOOL created = CreateDirectoryW(directory.c_str(), &security);
        const DWORD createError = created ? ERROR_SUCCESS : GetLastError();
        LocalFree(descriptor);
        if (!created)
            throw std::system_error(createError, std::system_category());
        return directory;
    }

    void ExtractResource(const std::filesystem::path& root, const PayloadFile& payload)
    {
        HRSRC resource = FindResourceW(
            nullptr, MAKEINTRESOURCEW(payload.resourceId), RT_RCDATA);
        if (!resource)
            throw std::system_error(GetLastError(), std::system_category());
        HGLOBAL loaded = LoadResource(nullptr, resource);
        const DWORD size = SizeofResource(nullptr, resource);
        const auto* data = static_cast<const unsigned char*>(LockResource(loaded));
        if (!loaded || !data || size == 0)
            throw std::runtime_error("An embedded Tray installer resource is unavailable.");

        const std::filesystem::path destination = root / payload.relativePath;
        std::filesystem::create_directories(destination.parent_path());
        std::ofstream output(destination, std::ios::binary | std::ios::trunc);
        if (!output)
            throw std::runtime_error("An extracted Tray installer file could not be created.");
        if (payload.addUtf8Bom &&
            !(size >= 3 && data[0] == 0xef && data[1] == 0xbb && data[2] == 0xbf))
        {
            constexpr unsigned char bom[] = { 0xef, 0xbb, 0xbf };
            output.write(reinterpret_cast<const char*>(bom), sizeof(bom));
        }
        output.write(reinterpret_cast<const char*>(data), size);
        if (!output)
            throw std::runtime_error("An embedded Tray installer file could not be extracted.");
    }

    DWORD RunInstaller(
        const std::filesystem::path& packageDirectory,
        const std::filesystem::path& installerPath,
        const std::filesystem::path& diagnosticLogPath,
        bool silent)
    {
        const std::filesystem::path powershell =
            xucrun::powershell_host::Select(L"xucRun Tray Installer", !silent);
        if (powershell.empty())
            return ERROR_INSTALL_USEREXIT;
        const std::filesystem::path script = packageDirectory / L"Installer-Gui.ps1";
        std::vector<std::wstring> arguments = {
            L"-PackageDirectory", packageDirectory.wstring(),
            L"-InstallerPath", installerPath.wstring(),
            L"-DiagnosticLogPath", diagnosticLogPath.wstring(),
            L"-PowerShellPath", powershell.wstring()
        };
        if (silent)
            arguments.emplace_back(L"-Silent");
        return xucrun::powershell_host::RunScript(
            powershell, script, arguments, packageDirectory);
    }

    std::filesystem::path GetDiagnosticLogPath()
    {
        const DWORD requiredLength = GetTempPathW(0, nullptr);
        if (requiredLength == 0)
            throw std::system_error(GetLastError(), std::system_category());
        std::vector<wchar_t> buffer(requiredLength);
        const DWORD length = GetTempPathW(
            static_cast<DWORD>(buffer.size()), buffer.data());
        if (length == 0 || length >= buffer.size())
            throw std::system_error(GetLastError(), std::system_category());
        return std::filesystem::path(buffer.data()) /
            L"xucRun-Tray-Installer.log";
    }

    std::wstring RemoveTemporaryDirectory(const std::filesystem::path& directory)
    {
        std::error_code error;
        std::filesystem::remove_all(directory, error);
        return error ? GetLastErrorMessage(static_cast<DWORD>(error.value())) : L"";
    }

    bool IsHelpArgument(const wchar_t* argument)
    {
        for (const wchar_t* name : { L"/?", L"/help", L"-?", L"-h", L"--help" })
        {
            if (_wcsicmp(argument, name) == 0)
                return true;
        }
        return false;
    }

    void ShowHelp()
    {
        xucrun::powershell_host::ShowInformation(
            L"xucRun Tray Installer",
            {
                L"Aufrufparameter des xucRun-Tray-Installers",
                L"Ohne Parameter\n"
                L"Startet die grafische Installation.\n\n"
                L"/silent\n"
                L"Installiert oder aktualisiert xucRun Tray ohne Fenster und richtet "
                L"den Autostart für den Benutzer der aktiven Windows-Sitzung ein. "
                L"Lässt sich kein geeigneter Benutzer dieser Sitzung bestimmen, wird "
                L"xucRun Tray ohne Autostart installiert. Der Aufruf bestätigt die "
                L"mitgelieferten Lizenzbedingungen und Sicherheitsinformationen.\n\n"
                L"/?, /help, -?, -h oder --help\n"
                L"Zeigt diese Hilfe an.\n\n"
                L"Deinstallation\n"
                L"xucRun Tray wird über seinen eigenen Eintrag unter „Installierte "
                L"Apps“ in Windows deinstalliert. Der Installer hat dafür keinen "
                L"Parameter.\n\n"
                L"Exitcode 0 bedeutet Erfolg. Jeder andere Wert bedeutet einen "
                L"Fehler oder Abbruch."
            },
            {
                L"Parameters of the xucRun Tray installer",
                L"No parameter\n"
                L"Starts the graphical installation.\n\n"
                L"/silent\n"
                L"Installs or updates xucRun Tray without windows and configures "
                L"autostart for the user of the active Windows session. If no "
                L"eligible user of that session can be determined, xucRun Tray is "
                L"installed without autostart. "
                L"Using this parameter acknowledges the bundled license terms and "
                L"security information.\n\n"
                L"/?, /help, -?, -h, or --help\n"
                L"Shows this help.\n\n"
                L"Uninstalling\n"
                L"xucRun Tray is uninstalled through its own entry under \"Installed "
                L"apps\" in Windows. The installer has no parameter for this.\n\n"
                L"Exit code 0 means success. Any other value means a failure or "
                L"cancellation."
            });
    }
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR commandLine, int)
{
    // /DEPENDENTLOADFLAG covers the import table; this covers later run-time loads.
    if (!SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32))
        return ERROR_INSTALL_FAILURE;
    std::filesystem::path temporaryDirectory;
    bool silent = false;
    try
    {
        if (commandLine && *commandLine)
        {
            int argumentCount = 0;
            wchar_t** arguments =
                CommandLineToArgvW(GetCommandLineW(), &argumentCount);
            if (!arguments)
                throw std::system_error(GetLastError(), std::system_category());
            const bool oneArgument = argumentCount == 2;
            const bool help = oneArgument && IsHelpArgument(arguments[1]);
            silent = oneArgument && _wcsicmp(arguments[1], L"/silent") == 0;
            LocalFree(arguments);
            if (help)
            {
                ShowHelp();
                return ERROR_SUCCESS;
            }
            if (!silent)
                return ERROR_INVALID_PARAMETER;
        }

        wchar_t installerPath[32768] = {};
        const DWORD length = GetModuleFileNameW(
            nullptr, installerPath, ARRAYSIZE(installerPath));
        if (length == 0 || length >= ARRAYSIZE(installerPath))
            throw std::system_error(GetLastError(), std::system_category());

        temporaryDirectory = CreateTemporaryDirectory();
        const PayloadFile files[] = {
            { IDR_GUI_SCRIPT, L"Installer-Gui.ps1", true },
            { IDR_MACHINE_INSTALLER, L"Install-xucRunTray.ps1", false },
            { IDR_SIGN_PACKAGE, L"Sign-xucRunTrayPackage.ps1", false },
            { IDR_MANIFEST, L"TrayPackage.json", false },
            { IDR_TRAY, L"xucRunTray.exe", false },
            { IDR_TRAY_LANGUAGE_DE, L"Languages\\xucRunTray.de-DE.dll", false },
            { IDR_TRAY_LANGUAGE_EN, L"Languages\\xucRunTray.en-US.dll", false },
            { IDR_LICENSE, L"LICENSE", false },
            { IDR_NOTICE, L"NOTICE", false }
        };
        for (const PayloadFile& file : files)
            ExtractResource(temporaryDirectory, file);

        const std::filesystem::path diagnosticLogPath = GetDiagnosticLogPath();
        std::error_code logCleanupError;
        std::filesystem::remove(diagnosticLogPath, logCleanupError);
        const DWORD exitCode = RunInstaller(
            temporaryDirectory, installerPath, diagnosticLogPath, silent);
        if (!silent && exitCode != ERROR_SUCCESS &&
            exitCode != ERROR_INSTALL_USEREXIT)
        {
            const std::wstring message =
                L"xucRun Tray Installer ended unexpectedly.\n\nExit code: " +
                std::to_wstring(exitCode) + L"\nDiagnostic log:\n" +
                diagnosticLogPath.native();
            MessageBoxW(nullptr, message.c_str(), L"xucRun Tray Installer",
                MB_OK | MB_ICONERROR);
        }
        const std::wstring cleanupWarning = RemoveTemporaryDirectory(temporaryDirectory);
        if (!cleanupWarning.empty())
        {
            if (silent)
                return ERROR_INSTALL_FAILURE;
            MessageBoxW(nullptr, cleanupWarning.c_str(), L"xucRun Tray Installer",
                MB_OK | MB_ICONWARNING);
        }
        return static_cast<int>(exitCode);
    }
    catch (const std::exception& exception)
    {
        std::wstring message = L"xucRun Tray Installer could not start.\n\n";
        for (const char* character = exception.what(); *character; ++character)
            message.push_back(static_cast<unsigned char>(*character));
        const std::wstring cleanupWarning = RemoveTemporaryDirectory(temporaryDirectory);
        if (!cleanupWarning.empty())
            message += L"\n\n" + cleanupWarning;
        if (!silent)
        {
            MessageBoxW(nullptr, message.c_str(), L"xucRun Tray Installer",
                MB_OK | MB_ICONERROR);
        }
        return ERROR_INSTALL_FAILURE;
    }
}
