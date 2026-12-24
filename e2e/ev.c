// ev: posts HID events and lists event taps, one command per stdin line, one reply line each.
#include <Carbon/Carbon.h>
#include <ApplicationServices/ApplicationServices.h>
#include <mach/mach.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>
#include <errno.h>

static CGEventSourceRef src;
static void key(int code, int down, unsigned long long flags, int mod) {
  CGEventRef e = CGEventCreateKeyboardEvent(src, (CGKeyCode)code, down);
  if (mod) CGEventSetType(e, kCGEventFlagsChanged);
  CGEventSetFlags(e, flags | 0x100);
  CGEventPost(kCGHIDEventTap, e);
  CFRelease(e);
}
static void mouse(CGEventType t, double x, double y) {
  CGEventRef e = CGEventCreateMouseEvent(src, t, CGPointMake(x, y), kCGMouseButtonLeft);
  CGEventPost(kCGHIDEventTap, e);
  CFRelease(e);
}
static void taps(int pid) {
  CGEventTapInformation t[128]; uint32_t n = 0;
  CGGetEventTapList(128, t, &n);
  printf("taps");
  for (uint32_t i = 0; i < n; i++) if (pid == 0 || t[i].tappingProcess == pid)
    printf(" [pid=%d enabled=%d options=%d point=%d mask=0x%llx]", t[i].tappingProcess, t[i].enabled, t[i].options, t[i].tapPoint, (unsigned long long)t[i].eventsOfInterest);
  printf("\n");
}
// Suspends only the main thread, as a busy UI thread would look to the event tap thread.
static void stallmain(int pid, int ms) {
  task_t task; kern_return_t k = task_for_pid(mach_task_self(), pid, &task);
  if (k) { printf("stallmain task_for_pid: %s\n", mach_error_string(k)); return; }
  thread_act_array_t th; mach_msg_type_number_t n;
  k = task_threads(task, &th, &n);
  if (k) { printf("stallmain task_threads: %s\n", mach_error_string(k)); return; }
  k = thread_suspend(th[0]); usleep(ms * 1000); kern_return_t r = thread_resume(th[0]);
  printf("stallmain threads=%u suspend=%s resume=%s\n", n, mach_error_string(k), mach_error_string(r));
}
int main(void) {
  src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
  char l[256];
  while (fgets(l, sizeof l, stdin)) {
    char c[32] = ""; long a = 0, b = 0; unsigned long long f = 0;
    if (sscanf(l, "%31s", c) != 1) continue;
    const char *r = l + strlen(c) + (l[0] ? 1 : 0);
    if (!strcmp(c, "key")) { sscanf(r, "%li %lli", &a, &f); key(a, 1, f, 0); usleep(30000); key(a, 0, f, 0); printf("ok\n"); }
    else if (!strcmp(c, "kd")) { sscanf(r, "%li %lli", &a, &f); key(a, 1, f, 0); printf("ok\n"); }
    else if (!strcmp(c, "ku")) { sscanf(r, "%li %lli", &a, &f); key(a, 0, f, 0); printf("ok\n"); }
    else if (!strcmp(c, "md")) { sscanf(r, "%li %lli", &a, &f); key(a, 1, f, 1); printf("ok\n"); }
    else if (!strcmp(c, "mu")) { sscanf(r, "%li %lli", &a, &f); key(a, 0, f, 1); printf("ok\n"); }
    else if (!strcmp(c, "move")) { double x = 0, y = 0; sscanf(r, "%lf %lf", &x, &y); mouse(kCGEventMouseMoved, x, y); printf("ok\n"); }
    else if (!strcmp(c, "click")) { double x = 0, y = 0; sscanf(r, "%lf %lf", &x, &y); mouse(kCGEventMouseMoved, x, y); usleep(80000); mouse(kCGEventLeftMouseDown, x, y); usleep(80000); mouse(kCGEventLeftMouseUp, x, y); printf("ok\n"); }
    else if (!strcmp(c, "taps")) { sscanf(r, "%li", &a); taps((int)a); }
    else if (!strcmp(c, "stallmain")) { sscanf(r, "%li %li", &a, &b); stallmain((int)a, (int)b); }
    else if (!strcmp(c, "secure")) { sscanf(r, "%li", &a); OSStatus s = a ? EnableSecureEventInput() : DisableSecureEventInput(); printf("secure %d\n", (int)s); }
    else printf("?\n");
    fflush(stdout);
  }
  return 0;
}
