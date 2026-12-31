# Returns the packages and apps of a site for one system: `nix run` starts it,
# and `nix run .#wp` runs WP-CLI. Both run in a jail, from the project root.
{
  pkgs,
  mkSandbox,
}:
{
  port ? 8810, # on 127.0.0.1; give each site its own
  title ? "WordPress", # used on the first install
  theme ? null, # directory in themes/ to link and activate
  mailPort ? 8811, # web inbox that catches outgoing mail; one per site, null disables
  allowedDomains ? [ ], # reachable besides wordpress.org, with subdomains; null allows all
  plugins ? [ ], # directories in plugins/ to link and activate
  php ? "php85", # Nixpkgs attribute
}:
let
  inherit (pkgs) lib mariadb;
  url = "http://127.0.0.1:${toString port}";
  fallbackTheme = "twentytwentyfive";
  # On Linux, published ports arrive at the jail's external address, not its
  # loopback. The host still publishes them on 127.0.0.1 only.
  listenAddr = if pkgs.stdenv.hostPlatform.isLinux then "0.0.0.0" else "127.0.0.1";
  noProxy = "localhost,127.0.0.1,::1";

  mail = mailPort != null;
  mailUrl = "http://127.0.0.1:${toString mailPort}";
  # For both PHP-FPM and WP-CLI.
  mailIni = lib.optionalString mail ''
    sendmail_path = "${lib.getExe pkgs.mailpit} sendmail -S unix:''${SITE_RUN}/smtp.sock -t"
  '';

  phpPackage = pkgs.${php}.buildEnv {
    # The jail denies /tmp, PHP's fallback for these.
    extraConfig = ''
      sys_temp_dir = "''${SITE_RUN}"
      upload_tmp_dir = "''${SITE_RUN}"
      opcache.lockfile_path = "''${SITE_RUN}"
      memory_limit = 256M
      upload_max_filesize = 64M
      post_max_size = 64M
      ${mailIni}
    '';
  };
  wp-cli = pkgs.wp-cli.override {
    php = pkgs.${php};
    phpIniFile = pkgs.writeText "php.ini" ''
      memory_limit = -1
      phar.readonly = Off
      auto_prepend_file = ${./wp-cli-deprecations.php}
      ${mailIni}
    '';
  };

  # Every script starts in the project root.
  script =
    name: text:
    pkgs.writeShellScript name ''
      set -euo pipefail
      export PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gnused # mariadb-install-db
        ]
      }:$PATH
      export SITE_ROOT=$PWD
      export SITE_RUN=$PWD/.state/run
      db=$PWD/.state/db
      socket=$SITE_RUN/mysql.sock
      ${text}
    '';

  mariadbStart = script "mariadb-start" ''
    if [ ! -d "$db" ]; then
      # Renamed when complete, so an interrupted start is retried.
      rm -rf "$db.new"
      ${mariadb}/bin/mariadb-install-db --no-defaults --datadir="$db.new" \
        --basedir=${mariadb} --auth-root-authentication-method=normal >/dev/null
      mv "$db.new" "$db"
    fi
    exec ${mariadb}/bin/mariadbd --no-defaults --datadir="$db" \
      --basedir=${mariadb} --socket="$socket" --skip-networking
  '';

  mariadbReady = script "mariadb-ready" ''
    exec ${mariadb}/bin/mariadb-admin --no-defaults --socket="$socket" \
      --user=root --silent ping
  '';

  fpmConfig = pkgs.writeText "php-fpm.conf" ''
    [global]
    error_log = /dev/stderr
    [wordpress]
    listen = ''${SITE_RUN}/php-fpm.sock
    pm = dynamic
    pm.max_children = 8
    pm.start_servers = 2
    pm.min_spare_servers = 1
    pm.max_spare_servers = 4
    catch_workers_output = yes
    ; Keeps the proxy settings that agent-sandbox puts in the environment.
    clear_env = no
  '';
  phpFpmStart = script "php-fpm-start" ''
    exec ${phpPackage}/bin/php-fpm --nodaemonize --fpm-config ${fpmConfig}
  '';

  caddyfile = pkgs.writeText "Caddyfile" ''
    {
      admin off
      auto_https off
      persist_config off
    }
    ${url} {
      bind ${listenAddr}
      root * "{$SITE_ROOT}/wordpress"
      php_fastcgi "unix/{$SITE_RUN}/php-fpm.sock"
      file_server
    }
  '';
  caddyStart = script "caddy-start" ''
    exec ${pkgs.caddy}/bin/caddy run --config ${caddyfile} --adapter caddyfile
  '';

  mailpitStart = script "mailpit-start" ''
    exec ${lib.getExe pkgs.mailpit} --listen ${listenAddr}:${toString mailPort} \
      --smtp "unix:$SITE_RUN/smtp.sock:0600" \
      --database "$PWD/.state/mail.db" --disable-version-check
  '';

  # Installs WordPress on the first start, then only applies changed settings.
  setup = script "wordpress-setup" ''
    docroot=$PWD/wordpress
    wp() { ${wp-cli}/bin/wp --path="$docroot" "$@"; }

    ${mariadb}/bin/mariadb --no-defaults --socket="$socket" --user=root <<'SQL'
    CREATE DATABASE IF NOT EXISTS wordpress;
    CREATE USER IF NOT EXISTS wordpress@localhost IDENTIFIED BY 'wordpress';
    GRANT ALL ON wordpress.* TO wordpress@localhost;
    SQL

    if [ ! -e "$docroot" ]; then
      rm -rf "$docroot.new"
      cp -R ${pkgs.wordpress}/share/wordpress "$docroot.new"
      chmod -R u+w "$docroot.new"
      # Nixpkgs' WordPress has no themes, and a site without one is blank.
      cp -R ${pkgs.wordpressPackages.themes.${fallbackTheme}} \
        "$docroot.new/wp-content/themes/${fallbackTheme}"
      chmod -R u+w "$docroot.new"
      mv "$docroot.new" "$docroot"
    fi
    if [ ! -e "$docroot/wp-config.php" ]; then
      wp config create --dbname=wordpress --dbuser=wordpress \
        --dbpass=wordpress --skip-check
      wp config set FS_METHOD direct
    fi
    mkdir -p "$docroot/wp-content/mu-plugins"
    install -m 644 ${./sandbox-proxy.php} \
      "$docroot/wp-content/mu-plugins/sandbox-proxy.php"
    # These follow the port and the project's location.
    wp config set DB_HOST "localhost:$socket"
    wp config set WP_HOME ${url}
    wp config set WP_SITEURL ${url}

    if ! wp core is-installed; then
      wp core install --url=${url} --title=${lib.escapeShellArg title} \
        --admin_user=admin --admin_password=admin \
        --admin_email=admin@example.com --skip-email
      wp theme activate ${fallbackTheme}
    fi

    # Links project code. Activates it the first time only, so changes made
    # in wp-admin are kept.
    link() {
      local kind=$1 name=$2 target=$docroot/wp-content/$1s/$2
      if [ ! -d "''${kind}s/$name" ]; then
        echo "''${kind}s/$name does not exist" >&2
        return 1
      fi
      if [ -L "$target" ]; then return; fi
      ln -s "../../../''${kind}s/$name" "$target"
      # Without the link, the next start tries again.
      wp "$kind" activate "$name" || { rm "$target"; return 1; }
    }
    ${lib.optionalString (theme != null) "link theme ${lib.escapeShellArg theme}"}
    ${lib.concatMapStringsSep "\n" (p: "link plugin ${lib.escapeShellArg p}") plugins}
    echo "Site: ${url}  Admin: ${url}/wp-admin (admin / admin)"
    ${lib.optionalString mail ''echo "Mail: ${mailUrl}"''}
  '';

  service =
    command: extra:
    {
      command = "${command}";
      # One failed process stops the site instead of leaving half of it up.
      availability.restart = "exit_on_failure";
    }
    // extra;

  processes = (pkgs.formats.json { }).generate "process-compose.json" {
    version = "0.5";
    shell = {
      shell_command = pkgs.runtimeShell;
      shell_argument = "-c";
    };
    processes = {
      mariadb = service mariadbStart {
        readiness_probe = {
          exec.command = "${mariadbReady}";
          period_seconds = 1;
          failure_threshold = 60;
        };
        shutdown.timeout_seconds = 30;
      };
      php-fpm = service phpFpmStart { };
      setup = service setup { depends_on.mariadb.condition = "process_healthy"; };
      caddy = service caddyStart {
        depends_on.setup.condition = "process_completed_successfully";
        depends_on.php-fpm.condition = "process_started";
      };
    }
    // lib.optionalAttrs mail { mailpit = service mailpitStart { }; };
  };

  start = pkgs.writeShellScriptBin "site-start" ''
    exec ${script "site-start" ''
      mkdir -p "$SITE_RUN"
      # macOS limits socket paths to 103 bytes.
      if [ "$(printf %s "$SITE_RUN/php-fpm.sock" | wc -c)" -gt 103 ]; then
        echo "The project path is too long for Unix sockets: $PWD" >&2
        exit 1
      fi
      if ${mariadbReady} >/dev/null 2>&1; then
        echo "This site is already running." >&2
        exit 1
      fi
      # Without this it looks for its settings in the home directory.
      export PROC_COMP_CONFIG=$SITE_RUN
      # No terminal UI: the jail denies /dev/tty.
      exec ${lib.getExe pkgs.process-compose} up --config ${processes} \
        --tui=false --no-server --disable-dotenv --ordered-shutdown
    ''}
  '';

  wp = pkgs.writeShellScriptBin "site-wp" ''
    export SITE_RUN=$PWD/.state/run
    exec ${wp-cli}/bin/wp --path="$PWD/wordpress" "$@"
  '';

  jail =
    args:
    mkSandbox (
      {
        allowUnixSockets = true;
        # Lets WP-CLI reach the site, which runs in another jail.
        allowedHostPorts = [ port ];
        allowedDomains =
          if allowedDomains == null then null else [ "wordpress.org" ] ++ allowedDomains;
        # Evaluated outside the jail, so must not be writable inside it.
        roFiles = [
          "$PWD/flake.nix"
          "$PWD/flake.lock"
        ];
      }
      // args
    );

  packages = {
    default = jail {
      pkg = start;
      binName = "site-start";
      outName = "wp-site";
      allowedPackages = [ pkgs.coreutils ];
      publishedPorts = [ port ] ++ lib.optional mail mailPort;
      # On Linux this would redirect the jail's own loopback to the host,
      # looping requests to the published port. macOS shares the host's loopback.
      allowedHostPorts = lib.optional pkgs.stdenv.hostPlatform.isDarwin port;
      # Lets WordPress call itself (WP-Cron, Site Health). On Linux the jail
      # sets these only when a host port is allowed.
      env = {
        NO_PROXY = noProxy;
        no_proxy = noProxy;
      };
    };
    wp = jail {
      pkg = wp;
      binName = "site-wp";
      outName = "wp";
      # The database client is for `wp db`, less for `wp help`.
      allowedPackages = [
        pkgs.coreutils
        pkgs.less
        mariadb
      ];
    };
  };
in
{
  inherit packages;
  apps = {
    default = {
      type = "app";
      program = "${packages.default}/bin/wp-site";
    };
    wp = {
      type = "app";
      program = "${packages.wp}/bin/wp";
    };
  };
}
