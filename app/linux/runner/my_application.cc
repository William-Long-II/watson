#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk/gdkx.h>
#include <gio/gdesktopappinfo.h>

#include <X11/XKBlib.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XTest.h>
#include <X11/keysym.h>
#include <unistd.h>

#include <algorithm>
#include <climits>
#include <cstdarg>
#include <cstdlib>
#include <cstring>
#include <string>
#include <utility>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

// The bar: one borderless window that the hotkey shows over whatever
// the user is in. It talks to Dart over the channel "watson/window",
// as the Windows and macOS runners do. Everything here is X11; under
// Wayland it runs through XWayland, where a hotkey cannot be claimed
// and starting Watson a second time is what shows the bar.

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

namespace {

const int kWidth = 720;
const int kHeight = 468;

// The modifiers a hotkey can be made of; the locks are passed over.
const unsigned kModifiers = ShiftMask | ControlMask | Mod1Mask | Mod4Mask;
const unsigned kLocks[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};

GtkWindow* window = nullptr;
FlView* view = nullptr;
FlMethodChannel* channel = nullptr;

bool visible = false;
// True while a dialog of Watson's own has the keyboard, so losing it
// is not taken for the user going elsewhere.
bool leaving_on_purpose = false;

unsigned hotkey_modifiers = 0;
KeyCode hotkey_code = 0;
bool hotkey_down = false;

bool want_text = false;
bool want_images = false;
bool want_files = false;

// With WATSON_DEBUG set, says on stderr what the runner is asked and
// what it sees, for when a desktop does not behave as expected.
void note(const char* format, ...) G_GNUC_PRINTF(1, 2);
void note(const char* format, ...) {
  static const bool wanted = g_getenv("WATSON_DEBUG") != nullptr;
  if (!wanted) return;
  va_list args;
  va_start(args, format);
  g_autofree gchar* line = g_strdup_vprintf(format, args);
  va_end(args);
  g_printerr("watson: %s\n", line);
}

Display* xdisplay() { return gdk_x11_get_default_xdisplay(); }

Atom atom(const char* name) { return XInternAtom(xdisplay(), name, False); }

GdkWindow* gdk_window() { return gtk_widget_get_window(GTK_WIDGET(window)); }

guint32 server_time() { return gdk_x11_get_server_time(gdk_window()); }

void send(const char* method, FlValue* args) {
  if (channel == nullptr) return;
  fl_method_channel_invoke_method(channel, method, args, nullptr, nullptr,
                                  nullptr);
}

// ---- Showing and hiding

// Puts the window in the middle of the screen the pointer is on.
void centre() {
  GdkDisplay* display = gdk_display_get_default();
  GdkDevice* pointer =
      gdk_seat_get_pointer(gdk_display_get_default_seat(display));
  gint x = 0;
  gint y = 0;
  gdk_device_get_position(pointer, nullptr, &x, &y);
  GdkMonitor* monitor = gdk_display_get_monitor_at_point(display, x, y);
  GdkRectangle area;
  gdk_monitor_get_workarea(monitor, &area);
  gtk_window_move(window, area.x + (area.width - kWidth) / 2,
                  area.y + (area.height - kHeight) / 2);
}

void show_bar(guint32 time) {
  const gint64 start = g_get_monotonic_time();
  centre();
  gtk_widget_show(GTK_WIDGET(window));
  gtk_window_present_with_time(window, time == 0 ? server_time() : time);
  gtk_widget_grab_focus(GTK_WIDGET(view));
  visible = true;

  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(
      args, "nativeMs",
      fl_value_new_float((g_get_monotonic_time() - start) / 1000.0));
  fl_value_set_string_take(args, "foreground", fl_value_new_bool(TRUE));
  send("shown", args);
}

void hide_bar() {
  visible = false;
  gtk_widget_hide(GTK_WIDGET(window));
}

gboolean on_focus_out(GtkWidget*, GdkEvent*, gpointer) {
  if (visible && !leaving_on_purpose) send("blur", nullptr);
  return FALSE;
}

// Closing the window puts the bar away; Watson goes on running.
gboolean on_delete(GtkWidget*, GdkEvent*, gpointer) {
  send("hotkey", nullptr);
  return TRUE;
}

// ---- The hotkey

void ungrab() {
  if (hotkey_code == 0) return;
  GdkDisplay* display = gdk_display_get_default();
  gdk_x11_display_error_trap_push(display);
  for (const unsigned lock : kLocks) {
    XUngrabKey(xdisplay(), hotkey_code, hotkey_modifiers | lock,
               DefaultRootWindow(xdisplay()));
  }
  gdk_x11_display_error_trap_pop_ignored(display);
  hotkey_code = 0;
}

// False when another program already holds the combination.
bool grab(unsigned modifiers, KeySym key) {
  ungrab();
  const KeyCode code = XKeysymToKeycode(xdisplay(), key);
  if (code == 0) return false;
  GdkDisplay* display = gdk_display_get_default();
  gdk_x11_display_error_trap_push(display);
  for (const unsigned lock : kLocks) {
    XGrabKey(xdisplay(), code, modifiers | lock, DefaultRootWindow(xdisplay()),
             False, GrabModeAsync, GrabModeAsync);
  }
  hotkey_code = code;
  hotkey_modifiers = modifiers;
  const int error = gdk_x11_display_error_trap_pop(display);
  note("grab keysym 0x%lx code %d modifiers 0x%x: %s", key, code, modifiers,
       error == 0 ? "held" : "refused");
  if (error != 0) {
    ungrab();
    return false;
  }
  return true;
}

GdkFilterReturn on_x_event(GdkXEvent* xevent, GdkEvent*, gpointer) {
  const XEvent* event = static_cast<XEvent*>(xevent);
  if (hotkey_code == 0 ||
      (event->type != KeyPress && event->type != KeyRelease) ||
      event->xkey.keycode != hotkey_code) {
    return GDK_FILTER_CONTINUE;
  }
  if (event->type == KeyRelease) {
    hotkey_down = false;
    return GDK_FILTER_CONTINUE;
  }
  note("hotkey key, state 0x%x, bar %s", event->xkey.state,
       visible ? "shown" : "hidden");
  if ((event->xkey.state & kModifiers) != hotkey_modifiers) {
    return GDK_FILTER_CONTINUE;
  }
  // Held down, the key repeats; only the first press counts.
  if (hotkey_down) return GDK_FILTER_REMOVE;
  hotkey_down = true;
  if (visible) {
    send("hotkey", nullptr);
  } else {
    show_bar(event->xkey.time);
  }
  return GDK_FILTER_REMOVE;
}

// ---- The clipboard

GtkClipboard* clipboard() { return gtk_clipboard_get(GDK_SELECTION_CLIPBOARD); }

std::string copying_program();

// Sends what was copied, in [args], with the program it came from. Each
// request below is handed a copy of that program's name to free.
void send_copy(const char* method, FlValue* args, gpointer app) {
  fl_value_set_string_take(args, "app",
                           fl_value_new_string(static_cast<gchar*>(app)));
  send(method, args);
}

void on_text(GtkClipboard*, const gchar* text, gpointer app) {
  g_autofree gchar* from = static_cast<gchar*>(app);
  if (text == nullptr || *text == '\0') return;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "text", fl_value_new_string(text));
  send_copy("clipboard", args, from);
}

