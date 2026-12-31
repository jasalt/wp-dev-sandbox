# wp-dev-sandbox (wds)

WordPress development sites that run in an
[agent-sandbox.nix](https://github.com/archie-judd/agent-sandbox.nix) jail.
[process-compose](https://github.com/F1bonacc1/process-compose) runs PHP-FPM,
MariaDB (Unix socket only), Caddy and [Mailpit](https://github.com/axllent/mailpit).

- `lib/mk-site.nix`: the services, WordPress setup and jail.
- `template/`: starting point for a site.
- `tests/site.sh`: runs a site from the template in the real jail. GitHub
  Actions runs it on macOS and Ubuntu.

## Start a site

    mkdir my-site && cd my-site
    git init
    nix flake init -t github:jasalt/wp-dev-sandbox
    git add .
    nix run

Run it from the site's root, in a regular terminal: macOS Seatbelt jails can't nest.
Ctrl-C stops it.

- Site: http://127.0.0.1:8810 (`/wp-admin`, `admin` / `admin`)
- Outgoing mail: http://127.0.0.1:8811

WP-CLI, while the site is running:

    nix run '.#wp' -- plugin list
    nix run '.#wp' -- search-replace http://127.0.0.1:8810 http://127.0.0.1:8820

Commit `flake.nix`, `flake.lock`, `themes/` and `plugins/`. WordPress and the
database are local and ignored by Git. To delete them:

    rm -rf wordpress .state

Settings are explained in [`template/flake.nix`](template/flake.nix).

## Update

    nix flake update wds

This moves the site to the latest commit on `master`, which also sets the
versions of PHP, MariaDB and Caddy. `flake.lock` pins the commit until then.
WordPress updates itself.

## Limits

- The jail can only reach wordpress.org and the site's `allowedDomains`. Blocked
  requests are in `proxy.log` in the newest directory of
  `~/.local/state/agent-sandbox`.
- PHP code that ignores proxy settings, such as `file_get_contents()`, can't
  reach the internet at all. The jail also has no DNS, so code that looks up a
  domain itself fails.
- Code in the jail can still change the project's files, including your themes
  and plugins. `flake.nix` and `flake.lock` are read-only.
- Your browser is outside the jail, so scripts on the site's pages are not
  restricted.
- Plugins that send mail through an allowed domain bypass Mailpit.
- The project path must be short: macOS limits socket paths to 103 bytes.

## Known issues

- On macOS, `nix run` may print `Segmentation fault: 11` while building
  `launch.sh`. This is a Nixpkgs `bash` bug
  ([#570561](https://github.com/NixOS/nixpkgs/issues/570561), fix in
  [#565511](https://github.com/NixOS/nixpkgs/pull/565511)). The build still
  completes and the site is unaffected.
