#!/bin/sh
# Build the example repository of the README screenshots in $1 (scripts/screenshots/shots.el).
set -eu
dir=$1
rm -rf "$dir"; mkdir -p "$dir"; cd "$dir"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
c() { # author date message
  GIT_AUTHOR_NAME=$1 GIT_AUTHOR_EMAIL=$1@example.com GIT_COMMITTER_NAME=$1 \
  GIT_COMMITTER_EMAIL=$1@example.com GIT_AUTHOR_DATE=$2 GIT_COMMITTER_DATE=$2 \
  git commit -q -a -m "$3"; }
git init -q -b main
git config commit.gpgsign false
mkdir -p src/webhooks tests
cat > README.md <<'EOF'
# example-repo

Delivers webhook events to subscribers.
EOF
cat > src/webhooks/retry.py <<'EOF'
"""Deliver webhook events to subscribers."""

import requests

TIMEOUT = 10


def deliver(event, url):
    """POST EVENT to URL once; return True when it was accepted."""
    response = requests.post(url, json=event.payload, timeout=TIMEOUT)
    return response.ok
EOF
git add -A; c example-erin 2026-11-02T10:00:00Z "Deliver webhook events"
git checkout -q -b retry-backoff
cat > src/webhooks/retry.py <<'EOF'
"""Deliver webhook events to subscribers, retrying with backoff."""

import random
import time

import requests

TIMEOUT = 10
MAX_ATTEMPTS = 5
BASE_DELAY = 0.5
MAX_DELAY = 30.0


def backoff(attempt):
    """Return the delay before retry ATTEMPT: exponential, with full jitter."""
    ceiling = min(MAX_DELAY, BASE_DELAY * 2**attempt)
    return random.uniform(0, ceiling)


def deliver(event, url, sleep=time.sleep):
    """POST EVENT to URL until it is accepted or MAX_ATTEMPTS fail.

    Return True when a subscriber accepted the event.
    """
    for attempt in range(MAX_ATTEMPTS):
        try:
            response = requests.post(url, json=event.payload, timeout=TIMEOUT)
        except requests.ConnectionError:
            response = None
        if response is not None and response.ok:
            return True
        sleep(backoff(attempt))
    return False
EOF
cat > tests/test_retry.py <<'EOF'
from unittest import mock

from webhooks import retry


def test_retries_until_accepted():
    answers = [mock.Mock(ok=False, status_code=503), mock.Mock(ok=True)]
    with mock.patch("requests.post", side_effect=answers):
        assert retry.deliver(mock.Mock(payload={}), "https://example.com/hook",
                             sleep=lambda _: None)
EOF
git add -A; c example-alice 2026-12-01T15:20:00Z "Retry webhook deliveries with backoff"
cat > src/webhooks/retry.py <<'EOF'
"""Deliver webhook events to subscribers, retrying with backoff."""

import random
import time

import requests

TIMEOUT = 10
MAX_ATTEMPTS = 5
BASE_DELAY = 0.5
MAX_DELAY = 30.0


def backoff(attempt):
    """Return the delay before retry ATTEMPT: exponential, with full jitter."""
    ceiling = min(MAX_DELAY, BASE_DELAY * 2**attempt)
    return random.uniform(0, ceiling)


def final(response):
    """Return True when RESPONSE is an answer a retry would not change."""
    return 400 <= response.status_code < 500 and response.status_code != 429


def deliver(event, url, sleep=time.sleep):
    """POST EVENT to URL until it is accepted or MAX_ATTEMPTS fail.

    Return True when a subscriber accepted the event.  A 4xx answer other
    than 429 is final: retrying would get the same answer.
    """
    for attempt in range(MAX_ATTEMPTS):
        try:
            response = requests.post(url, json=event.payload, timeout=TIMEOUT)
        except requests.ConnectionError:
            response = None
        if response is not None and response.ok:
            return True
        if response is not None and final(response):
            return False
        sleep(backoff(attempt))
    return False
EOF
printf '# example-repo\n\nDelivers webhook events to subscribers, retrying failed\ndeliveries with exponential backoff.\n' > README.md
c example-alice 2026-12-02T09:05:00Z "Treat a 4xx other than 429 as final"
git update-ref refs/pullreqs/142 HEAD
git checkout -q main