void on_uris(GtkClipboard*, gchar** uris, gpointer app) {
  g_autofree gchar* from = static_cast<gchar*>(app);
  if (uris == nullptr) return;
  g_autoptr(FlValue) paths = fl_value_new_list();
  for (gchar** uri = uris; *uri != nullptr; uri++) {
    g_autofree gchar* path = g_filename_from_uri(*uri, nullptr, nullptr);
    if (path != nullptr) fl_value_append_take(paths, fl_value_new_string(path));
  }
  if (fl_value_get_length(paths) == 0) return;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string(args, "paths", paths);
  send_copy("clipboardFiles", args, from);
}

void on_image(GtkClipboard*, GdkPixbuf* pixbuf, gpointer app) {
  g_autofree gchar* from = static_cast<gchar*>(app);
  if (pixbuf == nullptr) return;
  gchar* png = nullptr;
  gsize size = 0;
  if (!gdk_pixbuf_save_to_buffer(pixbuf, &png, &size, "png", nullptr,
                                 nullptr)) {
    return;
  }
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(
      args, "png",
      fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(png), size));
  g_free(png);
  send_copy("clipboardImage", args, from);
}

void on_targets(GtkClipboard* board, GdkAtom* atoms, gint count,
                gpointer app) {
  g_autofree gchar* from = static_cast<gchar*>(app);
  if (atoms == nullptr || count <= 0) return;
  // Password managers mark what they copy, and it is not kept.
  for (gint i = 0; i < count; i++) {
    g_autofree gchar* name = gdk_atom_name(atoms[i]);
    if (g_strcmp0(name, "x-kde-passwordManagerHint") == 0) return;
  }
  // A copied file also offers its path as text, so files come first;
  // text comes before pictures because some apps offer a picture of it.
  if (want_files && gtk_targets_include_uri(atoms, count)) {
    gtk_clipboard_request_uris(board, on_uris, g_steal_pointer(&from));
  } else if (want_text && gtk_targets_include_text(atoms, count)) {
    gtk_clipboard_request_text(board, on_text, g_steal_pointer(&from));
  } else if (want_images && gtk_targets_include_image(atoms, count, FALSE)) {
    gtk_clipboard_request_image(board, on_image, g_steal_pointer(&from));
  }
}

void on_clipboard_changed(GtkClipboard* board, GdkEvent*, gpointer) {
  if (!want_text && !want_images && !want_files) return;
  // What Watson itself copied is not news.
  if (gdk_selection_owner_get(GDK_SELECTION_CLIPBOARD) != nullptr) return;
  // Asked now: by the time the content arrives, focus may have moved.
  gtk_clipboard_request_targets(board, on_targets,
                                g_strdup(copying_program().c_str()));
}

void files_get(GtkClipboard*, GtkSelectionData* selection, guint info,
               gpointer data) {
  const auto* uris = static_cast<std::vector<std::string>*>(data);
  if (info == 0) {
    std::vector<gchar*> list;
    for (const auto& uri : *uris) list.push_back(const_cast<gchar*>(uri.c_str()));
    list.push_back(nullptr);
    gtk_selection_data_set_uris(selection, list.data());
  } else {
    // What file managers read to tell a copy from a cut.
    std::string text = "copy";
    for (const auto& uri : *uris) text += "\n" + uri;
    gtk_selection_data_set(selection, gtk_selection_data_get_target(selection),
                           8, reinterpret_cast<const guchar*>(text.data()),
                           static_cast<gint>(text.size()));
  }
}

void files_clear(GtkClipboard*, gpointer data) {
  delete static_cast<std::vector<std::string>*>(data);
}

void copy_files(FlValue* paths) {
  auto* uris = new std::vector<std::string>();
  for (size_t i = 0; i < fl_value_get_length(paths); i++) {
    FlValue* path = fl_value_get_list_value(paths, i);
    if (fl_value_get_type(path) != FL_VALUE_TYPE_STRING) continue;
    g_autofree gchar* uri =
        g_filename_to_uri(fl_value_get_string(path), nullptr, nullptr);
    if (uri != nullptr) uris->push_back(uri);
  }
  const GtkTargetEntry targets[] = {
      {const_cast<gchar*>("text/uri-list"), 0, 0},
      {const_cast<gchar*>("x-special/gnome-copied-files"), 0, 1},
  };
  if (!gtk_clipboard_set_with_data(clipboard(), targets, 2, files_get,
                                   files_clear, uris)) {
    delete uris;
  }
}

void copy_image(FlValue* png) {
  g_autoptr(GInputStream) stream = g_memory_input_stream_new_from_data(
      fl_value_get_uint8_list(png), fl_value_get_length(png), nullptr);
  g_autoptr(GdkPixbuf) pixbuf =
      gdk_pixbuf_new_from_stream(stream, nullptr, nullptr);
  if (pixbuf != nullptr) gtk_clipboard_set_image(clipboard(), pixbuf);
}

// Presses Ctrl+V for the window the keyboard went back to.
void paste() {
  Display* display = xdisplay();
  const KeyCode control = XKeysymToKeycode(display, XK_Control_L);
  const KeyCode v = XKeysymToKeycode(display, XK_v);
  if (control == 0 || v == 0) return;
  XTestFakeKeyEvent(display, control, True, 0);
  XTestFakeKeyEvent(display, v, True, 0);
  XTestFakeKeyEvent(display, v, False, 0);
  XTestFakeKeyEvent(display, control, False, 0);
  XFlush(display);
}

// ---- Dialogs

