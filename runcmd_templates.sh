#!/bin/bash

function build_cmd() {
    if [ $# -lt 5 ]; then
        echo "Not enough args"
        exit 1
    fi
    local run_cmd="$1"
    local _seed="$2"
    local _env="$3"
    local _alg="$4"
    local _critic_type="$5"
    local -n _cmd="$6"
    _cmd=(
        "${run_cmd}"
        "run_dime.py"
        "wandb.activate=$WANDB_ENABLE"
        "seed=$_seed"
        "wandb.entity=andreas-loehr-kit"
        "wandb.project=QDistRL"
        "wandb.job_type=${_env}_${commit:-}"
        "env_name=$_env"
        "alg=$_alg"
        "alg/critic=$_critic_type"
    )
}
