#!/usr/bin/env bash
set -euo pipefail

REPOSITORY_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../scripts/diagnose.sh
source "$REPOSITORY_ROOT/scripts/diagnose.sh"

assert_equal() {
  local expected=$1
  local actual=$2
  local description=$3

  if [[ "$actual" != "$expected" ]]; then
    printf 'FAIL: %s (expected=%q actual=%q)\n' "$description" "$expected" "$actual" >&2
    exit 1
  fi
}

assert_equal absent "$(proxy_pair_state '' '')" "proxy absent"
assert_equal lowercase-only "$(proxy_pair_state 'http://proxy.example.test:8080' '')" \
  "lowercase-only proxy"
assert_equal uppercase-only "$(proxy_pair_state '' 'http://proxy.example.test:8080')" \
  "uppercase-only proxy"
assert_equal matching \
  "$(proxy_pair_state 'http://proxy.example.test:8080' 'http://proxy.example.test:8080')" \
  "matching upper/lower proxy"
assert_equal conflicting \
  "$(proxy_pair_state 'http://one.example.test:8080' 'http://two.example.test:8080')" \
  "conflicting upper/lower proxy"
assert_equal matching \
  "$(no_proxy_pair_state 'localhost, .example.test' '.EXAMPLE.TEST,localhost')" \
  "matching reordered upper/lower NO_PROXY"

assert_equal 0 "$(no_proxy_missing_count 'localhost,.example.test' '.EXAMPLE.TEST, localhost')" \
  "required NO_PROXY entries covered despite order and whitespace"
assert_equal 1 "$(no_proxy_missing_count 'localhost,.example.test' 'localhost')" \
  "missing required NO_PROXY entry"

redacted=$(printf '%s\n' 'proxy=http://dummy-user:dummy-password@proxy.example.test:8080' |
  redact_proxy_url)
assert_equal \
  'proxy=http://***@proxy.example.test:8080' \
  "$redacted" \
  "URI userinfo redacted"

redacted=$(printf '%s\n' \
  'proxy=http://dummy-user:dummy-pa@ss@proxy.example.test:8080' | redact_proxy_url)
assert_equal \
  'proxy=http://***@proxy.example.test:8080' \
  "$redacted" \
  "URI userinfo with additional at-sign redacted"

redacted=$(printf '%s\n' 'proxy_user=dummy-user' | redact_proxy_url)
assert_equal 'proxy_user=***' "$redacted" "proxy_user assignment redacted"

redacted=$(printf '%s\n' 'proxy_username=dummy-user-name' | redact_proxy_url)
assert_equal 'proxy_username=***' "$redacted" "proxy_username assignment redacted"

redacted=$(printf '%s\n' 'proxy_password=dummy-password' | redact_proxy_url)
assert_equal 'proxy_password=***' "$redacted" "proxy_password assignment redacted"

redacted=$(printf '%s\n' 'proxy_password="dummy password fragment"' | redact_proxy_url)
assert_equal 'proxy_password=***' "$redacted" \
  "complete quoted proxy_password value redacted"

redacted=$(printf '%s\n' 'proxy_token="dummy token fragment"' | redact_proxy_url)
assert_equal 'proxy_token=***' "$redacted" "complete proxy_token value redacted"

redacted=$(printf '%s\n' 'proxypassword=dummy-legacy-password' | redact_proxy_url)
assert_equal 'proxypassword=***' "$redacted" "legacy proxypassword assignment redacted"

redacted=$(printf '%s\n' 'proxytoken=dummy-legacy-token' | redact_proxy_url)
assert_equal 'proxytoken=***' "$redacted" "legacy proxytoken assignment redacted"

redacted=$(printf '%s\n' 'Proxy-Authorization: Basic ZHVtbXktdXNlcjpkdW1teS1wYXNz' |
  redact_proxy_url)
assert_equal 'Proxy-Authorization: ***' "$redacted" \
  "complete Proxy-Authorization credential redacted"

proxy_fixture=$(mktemp)
trap 'rm -f "$proxy_fixture"' EXIT
printf '%s\n' \
  'This prose mentions proxy but is not configuration.' \
  'proxy_user=dummy-user' \
  'proxy_username="dummy user name"' \
  'proxy_password=dummy-password' \
  'proxypassword=dummy-legacy-password proxy_password=selector' \
  'proxytoken=dummy-legacy-token proxy_password=selector' \
  'Proxy-Authorization: Basic ZHVtbXktdXNlcjpkdW1teS1wYXNz' >"$proxy_fixture"
inspected=$(inspect_proxy_file "$proxy_fixture" | cut -d: -f3-)
assert_equal \
  $'proxy_user=***\nproxy_username=***\nproxy_password=***\nproxypassword=***\nproxytoken=***\nProxy-Authorization: ***' \
  "$inspected" \
  "stored-file inspection is narrow and redacted"

printf 'PASS: deterministic proxy validation scenarios\n'