// The folder the user chooses, or the file; null when they close it.
FlValue* pick(bool folders) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      folders ? "Choose a folder" : "Choose a file", window,
      folders ? GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER
              : GTK_FILE_CHOOSER_ACTION_OPEN,
      "_Choose", "_Cancel");
  leaving_on_purpose = true;
  const gint answer = gtk_native_dialog_run(GTK_NATIVE_DIALOG(dialog));
  leaving_on_purpose = false;
  FlValue* picked = nullptr;
  if (answer == GTK_RESPONSE_ACCEPT) {
    g_autofree gchar* name =
        gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
    if (name != nullptr) picked = fl_value_new_string(name);
  }
  g_object_unref(dialog);
  if (visible) gtk_window_present_with_time(window, server_time());
  return picked == nullptr ? fl_value_new_null() : picked;
}

// ---- Icons

// The icon the desktop shows for `path`, as premultiplied BGRA pixels
// from the top row down; null when there is none. For a .desktop file
// it is the icon of the app the file describes.
FlValue* icon_of(const char* path) {
  g_autoptr(GIcon) icon = nullptr;
  if (g_str_has_suffix(path, ".desktop")) {
    g_autoptr(GDesktopAppInfo) app = g_desktop_app_info_new_from_filename(path);
    if (app != nullptr) {
      GIcon* found = g_app_info_get_icon(G_APP_INFO(app));
      if (found != nullptr) icon = G_ICON(g_object_ref(found));
    }
  } else {
    g_autoptr(GFile) file = g_file_new_for_path(path);
    g_autoptr(GFileInfo) info = g_file_query_info(
        file, "standard::icon", G_FILE_QUERY_INFO_NONE, nullptr, nullptr);
    if (info != nullptr) {
      GIcon* found = g_file_info_get_icon(info);
      if (found != nullptr) icon = G_ICON(g_object_ref(found));
    }
  }
  if (icon == nullptr) return fl_value_new_null();

  GtkIconInfo* info = gtk_icon_theme_lookup_by_gicon(
      gtk_icon_theme_get_default(), icon, 64, GTK_ICON_LOOKUP_FORCE_SIZE);
  if (info == nullptr) return fl_value_new_null();
  g_autoptr(GdkPixbuf) pixbuf = gtk_icon_info_load_icon(info, nullptr);
  g_object_unref(info);
  if (pixbuf == nullptr || gdk_pixbuf_get_bits_per_sample(pixbuf) != 8) {
    return fl_value_new_null();
  }

  const int width = gdk_pixbuf_get_width(pixbuf);
  const int height = gdk_pixbuf_get_height(pixbuf);
  const int stride = gdk_pixbuf_get_rowstride(pixbuf);
  const int channels = gdk_pixbuf_get_n_channels(pixbuf);
  const bool alpha = gdk_pixbuf_get_has_alpha(pixbuf);
  const guchar* pixels = gdk_pixbuf_read_pixels(pixbuf);
  std::vector<uint8_t> bgra(static_cast<size_t>(width) * height * 4);
  for (int y = 0; y < height; y++) {
    const guchar* from = pixels + static_cast<size_t>(y) * stride;
    uint8_t* to = bgra.data() + static_cast<size_t>(y) * width * 4;
    for (int x = 0; x < width; x++, from += channels, to += 4) {
      const unsigned a = alpha ? from[3] : 255;
      to[0] = static_cast<uint8_t>(from[2] * a / 255);
      to[1] = static_cast<uint8_t>(from[1] * a / 255);
      to[2] = static_cast<uint8_t>(from[0] * a / 255);
      to[3] = static_cast<uint8_t>(a);
    }
  }
  FlValue* found = fl_value_new_map();
  fl_value_set_string_take(found, "bytes",
                           fl_value_new_uint8_list(bgra.data(), bgra.size()));
  fl_value_set_string_take(found, "width", fl_value_new_int(width));
  fl_value_set_string_take(found, "height", fl_value_new_int(height));
  return found;
}

// The icons one call asked for, and how far through them it is.
struct IconLoad {
  FlMethodCall* call;
  FlValue* answer;
  size_t next;
};

// Reads icons for a few milliseconds, then lets keys and drawing have
// their turn: read all at once, some hundreds hold the bar still.
gboolean load_some_icons(gpointer data) {
  auto* load = static_cast<IconLoad*>(data);
  FlValue* paths = fl_method_call_get_args(load->call);
  const size_t count = fl_value_get_length(paths);
  const gint64 start = g_get_monotonic_time();
  while (load->next < count && g_get_monotonic_time() - start < 8000) {
    FlValue* path = fl_value_get_list_value(paths, load->next++);
    fl_value_append_take(load->answer,
                         fl_value_get_type(path) == FL_VALUE_TYPE_STRING
                             ? icon_of(fl_value_get_string(path))
                             : fl_value_new_null());
  }
  if (load->next < count) return G_SOURCE_CONTINUE;

  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(load->answer));
  fl_method_call_respond(load->call, response, nullptr);
  fl_value_unref(load->answer);
  g_object_unref(load->call);
  delete load;
  return G_SOURCE_REMOVE;
}

// ---- Open windows

// A property of an X window as raw items, to be freed with XFree; null
// when the window has none of that kind.
unsigned char* property(Window target, Atom name, Atom type,
                        unsigned long* count) {
  Atom actual_type = None;
  int format = 0;
  unsigned long after = 0;
  unsigned char* data = nullptr;
  *count = 0;
  if (XGetWindowProperty(xdisplay(), target, name, 0, 65536, False, type,
                         &actual_type, &format, count, &after,
                         &data) != Success ||
      data == nullptr) {
    return nullptr;
  }
  if (*count == 0) {
    XFree(data);
    return nullptr;
  }
  return data;
}

bool has_atom(Window target, const char* list, const char* wanted) {
  unsigned long count = 0;
  unsigned char* data = property(target, atom(list), XA_ATOM, &count);
  if (data == nullptr) return false;
  const Atom* atoms = reinterpret_cast<Atom*>(data);
  const Atom want = atom(wanted);
  bool found = false;
  for (unsigned long i = 0; i < count; i++) found = found || atoms[i] == want;
  XFree(data);
  return found;
}

std::string title_of(Window target) {
  unsigned long count = 0;
  unsigned char* data =
      property(target, atom("_NET_WM_NAME"), atom("UTF8_STRING"), &count);
  if (data == nullptr) data = property(target, XA_WM_NAME, XA_STRING, &count);
  if (data == nullptr) return "";
  g_autofree gchar* valid =
      g_utf8_make_valid(reinterpret_cast<const gchar*>(data), -1);
  XFree(data);
  return valid;
}

