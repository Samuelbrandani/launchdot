#!/bin/bash
device="$4"
total="${FLOOD_LINES:-200000}"
echo '[{"event":"app.start","params":{"appId":"app-1","deviceId":"'"${device}"'","directory":"/tmp/demo","supportsRestart":true}}]'
awk -v total="$total" 'BEGIN {
  for (i = 0; i < total; i++) {
    if (i % 10 == 0) {
      printf "[{\"event\":\"app.log\",\"params\":{\"appId\":\"app-1\",\"log\":\"flutter: structured line %d\",\"error\":false}}]\n", i
    } else {
      printf "flutter: plain log line %d with some typical payload to give it a realistic width\n", i
    }
  }
}'
echo '[{"event":"app.started","params":{"appId":"app-1"}}]'
exit 0
