# shellcheck shell=bash
# shared/lib/host/size.sh — a member's box size, and the host's room (#922).
#
# Sourced by cli/crew. Host-side only: nothing here runs inside a box.
#
# A member's size is a DEFINITION, like its role and its model: the roster
# line carries it (`size=s|m|l|xl` or `size=<cpu>/<memory>/<disk>`), and a
# line without one is sized by its role conf's BOX_CPU / BOX_MEMORY / BOX_DISK,
# as every member was before. `crew new` mints at the definition, `crew resize`
# changes it and applies it, and a running box that carries a different size
# than its line asks is PENDING until its next restart — which applies it,
# between the stop and the start, because a VM's limits and its root disk are
# only honestly changed on a stopped instance (box new --help: on a dir or
# btrfs pool incus takes a new root size on a running instance, reports it
# back, and defers it to the next start, which reads exactly like it worked).

# The presets. Crew's own, not box's small/medium/large: a crew member's
# smallest useful size is the triage role's (2 cpu, 4GiB), and box's small is
# 2GiB. s and m are the shipped role defaults (triage; builder and reviewer).
SIZE_PRESET_NAMES="s m l xl"
size_preset() { # NAME → "cpu memory disk"
  case "$1" in
    s)  echo "2 4GiB 30GiB" ;;
    m)  echo "4 8GiB 60GiB" ;;
    l)  echo "8 16GiB 120GiB" ;;
    xl) echo "16 32GiB 240GiB" ;;
    *) return 1 ;;
  esac
}

size_valid_cpu() { [[ "$1" =~ ^[1-9][0-9]{0,3}$ ]]; }
size_valid_amount() { [[ "$1" =~ ^[1-9][0-9]{0,6}(MiB|GiB|TiB)$ ]]; }

# size_bytes AMOUNT — bytes for an incus size (MiB/GiB/TiB, and the decimal
# and bare forms incus may hand back); returns 1 when it does not parse.
size_bytes() {
  local v="$1" n u
  n="${v%%[!0-9]*}"; u="${v#"$n"}"
  [ -n "$n" ] || return 1
  case "$u" in
    ""|B) echo "$n" ;; kB|KB) echo $((n * 1000)) ;; MB) echo $((n * 1000 ** 2)) ;;
    GB) echo $((n * 1000 ** 3)) ;; TB) echo $((n * 1000 ** 4)) ;;
    KiB) echo $((n * 1024)) ;; MiB) echo $((n * 1024 ** 2)) ;;
    GiB) echo $((n * 1024 ** 3)) ;; TiB) echo $((n * 1024 ** 4)) ;;
    *) return 1 ;;
  esac
}

# size_human BYTES — the largest whole binary unit, for the host report.
size_human() {
  local b="$1"
  if [ "$b" -ge $((1024 ** 4)) ] && [ $((b % (1024 ** 4))) -eq 0 ]; then echo "$((b / 1024 ** 4))TiB"
  elif [ "$b" -ge $((1024 ** 3)) ]; then echo "$((b / 1024 ** 3))GiB"
  elif [ "$b" -ge $((1024 ** 2)) ]; then echo "$((b / 1024 ** 2))MiB"
  else echo "${b}B"; fi
}

# size_resolve SPEC — "cpu memory disk" for a preset name or a
# <cpu>/<memory>/<disk> triple; returns 1 for anything else.
size_resolve() {
  local spec="$1" c m d
  if size_preset "$spec" >/dev/null 2>&1; then size_preset "$spec"; return 0; fi
  IFS=/ read -r c m d <<<"$spec"
  [ "$spec" = "$c/$m/$d" ] || return 1
  size_valid_cpu "$c" && size_valid_amount "$m" && size_valid_amount "$d" || return 1
  echo "$c $m $d"
}

# size_spec_of CPU MEMORY DISK — the roster token's value: the preset name
# when the three figures are exactly one, else the triple.
size_spec_of() {
  local p
  for p in $SIZE_PRESET_NAMES; do
    [ "$(size_preset "$p")" = "$1 $2 $3" ] && { echo "$p"; return; }
  done
  echo "$1/$2/$3"
}

# roster_size_of ROSTER BOX — the raw `size=` token on BOX's line, or nothing.
roster_size_of() {
  awk -v box="$2" '
    $1 == box && $1 !~ /^#/ {
      for (i = 4; i <= NF; i++) if ($i ~ /^size=/) { print substr($i, 6); exit }
      exit
    }' "$1" 2>/dev/null
}

