#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shellapi.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attiva la console in caso di debug (utile quando si usa "flutter run")
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Imposta l'AppUserModelID per integrazione con notifiche Windows
  SetCurrentProcessExplicitAppUserModelID(L"StudioAmodeo.Gestionale.Notifiche");

  // Inizializza COM per il supporto ai plugin e alle notifiche
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Configura e avvia il progetto Flutter
  flutter::DartProject project(L"data");
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);

  if (!window.CreateAndShow(L"Studio Amodeo", origin, size)) {
    return EXIT_FAILURE;
  }

  window.SetQuitOnClose(true);

  // Loop principale messaggi Windows
  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