// The program a window belongs to, as its class names it, and where
// that program is when the window says which process it is.
std::string class_of(Window target) {
  std::string name;
  XClassHint hint = {nullptr, nullptr};
  if (XGetClassHint(xdisplay(), target, &hint) != 0) {
    if (hint.res_class != nullptr) {
      g_autofree gchar* valid = g_utf8_make_valid(hint.res_class, -1);
      name = valid;
    }
    if (hint.res_name != nullptr) XFree(hint.res_name);
    if (hint.res_class != nullptr) XFree(hint.res_class);
  }
  return name;
}

void program_of(Window target, std::string* name, std::string* path) {
  *name = class_of(target);
  unsigned long count = 0;
  unsigned char* data =
      property(target, atom("_NET_WM_PID"), XA_CARDINAL, &count);
  if (data == nullptr) return;
  const unsigned long process = *reinterpret_cast<unsigned long*>(data);
  XFree(data);
  const std::string link = "/proc/" + std::to_string(process) + "/exe";
  char exe[PATH_MAX];
  const ssize_t length = readlink(link.c_str(), exe, sizeof(exe) - 1);
  if (length > 0) path->assign(exe, static_cast<size_t>(length));
}

// The program, as its window class names it, with the keyboard when
// something is copied: the clipboard's owner is mostly a hidden window
// with no class.
std::string copying_program() {
  unsigned long count = 0;
  unsigned char* data =
      property(DefaultRootWindow(xdisplay()), atom("_NET_ACTIVE_WINDOW"),
               XA_WINDOW, &count);
  if (data == nullptr) return "";
  const Window active = *reinterpret_cast<Window*>(data);
  XFree(data);
  if (active == 0) return "";
  // The window may already be gone.
  GdkDisplay* display = gdk_display_get_default();
  gdk_x11_display_error_trap_push(display);
  std::string name = class_of(active);
  gdk_x11_display_error_trap_pop_ignored(display);
  return name;
}

// The windows a taskbar would show, the last used first.
FlValue* list_windows() {
  FlValue* found = fl_value_new_list();
  GdkDisplay* display = gdk_display_get_default();
  const Window root = DefaultRootWindow(xdisplay());
  const Window own = gdk_x11_window_get_xid(gdk_window());
  // A window can go while it is being asked about.
  gdk_x11_display_error_trap_push(display);
  unsigned long count = 0;
  unsigned char* data =
      property(root, atom("_NET_CLIENT_LIST_STACKING"), XA_WINDOW, &count);
  if (data != nullptr) {
    const Window* windows = reinterpret_cast<Window*>(data);
    for (unsigned long i = count; i-- > 0;) {
      const Window target = windows[i];
      if (target == own) continue;
      if (has_atom(target, "_NET_WM_STATE", "_NET_WM_STATE_SKIP_TASKBAR")) {
        continue;
      }
      unsigned long kinds = 0;
      unsigned char* kind =
          property(target, atom("_NET_WM_WINDOW_TYPE"), XA_ATOM, &kinds);
      if (kind != nullptr) {
        XFree(kind);
        if (!has_atom(target, "_NET_WM_WINDOW_TYPE",
                      "_NET_WM_WINDOW_TYPE_NORMAL") &&
            !has_atom(target, "_NET_WM_WINDOW_TYPE",
                      "_NET_WM_WINDOW_TYPE_DIALOG")) {
          continue;
        }
      }
      const std::string title = title_of(target);
      if (title.empty()) continue;
      std::string program;
      std::string path;
      program_of(target, &program, &path);

      FlValue* entry = fl_value_new_map();
      fl_value_set_string_take(entry, "id",
                               fl_value_new_int(static_cast<int64_t>(target)));
      fl_value_set_string_take(entry, "title",
                               fl_value_new_string(title.c_str()));
      fl_value_set_string_take(entry, "program",
                               fl_value_new_string(program.c_str()));
      fl_value_set_string_take(entry, "path", fl_value_new_string(path.c_str()));
      fl_value_append_take(found, entry);
    }
    XFree(data);
  }
  gdk_x11_display_error_trap_pop_ignored(display);
  return found;
}

// Asks the window manager to do `type` to a window, as a taskbar or a
// pager would.
void ask_window_manager(Window target, const char* type, long a, long b,
                        long c = 0, long d = 0, long e = 0) {
  GdkDisplay* display = gdk_display_get_default();
  XEvent event;
  memset(&event, 0, sizeof(event));
  event.xclient.type = ClientMessage;
  event.xclient.window = target;
  event.xclient.message_type = atom(type);
  event.xclient.format = 32;
  event.xclient.data.l[0] = a;
  event.xclient.data.l[1] = b;
  event.xclient.data.l[2] = c;
  event.xclient.data.l[3] = d;
  event.xclient.data.l[4] = e;
  gdk_x11_display_error_trap_push(display);
  XSendEvent(xdisplay(), DefaultRootWindow(xdisplay()), False,
             SubstructureRedirectMask | SubstructureNotifyMask, &event);
  XFlush(xdisplay());
  gdk_x11_display_error_trap_pop_ignored(display);
}

// Brings a window forward. The 2 says the asking is a pager's.
void focus_window(Window target) {
  ask_window_manager(target, "_NET_ACTIVE_WINDOW", 2,
                     static_cast<long>(server_time()));
}

// Each monitor's work area, in the screen's own pixels: GDK counts in
// its own scaled ones.
std::vector<GdkRectangle> work_areas() {
  GdkDisplay* display = gdk_display_get_default();
  std::vector<GdkRectangle> areas;
  for (int i = 0; i < gdk_display_get_n_monitors(display); i++) {
    GdkMonitor* monitor = gdk_display_get_monitor(display, i);
    GdkRectangle area;
    gdk_monitor_get_workarea(monitor, &area);
    const int scale = gdk_monitor_get_scale_factor(monitor);
    areas.push_back(GdkRectangle{area.x * scale, area.y * scale,
                                 area.width * scale, area.height * scale});
  }
  return areas;
}

// Where a window is on the screen and how big, without its frame.
bool geometry(Window target, GdkRectangle* place) {
  GdkDisplay* display = gdk_display_get_default();
  gdk_x11_display_error_trap_push(display);
  Window root;
  Window child;
  int x = 0;
  int y = 0;
  unsigned int width = 0;
  unsigned int height = 0;
  unsigned int border = 0;
  unsigned int depth = 0;
  const bool known =
      XGetGeometry(xdisplay(), target, &root, &x, &y, &width, &height, &border,
                   &depth) &&
      XTranslateCoordinates(xdisplay(), target, root, 0, 0, &x, &y, &child);
  gdk_x11_display_error_trap_pop_ignored(display);
  *place = GdkRectangle{x, y, static_cast<int>(width), static_cast<int>(height)};
  return known;
}

