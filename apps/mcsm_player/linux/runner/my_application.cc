#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "display_bridge.h"
#include "flutter/generated_plugin_registrant.h"
#include "term_signal.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* cursor_channel;
  FlMethodChannel* quit_channel;
  FlMethodChannel* display_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Whether argv holds exactly [arg]; the value after [prefix] (or null).
static bool has_arg(char** argv, const char* arg) {
  for (char** a = argv; a != nullptr && *a != nullptr; a++) {
    if (strcmp(*a, arg) == 0) return true;
  }
  return false;
}
static const char* arg_value(char** argv, const char* prefix) {
  const size_t n = strlen(prefix);
  for (char** a = argv; a != nullptr && *a != nullptr; a++) {
    if (strncmp(*a, prefix, n) == 0) return *a + n;
  }
  return nullptr;
}

// Unattended runs (macos/Runner/MainFlutterWindow.swift does the same):
// captures (--capture=), --background=on, or MCSM_BACKGROUND=1 from
// the gate's MCSM_BACKGROUND=1 unless --background=off. The window never takes
// focus (so the game's pointer warps never fire) and sits small in a corner.
static bool is_background(char** argv) {
  if (arg_value(argv, "--capture=") != nullptr) return true;
  if (has_arg(argv, "--background=on")) return true;
  const char* env = getenv("MCSM_BACKGROUND");
  return env != nullptr && strcmp(env, "1") == 0 &&
         !has_arg(argv, "--background=off");
}

// "mcsm/cursor" warp(x, y): the game's cursor warps (the exe's SetCursorPos;
// the reticle re-centres every frame) move the OS pointer. (x, y) are Flutter
// logical coordinates, top-left origin of the view. Wayland doesn't let
// clients move the pointer, so there it does nothing and mouse-look locks
// the pointer instead.
// Set from is_background() at activation: an unattended or capture run never
// moves the user's pointer, whatever the game thinks of its focus (a replayed
// route carries the recorded focus).
static bool g_unattended = false;

// The call wayland() of "mcsm/cursor" answers the addresses of the
// wl_display and of the toplevel's wl_surface on a Wayland display of GDK
// for the pointer lock of mouse-look (WaylandMouseLookHost of
// prismarine_loop). The surface is 0 before the window shows. The answer is
// null on X11 and in an unattended run.
static FlValue* wayland_target(FlView* view) {
#ifdef GDK_WINDOWING_WAYLAND
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(view));
  if (display == nullptr || !GDK_IS_WAYLAND_DISPLAY(display)) return nullptr;
  GdkWindow* win =
      gtk_widget_get_window(gtk_widget_get_toplevel(GTK_WIDGET(view)));
  struct wl_surface* surface =
      win != nullptr && GDK_IS_WAYLAND_WINDOW(win)
          ? gdk_wayland_window_get_wl_surface(win)
          : nullptr;
  FlValue* answer = fl_value_new_list();
  fl_value_append_take(
      answer, fl_value_new_int(reinterpret_cast<int64_t>(
                  gdk_wayland_display_get_wl_display(display))));
  fl_value_append_take(answer,
                       fl_value_new_int(reinterpret_cast<int64_t>(surface)));
  return answer;
#else
  return nullptr;
#endif
}

