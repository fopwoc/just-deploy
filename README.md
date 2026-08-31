# Just Deploy

[![CI](https://github.com/fopwoc/just-deploy/actions/workflows/ci.yml/badge.svg)](https://github.com/fopwoc/just-deploy/actions/workflows/ci.yml)
[![Ansible Galaxy](https://img.shields.io/badge/Ansible%20Galaxy-role-EE0000?logo=ansible&logoColor=white)](https://galaxy.ansible.com/ui/standalone/roles/fopwoc/just_deploy/)

An Ansible role that transactionally deploys Docker Compose projects to remote
Unix hosts, with rollback when a replacement fails to start.

> [!NOTE]
> This project contains AI-generated code. See [AI_USAGE.md](AI_USAGE.md) for details.

## Requirements

Controller:

- Ansible Core 2.16 or newer
- `ansible.posix` collection
- `rsync` and `tar`
- `xz` or `gzip` when using the corresponding compression format
- A Unix-like operating system

Remote host:

- Python supported by Ansible
- SSH access
- Docker with the `docker compose` command
- `rsync` and `tar`
- `xz` or `gzip` when using the corresponding compression format
- Permission to use Docker and write to the deployment directory
- A Unix-like operating system

Docker access does not require root. Privilege escalation is disabled by
default.

## Installation

Install the role and its collection dependency:

```shell
ansible-galaxy role install fopwoc.just_deploy
ansible-galaxy collection install ansible.posix
```

Or add both to your project's `requirements.yml`:

```yaml
---
roles:
  - name: fopwoc.just_deploy

collections:
  - name: ansible.posix
    version: ">=1.5.0"
```

Then install the requirements:

```shell
ansible-galaxy install -r requirements.yml
```

## Compose directory

Pass a normal, complete Compose project directory:

```text
compose/
├── compose.yaml
├── .env.j2
├── config/
│   └── application.yaml.j2
└── data/
    └── initial.txt
```

Regular files and symlinks are copied with their hierarchy intact. Every
regular file ending in `.j2` is rendered locally, and the suffix is removed:
`.env.j2` becomes `.env`.

Templates can use variables from the play:

```jinja2
APP_IMAGE={{ app_image }}
APP_PORT={{ app_port }}
```

## Basic usage

Relative local paths are resolved from `playbook_dir`. Relative remote paths,
including `~/...`, are resolved from the SSH user's home.

```yaml
---
- name: Deploy application
  hosts: app
  gather_facts: false
  roles:
    - role: fopwoc.just_deploy
      vars:
        just_deploy_local_source: compose
        just_deploy_remote_path: ~/compose
        app_image: registry.example.com/my-app:1.4.0
        app_port: 8080
```

Absolute paths work on both sides:

```yaml
just_deploy_local_source: "{{ playbook_dir }}/compose"
just_deploy_remote_path: /srv/my-app
```

## Deploy several projects

The role can be included in a loop. Its internal loops use private variable
names, so the outer `item` remains safe:

```yaml
---
- name: Deploy all Compose projects
  hosts: app
  gather_facts: false
  tasks:
    - name: Deploy {{ item }}
      ansible.builtin.include_role:
        name: fopwoc.just_deploy
      vars:
        just_deploy_local_source: "{{ item }}"
        just_deploy_remote_path: "compose-{{ item }}"
      loop:
        - compose1
        - compose2
        - compose3
```

Each target has its own lock, so different projects can deploy concurrently.
Two deployments to the same target cannot run at the same time.

## Privileged deployment

Enable privilege escalation only when Docker or the target directory requires
it:

```yaml
---
- name: Deploy into a root-owned directory
  hosts: app
  gather_facts: false
  roles:
    - role: fopwoc.just_deploy
      vars:
        just_deploy_local_source: compose
        just_deploy_remote_path: /opt/my-app
        just_deploy_become: true
        just_deploy_become_user: root
```

The SSH account is selected normally with `ansible_user` or `remote_user`;
`just_deploy_become_user` only controls privilege escalation.

## Deployment process

For every target host, the role:

1. Creates a unique controller workspace under `/tmp`.
2. Copies the source tree there and renders its `.j2` files.
3. Chooses `tar.xz`, `tar.gz`, or uncompressed `tar`.
4. Transfers the archive with `rsync` and extracts it into a unique remote
   workspace under `/tmp`.
5. Runs `docker compose pull` in the candidate project, retrying transient
   failures up to the configured limit. This validates the Compose
   configuration and fetches its images before the running project is stopped.
6. Acquires a lock dedicated to the deployment target.
7. Records the current containers' content-addressable image IDs, stops the
   current project, moves it aside, and moves the candidate into place using
   same-filesystem renames.
8. Runs `docker compose up -d`, optionally waiting for services to be running
   or healthy.
9. Optionally verifies that container IDs and restart counts remain stable,
   while allowing explicitly declared one-shot services to exit successfully.
10. Removes the previous project and all temporary workspaces after success.

By default, the role considers `docker compose up -d` success sufficient. To
make startup failure or an unhealthy service fail the deployment and trigger
rollback when a previous deployment exists, enable Compose's wait behavior:

```yaml
just_deploy_wait: true
just_deploy_wait_timeout: 60
```

This runs `docker compose up -d --wait --wait-timeout 60`, plus
`--remove-orphans` when enabled. Compose waits for services with healthchecks to
be healthy and only confirms that services without healthchecks are running.
The same wait settings apply when the role restarts a restored deployment.

Image pulls retry three times after the initial attempt, waiting five seconds
between attempts. Adjust or disable retries with:

```yaml
just_deploy_pull_retries: 3
just_deploy_pull_retry_delay: 5
```

Set `just_deploy_pull_retries: 0` for a single pull attempt.

For projects without healthchecks, an optional stabilization check catches
container replacement and restart-count changes across a delay:

```yaml
just_deploy_stabilization_seconds: 15
```

The role snapshots container IDs and restart counts before the delay, compares
them afterward, and normally requires every container to still be running.
Declare intentional one-shot services by Compose service name:

```yaml
just_deploy_one_shot_services:
  - migrate
```

An allowed one-shot service must exit with code zero. Other exited containers,
changed container IDs, and changed restart counts fail stabilization and use
the normal cleanup and rollback path. This does not replace a meaningful
healthcheck. The default `0` disables stabilization.

## Failure and rollback

For an existing deployment, failure while starting the candidate causes the
role to preserve candidate logs, stop and remove the candidate, restore the
previous directory and its floating image references to their recorded image
IDs, restart it with `--pull never`, and then fail the play. Preventing a new
pull is necessary because Compose otherwise treats the floating `latest` tag as
eligible for another registry pull.

For a fresh deployment, failure causes the candidate to be stopped and removed,
then the play fails because there is no previous project to restore.

If stopping a failed candidate is itself unsuccessful, the role does not move
directories underneath possibly running containers. The failed candidate stays
at the target, and the previous directory is preserved in the transaction
directory reported by Ansible.

Candidate logs are written to `failed-compose.log` before teardown. Failed
transactions containing diagnostics are intentionally preserved at the path
reported by Ansible and must be removed manually after investigation. The
`previous-images.json` file records the old containers' image identities.

Rollback can be disabled:

```yaml
just_deploy_rollback_on_failure: false
```

In that mode, failure preserves the previous deployment in the transaction
directory reported by the failed task for manual recovery.

The per-target lock is named:

```text
.<target-directory-name>.just-deploy.lock
```

It is normally removed during cleanup. If a process is killed before Ansible's
cleanup runs, inspect and remove a stale lock manually before deploying that
target again.

## Recreating volumes

To pass `--volumes` to `docker compose down` when replacing an existing
project:

```yaml
just_deploy_remove_volumes: true
```

This permanently deletes Compose-managed named and anonymous volumes. Directory
rollback cannot restore their contents.

## Removing a deployment

Use the same role with `state: absent` to remove a deployed Compose directory:

```yaml
---
- name: Remove old deployment
  hosts: app
  gather_facts: false
  roles:
    - role: fopwoc.just_deploy
      vars:
        just_deploy_state: absent
        just_deploy_remote_path: ~/old-compose
        just_deploy_remove_volumes: false
```

The local source is not required in absent state. Successful deployments contain
a `.just-deploy-managed` marker. By default, absent state only removes a target
with that marker, runs `docker compose down --remove-orphans`, preserves
volumes, and then deletes the deployment directory.

To remove a legacy or otherwise unmarked target after verifying its exact path:

```yaml
just_deploy_state: absent
just_deploy_remove_unmanaged: true
```

To delete only the directory and leave containers untouched:

```yaml
just_deploy_state: absent
just_deploy_remove_containers: false
```

This can leave containers running without their Compose directory or
bind-mounted files, so the role emits a warning.

A missing target is accepted. An unmarked target fails safely unless the
explicit override is enabled. With the override, an empty directory,
non-directory target, or directory without a valid Compose project is removed
with a warning when the role cannot run `docker compose down`. If `down` is
attempted for a valid project and fails, removal fails and preserves the
directory.

Removal uses the same per-target lock as deployment.

When moving a project to a directory with a different name, give it a stable
Compose project name so the new deployment finds preserved named volumes:

```yaml
name: my-application
```

Alternatively, give important volumes explicit names:

```yaml
volumes:
  database:
    name: my-application-database
```

## Compression

Automatic selection is the default:

```yaml
just_deploy_archive_format: auto
```

It prefers `tar.xz`, falls back to `tar.gz`, then to uncompressed `tar`,
depending on tools available on both machines. Force a format with one of:

```yaml
just_deploy_archive_format: tar.xz
just_deploy_archive_format: tar.gz
just_deploy_archive_format: tar
```

A forced compressed format fails early if its compressor is unavailable.

## Variables

| Variable | Default | Description |
| --- | --- | --- |
| `just_deploy_local_source` | required when present | Local Compose directory; relative paths use `playbook_dir`. |
| `just_deploy_remote_path` | required | Remote target; relative paths use the SSH user's home. |
| `just_deploy_state` | `present` | `present` deploys the project; `absent` removes it. |
| `just_deploy_remove_containers` | `true` | Run `docker compose down` before removing an absent deployment. |
| `just_deploy_remove_unmanaged` | `false` | Allow absent state to remove a target without `.just-deploy-managed`. |
| `just_deploy_remove_volumes` | `false` | Add `--volumes` when stopping the previous project. |
| `just_deploy_remove_orphans` | `true` | Add `--remove-orphans` when starting the candidate. |
| `just_deploy_rollback_on_failure` | `true` | Restore the previous project after candidate startup failure. |
| `just_deploy_pull_retries` | `3` | Number of image-pull retries after the initial attempt. |
| `just_deploy_pull_retry_delay` | `5` | Seconds between image-pull attempts. |
| `just_deploy_wait` | `false` | Wait for Compose services to be running or healthy after startup. |
| `just_deploy_wait_timeout` | `60` | Maximum seconds to wait when `just_deploy_wait` is enabled. |
| `just_deploy_stabilization_seconds` | `0` | Interval over which container IDs and restart counts must remain stable; `0` disables it. |
| `just_deploy_one_shot_services` | `[]` | Compose services allowed to exit successfully during stabilization. |
| `just_deploy_become` | `false` | Escalate for Docker and target-directory operations. |
| `just_deploy_become_user` | `root` | User selected when escalation is enabled. |
| `just_deploy_archive_format` | `auto` | `auto`, `tar.xz`, `tar.gz`, or `tar`. |
| `just_deploy_template_suffix` | `.j2` | Template suffix to render and remove. |
| `just_deploy_local_tmp_root` | `/tmp` | Controller workspace root. Relative paths use `playbook_dir`. |
| `just_deploy_remote_tmp_root` | `/tmp` | Remote workspace root. Relative paths use the SSH user's home. |
| `just_deploy_compose_command` | `["docker", "compose"]` | Compose command as an argument list. Use `["podman", "compose"]` for best-effort Podman compatibility. |
| `just_deploy_container_command` | `["docker"]` | Container engine command used for inspection and image restoration. |

Temporary workspace names contain random suffixes, preventing collisions between
parallel runs.

## Related project

[Compose Bind Directories](https://github.com/fopwoc/compose-bind-directories)
prepares absolute Docker Compose bind sources with explicit UID/GID ownership
before containers start.
