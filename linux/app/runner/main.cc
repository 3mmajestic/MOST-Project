#include <unistd.h>

#include <cstdio>

#include "my_application.h"

int main(int argc, char** argv) {
  g_autoptr(MyApplication) app = my_application_new();
  const int status = g_application_run(G_APPLICATION(app), argc, argv);
  // The app has said goodbye. Flutter's drawing thread still runs, and cleaning
  // up the graphics libraries under it would crash, so end without that.
  fflush(nullptr);
  _exit(status);
}
