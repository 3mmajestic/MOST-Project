#include "flit_shell.h"

#include <dlfcn.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include <cstring>

namespace {

constexpr char kWatcher[] = "org.kde.StatusNotifierWatcher";
constexpr char kNotifications[] = "org.freedesktop.Notifications";
constexpr char kNotificationsPath[] = "/org/freedesktop/Notifications";

GtkWindow* window = nullptr;
GDBusConnection* bus = nullptr;
FlMethodChannel* channel = nullptr;
// AppIndicator* of the library loaded below.
gpointer indicator = nullptr;
GtkWidget* open_item = nullptr;
GtkWidget* quit_item = nullptr;
void (*set_status)(gpointer, int) = nullptr;
bool hide_on_close = false;
bool notices = false;
bool polish = false;
bool quitting = false;
guint32 last_notice = 0;

const char* Text(const char* pl, const char* en) { return polish ? pl : en; }

// <program folder>/data/icons. The caller frees it.
gchar* IconFolder() {
  g_autofree gchar* self = g_file_read_link("/proc/self/exe", nullptr);
  if (self == nullptr) return nullptr;
  g_autofree gchar* folder = g_path_get_dirname(self);
  return g_build_filename(folder, "data", "icons", nullptr);
}

void Forget(gpointer, GObject*) { window = nullptr; }

// Whether this desktop shows tray icons now. GNOME without an extension does
// not, and hiding the window there would hide Flit for good.
bool TrayShown() {
  if (bus == nullptr) return false;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, kWatcher, "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties",
      "Get", g_variant_new("(ss)", kWatcher, "IsStatusNotifierHostRegistered"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NO_AUTO_START, 1000, nullptr,
      nullptr);
  if (reply == nullptr) return false;
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(reply, "(v)", &value);
  return g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) &&
         g_variant_get_boolean(value);
}

void WatcherGone(GDBusConnection*, const gchar*, gpointer) {
  if (window != nullptr && hide_on_close &&
      !gtk_widget_get_visible(GTK_WIDGET(window))) {
    flit_shell_reveal();
  }
}

// The tray service can stay while the panel that draws the icons is gone.
void HostChanged(GDBusConnection* connection, const gchar*, const gchar*, const gchar*,
                 const gchar*, GVariant*, gpointer) {
  if (window == nullptr || gtk_widget_get_visible(GTK_WIDGET(window))) return;
  if (!TrayShown()) WatcherGone(connection, kWatcher, nullptr);
}

void Quit(GtkMenuItem*, gpointer) {
  if (window == nullptr) return;
  quitting = true;
  // The usual way out: the app says goodbye to nearby devices first.
  gtk_window_close(window);
}

GtkWidget* Item(GtkWidget* menu, GCallback chosen) {
  GtkWidget* item = gtk_menu_item_new_with_label("");
  g_signal_connect(item, "activate", chosen, nullptr);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
  return item;
}

// The library is loaded only when the icon is turned on, so Flit also starts
// on a system without it.
bool CreateIndicator() {
  void* library = dlopen("libayatana-appindicator3.so.1", RTLD_NOW | RTLD_LOCAL);
  if (library == nullptr) {
    library = dlopen("libappindicator3.so.1", RTLD_NOW | RTLD_LOCAL);
  }
  if (library == nullptr) return false;
  auto create = reinterpret_cast<gpointer (*)(const gchar*, const gchar*, int,
                                              const gchar*)>(
      dlsym(library, "app_indicator_new_with_path"));
  auto set_menu = reinterpret_cast<void (*)(gpointer, GtkMenu*)>(
      dlsym(library, "app_indicator_set_menu"));
  auto set_title = reinterpret_cast<void (*)(gpointer, const gchar*)>(
      dlsym(library, "app_indicator_set_title"));
  set_status = reinterpret_cast<void (*)(gpointer, int)>(
      dlsym(library, "app_indicator_set_status"));
  g_autofree gchar* icons = IconFolder();
  if (create == nullptr || set_menu == nullptr || set_title == nullptr ||
      set_status == nullptr || icons == nullptr) {
    return false;
  }
  // 0: an application's status.
  indicator = create(APPLICATION_ID, APPLICATION_ID, 0, icons);
  if (indicator == nullptr) return false;
  GtkWidget* menu = gtk_menu_new();
  open_item = Item(menu, G_CALLBACK(+[](GtkMenuItem*, gpointer) { flit_shell_reveal(); }));
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
  quit_item = Item(menu, G_CALLBACK(Quit));
  gtk_widget_show_all(menu);
  set_title(indicator, "Flit");
  set_menu(indicator, GTK_MENU(menu));
  return true;
}

