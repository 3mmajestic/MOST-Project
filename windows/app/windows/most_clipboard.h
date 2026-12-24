#pragma once

#include <cstdint>
#include <cstring>
#include <string>
#include <vector>
#include <utility>
#include <new>

#ifdef _WIN32
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <wincodec.h>
#include <wrl/client.h>
#ifdef _MSC_VER
#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "ole32.lib")
#endif
#endif

namespace most_clipboard {
using Bytes = std::vector<uint8_t>;
constexpr uint32_t limit = 64 * 1024 * 1024;

inline uint32_t Big(const uint8_t* p) {
  return uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3];
}

inline bool Dimensions(uint32_t w, uint32_t h) {
  return w && h && uint64_t(w) * h <= 64000000;
}

// GlobalSize may include unused bytes. Never forward them to another device.
inline size_t PngLength(const uint8_t* p, size_t n) {
  if (n > limit) n = limit;
  if (n < 33 || memcmp(p, "\x89PNG\r\n\x1a\n", 8) ||
      Big(p + 8) != 13 || memcmp(p + 12, "IHDR", 4) ||
      !Dimensions(Big(p + 16), Big(p + 20))) return 0;
  bool data = false;
  for (size_t i = 33; n - i >= 12;) {
    const uint32_t len = Big(p + i);
    if (len > n - i - 12) return 0;
    if (len && !memcmp(p + i + 4, "IDAT", 4)) data = true;
    if (!memcmp(p + i + 4, "IEND", 4)) return data && !len ? i + 12 : 0;
    i += 12 + len;
  }
  return 0;
}

struct Layout {
  uint32_t height, stride, offset;
};

inline uint32_t Word(const uint8_t* p) {
  uint32_t value;
  memcpy(&value, p, sizeof(value));
  return value;
}

// Packed little-endian DIB. Only uncompressed pixels, no linked profiles.
inline bool Inspect(const uint8_t* p, size_t n, Layout& out) {
  if (n < 40) return false;
  const auto header = Word(p);
  if ((header != 40 && header != 108 && header != 124) || n < header) return false;
  if (header == 124 && (Word(p + 112) || Word(p + 116))) return false;
  const auto w = Word(p + 4), raw = Word(p + 8);
  const bool top = raw > 0x7fffffff;
  const auto h = top ? 0u - raw : raw;
  if (!Dimensions(w, h) || p[12] != 1 || p[13] || p[15]) return false;
  const unsigned bits = p[14], kind = Word(p + 16);
  if (bits != 1 && bits != 4 && bits != 8 && bits != 16 && bits != 24 && bits != 32) return false;
  if (kind && !(kind == 3 && (bits == 16 || bits == 32))) return false;
  const unsigned max_colors = bits <= 8 ? 1u << bits : 0;
  const auto colors = Word(p + 32);
  if (colors > (max_colors ? max_colors : 256u)) return false;
  const auto offset = header + (header == 40 && kind ? 12u : 0u) +
                      4 * (colors ? colors : max_colors);
  const auto stride = ((w * bits + 31) / 32) * 4;
  if (offset > n || h > (n - offset) / stride) return false;
  out = {h, stride, offset};
  return true;
}

#ifdef _WIN32
using Microsoft::WRL::ComPtr;

// Rebuild a BMP in private memory, without trusting the advertised image size.
// WIC handles palettes, masks and row orientation. The output stream is bounded.
inline Bytes Encode(Bytes& bmp) {
  Bytes png;
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICStream> input, output;
  ComPtr<IWICBitmapDecoder> decoder;
  ComPtr<IWICBitmapFrameDecode> source;
  ComPtr<IWICBitmapEncoder> encoder;
  ComPtr<IWICBitmapFrameEncode> frame;
  UINT w = 0, h = 0;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(factory.GetAddressOf()))) ||
      FAILED(factory->CreateStream(&input)) ||
      FAILED(input->InitializeFromMemory(bmp.data(), static_cast<DWORD>(bmp.size()))) ||
      FAILED(factory->CreateDecoder(GUID_ContainerFormatBmp, nullptr, &decoder)) ||
      FAILED(decoder->Initialize(input.Get(), WICDecodeMetadataCacheOnDemand)) ||
      FAILED(decoder->GetFrame(0, &source)) || FAILED(source->GetSize(&w, &h)) ||
      !Dimensions(w, h)) return {};
  png.resize(limit);
  if (FAILED(factory->CreateStream(&output)) ||
      FAILED(output->InitializeFromMemory(png.data(), limit)) ||
      FAILED(factory->CreateEncoder(GUID_ContainerFormatPng, nullptr, &encoder)) ||
      FAILED(encoder->Initialize(output.Get(), WICBitmapEncoderNoCache)) ||
      FAILED(encoder->CreateNewFrame(&frame, nullptr)) ||
      FAILED(frame->Initialize(nullptr)) || FAILED(frame->SetSize(w, h)) ||
      FAILED(frame->WriteSource(source.Get(), nullptr)) ||
      FAILED(frame->Commit()) || FAILED(encoder->Commit())) return {};
  png.resize(PngLength(png.data(), png.size()));
  return png;
}

