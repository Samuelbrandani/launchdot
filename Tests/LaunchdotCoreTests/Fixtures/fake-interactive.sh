#!/bin/bash
mode="$1"
if [ ! -t 0 ]; then
  echo "stdin is not a tty"
  exit 2
fi
stty -isig -icanon -echo min 1
echo "args: ${*:2}"
echo "Starting Metro Bundler"
sleep 0.2
case "$mode" in
  vite)
    printf '  \033[32m➜\033[39m  \033[1mLocal\033[22m:   \033[36mhttp://localhost:\033[1m5173\033[22m/\033[39m\n'
    ;;
  silent)
    ;;
  *)
    echo "Logs for your project will appear below. Press Ctrl+C to exit."
    ;;
esac
while true; do
  key=$(dd bs=1 count=1 2>/dev/null | od -An -tx1 | tr -d ' ')
  case "$key" in
    72) echo "key:r" ;;
    52) echo "key:R" ;;
    03) echo "key:ctrl-c"; exit 0 ;;
    "") exit 0 ;;
  esac
done
