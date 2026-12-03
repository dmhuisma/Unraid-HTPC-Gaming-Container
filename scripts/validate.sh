#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo_root"

printf 'Checking shell syntax...\n'
while IFS= read -r script; do
    bash -n "$script"
done < <(find scripts rootfs/usr rootfs/etc/s6-overlay -type f -exec grep -Il '^#!/.*bash' {} + | sort)

printf 'Checking package manifests...\n'
manifest_entries=$(sed -E 's/[[:space:]]*#.*$//; /^[[:space:]]*$/d' packages/*.txt | sort)
duplicates=$(uniq -d <<< "$manifest_entries")
if [[ -n $duplicates ]]; then
    printf 'Duplicate package entries:\n%s\n' "$duplicates" >&2
    exit 1
fi

printf 'Checking s6 service definitions...\n'
s6_source=rootfs/etc/s6-overlay/s6-rc.d
while IFS= read -r service_dir; do
    if [[ ! -s $service_dir/type ]]; then
        printf 'Missing s6 type declaration: %s/type\n' "$service_dir" >&2
        exit 1
    fi
done < <(find "$s6_source" -mindepth 1 -maxdepth 1 -type d | sort)

while IFS= read -r dependency; do
    dependency_name=$(basename "$dependency")
    if [[ ! -s $s6_source/$dependency_name/type ]]; then
        printf 'Unknown s6 dependency %s referenced by %s\n' "$dependency_name" "$dependency" >&2
        exit 1
    fi
done < <(find "$s6_source" -path '*/dependencies.d/*' -type f | sort)

printf 'Checking Compose rendering...\n'
# Required values are blank in .env.example; supply placeholders for rendering.
HTPC_PASSWORD=validate NVIDIA_VISIBLE_DEVICES=GPU-validate \
    docker compose --env-file .env.example -f compose.yaml -f compose.build.yaml config --quiet

if command -v shellcheck >/dev/null; then
    printf 'Running ShellCheck...\n'
    mapfile -t shell_scripts < <(find scripts rootfs/usr rootfs/etc/s6-overlay -type f -exec grep -Il '^#!/.*bash' {} + | sort)
    shellcheck "${shell_scripts[@]}"
else
    printf 'ShellCheck not installed; skipped.\n'
fi

if command -v hadolint >/dev/null; then
    printf 'Running Hadolint...\n'
    hadolint Dockerfile
else
    printf 'Hadolint not installed; skipped.\n'
fi

if [[ ${1:-} == --build ]]; then
    printf 'Building image...\n'
    HTPC_PASSWORD=validate NVIDIA_VISIBLE_DEVICES=GPU-validate \
        docker compose --env-file .env.example -f compose.yaml -f compose.build.yaml build
fi

printf 'Validation passed.\n'

