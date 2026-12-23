# Prepares a zsh or bash terminal for the commands in README.md. Source it, don't run it.
# shellcheck shell=bash

if [ -n "${ZSH_VERSION:-}" ]; then
  eval 'cd "${${(%):-%x}:A:h}"' || return 1
else
  cd "$(dirname "${BASH_SOURCE[0]}")" || return 1
fi

_demo_ok() { printf '  ok    %-10s %s\n' "$1" "$2"; }
_demo_todo() { printf '  TODO  %-10s %s\n' "$1" "$2"; }

_demo_setting() {
  python3 -c 'import json, sys; print(json.load(open("terraform.tfvars.json")).get(*sys.argv[1:]))' "$@"
}

_demo_key_works() {
  temporal worker deployment list --command-timeout 15s >/dev/null 2>&1
}

_demo_api_key() {
  if [ -n "${TEMPORAL_API_KEY:-}" ] && _demo_key_works; then
    _demo_ok "Temporal" "$TEMPORAL_NAMESPACE, using the TEMPORAL_API_KEY already in this shell"
    return
  fi
  local secret
  secret="$(_demo_setting google_secret_manager_secret_name)"
  TEMPORAL_API_KEY="$(gcloud secrets versions access latest --secret="$secret" --project="$GOOGLE_PROJECT" --quiet 2>/dev/null </dev/null)"
  export TEMPORAL_API_KEY
  if [ -z "$TEMPORAL_API_KEY" ]; then
    _demo_todo "Temporal" "couldn't read secret $secret from $GOOGLE_PROJECT. Run: gcloud auth login"
  elif _demo_key_works; then
    _demo_ok "Temporal" "$TEMPORAL_NAMESPACE, using the key in secret $secret"
  else
    _demo_todo "Temporal" "$TEMPORAL_NAMESPACE rejected the key in secret $secret, or can't be reached"
  fi
}

_demo_env() {
  local shell_name=bash
  [ -n "${ZSH_VERSION:-}" ] && shell_name=zsh

  if ! command -v mise >/dev/null; then
    _demo_todo "tools" "install mise from https://mise.jdx.dev, then source env.sh again"
    return 1
  fi
  if [ -n "$(mise ls --current --local --missing 2>/dev/null)" ]; then
    _demo_todo "tools" "run: mise install    then source env.sh again"
    return 1
  fi
  eval "$(mise env -s "$shell_name")"
  local tool
  for tool in terraform temporal gcloud go; do
    if [ "$(command -v "$tool")" != "$(mise which "$tool" 2>/dev/null)" ]; then
      _demo_todo "tools" "$tool isn't the version in mise.toml. Run: mise trust && mise install"
      return 1
    fi
  done
  _demo_ok "tools" "$(terraform version | head -1), $(temporal --version | cut -d' ' -f1-3)"

  if [ -d .terraform/providers/registry.terraform.io/chanric/temporal-ns ]; then
    _demo_ok "provider" "chanric/temporal-ns is installed"
  else
    _demo_todo "provider" "run: terraform init -input=false"
  fi

  if [ ! -f terraform.tfvars.json ]; then
    _demo_todo "inputs" "create terraform.tfvars.json in README step 2"
    return 1
  fi
  GOOGLE_PROJECT="$(_demo_setting google_project_id)"
  GOOGLE_REGION="$(_demo_setting google_region us-central1)"
  TEMPORAL_ADDRESS="$(_demo_setting temporal_address)"
  TEMPORAL_NAMESPACE="$(_demo_setting temporal_namespace)"
  export GOOGLE_PROJECT GOOGLE_REGION TEMPORAL_ADDRESS TEMPORAL_NAMESPACE
  _demo_ok "inputs" "terraform.tfvars.json, current_build_id is $(_demo_setting current_build_id)"

  if gcloud auth application-default print-access-token --quiet >/dev/null 2>&1 </dev/null; then
    _demo_ok "Google" "Terraform can sign in to $GOOGLE_PROJECT"
  else
    _demo_todo "Google" "run: gcloud auth application-default login --project=$GOOGLE_PROJECT"
  fi
  _demo_api_key
}

echo "Cloud Run demo in $PWD"
_demo_env
unset -f _demo_env _demo_api_key _demo_key_works _demo_setting _demo_todo _demo_ok
