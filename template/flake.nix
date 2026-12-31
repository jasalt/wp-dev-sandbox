{
  # After changing the tag, run `nix flake update`.
  inputs.wds.url = "github:jasalt/wp-dev-sandbox/v0.1.0";

  outputs =
    { wds, ... }:
    wds.lib.mkSite {
      # Ports on 127.0.0.1. Sites running at the same time need their own.
      port = 8080;
      mailPort = 8025; # inbox for mail WordPress sends; null turns it off

      # Used on the first install only.
      title = "My site";

      # Directories in themes/ and plugins/. Linked into WordPress and
      # activated the first time; after that, wp-admin decides.
      theme = "my-theme";
      plugins = [ "my-plugin" ];

      # PHP version, as a Nixpkgs attribute.
      # php = "php85";
    };
}
