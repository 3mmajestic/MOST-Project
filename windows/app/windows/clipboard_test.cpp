// Standalone, no Flutter or actual clipboard. In a VS developer prompt:
// cl /std:c++17 /EHsc /W4 /WX clipboard_test.cpp shell32.lib user32.lib
// On Linux: g++ -std=c++17 clipboard_test.cpp && ./a.out (bounds only).
#include "most_clipboard.h"
#include <cassert>

using namespace most_clipboard;

static Bytes Dib(uint32_t header, uint32_t width, uint32_t height) {
  Bytes bytes(header + 4);
  memcpy(bytes.data(), &header, 4);
  memcpy(bytes.data() + 4, &width, 4);
  memcpy(bytes.data() + 8, &height, 4);
  bytes[12] = 1;
  bytes[14] = 32;
  bytes[header + 2] = 255;
  return bytes;
}

#ifdef _WIN32
struct Memory {
  HGLOBAL handle;
  explicit Memory(const Bytes& data) : handle(GlobalAlloc(GMEM_MOVEABLE, data.size())) {
    assert(handle);
    memcpy(GlobalLock(handle), data.data(), data.size());
    GlobalUnlock(handle);
  }
  ~Memory() { GlobalFree(handle); }
};

static void Paths(unsigned count) {
  const std::wstring name = L"C:\\test\\\u0142.png";
  DROPFILES drop{};
  drop.pFiles = sizeof(drop);
  drop.fWide = TRUE;
  Bytes data(sizeof(drop));
  memcpy(data.data(), &drop, sizeof(drop));
  const auto* start = reinterpret_cast<const uint8_t*>(name.c_str());
  for (unsigned i = 0; i < count; ++i)
    data.insert(data.end(), start, start + (name.size() + 1) * sizeof(wchar_t));
  data.resize(data.size() + sizeof(wchar_t));
  Memory files(data);
  Bytes bmp;
  auto result = Collect([&](UINT format) {
    assert(format == CF_HDROP);  // No image request, even if both are offered.
    return files.handle;
  }, bmp);
  if (count > 100) assert(result.paths.empty());
  else {
    assert(result.paths.size() == count);
    assert(result.paths.front() == "C:\\test\\\xc5\x82.png");
  }
}

static void Image(UINT format, uint32_t header) {
  Memory dib(Dib(header, 1, 1));
  Bytes bmp;
  Collect([&](UINT id) { return id == format ? dib.handle : nullptr; }, bmp);
  assert(!bmp.empty());
  const auto png = Encode(bmp);
  assert(!png.empty() && PngLength(png.data(), png.size()) == png.size());
  Memory registered(png);
  bmp.clear();
  auto result = Collect([&](UINT id) {
    return id == RegisterClipboardFormatW(L"PNG") ? registered.handle : nullptr;
  }, bmp);
  assert(result.image == png && bmp.empty());
}
#endif

int main() {
  Layout out{};
  for (auto header : {40u, 108u, 124u}) {
    auto bytes = Dib(header, 1, 1);
    assert(Inspect(bytes.data(), bytes.size(), out));
    for (size_t n = 0; n < bytes.size(); ++n) assert(!Inspect(bytes.data(), n, out));
    bytes[16] = 3;
    assert(Inspect(bytes.data(), bytes.size(), out) == (header != 40));
    bytes[32] = 255;
    assert(!Inspect(bytes.data(), bytes.size(), out));
  }
  assert(Dimensions(8000, 8000) && !Dimensions(8000, 8001));
  for (auto width : {0u, 0x80000000u, 0xffffffffu, 64000001u}) {
    auto bytes = Dib(40, width, 1);
    assert(!Inspect(bytes.data(), bytes.size(), out));
  }
  auto top = Dib(40, 1, 0xffffffffu);
  assert(Inspect(top.data(), top.size(), out));
  Bytes png(58);
  memcpy(png.data(), "\x89PNG\r\n\x1a\n", 8);
  png[11] = 13;
  memcpy(png.data() + 12, "IHDR", 4);
  png[19] = png[23] = png[36] = 1;
  memcpy(png.data() + 37, "IDAT", 4);
  memcpy(png.data() + 50, "IEND", 4);
  assert(PngLength(png.data(), png.size()) == 58);
  for (size_t n = 0; n < png.size(); ++n) assert(!PngLength(png.data(), n));
  png[33] = 255;
  assert(!PngLength(png.data(), png.size()));
#ifdef _WIN32
  const auto hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  assert(SUCCEEDED(hr));
  Paths(100);
  Paths(101);
  Image(CF_DIB, 40);
  Image(CF_DIBV5, 124);
  CoUninitialize();
#endif
}
