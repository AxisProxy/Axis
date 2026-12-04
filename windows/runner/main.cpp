#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shellapi.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kAxisServiceName[] = L"AxisService";

void StopAndDeleteExistingService(SC_HANDLE scm) {
  SC_HANDLE svc = ::OpenServiceW(scm, kAxisServiceName,
                                 SERVICE_STOP | SERVICE_QUERY_STATUS | DELETE);
  if (svc == nullptr) return;

  SERVICE_STATUS status{};
  ::ControlService(svc, SERVICE_CONTROL_STOP, &status);
  for (int i = 0; i < 15; ++i) {
    if (!::QueryServiceStatus(svc, &status) ||
        status.dwCurrentState == SERVICE_STOPPED) {
      break;
    }
    ::Sleep(150);
  }
  ::DeleteService(svc);
  ::CloseServiceHandle(svc);
  ::Sleep(250);
}

int InstallAxisService(const wchar_t* src_path, const wchar_t* dst_path) {
  SC_HANDLE scm = ::OpenSCManagerW(nullptr, nullptr, SC_MANAGER_ALL_ACCESS);
  if (scm == nullptr) return 1;

  StopAndDeleteExistingService(scm);

  BOOL copied = FALSE;
  for (int i = 0; i < 6; ++i) {
    if (::CopyFileW(src_path, dst_path, FALSE)) {
      copied = TRUE;
      break;
    }
    ::Sleep(200);
  }
  if (!copied) {
    ::CloseServiceHandle(scm);
    return 1;
  }

  std::wstring bin_path = std::wstring(L"\"") + dst_path + L"\"";
  SC_HANDLE svc = ::CreateServiceW(
      scm, kAxisServiceName, L"Axis Core Service", SERVICE_ALL_ACCESS,
      SERVICE_WIN32_OWN_PROCESS, SERVICE_AUTO_START, SERVICE_ERROR_NORMAL,
      bin_path.c_str(), nullptr, nullptr, nullptr, nullptr, nullptr);
  if (svc == nullptr) {
    ::CloseServiceHandle(scm);
    return 1;
  }

  wchar_t desc[] =
      L"Manages Mihomo core for Axis TUN mode without UAC prompts.";
  SERVICE_DESCRIPTIONW sd{desc};
  ::ChangeServiceConfig2W(svc, SERVICE_CONFIG_DESCRIPTION, &sd);

  BOOL started = ::StartServiceW(svc, 0, nullptr);
  DWORD err = ::GetLastError();
  ::CloseServiceHandle(svc);
  ::CloseServiceHandle(scm);
  return (started || err == ERROR_SERVICE_ALREADY_RUNNING) ? 0 : 1;
}

int UninstallAxisService(const wchar_t* dst_path) {
  SC_HANDLE scm = ::OpenSCManagerW(nullptr, nullptr, SC_MANAGER_ALL_ACCESS);
  if (scm != nullptr) {
    StopAndDeleteExistingService(scm);
    ::CloseServiceHandle(scm);
  }
  if (dst_path != nullptr && dst_path[0] != L'\0') {
    for (int i = 0; i < 5; ++i) {
      if (::DeleteFileW(dst_path) ||
          ::GetLastError() == ERROR_FILE_NOT_FOUND) {
        break;
      }
      ::Sleep(200);
    }
  }
  return 0;
}

bool TryHandleServiceCli(int& out_exit_code) {
  int argc = 0;
  LPWSTR* argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) return false;

  bool handled = false;
  if (argc >= 4 && ::wcscmp(argv[1], L"--install-service") == 0) {
    out_exit_code = InstallAxisService(argv[2], argv[3]);
    handled = true;
  } else if (argc >= 3 && ::wcscmp(argv[1], L"--uninstall-service") == 0) {
    out_exit_code = UninstallAxisService(argv[2]);
    handled = true;
  }
  ::LocalFree(argv);
  return handled;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  int cli_exit = 0;
  if (TryHandleServiceCli(cli_exit)) {
    return cli_exit;
  }

  HANDLE single_instance_mutex =
      ::CreateMutexW(nullptr, FALSE, L"Local\\AxisSingleInstanceMutex");
  if (single_instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Axis");
    if (existing == nullptr) {
      existing = ::FindWindowW(nullptr, L"Axis");
    }
    if (existing != nullptr) {
      ::ShowWindow(existing, ::IsIconic(existing) ? SW_RESTORE : SW_SHOW);
      ::SetForegroundWindow(existing);
    }
    ::CloseHandle(single_instance_mutex);
    return EXIT_SUCCESS;
  }

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Axis", origin, size)) {
    if (single_instance_mutex != nullptr) {
      ::CloseHandle(single_instance_mutex);
    }
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(false);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (single_instance_mutex != nullptr) {
    ::CloseHandle(single_instance_mutex);
  }
  return EXIT_SUCCESS;
}
