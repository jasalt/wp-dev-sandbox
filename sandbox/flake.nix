{
  description = "devenv inside an agent-sandbox.nix Seatbelt jail";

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
      port = 8080; # also set in ../devenv.nix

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

        # This directory is evaluated outside the jail, so keep it read-only.
        roDirs = [ "$PWD/sandbox" ];

        # Binding is allowed because allowedDomains is unset. publishedPorts
        # keeps the site reachable if you set allowedDomains later.
        publishedPorts = [ port ];
        # Lets WordPress call itself (WP-Cron, Site Health).
        allowedHostPorts = [ port ];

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
    };
}
