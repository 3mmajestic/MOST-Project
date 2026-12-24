#ifndef FLIT_SHELL_H_
#define FLIT_SHELL_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Tray icon and notifications of the one Flit window, behind the same channel
// as on Windows (most_shell.h). Everything runs on the GTK thread.

// Before the window gets its Flutter view: the close button has to reach Flit
// before the view, which would end the app.
void flit_shell_attach(GtkWindow* window);

// Answers the app's calls.
void flit_shell_bind(FlView* view);

// Shows the window and brings it to the front.
void flit_shell_reveal();

// The icons shipped next to the program, for a copy that is not installed.
void flit_shell_icons();

#endif  // FLIT_SHELL_H_
