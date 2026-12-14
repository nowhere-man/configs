# Logging and step helpers shared by the bootstrap scripts.
# Written to work in both bash and zsh, the two shells the bootstraps run under.

# log_info MESSAGE: print one timestamped line to the terminal and the log.
log_info() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

# run_step NAME COMMAND [ARG...]: run COMMAND and log START/DONE around it.
# `step` is deliberately global so each script's ERR/ZERR trap can name the
# step that failed.
run_step() {
  step="$1"
  shift
  log_info "START $step"
  "$@"
  log_info "DONE  $step"
}
