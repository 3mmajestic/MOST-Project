#pragma once

#include <cstdint>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shellapi.h>
#include <string>
#include "resource.h"
#include "most_clipboard.h"

// Owned by the one Windows runner window. All operations run on its UI thread.
namespace most_shell {
constexpr UINT kTray = WM_APP + 0x4D;
constexpr UINT kIconId = 1;
inline const UINT kTaskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
inline bool installed = false;
inline bool hide_on_close = false;
inline bool notices = false;
inline bool polish = false;

inline NOTIFYICONDATAW Data(HWND hwnd) {
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = hwnd;
  icon.uID = kIconId;
  return icon;
}

inline void Reveal(HWND hwnd) {
  ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(hwnd);
}

inline void Remove(HWND hwnd) {
  if (installed) {
    auto icon = Data(hwnd);
    Shell_NotifyIconW(NIM_DELETE, &icon);
    installed = false;
  }
}

inline bool Ensure(HWND hwnd) {
  auto icon = Data(hwnd);
  icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  icon.uCallbackMessage = kTray;
  icon.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(icon.szTip, L"Flit");
  if (installed && Shell_NotifyIconW(NIM_MODIFY, &icon)) return true;
  installed = icon.hIcon != nullptr && Shell_NotifyIconW(NIM_ADD, &icon) != FALSE;
  return installed;
}

inline bool Configure(HWND hwnd, int32_t flags) {
  const bool hide = (flags & 1) != 0;
  const bool notify = (flags & 2) != 0;
  polish = (flags & 4) != 0;
  if ((hide || notify) && !Ensure(hwnd)) {
    hide_on_close = notices = false;
    if (!IsWindowVisible(hwnd)) Reveal(hwnd);
    return false;
  }
  hide_on_close = hide;
  notices = notify;
  if (!hide && !notify) Remove(hwnd);
  return true;
}

inline bool Notify(HWND hwnd, const std::string& kind) {
  if (!notices || !installed) return false;
  // Do not expose filenames, addresses, device names or verification codes.
  if (kind != "test" && GetForegroundWindow() == hwnd && !IsIconic(hwnd)) return true;
  auto icon = Data(hwnd);
  icon.uFlags = NIF_INFO | NIF_REALTIME;
  icon.dwInfoFlags = NIIF_INFO | NIIF_NOSOUND;
  wcscpy_s(icon.szInfoTitle, L"Flit");
  const wchar_t* body = nullptr;
  if (kind == "verify") {
    body = polish ? L"Por\u00f3wnaj kod na obu urz\u0105dzeniach." : L"Compare the code on both devices.";
  } else if (kind == "offer") {
    body = polish ? L"Nowy plik czeka na Twoj\u0105 decyzj\u0119." : L"A file is waiting for your approval.";
  } else if (kind == "saved") {
    body = polish ? L"Zapisano odebrany plik." : L"Received file saved.";
  } else if (kind == "delivered") {
    body = polish ? L"Wys\u0142ane do wszystkich wybranych urz\u0105dze\u0144."
                  : L"Sent to all the devices you chose.";
  } else if (kind == "undelivered") {
    body = polish ? L"Nie wsz\u0119dzie si\u0119 uda\u0142o. Otw\u00f3rz Flit, aby ponowi\u0107."
                  : L"Not sent everywhere. Open Flit to try the rest again.";
  } else if (kind == "sent") {
    body = polish ? L"Odbiorca potwierdzi\u0142 zapis." : L"The recipient confirmed the save.";
  } else if (kind == "stopped") {
    body = polish ? L"Przesy\u0142anie zatrzymane. Sprawd\u017a Flit." : L"Transfer stopped. Check Flit.";
  } else if (kind == "text") {
    body = polish ? L"Otrzymano tekst. Otw\u00f3rz Flit, aby go zobaczy\u0107." : L"A text arrived. Open Flit to see it.";
  } else if (kind == "test") {
    body = polish ? L"Powiadomienia Flit s\u0105 w\u0142\u0105czone." : L"Flit notifications are enabled.";
  }
  if (!body) return false;
  wcscpy_s(icon.szInfo, body);
  return Shell_NotifyIconW(NIM_MODIFY, &icon) != FALSE;
}

inline void Bind(HWND hwnd, flutter::BinaryMessenger* messenger) {
  using Value = flutter::EncodableValue;
  flutter::MethodChannel<Value> channel(
      messenger, "pl.majestic.most/desktop", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([hwnd](const auto& call, auto result) {
    const auto* arg = call.arguments();
    if (call.method_name() == "clipboard") {
      // Only the explicit paste action invokes this method.
      Value answer;
      try {
        auto paste = most_clipboard::Read(hwnd);
        flutter::EncodableMap map;
        if (!paste.paths.empty()) {
          flutter::EncodableList paths;
          for (auto& path : paste.paths) paths.emplace_back(std::move(path));
          map.emplace(Value("paths"), Value(std::move(paths)));
        } else if (!paste.image.empty()) {
          map.emplace(Value("image"), Value(std::move(paste.image)));
        }
        if (!map.empty()) answer = Value(std::move(map));
      } catch (most_clipboard::Failure reason) {
        using Failure = most_clipboard::Failure;
        result->Error(reason == Failure::too_many ? "too-many" :
                      reason == Failure::too_large ? "too-large" : "busy");
        return;
      } catch (const std::bad_alloc&) {
        result->Error("busy");
        return;
      }
      result->Success(answer);
    } else if (call.method_name() == "configure" && arg) {
      const auto* flags = std::get_if<int32_t>(arg);
      result->Success(Value(flags != nullptr && Configure(hwnd, *flags)));
    } else if (call.method_name() == "notice" && arg) {
      const auto* kind = std::get_if<std::string>(arg);
      result->Success(Value(kind != nullptr && Notify(hwnd, *kind)));
    } else {
      result->NotImplemented();
    }
  });
}

inline void Menu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (!menu) {
    Reveal(hwnd);
    return;
  }
  AppendMenuW(menu, MF_STRING, 1, polish ? L"Otw\u00f3rz Flit" : L"Open Flit");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, 2, polish ? L"Zako\u0144cz Flit" : L"Quit Flit");
  POINT cursor{};
  GetCursorPos(&cursor);
  SetForegroundWindow(hwnd);
  const int choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                    cursor.x, cursor.y, 0, hwnd, nullptr);
  DestroyMenu(menu);
  PostMessageW(hwnd, WM_NULL, 0, 0);
  if (choice == 1) Reveal(hwnd);
  if (choice == 2) {
    hide_on_close = false;
    PostMessageW(hwnd, WM_CLOSE, 0, 0);
  }
}

inline bool Handle(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_DESTROY) Remove(hwnd);
  if (message == kTaskbarCreated && kTaskbarCreated != 0 && installed) {
    installed = false;
    if (!Ensure(hwnd) && !IsWindowVisible(hwnd)) Reveal(hwnd);
  }
  if (message == WM_CLOSE && hide_on_close && Ensure(hwnd)) {
    ShowWindow(hwnd, SW_HIDE);
    return true;
  }
  if (message != kTray || wparam != kIconId || !installed) return false;
  switch (lparam) {
    case WM_LBUTTONUP:
    case NIN_BALLOONUSERCLICK:
    case NIN_KEYSELECT:
      Reveal(hwnd);
      break;
    case WM_RBUTTONUP:
      Menu(hwnd);
      break;
  }
  return true;
}
}  // namespace most_shell
