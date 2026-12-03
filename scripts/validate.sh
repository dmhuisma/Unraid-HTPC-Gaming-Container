#!/usr/bin/env bash
# Static checks for the image, the Unraid template and the host plugins. CI runs
# this script; optional tools that are not installed are skipped with a note.
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo_root"

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

skipped() {
    printf '%s not installed; skipped.\n' "$1"
}

mapfile -t shell_scripts < <(find scripts rootfs/usr rootfs/etc/s6-overlay -type f \
    -exec grep -Il '^#!/.*bash' {} + | sort)

printf 'Checking shell syntax...\n'
for script in "${shell_scripts[@]}"; do
    bash -n "$script"
done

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
done < <(find "$s6_source" \( -path '*/dependencies.d/*' -o -path '*/contents.d/*' \) -type f | sort)

printf 'Checking Compose rendering...\n'
# Required values are blank in .env.example; supply placeholders for rendering.
HTPC_PASSWORD=validate NVIDIA_VISIBLE_DEVICES=GPU-validate \
    docker compose --env-file .env.example -f compose.yaml -f compose.build.yaml config --quiet

plugin_scripts=()
if command -v xmllint >/dev/null; then
    printf 'Checking Unraid template and plugin XML...\n'
    xmllint --noout unraid/htpc-gaming.xml ./*.plg

    # Extract the bash scripts embedded in the plugins so ShellCheck sees them.
    for plugin in ./*.plg; do
        plugin=${plugin#./}
        file_count=$(xmllint --xpath 'count(//FILE)' "$plugin")
        for ((index = 1; index <= file_count; index++)); do
            run=$(xmllint --noent --xpath "string((//FILE)[$index]/@Run)" "$plugin")
            body=$(xmllint --noent --xpath "string((//FILE)[$index]/INLINE)" "$plugin")
            body=${body#$'\n'}
            extracted="$work_dir/${plugin}#FILE${index}.sh"
            if [[ $body == '#!/bin/bash'* ]]; then
                printf '%s\n' "$body" > "$extracted"
            elif [[ $run == /bin/bash ]]; then
                printf '#!/bin/bash\n%s\n' "$body" > "$extracted"
            else
                continue
            fi
            bash -n "$extracted"
            plugin_scripts+=("$extracted")
        done
    done
else
    skipped xmllint
fi

if command -v shellcheck >/dev/null; then
    printf 'Running ShellCheck...\n'
    shellcheck "${shell_scripts[@]}" "${plugin_scripts[@]}"
else
    skipped ShellCheck
fi

if command -v hadolint >/dev/null; then
    printf 'Running Hadolint...\n'
    hadolint Dockerfile
else
    skipped Hadolint
fi

if command -v python3 >/dev/null; then
    printf 'Running console guard tests...\n'
    python3 -m unittest discover -s tests
else
    skipped Python
fi

if [[ ${1:-} == --build ]]; then
    printf 'Building image...\n'
    HTPC_PASSWORD=validate NVIDIA_VISIBLE_DEVICES=GPU-validate \
        docker compose --env-file .env.example -f compose.yaml -f compose.build.yaml build
fi

printf 'Validation passed.\n'
