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

# chain_hits <absolute path>: true (0) when the path reaches a directory of lsn-socle by any hop, not only by its end (lsn-security, round 11 on 31ef0b7,
# MUST-2: a link inside such a directory belongs to the container, which can point it elsewhere after a check of its end, so a PATH entry, a program, its
# directory or ENV that went through one was judged benign and then ran or read what the container chose). The path is walked one component at a time,
# from /: every prefix reached is judged, and a link is read one hop at a time (readlink without -f) and its target, made absolute, is walked in its turn,
# so the written path, each link target and the end are judged as the prefixes they are (in_lsn_dirs matches a directory of lsn-socle anywhere in a path).
# 40 links at most; a link that cannot be read, too many links or a path that is not absolute is a yes (fails closed). A component that does not exist
# is taken as written, like realpath --canonicalize-missing. Round 11 on 4e51ca6: anything under /proc is a yes, however it is spelled (//proc,
# /usr/../proc, /dev/fd/.. through its link: S3); the written form is judged whole, at the start and at each link with what follows it, so a linked
# ~/.cache still shows .cache/lsn-socle (S4); a prefix of 4096 bytes or more, or a directory that cannot be searched, is a yes, not a component taken as
# missing (S5: the test for a link then failed and the walk went on as if nothing were there).
chain_hits() {
  case $1 in /*) ;; *) return 0 ;; esac
  in_lsn_dirs "$1" && return 0
  ch_rest=$1; ch_cur=; ch_hops=0
  while [ -n "$ch_rest" ]; do
    case $ch_rest in /*) ch_rest=${ch_rest#/}; continue ;; esac
    ch_comp=${ch_rest%%/*}
    case $ch_rest in */*) ch_rest=/${ch_rest#*/} ;; *) ch_rest= ;; esac
    case $ch_comp in
      .) continue ;;
      ..) ch_cur=${ch_cur%/*}; continue ;;
    esac
    ch_next=$ch_cur/$ch_comp
    case $ch_next in /proc|/proc/*) return 0 ;; esac
    [ "${#ch_next}" -lt 4096 ] || return 0
    in_lsn_dirs "$ch_next" && return 0
    if [ -n "$ch_cur" ] && [ -d "$ch_cur" ] && [ ! -x "$ch_cur" ]; then return 0; fi
    if [ -L "$ch_next" ]; then
      in_lsn_dirs "$ch_next$ch_rest" && return 0
      ch_hops=$((ch_hops + 1))
      [ "$ch_hops" -le 40 ] || return 0
      ch_t=$(readlink -- "$ch_next" && echo .) || return 0
      ch_t=${ch_t%.}; ch_t=${ch_t%"
"}
      [ -n "$ch_t" ] || return 0
      case $ch_t in /*) ;; *) ch_t=$ch_cur/$ch_t ;; esac
      ch_rest=$ch_t$ch_rest; ch_cur=
      in_lsn_dirs "$ch_rest" && return 0
    else
      ch_cur=$ch_next
    fi
  done
  return 1
}

# real_hits <path>: the second check of the same rule on the real path that realpath gives (round 11 on 4e51ca6, S3): inside a directory of lsn-socle or
# under /proc; a path that realpath cannot give is a yes.
real_hits() {
  rh=$(realpath --canonicalize-missing -- "$1" 2>/dev/null) || return 0
  case $rh in /proc|/proc/*) return 0 ;; esac
  in_lsn_dirs "$rh"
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

# path_rules: no entry of RUN_PATH (absolute entries only, already) is, or is inside, a directory of lsn-socle, by its written path, by a link on its way
# or by its real path (chain_hits): podman, the AWS CLI, python3 and the navigator are found there, and get it, and a container of a run may have written
# what such a directory holds (L-c). An empty RUN_PATH is a no (round 11 on 31ef0b7, SHOULD-3: bash's command -v with PATH= finds ./skopeo). No entry
# under /proc (/proc/self/cwd is judged at the tree and used from the directory of a run) and no ~ or % in an entry (bash expands ~, dash reads %func).
path_rules() {
  [ -n "$RUN_PATH" ] || fail "PATH holds no absolute directory"
  set -f; old_ifs=$IFS; IFS=:
  for dir in $RUN_PATH; do
    IFS=$old_ifs
    case $dir in
      /proc|/proc/*) fail "PATH holds $dir, under /proc: take it out of PATH" ;;
      *'~'*|*%*) fail "PATH holds $dir, with a ~ or a %: take it out of PATH" ;;
    esac
    if chain_hits "$dir" || real_hits "$dir"; then
      fail "PATH holds $dir, a directory of lsn-socle that the containers of the runs can write (or a link into one): take it out of PATH"
    fi
    IFS=:
  done
  IFS=$old_ifs; set +f
}

# program_rules <label> <absolute path>: a program that runs on the host is not, and does not resolve into, a directory of lsn-socle, nor does the
# interpreter of its #! line (lsn-security, round 10, B-1: a navigator planted in ~/.cache/lsn-socle/bin, or NAVIGATOR under the output root, ran).
# Every hop is judged (chain_hits, round 11 on 31ef0b7, MUST-2): the path of the program, so also each directory on its way (a python of a virtual
# environment reached through a linked directory reads pyvenv.cfg and site-packages from that directory), and the interpreter.
program_rules() {
  case $2 in /*) ;; *) fail "$1 does not resolve to an absolute path ($2)" ;; esac
  r=$(realpath --canonicalize-existing -- "$2") || fail "$1 cannot be resolved ($2)"
  if chain_hits "$2" || real_hits "$r"; then
    fail "$1 is $2, in a directory of lsn-socle that the containers of the runs can write (or reached through a link into one): never run it"
  fi
  # a python of a virtual environment reads pyvenv.cfg, lib/ and lib64/ next to the directory it is run from, and the home= of pyvenv.cfg, also under -I
  # (round 11 on 4e51ca6, S6): beside the written path and beside the real one, each is judged like the program; a pyvenv.cfg that cannot be read is a no
  for pr_d in "${2%/*}" "${r%/*}"; do
    for pr_x in "$pr_d/../pyvenv.cfg" "$pr_d/../lib" "$pr_d/../lib64"; do
      [ -e "$pr_x" ] || [ -L "$pr_x" ] || continue
      if chain_hits "$pr_x" || real_hits "$pr_x"; then fail "$1 is in a virtual environment that reads $pr_x, in a directory of lsn-socle: never run it"; fi
    done
    [ -e "$pr_d/../pyvenv.cfg" ] || continue
    pr_home=$(sed -n 's/^[ \t]*home[ \t]*=[ \t]*//p' "$pr_d/../pyvenv.cfg") || fail "$1: $pr_d/../pyvenv.cfg cannot be read"
    if [ -n "$pr_home" ] && { chain_hits "$pr_home" || real_hits "$pr_home"; }; then
      fail "$1 is in a virtual environment whose home is $pr_home, in a directory of lsn-socle (or not an absolute path): never run it"
    fi
  done
  # fails closed (round 11, nit): a program that cannot be read is a no, and so is an interpreter that is not an absolute path (it would be found from
  # the working directory); a program without a #! line (a binary) has no interpreter to judge. The name of the interpreter ends at a space or a tab,
  # as the kernel reads it (round 11 on 31ef0b7, nit: [[:space:]] also stopped at \v, \f and \r). An interpreter that is itself a script is followed, four
  # levels at most, as the kernel does (round 11 on 4e51ca6, S7); env is taken with a plain name only, found on the PATH that was judged: env with an
  # option or an absolute path is a no.
  [ -r "$r" ] || fail "$1 cannot be read ($r)"
  pr_tab=$(printf '\t')
  pr_f=$r; pr_level=0
  while :; do
    pr_line=$(head -c 512 -- "$pr_f" 2>/dev/null | sed -n "1s/^#![ $pr_tab]*//p" 2>/dev/null) || pr_line=
    i=${pr_line%%[ "$pr_tab"]*}
    case $i in
      '') return 0 ;;
      /*) ;;
      *) fail "$1 has an interpreter that is not an absolute path ($i)" ;;
    esac
    if chain_hits "$i" || real_hits "$i"; then fail "$1 runs $i, in a directory of lsn-socle that the containers of the runs can write (or reached through a link into one)"; fi
    if [ "${i##*/}" = env ]; then
      pr_arg=${pr_line#"$i"}; pr_arg=${pr_arg#"${pr_arg%%[! "$pr_tab"]*}"}; pr_arg=${pr_arg%%[ "$pr_tab"]*}
      case $pr_arg in
        ''|-*|*/*) fail "$1 runs env with an option or a path ($pr_arg): name the interpreter, or give its absolute path on the #! line" ;;
      esac
      return 0
    fi
    pr_level=$((pr_level + 1))
    [ "$pr_level" -lt 4 ] || fail "$1 has more than four levels of interpreters"
    pr_f=$(realpath --canonicalize-existing -- "$i") || fail "$1: its interpreter $i cannot be resolved"
    [ -r "$pr_f" ] || fail "$1: its interpreter $pr_f cannot be read"
  done
}

# on_run_path <name>: a program of that name is on RUN_PATH. PATH is set in a subshell only (round 11 on 31ef0b7, SHOULD-6: set in this shell, a signal
# in that window ran the EXIT trap, and its rm, from RUN_PATH).
on_run_path() { op=$(PATH=$RUN_PATH; command -v "$1") || op=; case $op in /*) return 0 ;; esac; return 1; }

# resolve_program <label> <name or path> <tree>: sets PROGRAM to the absolute path of the program that will run (a name is found on RUN_PATH, the PATH
# of the caller, set in a subshell for that search only (SHOULD-6); a relative path is taken under <tree>), an executable file judged by program_rules,
# every hop of it. The caller runs PROGRAM, the path that was judged.
resolve_program() {
  case $2 in
    ''|-*) fail "$1: '$2' is not a program name" ;;
    /*) PROGRAM=$2 ;;
    */*) PROGRAM=$3/$2 ;;
    *) PROGRAM=$(PATH=$RUN_PATH; command -v "$2") || PROGRAM=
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
  ans=$(timeout -k 5 60 env -i "$@" "$eng" info --format '{{.Host.Security.Rootless}}' </dev/null 2>/dev/null) || ans=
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
# Latin locale could read it as a control. GNU sed (-u: each line is written as soon as it is read). A c2 that ends a line becomes a `?` too (round 11 on
# 31ef0b7, SHOULD-2: two filtered streams printed one after the other, the last line of the first ending in c2 and the next starting with 9b, joined a C1).
# Residual: sed holds a whole line, so a line without end grows the memory of this process (measured: 6 MiB for a line of 2 MiB).
filter_out() { LC_ALL=C sed -u 's/[\x00-\x08\x0b-\x1f\x7f]/?/g; s/\xc2[\x80-\x9f]/?/g; s/\xc2$/?/'; }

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
