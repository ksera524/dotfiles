# mise activation and hook-env are cached under ~/.cache/dotfiles so shells do
# not spawn mise on every startup or prompt. On WSL, /mnt/c entries are hidden
# while mise runs because resolving them is very slow.
function __dotfiles_mise_compute_base
    set -l data_dir "$HOME/.local/share/mise"
    if set -q MISE_DATA_DIR; and test -n "$MISE_DATA_DIR"
        set data_dir $MISE_DATA_DIR
    end
    set -l skip $HOME/.local/bin $HOME/.cargo/bin $HOME/go/bin
    set -l out
    for p in $PATH
        if test -z "$p"
            continue
        end
        if string match -q '/mnt/c/*' -- $p
            continue
        end
        if test "$p" = "$data_dir/shims"
            continue
        end
        if string match -q "$data_dir/installs/*" -- $p
            continue
        end
        if contains -- $p $skip
            continue
        end
        if contains -- $p $out
            continue
        end
        set -a out $p
    end
    set -g __dotfiles_mise_base (string join : $out)
    set -g __dotfiles_mise_win (string match '/mnt/c/*' $PATH)
end

function __dotfiles_mise_project_config_present
    set -l dir $PWD
    while true
        for name in mise.toml .mise.toml mise.local.toml .tool-versions
            if test -f "$dir/$name"
                return 0
            end
        end
        if test "$dir" = / -o -z "$dir"
            break
        end
        set dir (string replace -r '/[^/]*$' '' -- "$dir")
        if test -z "$dir"
            set dir /
        end
    end
    return 1
end

function __dotfiles_mise_configs_fresh --argument-names reference
    set -l configs $HOME/.config/mise/config.toml $HOME/.config/mise/config.local.toml $HOME/.config/mise/miserc.local.toml $HOME/.config/mise/miserc.toml $HOME/.config/mise/conf.d/dotfiles/shell/fish/config.fish
    set -l confd $HOME/.config/mise/conf.d
    set -a configs $confd/*.toml $confd/*/*.toml $confd/*/*/*.toml
    for f in $configs
        if test -f $f; and test $f -nt $reference
            return 1
        end
    end
    set -l dir $PWD
    while true
        for name in mise.toml .mise.toml mise.local.toml .tool-versions
            set -l f "$dir/$name"
            if test -f $f; and test $f -nt $reference
                return 1
            end
        end
        if test "$dir" = / -o -z "$dir"
            break
        end
        set dir (string replace -r '/[^/]*$' '' -- "$dir")
        if test -z "$dir"
            set dir /
        end
    end
    set -l mise_bin (command -s mise)
    if test -n "$mise_bin"; and test -f "$mise_bin"; and test "$mise_bin" -nt $reference
        return 1
    end
    return 0
end

function __dotfiles_mise_cache_valid --argument-names cache
    test -f $cache; or return 1
    test -f "$cache.path"; or return 1
    test -f "$cache.pwd"; or return 1
    set -l cached_path ""
    read -l cached_path < "$cache.path"; or return 1
    test "$cached_path" = "$__dotfiles_mise_base"; or return 1
    set -l cached_pwd ""
    read -l cached_pwd < "$cache.pwd"; or return 1
    test "$cached_pwd" = "$PWD"; or return 1
    set -l cached_wsl ""
    if test -f "$cache.wsl"
        read -l cached_wsl < "$cache.wsl"
    end
    set -l current_wsl ""
    set -q WSL_DISTRO_NAME; and set current_wsl $WSL_DISTRO_NAME
    test "$cached_wsl" = "$current_wsl"; or return 1
    __dotfiles_mise_configs_fresh $cache; or return 1
    return 0
end

