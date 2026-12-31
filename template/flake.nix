{
  # After changing the tag, run `nix flake update`.
  inputs.wds.url = "github:jasalt/wp-dev-sandbox/v0.1.0";

  outputs =
    { wds, ... }:
    wds.lib.mkSite {
      port = 8080; # one per site
      mailPort = 8025; # inbox for outgoing mail; one per site
      title = "My site";
      theme = "my-theme";
      plugins = [ "my-plugin" ];
    };
}
