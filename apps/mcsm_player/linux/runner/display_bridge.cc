#include "display_bridge.h"

#include <dlfcn.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include <cstring>

namespace {

using SetHdr = gboolean (*)(FlView*, gboolean, gdouble, gdouble);

// The engine's call, looked up, so the runner also starts on an engine
// without it.
SetHdr set_hdr() {
  return reinterpret_cast<SetHdr>(
      dlsym(RTLD_DEFAULT, "fl_view_set_prismarine_hdr"));
}

double arg_of(FlValue* args, const char* key, double v) {
  FlValue* x = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                   ? fl_value_lookup_string(args, key)
                   : nullptr;
  if (x == nullptr) return v;
  if (fl_value_get_type(x) == FL_VALUE_TYPE_FLOAT) return fl_value_get_float(x);
  if (fl_value_get_type(x) == FL_VALUE_TYPE_INT) return fl_value_get_int(x);
  return v;
}

void call_cb(FlMethodChannel* channel, FlMethodCall* call, gpointer data) {
  FlView* view = FL_VIEW(data);
  const char* name = fl_method_call_get_name(call);
  if (strcmp(name, "range") == 0) {
    bool wayland = false;
#ifdef GDK_WINDOWING_WAYLAND
    wayland = GDK_IS_WAYLAND_DISPLAY(gtk_widget_get_display(GTK_WIDGET(view)));
#endif
    g_autoptr(FlValue) range = fl_value_new_map();
    fl_value_set_string_take(
        range, "supported", fl_value_new_bool(wayland && set_hdr() != nullptr));
    fl_value_set_string_take(range, "paperWhite", fl_value_new_float(203));
    fl_value_set_string_take(range, "peak", fl_value_new_float(1000));
    fl_method_call_respond_success(call, range, nullptr);
    return;
  }
  if (strcmp(name, "setRange") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    FlValue* hdr_value =
        args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
            ? fl_value_lookup_string(args, "hdr")
            : nullptr;
    const bool hdr = hdr_value != nullptr &&
                     fl_value_get_type(hdr_value) == FL_VALUE_TYPE_BOOL &&
                     fl_value_get_bool(hdr_value);
    SetHdr set = set_hdr();
    int shown = 0;
    if (set != nullptr) {
      shown = set(view, hdr, arg_of(args, "paperWhite", 203),
                  arg_of(args, "peak", 1000))
                  ? (hdr ? 1 : 0)
                  : -1;
    }
    g_autoptr(FlValue) answer = fl_value_new_int(shown);
    fl_method_call_respond_success(call, answer, nullptr);
    return;
  }
  fl_method_call_respond_not_implemented(call, nullptr);
}

}  // namespace

FlMethodChannel* display_bridge_new(FlView* view) {
  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(engine), "mcsm/display",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, call_cb, view, nullptr);
  return channel;
}
