#!/bin/bash
# cpu.sh: CPU seconds (user + system, reaped children included) the RustDesk processes of this container have used so far
awk '$2 == "(rustdesk)" { s += $14 + $15 + $16 + $17 } END { printf "%.2f\n", s / 100 }' /proc/[0-9]*/stat 2>/dev/null
