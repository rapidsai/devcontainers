#!/usr/bin/env bash

# Usage:
#  rapids-pull-repositories [OPTION]...
#
# Pull the latest commits from each repository's upstream remote.
#
# Boolean options:
#  -h,--help                    Print this text.
#
# Options that require values:
#  --remote            <remote>  The name of the remote from which to pull.
#                                (default: upstream)
#  -b,--default-branch <branch>  The name of the branch to use if the current branch isn't found in <remote>.
#                                (default: none)
# @_include_value_options rapids-list-repos -h | tail -n+2 | head -n-1;

# shellcheck disable=SC1091
. rapids-generate-docstring;

repo_exists() {
    local repo_path="${1:-}";
    git -C "${repo_path}" rev-parse --is-inside-work-tree >/dev/null 2>&1;
}

remote_branch_exists() {
    local repo_path="${1:-}";
    local remote="${2:-}";
    local branch="${3:-}";
    test -n "${branch:+x}" \
    && git -C "${repo_path}" show-ref --verify --quiet "refs/remotes/${remote}/${branch}";
}

pull_repositories() {
    local -;
    set -euo pipefail;

    eval "$(_parse_args "$@" <&0)";

    eval "$(rapids-list-repos "$@")";

    # shellcheck disable=SC1091
    . devcontainer-utils-debug-output 'rapids_build_utils_debug' 'pull-repositories';

    : "${remote:="upstream"}";
    : "${default_branch:=""}";

    for ((i=0; i < ${repos_length:-0}; i+=1)); do

        local repo="repos_${i}";
        local repo_name="${repo}_name";
        local repo_path="${repo}_path";

        if ! repo_exists ~/"${!repo_path:-}"; then
            continue;
        fi;

        echo "Fetching ${!repo_name} ${remote} branches...";

        git -C ~/${!repo_path} fetch --no-tags "${remote}";

        local branch="$(git -C ~/${!repo_path} rev-parse --abbrev-ref HEAD)";

        while true; do
            if remote_branch_exists ~/"${!repo_path:-}" "${remote}" "${branch}"; then
                break;
            fi
            if remote_branch_exists ~/"${!repo_path:-}" "${remote}" "${default_branch}"; then
                branch="${default_branch}";
                break;
            fi

            local remote_info="$(git -C ~/${!repo_path} remote -v show | grep "${remote}" | head -n1)";

            read -rp "
############################################################
$(
  ! test -n "${default_branch:+x}" && \
    echo "Branch \"${branch}\" " || \
    echo "Branches \"${branch}\" and \"${default_branch}\" "
)\
not found in:
${remote_info}
############################################################

Please enter a branch name to pull (or leave empty to skip): " branch </dev/tty

            if ! test -n "${branch:+x}"; then
                echo "No alternate branch name supplied, skipping";
                break;
            fi
        done

        if test -n "${branch:+x}"; then
            echo "Pulling ${!repo_name} ${remote}/${branch}...";
            git -C ~/${!repo_path} pull --no-tags "${remote}" "${branch}";
            git -C ~/${!repo_path} submodule update --init --recursive;
        fi
    done
}

pull_repositories "$@" <&0;
