{
  description = "WordPress development sites in a Seatbelt jail";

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
      system = "aarch64-darwin";
    in
    {
      lib.mkSite = import ./lib/mk-site.nix {
        inherit system;
        pkgs = nixpkgs.legacyPackages.${system};
        inherit (agent-sandbox.lib.${system}) mkSandbox;
      };

      templates.default = {
        path = ./template;
        description = "WordPress site";
      };
    };
}
