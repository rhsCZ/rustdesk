#!/bin/bash
# Last step of the job: lock the screen (a runner cannot be unlocked) and watch the tap state.
set -u
cat > lock.swift <<'S'
import Foundation
let h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW)
typealias F = @convention(c) () -> Int32
print("lock", unsafeBitCast(dlsym(h, "SACLockScreenImmediate"), to: F.self)())
S
swiftc -o lock lock.swift || exit 0
mkfifo in; ./victim-base < in > out/lock-victim.log 2>&1 & V=$!
exec 3> in; sleep 2
echo "before: $(echo "taps $V" | ./ev)"
./lock; sleep 4
ioreg -n Root -d1 | grep -o '"CGSSessionScreenIsLocked"=[A-Za-z]*'
echo "locked: $(echo "taps $V" | ./ev)"
for i in 1 2 3; do echo "key 0" | ./ev >/dev/null; sleep 0.3; done; sleep 2
echo "locked, 3 keys typed: $(echo "taps $V" | ./ev)"; cat out/lock-victim.log
kill $V
