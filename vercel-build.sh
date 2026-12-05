#!/usr/bin/env bash
set -euo pipefail

# Install Flutter stable in the Vercel build environment when it is not present.
if [ ! -x "flutter/bin/flutter" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 flutter
fi

./flutter/bin/flutter pub get

# TURN relay (required for calls between different networks). Set these as
# Vercel environment variables; without TURN, cross-network calls connect but
# carry no audio/video.
EXTRA_DEFINES=""
# Preferred for the free Metered Open Relay plan: an endpoint that returns an
# iceServers array with short-lived TURN credentials.
if [ -n "${TURN_CREDENTIALS_URL:-}" ]; then
  EXTRA_DEFINES="$EXTRA_DEFINES --dart-define=TURN_CREDENTIALS_URL=${TURN_CREDENTIALS_URL}"
fi
if [ -n "${TURN_URL:-}" ]; then
  EXTRA_DEFINES="$EXTRA_DEFINES --dart-define=TURN_URL=${TURN_URL}"
fi
if [ -n "${TURN_USERNAME:-}" ]; then
  EXTRA_DEFINES="$EXTRA_DEFINES --dart-define=TURN_USERNAME=${TURN_USERNAME}"
fi
if [ -n "${TURN_CREDENTIAL:-}" ]; then
  EXTRA_DEFINES="$EXTRA_DEFINES --dart-define=TURN_CREDENTIAL=${TURN_CREDENTIAL}"
fi

# shellcheck disable=SC2086
./flutter/bin/flutter build web --release $EXTRA_DEFINES
