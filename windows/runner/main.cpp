#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shobjidl_core.h>
#include <dispatcherqueue.h>

#pragma comment(lib, "CoreMessaging.lib")

#include "flutter_window.h"
#include "utils.h"


int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ LPWSTR command_line, _In_ int show_command) {
  
  // Imposta l'AUMID per le notifiche (fondamentale per win_toast)
  SetCurrentProcessExplicitAppUserModelID(L"StudioAmodeo.Gestionale.Notifiche");

  // Inizializza la DispatcherQueue per Flutter
  DispatcherQueueOptions options{ sizeof(DispatcherQueueOptions), DQTYPE_THREAD_CURRENT, DQTAT_COM_ASTA };
  ABI::Windows::System::IDispatcherQueueController* controller = nullptr;
  CreateDispatcherQueueController(options, &controller);

  flutter::DartProject project(L"data");
  std::vector<std::string> arguments;
  project.set_dart_entrypoint_arguments(std::move(arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);

  if (!window.Create(L"Studio Amodeo", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  return EXIT_SUCCESS;
}