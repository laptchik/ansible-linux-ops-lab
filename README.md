# ansible-linux-ops-lab

[![Lint][lint-badge]][lint-workflow]

[lint-badge]: https://github.com/laptchik/ansible-linux-ops-lab/actions/workflows/lint.yml/badge.svg
[lint-workflow]: https://github.com/laptchik/ansible-linux-ops-lab/actions/workflows/lint.yml

A small, reproducible Ansible lab for provisioning and diagnosing disposable Linux VMs.
It focuses on the layers that commonly make deployments fail: OS support, package repositories,
proxy/network reachability, systemd services, configuration, and end-to-end validation.

This repository contains generic demo automation only. It intentionally excludes employer/customer
code, private endpoints, credentials, internal hostnames, and proprietary documentation.

## What it demonstrates

- Read-only Linux preflight checks before provisioning.
- Debian/Ubuntu, RHEL-family, and SUSE-family package-manager awareness.
- Optional DNS and HTTP(S) reachability checks against a target you choose.
- Read-only proxy validation across expected policy, stored configuration, naturally inherited
  remote environment, and an optional task-scoped injected environment.
- Generic package installation through Ansible's package abstraction.
- systemd service configuration and validation.
- Idempotent file/template management and handlers.
- A standalone read-only diagnostic script for broken or partially configured VMs.
- CI linting and Ansible syntax checks.

## Troubleshooting flow

```text
Operating system
      |
      v
DNS / routing
      |
      v
Proxy / network
      |
      v
Package repositories
      |
      v
Package manager
      |
      v
Configuration
      |
      v
systemd service
      |
      v
Application validation
```

The point is not to guess at the application layer first. The lab checks lower layers before
provisioning and validates the result after changes are applied.

## Safety boundary

`playbooks/preflight.yml` and `scripts/diagnose.sh` are designed to be read-only.
`playbooks/site.yml` is intentionally mutating: it installs and configures NGINX as a disposable
lab service. Run it only on a VM where that change is acceptable.

Real inventories and local override files are gitignored. Review diagnostic output before sharing
it: repository configuration and `NO_PROXY` values can reveal internal hostnames. Proxy URI
userinfo and recognized proxy password/token assignments are redacted before the diagnostic script
prints them. The Ansible preflight does not print proxy values at all.

## Requirements

Control node:

- Python 3
- Ansible Core 2.16+

Target VM:

- SSH access
- Python 3
- systemd
- a supported package manager: `apt`, `dnf`, `yum`, or `zypper`
- configured repositories that provide the `nginx` package for the full provisioning demo

## Quick start

Create a private local inventory from the public example:

```bash
cp inventory/example.ini inventory/local.ini
$EDITOR inventory/local.ini
```

Optional local checks can be configured without committing environment-specific values:

```bash
cp inventory/local-vars.example.yml inventory/local-vars.yml
$EDITOR inventory/local-vars.yml
```

### 1. Run read-only preflight checks

```bash
ansible-playbook playbooks/preflight.yml -e @inventory/local-vars.yml
```

The `-e` option is optional. Without `inventory/local-vars.yml`, DNS and URL checks are disabled and
expected proxy policy is empty by default.

### 2. Provision the lab service

```bash
ansible-playbook playbooks/site.yml -e @inventory/local-vars.yml
```

The play installs NGINX, deploys an isolated server block on port `8080`, starts the service, and
validates the local HTTP endpoint.

### 3. Check idempotency

Run the same play again:

```bash
ansible-playbook playbooks/site.yml -e @inventory/local-vars.yml
```

A stable VM should complete with no configuration changes on the second run.

## Standalone diagnostics

For a VM where Ansible provisioning is not yet useful, copy or run the read-only diagnostic script:

```bash
sudo TARGET_SERVICE=nginx CHECK_URL=http://127.0.0.1:8080/ ./scripts/diagnose.sh
```

Optional environment variables:

- `DNS_CHECK_HOST` - hostname to resolve.
- `CHECK_URL` - URL to probe with `curl`, when available.
- `TARGET_SERVICE` - systemd unit to inspect and show recent journal entries for.
- `PROXY_REQUIRED_NO_PROXY` - comma-separated entries that the effective process `NO_PROXY` must cover.

The script reports OS details, addresses/routes, DNS, proxy environment values with credential
redaction, upper/lower-case consistency, required `NO_PROXY` coverage, repository configuration,
package-manager state, systemd health, failed units, listening TCP ports, and optional service data.
It reads proxy-related lines, when readable, from `/etc/environment`, `/etc/sysconfig/proxy`, system
and user shell profiles, APT configuration, DNF/YUM configuration, and Zypper configuration. Missing
distribution-specific files are skipped. It performs no package installation, configuration changes,
or service restarts.

