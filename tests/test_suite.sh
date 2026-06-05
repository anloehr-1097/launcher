#!/opt/homebrew/bin/bash
###############################################################################
#  Test suite for launcher project.
#  Usage: ./tests/test_suite.sh [test_name_pattern]
#         ./tests/test_suite.sh -l        (list test names)
#         ./tests/test_suite.sh -v        (verbose output)
###############################################################################

LAUNCHER_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERBOSE=false
LIST_ONLY=false
PATTERN=""
PASS=0
FAIL=0
TOTAL=0

if [ -t 1 ]; then
    GREEN='\033[0;32m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
else
    GREEN=''; RED=''; CYAN=''; NC=''
fi

# ------------------------------------------------------------------
# Assertions — these update global counters directly
# ------------------------------------------------------------------
pass() {
    PASS=$((PASS + 1)); TOTAL=$((TOTAL + 1))
    [ "$VERBOSE" = true ] && echo -e "  ${GREEN}PASS${NC} $1"
    return 0
}

fail() {
    FAIL=$((FAIL + 1)); TOTAL=$((TOTAL + 1))
    echo -e "  ${RED}FAIL${NC} $1"
    echo -e "       ${RED}-->${NC} $2"
    return 0
}

assert_eq()     { local l="$1" e="$2" a="$3"; [ "$e" = "$a" ] && pass "$l" || fail "$l" "expected '$e', got '$a'"; }
assert_neq()    { local l="$1" u="$2" a="$3"; [ "$a" != "$u" ] && pass "$l" || fail "$l" "expected anything but '$u'"; }
assert_contains()   { local l="$1" h="$2" n="$3"; [[ "$h" == *"$n"* ]] && pass "$l" || fail "$l" "expected output to contain '$n'"; }
assert_not_contains() { local l="$1" h="$2" n="$3"; [[ "$h" != *"$n"* ]] && pass "$l" || fail "$l" "expected output NOT to contain '$n'"; }
assert_exit_code()  { local l="$1" e="$2" a="$3"; [ "$a" -eq "$e" ] && pass "$l" || fail "$l" "expected exit code $e, got $a"; }

# ------------------------------------------------------------------
# Test environment — creates a temp dir, copies scripts, mocks
# ------------------------------------------------------------------
make_env() {
    local d="$1"
    cp "$LAUNCHER_DIR"/parser.sh "$d"/
    cp "$LAUNCHER_DIR"/helper.sh "$d"/
    cp "$LAUNCHER_DIR"/launch.sh "$d"/
    cp "$LAUNCHER_DIR"/runcmd_templates.sh "$d"/
    cp "$LAUNCHER_DIR"/preamble.sh "$d"/
    cp "$LAUNCHER_DIR"/postscript.sh "$d"/
    cp "$LAUNCHER_DIR"/notify.sh "$d"/
    touch "$d/.env"

    # job_minimal.sh — passes sanitize_run checks
    cat > "$d/job_minimal.sh" << 'JEOF'
#!/opt/homebrew/bin/bash
#SBATCH --gres=gpu:1
#SBATCH --time=00:10:00
echo "JOB_EXECUTED"
JEOF
    chmod +x "$d/job_minimal.sh"

    # job_with_testonly.sh
    cat > "$d/job_with_testonly.sh" << 'TJEOF'
#!/opt/homebrew/bin/bash
#SBATCH --gres=gpu:1
#SBATCH --time=00:10:00
#SBATCH --test-only
echo "JOB_EXECUTED"
TJEOF
    chmod +x "$d/job_with_testonly.sh"

    # job_with_exclude.sh
    cat > "$d/job_with_exclude.sh" << 'EJEOF'
#!/opt/homebrew/bin/bash
#SBATCH --gres=gpu:1
#SBATCH --time=00:10:00
#SBATCH --exclude=node1
echo "JOB_EXECUTED"
EJEOF
    chmod +x "$d/job_with_exclude.sh"

    # job_no_gres.sh — missing --gres directive
    cat > "$d/job_no_gres.sh" << 'GJEOF'
#!/opt/homebrew/bin/bash
#SBATCH --time=00:10:00
echo "JOB_EXECUTED"
GJEOF
    chmod +x "$d/job_no_gres.sh"

    # Fake sbatch
    mkdir -p "$d/fakebin"
    cat > "$d/fakebin/sbatch" << 'SEOF'
#!/opt/homebrew/bin/bash
echo "SBATCH_EXECUTED:$@"
SEOF
    chmod +x "$d/fakebin/sbatch"

    # Fake uv
    cat > "$d/fakebin/uv" << 'UEOF'
#!/opt/homebrew/bin/bash
printf "UV_MOCK:"
for a in "$@"; do printf " %s" "$a"; done
echo ""
UEOF
    chmod +x "$d/fakebin/uv"
}

