#!/bin/sh
set -eu

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <interpreter> <rendered-shellenv>" >&2
  exit 64
fi

interpreter="$1"
rendered_shellenv="$2"
stub_dir=$(mktemp -d)
trap 'rm -rf "${stub_dir}"' EXIT HUP INT TERM

cat >"${stub_dir}/gh" <<'STUB'
#!/bin/sh
set -eu
for variable in GITHUB_TOKEN GITHUB_MCP_TOKEN GHORG_GITHUB_TOKEN GRAFANA_TOKEN PARALLEL_API_KEY ARGOCD_STAGING_TOKEN ARGOCD_PROD_TOKEN ARGOCD_MAKEITWORK_TOKEN APIFY_TOKEN OPENCODE_WEB_PASSWORD; do
  if printenv "${variable}" >/dev/null 2>&1; then
    exit 1
  fi
done
STUB

cat >"${stub_dir}/ghorg" <<'STUB'
#!/bin/sh
set -eu
[ "${1:-}" = "version" ]
test -n "${GHORG_GITHUB_TOKEN:-}"
for variable in GITHUB_TOKEN GITHUB_MCP_TOKEN GRAFANA_TOKEN PARALLEL_API_KEY ARGOCD_STAGING_TOKEN ARGOCD_PROD_TOKEN ARGOCD_MAKEITWORK_TOKEN APIFY_TOKEN OPENCODE_WEB_PASSWORD; do
  if printenv "${variable}" >/dev/null 2>&1; then
    exit 1
  fi
done
STUB

cat >"${stub_dir}/opencode" <<'STUB'
#!/bin/sh
set -eu
if [ "${1:-}" = "--server" ]; then
  [ "${2:-}" = "https://opencode.makeitwork.cloud" ]
  [ "${3:-}" = "--version" ]
  test -n "${OPENCODE_PASSWORD:-}"
fi
for variable in GITHUB_TOKEN GITHUB_MCP_TOKEN GHORG_GITHUB_TOKEN GRAFANA_TOKEN PARALLEL_API_KEY ARGOCD_STAGING_TOKEN ARGOCD_PROD_TOKEN ARGOCD_MAKEITWORK_TOKEN APIFY_TOKEN OPENCODE_WEB_PASSWORD; do
  if printenv "${variable}" >/dev/null 2>&1; then
    exit 1
  fi
done
STUB

cat >"${stub_dir}/curl" <<'STUB'
#!/bin/sh
set -eu
# opencode_list passes basic-auth credentials through a stdin config, never
# argv or the child environment, and disables curlrc with -q.
config="$(cat)"
if [ "${config}" != 'user = "opencode:fixture-opencode-password"' ]; then
  echo "curl stub: unexpected credential config" >&2
  exit 1
fi
if printenv OPENCODE_WEB_PASSWORD >/dev/null 2>&1; then
  echo "curl stub: OPENCODE_WEB_PASSWORD present in environment" >&2
  exit 1
fi
for arg in "$@"; do
  case "${arg}" in
    *fixture-opencode-password*)
      echo "curl stub: credential leaked into argv" >&2
      exit 1
      ;;
  esac
done
[ "${1:-}" = "-q" ]
[ "${2:-}" = "-fsS" ]
[ "${3:-}" = "--config" ]
[ "${4:-}" = "-" ]
# The v2 API pages results; follow the cursor until a page has no next.
case "${5:-}" in
  "https://opencode.makeitwork.cloud/api/session?limit=200")
    printf '%s\n' '{"data":[{"id":"ses_old","parentID":null,"title":"Old session","time":{"created":0,"updated":1000}},{"id":"ses_child","parentID":"ses_old","title":"Child session","time":{"created":0,"updated":3000}}],"cursor":{"previous":null,"next":"page+2"}}'
    ;;
  "https://opencode.makeitwork.cloud/api/session?limit=200&cursor=page%2B2")
    printf '%s\n' '{"data":[{"id":"ses_new","parentID":null,"title":"New session","time":{"created":0,"updated":2000}}],"cursor":{"previous":"page+1","next":null}}'
    ;;
  *)
    echo "curl stub: unexpected URL ${5:-}" >&2
    exit 1
    ;;
esac
STUB

cat > "${stub_dir}/claude" <<'STUB'
#!/bin/sh
set -eu
[ "$#" -eq 3 ]
[ "$1" = "--mcp-config" ]
[ "$2" = "${HOME}/.claude/mcp.json" ]
[ "$3" = "--version" ]
STUB

chmod +x "${stub_dir}/gh" "${stub_dir}/ghorg" "${stub_dir}/opencode" "${stub_dir}/curl" "${stub_dir}/claude"

case "${interpreter}" in
  sh) mode=posix ;;
  *) mode=interactive ;;
esac

# shellcheck disable=SC2016
"${interpreter}" -c '
set -eu
stub_dir="$1"
rendered_shellenv="$2"
mode="$3"
PATH="${stub_dir}:${PATH}"

assert_unexported() {
  for variable in GITHUB_TOKEN GITHUB_MCP_TOKEN GHORG_GITHUB_TOKEN GRAFANA_TOKEN PARALLEL_API_KEY ARGOCD_STAGING_TOKEN ARGOCD_PROD_TOKEN ARGOCD_MAKEITWORK_TOKEN APIFY_TOKEN OPENCODE_WEB_PASSWORD; do
    if printenv "${variable}" >/dev/null 2>&1; then
      echo "${variable} unexpectedly exported" >&2
      return 1
    fi
  done
}

assert_cf_exported() {
  for variable in CF_ACCESS_CLIENT_ID CF_ACCESS_CLIENT_SECRET; do
    if ! printenv "${variable}" >/dev/null 2>&1; then
      echo "${variable} unexpectedly absent" >&2
      return 1
    fi
  done
}

export GRAFANA_TOKEN=fixture-retired ARGOCD_STAGING_TOKEN=fixture-retired
. "${rendered_shellenv}"
[ -z "${GRAFANA_TOKEN+x}${ARGOCD_STAGING_TOKEN+x}" ]
assert_unexported
assert_cf_exported

if [ "${mode}" = posix ]; then
  for helper in opencode-web opencode-list opencode-list-sessions; do
    if command -v "${helper}" >/dev/null 2>&1; then
      echo "${helper} unexpectedly defined in POSIX sh" >&2
      exit 1
    fi
  done
else
  for helper in opencode-web opencode-list opencode-list-sessions; do
    command -v "${helper}" >/dev/null 2>&1 || {
      echo "${helper} helper missing" >&2
      exit 1
    }
  done
fi
command -v opencode_web >/dev/null 2>&1 || {
  echo "opencode_web helper missing" >&2
  exit 1
}
command -v opencode_list >/dev/null 2>&1 || {
  echo "opencode_list helper missing" >&2
  exit 1
}

gh --version
ghorg version
opencode_web --version
claude --version
list_output="$(opencode_list)"
case "${list_output}" in
  *ses_new*) ;;
  *)
    echo "opencode_list output missing fixture session" >&2
    exit 1
    ;;
esac
if command -v jq >/dev/null 2>&1; then
  case "${list_output}" in
    ses_new*ses_old*) ;;
    *)
      echo "opencode_list output is not newest-first" >&2
      exit 1
      ;;
  esac
  case "${list_output}" in
    *ses_child*)
      echo "opencode_list output includes a child session" >&2
      exit 1
      ;;
  esac
fi
assert_unexported
assert_cf_exported
' verify-shellenv "${stub_dir}" "${rendered_shellenv}" "${mode}"
