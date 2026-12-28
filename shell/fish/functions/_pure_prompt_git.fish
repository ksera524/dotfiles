function _pure_prompt_git
    if set -q pure_enable_git; and test "$pure_enable_git" != true
        return
    end

    # Read HEAD directly instead of spawning git on every prompt.
    set -l git_dir
    if set -q GIT_DIR; and test -n "$GIT_DIR"
        set git_dir $GIT_DIR
    else
        set -l dir $PWD
        while test -n "$dir"
            if test -d "$dir/.git"
                set git_dir "$dir/.git"
                break
            else if test -f "$dir/.git"
                set -l line (string trim < "$dir/.git")
                set -l target (string replace -r '^gitdir: ' '' -- $line)
                if test "$target" != "$line"
                    if string match -q '/*' -- $target
                        set git_dir $target
                    else
                        set git_dir "$dir/$target"
                    end
                    break
                end
            end
            if test "$dir" = /
                break
            end
            set dir (string replace -r '/[^/]*$' '' -- "$dir")
            if test -z "$dir"
                set dir /
            end
        end
    end

    test -n "$git_dir"; and test -f "$git_dir/HEAD"; or return 0
    set -l head (string trim < "$git_dir/HEAD")
    set -l branch
    set -l ref (string match -r '^ref: refs/heads/(.*)$' -- $head)
    if test (count $ref) -ge 2
        set branch $ref[2]
    else if test -n "$head"
        set branch (command git rev-parse --short HEAD 2>/dev/null)
    end
    if test -n "$branch"
        set -l color (_pure_set_color $pure_color_git_branch)
        printf '%s%s\n' "$color" "$branch"
    end
end
