#!/bin/sh
# Applies pending migrations, loads the demo data into an empty database
# when STOCKFLOW_SEED_DEMO=1, then starts the API.
set -e

bin/stockflow migrate

if [ "${STOCKFLOW_SEED_DEMO:-0}" = "1" ]; then
  # The seed refuses to touch a database that already has users.
  bin/stockflow seed || echo "Demo data not loaded (see above); keeping the existing data."
fi

exec "$@"
