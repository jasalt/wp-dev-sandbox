# wp-devenv-sandbox (wds)

Shared [devenv](https://devenv.sh) setup for WordPress projects, run inside an
[agent-sandbox.nix](https://github.com/archie-judd/agent-sandbox.nix) Seatbelt
jail. Apple Silicon macOS only.

- `flake.nix`: the `devenv-sandboxed` command and the site template.
- `module/devenv.nix`: PHP-FPM, MariaDB (Unix socket only), Caddy, WordPress.
- `template/`: starting point for a site.

## Install the command

In a Home Manager flake, add the input:

    inputs.wds.url = "github:jasalt/wp-devenv-sandbox";

and the package:

    home.packages = [ inputs.wds.packages.${pkgs.stdenv.hostPlatform.system}.default ];

Or run it without installing: `nix run github:jasalt/wp-devenv-sandbox -- up`.

## Start a site

    mkdir my-site && cd my-site
    nix flake init -t github:jasalt/wp-devenv-sandbox
    devenv-sandboxed up

Run it in a regular terminal, because Seatbelt jails can't nest. The default
address is http://127.0.0.1:8080 (`/wp-admin`, `admin` / `admin`).

Commit `devenv.nix`, `devenv.yaml`, `devenv.lock`, `themes/` and `plugins/`.
WordPress and the database are local and ignored by Git.

Options in `devenv.nix`: `wds.port`, `wds.title`, `wds.theme`, `wds.plugins`,
`wds.php`. Any other devenv option works too.

WP-CLI, while the site is running:

    devenv-sandboxed shell -- wp --path=wordpress plugin list

Delete the site's WordPress and database:

    rm -rf wordpress .devenv/state .run

## Update

Change the `wds` tag in the site's `devenv.yaml`, then run
`devenv-sandboxed update`. The command itself updates with your Home Manager
flake.

## Limits

- Ports are 8080-8089, one per site. Running sites can reach each other.
- Outbound internet is open. Set `allowedDomains` in `flake.nix` to restrict it.
- `allowNix` lets the jail use the Nix daemon, whose builds run outside it.
