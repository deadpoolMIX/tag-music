#include "taskbar_playback.h"

#include <dwmapi.h>
#include <strsafe.h>

#include <algorithm>
#include <array>
#include <cmath>

namespace {
enum class Glyph { kPrevious, kPlay, kPause, kNext };

HBITMAP MakeBitmap(int width, int height, uint32_t** pixels) {
  BITMAPINFO bitmap = {};
  bitmap.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bitmap.bmiHeader.biWidth = width;
  bitmap.bmiHeader.biHeight = -height;
  bitmap.bmiHeader.biPlanes = 1;
  bitmap.bmiHeader.biBitCount = 32;
  bitmap.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  const HBITMAP handle = CreateDIBSection(nullptr, &bitmap, DIB_RGB_COLORS,
                                          &bits, nullptr, 0);
  *pixels = static_cast<uint32_t*>(bits);
  return handle;
}

bool Contains(Glyph glyph, double x, double y) {
  if (glyph == Glyph::kPause) {
    return y >= 3 && y <= 13 &&
           ((x >= 4 && x <= 7) || (x >= 9 && x <= 12));
  }
  if (glyph == Glyph::kPlay) {
    return x >= 5 && std::abs(y - 8) <= (13 - x) * .7;
  }
  if (glyph == Glyph::kNext) x = 16 - x;
  return (x >= 3 && x <= 5 && y >= 3 && y <= 13) ||
         (x <= 13 && std::abs(y - 8) <= (x - 6) * .7);
}

HICON TransportIcon(HWND window, Glyph glyph) {
  const UINT dpi = GetDpiForWindow(window);
  const int width = GetSystemMetricsForDpi(SM_CXICON, dpi);
  const int height = GetSystemMetricsForDpi(SM_CYICON, dpi);
  uint32_t* pixels = nullptr;
  const HBITMAP color = MakeBitmap(width, height, &pixels);
  if (!color) return nullptr;

  HIGHCONTRASTW contrast = {};
  contrast.cbSize = sizeof(contrast);
  const COLORREF ink =
      SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0) &&
              (contrast.dwFlags & HCF_HIGHCONTRASTON)
          ? GetSysColor(COLOR_BTNTEXT)
          : RGB(121, 129, 142);
  const uint32_t argb = 0xff000000u | (uint32_t{GetRValue(ink)} << 16) |
                        (uint32_t{GetGValue(ink)} << 8) | GetBValue(ink);
  const int mask_stride = (width + 15) / 16;
  std::vector<uint16_t> mask_bits(static_cast<size_t>(mask_stride) * height);
  for (int y = 0; y < height; ++y) {
    for (int x = 0; x < width; ++x) {
      pixels[y * width + x] =
          Contains(glyph, (x + .5) * 16 / width, (y + .5) * 16 / height)
              ? argb
              : 0;
    }
  }
  const HBITMAP mask = CreateBitmap(width, height, 1, 1, mask_bits.data());
  ICONINFO info = {};
  info.fIcon = TRUE;
  info.hbmMask = mask;
  info.hbmColor = color;
  const HICON icon = mask ? CreateIconIndirect(&info) : nullptr;
  if (mask) DeleteObject(mask);
  DeleteObject(color);
  return icon;
}

THUMBBUTTON Button(HWND window, PlaybackCommand command, Glyph glyph,
                   const wchar_t* label, bool enabled) {
  THUMBBUTTON button = {};
  button.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  button.iId = command;
  button.hIcon = TransportIcon(window, glyph);
  button.dwFlags = enabled ? THBF_ENABLED : THBF_DISABLED;
  StringCchCopyW(button.szTip, ARRAYSIZE(button.szTip), label);
  return button;
}

std::wstring WindowTitle(const std::string& title) {
  if (title.empty()) return L"Tag Music";
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                        title.c_str(), -1, nullptr, 0);
  if (length <= 1) return L"Tag Music";
  std::wstring text(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, title.c_str(), -1,
                      text.data(), length);
  text.resize(static_cast<size_t>(length - 1));
  return text + L" - Tag Music";
}
}  // namespace