// Which of `areas` holds the middle of `place`; the first if none does.
size_t area_holding(const std::vector<GdkRectangle>& areas,
                    const GdkRectangle& place) {
  const int middle_x = place.x + place.width / 2;
  const int middle_y = place.y + place.height / 2;
  for (size_t i = 0; i < areas.size(); i++) {
    const GdkRectangle& area = areas[i];
    if (middle_x >= area.x && middle_x < area.x + area.width &&
        middle_y >= area.y && middle_y < area.y + area.height) {
      return i;
    }
  }
  return 0;
}

// The maximised states a window is in, as `_NET_WM_STATE` takes them;
// 0 for each it is not in.
std::pair<long, long> maximised_states(Window target) {
  auto state = [target](const char* name) {
    return has_atom(target, "_NET_WM_STATE", name)
               ? static_cast<long>(atom(name))
               : 0L;
  };
  return {state("_NET_WM_STATE_MAXIMIZED_HORZ"),
          state("_NET_WM_STATE_MAXIMIZED_VERT")};
}

// 0 and 1 take a state away and add it; 2 says a pager asks.
void set_maximised(Window target, bool on, std::pair<long, long> states) {
  ask_window_manager(target, "_NET_WM_STATE", on ? 1 : 0, states.first,
                     states.second, 2);
}

// Static gravity (10), so x and y place the window and not its frame; a
// pager asking (2 << 12); and which of x, y, width and height are given.
void place_window(Window target, long given, long x, long y, long width = 0,
                  long height = 0) {
  ask_window_manager(target, "_NET_MOVERESIZE_WINDOW", 0x200A | given, x, y,
                     width, height);
}

// Puts a window at the same place on the next monitor, pulled in if it
// would hang off. A maximised one is let go first, as the window manager
// will not move it, and maximised again there.
void move_to_next_monitor(Window target) {
  const std::vector<GdkRectangle> areas = work_areas();
  GdkRectangle place;
  if (areas.size() < 2 || !geometry(target, &place)) return;
  const size_t at = area_holding(areas, place);
  const GdkRectangle& from = areas[at];
  const GdkRectangle& to = areas[(at + 1) % areas.size()];
  const int left = std::max(
      to.x, std::min(place.x - from.x + to.x, to.x + to.width - place.width));
  const int top = std::max(
      to.y, std::min(place.y - from.y + to.y, to.y + to.height - place.height));
  const auto states = maximised_states(target);
  const bool maximised = states.first != 0 || states.second != 0;
  if (maximised) set_maximised(target, false, states);
  place_window(target, 1 << 8 | 1 << 9, left, top);
  if (maximised) set_maximised(target, true, states);
}

// Both maximised states, to take away or add.
std::pair<long, long> all_maximised() {
  return {static_cast<long>(atom("_NET_WM_STATE_MAXIMIZED_HORZ")),
          static_cast<long>(atom("_NET_WM_STATE_MAXIMIZED_VERT"))};
}

// Fills the left or right half of `area`, or puts the window in its
// middle at its size, `place`; at two thirds of the area if it fills it.
// The window manager's frame is left out of the size asked, so frames
// meet the edges.
void snap_to_area(Window target, const char* to, const GdkRectangle& area,
                  const GdkRectangle& place) {
  const auto states = maximised_states(target);
  if (states.first != 0 || states.second != 0) {
    set_maximised(target, false, states);
  }
  // Left, right, top and bottom.
  long frame[4] = {0, 0, 0, 0};
  unsigned long count = 0;
  unsigned char* data =
      property(target, atom("_NET_FRAME_EXTENTS"), XA_CARDINAL, &count);
  if (data != nullptr) {
    if (count == 4) memcpy(frame, data, sizeof(frame));
    XFree(data);
  }
  const long across = frame[0] + frame[1];
  const long down = frame[2] + frame[3];
  if (strcmp(to, "centre") == 0) {
    const bool fills = place.width + across >= area.width &&
                       place.height + down >= area.height;
    const long width = fills ? area.width * 2 / 3 - across
                             : std::min<long>(place.width, area.width - across);
    const long height = fills
                            ? area.height * 2 / 3 - down
                            : std::min<long>(place.height, area.height - down);
    place_window(target, 0xF << 8,
                 area.x + (area.width - width - across) / 2 + frame[0],
                 area.y + (area.height - height - down) / 2 + frame[2], width,
                 height);
    return;
  }
  const bool right = strcmp(to, "rightHalf") == 0;
  const int half = area.width / 2;
  const long left = right ? area.x + half : area.x;
  const long width = right ? area.width - half : half;
  place_window(target, 0xF << 8, left + frame[0], area.y + frame[2],
               width - across, area.height - down);
}

// The same in the window's own monitor.
void snap_window(Window target, const char* to) {
  const std::vector<GdkRectangle> areas = work_areas();
  GdkRectangle place;
  if (areas.empty() || !geometry(target, &place)) return;
  snap_to_area(target, to, areas[area_holding(areas, place)], place);
}

// The work area of the monitor a scene names: the main one for 0,
// otherwise the one of that number counted from 1 left to right (top to
// bottom where two share a column), and the main one again when there
// is no such one. In the screen's own pixels, as work_areas().
bool scene_area(int screen, GdkRectangle* out) {
  GdkDisplay* display = gdk_display_get_default();
  const int count = gdk_display_get_n_monitors(display);
  if (count == 0) return false;
  GdkMonitor* chosen = gdk_display_get_primary_monitor(display);
  if (chosen == nullptr) chosen = gdk_display_get_monitor(display, 0);
  if (screen >= 1 && screen <= count) {
    std::vector<std::pair<GdkRectangle, GdkMonitor*>> monitors;
    for (int i = 0; i < count; i++) {
      GdkMonitor* monitor = gdk_display_get_monitor(display, i);
      GdkRectangle whole;
      gdk_monitor_get_geometry(monitor, &whole);
      monitors.push_back({whole, monitor});
    }
    std::sort(monitors.begin(), monitors.end(),
              [](const auto& a, const auto& b) {
                return a.first.x != b.first.x ? a.first.x < b.first.x
                                              : a.first.y < b.first.y;
              });
    chosen = monitors[screen - 1].second;
  }
  GdkRectangle area;
  gdk_monitor_get_workarea(chosen, &area);
  const int scale = gdk_monitor_get_scale_factor(chosen);
  *out = GdkRectangle{area.x * scale, area.y * scale, area.width * scale,
                      area.height * scale};
  return true;
}