# size_role_default ROLES_DIR ROLE[,ROLE…] — "cpu memory disk" from the role
# confs, sourced in the line's order in a subshell so the last one's figures
# win, exactly as create_box reads them.
size_role_default() {
  (
    BOX_CPU="" BOX_MEMORY="" BOX_DISK=""
    for r in ${2//,/ }; do
      # shellcheck disable=SC1090
      . "$1/$r.conf" 2>/dev/null || exit 1
    done
    [ -n "$BOX_CPU" ] && [ -n "$BOX_MEMORY" ] && [ -n "$BOX_DISK" ] || exit 1
    echo "$BOX_CPU $BOX_MEMORY $BOX_DISK"
  )
}

# size_roster_set ROSTER BOX SPEC — rewrite BOX's line with `size=SPEC`, or
# with no size token when SPEC is empty; every other line and token kept.
size_roster_set() {
  local target tmp
  target="$(readlink -f "$1")"
  tmp="$(mktemp "$(dirname "$target")/.roster.XXXXXX")" || return 1
  awk -v n="$2" -v s="$3" '
    /^[[:space:]]*(#|$)/ { print; next }
    $1 == n {
      out = ""
      for (i = 1; i <= NF; i++) if ($i !~ /^size=/) out = out (out == "" ? "" : " ") $i
      if (s != "") out = out "  size=" s
      print out; next
    }
    { print }' "$target" >"$tmp" || { rm -f "$tmp"; return 1; }
  chmod --reference="$target" "$tmp" 2>/dev/null || true
  mv -f "$tmp" "$target"
}

# size_same A B — two "cpu memory disk" readings name the same size (units
# normalised: incus may hand a size back in another unit than it was given).
size_same() {
  local ac am ad bc bm bd
  read -r ac am ad <<<"$1"; read -r bc bm bd <<<"$2"
  [ "$ac" = "$bc" ] || return 1
  [ "$(size_bytes "$am" 2>/dev/null)" = "$(size_bytes "$bm" 2>/dev/null)" ] || return 1
  [ "$(size_bytes "$ad" 2>/dev/null)" = "$(size_bytes "$bd" 2>/dev/null)" ]
}

# size_apply BOX CPU MEMORY DISK — set the three limits on a STOPPED box
# through box's own door ('box incus', the route box new --help names). The
# root disk is `device set` when the instance carries its own root device and
# `device override` when its root comes from a profile. Prints one line per
# figure that could not be set; returns 1 when any could not.
size_apply() {
  local box="$1" cpu="$2" mem="$3" disk="$4" rc=0
  box incus "$box" -- config set "{}" limits.cpu "$cpu" </dev/null >/dev/null 2>&1 \
    || { echo "  $box: cpu could not be set to $cpu"; rc=1; }
  box incus "$box" -- config set "{}" limits.memory "$mem" </dev/null >/dev/null 2>&1 \
    || { echo "  $box: memory could not be set to $mem"; rc=1; }
  box incus "$box" -- config device set "{}" root "size=$disk" </dev/null >/dev/null 2>&1 \
    || box incus "$box" -- config device override "{}" root "size=$disk" </dev/null >/dev/null 2>&1 \
    || { echo "  $box: disk could not be set to $disk"; rc=1; }
  return "$rc"
}

# --- the host's room ---------------------------------------------------------
#
# What a resize is weighed against: the host's own CPUs, memory and the
# storage pool the boxes live on, beside what every box this account can see
# is allotted. Allotted is not used: incus does not reserve a VM's memory or
# its root disk up front, so the sums can exceed the host (overcommit) and run
# fine until the boxes actually fill them. Memory is the figure that kills —
# a host that runs out OOM-kills qemu (#845) — so it is weighed against the
# boxes RUNNING, and the others are reported.

# CREW_HOST_CPUS, CREW_HOST_MEM_BYTES and CREW_HOST_MEM_AVAILABLE_BYTES stand
# in for the host's own readings (the suites' fixtures, and an operator who
# wants to weigh against less than the machine has).
host_cpus() { [ -z "${CREW_HOST_CPUS:-}" ] || { echo "$CREW_HOST_CPUS"; return; }; nproc 2>/dev/null || echo 0; }
host_mem_bytes() { # total|available
  if [ "$1" = available ]; then
    [ -z "${CREW_HOST_MEM_AVAILABLE_BYTES:-}" ] || { echo "$CREW_HOST_MEM_AVAILABLE_BYTES"; return; }
  else
    [ -z "${CREW_HOST_MEM_BYTES:-}" ] || { echo "$CREW_HOST_MEM_BYTES"; return; }
  fi
  local key=MemTotal
  [ "$1" = available ] && key=MemAvailable
  awk -v k="$key:" '$1 == k { print $2 * 1024; exit }' /proc/meminfo 2>/dev/null || echo 0
}

# host_pool_bytes — "total used pool-name" of the pool box roots its boxes on,
# or nothing when this account cannot read it (a restricted grant may not).
host_pool_bytes() {
  local pool info total used
  pool="$(incus profile device get box-profile root pool </dev/null 2>/dev/null || true)"
  [ -n "$pool" ] || pool=default
  info="$(incus storage info "$pool" </dev/null 2>/dev/null || true)"
  total="$(awk -F': *' 'tolower($1) ~ /total space/ { print $2; exit }' <<<"$info" | tr -d ' ')"
  used="$(awk -F': *' 'tolower($1) ~ /space used/ { print $2; exit }' <<<"$info" | tr -d ' ')"
  total="$(size_bytes "$total" 2>/dev/null || true)"
  used="$(size_bytes "$used" 2>/dev/null || true)"
  [ -n "$total" ] && [ -n "$used" ] || return 0
  echo "$total $used $pool"
}

# host_grant_caps — "cpu memory disk" the account's restricted grant caps its
# project at (box grant), each "-" when uncapped or unreadable.
host_grant_caps() {
  local p c m d
  p="user-$(id -u)"
  c="$(incus project get "$p" limits.cpu </dev/null 2>/dev/null || true)"
  m="$(incus project get "$p" limits.memory </dev/null 2>/dev/null || true)"
  d="$(incus project get "$p" limits.disk </dev/null 2>/dev/null || true)"
  echo "${c:--} ${m:--} ${d:--}"
}
