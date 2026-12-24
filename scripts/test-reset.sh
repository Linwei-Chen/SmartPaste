#!/bin/bash
# SPDX-License-Identifier: MIT
# Resets the isolated ClipCat test environment (never touches real app data).
# Usage: ./scripts/test-reset.sh
set -euo pipefail

DATA_DIR="${CLIPCAT_DATA_DIR:-/tmp/clipcat-e2e/data}"
SUITE="${CLIPCAT_DEFAULTS_SUITE:-app.clipcat.e2e}"

refuse() {
  echo "Refusing to reset test data: $1" >&2
  exit 1
}

[ -n "$DATA_DIR" ] || refuse "empty data directory"
[ -n "$SUITE" ] || refuse "empty defaults suite"
if [ "$SUITE" = "app.clipcat" ]; then
  refuse "defaults suite must not be the real app.clipcat suite"
fi

# Strip trailing slashes, then require an absolute path without ".." components.
while [ "$DATA_DIR" != "/" ] && [ "${DATA_DIR%/}" != "$DATA_DIR" ]; do
  DATA_DIR="${DATA_DIR%/}"
done
case "$DATA_DIR" in
  "/"|"") refuse "invalid data directory" ;;
  /*) ;;
  *) refuse "data directory must be absolute: $DATA_DIR" ;;
esac
case "/$DATA_DIR/" in
  */../*) refuse "data directory must not contain '..': $DATA_DIR" ;;
esac

# Only temporary directories are valid test locations.
case "$DATA_DIR" in
  /tmp/*) DATA_DIR="/private/tmp/${DATA_DIR#/tmp/}" ;;
  /var/folders/*) DATA_DIR="/private/var/folders/${DATA_DIR#/var/folders/}" ;;
  /private/tmp/*|/private/var/folders/*) ;;
  *) refuse "data directory must be under a temporary directory: $DATA_DIR" ;;
esac
case "$DATA_DIR" in
  /private/tmp/*) TEMP_ROOT="/private/tmp" ;;
  /private/var/folders/*) TEMP_ROOT="/private/var/folders" ;;
  *) refuse "data directory must be under a temporary directory: $DATA_DIR" ;;
esac

if [ -L "$DATA_DIR" ]; then
  refuse "data directory is a symbolic link: $DATA_DIR"
fi
PARENT_DIR="$(dirname "$DATA_DIR")"
if [ "$PARENT_DIR" = "/" ] || [ -z "$PARENT_DIR" ]; then
  refuse "invalid parent directory: $PARENT_DIR"
fi
# Reject symbolic links in any existing path component below the temporary root,
# before creating anything.
RELATIVE="${DATA_DIR#$TEMP_ROOT/}"
CURRENT="$TEMP_ROOT"
IFS='/' read -r -a PARTS <<< "$RELATIVE"
for ((i = 0; i < ${#PARTS[@]} - 1; i++)); do
  CURRENT="$CURRENT/${PARTS[$i]}"
  if [ -L "$CURRENT" ]; then
    refuse "data directory path contains a symbolic link: $CURRENT"
  fi
done

mkdir -p "$PARENT_DIR"
RESOLVED_PARENT="$(cd "$PARENT_DIR" && pwd -P)"
case "$RESOLVED_PARENT" in
  "$TEMP_ROOT"|"$TEMP_ROOT"/*) ;;
  *) refuse "resolved parent is not a temporary directory: $RESOLVED_PARENT" ;;
esac

DATA_DIR="$RESOLVED_PARENT/$(basename "$DATA_DIR")"
REAL_DIR="$HOME/Library/Application Support/ClipCat"
case "$DATA_DIR" in
  "$REAL_DIR"|"$REAL_DIR"/*)
    refuse "real ClipCat data directory: $DATA_DIR"
    ;;
esac
if [ -L "$DATA_DIR" ]; then
  refuse "data directory is a symbolic link: $DATA_DIR"
fi

rm -rf "$DATA_DIR"
mkdir -p "$DATA_DIR"
chmod 700 "$DATA_DIR" 2>/dev/null || true
defaults delete "$SUITE" >/dev/null 2>&1 || true
echo "Reset test data: $DATA_DIR (defaults suite: $SUITE)"
