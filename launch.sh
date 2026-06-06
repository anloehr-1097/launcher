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
HOSTNAMES=("Horeka" "local")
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
    sbatch_common_opts=""
    if [ -n "${dry_run_sbatch}" ]; then
        if ignore_cmdline_opt "--test-only"; then
            log_error_or_info "--test-only already in ${script_file}, skipping cmdline override" "INFO"
        else
            sbatch_common_opts="${sbatch_common_opts} --test-only"
        fi
    fi

    if [ -n "${exclude}" ]; then
        if ignore_cmdline_opt "--exclude"; then
            log_error_or_info "--exclude already in ${script_file}, skipping cmdline override" "INFO"
        else
            sbatch_common_opts="${sbatch_common_opts} --exclude=${exclude}"
        fi
    fi

    if [ -n "${work_dir}" ]; then
        if ignore_cmdline_opt "-D"; then
            log_error_or_info "-D already in ${script_file}, skipping cmdline override" "INFO"
        else
            sbatch_common_opts="${sbatch_common_opts} -D \"${work_dir}\""
        fi
    fi
    
    if [ -n "${out_fname}" ]; then
        if ignore_cmdline_opt "-o"; then
            log_error_or_info "-o already in ${script_file}, skipping cmdline override" "INFO"
        else
            sbatch_common_opts="${sbatch_common_opts} -o ${logs_dir}/${out_fname}"
        fi
    fi
    if [ -n "${err_fname}" ]; then
        if ignore_cmdline_opt "-e"; then
            log_error_or_info "-e already in ${script_file}, skipping cmdline override" "INFO"
        else
            sbatch_common_opts="${sbatch_common_opts} -e ${logs_dir}/${err_fname}"
        fi
    fi

    echo "${sbatch_common_opts}"
}

function help() {
    echo "Usage: ./launch.sh [options] <script.sh>"
    echo "Launches a job on a compute resource (cluster or local)."
    echo ""
    echo "Options:"
    echo "  --resource $(generate_options "${HOSTNAMES[@]}")        (required)"
    echo "  --package-manager $(generate_options "${PACKAGE_MANAGERS[@]}")  (required)"
    echo "  --conda-env-name <name>    Conda environment name (required with conda)"
    echo "  --dry-run                  Print commands without executing"
    echo "  --dry-run-sbatch           Run sbatch --test-only (validate job)"
    echo "  --ntfy                     Send job notifications"
    echo "  --work-dir <dir>           Working directory (default: current dir)"
    echo "  --logs-dir <dir>           Log directory (default: slurm/)"
    echo "  --out-fname <name>         Stdout file name"
    echo "  --err-fname <name>         Stderr file name"
    echo "  --exclude <nodes>          Nodes to exclude"
    echo "  -h, --help                 Show this help"
    echo ""
    echo "Examples:"
    echo "  ./launch.sh --resource Horeka --package-manager uv job.sh"
    echo "  ./launch.sh --resource Markov --package-manager uv --dry-run job.sh"
}



function construct_sbatch_cmd() {
    _horeka_opts=$1
    _common_opts=$2
    sbatch_cmd="sbatch --verbose ${_horeka_opts} ${_common_opts} ${script_file}"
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

# Parse cmdline args
parse_args "$@" 
# checks
sanitize_run
common_opts=$(common_sbatch_opts)
horeka_conf=$(horeka_config)


# export Env vars for the sourced job script
# this is the 'minimal' interface to the job.sh script
# all these options / vars are only required on the node actually executing the job
export resource
export package_manager
export ntfy
export dry_run
export conda_env_name
export work_dir  # used when run on local host, not cluster

# compose command
resource_lower=$(echo "${resource}" | tr '[:upper:]' '[:lower:]')
case "${resource_lower}" in
    horeka)
        cmd=$(construct_sbatch_cmd "${horeka_conf}" "${common_opts}")
        ;;
    local|markov)
        if [[ "${script_file}" == /* ]]; then
            cmd="${script_file}"
        else
            cmd="./${script_file}"
        fi
        ;;
    *)
        echo "ERROR: Unknown resource '${resource}'. Supported: ${HOSTNAMES[*]}."
        exit 1
        ;;
esac
echo "$cmd"
eval "${cmd}"
