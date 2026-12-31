{
  # flake.lock pins the commit. `nix flake update wds` moves to the latest.
  inputs.wds.url = "github:jasalt/wp-dev-sandbox";

  outputs =
    { wds, ... }:
    wds.lib.mkSite {
      # Ports on 127.0.0.1. Sites running at the same time need their own.
      port = 8810;
      mailPort = 8811; # inbox for mail WordPress sends; null turns it off

      # Used on the first install only.
      title = "My site";

      # Directories in themes/ and plugins/. Linked into WordPress and
      # activated the first time; after that, wp-admin decides.
      theme = "my-theme";
      plugins = [ "my-plugin" ];

      # Internet access from the jail, besides wordpress.org. Includes
      # subdomains; null allows everything.
      allowedDomains = [ ];

      # PHP version, as a Nixpkgs attribute.
      # php = "php85";
    };
}
