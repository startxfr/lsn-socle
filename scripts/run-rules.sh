# shellcheck shell=sh
# Rules shared by scripts/make-run.sh and scripts/navigator.sh (lsn-security, round 10, L-a to L-c): one text, so that the two cannot drift apart.
# Sourced from the root of the tree (. ./scripts/run-rules.sh), never run. The caller defines fail <message>, which exits, and RUN_PATH, the judged PATH of
# the caller (absolute entries only), where the programs of the person are found; the tools of these functions come from PATH, /usr/bin:/bin (C2).

# in_lsn_dirs <path>: the path is one of the directories of lsn-socle that the containers of the runs write or that the runs read from them (the output
# root, the cache root, the AWS and secrets directories under ~/.config/lsn, the SSO cache, the state directory), or is inside one of them.
in_lsn_dirs() {
  case "$1/" in
    */.cache/lsn-socle/*|*/.local/share/lsn-socle/*|*/.config/lsn/*|*/.aws/sso/cache/*|*/.local/state/lsn-socle/*) return 0 ;;
  esac
  return 1
}

# home_rules: HOME is read by the checker, by podman (containers.conf under XDG_CONFIG_HOME) and by everything the navigator locates (round 9, N2; L-a). It must
# be a directory of yours, not a link, that only you can write (a stat that fails is a no), with a plain real path, and not inside a directory of lsn-socle
# (sixth pass, F5: it would take AWS_DIR, the user site, the settings of podman and the state of the run from what a container wrote). Sets HOME_REAL.
home_rules() {
  [ -d "$HOME" ] && [ ! -L "$HOME" ] || fail "HOME is not a directory"
  # shellcheck disable=SC2015  # fail exits: a stat that fails stops here, never runs on
  o=$(stat -c %u "$HOME") && m=$(stat -c %A "$HOME") || fail "HOME cannot be read"
  [ "$o" = "$(id -u)" ] || fail "HOME is not yours: its owner is another user"
  case $m in ?????w????|????????w?) fail "HOME can be written by the group or by everyone" ;; esac
  HOME_REAL=$(realpath --canonicalize-existing -- "$HOME") || fail "HOME cannot be resolved"
  case $HOME_REAL in /*) ;; *) fail "HOME does not resolve to an absolute path" ;; esac
  case $HOME_REAL in *[!A-Za-z0-9._/-]*) fail "HOME has a character that is not allowed in its path ($HOME_REAL)" ;; esac
  if in_lsn_dirs "$HOME_REAL"; then
    fail "HOME is inside a directory of lsn-socle ($HOME_REAL): give your own home"
  fi
}

# locale_rules: the variables of the terminal that reach the navigator and podman, one line of plain characters each, or unset (round 8, MF-2; L-b).
locale_rules() {
  for n in LANG LC_ALL LC_CTYPE TERM; do
    eval "v=\${$n:-}"
    [ -n "$v" ] || continue
    case $n in TERM) re='[A-Za-z0-9._+-]{1,40}' ;; *) re='[A-Za-z0-9._@-]{1,40}' ;; esac
    case $v in *'
'*) fail "$n is empty or has a character that is not allowed" ;; esac
    printf '%s\n' "$v" | LC_ALL=C grep -Eq "^($re)\$" || fail "$n is empty or has a character that is not allowed"
  done
}

# path_rules: no entry of RUN_PATH (absolute entries only, already) is, or is inside, a directory of lsn-socle, by its written path or by its real path:
# podman, the AWS CLI, python3 and the navigator are found there, and get it, and a container of a run may have written what such a directory holds (L-c).
path_rules() {
  set -f; old_ifs=$IFS; IFS=:
  for dir in $RUN_PATH; do
    IFS=$old_ifs
    r=$(realpath --canonicalize-missing -- "$dir") || fail "PATH holds $dir, which cannot be resolved"
    if in_lsn_dirs "$dir" || in_lsn_dirs "$r"; then
      fail "PATH holds $dir, a directory of lsn-socle that the containers of the runs can write: take it out of PATH"
    fi
    IFS=:
  done
  IFS=$old_ifs; set +f
}

# program_rules <label> <absolute path>: a program that runs on the host is not, and does not resolve into, a directory of lsn-socle, nor does the
# interpreter of its #! line (lsn-security, round 10, B-1: a navigator planted in ~/.cache/lsn-socle/bin, or NAVIGATOR under the output root, ran).
program_rules() {
  case $2 in /*) ;; *) fail "$1 does not resolve to an absolute path ($2)" ;; esac
  r=$(realpath --canonicalize-existing -- "$2") || fail "$1 cannot be resolved ($2)"
  if in_lsn_dirs "$2" || in_lsn_dirs "$r"; then
    fail "$1 is $2, in a directory of lsn-socle that the containers of the runs can write: never run it"
  fi
  # fails closed (round 11, nit): a program that cannot be read is a no, and so is an interpreter that is not an absolute path (it would be found from
  # the working directory); a program without a #! line (a binary) has no interpreter to judge
  [ -r "$r" ] || fail "$1 cannot be read ($r)"
  i=$(head -c 512 -- "$r" 2>/dev/null | sed -n '1s/^#![[:space:]]*\([^[:space:]]*\).*/\1/p' 2>/dev/null) || i=
  case $i in
    '') ;;
    /*) ri=$(realpath --canonicalize-missing -- "$i") || fail "$1 has an interpreter that cannot be resolved ($i)"
        if in_lsn_dirs "$i" || in_lsn_dirs "$ri"; then fail "$1 runs $i, in a directory of lsn-socle that the containers of the runs can write"; fi ;;
    *) fail "$1 has an interpreter that is not an absolute path ($i)" ;;
  esac
}

# on_run_path <name>: a program of that name is on RUN_PATH (PATH is set for the search and put back)
on_run_path() { op_path=$PATH; PATH=$RUN_PATH; op=$(command -v "$1") || op=; PATH=$op_path; case $op in /*) return 0 ;; esac; return 1; }

# resolve_program <label> <name or path> <tree>: sets PROGRAM to the absolute path of the program that will run (a name is found on RUN_PATH, the PATH
# of the caller, set for that search and put back: an assignment before a builtin is not kept the same way by every sh; a relative path is taken under
# <tree>), an executable file judged by program_rules. The caller runs PROGRAM, the path that was judged.
resolve_program() {
  case $2 in
    ''|-*) fail "$1: '$2' is not a program name" ;;
    /*) PROGRAM=$2 ;;
    */*) PROGRAM=$3/$2 ;;
    *) rp_path=$PATH; PATH=$RUN_PATH; PROGRAM=$(command -v "$2") || PROGRAM=; PATH=$rp_path
       [ -n "$PROGRAM" ] || fail "$1: $2 is not found" ;;
  esac
  case $PROGRAM in /*) ;; *) fail "$1: $2 is not found as a program" ;; esac
  [ -f "$PROGRAM" ] && [ -x "$PROGRAM" ] || fail "$1: $PROGRAM is not an executable file"
  program_rules "$1" "$PROGRAM"
}

# uid_rules: never as root. The runner mounts some paths of the host read-write (/etc/ssh/ when the host has its SSH known hosts), which only rootless
# podman keeps out of reach of the container (lsn-security, round 10: found by the engine argument vector test in CI). The current uid, whatever it is, is
# mapped through /proc/self/uid_map (the line where start <= uid < start + count gives host start + uid - start): a host uid of 0 is refused, and so is
# an id or a map that cannot be read, or a uid outside the map (lsn-security, round 11, LOW on f078741: only uid 0 was looked up, so a namespace that root
# made with the line 1000 0 1 passed). The root of a rootless container (0 1000 1), where the tests run, maps to the user and passes. engine_rules then
# asks the engine itself.
uid_rules() {
  uid=$(id -u) || fail "the user id cannot be read"
  case $uid in ''|*[!0-9]*) fail "the user id cannot be read" ;; esac
  host=$(awk -v u="$uid" 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $1 + 0 <= u + 0 && u + 0 < $1 + $3 \
    { printf "%.0f\n", $2 + u - $1; exit }' /proc/self/uid_map 2>/dev/null) || host=
  case $host in
    ''|*[!0-9]*) fail "the user id $uid is not in /proc/self/uid_map: run it as your own user, with rootless podman" ;;
    0) if [ "$uid" != 0 ]; then
         fail "do not run as root: the user id $uid maps to root of the user namespace above (a toolbox or a distrobox with keep-id, or a" \
           "namespace that root made): run it on the host, as your own user"
       fi
       fail "do not run as root: run it as your own user, with rootless podman" ;;
  esac
}

# engine_rules <podman> <HOME of the run> <home>: the engine itself runs rootless (lsn-security, round 11, S1: the effect, not the uid of the caller). It is
# asked under an empty environment plus the list that the navigator and podman get (RUN_PATH as PATH, the XDG directories derived from the checked home,
# the runtime directory and the bus of the user); an error, an empty answer, no answer within 60 seconds or anything but exactly true is a no.
engine_rules() {
  eng=$1
  set -- "HOME=$2" "PATH=$RUN_PATH" "XDG_CONFIG_HOME=$3/.config" "XDG_DATA_HOME=$3/.local/share"
  rt=/run/user/$(id -u)
  if [ -d "$rt" ]; then set -- "$@" "XDG_RUNTIME_DIR=$rt"; fi
  if [ -S "$rt/bus" ]; then set -- "$@" "DBUS_SESSION_BUS_ADDRESS=unix:path=$rt/bus"; fi
  ans=$(timeout 60 env -i "$@" "$eng" info --format '{{.Host.Security.Rootless}}' </dev/null 2>/dev/null) || ans=
  [ "$ans" = true ] || fail "podman ($eng) does not say that it runs rootless: run it as your own user, with rootless podman"
}

# own_dir <label> <path>: a directory, not a link, yours, and not writable by the group or by everyone
# (fails closed: a stat that fails is a no)
own_dir() {
  [ -d "$2" ] && [ ! -L "$2" ] || fail "$1: $2 is not a directory"
  # shellcheck disable=SC2015  # fail exits: a stat that fails stops here, never runs on
  o=$(stat -c %u "$2") && m=$(stat -c %A "$2") || fail "$1: $2 cannot be read"
  [ "$o" = "$(id -u)" ] || fail "$1: $2 is not yours: its owner is another user"
  case $m in d?????????) ;; *) fail "$1: $2 cannot be read" ;; esac
  case $m in ?????w????|????????w?) fail "$1: $2 can be written by the group or by everyone" ;; esac
}

# own_walk <label> <path>: the path and each of its parents up to HOME_REAL that exist pass own_dir (a link in the middle is refused too), and a walk
# that does not end at the home is refused. Run it before mkdir and chmod, so that nothing is made or changed through a link or in a directory that
# others chose (lsn-security, round 10, B-3), and again after mkdir.
own_walk() {
  q=$2
  while [ "$q" != "$HOME_REAL" ] && [ "$q" != / ]; do
    if [ -e "$q" ] || [ -L "$q" ]; then own_dir "$1" "$q"; fi
    q=$(dirname "$q")
  done
  [ "$q" = "$HOME_REAL" ] || fail "$1: $2 is not under your home ($HOME_REAL)"
}

# filter_out: what a container printed, made harmless for the terminal (lsn-security, round 10, L-d; round 11, C1). Each control character becomes a `?`,
# never deleted (deleting ESC in c2 1b 9b joined c2 9b, a C1 CSI): first the 7-bit controls but the tab (line breaks are the lines of sed), then the C1
# controls written in UTF-8 (c2 80 to c2 9f), last, so that nothing replaced before can make one. The terminal of VSCodium (xterm.js) reads the code points
# 144, 155 and 157 as DCS, CSI and OSC in every state. Other bytes of 0x80 and above stay: the letters, the euro sign and the quotes of UTF-8 are kept.
# Residual: it assumes a UTF-8 terminal; a lone raw byte 0x9b reaches the terminal as it is (VSCodium shows it as U+FFFD), so a terminal in an 8-bit
# Latin locale could read it as a control. GNU sed (-u: each line is written as soon as it is read).
filter_out() { LC_ALL=C sed -u 's/[\x00-\x08\x0b-\x1f\x7f]/?/g; s/\xc2[\x80-\x9f]/?/g'; }

# run_filtered <status file> <command...>: runs the command with stdin from /dev/null (no playbook asks for input, and a container does not read what you
# type), and its output, stdout and stderr together, through filter_out: what a container prints cannot move the cursor, write the clipboard (OSC 52),
# make links or make the terminal answer (lsn-security, round 10, L-d). Returns the status of the command, kept in a file of the caller (sh has no pipefail).
# Its variables have names of their own (rf_*): a caller that keeps a status in rc gets it from the return value only (MD3 survived through a shared rc).
# The status is taken with || so that set -e (make-run.sh calls it as a plain command) does not end the left side of the pipe before it writes the
# status: without it make run lost the status of a navigator that failed and returned 1, with an error about the missing status file.
run_filtered() {
  rf_st=$1; shift
  rm -f -- "$rf_st"
  { rf_rc=0; "$@" </dev/null 2>&1 || rf_rc=$?; echo "$rf_rc" > "$rf_st"; } | filter_out
  rf_status=; { read -r rf_status < "$rf_st"; } 2>/dev/null || rf_status=
  case $rf_status in ''|*[!0-9]*) rf_status=1 ;; esac
  return "$rf_status"
}