bool Configure(gint64 flags) {
  polish = (flags & 4) != 0;
  notices = (flags & 2) != 0;
  hide_on_close = (flags & 1) != 0;
  if (hide_on_close && (!TrayShown() || (indicator == nullptr && !CreateIndicator()))) {
    hide_on_close = false;
  }
  if (indicator != nullptr) {
    gtk_menu_item_set_label(GTK_MENU_ITEM(open_item), Text("Otwórz Flit", "Open Flit"));
    gtk_menu_item_set_label(GTK_MENU_ITEM(quit_item), Text("Zakończ Flit", "Quit Flit"));
    set_status(indicator, hide_on_close ? 1 : 0);
  }
  if (!hide_on_close && window != nullptr && !gtk_widget_get_visible(GTK_WIDGET(window))) {
    flit_shell_reveal();
  }
  return hide_on_close == ((flags & 1) != 0);
}

// No file names, addresses, device names or codes.
const char* Body(const gchar* kind) {
  if (strcmp(kind, "verify") == 0) return Text("Porównaj kod na obu urządzeniach.", "Compare the code on both devices.");
  if (strcmp(kind, "offer") == 0) return Text("Nowy plik czeka na Twoją decyzję.", "A file is waiting for your approval.");
  if (strcmp(kind, "saved") == 0) return Text("Zapisano odebrany plik.", "Received file saved.");
  if (strcmp(kind, "sent") == 0) return Text("Odbiorca potwierdził zapis.", "The recipient confirmed the save.");
  if (strcmp(kind, "stopped") == 0) return Text("Przesyłanie zatrzymane. Sprawdź Flit.", "Transfer stopped. Check Flit.");
  if (strcmp(kind, "text") == 0) return Text("Otrzymano tekst. Otwórz Flit, aby go zobaczyć.", "A text arrived. Open Flit to see it.");
  // Sending to several devices (several.dart).
  if (strcmp(kind, "delivered") == 0) return Text("Wysłane do wszystkich wybranych urządzeń.", "Sent to all the devices you chose.");
  if (strcmp(kind, "undelivered") == 0) return Text("Nie wszędzie się udało. Otwórz Flit, aby ponowić.", "Not sent everywhere. Open Flit to try the rest again.");
  if (strcmp(kind, "test") == 0) return Text("Powiadomienia Flit są włączone.", "Flit notifications are enabled.");
  return nullptr;
}

void Answer(FlMethodCall* call, bool value) {
  g_autoptr(FlValue) result = fl_value_new_bool(value);
  fl_method_call_respond_success(call, result, nullptr);
}

void Notified(GObject* source, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GVariant) reply =
      g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, nullptr);
  if (reply != nullptr) g_variant_get(reply, "(u)", &last_notice);
  Answer(call, reply != nullptr);
}

