#!/bin/sh
# Lefuttatja a függő migrációkat, STOCKFLOW_SEED_DEMO=1 esetén üres adatbázisba
# betölti a demóadatokat, majd elindítja az API-t.
set -e

bin/stockflow migrate

if [ "${STOCKFLOW_SEED_DEMO:-0}" = "1" ]; then
  # A seed nem nyúl olyan adatbázishoz, amelyben már vannak felhasználók, így
  # újraindításkor a meglévő adatok megmaradnak.
  bin/stockflow seed || echo "Demo data not loaded (see above); keeping the existing data."
fi

exec "$@"
