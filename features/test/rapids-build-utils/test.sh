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

check_pip_cuda_home_precedes_venv() (
    set -euo pipefail

    test_dir="$(mktemp -d)"
    trap 'rm -rf "${test_dir}"' EXIT

    cuda_home="${test_dir}/cuda"
    venv_dir="${test_dir}/home/.local/share/venvs/rapids"
    mkdir -p "${cuda_home}/bin" "${venv_dir}/bin"

    printf '#!/usr/bin/env bash\necho system\n' > "${cuda_home}/bin/nvcc"
    printf '#!/usr/bin/env bash\necho venv\n' > "${venv_dir}/bin/nvcc"
    chmod +x "${cuda_home}/bin/nvcc" "${venv_dir}/bin/nvcc"

    cat > "${venv_dir}/bin/activate" <<EOF
export VIRTUAL_ENV="${venv_dir}"
export PATH="${venv_dir}/bin:\${PATH}"
EOF

    profile_scripts=(/etc/profile.d/*-rapids-build-utils.sh)
    if [[ ! -f "${profile_scripts[0]}" ]]; then
        printf 'Expected /etc/profile.d/*-rapids-build-utils.sh to exist\n' >&2
        return 1
    fi

    BASH_ENV="" \
    HOME="${test_dir}/home" \
    CUDA_HOME="${cuda_home}" \
    PYTHON_PACKAGE_MANAGER=pip \
    DEFAULT_VIRTUAL_ENV=rapids \
    VIRTUAL_ENV="" \
    PATH="${cuda_home}/bin:${PATH}" \
        bash -c '
            set -euo pipefail
            . "$1"
            nvcc_path="$(command -v nvcc)"
            if [[ "${nvcc_path}" != "${CUDA_HOME}/bin/nvcc" ]]; then
                printf "Expected %s/bin/nvcc, got: %s (PATH=%s)\n" "${CUDA_HOME}" "${nvcc_path}" "${PATH}" >&2
                exit 1
            fi
            path_once="${PATH}"
            . "$1"
            if [[ "${PATH}" != "${path_once}" ]]; then
                printf "Expected idempotent PATH on re-source, got:\n  first:  %s\n  second: %s\n" "${path_once}" "${PATH}" >&2
                exit 1
            fi
        ' _ "${profile_scripts[0]}"
)

check "Pip venv keeps CUDA_HOME/bin ahead of venv/bin on PATH" check_pip_cuda_home_precedes_venv

# Report result
reportResults
