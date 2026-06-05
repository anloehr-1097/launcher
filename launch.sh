#!/bin/bash
###############################################################################
#  A simple launch script to launch batch jobs on cluster or alternatively    #
#  my local machine. The goal is to easily make configuration testable.       #
#                                                                             #
#                                                                             # 
###############################################################################


##### ASSUMPTIONS #####
# 1. The launch script lies at the root level of the project
# 2. The job script, if invoked locally, inherits the 

# Dependencies:
if [ ! -f parser.sh ]; then
    echo "ERROR: 'parser.sh' not available. Exiting."
    exit 1
else
    source parser.sh  # -- the file providing command line parser
fi

if [ ! -f helper.sh ]; then
    echo "ERROR: 'helper.sh' not available. Exiting."
    exit 1
else
    source helper.sh  # -- the file providing helper functions like logger
fi


# Want possibility to schedule on local computer or on cluster
# Want possibility to fail fast with a minimal test
# Want a possibility to run the sbatch --test-only command
# launch template should really be project independent


# Configurable "at compile time"
HOSTNAMES=("Horeka" "Markov")
PACKAGE_MANAGERS=("uv" "conda")
HOREKA_PARTITIONS=("dev_accelerated" "accelerated")

# run options
dry_run=""
dry_run_sbatch=""  # corresponding to false by default
ntfy="" # corresponding to false by default
resource=""
package_manager=""
script_file=""
conda_env_name=""

work_dir="$(pwd)"
logs_dir="slurm"
out_fname=""
err_fname=""
exclude=""

function generate_options(){
    # Return options for help function.
    local opts="<"
    local option_list=("$@")
    for opt in "${option_list[@]}"; do
        opts="${opts}$opt|"
    done
    echo "${opts%|}>"
}

function horeka_config(){
    # default config for horeka. This should really not be changed often.
    account="hk-project-p0024023"
    partition="accelerated"
    num_nodes=1
    horeka_opts="-A ${account} -p ${partition} --nodes=${num_nodes}"
    echo "${horeka_opts}"
}

function ignore_cmdline_opt() {
    # ignore an sbatch opt if found in job script submitted.
    local sb_opt="$1"
    local _contains_opt
    _contains_opt=$(grep -F "#SBATCH ${sb_opt}" "${script_file}")
    if [ -n "${_contains_opt}" ]; then
        return 0  # found → true, so `!` makes callers skip adding
    else
        return 1  # not found → false, so `!` makes callers add it
    fi
}

function common_sbatch_opts() {
    # Add common SBATCH options to 'sbatch' command invocation, IF
    # these are not already defined in the job script (in which case the option is ignored)
    sbatch_common_opts=""
    if [ -n "${dry_run_sbatch}" ] && ! ignore_cmdline_opt "--test-only"; then
        sbatch_common_opts="${sbatch_common_opts} --test-only"
    fi

    if [ -n "${exclude}" ] && ! ignore_cmdline_opt "--exclude"; then
        sbatch_common_opts="${sbatch_common_opts} --exclude=${exclude}"
    fi

    if [ -n "${work_dir}" ] && ! ignore_cmdline_opt "-D"; then
        sbatch_common_opts="${sbatch_common_opts} -D \"${work_dir}\""
    fi
    
    if [ -n "${out_fname}" ] && ! ignore_cmdline_opt "-o"; then
        sbatch_common_opts="${sbatch_common_opts} -o ${logs_dir}/${out_fname}"
    fi
    if [ -n "${err_fname}" ] && ! ignore_cmdline_opt "-e"; then
        sbatch_common_opts="${sbatch_common_opts} -e ${logs_dir}/${err_fname}"
    fi

    echo "${sbatch_common_opts}"
}

function help() {
    echo "Launches a job, one specified compute resource. Execute from within the project directory."
    echo "Usage: ./launch.sh [--dry-run] [--dry-run-sbatch] [--resource] [--package-manager] [--conda-env-name] [--ntfy] [--workd-dir] [--logs-dir] [--out-fname] [--err-fname] <script.sh>"
    echo "Options: "
    echo "  --resource $(generate_options "${HOSTNAMES[@]}")"
    echo "  --package-manager $(generate_options "${PACKAGE_MANAGERS[@]}")"
    echo "  --ntfy <true|false>"
    # TODO(al) complete this
    echo "Example: "
    # TODO(al) add examples
}



function construct_sbatch_cmd() {
    _horeka_opts=$1
    _common_opts=$2
    sbatch_cmd="sbatch --verbose ${_horeka_opts}${_common_opts} ${script_file}"
    echo "$sbatch_cmd"
}

function supported_package_manager() {
    local supported_pms=("${PACKAGE_MANAGERS[@]}")
    pm=$1
    local is_supported=false
    for spm in "${supported_pms[@]}"; do
        if [ "${pm}" == "${spm}" ]; then
            is_supported=true;
            break;
        fi
    done
    if [[ ${is_supported} != "true" ]]; then
        log_error_or_info "Package manager ${pm} not supported. Use one of ${supported_pms[*]}" "ERROR"
        exit 1
    fi
    
}

function sanitize_run(){
    if [ ! -d "${work_dir}/${logs_dir}" ]; then
        log_error_or_info "${work_dir}/${logs_dir} not a directory. Creating at ${work_dir}/${logs_dir}" "INFO"
        mkdir -p "${work_dir}/${logs_dir}"
    fi

    # check if job file contains required SLURM directives
    #
    contains_resource=$(grep "SBATCH --gres=*" "${script_file}")
    contains_timelimit=$(grep "SBATCH --time=*" "${script_file}")

    if [ -z "${contains_resource}" ] || [ -z "${contains_timelimit}" ]; then
        log_error_or_info "--gres or --time batch directives not set." "ERROR"
    fi

    if [ -n "${package_manager}" ]; then
        supported_package_manager "${package_manager}"
        log_error_or_info "Using package manager ${package_manager}" "INFO"
    fi

    if [ "${package_manager}" == "conda" ] && [ -z "${conda_env_name}" ]; then
        log_error_or_info "Using package manager ${package_manager} but environment name is not set. Exiting" "ERROR"
        exit 1
    fi

}

parse_args "$@" 
sanitize_run
common_opts=$(common_sbatch_opts)
horeka_conf=$(horeka_config)

# export Env vars for the sourced job script
export resource
export package_manager
export ntfy
export dry_run
export conda_env_name
export work_dir

# compose command
if [ "$resource" == "horeka" ]; then
    cmd=$(construct_sbatch_cmd "${horeka_conf}" "${common_opts}")
else
    cmd="./${script_file}"
fi
echo "$cmd"
eval "${cmd}"