// Puts a window in a part of the monitor a scene names: its left or
// right half, its middle, or filling it. A window on another monitor is
// moved there first; one maximised is let go first, as the window
// manager will not move it.
void place_scene_window(Window target, const char* part, int screen) {
  GdkRectangle area;
  GdkRectangle place;
  if (target == 0 || !scene_area(screen, &area) || !geometry(target, &place)) {
    return;
  }
  const auto states = maximised_states(target);
  const bool full = strcmp(part, "full") == 0;
  // Already filling that monitor: letting it go and maximising it again
  // would only make it flicker.
  if (full && states.first != 0 && states.second != 0 &&
      place.x + place.width / 2 >= area.x &&
      place.x + place.width / 2 < area.x + area.width &&
      place.y + place.height / 2 >= area.y &&
      place.y + place.height / 2 < area.y + area.height) {
    return;
  }
  if (states.first != 0 || states.second != 0) {
    set_maximised(target, false, states);
  }
  if (full) {
    place_window(target, 1 << 8 | 1 << 9, area.x, area.y);
    set_maximised(target, true, all_maximised());
    return;
  }
  snap_to_area(target,
               strcmp(part, "left") == 0    ? "leftHalf"
               : strcmp(part, "right") == 0 ? "rightHalf"
                                            : "centre",
               area, place);
}

// What the window of the program a scene's step opens in may go by: the
// program file, as list_windows() names programs by path (an app's own,
// or the one the desktop opens a file, folder or link with), and the
// window class its desktop file gives, or its id, as list_windows()
// names them by class: a launcher such as google-chrome, env or snap
// starts a program of another name. Empty when none is known.
FlValue* what_opens(const char* target) {
  FlValue* found = fl_value_new_list();
  GAppInfo* app = nullptr;
  if (g_str_has_suffix(target, ".desktop")) {
    app = G_APP_INFO(g_desktop_app_info_new_from_filename(target));
  } else if (target[0] == '/') {
    GFile* file = g_file_new_for_path(target);
    app = g_file_query_default_handler(file, nullptr, nullptr);
    g_object_unref(file);
  } else {
    char* scheme = g_uri_parse_scheme(target);
    if (scheme != nullptr) {
      app = g_app_info_get_default_for_uri_scheme(scheme);
      g_free(scheme);
    }
  }
  if (app == nullptr) return found;
  const char* program = g_app_info_get_executable(app);
  char* whole = program != nullptr ? g_find_program_in_path(program) : nullptr;
  if (whole != nullptr) {
    // The list names the program file itself, links followed.
    char* real = realpath(whole, nullptr);
    fl_value_append_take(found, fl_value_new_string(real != nullptr ? real : whole));
    free(real);
    g_free(whole);
  }
  if (G_IS_DESKTOP_APP_INFO(app)) {
    GDesktopAppInfo* desktop = G_DESKTOP_APP_INFO(app);
    const char* kind = g_desktop_app_info_get_startup_wm_class(desktop);
    if (kind != nullptr && kind[0] != '\0') {
      fl_value_append_take(found, fl_value_new_string(kind));
    }
    const char* file = g_desktop_app_info_get_filename(desktop);
    const char* id = g_app_info_get_id(app);
    g_autofree gchar* base =
        id != nullptr ? g_strdup(id)
                      : (file != nullptr ? g_path_get_basename(file) : nullptr);
    if (base != nullptr && g_str_has_suffix(base, ".desktop")) {
      base[strlen(base) - strlen(".desktop")] = '\0';
    }
    if (base != nullptr && base[0] != '\0') {
      fl_value_append_take(found, fl_value_new_string(base));
    }
  }
  g_object_unref(app);
  return found;
}

// The window with the keyboard, if it is an app's: not Watson's, the
// desktop or a panel. The window manager gives the keyboard back after
// the bar hides, so this waits a little for it.
Window active_window() {
  const Window own = gdk_x11_window_get_xid(gdk_window());
  for (int tries = 0; tries < 20; tries++) {
    unsigned long count = 0;
    unsigned char* data =
        property(DefaultRootWindow(xdisplay()), atom("_NET_ACTIVE_WINDOW"),
                 XA_WINDOW, &count);
    const Window active =
        data != nullptr ? *reinterpret_cast<Window*>(data) : 0;
    if (data != nullptr) XFree(data);
    if (active != 0 && active != own) {
      const bool shell =
          has_atom(active, "_NET_WM_WINDOW_TYPE",
                   "_NET_WM_WINDOW_TYPE_DESKTOP") ||
          has_atom(active, "_NET_WM_WINDOW_TYPE", "_NET_WM_WINDOW_TYPE_DOCK");
      return shell ? 0 : active;
    }
    g_usleep(10000);
  }
  return 0;
}

// Does to a window what Watson's action list asks.
void change_window(Window target, const char* change) {
  if (target == 0) return;
  if (strcmp(change, "close") == 0) {
    ask_window_manager(target, "_NET_CLOSE_WINDOW",
                       static_cast<long>(server_time()), 2);
  } else if (strcmp(change, "minimise") == 0) {
    GdkDisplay* display = gdk_display_get_default();
    gdk_x11_display_error_trap_push(display);
    XIconifyWindow(xdisplay(), target, DefaultScreen(xdisplay()));
    XFlush(xdisplay());
    gdk_x11_display_error_trap_pop_ignored(display);
  } else if (strcmp(change, "nextScreen") == 0) {
    move_to_next_monitor(target);
  } else if (strcmp(change, "maximise") == 0) {
    set_maximised(target, true, all_maximised());
  } else if (strcmp(change, "leftHalf") == 0 ||
             strcmp(change, "rightHalf") == 0 ||
             strcmp(change, "centre") == 0) {
    snap_window(target, change);
  }
}

// ---- The session

// Asked of logind on the system bus: when the computer sleeps and
// wakes, and whether this session's screen is locked, which the screen
// locker tells logind. Without logind, the screen is taken as unlocked
// and nothing is told.
GDBusConnection* system_bus = nullptr;
gchar* session_path = nullptr;
bool session_locked = false;

void on_prepare_for_sleep(GDBusConnection*, const gchar*, const gchar*,
                          const gchar*, const gchar*, GVariant* parameters,
                          gpointer) {
  gboolean going = FALSE;
  g_variant_get(parameters, "(b)", &going);
  send(going ? "sleeping" : "woke", nullptr);
}

void take_locked(bool locked) {
  if (locked == session_locked) return;
  session_locked = locked;
  send(locked ? "locked" : "unlocked", nullptr);
}

