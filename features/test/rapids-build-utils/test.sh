#!/bin/bash

set -e

# Optional: Import test library
source dev-container-features-test-lib

check_cuda_minor_matrix_selector() (
    set -euo pipefail

    test_dir="$(mktemp -d)"
    trap 'rm -rf "${test_dir}"' EXIT
    mkdir -p "${test_dir}/bin" "${test_dir}/home/fixture"
    touch "${test_dir}/home/fixture/dependencies.yaml"

    cat > "${test_dir}/bin/rapids-generate-docstring" <<'EOF'
_parse_args() {
    printf '%s\n' 'exclude=()' 'include=()' 'matrix_entry=()' 'key=()' 'OPTS=()'
}
EOF

    : > "${test_dir}/bin/devcontainer-utils-debug-output"

    cat > "${test_dir}/bin/rapids-list-repos" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'repos_length=1' 'repos_0_name=fixture' 'repos_0_path=fixture'
EOF

    cat > "${test_dir}/bin/rapids-dependency-file-generator" <<'EOF'
#!/usr/bin/env bash
while (($#)); do
    if [[ "$1" == "--matrix" ]]; then
        printf '%s\n' "$2" > "${MATRIX_SELECTOR_FILE}"
        exit 0
    fi
    shift
done
exit 1
EOF

    chmod +x "${test_dir}/bin/rapids-list-repos" "${test_dir}/bin/rapids-dependency-file-generator"

    MATRIX_SELECTOR_FILE="${test_dir}/matrix-selector" \
    HOME="${test_dir}/home" \
    CUDA_VERSION=99.99.0 \
    PATH="${test_dir}/bin:${PATH}" \
        rapids-make-conda-dependencies > /dev/null

    if ! grep -Eq '(^|;)cuda=99\.99(;|$)' "${test_dir}/matrix-selector"; then
        printf 'Expected cuda=99.99, got: %s\n' "$(cat "${test_dir}/matrix-selector")" >&2
        return 1
    fi
)

check "Conda dependencies use the full CUDA minor version" check_cuda_minor_matrix_selector

check_pull_repositories_exact_branch_match() (
    set -euo pipefail

    test_dir="$(mktemp -d)"
    trap 'rm -rf "${test_dir}"' EXIT
    mkdir -p "${test_dir}/bin" "${test_dir}/home" "${test_dir}/remotes"

    export HOME="${test_dir}/home"
    git config --global user.name "Test User"
    git config --global user.email "test@example.com"
    git config --global init.defaultBranch main
    git config --global pull.ff only

    cat > "${test_dir}/bin/rapids-generate-docstring" <<'EOF'
_parse_args() {
    local remote="upstream" default_branch=""
    while (($#)); do
        case "$1" in
            --remote) remote="$2"; shift 2 ;;
            -b|--default-branch) default_branch="$2"; shift 2 ;;
            *) shift ;;
        esac
    done
    printf 'remote=%q\ndefault_branch=%q\n' "${remote}" "${default_branch}"
}
EOF

    : > "${test_dir}/bin/devcontainer-utils-debug-output"

    cat > "${test_dir}/bin/rapids-list-repos" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' \
    'repos_length=3' \
    'repos_0_name=prefix-repo' 'repos_0_path=prefix-repo' \
    'repos_1_name=regex-repo' 'repos_1_path=regex-repo' \
    'repos_2_name=exact-repo' 'repos_2_path=exact-repo'
EOF
    chmod +x "${test_dir}/bin/rapids-list-repos"

    # Seed a bare remote with main, fix-build, branch-2606, and feature/exact
    git init --bare -q "${test_dir}/remotes/upstream.git"
    git clone -q "${test_dir}/remotes/upstream.git" "${test_dir}/seed"
    printf 'base\n' > "${test_dir}/seed/file.txt"
    git -C "${test_dir}/seed" add file.txt
    git -C "${test_dir}/seed" commit -q -m "base"
    base_sha="$(git -C "${test_dir}/seed" rev-parse HEAD)"
    git -C "${test_dir}/seed" push -q origin main
    git -C "${test_dir}/seed" push -q origin main:refs/heads/fix-build
    git -C "${test_dir}/seed" push -q origin main:refs/heads/branch-2606
    git -C "${test_dir}/seed" push -q origin main:refs/heads/feature/exact

    # Clone three local checkouts at base_sha
    for name in prefix-repo regex-repo exact-repo; do
        git clone -q -o upstream "${test_dir}/remotes/upstream.git" "${HOME}/${name}"
        git -C "${HOME}/${name}" remote set-head upstream main
    done

    git -C "${HOME}/prefix-repo" checkout -q -b fix "${base_sha}"
    git -C "${HOME}/regex-repo" checkout -q -b branch-26.6 "${base_sha}"
    git -C "${HOME}/exact-repo" checkout -q -b feature/exact "${base_sha}"

    # Advance upstream/main and upstream/feature/exact with distinct commits
    printf 'main-update\n' > "${test_dir}/seed/file.txt"
    git -C "${test_dir}/seed" commit -q -am "main update"
    main_sha="$(git -C "${test_dir}/seed" rev-parse HEAD)"
    git -C "${test_dir}/seed" push -q origin main

    git -C "${test_dir}/seed" checkout -q -b feature/exact "${base_sha}"
    printf 'exact-update\n' > "${test_dir}/seed/file.txt"
    git -C "${test_dir}/seed" commit -q -am "exact update"
    exact_sha="$(git -C "${test_dir}/seed" rev-parse HEAD)"
    git -C "${test_dir}/seed" push -q origin feature/exact

    PATH="${test_dir}/bin:${PATH}" \
        rapids-pull-repositories --default-branch main > /dev/null || return 1

    for name in prefix-repo regex-repo; do
        got="$(git -C "${HOME}/${name}" rev-parse HEAD)"
        if [[ "${got}" != "${main_sha}" ]]; then
            printf 'Expected %s at %s, got %s\n' "${name}" "${main_sha}" "${got}" >&2
            return 1
        fi
    done

    got_exact="$(git -C "${HOME}/exact-repo" rev-parse HEAD)"
    if [[ "${got_exact}" != "${exact_sha}" ]]; then
        printf 'Expected exact-repo at %s, got %s\n' "${exact_sha}" "${got_exact}" >&2
        return 1
    fi
)

check "Pull repositories matches remote branches exactly" check_pull_repositories_exact_branch_match

# Report result
reportResults
