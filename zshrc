#zmodload zsh/zprof

# Guiding rule for this file: under MSYS/Cygwin every fork() and every external
# program costs tens of milliseconds (much more when Windows has paged the shell
# out while you were in another window). Anything that runs per keystroke or per
# prompt must be pure zsh. See ~/.zshenv for the /etc/profile replacement.

# ---------------------------------------------------------------- avoid forks in plugins
# p10k decides whether this is an SSH session with `who -m` (fork + exec, and a scan of
# every PATH directory to find `who`) on every start: 100-300 ms. It skips that when
# these are already set for the current TTY.
if [[ -n $SSH_CLIENT || -n $SSH_TTY || -n $SSH_CONNECTION ]]; then
  typeset -gix P9K_SSH=1
else
  typeset -gix P9K_SSH=0
fi
typeset -gx _P9K_SSH_TTY=$TTY

# Normally from /etc/profile.d/aliases.sh, which ~/.zshenv no longer sources.
alias ls='ls -F --color=auto --show-control-chars'
alias ll='ls -l'

# ---------------------------------------------------------------- autosuggestions
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20
ZSH_AUTOSUGGEST_MANUAL_REBIND=1
ZSH_AUTOSUGGEST_STRATEGY=(history)
# Async mode is NOT wanted here (it forks a subshell on every keystroke). The plugin
# turns it on by itself, so it gets unset after the plugins are loaded, below.

# ---------------------------------------------------------------- zephyr settings
zstyle ':zephyr:plugin:history' histsize 10000     # zephyr's default is 20000: smaller = cheaper suggestion lookups
zstyle ':zephyr:plugin:history' savehist 10000     # zephyr's default is 100000: smaller = cheaper history file rewrites

# ---------------------------------------------------------------- plugins (static bundle)
# Instead of running `antidote load` on every start, source a pre-generated bundle.
# It is regenerated automatically only when .zsh_plugins.txt is newer than it.
zsh_plugins=${ZDOTDIR:-$HOME}/.zsh_plugins
if [[ ! ${zsh_plugins}.zsh -nt ${zsh_plugins}.txt ]]; then
  (source $HOME/.antidote/antidote.zsh && antidote bundle <${zsh_plugins}.txt >|${zsh_plugins}.zsh)
fi
fpath=($HOME/.antidote/functions $fpath)   # keeps the `antidote` command available (lazy-loaded)
autoload -Uz antidote

