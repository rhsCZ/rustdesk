// lat <seconds>: posts a mouse move every 100 ms and a key every second, and measures when each one
// comes out behind all session taps, i.e. how long the whole system's input is held up.
#include <ApplicationServices/ApplicationServices.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/time.h>
#define N 100000
static double sent[N], got[N]; static int kind[N];
static double now(void) { struct timeval t; gettimeofday(&t, NULL); return t.tv_sec + t.tv_usec / 1e6; }
static CGEventRef cb(CGEventTapProxy p, CGEventType t, CGEventRef e, void *u) {
  long long d = CGEventGetIntegerValueField(e, kCGEventSourceUserData);
  if (d >= 7000000 && d < 7000000 + N && !got[d - 7000000]) got[d - 7000000] = now();
  return e;
}
static void *run(void *a) {
  CFMachPortRef tap = CGEventTapCreate(kCGAnnotatedSessionEventTap, kCGTailAppendEventTap, kCGEventTapOptionListenOnly,
    CGEventMaskBit(kCGEventMouseMoved) | CGEventMaskBit(kCGEventKeyDown), cb, NULL);
  if (!tap) { printf("no tap\n"); exit(1); }
  CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopCommonModes);
  CGEventTapEnable(tap, true); CFRunLoopRun(); return NULL;
}
int main(int c, char **v) {
  setvbuf(stdout, NULL, _IONBF, 0);
  int secs = atoi(v[1]), n = 0; pthread_t th; pthread_create(&th, NULL, run, NULL); usleep(500000);
  CGEventSourceRef s = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
  double t0 = now();
  while (now() - t0 < secs) {
    kind[n] = n % 10 == 9;
    CGEventRef e = kind[n] ? CGEventCreateKeyboardEvent(s, 0, true) : CGEventCreateMouseEvent(s, kCGEventMouseMoved, CGPointMake(400 + n % 100, 300), 0);
    CGEventSetIntegerValueField(e, kCGEventSourceUserData, 7000000 + n);
    sent[n] = now(); CGEventPost(kCGHIDEventTap, e); CFRelease(e);
    if (kind[n]) { e = CGEventCreateKeyboardEvent(s, 0, false); CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
    n++; usleep(100000);
  }
  sleep(5);
  double worst = 0, stalled = 0; int late = 0, lost_m = 0, lost_k = 0, keys = 0, bursts = 0, prev = 0;
  for (int i = 0; i < n; i++) {
    keys += kind[i];
    if (!got[i]) { if (kind[i]) lost_k++; else lost_m++; continue; }
    double d = got[i] - sent[i]; if (d > worst) worst = d;
    int l = d > 0.3; if (l) { late++; stalled += 0.1; if (!prev) { bursts++; if (bursts <= 12) printf("  held up at +%.1f s for %.2f s\n", sent[i] - t0, d); } } prev = l;
  }
  printf("events=%d worst_delay=%.2fs late(>0.3s)=%d hold-ups=%d mouse_lost=%d keys_passed=%d/%d\n", n, worst, late, bursts, lost_m, keys - lost_k, keys);
  return 0;
}
