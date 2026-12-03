#include <windows.h>
#include <sddl.h>
#include <string>
#include <vector>

namespace {

constexpr wchar_t kServiceName[] = L"AxisService";
constexpr wchar_t kPipeName[] = L"\\\\.\\pipe\\axis_service";

SERVICE_STATUS g_service_status{};
SERVICE_STATUS_HANDLE g_status_handle = nullptr;
HANDLE g_stop_event = nullptr;
HANDLE g_child_process = nullptr;
HANDLE g_job_object = nullptr;
DWORD g_child_pid = 0;
CRITICAL_SECTION g_proc_lock;

std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, input.data(), static_cast<int>(input.size()), nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, input.data(), static_cast<int>(input.size()), out.data(), len);
  return out;
}

void StopChildProcess() {
  EnterCriticalSection(&g_proc_lock);
  if (g_child_process != nullptr) {
    TerminateProcess(g_child_process, 0);
    WaitForSingleObject(g_child_process, 3000);
    CloseHandle(g_child_process);
    g_child_process = nullptr;
    g_child_pid = 0;
  }
  LeaveCriticalSection(&g_proc_lock);
}

bool StartChildProcess(const std::wstring& exe_path,
                       const std::wstring& data_dir,
                       const std::wstring& config_path,
                       DWORD& out_pid,
                       DWORD& out_error) {
  StopChildProcess();

  EnterCriticalSection(&g_proc_lock);
  if (g_job_object == nullptr) {
    g_job_object = CreateJobObjectW(nullptr, nullptr);
    if (g_job_object != nullptr) {
      JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli{};
      jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
      SetInformationJobObject(g_job_object, JobObjectExtendedLimitInformation, &jeli, sizeof(jeli));
    }
  }

  std::wstring cmd = L"\"" + exe_path + L"\" -d \"" + data_dir + L"\" -f \"" + config_path + L"\"";
  std::vector<wchar_t> cmd_buf(cmd.begin(), cmd.end());
  cmd_buf.push_back(L'\0');

  std::wstring log_path = data_dir + L"\\mihomo.log";
  SECURITY_ATTRIBUTES log_sa{};
  log_sa.nLength = sizeof(log_sa);
  log_sa.bInheritHandle = TRUE;
  HANDLE log_file = CreateFileW(
      log_path.c_str(),
      GENERIC_WRITE,
      FILE_SHARE_READ | FILE_SHARE_WRITE,
      &log_sa,
      CREATE_ALWAYS,
      FILE_ATTRIBUTE_NORMAL,
      nullptr);

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;
  BOOL inherit_handles = FALSE;
  if (log_file != INVALID_HANDLE_VALUE) {
    si.dwFlags |= STARTF_USESTDHANDLES;
    si.hStdOutput = log_file;
    si.hStdError = log_file;
    si.hStdInput = nullptr;
    inherit_handles = TRUE;
  }

  PROCESS_INFORMATION pi{};
  BOOL ok = CreateProcessW(
      exe_path.c_str(),
      cmd_buf.data(),
      nullptr,
      nullptr,
      inherit_handles,
      CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT,
      nullptr,
      data_dir.c_str(),
      &si,
      &pi);

  if (log_file != INVALID_HANDLE_VALUE) {
    CloseHandle(log_file);
  }

  if (!ok) {
    out_error = GetLastError();
    LeaveCriticalSection(&g_proc_lock);
    return false;
  }

  if (g_job_object != nullptr) {
    AssignProcessToJobObject(g_job_object, pi.hProcess);
  }
  CloseHandle(pi.hThread);
  g_child_process = pi.hProcess;
  g_child_pid = pi.dwProcessId;
  out_pid = g_child_pid;
  out_error = 0;
  LeaveCriticalSection(&g_proc_lock);
  return true;
}

std::string HandleCommand(const std::string& raw) {
  std::string line = raw;
  while (!line.empty() && (line.back() == '\r' || line.back() == '\n' || line.back() == '\0')) {
    line.pop_back();
  }

  if (line == "PING") {
    return "OK\n";
  }

  if (line == "STATUS") {
    EnterCriticalSection(&g_proc_lock);
    bool alive = false;
    DWORD pid = 0;
    if (g_child_process != nullptr) {
      DWORD exit_code = 0;
      if (GetExitCodeProcess(g_child_process, &exit_code) && exit_code == STILL_ACTIVE) {
        alive = true;
        pid = g_child_pid;
      } else {
        CloseHandle(g_child_process);
        g_child_process = nullptr;
        g_child_pid = 0;
      }
    }
    LeaveCriticalSection(&g_proc_lock);
    return alive ? ("RUNNING|" + std::to_string(pid) + "\n") : "STOPPED\n";
  }

  if (line == "STOP") {
    StopChildProcess();
    return "OK\n";
  }

  if (line.rfind("START|", 0) == 0) {
    size_t p1 = line.find('|', 6);
    size_t p2 = (p1 == std::string::npos) ? std::string::npos : line.find('|', p1 + 1);
    if (p1 == std::string::npos || p2 == std::string::npos) {
      return "ERR|INVALID_ARGS\n";
    }
    std::wstring exe = Utf8ToWide(line.substr(6, p1 - 6));
    std::wstring data_dir = Utf8ToWide(line.substr(p1 + 1, p2 - p1 - 1));
    std::wstring cfg = Utf8ToWide(line.substr(p2 + 1));
    if (exe.empty() || data_dir.empty() || cfg.empty()) {
      return "ERR|EMPTY_ARGS\n";
    }
    DWORD pid = 0;
    DWORD err = 0;
    if (StartChildProcess(exe, data_dir, cfg, pid, err)) {
      return "OK|" + std::to_string(pid) + "\n";
    }
    return "ERR|" + std::to_string(err) + "\n";
  }

  return "ERR|UNKNOWN_CMD\n";
}