static void cursor_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  if (g_unattended) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  FlView* view = FL_VIEW(user_data);
  if (strcmp(fl_method_call_get_name(call), "wayland") == 0) {
    g_autoptr(FlValue) answer = wayland_target(view);
    fl_method_call_respond_success(call, answer, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(call);
  if (strcmp(fl_method_call_get_name(call), "warp") == 0 &&
      fl_value_get_type(args) == FL_VALUE_TYPE_LIST &&
      fl_value_get_length(args) == 2) {
    GdkWindow* win = gtk_widget_get_window(GTK_WIDGET(view));
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(view));
    GdkSeat* seat = display ? gdk_display_get_default_seat(display) : nullptr;
    GdkDevice* pointer = seat ? gdk_seat_get_pointer(seat) : nullptr;
    if (win != nullptr && pointer != nullptr) {
      gint ox = 0, oy = 0;
      gdk_window_get_origin(win, &ox, &oy);
      const double x = fl_value_get_float(fl_value_get_list_value(args, 0));
      const double y = fl_value_get_float(fl_value_get_list_value(args, 1));
      gdk_device_warp(pointer, gdk_window_get_screen(win),
                      ox + static_cast<gint>(x), oy + static_cast<gint>(y));
    }
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// Ends the process without its exit handlers, as platform/quit.dart does.
static gboolean end_process(gpointer user_data) {
  fflush(nullptr);
  _exit(0);
}

// Whether the player was asked to end.
static bool g_quits = false;

// Asks the player to do its last work and to end the process. One that does
// not answer is ended after 3 seconds.
static gboolean ask_to_quit(gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (g_quits) return G_SOURCE_REMOVE;
  g_quits = true;
  fl_method_channel_invoke_method(self->quit_channel, "quit", nullptr, nullptr,
                                  nullptr, nullptr);
  g_timeout_add(3000, end_process, nullptr);
  return G_SOURCE_REMOVE;
}

// The window's button to close. The player ends the process itself, since GTK
// would take the view apart under the engine's threads, which crashes. A second
// press ends it at once.
static gboolean window_delete_cb(GtkWidget* window, GdkEvent* event,
                                 gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (g_quits || self->quit_channel == nullptr) end_process(nullptr);
  ask_to_quit(self);
  return TRUE;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Lectern");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Lectern");
  }

  // The window's icon: app_icon.png in the bundle's data folder, beside the
  // executable (CMakeLists.txt installs it); a missing file leaves the
  // desktop's default.
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* dir = g_path_get_dirname(exe);
    g_autofree gchar* icon =
        g_build_filename(dir, "data", "app_icon.png", nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }

  const bool background = is_background(self->dart_entrypoint_arguments);
  g_unattended = background;
  if (background) {
    // --window=WxH: an unattended run at a play size (default 480x270; with
    // --shot-at 1920x1080, the screenshot's full size).
    const bool shot =
        arg_value(self->dart_entrypoint_arguments, "--shot-at=") != nullptr;
    int w = shot ? 1920 : 480, h = shot ? 1080 : 270;
    const char* size = arg_value(self->dart_entrypoint_arguments, "--window=");
    if (size != nullptr) {
      int sw = 0, sh = 0;
      if (sscanf(size, "%dx%d", &sw, &sh) == 2 && sw > 0 && sh > 0) {
        w = sw;
        h = sh;
      }
    }
    gtk_window_set_default_size(window, w, h);
    gtk_window_set_accept_focus(window, FALSE);
    gtk_window_set_focus_on_map(window, FALSE);
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_set_skip_pager_hint(window, TRUE);
    gtk_window_set_keep_above(window, TRUE);
    gtk_window_set_gravity(window, GDK_GRAVITY_SOUTH_EAST);
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
    if (monitor == nullptr) monitor = gdk_display_get_monitor(display, 0);
    if (monitor != nullptr) {
      GdkRectangle area;
      gdk_monitor_get_workarea(monitor, &area);
      gtk_window_move(window, area.x + area.width - w - 12,
                      area.y + area.height - h - 12);
    }
  } else {
    gtk_window_set_default_size(window, 1280, 720);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  // Flutter GPU needs Impeller.
  fl_dart_project_set_enable_impeller(project, TRUE);
  fl_dart_project_set_enable_flutter_gpu(project, TRUE);
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);
  // Dart's UI isolate on its own thread, not GTK's main thread (the
  // embedder's default): the frame's Dart work then runs beside GTK's own
  // (event handling, presenting the last frame) instead of after it.
  // MCSM_UI_THREAD=platform keeps the default (comparisons).
  if (g_strcmp0(g_getenv("MCSM_UI_THREAD"), "platform") != 0) {
    fl_dart_project_set_ui_thread_policy(
        project, FL_UI_THREAD_POLICY_RUN_ON_SEPARATE_THREAD);
  }

  // Before the view's own handler of the signal.
  g_signal_connect(window, "delete-event", G_CALLBACK(window_delete_cb), self);
  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->cursor_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(engine), "mcsm/cursor",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->cursor_channel,
                                            cursor_call_cb, view, nullptr);
  self->quit_channel =
      fl_method_channel_new(fl_engine_get_binary_messenger(engine), "mcsm/quit",
                            FL_METHOD_CODEC(codec));
  self->display_channel = display_bridge_new(view);
  on_term_signal(ask_to_quit, self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->cursor_channel);
  g_clear_object(&self->display_channel);
  g_clear_object(&self->quit_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