void on_session_changed(GDBusConnection*, const gchar*, const gchar*,
                        const gchar*, const gchar*, GVariant* parameters,
                        gpointer) {
  const gchar* interface = nullptr;
  g_autoptr(GVariant) changed = nullptr;
  g_autoptr(GVariant) gone = nullptr;
  g_variant_get(parameters, "(&s@a{sv}@as)", &interface, &changed, &gone);
  gboolean locked = FALSE;
  if (g_variant_lookup(changed, "LockedHint", "b", &locked)) {
    take_locked(locked);
  }
}

// The object path of the session Watson runs in, or null.
gchar* find_session() {
  const char* manager = "org.freedesktop.login1.Manager";
  // "auto" is the caller's own session; older logind knows it by pid.
  g_autoptr(GVariant) found = g_dbus_connection_call_sync(
      system_bus, "org.freedesktop.login1", "/org/freedesktop/login1",
      manager, "GetSession", g_variant_new("(s)", "auto"),
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  if (found == nullptr) {
    found = g_dbus_connection_call_sync(
        system_bus, "org.freedesktop.login1", "/org/freedesktop/login1",
        manager, "GetSessionByPID",
        g_variant_new("(u)", static_cast<guint32>(getpid())),
        G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  }
  if (found == nullptr) return nullptr;
  gchar* path = nullptr;
  g_variant_get(found, "(o)", &path);
  return path;
}

void watch_session() {
  g_autoptr(GError) error = nullptr;
  system_bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, &error);
  if (system_bus == nullptr) {
    note("no system bus: %s", error->message);
    return;
  }
  g_dbus_connection_signal_subscribe(
      system_bus, "org.freedesktop.login1", "org.freedesktop.login1.Manager",
      "PrepareForSleep", "/org/freedesktop/login1", nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE, on_prepare_for_sleep, nullptr, nullptr);
  session_path = find_session();
  if (session_path == nullptr) {
    note("no logind session");
    return;
  }
  g_dbus_connection_signal_subscribe(
      system_bus, "org.freedesktop.login1",
      "org.freedesktop.DBus.Properties", "PropertiesChanged", session_path,
      "org.freedesktop.login1.Session", G_DBUS_SIGNAL_FLAGS_NONE,
      on_session_changed, nullptr, nullptr);
  g_autoptr(GVariant) hint = g_dbus_connection_call_sync(
      system_bus, "org.freedesktop.login1", session_path,
      "org.freedesktop.DBus.Properties", "Get",
      g_variant_new("(ss)", "org.freedesktop.login1.Session", "LockedHint"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  if (hint != nullptr) {
    g_autoptr(GVariant) value = nullptr;
    g_variant_get(hint, "(v)", &value);
    if (g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN)) {
      session_locked = g_variant_get_boolean(value);
    }
  }
}

void on_notification_clicked(GSimpleAction*, GVariant* parameter, gpointer) {
  if (parameter == nullptr) return;
  g_autoptr(FlValue) tag =
      fl_value_new_string(g_variant_get_string(parameter, nullptr));
  send("notificationClicked", tag);
}

// Shows a notification through the desktop's own; clicking it runs
// the app action that tells Dart of [tag].
void notify(const gchar* title, const gchar* body, const gchar* tag) {
  GApplication* application = g_application_get_default();
  if (application == nullptr) return;
  g_autoptr(GNotification) notification = g_notification_new(title);
  g_notification_set_body(notification, body);
  g_notification_set_default_action_and_target(
      notification, "app.notification-clicked", "s", tag);
  g_application_send_notification(application, "scene-started", notification);
}

// ---- Screens

// The monitors connected, as the kernel sees them in /sys/class/drm,
// which gives each one's EDID whatever the desktop: the laptop's own is
// on an eDP, LVDS or DSI connector. Dart puts each id together; one
// with no EDID is known by its connector alone.
FlValue* screens() {
  FlValue* found = fl_value_new_list();
  g_autoptr(GDir) dir = g_dir_open("/sys/class/drm", 0, nullptr);
  if (dir == nullptr) return found;
  const gchar* entry = nullptr;
  while ((entry = g_dir_read_name(dir)) != nullptr) {
    // Connectors are named like card0-DP-1; card0 itself is the card.
    const gchar* dash = strchr(entry, '-');
    if (!g_str_has_prefix(entry, "card") || dash == nullptr) continue;
    g_autofree gchar* status_path =
        g_build_filename("/sys/class/drm", entry, "status", nullptr);
    g_autofree gchar* status = nullptr;
    if (!g_file_get_contents(status_path, &status, nullptr, nullptr) ||
        !g_str_has_prefix(status, "connected")) {
      continue;
    }
    const gchar* connector = dash + 1;
    const bool built_in = g_str_has_prefix(connector, "eDP") ||
                          g_str_has_prefix(connector, "LVDS") ||
                          g_str_has_prefix(connector, "DSI");
    g_autofree gchar* edid_path =
        g_build_filename("/sys/class/drm", entry, "edid", nullptr);
    g_autofree gchar* edid = nullptr;
    gsize length = 0;
    FlValue* screen = fl_value_new_map();
    fl_value_set_string_take(screen, "builtIn", fl_value_new_bool(built_in));
    if (g_file_get_contents(edid_path, &edid, &length, nullptr) &&
        length >= 128) {
      fl_value_set_string_take(
          screen, "edid",
          fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(edid),
                                  length));
    } else {
      fl_value_set_string_take(screen, "make", fl_value_new_string(connector));
    }
    fl_value_append_take(found, screen);
  }
  return found;
}

void on_monitors_changed(GdkScreen*, gpointer) {
  send("screensChanged", nullptr);
}

// ---- The channel

bool flag(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_BOOL &&
         fl_value_get_bool(value);
}

int64_t number(FlValue* map, const char* key) {
  FlValue* value = fl_value_lookup_string(map, key);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_INT
             ? fl_value_get_int(value)
             : 0;
}

void on_call(FlMethodChannel*, FlMethodCall* call, gpointer user_data) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const bool is_map =
      args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP;
  const bool is_list =
      args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_LIST;
  g_autoptr(FlValue) answer = nullptr;
  bool known = true;
  note("call %s", method);

  if (strcmp(method, "show") == 0) {
    show_bar(0);
  } else if (strcmp(method, "hide") == 0) {
    hide_bar();
  } else if (strcmp(method, "setHotkey") == 0) {
    bool ok = true;
    if (is_map && flag(args, "held")) {
      ok = grab(static_cast<unsigned>(number(args, "modifiers")),
                static_cast<KeySym>(number(args, "key")));
    } else {
      ungrab();
    }
    answer = fl_value_new_bool(ok);
  } else if (strcmp(method, "setBorderColor") == 0) {
    // The window manager draws no outline to colour.
  } else if (strcmp(method, "startDrag") == 0) {
    GdkDevice* pointer = gdk_seat_get_pointer(
        gdk_display_get_default_seat(gdk_display_get_default()));
    gint x = 0;
    gint y = 0;
    gdk_device_get_position(pointer, nullptr, &x, &y);
    gtk_window_begin_move_drag(window, 1, x, y, server_time());
  } else if (strcmp(method, "setClipboardKinds") == 0) {
    want_text = is_map && flag(args, "text");
    want_images = is_map && flag(args, "images");
    want_files = is_map && flag(args, "files");
  } else if (strcmp(method, "paste") == 0) {
    paste();
  } else if (strcmp(method, "quit") == 0) {
    g_application_quit(G_APPLICATION(user_data));
  } else if (strcmp(method, "pickFolder") == 0) {
    answer = pick(true);
  } else if (strcmp(method, "pickFile") == 0) {
    answer = pick(false);
  } else if (strcmp(method, "loadIcons") == 0) {
    if (is_list) {
      // Answered when the last of them is read.
      g_idle_add(load_some_icons,
                 new IconLoad{FL_METHOD_CALL(g_object_ref(call)),
                              fl_value_new_list(), 0});
      return;
    }
    answer = fl_value_new_list();
  } else if (strcmp(method, "listWindows") == 0) {
    answer = list_windows();
  } else if (strcmp(method, "focusWindow") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_INT) {
      focus_window(static_cast<Window>(fl_value_get_int(args)));
    }
  } else if (strcmp(method, "placeWindow") == 0) {
    FlValue* part = is_map ? fl_value_lookup_string(args, "part") : nullptr;
    if (part != nullptr && fl_value_get_type(part) == FL_VALUE_TYPE_STRING) {
      place_scene_window(static_cast<Window>(number(args, "window")),
                         fl_value_get_string(part),
                         static_cast<int>(number(args, "screen")));
    }
  } else if (strcmp(method, "whatOpens") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
      answer = what_opens(fl_value_get_string(args));
    }
  } else if (strcmp(method, "changeWindow") == 0) {
    FlValue* change = is_map ? fl_value_lookup_string(args, "change") : nullptr;
    if (change != nullptr &&
        fl_value_get_type(change) == FL_VALUE_TYPE_STRING) {
      // With no window named, the one with the keyboard: the one the
      // bar was opened over, once the bar has gone.
      const int64_t window = number(args, "window");
      change_window(window != 0 ? static_cast<Window>(window) : active_window(),
                    fl_value_get_string(change));
    }
  } else if (strcmp(method, "listTabs") == 0) {
    // No browser here offers its tabs to another program.
    answer = fl_value_new_list();
  } else if (strcmp(method, "selectTab") == 0) {
    answer = fl_value_new_bool(FALSE);
  } else if (strcmp(method, "copyImage") == 0) {
    FlValue* png = is_map ? fl_value_lookup_string(args, "png") : nullptr;
    if (png != nullptr && fl_value_get_type(png) == FL_VALUE_TYPE_UINT8_LIST) {
      copy_image(png);
    }
  } else if (strcmp(method, "copyFiles") == 0) {
    if (is_list) copy_files(args);
  } else if (strcmp(method, "screens") == 0) {
    answer = screens();
  } else if (strcmp(method, "isLocked") == 0) {
    answer = fl_value_new_bool(session_locked);
  } else if (strcmp(method, "notify") == 0) {
    auto text = [&](const char* key) -> const gchar* {
      FlValue* value = is_map ? fl_value_lookup_string(args, key) : nullptr;
      return value != nullptr &&
                     fl_value_get_type(value) == FL_VALUE_TYPE_STRING
                 ? fl_value_get_string(value)
                 : "";
    };
    notify(text("title"), text("body"), text("tag"));
  } else {
    known = false;
  }

  g_autoptr(FlMethodResponse) response =
      known ? FL_METHOD_RESPONSE(fl_method_success_response_new(answer))
            : FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  fl_method_call_respond(call, response, nullptr);
}

}  // namespace

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Watson started again while it is running: that shows the bar,
  // which is how a desktop's own shortcut can open it.
  if (window != nullptr) {
    if (!visible) show_bar(0);
    return;
  }

  window = GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_title(window, "Watson");
  gtk_window_set_decorated(window, FALSE);
  gtk_window_set_resizable(window, FALSE);
  gtk_window_set_keep_above(window, TRUE);
  gtk_window_set_skip_taskbar_hint(window, TRUE);
  gtk_window_set_skip_pager_hint(window, TRUE);
  gtk_window_set_type_hint(window, GDK_WINDOW_TYPE_HINT_DIALOG);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#2B2C32");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_set_size_request(GTK_WIDGET(view), kWidth, kHeight);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Realized but not shown: Flutter starts, and the window waits for
  // the hotkey.
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "watson/window",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, on_call, application,
                                            nullptr);

  g_signal_connect(window, "focus-out-event", G_CALLBACK(on_focus_out),
                   nullptr);
  g_signal_connect(window, "delete-event", G_CALLBACK(on_delete), nullptr);
  g_signal_connect(clipboard(), "owner-change",
                   G_CALLBACK(on_clipboard_changed), nullptr);

  // Without this a held key arrives as presses and releases in turn,
  // and the bar would open and close for as long as it is held.
  XkbSetDetectableAutoRepeat(xdisplay(), True, nullptr);
  gdk_window_add_filter(gdk_get_default_root_window(), on_x_event, nullptr);

  g_autoptr(GSimpleAction) clicked =
      g_simple_action_new("notification-clicked", G_VARIANT_TYPE_STRING);
  g_signal_connect(clicked, "activate", G_CALLBACK(on_notification_clicked),
                   nullptr);
  g_action_map_add_action(G_ACTION_MAP(application), G_ACTION(clicked));
  watch_session();
  // A screen connected or disconnected, as the desktop arranges it.
  g_signal_connect(gdk_screen_get_default(), "monitors-changed",
                   G_CALLBACK(on_monitors_changed), nullptr);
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
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  ungrab();
  g_clear_pointer(&session_path, g_free);
  g_clear_object(&system_bus);
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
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
  // Hotkeys, the window list and pasting are all asked of X11.
  gdk_set_allowed_backends("x11");

  // The program name is the application id, so desktops tie the
  // running app to its .desktop file.
  g_set_prgname(APPLICATION_ID);

  // Not G_APPLICATION_NON_UNIQUE: a second copy hands over to the
  // first and exits.
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(0),
                                     nullptr));
}