function __dotfiles_mise_emit_alias --argument-names line
    set -l m (string match -r '^alias (\S+) (.*)$' -- $line)
    if test (count $m) -lt 3
        printf '%s\n' $line
        return
    end
    set -l name $m[2]
    set -l raw $m[3]
    set -l body (eval "printf '%s' $raw")
    set -l words (string split ' ' -- $body)
    set -l first $words[1]
    set -l last $words[-1]
    set -l prefix ""
    if test "$first" = "$name"
        if contains -- $name (builtin --names)
            set prefix builtin
        else
            set prefix command
        end
    end
    set -l wraps ""
    if test "$first" != "$name"; and test "$last" != "$name"
        set wraps " --wraps="(string escape -- $body)
    end
    set -l run_body (string escape -- (string trim -- "$prefix $body"))
    set -l desc (string escape -- "alias $name $body")
    printf 'function %s%s --description %s\n    eval %s $argv\nend\n' \
        (string escape -- $name) $wraps $desc $run_body
end

function __dotfiles_mise_write_cache --argument-names cache cache_dir original_path mise_bin
    command mkdir -p $cache_dir
    set -l project 0
    __dotfiles_mise_project_config_present; and set project 1
    begin
        $mise_bin activate fish | string replace -r --all '\S+ hook-env' __dotfiles_mise_hook_env | string replace --all '__mise_env_eval --force' '# cached hook-env output follows'
        $mise_bin hook-env --force --shell-pid $fish_pid -s fish | while read -l line
            if string match -q 'alias *' -- $line
                __dotfiles_mise_emit_alias $line
            else
                printf '%s\n' $line
            end
        end
        printf 'set -g __dotfiles_mise_pwd %s\n' (string escape -- $PWD)
        printf 'set -g __dotfiles_mise_project %s\n' $project
        printf '__mise_env_eval\n'
    end > $cache
    printf '%s\n' "$original_path" > "$cache.path"
    printf '%s\n' "$PWD" > "$cache.pwd"
    set -l current_wsl ""
    set -q WSL_DISTRO_NAME; and set current_wsl $WSL_DISTRO_NAME
    printf '%s\n' "$current_wsl" > "$cache.wsl"
    printf '' > "$cache.stamp"
end

function __dotfiles_mise_hook_env --description 'Run mise hook-env without slow Windows PATH entries'
    set -l cache_dir "$HOME/.cache/dotfiles"
    set -l stamp "$cache_dir/mise-activate.fish.stamp"
    set -l force 0
    contains -- --force $argv; and set force 1
    if test $force -eq 0
        set -l pwd_changed 1
        if set -q __dotfiles_mise_pwd; and test "$__dotfiles_mise_pwd" = "$PWD"
            set pwd_changed 0
        end
        set -l has_project 0
        __dotfiles_mise_project_config_present; and set has_project 1
        set -l had_project 0
        if set -q __dotfiles_mise_project; and test "$__dotfiles_mise_project" = 1
            set had_project 1
        end
        set -l fresh 0
        if test -f $stamp; and __dotfiles_mise_configs_fresh $stamp
            set fresh 1
        end
        if test $fresh -eq 1; and test $has_project -eq $had_project
            if test $pwd_changed -eq 0
                return 0
            end
            printf 'set -g __dotfiles_mise_pwd %s\n' (string escape -- $PWD)
            return 0
        end
    end
    set -l cmd_status 0
    __dotfiles_mise_compute_base
    set -l win_path $__dotfiles_mise_win
    set -l mise_bin (command -s mise)
    set -l saved_path $PATH
    set -l saved_orig
    set -l had_orig 0
    if set -q __MISE_ORIG_PATH
        set had_orig 1
        set saved_orig $__MISE_ORIG_PATH
    end
    set -gx PATH (string split : -- $__dotfiles_mise_base)
    set -gx __MISE_ORIG_PATH $PATH
    $mise_bin hook-env $argv
    set cmd_status $status
    set -gx PATH $saved_path
    if test $had_orig -eq 1
        set -gx __MISE_ORIG_PATH $saved_orig
    else
        set -e __MISE_ORIG_PATH
    end
    if test $cmd_status -eq 0; and test (count $win_path) -gt 0
        set -l win_escaped (string join ' ' -- (string escape -- $win_path))
        printf 'set -gx PATH $PATH %s\n' $win_escaped
    end
    set -l project 0
    __dotfiles_mise_project_config_present; and set project 1
    printf 'set -g __dotfiles_mise_pwd %s\n' (string escape -- $PWD)
    printf 'set -g __dotfiles_mise_project %s\n' $project
    if not test -d $cache_dir
        command mkdir -p $cache_dir
    end
    if test $cmd_status -eq 0
        printf '' > $stamp
    end
    return $cmd_status