# ------------------------------------------------------------------
# Runner — sets up env, runs test fn, cleans up
# ------------------------------------------------------------------
run_test() {
    local fn="$1" label="$2"
    TEST_NAMES+=("$fn")
    if [ -n "$PATTERN" ] && [[ ! "$fn" == *"$PATTERN"* ]]; then return; fi
    if [ "$LIST_ONLY" = true ]; then return; fi

    echo -e "${CYAN}TEST${NC} $label"

    local test_dir
    test_dir=$(mktemp -d /tmp/launcher_test.XXXXXX)
    make_env "$test_dir"

    local saved_path="$PATH"
    export PATH="$test_dir/fakebin:$PATH"
    local saved_pwd="$PWD"
    cd "$test_dir"

    # Run the test function directly (no subshell — so counters are visible)
    "$fn"
    local ec=$?

    cd "$saved_pwd"
    export PATH="$saved_path"
    rm -rf "$test_dir"
}

# ============================================================================
# PARSER UNIT TESTS
# ============================================================================

test_parse_resource_flag() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --resource Horeka" "Horeka" "$resource"
}

test_parse_resource_eq() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --resource=Horeka --package-manager=uv job_minimal.sh
    assert_eq "  --resource=Horeka" "Horeka" "$resource"
}

test_parse_missing_resource_value() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    ( parse_args --resource --package-manager uv job_minimal.sh ) 2>/dev/null
    assert_exit_code "  --resource without value" 1 $?
}

test_parse_package_manager() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --resource Horeka --package-manager conda job_minimal.sh
    assert_eq "  --package-manager conda" "conda" "$package_manager"
}

test_parse_ntfy_flag() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --ntfy --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --ntfy (flag)" "true" "$ntfy"
}

test_parse_ntfy_eq_true() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --ntfy=true --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --ntfy=true" "true" "$ntfy"
}

test_parse_ntfy_eq_false() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --ntfy=false --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --ntfy=false" "false" "$ntfy"
}

test_parse_workdir_value() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --work-dir /tmp --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --work-dir /tmp" "/tmp" "$work_dir"
}

test_parse_workdir_no_value() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="INITIAL"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --work-dir --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --work-dir (no value)" "$(pwd)" "$work_dir"
}

test_parse_workdir_no_value_last() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="INITIAL"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --resource Horeka --package-manager uv job_minimal.sh --work-dir
    assert_eq "  --work-dir (last arg)" "$(pwd)" "$work_dir"
}

test_parse_dry_run() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --dry-run --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --dry-run" "true" "$dry_run"
}

test_parse_dry_run_sbatch() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --dry-run-sbatch --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --dry-run-sbatch" "true" "$dry_run_sbatch"
}

test_parse_exclude() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --exclude node1 --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --exclude" "node1" "$exclude"
}

test_parse_out_err_fname() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --out-fname o.txt --err-fname e.txt --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --out-fname" "o.txt" "$out_fname"
    assert_eq "  --err-fname" "e.txt" "$err_fname"
}

test_parse_conda_env() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --conda-env-name myenv --resource Horeka --package-manager conda job_minimal.sh
    assert_eq "  --conda-env-name" "myenv" "$conda_env_name"
}

test_parse_unknown_option() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    ( parse_args --bogus --resource Horeka --package-manager uv job_minimal.sh ) 2>/dev/null
    assert_exit_code "  unknown option" 1 $?
}

test_parse_missing_resource() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    ( parse_args --package-manager uv job_minimal.sh ) 2>/dev/null
    assert_exit_code "  missing --resource" 1 $?
}

test_parse_missing_script() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    ( parse_args --resource Horeka --package-manager uv ) 2>/dev/null
    assert_exit_code "  missing script_file" 1 $?
}

test_parse_script_not_found() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    ( parse_args --resource Horeka --package-manager uv nonexistent.sh ) 2>/dev/null
    assert_exit_code "  nonexistent script" 1 $?
}

test_parse_logs_dir() {
    source parser.sh; source helper.sh
    dry_run=""; dry_run_sbatch=""; ntfy=""; resource=""
    package_manager=""; script_file=""; conda_env_name=""
    work_dir="$(pwd)"; logs_dir="slurm"; out_fname=""; err_fname=""; exclude=""
    parse_args --logs-dir mylogs --resource Horeka --package-manager uv job_minimal.sh
    assert_eq "  --logs-dir" "mylogs" "$logs_dir"
}

