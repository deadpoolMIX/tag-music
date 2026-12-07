#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "taskbar_playback.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void RegisterWindowControls();
  void RegisterTrayControls();
  void SendPlaybackCommand(UINT command);
  void ShowTrayMenu(HWND window);
  void RestoreFromTray(HWND window);

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_controls_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      tray_controls_;
  TaskbarPlayback taskbar_playback_;
  UINT taskbar_created_ = 0;
  UINT taskbar_button_created_ = 0;
  bool tray_icon_added_ = false;
  bool maximized_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
