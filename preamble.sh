#!/bin/bash

source helper.sh

function setup_python(){
    pm=$1

    if [ "$pm" == "conda" ]; then
        # check if env name provided
        echo "Num args: $#"
        if [ $# -lt 2 ]; then
            log_error_or_info "Conda package manager requires conda environment name. Exiting." "ERROR"
            exit 1
        fi
        env_name=$2

        # check if conda installed, get dir base dir
        #
        log_error_or_info "HOME: ${HOME}" "INFO"
        if ! command -v conda >/dev/null 2>&1; then
            log_error_or_info "Conda not found. Exiting." "ERROR"
            exit 1
        fi
        conda_dir=$(conda info --base)

        if [ -f "${conda_dir}/etc/profile.d/conda.sh" ]; then
            source "${conda_dir}/etc/profile.d/conda.sh"
        fi

        if [ "$(conda env list | grep -w "${env_name}")" == "" ]; then
            log_error_or_info "Environment ${env_name} not found. Exiting." "ERROR"
        fi
        log_error_or_info "Activating conda env with name ${env_name}" "INFO"
        conda activate "${env_name}"
        run_cmd="python"

    elif [ "$pm" == "uv" ] || [ -z "$pm" ];then 
        log_error_or_info "Using uv environment." "INFO"
        if ! command -v uv >/dev/null 2>&1; then
            log_error_or_info "uv not available. Exiting." "ERROR"
        fi
        run_cmd="uv run python"
    fi

    log_error_or_info "Run command: ${run_cmd}" "INFO"
    echo "${run_cmd}"
}
