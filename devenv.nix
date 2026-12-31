{ pkgs, config, ... }:

let
  port = 8080; # also set in sandbox/flake.nix
  url = "http://127.0.0.1:${toString port}";
  docroot = "${config.devenv.root}/wordpress";
  runtime = config.env.DEVENV_RUNTIME;
  # wp-cli 2.12 prints many deprecation warnings on the default PHP 8.5.
  wp-cli = pkgs.wp-cli.override { php = pkgs.php84; };
in
{
  cachix.enable = false;

  packages = [ wp-cli ];
  env.WP_CLI_CACHE_DIR = "${config.devenv.root}/.cache/wp-cli";

  languages.php = {
    enable = true;
    package = pkgs.php84.buildEnv { extraConfig = config.languages.php.ini; };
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
      http://127.0.0.1:${toString port} {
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
      if ! wp core is-installed; then
        wp core install --url=${url} --title="Sandboxed WordPress" \
          --admin_user=admin --admin_password=admin \
          --admin_email=admin@example.com --skip-email
      fi
    '';
  };
}
