#!/bin/bash

# replace the contents of this function with project specific details.
# run_cmd is either 'uv run python' or just python, depending on which package manager is used
# this is really project specific and called from job.sh

function build_cmd() {
    if [ $# -lt 6 ]; then
        echo "Not enough args" >&2
        exit 1
    fi
    local run_cmd="$1"
    local _seed="$2"
    local _env="$3"
    local _alg="$4"
    local _critic_type="$5"
    local -n _cmd_ref="${6:-cmd}"
    _cmd_ref="${run_cmd} run_dime.py wandb.activate=${WANDB_ENABLE} seed=${_seed} wandb.entity=andreas-loehr-kit wandb.project=QDistRL wandb.job_type=${_env}_${commit:-} env_name=${_env} alg=${_alg} alg/critic=${_critic_type}"
}