void TaskbarPlayback::OnButtonCreated(HWND window) {
  Reset();
  if (FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(taskbar_.GetAddressOf()))) ||
      FAILED(taskbar_->HrInit())) {
    Reset();
    return;
  }
  UpdateButtons(window);
}

void TaskbarPlayback::SetState(HWND window, const std::string& title,
                               bool playing, bool previous, bool toggle,
                               bool next) {
  if (title_ != title) {
    title_ = title;
    SetWindowTextW(window, WindowTitle(title).c_str());
  }
  if (playing_ == playing && previous_ == previous && toggle_ == toggle &&
      next_ == next) {
    return;
  }
  playing_ = playing;
  previous_ = previous;
  toggle_ = toggle;
  next_ = next;
  UpdateButtons(window);
}

void TaskbarPlayback::UpdateButtons(HWND window) {
  if (!taskbar_) return;
  std::array buttons = {
      Button(window, kPreviousTrack, Glyph::kPrevious, L"上一首", previous_),
      Button(window, kTogglePlayback, playing_ ? Glyph::kPause : Glyph::kPlay,
             playing_ ? L"暂停" : L"播放", toggle_),
      Button(window, kNextTrack, Glyph::kNext, L"下一首", next_),
  };
  const UINT count = static_cast<UINT>(buttons.size());
  if (!buttons_added_) {
    buttons_added_ =
        SUCCEEDED(taskbar_->ThumbBarAddButtons(window, count, buttons.data()));
    // If the shell kept the toolbar, refresh the existing buttons instead.
    if (!buttons_added_) {
      buttons_added_ = SUCCEEDED(
          taskbar_->ThumbBarUpdateButtons(window, count, buttons.data()));
    }
  } else {
    taskbar_->ThumbBarUpdateButtons(window, count, buttons.data());
  }
  for (const auto& button : buttons) {
    if (button.hIcon) DestroyIcon(button.hIcon);
  }
}

void TaskbarPlayback::SetArtwork(HWND window, int width, int height,
                                 const std::vector<uint8_t>& rgba) {
  const BOOL had_artwork = !artwork_.empty();
  if (width > 0 && height > 0 && width <= 256 && height <= 256 &&
      rgba.size() == static_cast<size_t>(width) * height * 4) {
    width_ = width;
    height_ = height;
    artwork_ = rgba;
  } else {
    artwork_.clear();
  }
  const BOOL has_artwork = !artwork_.empty();
  if (had_artwork != has_artwork) {
    DwmSetWindowAttribute(window, DWMWA_HAS_ICONIC_BITMAP, &has_artwork,
                          sizeof(has_artwork));
    DwmSetWindowAttribute(window, DWMWA_FORCE_ICONIC_REPRESENTATION,
                          &has_artwork, sizeof(has_artwork));
  }
  if (has_artwork || had_artwork) DwmInvalidateIconicBitmaps(window);
}

void TaskbarPlayback::ShowThumbnail(HWND window, int max_width,
                                    int max_height) const {
  if (artwork_.empty()) return;
  const int size = std::min({max_width, max_height, 512});
  if (size <= 0) return;
  uint32_t* pixels = nullptr;
  const HBITMAP thumbnail = MakeBitmap(size, size, &pixels);
  if (!thumbnail) return;

  const int crop = std::min(width_, height_);
  const int left = (width_ - crop) / 2;
  const int top = (height_ - crop) / 2;
  for (int y = 0; y < size; ++y) {
    const int source_row = (top + y * crop / size) * width_;
    for (int x = 0; x < size; ++x) {
      const auto* rgba = &artwork_[(source_row + left + x * crop / size) * 4];
      pixels[y * size + x] = 0xff000000u | (uint32_t{rgba[0]} << 16) |
                             (uint32_t{rgba[1]} << 8) | rgba[2];
    }
  }
  DwmSetIconicThumbnail(window, thumbnail, 0);
  DeleteObject(thumbnail);
}

void TaskbarPlayback::Reset() {
  taskbar_.Reset();
  buttons_added_ = false;
}
