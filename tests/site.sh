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

stop() {
  kill -INT -- "-$pid"
  wait "$pid" || true
  pid=
}
cleanup() {
  status=$?
  if [ -n "$pid" ]; then stop; fi
  if [ "$status" != 0 ]; then
    echo "FAILED. Site log:"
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
step() { echo "== $*"; }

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
grep -q 'my-plugin is active' .state/page.html
curl -fsS -o /dev/null "$url/wp-login.php"

step "wordpress.org is reachable"
wp plugin install hello-dolly

step "WordPress can call itself"
wp eval 'exit( wp_remote_retrieve_response_code( wp_remote_get( home_url() ) ) === 200 ? 0 : 1 );'

step "other domains are blocked by the proxy"
wp eval '$r = wp_remote_get( "https://example.com/" );
  exit( is_wp_error( $r ) && str_contains( $r->get_error_message(), "403" ) ? 0 : 1 );'

step "direct connections are blocked by the jail"
curl -sS -m 20 -o /dev/null https://1.1.1.1/ # works outside it
wp eval 'exit( @stream_socket_client( "tcp://1.1.1.1:443", $code, $error, 5 ) ? 1 : 0 );'

step "flake files are read-only in the jail"
wp eval 'exit( @fopen( "flake.nix", "a" ) || @fopen( "flake.lock", "a" ) ? 1 : 0 );'

step "mail from the site and WP-CLI is caught"
curl -fsS -o /dev/null -d user_login=admin "$url/wp-login.php?action=lostpassword"
wp eval 'exit( wp_mail( "a@example.com", "From WP-CLI", "hi" ) ? 0 : 1 );'
curl -fsS "$mail/api/v1/messages" >.state/mail.json
grep -q 'Password Reset' .state/mail.json
grep -q 'From WP-CLI' .state/mail.json

step "restart keeps data"
wp option update blogname 'Kept title'
stop
start
grep -q '<title>Kept title' .state/page.html

echo "All passed"
