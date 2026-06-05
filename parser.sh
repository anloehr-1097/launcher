#!/bin/bash

function parse_args() {
    if [ $# -eq 0 ]; then
        help
        exit 1
    fi

    while [ $# -gt 0 ]; do
        case "$1" in
            --dry-run-sbatch)
                dry_run_sbatch=true
                shift
                ;;
            --dry-run-sbatch=*)
                dry_run_sbatch="${1#*=}"
                shift
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            --dry-run=*)
                dry_run="${1#*=}"
                shift
                ;;
            --resource)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --resource"
                    exit 1
                fi
                resource="$2"
                shift 2
                ;;
            --resource=*)
                resource="${1#*=}"
                shift
                ;;
            --package-manager)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --package-manager"
                    exit 1
                fi
                package_manager="$2"
                shift 2
                ;;
            --package-manager=*)
                package_manager="${1#*=}"
                shift
                ;;
            --conda-env-name)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --conda_env_name"
                    exit 1
                fi
                conda_env_name="$2"
                shift 2
                ;;
            --conda-env-name=*)
                conda_env_name="${1#*=}"
                shift
                ;;
            --ntfy)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --ntfy"
                    exit 1
                fi
                ntfy="$2"
                shift 2
                ;;
            --ntfy=*)
                ntfy="${1#*=}"
                shift
                ;;
            --work-dir)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    shift
                    continue
                fi
                work_dir="$2"
                shift 2
                ;;
            --work-dir=*)
                work_dir_value="${1#*=}"
                if [ -n "$work_dir_value" ]; then
                    work_dir="$work_dir_value"
                fi
                shift
                ;;
            --logs-dir)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --logs-dir"
                    exit 1
                fi
                logs_dir="$2"
                shift 2
                ;;
            --logs-dir=*)
                logs_dir="${1#*=}"
                shift
                ;;
            --out-fname)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --out-fname"
                    exit 1
                fi
                out_fname="$2"
                shift 2
                ;;
            --out-fname=*)
                out_fname="${1#*=}"
                shift
                ;;
            --err-fname)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --err-fname"
                    exit 1
                fi
                err_fname="$2"
                shift 2
                ;;
            --err-fname=*)
                err_fname="${1#*=}"
                shift
                ;;
            --exclude)
                if [ -z "${2:-}" ] || [[ "$2" == --* ]]; then
                    echo "Missing value for --exclude"
                    exit 1
                fi
                exclude="$2"
                shift 2
                ;;
            --exclude=*)
                exclude="${1#*=}"
                shift
                ;;
            -h|--help)
                help
                exit 0
                ;;
            --)
                shift
                break
                ;;
            -*)
                echo "Unknown option: $1"
                exit 1
                ;;
            *)
                script_file="$1"
                shift
                ;;
        esac
    done

    if [ -z "$script_file" ]; then
        echo "Error: Missing script file."
        exit 1
    fi

    if [ ! -f "${script_file}" ]; then
        echo "Error: Script file ${script_file} not found."
        exit 1
    fi

    if [ -z "$resource" ]; then
        echo "Missing resource."
        exit 1
    fi

    if [ -z "$package_manager" ]; then
        echo "Missing package manager."
        exit 1
    fi
}

export pase_args
