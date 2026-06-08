#!/usr/bin/env bash
# this is the actual job script which is run by the compute nodes / the local compute resource if given
# the SBATCH directives are ignored by the local compute node if not slurm manager runs

# THE USER MUST SPECIFY: time limit & GPU resources in this job template

##### SPECIFY JOBS SPECIFIC SLURM OPTIONS HERE #####
#SBATCH --gres=gpu:1
#SBATCH --time=20:00:00
#SBATCH -D "/home/hk-project-p0024023/dy0518/QuantDistrRL"
#SBATCH -o "slurm/job-%A_%a.out"
#SBATCH -e "slurm/job-%A_%a.err"


# array MUST start at 0 and end at $total_iterations
#SBATCH --array 0-3



##### script name #####
script_name="$0"

##### Logging basic config #####
log_error_or_info "Launch dir: ${launch_dir}" "INFO"
log_error_or_info "Script name: ${script_name}" "INFO"
log_error_or_info "SLURM_ARRAY_TASK_ID: ${SLURM_ARRAY_TASK_ID}" "INFO"
log_error_or_info "SLURM_ARRAY_TASK_COUNT: ${SLURM_ARRAY_TASK_COUNT}" "INFO"

##### Dependencies -- check and source #####
# launch_dir is exported from launch.sh
deps=("${launch_dir}/preamble.sh" "${launch_dir}/postscript.sh" ".env" "${launch_dir}/runcmd_templates.sh" "${launch_dir}/helper.sh")
ntfy=${ntfy:-""}

# Is ntfy set from launcher? 
if [ "${ntfy}" == "true" ]; then 
    deps+=("notify.sh")
fi

function check_deps() {
    local deps=("$@")
    for dep in "${deps[@]}"; do
        if [ ! -f "$dep" ]; then
            echo "ERROR: Dependency ${dep} not found. Exiting."
            exit 1
        fi
    done
}

check_deps "${deps[@]}"

for f in "${deps[@]}"; do
    # Lsp cannot follow non-constant files to be sourced, thus following directive
    # shellcheck source=/dev/null
    source "${f}"
done


##### Setting up run command for python - (see $PACKAGE_MANAGERS in launch.sh) ##### 
# set default package manager 'uv' if unset
package_manager="${package_manager:="uv"}"
conda_env_name="${conda_env_name:=}"
run_cmd=$(setup_python "${package_manager}" "${conda_env_name}")

##### Setting SLURM vars if running on local machine and these are not set #####
SLURM_ARRAY_TASK_ID="${SLURM_ARRAY_TASK_ID:-0}"
SLURM_ARRAY_TASK_COUNT="${SLURM_ARRAY_TASK_COUNT:-1}"

##### USER CONFIG OPTIONS #####
# TODO(al) make configurable probably rather in launcher than in job template
n_parallel_jobs=2  # max number of paralell python processes / experiments per job array entry
total_iterations=4
num_seeds=3
algs=("dime")
critic_types=("distr_quantile" "conventional")
# envs=("dm_control/humanoid-stand" "Ant-v3" "dm_control/humanoid-run")  # Replace with actual environment names
envs=("Ant-v3" "dm_control/humanoid-run")  # Replace with actual environment names

seeds=$(seq "${num_seeds}")
dry_run="${dry_run:=""}"

##### NOTIFY before starting run #####
# Send job start notification (only from first array task to avoid duplicates)
if [ $((SLURM_ARRAY_TASK_ID % SLURM_ARRAY_TASK_COUNT)) -eq 0 ] && [ "${ntfy}" == "true" ]; then
    notify "$SLURM_JOB_ID" "$HOSTNAME" "$USER" "RUNNING"
fi

##### DO NOT CHANGE THESE #####
# have max number of python runs running, then wait for these to complete
# for all job arrays, take these runs in round robin fashion
config_number=0  # Used to determine which run/experiment to assign to which task in taks array
running=0  # Used to curb number of paralell jobs in each task array
###############################


WANDB_ENABLE="${WANDB_ENABLE:=true}"

if [ -n "${dry_run}" ];then
    WANDB_ENABLE=false
fi

if [ "${resource:=local}" == "local" ]; then
    # change work dir - either set in launcher.sh and exported or use pwd
    cd "${work_dir:-$(pwd)}" || ( log_error_or_info "Working directory ${work_dir} does not exist. Exiting." "ERROR" && exit 1 )
    log_error_or_info "Working directory: $(pwd)" "INFO"
fi

# TODO(al) where is this used? save_path="${script_name//[^0-9]/}_${config_number}"
# TODO(al) Create configuration table and read that in the for loop
declare -A cmd

for env in "${envs[@]}"; do
    for alg in "${algs[@]}"; do
        for critic_type in "${critic_types[@]}"; do
            for seed in "${seeds[@]}"; do
                # find out which task id is responsible for this run -> spread experiments evenly
                if [ $((config_number % SLURM_ARRAY_TASK_COUNT)) -eq "${SLURM_ARRAY_TASK_ID}" ];then
                    log_error_or_info "TASK number ${SLURM_ARRAY_TASK_ID} of ${SLURM_ARRAY_TASK_COUNT} is responsible for configuration number ${config_number}." "INFO"
                    build_cmd "${run_cmd}" "$seed" "$env" "$alg" "$critic_type" cmd
                    if [ -n "${dry_run}" ]; then
                        echo "${cmd[*]}"
                    else
                        eval "${cmd[*]} &"
                        running=$((running + 1))
                    fi
                fi
                config_number=$((config_number + 1))

                if [ "${running}" -gt 0 ] && [ $((running % n_parallel_jobs)) -eq 0 ];  then
                    echo "Running: $running, n_parallel_jobs: $n_parallel_jobs"
                    wait
                fi
                sleep 1
            done
        done
    done
done


echo "Running post run steps"
postrun_steps
