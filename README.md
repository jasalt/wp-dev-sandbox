# WordPress on devenv, inside a Seatbelt jail

Run from this directory, in a regular terminal (Seatbelt jails can't nest):

    nix run path:./sandbox -- up

Open http://127.0.0.1:8080 (admin panel: /wp-admin, `admin` / `admin`).
Ctrl-C stops it. WP-CLI, while it is running:

    nix run path:./sandbox -- shell -- wp --path=wordpress plugin list

Reset the site and database:

    rm -rf wordpress .devenv/state .run

- `sandbox/flake.nix`: the jail. Read-only inside it.
- `devenv.nix`: PHP-FPM, MariaDB (Unix socket only), Caddy, WordPress install.
- Port 8080 is set in both files.
- Outbound internet is open. Set `allowedDomains` in the flake to restrict it.