struct Lock {
  HGLOBAL handle;
  const uint8_t* data;
  explicit Lock(HGLOBAL memory) : handle(memory),
      data(handle ? static_cast<const uint8_t*>(GlobalLock(handle)) : nullptr) {}
  ~Lock() { if (data) GlobalUnlock(handle); }
};

inline Bytes Bitmap(HGLOBAL memory) {
  Lock block(memory);
  Layout layout{};
  if (!block.data || !Inspect(block.data, GlobalSize(block.handle), layout)) return {};
  const auto pixels = layout.height * layout.stride;
  BITMAPFILEHEADER header{};
  header.bfType = 0x4d42;
  header.bfOffBits = static_cast<DWORD>(sizeof(header)) + layout.offset;
  header.bfSize = header.bfOffBits + pixels;
  Bytes bmp(header.bfSize);
  memcpy(bmp.data(), &header, sizeof(header));
  auto* dib = bmp.data() + sizeof(header);
  memcpy(dib, block.data, bmp.size() - sizeof(header));
  memcpy(dib + 20, &pixels, sizeof(pixels));
  return bmp;
}

struct Paste {
  std::vector<std::string> paths;
  Bytes image;
};

inline Paste Files(HGLOBAL memory) {
  Lock block(memory);
  if (!block.data) return {};
  const auto size = GlobalSize(block.handle);
  DROPFILES drop{};
  if (size < sizeof(drop)) return {};
  memcpy(&drop, block.data, sizeof(drop));
  if (drop.pFiles < sizeof(drop) || drop.pFiles >= size) return {};
  const auto* start = block.data + drop.pFiles;
  const auto left = size - drop.pFiles;
  if (drop.fWide && (drop.pFiles % 2)) return {};
  // Bound the list before asking the shell to convert legacy ANSI paths.
  const size_t unit = drop.fWide ? 2 : 1;
  size_t end = 0, count = 0, length = 0;
  for (; end < left / unit; ++end) {
    if (start[end * unit] || (drop.fWide && start[end * unit + 1])) {
      if (++length > 32767) return {};
    } else {
      if (!length) break;
      if (++count > 100) return {};
      length = 0;
    }
  }
  if (!count || end == left / unit) return {};
  Paste paste;
  const auto files = static_cast<HDROP>(block.handle);
  for (UINT i = 0; i < count; ++i) {
    const UINT n = DragQueryFileW(files, i, nullptr, 0);
    if (!n || n > 32767) return {};
    std::wstring path(n + 1, 0);
    if (DragQueryFileW(files, i, path.data(), n + 1) != n) return {};
    const bool drive = n >= 3 && path[1] == L':' && (path[2] == L'\\' || path[2] == L'/');
    if (!drive && path.compare(0, 2, L"\\\\") != 0) return {};
    std::string utf8(n * 4, 0);
    const int written = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, path.data(),
        static_cast<int>(n), utf8.data(), static_cast<int>(utf8.size()), nullptr, nullptr);
    if (!written) return {};
    utf8.resize(written);
    paste.paths.push_back(std::move(utf8));
  }
  return paste;
}

// Fetch formats lazily. Encoding runs only after the clipboard has closed.
template <class Fetch>
inline Paste Collect(Fetch fetch, Bytes& bmp) {
  if (auto files = fetch(CF_HDROP)) return Files(files);
  const UINT format = RegisterClipboardFormatW(L"PNG");
  if (format) {
    Lock block(fetch(format));
    if (block.data) {
      const auto n = PngLength(block.data, GlobalSize(block.handle));
      if (n) return {{}, Bytes(block.data, block.data + n)};
    }
  }
  bmp = Bitmap(fetch(CF_DIBV5));
  if (bmp.empty()) bmp = Bitmap(fetch(CF_DIB));
  return {};
}

inline Paste Read(HWND window) {
  Bytes bmp;
  {
    if (!OpenClipboard(window)) return {};
    struct Close { ~Close() { CloseClipboard(); } } close;
    auto paste = Collect([](UINT format) -> HGLOBAL {
      return IsClipboardFormatAvailable(format) ? GetClipboardData(format) : nullptr;
    }, bmp);
    if (bmp.empty()) return paste;
  }
  return {{}, Encode(bmp)};
}
#endif
}  // namespace most_clipboard