# ============================================================================
# LAUNCH.SH INTEGRATION TESTS
# ============================================================================

test_launch_horeka_constructs_sbatch() {
    local out ec
    out=$(./launch.sh --resource Horeka --package-manager uv job_minimal.sh 2>/dev/null); ec=$?
    assert_exit_code "  exit code" 0 $ec
    assert_contains "  sbatch command printed" "$out" "SBATCH_EXECUTED:"
}

test_launch_horeka_includes_opts() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_minimal.sh 2>/dev/null) || true
    assert_contains "  account" "$out" "hk-project-p0024023"
    assert_contains "  partition" "$out" "accelerated"
}

test_launch_horeka_case_insensitive() {
    local out
    out=$(./launch.sh --resource horeka --package-manager uv job_minimal.sh 2>/dev/null) || true
    assert_contains "  lowercase 'horeka'" "$out" "SBATCH_EXECUTED:"
}

test_launch_horeka_uppercase() {
    local out
    out=$(./launch.sh --resource HOREKA --package-manager uv job_minimal.sh 2>/dev/null) || true
    assert_contains "  'HOREKA'" "$out" "SBATCH_EXECUTED:"
}

test_launch_local_executes_job() {
    local out ec
    out=$(./launch.sh --resource local --package-manager uv job_minimal.sh 2>/dev/null); ec=$?
    assert_exit_code "  exit code" 0 $ec
    assert_contains "  runs job_minimal.sh" "$out" "JOB_EXECUTED"
}

test_launch_local_markov_alias() {
    local out
    out=$(./launch.sh --resource Markov --package-manager uv job_minimal.sh 2>/dev/null) || true
    assert_contains "  Markov alias" "$out" "JOB_EXECUTED"
}

test_launch_local_case_insensitive() {
    local out
    out=$(./launch.sh --resource LOCAL --package-manager uv job_minimal.sh 2>/dev/null) || true
    assert_contains "  LOCAL" "$out" "JOB_EXECUTED"
}

test_launch_unknown_resource() {
    local out ec
    out=$(./launch.sh --resource unknown --package-manager uv job_minimal.sh 2>&1); ec=$?
    assert_contains "  error message" "$out" "Unknown resource"
    assert_exit_code "  exit code 1" 1 $ec
}

test_launch_dry_run_sbatch_flag() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_minimal.sh --dry-run-sbatch 2>/dev/null) || true
    assert_contains "  --test-only in sbatch cmd" "$out" "--test-only"
}

test_launch_dry_run_sbatch_skipped() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_with_testonly.sh --dry-run-sbatch 2>&1) || true
    assert_contains "  logs skip message" "$out" "skipping cmdline override"
}

test_launch_exclude_flag() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_minimal.sh --exclude node1 2>/dev/null) || true
    assert_contains "  --exclude in cmd" "$out" "--exclude=node1"
}

test_launch_exclude_skipped() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_with_exclude.sh --exclude node2 2>&1) || true
    assert_contains "  logs skip message" "$out" "skipping cmdline override"
}

test_launch_out_err_fnames() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_minimal.sh --out-fname o.txt --err-fname e.txt 2>/dev/null) || true
    assert_contains "  -o" "$out" "slurm/o.txt"
    assert_contains "  -e" "$out" "slurm/e.txt"
}

test_launch_logs_dir_creation() {
    local custom_logs="custom_$$_logs"
    ./launch.sh --resource Horeka --package-manager uv job_minimal.sh --logs-dir "$custom_logs" >/dev/null 2>&1 || true
    local exists=1; [ -d "$custom_logs" ] && exists=0
    assert_eq "  creates directory" 0 $exists
    rm -rf "$custom_logs"
}

test_launch_conda_no_env() {
    local out ec
    out=$(./launch.sh --resource local --package-manager conda job_minimal.sh 2>&1); ec=$?
    assert_contains "  error message" "$out" "environment name is not set"
    assert_exit_code "  exit code 1" 1 $ec
}

test_launch_absolute_path_local() {
    local abs_path
    abs_path="$(pwd)/job_minimal.sh"
    local out
    out=$(./launch.sh --resource local --package-manager uv "$abs_path" 2>/dev/null) || true
    assert_contains "  absolute path" "$out" "JOB_EXECUTED"
}

test_launch_relative_subdir_path() {
    mkdir -p subdir
    cp job_minimal.sh subdir/
    local out
    out=$(./launch.sh --resource local --package-manager uv subdir/job_minimal.sh 2>/dev/null) || true
    assert_contains "  subdir path" "$out" "JOB_EXECUTED"
    rm -rf subdir
}

