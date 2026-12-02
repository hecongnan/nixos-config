#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo 'Usage: prepare-arch-partitions.sh DISK EFI_PARTITION ROOT_PARTITION' >&2
  exit 2
fi
disk=$(readlink -f "$1")
efi=$(readlink -f "$2")
root_partition=$(readlink -f "$3")
test "$(id -u)" = 0
test "$(lsblk -dno TYPE "$disk")" = disk
test "$efi" != "$disk"
test "$root_partition" != "$disk"
test "$efi" != "$root_partition"

check_partition() {
  local target=$1 number=$2 expected_guid=$3 expected_fs_uuid=$4
  test "$(lsblk -dno TYPE "$target")" = part
  test "$(lsblk -dno PKNAME "$target")" = "$(basename "$disk")"
  test "$(cat "/sys/class/block/$(basename "$target")/partition")" = "$number"
  test "$(lsblk -dno PARTUUID "$target")" = "$expected_guid"
  test "$(blkid -c /dev/null -s UUID -o value "$target")" = "$expected_fs_uuid"
  if findmnt -rn -S "$target" >/dev/null; then
    echo "Refusing to wipe a mounted partition: $target" >&2
    exit 1
  fi
}

# Keep the original target-identity checks, with their data stored locally.
targets_file=$(dirname -- "${BASH_SOURCE[0]}")/../hosts/aurora/local/legacy-partitions.txt
if [ ! -r "$targets_file" ]; then
  echo 'Restore hosts/aurora/local/legacy-partitions.txt before using this legacy tool.' >&2
  exit 2
fi
mapfile -t targets < "$targets_file"
if [ "${#targets[@]}" -ne 2 ]; then
  echo 'Expected an EFI row and a root row in legacy-partitions.txt.' >&2
  exit 2
fi
read -r efi_number efi_guid efi_uuid efi_extra <<< "${targets[0]}"
read -r root_number root_guid root_uuid root_extra <<< "${targets[1]}"
long_uuid='^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$'
if [[ ! $efi_number =~ ^[1-9][0-9]*$ || ! $root_number =~ ^[1-9][0-9]*$ ||
      ! $efi_guid =~ $long_uuid || ! $root_guid =~ $long_uuid ||
      ! $efi_uuid =~ ^[[:xdigit:]]{4}-[[:xdigit:]]{4}$ || ! $root_uuid =~ $long_uuid ||
      -n $efi_extra || -n $root_extra ]]; then
  echo 'Invalid target identifiers in legacy-partitions.txt.' >&2
  exit 2
fi

# Validate BOTH targets before changing either. Refuse any disk/partition drift
# and any filesystem other than the original, explicitly approved Arch install.
check_partition "$efi" "$efi_number" "$efi_guid" "$efi_uuid"
check_partition "$root_partition" "$root_number" "$root_guid" "$root_uuid"
printf 'Clearing approved Arch filesystem signatures only: %s %s\n' "$efi" "$root_partition"
wipefs --all --force -- "$efi" "$root_partition"
