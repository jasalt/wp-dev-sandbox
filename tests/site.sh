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
cp "$repo/tests/jail-checks.php" "$site/plugins/my-plugin/"
echo "require __DIR__ . '/jail-checks.php';" >>"$site/plugins/my-plugin/my-plugin.php"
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
check "theme is active" wp theme is-active my-theme
check "login page" curl -fsS -o /dev/null "$url/wp-login.php"
check "wordpress.org is reachable" wp plugin install hello-dolly

check "1.1.1.1 is reachable outside the jail" \
  curl -sS -m 20 -o /dev/null https://1.1.1.1/
# The site and WP-CLI run in different jails.
in_site() { [ "$(curl -fsS -m 30 "$url/?jail_check=$1")" = ok ]; }
in_wp_cli() { wp eval "exit( jail_check( '$1' ) ? 0 : 1 );"; }
for jail in in_site in_wp_cli; do
  check "$jail: WordPress can call itself" "$jail" self-request
  check "$jail: other domains are blocked by the proxy" "$jail" blocked-domain
  check "$jail: direct connections are blocked by the jail" "$jail" direct-connection
  check "$jail: flake files are read-only" "$jail" read-only-flake
done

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
