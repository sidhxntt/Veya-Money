#!/usr/bin/env bash
# Prints the UDID of the simulator named $1, preferring one that's already booted.
# Two simulators can share a name, and simctl then picks either one by name.
xcrun simctl list devices available \
    | grep -F "    $1 (" \
    | awk '/\(Booted\)/ { print; found = 1; exit } !first { first = $0 } END { if (!found && first) print first }' \
    | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' | head -1