void Notify(FlMethodCall* call, const gchar* kind) {
  const char* body = Body(kind);
  if (!notices || bus == nullptr || window == nullptr || body == nullptr) {
    Answer(call, false);
    return;
  }
  if (strcmp(kind, "test") != 0 && gtk_window_is_active(window)) {
    Answer(call, true);
    return;
  }
  g_autofree gchar* icons = IconFolder();
  g_autofree gchar* file = g_build_filename(icons != nullptr ? icons : "/", "hicolor", "128x128",
                                            "apps", APPLICATION_ID ".png", nullptr);
  g_autofree gchar* icon = g_filename_to_uri(file, nullptr, nullptr);
  GVariantBuilder actions, hints;
  g_variant_builder_init(&actions, G_VARIANT_TYPE("as"));
  g_variant_builder_add(&actions, "s", "default");
  g_variant_builder_add(&actions, "s", Text("Otwórz Flit", "Open Flit"));
  g_variant_builder_init(&hints, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&hints, "{sv}", "desktop-entry", g_variant_new_string(APPLICATION_ID));
  g_variant_builder_add(&hints, "{sv}", "suppress-sound", g_variant_new_boolean(TRUE));
  // The newest notice takes the place of the last one, like on Windows.
  g_dbus_connection_call(bus, kNotifications, kNotificationsPath, kNotifications, "Notify",
                         g_variant_new("(susssasa{sv}i)", "Flit", last_notice,
                                       icon != nullptr ? icon : APPLICATION_ID, "Flit", body,
                                       &actions, &hints, -1),
                         G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 5000, nullptr,
                         Notified, g_object_ref(call));
}

void NoticeClicked(GDBusConnection*, const gchar*, const gchar*, const gchar*, const gchar*,
                   GVariant* parameters, gpointer) {
  if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(us)"))) return;
  guint32 id = 0;
  g_variant_get(parameters, "(us)", &id, nullptr);
  if (id != 0 && id == last_notice) flit_shell_reveal();
}

// What Ctrl+V asks for: the paths of copied files, or a picture as PNG. Read
// only when the app calls, and never kept here.
constexpr guint kMostPaths = 1000;
constexpr gsize kMostImage = 64 << 20;
constexpr gint64 kMostPixels = 64 * 1000 * 1000;
// The best first. PNG comes as it is; the others are turned into one. Without
// GIF: a large one would stop the window for minutes, only to lose its animation.
constexpr const char* kPictures[] = {"image/png", "image/bmp", "image/jpeg"};

void Found(FlMethodCall* call, const char* kind, FlValue* value) {
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, kind, value);
  fl_method_call_respond_success(call, result, nullptr);
}

void Refuse(FlMethodCall* call, const char* code) {
  fl_method_call_respond_error(call, code, nullptr, nullptr, nullptr);
}

void PngReceived(GtkClipboard*, GtkSelectionData* selection, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  gint size = 0;
  const guchar* bytes = gtk_selection_data_get_data_with_length(selection, &size);
  if (bytes == nullptr || size <= 0) {
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else if (static_cast<gsize>(size) > kMostImage) {
    Refuse(call, "too-large");
  } else {
    Found(call, "image", fl_value_new_uint8_list(bytes, size));
  }
}

// Comes before the loader takes memory for the pixels. Zero stops it there. The
// newest systems decode in another program, which goes on: refused all the same.
void SizeKnown(GdkPixbufLoader* loader, gint width, gint height, gpointer too_large) {
  if (static_cast<gint64>(width) * height <= kMostPixels) return;
  *static_cast<bool*>(too_large) = true;
  gdk_pixbuf_loader_set_size(loader, 0, 0);
}

// Not gtk_clipboard_request_image, which decodes a picture of any size.
void ImageReceived(GtkClipboard*, GtkSelectionData* selection, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  gint length = 0;
  const guchar* raw = gtk_selection_data_get_data_with_length(selection, &length);
  if (raw == nullptr || length <= 0) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  // As the kind it was offered as. Chosen by the data, the decoder for GIF left
  // out above would still read one that another program calls JPEG.
  const char* kind = static_cast<const char*>(g_object_get_data(G_OBJECT(data), "kind"));
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new_with_mime_type(kind, nullptr);
  if (loader == nullptr) {
    Refuse(call, "unreadable");
    return;
  }
  bool too_large = false;
  g_signal_connect(loader, "size-prepared", G_CALLBACK(SizeKnown), &too_large);
  const bool written = gdk_pixbuf_loader_write(loader, raw, length, nullptr);
  // A loader must be closed also after an error.
  const bool whole = gdk_pixbuf_loader_close(loader, nullptr) && written;
  GdkPixbuf* stored = whole ? gdk_pixbuf_loader_get_pixbuf(loader) : nullptr;
  // A photo can lie on its side, with a note how to turn it. PNG has no such note.
  g_autoptr(GdkPixbuf) image = stored == nullptr ? nullptr : gdk_pixbuf_apply_embedded_orientation(stored);
  g_autofree gchar* bytes = nullptr;
  gsize size = 0;
  if (too_large) {
    Refuse(call, "too-large");
  } else if (image == nullptr || !gdk_pixbuf_save_to_buffer(image, &bytes, &size, "png", nullptr,
                                                            "compression", "3", nullptr)) {
    Refuse(call, "unreadable");
  } else if (size > kMostImage) {
    Refuse(call, "too-large");
  } else {
    Found(call, "image", fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(bytes), size));
  }
}

