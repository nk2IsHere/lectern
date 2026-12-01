#include "display_bridge.h"

#include <windows.h>
#include <dxgi1_6.h>
#include <wrl/client.h>

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {

// The display range of the monitor that shows most of [window].
struct DisplayRange {
  bool hdr = false;
  float paper_white = 80.0f;
  float peak = 1000.0f;
};

// Reads the system's SDR content brightness of the display [device], a GDI
// device name such as \\.\DISPLAY1, in nits. 80 when the system has none.
float SdrWhite(const wchar_t* device) {
  UINT32 paths = 0, modes = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &paths, &modes) !=
      ERROR_SUCCESS) {
    return 80.0f;
  }
  std::vector<DISPLAYCONFIG_PATH_INFO> path(paths);
  std::vector<DISPLAYCONFIG_MODE_INFO> mode(modes);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, path.data(), &modes,
                         mode.data(), nullptr) != ERROR_SUCCESS) {
    return 80.0f;
  }
  for (UINT32 i = 0; i < paths; i++) {
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source = {};
    source.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source.header.size = sizeof(source);
    source.header.adapterId = path[i].sourceInfo.adapterId;
    source.header.id = path[i].sourceInfo.id;
    if (DisplayConfigGetDeviceInfo(&source.header) != ERROR_SUCCESS ||
        wcscmp(source.viewGdiDeviceName, device) != 0) {
      continue;
    }
    DISPLAYCONFIG_SDR_WHITE_LEVEL white = {};
    white.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SDR_WHITE_LEVEL;
    white.header.size = sizeof(white);
    white.header.adapterId = path[i].targetInfo.adapterId;
    white.header.id = path[i].targetInfo.id;
    if (DisplayConfigGetDeviceInfo(&white.header) == ERROR_SUCCESS) {
      // SDRWhiteLevel is in thousandths of 80 nits.
      return white.SDRWhiteLevel / 1000.0f * 80.0f;
    }
  }
  return 80.0f;
}

DisplayRange RangeOf(HWND window) {
  DisplayRange r;
  HMONITOR monitor = MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
  MONITORINFOEXW info = {};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) {
    return r;
  }
  r.paper_white = SdrWhite(info.szDevice);
  ComPtr<IDXGIFactory1> factory;
  if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) {
    return r;
  }
  ComPtr<IDXGIAdapter1> adapter;
  for (UINT a = 0; factory->EnumAdapters1(a, &adapter) == S_OK; a++) {
    ComPtr<IDXGIOutput> output;
    for (UINT o = 0; adapter->EnumOutputs(o, &output) == S_OK; o++) {
      ComPtr<IDXGIOutput6> output6;
      DXGI_OUTPUT_DESC1 desc = {};
      if (FAILED(output.As(&output6)) || FAILED(output6->GetDesc1(&desc)) ||
          desc.Monitor != monitor) {
        continue;
      }
      r.hdr = desc.ColorSpace == DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020;
      if (desc.MaxLuminance > 0) {
        r.peak = desc.MaxLuminance;
      }
      return r;
    }
  }
  return r;
}

double ArgOf(const flutter::EncodableMap& a, const char* key, double v) {
  auto it = a.find(flutter::EncodableValue(std::string(key)));
  if (it == a.end()) {
    return v;
  }
  if (const auto* d = std::get_if<double>(&it->second)) {
    return *d;
  }
  return v;
}

}  // namespace

DisplayBridge::DisplayBridge(flutter::FlutterViewController* controller)
    : controller_(controller) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      controller->engine()->messenger(), "mcsm/display",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "range") {
          result->Success(flutter::EncodableValue(Range()));
          return;
        }
        if (call.method_name() == "setRange") {
          flutter::EncodableMap a;
          if (const auto* m =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            a = *m;
          }
          auto it = a.find(flutter::EncodableValue(std::string("hdr")));
          const bool* hdr = it == a.end() ? nullptr
                                          : std::get_if<bool>(&it->second);
          result->Success(flutter::EncodableValue(
              Set(hdr != nullptr && *hdr,
                  static_cast<float>(ArgOf(a, "paperWhite", 203)),
                  static_cast<float>(ArgOf(a, "peak", 1000)))));
          return;
        }
        result->NotImplemented();
      });
}

flutter::EncodableMap DisplayBridge::Range() const {
  const DisplayRange r = RangeOf(controller_->view()->GetNativeWindow());
  return {
      {flutter::EncodableValue("supported"), flutter::EncodableValue(r.hdr)},
      {flutter::EncodableValue("paperWhite"),
       flutter::EncodableValue(static_cast<double>(r.paper_white))},
      {flutter::EncodableValue("peak"),
       flutter::EncodableValue(static_cast<double>(r.peak))},
  };
}

int DisplayBridge::Set(bool hdr, float paper_white, float peak) {
  // The engine's calls, looked up, so the runner also starts on an engine
  // without them.
  HMODULE dll = GetModuleHandleW(L"flutter_windows.dll");
  using SetHdr = bool (*)(FlutterDesktopViewRef, bool, float, float);
  using GetHdr = int (*)(FlutterDesktopViewRef);
  auto set_hdr = reinterpret_cast<SetHdr>(
      GetProcAddress(dll, "FlutterDesktopViewSetPrismarineHdr"));
  auto get_hdr = reinterpret_cast<GetHdr>(
      GetProcAddress(dll, "FlutterDesktopViewGetPrismarineHdr"));
  if (set_hdr == nullptr || get_hdr == nullptr) {
    return 0;
  }
  FlutterDesktopViewRef view = FlutterDesktopPluginRegistrarGetView(
      controller_->engine()->GetRegistrarForPlugin("McsmDisplay"));
  if (!set_hdr(view, hdr, paper_white, peak)) {
    return -1;
  }
  // The colour space shows from the next frame on. Until then the answer is
  // the one asked for.
  controller_->ForceRedraw();
  return hdr ? 1 : 0;
}