test_launch_ntfy_exported() {
    local out
    out=$(./launch.sh --resource Horeka --package-manager uv job_minimal.sh --ntfy 2>/dev/null) || true
    assert_contains "  --ntfy accepted" "$out" "SBATCH_EXECUTED:"
}

# ============================================================================
# RUNCMD TEMPLATES TESTS
# ============================================================================

test_build_cmd_output() {
    source runcmd_templates.sh
    local cmd
    WANDB_ENABLE=true
    cmd=$(build_cmd "uv run python" "1" "Ant-v3" "dime" "distr_categorical")
    assert_contains "  run_cmd" "$cmd" "uv run python"
    assert_contains "  seed" "$cmd" "seed=1"
    assert_contains "  env" "$cmd" "env_name=Ant-v3"
    assert_contains "  alg" "$cmd" "alg=dime"
    assert_contains "  critic" "$cmd" "alg/critic=distr_categorical"
}

test_build_cmd_few_args() {
    source runcmd_templates.sh
    local out ec
    out=$(build_cmd "uv run python" "1" "Ant-v3" "dime" 2>&1); ec=$?
    assert_contains "  error output" "$out" "Not enough args"
    assert_exit_code "  exit code 1" 1 $ec
}

test_build_cmd_wandb_enable() {
    source runcmd_templates.sh
    local cmd
    WANDB_ENABLE=false
    cmd=$(build_cmd "uv run python" "1" "Ant-v3" "dime" "distr_categorical")
    assert_contains "  wandb.activate=false" "$cmd" "wandb.activate=false"
}

# ============================================================================
# HELPER TESTS
# ============================================================================

test_helper_log_error() {
    source helper.sh
    local out
    out=$(log_error_or_info "test message" "ERROR" 2>&1) || true
    assert_eq "  ERROR format" "ERROR: test message" "$out"
}

test_helper_log_info() {
    source helper.sh
    local out
    out=$(log_error_or_info "info msg" "INFO" 2>&1) || true
    assert_eq "  INFO format" "INFO: info msg" "$out"
}

# ------------------------------------------------------------------
# Summary
# ------------------------------------------------------------------
print_footer() {
    echo ""
    echo "========================================"
    echo -e "  ${GREEN}$PASS passed${NC} / ${RED}$FAIL failed${NC} / $TOTAL total"
    echo "========================================"
    return $FAIL
}

# ------------------------------------------------------------------
# Main
# ------------------------------------------------------------------
main() {
    for arg in "$@"; do
        case "$arg" in
            -v|--verbose) VERBOSE=true ;;
            -l|--list)    LIST_ONLY=true ;;
            -h|--help)
                echo "Usage: $0 [-v] [-l] [test_name_pattern]"
                exit 0 ;;
            -*)
                echo "Unknown option: $arg"; exit 1 ;;
            *)
                PATTERN="$arg" ;;
        esac
    done

    TESTS=(
        test_parse_resource_flag
        test_parse_resource_eq
        test_parse_missing_resource_value
        test_parse_package_manager
        test_parse_ntfy_flag
        test_parse_ntfy_eq_true
        test_parse_ntfy_eq_false
        test_parse_workdir_value
        test_parse_workdir_no_value
        test_parse_workdir_no_value_last
        test_parse_dry_run
        test_parse_dry_run_sbatch
        test_parse_exclude
        test_parse_out_err_fname
        test_parse_conda_env
        test_parse_unknown_option
        test_parse_missing_resource
        test_parse_missing_script
        test_parse_script_not_found
        test_parse_logs_dir
        test_launch_horeka_constructs_sbatch
        test_launch_horeka_includes_opts
        test_launch_horeka_case_insensitive
        test_launch_horeka_uppercase
        test_launch_local_executes_job
        test_launch_local_markov_alias
        test_launch_local_case_insensitive
        test_launch_unknown_resource
        test_launch_dry_run_sbatch_flag
        test_launch_dry_run_sbatch_skipped
        test_launch_exclude_flag
        test_launch_exclude_skipped
        test_launch_out_err_fnames
        test_launch_logs_dir_creation
        test_launch_conda_no_env
        test_launch_absolute_path_local
        test_launch_relative_subdir_path
        test_launch_ntfy_exported
        test_build_cmd_output
        test_build_cmd_few_args
        test_build_cmd_wandb_enable
        test_helper_log_error
        test_helper_log_info
    )

    if [ "$LIST_ONLY" = true ]; then
        for t in "${TESTS[@]}"; do echo "$t"; done
        exit 0
    fi

    for t in "${TESTS[@]}"; do
        run_test "$t" "$(echo "${t#test_}" | tr '_' ' ')"
    done

    print_footer
}

main "$@"
