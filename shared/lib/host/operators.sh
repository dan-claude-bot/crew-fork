# shellcheck shell=bash
# shared/lib/host/operators.sh — the floor's operator logins (#923).
#
# Sourced by cli/crew. One login per person instead of the one shared
# CREW_FLOOR_USER/CREW_FLOOR_PASS: each signs in as themselves, the floor's
# journals name who acted, and removing a person is removing their line.
#
# The file (fleet-floor/server/floor/operators.py reads it) is one login per
# line, `<name>:scrypt:<n>:<r>:<p>:<salt b64>:<hash b64>`, at
# CREW_FLOOR_OPERATORS or <data dir>/floor-operators: under the service, the
# account's own data dir, written by the account (the CLI re-runs as it), mode
# 0600. No password is stored or echoed: a password arrives on stdin (or a
# hidden prompt) and leaves as an scrypt hash.
#
# Once the file names one login the floor answers to those logins only; with
# none, to the shared login, as before.

OPERATOR_MIN_PASSWORD=12

operators_file() { printf '%s\n' "${CREW_FLOOR_OPERATORS:-$CREW_DATA_DIR/floor-operators}"; }
operators_names() {
  local f
  f="$(operators_file)"
  [ -r "$f" ] || return 0
  awk -F: '!/^[[:space:]]*(#|$)/ && NF == 7 && $2 == "scrypt" { print $1 }' "$f"
}
operator_valid_name() { [[ "$1" =~ ^[a-z][a-z0-9._-]{0,31}$ ]]; }

# operator_hash — the scrypt line's tail for the password on stdin.
operator_hash() {
  python3 -c '
import base64, hashlib, os, sys
pw = sys.stdin.buffer.read()
salt = os.urandom(16)
n, r, p = 2 ** 14, 8, 1
d = hashlib.scrypt(pw, salt=salt, n=n, r=r, p=p, dklen=32)
print("scrypt:%d:%d:%d:%s:%s" % (n, r, p, base64.b64encode(salt).decode(), base64.b64encode(d).decode()))'
}

# operators_write NAME [LINE] — the file with NAME's line replaced by LINE, or
# removed when LINE is empty; every other line kept. Written beside the file
# and moved over it, 0600.
operators_write() {
  local f dir tmp
  f="$(operators_file)"; dir="$(dirname "$f")"
  mkdir -p "$dir" || return 1
  tmp="$(mktemp "$dir/.floor-operators.XXXXXX")" || return 1
  chmod 600 "$tmp"
  { [ ! -f "$f" ] || awk -F: -v n="$1" '$1 != n' "$f"; [ -z "${2:-}" ] || printf '%s\n' "$2"; } >"$tmp" \
    || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$f"
}

cmd_operator() {
  local sub="${1:-list}"; shift || true
  case "$sub" in
    list) operator_list "$@" ;;
    add) operator_add "$@" ;;
    rm|remove) operator_rm "$@" ;;
    *) usage_error "usage: $(synopsis_of operator)" ;;
  esac
}

operator_list() {
  [ "$#" -eq 0 ] || usage_error "usage: $(synopsis_of operator)"
  local names n
  names="$(operators_names)"
  n="$(grep -c . <<<"$names" || true)"
  if [ "$n" -eq 0 ]; then
    echo "no operator logins ($(operators_file)): the floor opens with its one shared login (CREW_FLOOR_USER/CREW_FLOOR_PASS)"
    echo "give each person their own: crew operator add <name>"
    return 0
  fi
  echo "$n operator login(s) in $(operators_file) — the floor answers to these and not to the shared password:"
  local -a list
  mapfile -t list <<<"$names"
  printf '  %s\n' "${list[@]}"
}

operator_add() {
  local name="" generate=0 pw pw2
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --generate) generate=1; shift ;;
      --*) usage_error "unknown argument '$1' (usage: $(synopsis_of operator))" ;;
      *) [ -z "$name" ] || usage_error "usage: $(synopsis_of operator)"; name="$1"; shift ;;
    esac
  done
  [ -n "$name" ] || usage_error "usage: $(synopsis_of operator)"
  operator_valid_name "$name" || usage_error "a login name is lower case, a letter first, letters, digits, . _ or -, at most 32: not '$name'"
  if [ "$generate" -eq 1 ]; then
    pw="$(head -c 24 /dev/urandom | base64 | tr -d '/+=' | cut -c1-24)"
  elif [ -t 0 ]; then
    read -r -s -p "password for $name (at least $OPERATOR_MIN_PASSWORD characters): " pw; echo
    read -r -s -p "again: " pw2; echo
    [ "$pw" = "$pw2" ] || die "the two passwords differ — nothing written"
  else
    IFS= read -r pw || [ -n "$pw" ] || die "no password on stdin — pipe one in, run it at a terminal for a hidden prompt, or pass --generate"
  fi
  [ "${#pw}" -ge "$OPERATOR_MIN_PASSWORD" ] || die "a password is at least $OPERATOR_MIN_PASSWORD characters — nothing written"
  case "$pw" in *:*) die "a password cannot contain ':' (Basic auth splits on it) — nothing written" ;; esac
  local had first=0 line
  had="$(operators_names | grep -cx -- "$name" || true)"
  [ -n "$(operators_names)" ] || first=1
  line="$name:$(printf '%s' "$pw" | operator_hash)" || die "could not hash the password (python3 with hashlib.scrypt is needed)"
  operators_write "$name" "$line" || die "could not write $(operators_file)"
  if [ "$had" -gt 0 ]; then echo "$name: password replaced"; else echo "$name: added"; fi
  [ "$generate" -eq 0 ] || echo "  password  $pw   (shown once — it is stored only as a hash)"
  if [ "$first" -eq 1 ]; then
    echo "  the floor now answers to operator logins only: the shared password no longer opens it (it reads the file on the next request; no restart)"
  fi
}

operator_rm() {
  [ "$#" -eq 1 ] || usage_error "usage: $(synopsis_of operator)"
  local name="$1"
  grep -qx -- "$name" <<<"$(operators_names)" || die "no operator login '$name' ($(operators_file))"
  operators_write "$name" "" || die "could not write $(operators_file)"
  echo "$name: removed — their next request to the floor is refused"
  if [ -z "$(operators_names)" ]; then
    echo "  no login left: the floor opens with its shared login again (CREW_FLOOR_USER/CREW_FLOOR_PASS)"
  fi
}
