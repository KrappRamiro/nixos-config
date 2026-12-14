#!/bin/sh
# The model server is on the host's loopback, which rootless Docker cannot
# reach: forward 127.0.0.1:5890 to the Unix socket that bridge.sh serves.
if [ -S /run/llm/llm.sock ]; then
  socat TCP-LISTEN:5890,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:/run/llm/llm.sock &
fi
exec "$@"
