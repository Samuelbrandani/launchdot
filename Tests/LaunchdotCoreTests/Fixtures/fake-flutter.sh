#!/bin/bash
device="$4"
echo "Launching lib/main.dart on ${device} in debug mode..."
echo '[{"event":"daemon.connected","params":{"version":"0.6.1","pid":1}}]'
echo '[{"event":"app.start","params":{"appId":"app-1","deviceId":"'"${device}"'","directory":"/tmp/demo","supportsRestart":true,"launchMode":"run","mode":"debug"}}]'
echo '[{"event":"app.progress","params":{"appId":"app-1","id":"1","progressId":null,"message":"Running Xcode build...","finished":false}}]'
if [ "${FAKE_FLUTTER_FAIL}" = "1" ]; then
  echo '[{"event":"daemon.logMessage","params":{"level":"error","message":"Error (Xcode): Build failed"}}]'
  exit 1
fi
echo '[{"event":"app.progress","params":{"appId":"app-1","id":"1","progressId":null,"message":"Xcode build done.","finished":true}}]'
echo '[{"event":"app.started","params":{"appId":"app-1"}}]'
while IFS= read -r line; do
  request_id=$(printf '%s' "$line" | sed -E 's/.*"id":([0-9]+).*/\1/')
  case "$line" in
    *'"app.restart"'*)
      echo '[{"event":"app.progress","params":{"appId":"app-1","id":"2","progressId":"hot.reload","message":"Performing hot reload...","finished":false}}]'
      echo 'Reloaded 1 of 812 libraries in 312ms.'
      echo '[{"id":'"${request_id}"',"result":{"code":0,"message":""}}]'
      ;;
    *'"app.stop"'*)
      echo '[{"id":'"${request_id}"',"result":true}]'
      echo '[{"event":"app.stop","params":{"appId":"app-1"}}]'
      exit 0
      ;;
  esac
done
