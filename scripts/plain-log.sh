#!/bin/sh
# A build's log with the terminal's codes taken out: the colours (ESC [ ... m)
# and the links (ESC ] 8 ; ; url ESC \). The Swift 6.4 toolchain writes them into
# a file too, between "file:1:2: " and "warning:", where a pattern that counts
# warnings or errors does not see past them. Every script that counts reads
# the log through this one.
#
#   scripts/plain-log.sh <log>...
LC_ALL=C exec awk '{ gsub(/\033\[[0-9;]*[A-Za-z]/, ""); gsub(/\033\]8;[^\033\007]*(\033\\|\007)/, ""); print }' "$@"
