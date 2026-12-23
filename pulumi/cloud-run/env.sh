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
  printf '%s' "$_demo_config" | python3 -c '
import json, sys
print(json.load(sys.stdin).get("temporalns-cloud-run:" + sys.argv[1], {}).get("value", ""))' "$1"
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
  secret="$(_demo_setting googleSecretManagerSecretName)"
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
  local shell_name=bash tool
  [ -n "${ZSH_VERSION:-}" ] && shell_name=zsh

  for tool in mise node npm pulumi; do
    if ! command -v "$tool" >/dev/null; then
      _demo_todo "tools" "install $tool, then source env.sh again. README's one-time setup has the links"
      return 1
    fi
  done
  if [ -n "$(mise ls --current --local --missing 2>/dev/null)" ]; then
    _demo_todo "tools" "run: mise install    then source env.sh again"
    return 1
  fi
  eval "$(mise env -s "$shell_name")"
  for tool in temporal gcloud go; do
    if [ "$(command -v "$tool")" != "$(mise which "$tool" 2>/dev/null)" ]; then
      _demo_todo "tools" "$tool isn't the version in mise.toml. Run: mise trust && mise install"
      return 1
    fi
  done
  _demo_ok "tools" "Pulumi $(pulumi version), Node $(node --version), $(temporal --version | cut -d' ' -f1-3)"

  # Keep state on this machine. It holds no secrets, so the passphrase that would encrypt them is empty.
  export PULUMI_BACKEND_URL="${PULUMI_BACKEND_URL:-file://~}"
  export PULUMI_CONFIG_PASSPHRASE=""

  if [ -d sdks/temporalns ] && [ -d node_modules/@pulumi/gcp ] && [ -x bin/terraform-provider-temporalns ]; then
    _demo_ok "SDK" "$PWD/sdks/temporalns"
  else
    _demo_todo "SDK" "build it with the make command in README's one-time setup"
  fi

  if ! pulumi stack --show-name >/dev/null 2>&1 </dev/null; then
    _demo_todo "stack" "create it with README's one-time setup"
    return 1
  fi
  _demo_config="$(pulumi config --json 2>/dev/null </dev/null)"
  GOOGLE_PROJECT="$(_demo_setting googleProjectId)"
  TEMPORAL_ADDRESS="$(_demo_setting temporalAddress)"
  TEMPORAL_NAMESPACE="$(_demo_setting temporalNamespace)"
  export GOOGLE_PROJECT TEMPORAL_ADDRESS TEMPORAL_NAMESPACE
  if [ -z "$GOOGLE_PROJECT" ] || [ -z "$TEMPORAL_ADDRESS" ] || [ -z "$TEMPORAL_NAMESPACE" ]; then
    _demo_todo "stack" "fill in Pulumi.$(pulumi stack --show-name).yaml, then source env.sh again"
    return 1
  fi
  _demo_ok "stack" "$(pulumi stack --show-name), currentBuildId is $(_demo_setting currentBuildId)"

  if gcloud auth application-default print-access-token --quiet >/dev/null 2>&1 </dev/null; then
    _demo_ok "Google" "Pulumi can sign in to $GOOGLE_PROJECT"
  else
    _demo_todo "Google" "run: gcloud auth application-default login --project=$GOOGLE_PROJECT"
  fi
  _demo_api_key
}

echo "Pulumi Cloud Run demo in $PWD"
_demo_env
unset -f _demo_env _demo_api_key _demo_key_works _demo_setting _demo_todo _demo_ok
unset _demo_config
