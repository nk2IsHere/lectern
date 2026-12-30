#include "term_signal.h"

#include <fcntl.h>
#include <glib-unix.h>
#include <signal.h>
#include <unistd.h>

#include <cerrno>

namespace {

// Longer than the limit of a normal end (my_application.cc).
constexpr unsigned kMostSeconds = 5;

int g_pipe[2] = {-1, -1};
GSourceFunc g_ask = nullptr;

// Only calls that a signal handler may make. The kernel ends the process at
// the alarm, also when no thread of it runs any more.
void on_term(int) {
  const int had = errno;
  alarm(kMostSeconds);
  const char byte = 0;
  [[maybe_unused]] const ssize_t sent = write(g_pipe[1], &byte, 1);
  errno = had;
}

gboolean asked(gint, GIOCondition, gpointer data) {
  g_ask(data);
  return G_SOURCE_REMOVE;
}

}  // namespace

void on_term_signal(GSourceFunc ask, gpointer data) {
  if (pipe2(g_pipe, O_CLOEXEC | O_NONBLOCK) != 0) return;
  g_ask = ask;
  g_unix_fd_add(g_pipe[0], G_IO_IN, asked, data);
  // The program that started the player can have changed both for its children.
  signal(SIGALRM, SIG_DFL);
  sigset_t set;
  sigemptyset(&set);
  sigaddset(&set, SIGALRM);
  sigaddset(&set, SIGTERM);
  pthread_sigmask(SIG_UNBLOCK, &set, nullptr);
  struct sigaction action = {};
  action.sa_handler = on_term;
  sigemptyset(&action.sa_mask);
  // The first signal gives the next one its default action back, the end.
  action.sa_flags = SA_RESETHAND | SA_RESTART;
  sigaction(SIGTERM, &action, nullptr);
}