void RunPipeServer() {
  PSECURITY_DESCRIPTOR sd = nullptr;
  // Allow LocalSystem, Builtin Admins, and Authenticated Users (so non-admin GUI can connect)
  ConvertStringSecurityDescriptorToSecurityDescriptorW(
      L"D:(A;;GA;;;SY)(A;;GA;;;BA)(A;;GRGW;;;AU)",
      SDDL_REVISION_1,
      &sd,
      nullptr);

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.lpSecurityDescriptor = sd;
  sa.bInheritHandle = FALSE;

  while (WaitForSingleObject(g_stop_event, 0) == WAIT_TIMEOUT) {
    HANDLE pipe = CreateNamedPipeW(
        kPipeName,
        PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED,
        PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE | PIPE_WAIT,
        PIPE_UNLIMITED_INSTANCES,
        4096,
        4096,
        0,
        &sa);

    if (pipe == INVALID_HANDLE_VALUE) {
      Sleep(200);
      continue;
    }

    OVERLAPPED ov{};
    ov.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    BOOL connected = ConnectNamedPipe(pipe, &ov);
    if (!connected) {
      DWORD err = GetLastError();
      if (err == ERROR_IO_PENDING) {
        HANDLE waits[2] = {g_stop_event, ov.hEvent};
        DWORD wait_res = WaitForMultipleObjects(2, waits, FALSE, INFINITE);
        if (wait_res == WAIT_OBJECT_0) {
          CancelIo(pipe);
          CloseHandle(ov.hEvent);
          CloseHandle(pipe);
          break;
        }
        DWORD dummy = 0;
        connected = GetOverlappedResult(pipe, &ov, &dummy, FALSE);
      } else if (err == ERROR_PIPE_CONNECTED) {
        connected = TRUE;
      }
    }
    CloseHandle(ov.hEvent);

    if (connected) {
      char buf[4096];
      DWORD bytes_read = 0;
      if (ReadFile(pipe, buf, sizeof(buf) - 1, &bytes_read, nullptr) && bytes_read > 0) {
        buf[bytes_read] = '\0';
        std::string resp = HandleCommand(std::string(buf, bytes_read));
        DWORD written = 0;
        WriteFile(pipe, resp.data(), static_cast<DWORD>(resp.size()), &written, nullptr);
        FlushFileBuffers(pipe);
      }
      DisconnectNamedPipe(pipe);
    }
    CloseHandle(pipe);
  }

  if (sd != nullptr) {
    LocalFree(sd);
  }
}

void ReportServiceStatus(DWORD current_state, DWORD win32_exit_code, DWORD wait_hint) {
  static DWORD check_point = 1;
  g_service_status.dwServiceType = SERVICE_WIN32_OWN_PROCESS;
  g_service_status.dwCurrentState = current_state;
  g_service_status.dwWin32ExitCode = win32_exit_code;
  g_service_status.dwWaitHint = wait_hint;
  g_service_status.dwControlsAccepted =
      (current_state == SERVICE_START_PENDING) ? 0 : (SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SHUTDOWN);
  g_service_status.dwCheckPoint =
      (current_state == SERVICE_RUNNING || current_state == SERVICE_STOPPED) ? 0 : check_point++;
  SetServiceStatus(g_status_handle, &g_service_status);
}

void WINAPI ServiceCtrlHandler(DWORD ctrl) {
  if (ctrl == SERVICE_CONTROL_STOP || ctrl == SERVICE_CONTROL_SHUTDOWN) {
    ReportServiceStatus(SERVICE_STOP_PENDING, NO_ERROR, 3000);
    if (g_stop_event != nullptr) {
      SetEvent(g_stop_event);
    }
  }
}

void WINAPI ServiceMain(DWORD, LPWSTR*) {
  g_status_handle = RegisterServiceCtrlHandlerW(kServiceName, ServiceCtrlHandler);
  if (g_status_handle == nullptr) return;

  InitializeCriticalSection(&g_proc_lock);
  ReportServiceStatus(SERVICE_START_PENDING, NO_ERROR, 3000);

  g_stop_event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (g_stop_event == nullptr) {
    ReportServiceStatus(SERVICE_STOPPED, GetLastError(), 0);
    DeleteCriticalSection(&g_proc_lock);
    return;
  }

  ReportServiceStatus(SERVICE_RUNNING, NO_ERROR, 0);
  RunPipeServer();

  StopChildProcess();
  if (g_job_object != nullptr) {
    CloseHandle(g_job_object);
    g_job_object = nullptr;
  }
  CloseHandle(g_stop_event);
  g_stop_event = nullptr;
  DeleteCriticalSection(&g_proc_lock);
  ReportServiceStatus(SERVICE_STOPPED, NO_ERROR, 0);
}

}  // namespace

int wmain(int, wchar_t**) {
  SERVICE_TABLE_ENTRYW table[] = {
      {const_cast<LPWSTR>(kServiceName), ServiceMain},
      {nullptr, nullptr},
  };
  if (!StartServiceCtrlDispatcherW(table)) {
    return static_cast<int>(GetLastError());
  }
  return 0;
}
