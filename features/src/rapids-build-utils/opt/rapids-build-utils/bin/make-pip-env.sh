#!/usr/bin/env bash

# Usage:
#  rapids-make-pip-env [OPTION]...
#
# Make a combined pip virtual environment for all repos.
#
# Boolean options:
#  -h,--help               Print this text.
#  -f,--force              Delete the existing pip venv and recreate it from scratch.
#  --pre                   Include pre-release and development versions. By default, pip only finds
#                          stable versions.
#  --no-pre                Don't install pre-release and development versions.
# @_include_bool_options rapids-make-pip-dependencies -h | tail -n+2 | head -n-3;
#
# @_include_value_options rapids-make-pip-dependencies -h;

# shellcheck disable=SC1091
. rapids-generate-docstring;

_prepend_cuda_bin() {
    if [ -n "${CUDA_HOME:-}" ] \
     && [ -d "${CUDA_HOME}/bin" ] \
     && [ "${PATH%%:*}" != "${CUDA_HOME}/bin" ]; then
        export PATH="${CUDA_HOME}/bin:${PATH}";
    fi
}

make_pip_env() {
    local -;
    set -euo pipefail;

    eval "$(_parse_args --take '-f,--force --pre --no-pre' "${@:2}" <&0)";

    # shellcheck disable=SC1091
    . devcontainer-utils-debug-output 'rapids_build_utils_debug' 'make-pip-env';

    if test -n "${no_pre:+x}"; then
        pre=();
    fi

    local env_name="${1}"; shift;
    local env_file_name="${env_name}.requirements.txt";

    # Remove the current virtual env if called with `-f,--force`
    if test -n "${f:+x}"; then
        rm -rf "${HOME}/.local/share/venvs/${env_name}" \
               "${HOME}/.local/share/venvs/${env_file_name}";
    fi

    local -r new_env_path="$(realpath -m "/tmp/${env_file_name}")";
    local -r old_env_path="$(realpath -m "${HOME}/.local/share/venvs/${env_file_name}")";

    # Create the python env without ninja.
    # ninja -$(ulimit -n) fails with `ninja: FATAL: pipe: Too many open files`.
    # This appears to have been fixed 13 years ago (https://github.com/ninja-build/ninja/issues/233),
    # so that fix needs to be integrated into the kitware pip ninja builds.
    local -a excluded_packages="(ninja ${RAPIDS_BUILD_UTILS_EXCLUDED_PIP_PACKAGES:-})";

    # The PyPI OpenMPI wheel bundles its own UCX libraries. Do not install it when the
    # devcontainer is configured to use system UCX, because loading those bundled
    # libraries alongside system UCX can produce an ABI-incompatible mix. The base
    # image already provides an OpenMPI build linked against its system UCX.
    if [ "${RAPIDS_LIBUCX_PREFER_SYSTEM_LIBRARY:-false}" = true ]; then
        excluded_packages+=(openmpi);
    fi

    rapids-make-pip-dependencies \
        --exclude <(printf '%s\n' "${excluded_packages[@]}") \
        "${OPTS[@]}" \
        > "${new_env_path}";

    if test -f "${new_env_path}"; then

        # If the venv doesn't exist, make one
        if [ ! -d "${HOME}/.local/share/venvs/${env_name}" ]; then
            echo -e "Creating '${env_name}' virtual environment\n" 1>&2;
            echo -e "Requirements (${env_file_name}):\n" 1>&2;
            cat "${new_env_path}";
            echo "";

            python -m venv "${HOME}/.local/share/venvs/${env_name}";
            # shellcheck disable=SC1090
            . "${HOME}/.local/share/venvs/${env_name}/bin/activate";
            _prepend_cuda_bin;
            python -m pip install -U pip;
            python -m pip install "${pre[@]}" -U -r "${new_env_path}";
        # If the venv does exist but it's different from the generated one,
        # print the diff between the envs and update it
        elif ! diff -BNqw "${old_env_path}" "${new_env_path}" >/dev/null 2>&1; then
            echo -e "Updating '${env_name}' virtual environment\n" 1>&2;
            echo -e "Requirements (${env_file_name}):\n" 1>&2;

            # Print the diff to the console for debugging
            [ ! -f "${old_env_path}" ]                         \
             && cat "${new_env_path}"                          \
             || diff -BNyw "${old_env_path}" "${new_env_path}" \
             || true                                           \
             && echo "";

            # Update the current venv
            # shellcheck disable=SC1090
            . "${HOME}/.local/share/venvs/${env_name}/bin/activate";
            _prepend_cuda_bin;
            python -m pip install -U pip;
            python -m pip install "${pre[@]}" -U -r "${new_env_path}";
        fi

        cp -a "${new_env_path}" "${old_env_path}";

        # Keep excluded packages out of reused venvs as well as newly-created ones.
        # shellcheck disable=SC1090
        . "${HOME}/.local/share/venvs/${env_name}/bin/activate";
        _prepend_cuda_bin;
        python -m pip uninstall -y "${excluded_packages[@]}" >/dev/null 2>&1 || :
    fi
}

make_pip_env "${DEFAULT_VIRTUAL_ENV:-rapids}" "$@" <&0;

if test -f "${HOME}/.local/share/venvs/${DEFAULT_VIRTUAL_ENV:-rapids}/bin/activate"; then
    # shellcheck disable=SC1090
    . "${HOME}/.local/share/venvs/${DEFAULT_VIRTUAL_ENV:-rapids}/bin/activate";
    _prepend_cuda_bin;
fi

unset -f _prepend_cuda_bin;