// GTK clears the place where answers arrive right after it calls back. A question
// asked inside a callback can lose its answer to that, so each one waits a turn.
GtkClipboard* Board() { return gtk_clipboard_get(GDK_SELECTION_CLIPBOARD); }

gboolean AskImage(gpointer data) {
  const char* kind = static_cast<const char*>(g_object_get_data(G_OBJECT(data), "kind"));
  gtk_clipboard_request_contents(Board(), gdk_atom_intern_static_string(kind),
                                 kind == kPictures[0] ? PngReceived : ImageReceived, data);
  return G_SOURCE_REMOVE;
}

void LookForImage(GtkClipboard*, GdkAtom* kinds, gint count, gpointer data) {
  for (const char* kind : kPictures) {
    for (gint i = 0; kinds != nullptr && i < count; i++) {
      if (kinds[i] != gdk_atom_intern_static_string(kind)) continue;
      g_object_set_data(G_OBJECT(data), "kind", const_cast<char*>(kind));
      g_idle_add(AskImage, data);
      return;
    }
  }
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  fl_method_call_respond_success(call, nullptr, nullptr);
}

gboolean AskAgain(gpointer data) {
  gtk_clipboard_request_targets(Board(), LookForImage, data);
  return G_SOURCE_REMOVE;
}

void FilesReceived(GtkClipboard*, gchar** uris, gpointer data) {
  g_autoptr(FlValue) paths = fl_value_new_list();
  guint found = 0;
  const guint count = uris == nullptr ? 0 : g_strv_length(uris);
  for (guint i = 0; i < count && count <= kMostPaths; i++) {
    g_autoptr(GFile) file = g_file_new_for_uri(uris[i]);
    // Also a place opened over the network or a phone, when it is mounted.
    g_autofree gchar* path = g_file_get_path(file);
    const bool usable = path != nullptr && g_utf8_validate(path, -1, nullptr);
    if (path != nullptr) found++;
    // An empty path makes the app say that a file cannot be opened, instead
    // of leaving it out without a word.
    fl_value_append_take(paths, fl_value_new_string(usable ? path : ""));
  }
  if (count > kMostPaths) {
    g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
    Refuse(call, "too-many");
  } else if (found == 0) {
    // Only web addresses, for example of a picture copied in a browser.
    g_idle_add(AskAgain, data);
  } else {
    g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
    Found(call, "paths", fl_value_ref(paths));
  }
}

gboolean AskFiles(gpointer data) {
  gtk_clipboard_request_uris(Board(), FilesReceived, data);
  return G_SOURCE_REMOVE;
}

