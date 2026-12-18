#!/bin/bash
# Runs the test suites when asked, so tests can be started without typing each command.
#
# Start it once from the client folder and leave it running:
#     ./scripts/test-runner.sh
#
# It waits for a request file (.build/test-request) and then runs ONE of two fixed commands:
#     app            -> make test-app                 (all iPhone unit tests, on the simulator)
#     app <Suite>    -> make test-app ONLY=<Suite>    (one suite; letters and digits only)
#     server         -> npm test in ../server         (needs the backend's database: make up)
# Nothing else can be run through it. Output goes to .build/test-output.log, and the result
# (exit code) to .build/test-done. Stop it with Ctrl-C.

cd "$(dirname "$0")/.." || exit 1
mkdir -p .build
REQUEST=.build/test-request
OUTPUT=.build/test-output.log
DONE=.build/test-done

echo "Test runner ready. Waiting for requests. Ctrl-C to stop."
while true; do
  if [ -f "$REQUEST" ]; then
    kind=$(awk 'NR==1 {print $1}' "$REQUEST")
    suite=$(awk 'NR==1 {print $2}' "$REQUEST" | tr -cd 'A-Za-z0-9')
    rm -f "$REQUEST" "$DONE"
    started=$(date '+%H:%M:%S')
    case "$kind" in
      app)
        echo "[$started] iPhone tests ${suite:+($suite)}"
        if [ -n "$suite" ]; then make test-app ONLY="$suite" > "$OUTPUT" 2>&1; else make test-app > "$OUTPUT" 2>&1; fi
        code=$?
        ;;
      server)
        echo "[$started] server tests"
        (cd ../server && npm test) > "$OUTPUT" 2>&1
        code=$?
        ;;
      *)
        echo "unknown request: $kind" > "$OUTPUT"
        code=64
        ;;
    esac
    echo "$code" > "$DONE"
    echo "[$(date '+%H:%M:%S')] finished with exit code $code"
  fi
  sleep 2
done