## Proxy validation model

Proxy validation deliberately keeps four views separate:

1. Expected policy comes from `proxy_expected_http_proxy`, `proxy_expected_https_proxy`, and
   `proxy_required_no_proxy_entries`.
2. Stored host configuration is inspected only by `scripts/diagnose.sh`.
3. Naturally inherited remote environment comes from the environment gathered by Ansible facts.
4. Explicitly injected runtime is captured by a separate task only when
   `proxy_injected_runtime_validation_enabled` is `true`.

Expected policy is comparison input, not an environment source. Enabling the injected check still
requires a separate `proxy_injected_environment` mapping. Injection is scoped to the capture task
and does not modify the host or subsequent tasks.

Expected HTTP(S) proxy values use exact string comparison. `NO_PROXY` is different: each required
list entry is trimmed, converted to lowercase, deduplicated, and checked for exact membership in the
comma-separated runtime entries. Ordering and surrounding whitespace do not matter. This bounded
check does not infer suffix, wildcard, port, IP-range, or CIDR equivalence. If both lower- and
upper-case variables exist, the lower-case value is used for coverage/comparison and consistency is
reported separately.

Keep real expected and injected values in the gitignored `inventory/local-vars.yml`. The public
example uses only `example.test` documentation values. A task-scoped comparison can be enabled with:

```yaml
proxy_injected_runtime_validation_enabled: true
proxy_injected_environment:
  http_proxy: http://proxy.example.test:8080
  https_proxy: http://proxy.example.test:8080
  no_proxy: localhost,127.0.0.1,.example.test
```

## Configuration

Defaults live in `inventory/group_vars/all.yml`.

| Variable | Default | Purpose |
| --- | --- | --- |
| `dns_check_host` | empty | Optional DNS target |
| `connectivity_check_url` | empty | Optional HTTP(S) reachability target |
| `minimum_free_space_mb` | `256` | Required free space on `/` |
| `proxy_expected_http_proxy` | empty | Expected HTTP proxy; comparison only |
| `proxy_expected_https_proxy` | empty | Expected HTTPS proxy; comparison only |
| `proxy_required_no_proxy_entries` | `[]` | Required exact `NO_PROXY` entries |
| `proxy_injected_runtime_validation_enabled` | `false` | Run the separate injected-runtime capture |
| `proxy_injected_environment` | `{}` | Task-scoped injected proxy mapping |
| `lab_web_port` | `8080` | Demo NGINX listener |
| `lab_web_root` | `/usr/share/nginx/html/ansible-linux-ops-lab` | Demo document root |
| `lab_web_package` | `nginx` | Package installed by the demo |
| `lab_web_service` | `nginx` | systemd service validated by the demo |

Do not put passwords or access tokens in committed variable files. Use local ignored overrides,
Ansible Vault, or the secret-management mechanism appropriate for the environment.

## Repository layout

```text
.
├── ansible.cfg
├── inventory/
│   ├── .gitignore
│   ├── example.ini
│   ├── local-vars.example.yml
│   └── group_vars/
│       └── all.yml
├── playbooks/
│   ├── preflight.yml
│   └── site.yml
├── roles/
│   ├── preflight/
│   │   └── tasks/main.yml
│   ├── validate/
│   │   └── tasks/main.yml
│   └── webserver/
│       ├── handlers/main.yml
│       ├── tasks/main.yml
│       └── templates/
│           ├── index.html.j2
│           └── nginx-lab.conf.j2
├── tests/
│   ├── proxy-runtime.yml
│   └── proxy-validation.sh
└── scripts/
    └── diagnose.sh
```

## CI validation

GitHub Actions runs:

```text
yamllint
ansible-lint
ansible-playbook --syntax-check playbooks/preflight.yml
ansible-playbook --syntax-check playbooks/site.yml
bash -n scripts/diagnose.sh
bash tests/proxy-validation.sh
ansible-playbook -i localhost, tests/proxy-runtime.yml
```

Runtime provisioning is deliberately not faked in CI. The useful runtime test is a disposable
Linux VM with systemd and real package repositories.

## Non-goals

This is a bounded lab, not a production-ready server-hardening role. It does not manage firewalls,
TLS certificates, secrets, cloud resources, or production repository policy.

## License

MIT.
