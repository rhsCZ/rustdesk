// Which cleanup removes a tap from the system list once its run loop has stopped?
#include <ApplicationServices/ApplicationServices.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>
static CFRunLoopRef rl;
static CGEventRef cb(CGEventTapProxy p, CGEventType t, CGEventRef e, void *u) { return e; }
static void list(const char *w) {
  CGEventTapInformation t[128]; uint32_t n = 0, all = 0, on = 0; CGGetEventTapList(128, t, &n);
  for (uint32_t i = 0; i < n; i++) if (t[i].tappingProcess == getpid()) { all++; on += t[i].enabled; }
  printf("%s: %u taps, %u enabled\n", w, all, on);
}
static void *run(void *a) {
  long mode = (long)a;
  CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, CGEventMaskBit(kCGEventKeyDown), cb, NULL);
  CFRunLoopSourceRef s = CFMachPortCreateRunLoopSource(NULL, tap, 0);
  rl = CFRunLoopGetCurrent(); CFRunLoopAddSource(rl, s, kCFRunLoopCommonModes); CGEventTapEnable(tap, true); CFRunLoopRun();
  if (mode >= 1) CFRunLoopSourceInvalidate(s);
  if (mode == 2) CFMachPortInvalidate(tap);
  if (mode >= 1) { CFRelease(s); printf("  retain count of the tap before release: %ld\n", (long)CFGetRetainCount(tap)); CFRelease(tap); }
  return NULL;
}
int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  const char *n[] = {"no cleanup (master)", "invalidate source + release (PR 29)", "also CFMachPortInvalidate"};
  for (long m = 2; m >= 0; m--) { pthread_t t; pthread_create(&t, NULL, run, (void *)m); sleep(1); list("  running"); CFRunLoopStop(rl); pthread_join(t, NULL); sleep(1); list(n[m]); }
  return 0;
}
