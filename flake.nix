{
  description = "WordPress development sites in a jail";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    agent-sandbox = {
      url = "github:archie-judd/agent-sandbox.nix/v6.4.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, agent-sandbox, ... }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
    in
    {
      lib.mkSite =
        settings:
        let
          sites = lib.genAttrs systems (
            system:
            import ./lib/mk-site.nix {
              pkgs = nixpkgs.legacyPackages.${system};
              inherit (agent-sandbox.lib.${system}) mkSandbox;
            } settings
          );
        in
        {
          packages = lib.mapAttrs (_: site: site.packages) sites;
          apps = lib.mapAttrs (_: site: site.apps) sites;
        };

      templates.default = {
        path = ./template;
        description = "WordPress site";
      };
    };
}
