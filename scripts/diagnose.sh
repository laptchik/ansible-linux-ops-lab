#!/usr/bin/env bash
set -uo pipefail

section() {
  printf '\n===== %s =====\n' "$1"
}

run() {
  printf '$'
  printf ' %q' "$@"
  printf '\n'
  "$@" || printf '[exit=%s]\n' "$?"
}

redact_proxy_url() {
  sed -E 's#(https?://)[^/@[:space:]]+@#\1***@#g'
}

print_proxy_var() {
  local name=$1
  local value=${!name-}

  if [[ -z "$value" ]]; then
    printf '%s=<unset>\n' "$name"
    return
  fi

  if [[ "$name" == "no_proxy" || "$name" == "NO_PROXY" ]]; then
    printf '%s=%s\n' "$name" "$value"
  else
    printf '%s=%s\n' "$name" "$value" | redact_proxy_url
  fi
}

section "Operating system"
if [[ -r /etc/os-release ]]; then
  cat /etc/os-release
else
  printf '/etc/os-release is unavailable\n'
fi
printf 'kernel=%s\n' "$(uname -r)"
printf 'architecture=%s\n' "$(uname -m)"

section "Addresses and routes"
if command -v ip >/dev/null 2>&1; then
  run ip -brief address
  run ip route
else
  printf 'ip command is unavailable\n'
fi

section "DNS"
DNS_CHECK_HOST=${DNS_CHECK_HOST:-}
if [[ -n "$DNS_CHECK_HOST" ]]; then
  if command -v getent >/dev/null 2>&1; then
    run getent ahosts "$DNS_CHECK_HOST"
  else
    printf 'getent is unavailable\n'
  fi
else
  printf 'DNS_CHECK_HOST is not set; skipping active DNS lookup\n'
fi

section "Proxy environment"
for proxy_name in http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY; do
  print_proxy_var "$proxy_name"
done
printf 'Note: NO_PROXY can reveal internal hostnames; review output before sharing.\n'

section "Package repositories"
if command -v apt-cache >/dev/null 2>&1; then
  run apt-cache policy
  printf '\nConfigured APT source entries:\n'
  grep -RhsE '^[[:space:]]*(deb |URIs:|Suites:|Components:)' \
    /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null | head -n 80 || true
elif command -v dnf >/dev/null 2>&1; then
  run dnf --cacheonly repolist --enabled
elif command -v yum >/dev/null 2>&1; then
  run yum -C repolist enabled
elif command -v zypper >/dev/null 2>&1; then
  run zypper --non-interactive --no-refresh repos --uri
else
  printf 'No supported package manager was detected\n'
fi

section "systemd"
if command -v systemctl >/dev/null 2>&1; then
  run systemctl is-system-running
  run systemctl --failed --no-pager
else
  printf 'systemctl is unavailable\n'
fi

section "Listening TCP ports"
if command -v ss >/dev/null 2>&1; then
  run ss -lnt
else
  printf 'ss is unavailable\n'
fi

TARGET_SERVICE=${TARGET_SERVICE:-}
if [[ -n "$TARGET_SERVICE" ]]; then
  section "Target service: $TARGET_SERVICE"
  if command -v systemctl >/dev/null 2>&1; then
    run systemctl status "$TARGET_SERVICE" --no-pager
  fi
  if command -v journalctl >/dev/null 2>&1; then
    run journalctl -u "$TARGET_SERVICE" -n 50 --no-pager
  fi
fi

CHECK_URL=${CHECK_URL:-}
if [[ -n "$CHECK_URL" ]]; then
  section "HTTP(S) check"
  if command -v curl >/dev/null 2>&1; then
    run curl --fail --silent --show-error --location --head --max-time 10 "$CHECK_URL"
  else
    printf 'curl is unavailable\n'
  fi
fi

section "Result"
printf 'Diagnostics completed. No configuration changes were requested.\n'