end

function mise --description 'Run mise, hiding slow Windows PATH entries during activation'
    if test (count $argv) -gt 0; and test "$argv[1]" = activate
        if contains -- --shims $argv
            set -l data_dir "$HOME/.local/share/mise"
            if set -q MISE_DATA_DIR; and test -n "$MISE_DATA_DIR"
                set data_dir $MISE_DATA_DIR
            end
            printf 'fish_add_path --global --move --path %s\n' (string escape -- "$data_dir/shims")
            return 0
        end
        set -l cache_dir "$HOME/.cache/dotfiles"
        set -l cache "$cache_dir/mise-activate.fish"
        __dotfiles_mise_compute_base
        if __dotfiles_mise_cache_valid $cache
            string collect < $cache
            if test (count $__dotfiles_mise_win) -gt 0
                set -l win_escaped (string join ' ' -- (string escape -- $__dotfiles_mise_win))
                printf 'set -gx PATH $PATH %s\n' $win_escaped
                printf 'if set -q __MISE_ORIG_PATH\n    set -gx __MISE_ORIG_PATH $__MISE_ORIG_PATH %s\nend\n' $win_escaped
            end
            return 0
        end
        set -l saved_path $PATH
        set -l mise_bin (command -s mise)
        set -l saved_orig
        set -l had_orig 0
        if set -q __MISE_ORIG_PATH
            set had_orig 1
            set saved_orig $__MISE_ORIG_PATH
        end
        set -gx PATH (string split : -- $__dotfiles_mise_base)
        set -gx __MISE_ORIG_PATH $PATH
        __dotfiles_mise_write_cache $cache $cache_dir $__dotfiles_mise_base $mise_bin
        set -l cmd_status $status
        set -gx PATH $saved_path
        if test $had_orig -eq 1
            set -gx __MISE_ORIG_PATH $saved_orig
        else
            set -e __MISE_ORIG_PATH
        end
        string collect < $cache
        if test (count $__dotfiles_mise_win) -gt 0
            set -l win_escaped (string join ' ' -- (string escape -- $__dotfiles_mise_win))
            printf 'set -gx PATH $PATH %s\n' $win_escaped
            printf 'if set -q __MISE_ORIG_PATH\n    set -gx __MISE_ORIG_PATH $__MISE_ORIG_PATH %s\nend\n' $win_escaped
        end
        return $cmd_status
    end
    command mise $argv
end

status is-interactive; or return

set -g fish_greeting
set -g fish_history_size 10000

set -g pure_enable_container_detection false
set -g pure_enable_virtualenv false
set -g pure_enable_aws_profile false
set -g pure_enable_single_line_prompt true

abbr --add gq ghq-cd
abbr --add cdp 'cd ~/projects'
abbr --add gco 'git checkout'
abbr --add gcb 'git checkout -b'
abbr --add gcm 'git commit -m'
abbr --add gca 'git commit --amend'
abbr --add grb 'git rebase'
abbr --add gst 'git stash'
abbr --add gstp 'git stash pop'
abbr --add dps 'docker ps'
abbr --add dpsa 'docker ps -a'
abbr --add di 'docker images'
abbr --add dc 'docker compose'
abbr --add dcu 'docker compose up'
abbr --add dcd 'docker compose down'
abbr --add dcl 'docker compose logs'

if test -f /proc/version
    abbr --add update 'sudo apt update && sudo apt upgrade'
    abbr --add ports 'ss -tuln'
end

if set -q WSL_DISTRO_NAME
    if not set -q WINHOME; and test -d "/mnt/c/Users/$USER/Desktop"
        set -gx WINHOME "/mnt/c/Users/$USER"
    end
end

if test -f "$HOME/.config/fish/config.local.fish"
    source "$HOME/.config/fish/config.local.fish"
end