# The function digest (built in the completion section below) goes first in $fpath before
# the plugins load, because they autoload too: add-zsh-hook, is-at-least... Without it each
# of those searches every $fpath directory at 3 stat()s a miss, ~10 ms per function here.
# A stale digest stays out, so this shell uses the newer files, and is rebuilt below:
# a file in ~/.zsh/completions was added, removed or rewritten (rewriting a file in place
# leaves the folder's time alone), or the plugin bundle changed.
_zcompdir=$HOME/.zsh/completions
[[ -d $_zcompdir ]] || mkdir -p $_zcompdir
_zdigest=${XDG_CACHE_HOME:-$HOME/.cache}/zsh/completion.zwc
fpath=($_zcompdir $fpath)
_znewest=($_zcompdir/*(N.om[1]) $_zcompdir)
if [[ -r $_zdigest && ! $_zcompdir -nt $_zdigest && ! $_znewest[1] -nt $_zdigest &&
      ! ${ZDOTDIR:-$HOME}/.zsh_plugins.zsh -nt $_zdigest ]]; then
  fpath=($_zdigest $fpath)
fi

source ${zsh_plugins}.zsh
unset zsh_plugins
# zephyr puts its functions directory first in $fpath: the digest goes back in front.
(( ${fpath[(Ie)$_zdigest]} )) && fpath=($_zdigest ${fpath:#$_zdigest})

unset ZSH_AUTOSUGGEST_USE_ASYNC   # plain synchronous suggestions: no fork per keystroke
# zsh-autosuggestions lists every widget with $(builtin zle -la), a fork (~45 ms) in the
# first precmd, just before the first prompt. ${(k)widgets} holds the same names. If an
# update changes that line, this does nothing and the plugin works as shipped.
(( $+functions[_zsh_autosuggest_bind_widgets] )) &&
  functions[_zsh_autosuggest_bind_widgets]=${functions[_zsh_autosuggest_bind_widgets]/'${(f)"$(builtin zle -la)"}'/'${(k)widgets}'}

# ---------------------------------------------------------------- colors
# What zephyr's color plugin set up, minus what it cost on every start: autoloading and
# running `colors`, cached-eval (which also re-forks `dircolors` every 20 h) and lookups
# of gdircolors and gls, which don't exist here and so stat every directory in $PATH.
# After changing dircolors settings, regenerate:  dircolors --sh >| ~/.zsh/ls_colors.zsh
if [[ $TERM != dumb ]]; then
  [[ -n $LS_COLORS ]] || source ~/.zsh/ls_colors.zsh
  export LESS_TERMCAP_md=$'\e[01;34m' LESS_TERMCAP_mb=$'\e[01;34m' LESS_TERMCAP_so=$'\e[00;47;30m' \
         LESS_TERMCAP_us=$'\e[04;35m' LESS_TERMCAP_se=$'\e[00m' LESS_TERMCAP_ue=$'\e[00m' \
         LESS_TERMCAP_me=$'\e[00m'
  alias grep='grep --color=auto' diff='diff --color'
  alias colormap='for i in {0..255}; do print -Pn "%K{$i}  %k%F{$i}${(l:3::0:)i}%f " ${${(M)$((i%6)):#3}:+"\n"}; done'
  zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}
fi

# ---------------------------------------------------------------- completion
# Runs after the bundle so zsh-completions' fpath entry is actually seen.
# Custom completions: drop `_command` files into ~/.zsh/completions, e.g.
#   glab completion -s zsh >| ~/.zsh/completions/_glab

# Function digest: every completion function on $fpath, plus the functions of zsh's own
# library that this shell has loaded or marked for autoload (add-zsh-hook, is-at-least,
# edit-command-line...), compiled into one .zwc that goes first in $fpath (set up above
# the plugins). Without it each autoload searches ~30 fpath dirs at 3 stat()s a miss,
# which costs ~30 ms in compinit, ~40 ms more on the first Tab and ~10 ms for each of
# those functions. Plugin functions stay out: some find their own files through their
# path, which a digest changes (antidote does), and their folders come early in $fpath.
# The digest's compinit is also patched: the stock one runs `bindkey '^i' | read` (a
# fork, ~50 ms) on every start, though the result only matters when the completer
# style includes _expand. The patch checks that style first and forks only then.
# Rebuilt in the background (~5 s) when it was left out of $fpath above: missing, or
# older than a file in ~/.zsh/completions or the plugin bundle. After `antidote update`
# or a PortableGit upgrade, delete the .zwc to pick up changes: a function in the digest
# wins over a newer copy of its file.
if (( ! ${fpath[(Ie)$_zdigest]} )); then
  (
    setopt extended_glob
    zmodload -F zsh/files b:zf_mkdir b:zf_mv b:zf_rm || exit
    typeset -A where; typeset -a files; typeset d f n src new tmp=${_zdigest:r}.$$.zwc
    # For each name, the first file on $fpath: the one autoload would pick.
    for d in ${fpath:#*.zwc}; do
      for f in $d/[^.]##(N.); do (( $+where[${f:t}] )) || where[${f:t}]=$f; done
    done
    # Completion functions and compinit & co., plus the functions this shell knows by
    # name that come from zsh's own library.
    for n in ${(k)where}; do
      [[ $n == (_*|compinit|compaudit|compdump|compinstall) ||
         ( -n ${functions[$n]+1} && $where[$n] == /usr/share/zsh/functions/* ) ]] &&
        files+=$where[$n]
    done
    zf_mkdir -p ${_zdigest:h}
    if f=$files[(r)*/compinit] && [[ -n $f ]]; then
      src="$(<$f)"
      new=${src/$'\n'"bindkey '^i' |"/$'\n'"zstyle -m ':completion:' completer _expand && bindkey '^i' |"}
      if [[ $new != $src ]]; then
        print -r -- $new >| ${_zdigest:h}/compinit
        files[${files[(i)$f]}]=${_zdigest:h}/compinit
      fi
    fi
    zcompile -Uz $tmp $files && zf_mv -f $tmp $_zdigest || zf_rm -f $tmp
  ) &>/dev/null &!
fi

autoload -Uz compinit
_zcompdump=${ZDOTDIR:-$HOME}/.zcompdump
# `compinit -C` never notices new completion files on its own, so rebuild the dump
# whenever a file was added to or removed from the folder since it was last built.
[[ $_zcompdir -nt $_zcompdump ]] && rm -f -- $_zcompdump $_zcompdump.zwc
compinit -C -d $_zcompdump
[[ $_zcompdump.zwc -nt $_zcompdump ]] || zcompile -R -- $_zcompdump.zwc $_zcompdump
unset _zcompdir _zcompdump _zdigest _znewest

zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
zstyle ':completion:*' special-dirs true
zstyle ':completion:*' verbose yes
zstyle ':completion:*:matches' -r 'yes'
zstyle ':completion:*:options' sort false
zstyle ':completion:*:*:*:*:descriptions' format '%F{green}-- %d --%f'
zstyle ':completion:*:*:*:*:corrections' format '%F{yellow}!- %d (errors: %e) -!%f'
zstyle ':completion:*:*:*:*:messages' format '%F{purple} -- %d --%f'
zstyle ':completion:*:*:*:*:warnings' format '%F{red}-- no matches found --%f'
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompcache"

