#ifndef RUNNER_TASKBAR_PLAYBACK_H_
#define RUNNER_TASKBAR_PLAYBACK_H_

#include <windows.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <cstdint>
#include <string>
#include <vector>

enum PlaybackCommand : UINT {
  kPreviousTrack = 101,
  kTogglePlayback,
  kNextTrack,
};

class TaskbarPlayback {
 public:
  void OnButtonCreated(HWND window);
  void SetState(HWND window, const std::string& title, bool playing,
                bool previous, bool toggle, bool next);
  void SetArtwork(HWND window, int width, int height,
                  const std::vector<uint8_t>& rgba);
  void ShowThumbnail(HWND window, int max_width, int max_height) const;
  void Reset();

 private:
  void UpdateButtons(HWND window);

  Microsoft::WRL::ComPtr<ITaskbarList3> taskbar_;
  bool buttons_added_ = false;
  std::string title_;
  bool playing_ = false;
  bool previous_ = false;
  bool toggle_ = false;
  bool next_ = false;
  int width_ = 0;
  int height_ = 0;
  std::vector<uint8_t> artwork_;
};

#endif  // RUNNER_TASKBAR_PLAYBACK_H_
