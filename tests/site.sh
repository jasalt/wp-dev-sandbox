#!/usr/bin/env bash
# Runs a site made from the template, in the real jail. Uses ports 8810 and
# 8811. Can't run inside another Seatbelt jail.
set -euo pipefail
set -m # own process group for the site, so it can be stopped like Ctrl-C

repo=$(cd "$(dirname "$0")/.." && pwd)
url=http://127.0.0.1:8810
mail=http://127.0.0.1:8811
site=$(mktemp -d "$HOME/wds-XXXXXX")
pid=
current=setup
failed=

stop() {
  # It may have exited already; the site log should still be shown.
  kill -INT -- "-$pid" 2>/dev/null || true
  wait "$pid" || true
  pid=
}
cleanup() {
  status=$?
  if [ -n "$pid" ]; then stop; fi
  if [ "$status" != 0 ]; then
    # Shown on the run's page, which needs no login.
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
      echo "::error title=site.sh::Failed: ${failed:-$current}"
    fi
    echo "FAILED: ${failed:-$current}. Site log:"
    cat "$site.log" || true
  fi
  rm -rf "$site" "$site.log"
}
trap cleanup EXIT

start() {
  nix run >>"$site.log" 2>&1 &
  pid=$!
  for _ in $(seq 120); do
    if curl -fsS -m 10 -o "$site/.state/page.html" "$url/" 2>/dev/null; then return; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  echo "The site did not start" >&2
  return 1
}
wp() { nix run '.#wp' -- "$@"; }
step() {
  current=$*
  echo "== $current"
}
# Continues after a failure, so that one run shows them all.
check() {
  step "$1"
  shift
  if ! "$@"; then
    echo "-- failed"
    failed="${failed:+$failed; }$current"
  fi
}

for port in "$url" "$mail"; do
  if curl -s -m 5 -o /dev/null "$port"; then
    echo "$port is already in use" >&2
    exit 1
  fi
done

step "build"
cp -R "$repo/template/." "$site"
cd "$site"
sed -i.bak "s|github:jasalt/wp-dev-sandbox/[^\"]*|path:$repo|" flake.nix
rm flake.nix.bak
grep -q "path:$repo" flake.nix
mkdir .state
git init -q
git add .
nix flake lock
git add flake.lock
nix build --no-link '.#default' '.#wp'

step "first start"
start

check "plugin is active" grep -q 'my-plugin is active' .state/page.html
check "login page" curl -fsS -o /dev/null "$url/wp-login.php"
check "wordpress.org is reachable" wp plugin install hello-dolly

# shellcheck disable=SC2016 # PHP variables
{
  check "WordPress can call itself" wp eval '
    $r = wp_remote_get( home_url() );
    exit( wp_remote_retrieve_response_code( $r ) === 200 ? 0 : 1 );'
  check "other domains are blocked by the proxy" wp eval '
    $r = wp_safe_remote_get( "https://example.com/" );
    exit( is_wp_error( $r ) && str_contains( $r->get_error_message(), "403" ) ? 0 : 1 );'
  check "1.1.1.1 is reachable outside the jail" \
    curl -sS -m 20 -o /dev/null https://1.1.1.1/
  check "direct connections are blocked by the jail" wp eval '
    exit( @stream_socket_client( "tcp://1.1.1.1:443", $code, $error, 5 ) ? 1 : 0 );'
}
check "flake files are read-only in the jail" wp eval '
  exit( @fopen( "flake.nix", "a" ) || @fopen( "flake.lock", "a" ) ? 1 : 0 );'

caught() { curl -fsS "$mail/api/v1/messages" | grep -c "$1" >/dev/null; }
check "password reset form" \
  curl -fsS -o /dev/null -d user_login=admin "$url/wp-login.php?action=lostpassword"
check "mail from the site is caught" caught 'Password Reset'
check "WP-CLI sends mail" \
  wp eval 'exit( wp_mail( "a@example.com", "From WP-CLI", "hi" ) ? 0 : 1 );'
check "mail from WP-CLI is caught" caught 'From WP-CLI'

check "change the title" wp option update blogname 'Kept title'
step "restart"
stop
start
check "restart keeps data" grep -q '<title>Kept title' .state/page.html

if [ -n "$failed" ]; then exit 1; fi
echo "All passed"
