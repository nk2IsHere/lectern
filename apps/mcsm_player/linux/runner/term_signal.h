#ifndef RUNNER_TERM_SIGNAL_H_
#define RUNNER_TERM_SIGNAL_H_

#include <glib.h>

// Runs [ask] with [data] on the main loop at the first SIGTERM, such as from a
// logout or a script. A process whose main loop hangs ends 5 seconds later. A
// second SIGTERM ends it at once. Call it once, on the main thread.
void on_term_signal(GSourceFunc ask, gpointer data);

#endif  // RUNNER_TERM_SIGNAL_H_
