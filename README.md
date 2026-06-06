# Launcher

Batch job launcher for clusters (Horeka) and local machines.

## Per-project adaptations

### 1. Cluster config — `launch.sh`

| Line | What to change |
|------|----------------|
| `HOSTNAMES` | List your compute resources |
| `PACKAGE_MANAGERS` | Package managers you support |
| `HOREKA_PARTITIONS` | Your cluster's partition names |
| `horeka_config()` | Your Slurm account, default partition, node count |

### 2. Job template — `job.sh`

| Line | What to change |
|------|----------------|
| `#SBATCH --gres=…` | GPU resources your job needs |
| `#SBATCH --time=…` | Wall time limit |
| `#SBATCH --array …` | Array range (must match `total_iterations`) |
| `deps=(…)` | List of files the job script sources |
| `n_parallel_jobs` | Max parallel Python processes per array task |
| `algs`, `critic_types`, `envs`, `num_seeds`, `total_iterations` | Experiment hyperparameter grid |

### 3. Run command — `runcmd_templates.sh`

`build_cmd()` assembles the Python invocation. Replace:
- `run_dime.py` → your entry-point script
- `wandb.entity`, `wandb.project` → your W&B credentials
- The argument list → your experiment's CLI arguments

### 4. Dependency files

These are sourced by `job.sh` and may need project-specific implementations:

| File | Provides |
|------|----------|
| `preamble.sh` | `setup_python()` — activates the Python environment |
| `postscript.sh` | `postrun_steps()` — cleanup / post-processing |
| `runcmd_templates.sh` | `build_cmd()` — constructs the Python command |
| `helper.sh` | `log_error_or_info()` — logging helper |
| `notify.sh` | `notify()` — job notifications (optional, enabled via `--ntfy`) |
| `.env` | Environment variables (optional) |

### 5. CLI (`parser.sh`)

The argument parser is project-independent; you shouldn't need to touch it. Add new options by extending the `case` block in `parse_args()` and initializing the corresponding variable in `launch.sh`.

## Quick reference

```bash
# Dry-run on local machine
./launch.sh --resource local --package-manager uv --dry-run job.sh

# Submit to cluster
./launch.sh --resource Horeka --package-manager uv job.sh

# Submit with notification
./launch.sh --resource Horeka --package-manager uv --ntfy job.sh

# Full help
./launch.sh --help
```

## Tests

```bash
./tests/test_suite.sh         # run all
./tests/test_suite.sh -v      # verbose
```



# Sketch / Random Notes
Usage:

per project template in build_cmd.sh for a single experiment and what you want to specify on top.
Alternatively write the command out directly in the job file, i.e. replace the ```build_cmd``` line

# Roadmap

- implement ntfy feature
- preamble and postscript port



