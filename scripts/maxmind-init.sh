#!/bin/sh
set -euo

: "${MAXMIND_ACCOUNT_ID:=}"
: "${MAXMIND_LICENSE_KEY:=}"
: "${MAXMIND_DB_PATH:=/app/data/geoip/GeoLite2-City.mmdb}"
# Re-download the DB when it is missing or older than this many days.
# The volume is persistent, so without this the DB would never refresh.
# Set to a non-positive value to disable refresh (keep whatever exists).
: "${MAXMIND_MAX_AGE_DAYS:=7}"

DB_DIR=$(dirname "$MAXMIND_DB_PATH")
TMPDIR=$(mktemp -d)

# Fresh = file exists and (refresh disabled OR not older than MAXMIND_MAX_AGE_DAYS)
db_is_fresh() {
  [ -f "$MAXMIND_DB_PATH" ] || return 1
  [ "$MAXMIND_MAX_AGE_DAYS" -gt 0 ] || return 0
  [ -z "$(find "$MAXMIND_DB_PATH" -mtime +"$MAXMIND_MAX_AGE_DAYS" 2>/dev/null)" ]
}

if db_is_fresh; then
  echo "MaxMind DB present and fresh (< ${MAXMIND_MAX_AGE_DAYS}d) at $MAXMIND_DB_PATH"
else
  if [ -n "$MAXMIND_ACCOUNT_ID" ] && [ -n "$MAXMIND_LICENSE_KEY" ]; then
    echo "Downloading MaxMind DB to $MAXMIND_DB_PATH"
    mkdir -p "$DB_DIR"
    # Temporarily disable 'exit on error' so we can handle failures gracefully
    set +e
    curl -sSL -u "${MAXMIND_ACCOUNT_ID}:${MAXMIND_LICENSE_KEY}" \
      'https://download.maxmind.com/geoip/databases/GeoLite2-City/download?suffix=tar.gz' \
      -o "$TMPDIR/maxmind.tar.gz"
    CURL_EXIT=$?

    if [ "$CURL_EXIT" -ne 0 ]; then
      echo "Failed to download MaxMind DB (curl exit $CURL_EXIT); continuing without MaxMind"
    else
      tar -xzf "$TMPDIR/maxmind.tar.gz" -C "$TMPDIR"
      TAR_EXIT=$?

      if [ "$TAR_EXIT" -ne 0 ]; then
        echo "Failed to extract MaxMind DB archive (tar exit $TAR_EXIT); continuing without MaxMind"
      else
        MMDB_FILE=$(find "$TMPDIR" -type f -name '*.mmdb' -print -quit)

        if [ -z "$MMDB_FILE" ]; then
          echo "Could not locate *.mmdb inside archive; continuing without MaxMind"
        else
          mv "$MMDB_FILE" "$MAXMIND_DB_PATH"
          chown "$(id -u)":"$(id -g)" "$MAXMIND_DB_PATH"
          # Stamp with install time so the age check measures time-since-download,
          # not the archive's build date preserved by tar.
          touch "$MAXMIND_DB_PATH"
        fi
      fi
    fi

    # Re-enable 'exit on error' for the rest of the script
    set -e

    rm -rf "$TMPDIR"
  else
    echo "MAXMIND_ACCOUNT_ID / MAXMIND_LICENSE_KEY not set; skipping download"
  fi
fi

exec "$@"
