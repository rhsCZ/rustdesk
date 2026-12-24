// When does macOS send TapDisabledByUserInput / TapDisabledByTimeout? One own active tap, one run loop.
#include <Carbon/Carbon.h>
#include <ApplicationServices/ApplicationServices.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static CFMachPortRef tap; static volatile int stall_ms; static volatile int seen;
static CGEventRef cb(CGEventTapProxy p, CGEventType t, CGEventRef e, void *u) {
  if (t == kCGEventTapDisabledByTimeout) { printf("  callback: TapDisabledByTimeout event=%s\n", e ? "non-null" : "NULL"); return e; }
  if (t == kCGEventTapDisabledByUserInput) { printf("  callback: TapDisabledByUserInput event=%s\n", e ? "non-null" : "NULL"); return e; }
  if (t == kCGEventKeyDown) seen++;
  if (stall_ms) { int m = stall_ms; stall_ms = 0; usleep(m * 1000); }
  return t == kCGEventKeyDown || t == kCGEventKeyUp ? NULL : e;
}
static void *run(void *a) {
  tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
    CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp), cb, NULL);
  if (!tap) { printf("no tap\n"); _exit(1); }
  CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopCommonModes);
  CGEventTapEnable(tap, true); CFRunLoopRun(); return NULL;
}
static void type(int n) {
  CGEventSourceRef s = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
  for (int i = 0; i < n; i++) for (int d = 1; d >= 0; d--) {
    CGEventRef e = CGEventCreateKeyboardEvent(s, 0, d); CGEventPost(kCGHIDEventTap, e); CFRelease(e); usleep(30000); }
}
static void state(const char *w) { seen = 0; type(5); usleep(500000); printf("%s: enabled=%d keys=%d/5\n", w, CGEventTapIsEnabled(tap), seen); }
int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  pthread_t th; pthread_create(&th, NULL, run, NULL); sleep(1);
  state("start");
  printf("- the process disables its own tap\n"); CGEventTapEnable(tap, false); usleep(300000); state("after self-disable");
  CGEventTapEnable(tap, true); usleep(300000); state("after self-enable");
  printf("- secure event input on\n"); EnableSecureEventInput(); usleep(300000); state("during secure input");
  DisableSecureEventInput(); usleep(300000); state("after secure input");
  int ms[] = {200, 500, 750, 900, 1000, 1100, 1250, 1500, 2000, 3000};
  for (unsigned i = 0; i < sizeof ms / sizeof *ms; i++) {
    printf("- callback stalls %d ms\n", ms[i]); stall_ms = ms[i]; type(1); usleep(ms[i] * 1000 + 700000);
    state("after stall"); CGEventTapEnable(tap, true); usleep(300000);
  }
  return 0;
}
