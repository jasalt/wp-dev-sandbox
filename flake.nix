{
  description = "Shared devenv and Seatbelt jail for WordPress projects";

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
      pkgs = nixpkgs.legacyPackages.${system};
      sbx = agent-sandbox.lib.${system};
      ports = nixpkgs.lib.range 8080 8089; # also in module/devenv.nix

      # A script, because mkSandbox escapes double quotes in env values.
      makeTmpdir = pkgs.writeShellScript "make-tmpdir" ''
        ${pkgs.coreutils}/bin/mkdir -p "$PWD/.run/tmp"
        echo "$PWD/.run/tmp"
      '';

      # Run from the project root: $PWD is the only writable project path.
      devenv = sbx.mkSandbox {
        pkg = pkgs.devenv;
        binName = "devenv";
        outName = "devenv-sandboxed";
        allowedPackages = sbx.commonTools;
        allowNix = true;
        allowUnixSockets = true;

        # Binding is allowed because allowedDomains is unset. publishedPorts
        # keeps sites reachable if you set allowedDomains later.
        publishedPorts = ports;
        # Lets WordPress call itself (WP-Cron, Site Health). Sites running at
        # the same time can also reach each other.
        allowedHostPorts = ports;

        env = {
          # The jail denies /tmp. Socket paths must stay under 104 bytes.
          XDG_RUNTIME_DIR = "$PWD/.run";
          # devenv executes scripts from TMPDIR, which the jail only allows
          # inside the project. Created at launch, before the jail starts.
          TMPDIR = "$(${makeTmpdir})";
          # The jail's $HOME is discarded on exit, so keep caches here.
          XDG_CACHE_HOME = "$PWD/.cache";
          XDG_DATA_HOME = "$PWD/.cache/share";
          NIX_CONFIG = "experimental-features = nix-command flakes";
        };
      };
    in
    {
      packages.${system}.default = devenv;
      apps.${system}.default = {
        type = "app";
        program = "${devenv}/bin/devenv-sandboxed";
      };
      templates.default = {
        path = ./template;
        description = "WordPress site using the shared environment";
      };
    };
}