# Fewer programs per Tab. Each program a completion function runs costs ~0.2 s here, and
# zsh's git completion ran 6 for `git restore --staged sr<Tab>` (~1 s), 18 when nothing
# matches (the whole completion runs again for each matcher-list entry). With the three
# changes below only the git call that lists the files is left.
#
# 1. _call_program, through which completion functions run programs, first calls
#    _comp_locale, and that runs `locale` to learn LC_CTYPE. This is the stock function's
#    own fallback, which works it out from the variables.
_comp_locale() {
  local ctype=${LC_ALL:-${LC_CTYPE:-${LANG:-C}}}
  unset -m 'LC_*'
  export LC_CTYPE=$ctype LANG=C
}
# 2. _git runs `git config --get-regexp '^alias\.'` on every Tab after `git `. Read it from
#    a cache, refreshed when the global git config changes (aliases set only in a repo's
#    own .git/config are not seen).
_my_git_aliases() {
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh/git-aliases
  if [[ ! -f $cache || ~/.gitconfig -nt $cache || ${XDG_CONFIG_HOME:-$HOME/.config}/git/config -nt $cache ]]; then
    [[ -d ${cache:h} ]] || mkdir -p ${cache:h}
    command git config -z --get-regexp '^alias\.' >| $cache 2>/dev/null
  fi
  print -rn -- "$(<$cache)"
}
zstyle ':completion:*:git:*:aliases' command _my_git_aliases
# 3. _git runs `git rev-parse --show-prefix` (and --show-toplevel) on every Tab that
#    completes file names. Look for .git upward instead. git still answers with GIT_DIR,
#    GIT_WORK_TREE or GIT_CEILING_DIRECTORIES set (git --git-dir=...), and outside a
#    drive letter (/usr, //server).
_my_git_top() {   # REPLY = top of the work tree; status 1 = not in one, 2 = ask git
  [[ -z $GIT_DIR$GIT_WORK_TREE$GIT_CEILING_DIRECTORIES && $PWD == /[a-zA-Z](|/*) ]] || return 2
  REPLY=$PWD
  while [[ ! -e $REPLY/.git ]]; do
    [[ $REPLY == /? ]] && return 1
    REPLY=${REPLY:h}
  done
}
_my_git_prefix() {
  _my_git_top
  case $? in
    0) [[ $PWD == $REPLY ]] || print -r -- ${PWD#$REPLY/}/ ;;
    1) return 128 ;;
    *) command git rev-parse --show-prefix ;;
  esac
}
_my_git_toplevel() {   # as git prints it: C:/Users/..., not /c/Users/...
  _my_git_top
  case $? in
    0) print -r -- ${(U)REPLY[2]}:${REPLY[3,-1]:-/} ;;
    1) return 128 ;;
    *) command git rev-parse --show-toplevel ;;
  esac
}
zstyle ':completion:*:git-*:*:gitprefix' command _my_git_prefix
zstyle ':completion:*:git-*:*:toplevel' command _my_git_toplevel

# ---------------------------------------------------------------- prompt
# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# ---------------------------------------------------------------- fzf
# fzf's completion.zsh runs `binding=$(bindkey '^I')` (a forked subshell) to learn what
# Tab did before it took Tab over. Telling it up front skips the fork.
fzf_default_completion=expand-or-complete
[[ -f ~/.fzf.zsh ]] && source ~/.fzf.zsh

# ---------------------------------------------------------------- zcompile
# zsh loads file.zwc instead of parsing file when the .zwc is newer. Recompiled here
# only when a file changed; takes effect from the next shell on.
() {
  local f
  for f in ${ZDOTDIR:-$HOME}/.zshrc ${ZDOTDIR:-$HOME}/.zshenv ~/.p10k.zsh ~/.fzf.zsh \
           ${ZDOTDIR:-$HOME}/.zsh_plugins.zsh; do
    [[ -r $f && ! $f.zwc -nt $f ]] && zcompile -R -- $f.zwc $f 2>/dev/null
  done
}

# ---------------------------------------------------------------- Ctrl+L
# Same result as before (screen and scrollback cleared) without launching clear.exe.
function fast-clear-screen {
  print -n -- $'\e[3J'
  zle .clear-screen
}
zle -N fast-clear-screen
bindkey '^L' fast-clear-screen

# ---------------------------------------------------------------- local settings
# Secrets (JIRA_TOKEN...) and settings for this machine only. ~/.zshrc.local is not in
# the windowsconfig repo; its install.sh moves secret exports there from an old ~/.zshrc.
if [[ -r ~/.zshrc.local ]]; then
  source ~/.zshrc.local
fi

#zprof
