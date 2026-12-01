#!/bin/bash
log() {
  if [ -n "${FAKE_DAEMON_LOG}" ]; then
    echo "$1" >> "${FAKE_DAEMON_LOG}"
  fi
}

case "${FAKE_DAEMON_MODE}" in
  never-connect)
    log "start $*"
    exec sleep 30
    ;;
  exit-early)
    echo "Error: could not start the daemon"
    exit 3
    ;;
esac

log "start $*"

if [ "${FAKE_DAEMON_MODE}" = "crash" ]; then
  starts=$(grep -c '^start' "${FAKE_DAEMON_LOG}")
  if [ "${starts}" -le "${FAKE_DAEMON_CRASHES}" ]; then
    ( sleep 0.5; kill -9 $$ ) >/dev/null 2>&1 &
  fi
fi

echo '[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]'

IPHONE='{"id":"sim-1","name":"iPhone 17","platform":"ios","emulator":true,"category":"mobile","platformType":"ios","ephemeral":true,"emulatorId":"apple_ios_simulator"}'
CHROME='{"id":"chrome","name":"Chrome","platform":"web-javascript","emulator":false,"category":"web","platformType":"web","ephemeral":false}'
PIXEL='{"id":"emulator-5554","name":"Pixel 8","platform":"android-arm64","emulator":true,"category":"mobile","platformType":"android","ephemeral":true,"emulatorId":"Pixel_8"}'

while IFS= read -r line; do
  request_id=$(printf '%s' "$line" | sed -E 's/.*"id":([0-9]+).*/\1/')
  case "$line" in
    *'"daemon.shutdown"'*)
      log "daemon.shutdown"
      echo '[{"id":'"${request_id}"'}]'
      exit 0
      ;;
    *'"device.enable"'*)
      log "device.enable"
      enables=$(grep -c '^device.enable$' "${FAKE_DAEMON_LOG}")
      if [ "${enables}" = "${FAKE_DAEMON_FAIL_ENABLE_AT}" ]; then
        echo '[{"id":'"${request_id}"',"error":"Device discovery unavailable"}]'
      else
        echo '[{"id":'"${request_id}"'}]'
      fi
      ;;
    *'"device.disable"'*)
      log "device.disable"
      echo '[{"id":'"${request_id}"'}]'
      ;;
    *'"device.getDevices"'*)
      log "device.getDevices"
      echo '[{"id":'"${request_id}"',"result":['"${IPHONE}"','"${CHROME}"']}]'
      if [ "${FAKE_DAEMON_VARIANT}" != "alt" ]; then
        echo '[{"event":"device.added","params":'"${PIXEL}"'}]'
        echo '[{"event":"device.removed","params":'"${CHROME}"'}]'
      fi
      ;;
    *'"emulator.getEmulators"'*)
      log "emulator.getEmulators"
      echo '[{"id":'"${request_id}"',"result":[{"id":"Pixel_8","name":"Pixel 8","category":"mobile","platformType":"android"},{"id":"apple_ios_simulator","name":"iOS Simulator","category":"mobile","platformType":"ios"}]}]'
      ;;
    *'"emulator.launch"'*)
      log "emulator.launch ${line}"
      case "$line" in
        *'"emulatorId":"Broken"'*)
          echo '[{"id":'"${request_id}"',"error":"Emulator not found","trace":"#0 main"}]'
          ;;
        *)
          echo '[{"id":'"${request_id}"'}]'
          ;;
      esac
      ;;
  esac
done
