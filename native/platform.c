#define _XOPEN_SOURCE 700
#include <lean/lean.h>
#include <errno.h>
#include <limits.h>
#include <locale.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/statvfs.h>
#include <termios.h>
#include <unistd.h>
#include <wchar.h>

static lean_object *system_error(int code) {
  return lean_io_result_mk_error(lean_mk_io_error_other_error(code, lean_mk_string(strerror(code))));
}

static lean_object *nat_pair(uint64_t first, uint64_t second) {
  lean_object *pair = lean_alloc_ctor(0, 2, 0);
  lean_ctor_set(pair, 0, lean_uint64_to_nat(first));
  lean_ctor_set(pair, 1, lean_uint64_to_nat(second));
  return lean_io_result_mk_ok(pair);
}

lean_object *leantop_units(void) {
  long page = sysconf(_SC_PAGESIZE);
  long ticks = sysconf(_SC_CLK_TCK);
  if (page <= 0 || ticks <= 0) return system_error(EINVAL);
  return nat_pair(page, ticks);
}

lean_object *leantop_root_space(void) {
  struct statvfs space;
  if (statvfs("/", &space) < 0) return system_error(errno);
  return nat_pair((space.f_blocks - space.f_bfree) * (uint64_t)space.f_frsize,
                  space.f_blocks * (uint64_t)space.f_frsize);
}

lean_object *leantop_size(void) {
  struct winsize size;
  if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) < 0) return system_error(errno);
  return nat_pair(size.ws_col, size.ws_row);
}

/* Only the foreground input scope owns the terminal and process signal dispositions. */
static atomic_flag active = ATOMIC_FLAG_INIT;
static volatile sig_atomic_t closing;
static volatile sig_atomic_t suspending;

static void terminal_signal(int signal) {
  if (signal == SIGTSTP) suspending = 1;
  else closing = 1;
}

static int set_input(const struct termios *mode) {
  int result;
  do {
    result = tcsetattr(STDIN_FILENO, TCSANOW, mode);
  } while (result < 0 && errno == EINTR);
  return result;
}

lean_object *leantop_input_mode(lean_obj_arg action) {
  if (atomic_flag_test_and_set(&active)) {
    lean_dec(action);
    return system_error(EBUSY);
  }
  struct termios original;
  const int signals[] = {SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGTSTP};
  struct sigaction saved[sizeof(signals) / sizeof(signals[0])];
  struct sigaction handler = {0};
  handler.sa_handler = terminal_signal;
  sigemptyset(&handler.sa_mask);
  size_t installed = 0;
  int error = 0;
  lean_object *result = NULL;
  closing = suspending = 0;

  if (tcgetattr(STDIN_FILENO, &original) < 0) { error = errno; goto cleanup; }
  for (; installed < sizeof(signals) / sizeof(signals[0]); ++installed) {
    if (sigaction(signals[installed], &handler, &saved[installed]) < 0) {
      error = errno;
      goto cleanup;
    }
  }
  struct termios mode = original;
  mode.c_lflag &= ~(ICANON | ECHO | IEXTEN);
  mode.c_iflag &= ~(IXON | ICRNL);
  mode.c_cc[VMIN] = 1;
  mode.c_cc[VTIME] = 0;
  if (set_input(&mode) < 0) { error = errno; goto cleanup; }
  result = lean_apply_2(action, lean_box(0), lean_box(0));
  if (set_input(&original) < 0) error = errno;

cleanup:
  if (!result) lean_dec(action);
  while (installed > 0) {
    --installed;
    if (sigaction(signals[installed], &saved[installed], NULL) < 0 && !error) error = errno;
  }
  atomic_flag_clear(&active);
  if (error && (!result || lean_io_result_is_ok(result))) {
    if (result) lean_dec(result);
    return system_error(error);
  }
  return result;
}

lean_object *leantop_input(uint32_t timeout_ms) {
  struct pollfd fd = {.fd = STDIN_FILENO, .events = POLLIN};
  int ready = 0;
  if (!closing && !suspending) ready = poll(&fd, 1, timeout_ms > INT_MAX ? INT_MAX : (int)timeout_ms);
  if (closing) return lean_io_result_mk_ok(lean_box(2));
  if (suspending) return lean_io_result_mk_ok(lean_box(3));
  if (ready < 0 && errno != EINTR) return system_error(errno);
  if (ready <= 0) return lean_io_result_mk_ok(lean_box(1));
  uint8_t byte;
  ssize_t count = read(fd.fd, &byte, 1);
  if (count < 0 && errno == EINTR) return lean_io_result_mk_ok(lean_box(1));
  if (count < 0) return system_error(errno);
  if (!count) return lean_io_result_mk_ok(lean_box(2));
  lean_object *event = lean_alloc_ctor(0, 0, 1);
  lean_ctor_set_uint8(event, 0, byte);
  return lean_io_result_mk_ok(event);
}

lean_object *leantop_suspend(void) {
  if (raise(SIGSTOP) != 0) return system_error(errno);
  return lean_io_result_mk_ok(lean_box(0));
}

/* A fixed UTF-8 locale makes cell measurement independent of process locale changes. */
static locale_t cell_locale;
static pthread_once_t locale_once = PTHREAD_ONCE_INIT;
static void init_cell_locale(void) {
  cell_locale = newlocale(LC_CTYPE_MASK, "C.UTF-8", (locale_t)0);
  if (!cell_locale) cell_locale = newlocale(LC_CTYPE_MASK, "", (locale_t)0);
}

uint32_t leantop_char_width(uint32_t codepoint) {
  if (codepoint >= 32 && codepoint < 127) return 1;
  pthread_once(&locale_once, init_cell_locale);
  locale_t previous = cell_locale ? uselocale(cell_locale) : (locale_t)0;
  int cells = wcwidth((wchar_t)codepoint);
  if (previous) uselocale(previous);
  return cells > 0 ? (uint32_t)cells : 0;
}
