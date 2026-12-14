#!/usr/bin/env bash
#
# Installs this repo's zsh configuration into your home folder:
#     zshenv  zshrc  zsh_plugins.txt  p10k.zsh  ->  ~/.zshenv  ~/.zshrc  ...
#     zsh/<path>                                 ->  ~/.zsh/<path>
# A home file that differs from the repo's copy is first saved to
# ~/.windowsconfig-backup/<date>-<time>/, at the same path relative to ~. Files that
# are already identical are left alone, so running it again changes nothing.
#
# Secrets stay out of the repo: its zshrc sources ~/.zshrc.local, which is not
# tracked. `export` lines of the current ~/.zshrc whose names contain TOKEN, SECRET,
# PASSWORD or API_KEY are moved to ~/.zshrc.local before ~/.zshrc is replaced. Only
# their names are printed.
#
# Not installed: gitconfig (~/.gitconfig also lists this machine's `git maintenance`
# repos, which the repo's copy doesn't have) and scripts/.
#
# Usage: install.sh [-n|--dry-run]
#   -n, --dry-run  only show what would change
#
# Run it from Git Bash or zsh (MSYS). To undo an install, copy its backup back with
# plain cp, which gives the files a new date:
#     cp -r ~/.windowsconfig-backup/<date>-<time>/. ~
# (cp -p or -a would keep the old dates, and zsh would go on loading the .zwc it
# compiled from the replaced file, because that .zwc would be newer.)

set -euo pipefail

dry_run=false
case "${1-}" in
  -n|--dry-run) dry_run=true ;;
  '') ;;
  *) echo "usage: $(basename "$0") [-n|--dry-run]" >&2; exit 2 ;;
esac

# WSL's bash.exe can come first in PATH when this is started from PowerShell or cmd,
# and its $HOME is a different folder.
if [[ $OSTYPE != msys* && $OSTYPE != cygwin* ]]; then
  echo "Run this from Git Bash or zsh (MSYS), not from $OSTYPE." >&2
  exit 1
fi

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
backup_base=$HOME/.windowsconfig-backup/$(date +%Y%m%d-%H%M%S)
backup=$backup_base
# A second run within the same second must not write into the first run's backup.
for (( n = 1; ; n++ )); do
  [[ -e $backup ]] || break
  backup=$backup_base-$n
done
secret_re='^export [A-Za-z0-9_]*(TOKEN|SECRET|PASSWORD|API_KEY)[A-Za-z0-9_]*='

say() { printf '%-14s %s\n' "$1" "$2"; }

# repo path:path under ~
files=(zshenv:.zshenv zshrc:.zshrc zsh_plugins.txt:.zsh_plugins.txt p10k.zsh:.p10k.zsh)
while IFS= read -r f; do
  files+=("$f:.$f")
done < <(cd "$repo" && find zsh -type f | sort)

# Secrets go first, while the current ~/.zshrc still has them.
move_secrets() {
  local zshrc=$HOME/.zshrc local_file=$HOME/.zshrc.local lines names
  [[ -f $zshrc ]] || return 0
  lines=$(grep -E "$secret_re" "$zshrc" || true)
  # A line that ~/.zshrc.local already has is not added again.
  if [[ -n $lines && -f $local_file ]]; then
    lines=$(printf '%s\n' "$lines" | grep -vxF -f "$local_file" || true)
  fi
  [[ -n $lines ]] || return 0
  names=$(printf '%s\n' "$lines" | sed -E 's/^export ([A-Za-z0-9_]+)=.*/\1/' | paste -sd' ')
  if $dry_run; then
    say "would move" "$names from ~/.zshrc to ~/.zshrc.local"
  else
    (umask 077 && printf '%s\n' "$lines" >> "$local_file")
    say "moved" "$names from ~/.zshrc to ~/.zshrc.local"
  fi
}
move_secrets

changed=0
replaced=0
plugins_changed=false
for pair in "${files[@]}"; do
  src=$repo/${pair%%:*}
  rel=${pair#*:}
  dst=$HOME/$rel
  if [[ -f $dst ]] && cmp -s "$src" "$dst"; then
    say "unchanged" "~/$rel"
    continue
  fi
  changed=$((changed + 1))
  if [[ $rel == .zsh_plugins.txt ]]; then plugins_changed=true; fi
  if $dry_run; then
    if [[ -e $dst ]]; then say "would replace" "~/$rel"; else say "would add" "~/$rel"; fi
    continue
  fi
  action=added
  if [[ -e $dst ]]; then
    mkdir -p "$(dirname "$backup/$rel")"
    cp -p "$dst" "$backup/$rel"
    action=replaced
    replaced=$((replaced + 1))
  fi
  mkdir -p "$(dirname "$dst")"
  cp "$src" "$dst"
  # The .zwc that zsh compiled from the old file goes; zsh compiles the new one when it
  # next starts.
  rm -f "$dst.zwc"
  say "$action" "~/$rel"
done

echo
if $dry_run; then
  echo "Dry run: $changed file(s) would change. Nothing was written."
elif (( changed == 0 )); then
  echo "Everything is already up to date."
else
  if (( replaced > 0 )); then
    echo "The replaced files were saved to ~${backup#"$HOME"}/"
    echo "To undo:  cp -r ~${backup#"$HOME"}/. ~"
  fi
  if $plugins_changed; then
    echo "zsh rebuilds ~/.zsh_plugins.zsh from ~/.zsh_plugins.txt when it next starts."
  fi
  echo "Open a new tab, or run exec zsh -l, to load the new configuration."
fi
