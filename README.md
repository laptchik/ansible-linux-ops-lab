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
it: repository configuration and `NO_PROXY` values can reveal internal hostnames.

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

The `-e` option is optional. Without `inventory/local-vars.yml`, DNS and URL checks are disabled by default.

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

The script reports OS details, addresses/routes, DNS, proxy presence, repository configuration,
package-manager state, systemd health, failed units, listening TCP ports, and optional service data.
It performs no package installation, configuration changes, or service restarts.

## Configuration

Defaults live in `inventory/group_vars/all.yml`.

| Variable | Default | Purpose |
| --- | --- | --- |
| `dns_check_host` | empty | Optional DNS target |
| `connectivity_check_url` | empty | Optional HTTP(S) reachability target |
| `minimum_free_space_mb` | `256` | Required free space on `/` |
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
```

Runtime provisioning is deliberately not faked in CI. The useful runtime test is a disposable
Linux VM with systemd and real package repositories.

## Non-goals

This is a bounded lab, not a production-ready server-hardening role. It does not manage firewalls,
TLS certificates, secrets, cloud resources, or production repository policy.

## License

MIT.
