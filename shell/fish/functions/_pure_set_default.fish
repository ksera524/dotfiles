# Fast path for Pure's config defaults. The upstream helper queries universal
# and global scopes separately for each of its ~130 defaults; the resolved
# value is all that matters, so one existence check is enough.
function _pure_set_default --argument-names var default
    if not set -q $var; or test -z $$var
        set --universal $var $default
    end
end
