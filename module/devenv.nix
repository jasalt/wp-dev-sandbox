{ pkgs, lib, config, ... }:

let
  cfg = config.wds;
  url = "http://127.0.0.1:${toString cfg.port}";
  fallbackTheme = "twentytwentyfive";
  docroot = "${config.devenv.root}/wordpress";
  runtime = config.env.DEVENV_RUNTIME;
  # wp-cli 2.12 prints many deprecation warnings on the default PHP 8.5.
  wp-cli = pkgs.wp-cli.override { php = cfg.php; };
in
{
  options.wds = {
    port = lib.mkOption {
      type = lib.types.ints.between 8080 8089; # also in ../flake.nix
      default = 8080;
      description = "Port on 127.0.0.1. Give each site its own.";
    };
    title = lib.mkOption {
      type = lib.types.str;
      default = "WordPress";
      description = "Site title, used on the first install.";
    };
    theme = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Directory in themes/ to link and activate.";
    };
    plugins = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Directories in plugins/ to link and activate.";
    };
    php = lib.mkOption {
      type = lib.types.package;
      default = pkgs.php84;
      defaultText = lib.literalExpression "pkgs.php84";
      description = "PHP package for PHP-FPM and WP-CLI.";
    };
  };

  config = {
    cachix.enable = false;

    packages = [ wp-cli ];
    env.WP_CLI_CACHE_DIR = "${config.devenv.root}/.cache/wp-cli";

    languages.php = {
      enable = true;
      package = cfg.php.buildEnv { extraConfig = config.languages.php.ini; };
      lsp.enable = false;
      # PHP otherwise falls back to /tmp, which the jail denies.
      ini = ''
        sys_temp_dir = "${runtime}"
        upload_tmp_dir = "${runtime}"
        opcache.lockfile_path = "${runtime}"
        memory_limit = 256M
        upload_max_filesize = 64M
        post_max_size = 64M
      '';
      fpm.pools.wordpress.settings = {
        "pm" = "dynamic";
        "pm.max_children" = 8;
        "pm.start_servers" = 2;
        "pm.min_spare_servers" = 1;
        "pm.max_spare_servers" = 4;
        "catch_workers_output" = true;
      };
    };

    services.mysql = {
      enable = true; # MariaDB
      settings.mysqld.skip-networking = true; # Unix socket only
      initialDatabases = [ { name = "wordpress"; } ];
      ensureUsers = [
        {
          name = "wordpress";
          password = "wordpress";
          ensurePermissions."wordpress.*" = "ALL PRIVILEGES";
        }
      ];
    };

    services.caddy = {
      enable = true;
      ca = null;
      config = ''
        {
          admin off
          auto_https off
        }
        http://127.0.0.1:${toString cfg.port} {
          bind 127.0.0.1
          root * ${docroot}
          php_fastcgi unix/${config.languages.php.fpm.pools.wordpress.socket}
          file_server
        }
      '';
    };

    # Installs WordPress on the first start, then does nothing.
    tasks."wordpress:install" = {
      after = [ "devenv:mysql:configure" ];
      before = [ "devenv:processes:caddy" ];
      exec = ''
        set -euo pipefail
        wp() { ${wp-cli}/bin/wp --path=${docroot} "$@"; }

        if [ ! -e ${docroot}/wp-load.php ]; then
          mkdir -p ${docroot}
          cp -R ${pkgs.wordpress}/share/wordpress/. ${docroot}/
          chmod -R u+w ${docroot}
        fi
        if [ ! -e ${docroot}/wp-config.php ]; then
          wp config create --dbname=wordpress --dbuser=wordpress \
            --dbpass=wordpress --dbhost="localhost:$MYSQL_UNIX_PORT" --skip-check
          wp config set FS_METHOD direct
        fi
        # Follows wds.port when it changes.
        wp config set WP_HOME ${url}
        wp config set WP_SITEURL ${url}

        # Nixpkgs' WordPress has no themes, and a site without one is blank.
        themes=${docroot}/wp-content/themes
        if [ ! -e "$themes/${fallbackTheme}" ]; then
          cp -R ${pkgs.wordpressPackages.themes.${fallbackTheme}} "$themes/${fallbackTheme}"
          chmod -R u+w "$themes/${fallbackTheme}"
        fi

        if ! wp core is-installed; then
          wp core install --url=${url} --title=${lib.escapeShellArg cfg.title} \
            --admin_user=admin --admin_password=admin \
            --admin_email=admin@example.com --skip-email
          wp theme activate ${fallbackTheme}
        fi

        # Links project code. Activates it the first time only, so changes
        # made in wp-admin are kept.
        link() {
          local kind=$1 name=$2 target="${docroot}/wp-content/$1s/$2"
          if [ ! -d "${config.devenv.root}/''${kind}s/$name" ]; then
            echo "wds: ''${kind}s/$name does not exist" >&2
            return 1
          fi
          if [ -L "$target" ]; then return; fi
          ln -s "../../../''${kind}s/$name" "$target"
          wp "$kind" activate "$name"
        }
        ${lib.optionalString (cfg.theme != null) "link theme ${lib.escapeShellArg cfg.theme}"}
        ${lib.concatMapStringsSep "\n" (p: "link plugin ${lib.escapeShellArg p}") cfg.plugins}
      '';
    };
  };
}