void LookForFiles(GtkClipboard* board, GdkAtom* kinds, gint count, gpointer data) {
  if (kinds != nullptr && gtk_targets_include_uri(kinds, count)) {
    g_idle_add(AskFiles, data);
  } else {
    LookForImage(board, kinds, count, data);
  }
}

void Called(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* name = fl_method_call_get_name(call);
  FlValue* argument = fl_method_call_get_args(call);
  const FlValueType type = argument == nullptr ? FL_VALUE_TYPE_NULL : fl_value_get_type(argument);
  if (strcmp(name, "configure") == 0) {
    Answer(call, type == FL_VALUE_TYPE_INT && Configure(fl_value_get_int(argument)));
  } else if (strcmp(name, "notice") == 0 && type == FL_VALUE_TYPE_STRING) {
    Notify(call, fl_value_get_string(argument));
  } else if (strcmp(name, "clipboard") == 0) {
    gtk_clipboard_request_targets(Board(), LookForFiles, g_object_ref(call));
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

gboolean Closing(GtkWidget* widget, GdkEvent*, gpointer) {
  // Without a visible tray icon the button ends Flit, as people expect.
  if (!hide_on_close || quitting || !TrayShown()) return FALSE;
  gtk_widget_hide(widget);
  return TRUE;
}

}  // namespace

void flit_shell_icons() {
  g_autofree gchar* icons = IconFolder();
  if (icons != nullptr) gtk_icon_theme_append_search_path(gtk_icon_theme_get_default(), icons);
}

void flit_shell_attach(GtkWindow* target) {
  window = target;
  g_object_weak_ref(G_OBJECT(target), Forget, nullptr);
  g_signal_connect(target, "delete-event", G_CALLBACK(Closing), nullptr);
  bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return;
  g_bus_watch_name_on_connection(bus, kWatcher, G_BUS_NAME_WATCHER_FLAGS_NONE, nullptr,
                                 WatcherGone, nullptr, nullptr);
  g_dbus_connection_signal_subscribe(bus, kWatcher, kWatcher, "StatusNotifierHostUnregistered",
                                     nullptr, nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
                                     HostChanged, nullptr, nullptr);
  g_dbus_connection_signal_subscribe(bus, kWatcher, "org.freedesktop.DBus.Properties",
                                     "PropertiesChanged", nullptr, kWatcher,
                                     G_DBUS_SIGNAL_FLAGS_NONE, HostChanged, nullptr, nullptr);
  g_dbus_connection_signal_subscribe(bus, kNotifications, kNotifications, "ActionInvoked",
                                     kNotificationsPath, nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
                                     NoticeClicked, nullptr, nullptr);
}

void flit_shell_bind(FlView* view) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel = fl_method_channel_new(fl_engine_get_binary_messenger(fl_view_get_engine(view)),
                                  "pl.majestic.most/desktop", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, Called, nullptr, nullptr);
  // desktop_drop asks for plain text before a list of files, and then loses names
  // with # or %. Only files can be dropped on Flit, so take only the list.
  g_autoptr(GtkTargetList) files = gtk_target_list_new(nullptr, 0);
  gtk_target_list_add_uri_targets(files, 0);
  gtk_drag_dest_set_target_list(GTK_WIDGET(view), files);
}

void flit_shell_reveal() {
  if (window == nullptr) return;
  gtk_widget_show(GTK_WIDGET(window));
  gtk_window_deiconify(window);
  guint32 when = GDK_CURRENT_TIME;
#ifdef GDK_WINDOWING_X11
  // Without the time of the click, X11 desktops keep the window behind.
  GdkWindow* surface = gtk_widget_get_window(GTK_WIDGET(window));
  if (surface != nullptr && GDK_IS_X11_WINDOW(surface)) {
    gdk_window_set_events(surface, static_cast<GdkEventMask>(gdk_window_get_events(surface) |
                                                             GDK_PROPERTY_CHANGE_MASK));
    when = gdk_x11_get_server_time(surface);
  }
#endif
  gtk_window_present_with_time(window, when);
}
