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
  sed -E \
    -e 's#([[:alpha:]][[:alnum:]+.-]*://)[^/[:space:]]+@#\1***@#g' \
    -e 's#(^|[[:space:];:])(proxy_?(user(name)?|password|token))([[:space:]]*[:=][[:space:]]*).*$#\1\2\5***#Ig' \
    -e 's#(Proxy-Authorization[[:space:]]*[:=][[:space:]]*).*$#\1***#Ig'
}

proxy_pair_state() {
  local lowercase_value=${1-}
  local uppercase_value=${2-}

  if [[ -z "$lowercase_value" && -z "$uppercase_value" ]]; then
    printf 'absent\n'
  elif [[ -n "$lowercase_value" && -z "$uppercase_value" ]]; then
    printf 'lowercase-only\n'
  elif [[ -z "$lowercase_value" && -n "$uppercase_value" ]]; then
    printf 'uppercase-only\n'
  elif [[ "$lowercase_value" == "$uppercase_value" ]]; then
    printf 'matching\n'
  else
    printf 'conflicting\n'
  fi
}

normalize_no_proxy() {
  local value=${1-}

  printf '%s\n' "$value" |
    tr ',' '\n' |
    sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' |
    tr '[:upper:]' '[:lower:]' |
    sed '/^$/d' |
    sort -u
}

no_proxy_missing_count() {
  local required=${1-}
  local actual=${2-}

  comm -23 <(normalize_no_proxy "$required") <(normalize_no_proxy "$actual") | wc -l
}

no_proxy_pair_state() {
  local lowercase_value=${1-}
  local uppercase_value=${2-}

  if [[ -z "$lowercase_value" || -z "$uppercase_value" ]]; then
    proxy_pair_state "$lowercase_value" "$uppercase_value"
  elif [[ "$(normalize_no_proxy "$lowercase_value")" == "$(normalize_no_proxy "$uppercase_value")" ]]; then
    printf 'matching\n'
  else
    printf 'conflicting\n'
  fi
}

inspect_proxy_file() {
  local path=$1
  local matches

  [[ -f "$path" && -r "$path" ]] || return 0
  matches=$(grep -HnEi \
    '(^|[[:space:];])(export[[:space:]]+)?(http_proxy|https_proxy|no_proxy)[[:space:]]*=|(^|[[:space:]])proxy(_(url|user(name)?|password|token))?[[:space:]]*=|Acquire::(http|https)::Proxy[[:space:]]+|Proxy-Authorization[[:space:]]*:' \
    "$path" 2>/dev/null || true)
  [[ -n "$matches" ]] || return 0
  printf '%s\n' "$matches" | redact_proxy_url
}

print_proxy_var() {
  local name=$1
  local value=${!name-}

  if [[ -z "$value" ]]; then
    printf '%s=<unset>\n' "$name"
    return
  fi

  printf '%s=%s\n' "$name" "$value" | redact_proxy_url
}

main() {
  local proxy_name
  local effective_no_proxy
  local required_no_proxy
  local missing_no_proxy_count
  local path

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
  printf 'http_proxy_case_state=%s\n' "$(proxy_pair_state "${http_proxy-}" "${HTTP_PROXY-}")"
  printf 'https_proxy_case_state=%s\n' "$(proxy_pair_state "${https_proxy-}" "${HTTPS_PROXY-}")"
  printf 'no_proxy_case_state=%s\n' "$(no_proxy_pair_state "${no_proxy-}" "${NO_PROXY-}")"

  effective_no_proxy=${no_proxy:-${NO_PROXY:-}}
  required_no_proxy=${PROXY_REQUIRED_NO_PROXY:-}
  if [[ -n "$required_no_proxy" ]]; then
    missing_no_proxy_count=$(no_proxy_missing_count "$required_no_proxy" "$effective_no_proxy")
    printf 'required_no_proxy_entries=%s\n' "$(normalize_no_proxy "$required_no_proxy" | wc -l)"
    printf 'missing_required_no_proxy_entries=%s\n' "$missing_no_proxy_count"
    if [[ "$missing_no_proxy_count" -eq 0 ]]; then
      printf 'required_no_proxy_coverage=covered\n'
    else
      printf 'required_no_proxy_coverage=missing\n'
    fi
  else
    printf 'required_no_proxy_coverage=not-configured\n'
  fi
  printf 'Note: NO_PROXY can reveal internal hostnames; review output before sharing.\n'

  section "Stored proxy configuration"
  shopt -s nullglob
  for path in \
    /etc/environment \
    /etc/sysconfig/proxy \
    /etc/profile \
    /etc/bash.bashrc \
    /etc/profile.d/*.sh \
    "${HOME:-/nonexistent}/.profile" \
    "${HOME:-/nonexistent}/.bash_profile" \
    "${HOME:-/nonexistent}/.bashrc"; do
    inspect_proxy_file "$path"
  done

  for path in \
    /etc/apt/apt.conf \
    /etc/apt/apt.conf.d/* \
    /etc/dnf/dnf.conf \
    /etc/yum.conf \
    /etc/yum.repos.d/*.repo \
    /etc/zypp/zypp.conf; do
    inspect_proxy_file "$path"
  done
  shopt -u nullglob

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
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
