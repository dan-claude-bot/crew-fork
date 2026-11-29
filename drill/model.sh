# drill/model.sh — the model a drill member runs (#915). Sourced.
#
# A round exercises the engine, not a model's judgement, so every member the
# drill writes into a roster names the small model its profile offers, rather
# than spending the operator's large-model usage on fixtures. DRILL_MODEL
# chooses another (rehearsal-all.sh --model). A profile that does not offer it
# (every non-claude profile today) gets no model= and runs its own default.
# shellcheck shell=bash
DRILL_MODEL="${DRILL_MODEL:-haiku}"

# drill_model_of AGENT — DRILL_MODEL when AGENT's profile offers it, else nothing.
drill_model_of() {
  local offered
  offered="$(sed -n 's/^BOT_CLI_MODELS=//p' "$ROOT/shared/conf/agents/$1.conf" 2>/dev/null | tail -1 | tr -d "\"'")"
  case " $offered " in *" $DRILL_MODEL "*) printf '%s\n' "$DRILL_MODEL" ;; esac
}

# drill_model_token AGENT — the roster token for it: " model=<m>", or nothing.
drill_model_token() {
  local m
  m="$(drill_model_of "$1")"
  [ -z "$m" ] || printf ' model=%s' "$m"
}
