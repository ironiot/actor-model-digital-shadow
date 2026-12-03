#!/usr/bin/bash

trap "trap - SIGINT SIGTERM; kill -- -$$" SIGINT SIGTERM

source .env
export ERL_FLAGS="+B c"

epmd -daemon
(cd realtime_fetcher && TRANSLINK_API_KEY=$TRANSLINK_API_KEY mix start) &
sleep 3
(cd database && mix start) &
sleep 3
(cd api && mix phx.server) &

wait
