# wp-dev-sandbox (wds)

WordPress development sites that run in an
[agent-sandbox.nix](https://github.com/archie-judd/agent-sandbox.nix). [process-compose](https://github.com/F1bonacc1/process-compose) runs
PHP-FPM, MariaDB (Unix socket only), Caddy and Mailpit.

- `lib/mk-site.nix`: the services, WordPress setup and jail.
- `template/`: starting point for a site.

## Start a site

    mkdir my-site && cd my-site
    git init
    nix flake init -t github:jasalt/wp-dev-sandbox
    git add .
    nix run

Run it from the site's root, in a regular terminal: macOS Seatbelt jails can't nest.
The default address is http://127.0.0.1:8080 (`/wp-admin`, `admin` / `admin`).
Ctrl-C stops it.

WP-CLI, while the site is running:

    nix run .#wp -- plugin list

Commit `flake.nix`, `flake.lock`, `themes/` and `plugins/`. WordPress and the
database are local and ignored by Git. To delete them:

    rm -rf wordpress .state

## Settings

Arguments of `mkSite` in the site's `flake.nix`:

- `port`: one per site, default 8080
- `mailPort`: web inbox for outgoing mail, one per site, default 8025; `null`
  turns it off
- `title`: used on the first install
- `theme`: directory in `themes/` to link and activate
- `plugins`: directories in `plugins/` to link and activate
- `php`: Nixpkgs attribute, default `"php85"`

## Mail

[Mailpit](https://github.com/axllent/mailpit) catches mail sent through PHP's
`mail()`, WordPress' default. The default inbox is http://127.0.0.1:8025. Plugins that send through their own SMTP server or API
bypass it and can send real mail.

## Update

Change the `wds` tag in the site's `flake.nix`, then run `nix flake update`.
This also updates PHP, MariaDB and Caddy. WordPress updates itself.

## Limits

- Outbound internet is open.
- The project path must be short: macOS limits socket paths to 103 bytes.

## Known issues

- On macOS, `nix run` may print `Segmentation fault: 11` while building
  `launch.sh`. This is a Nixpkgs `bash` bug
  ([#570561](https://github.com/NixOS/nixpkgs/issues/570561), fix in
  [#565511](https://github.com/NixOS/nixpkgs/pull/565511)). The build still
  completes and the site is unaffected.
