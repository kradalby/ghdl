{
  description = "ghdl — scrape GitHub/Docker Hub/GHCR download counts into SQLite, serve for Grafana";

  # Pins live in .tack/pins.toml (`recomposable = true`); these placeholders
  # only let plain flakes `follows` them (manic-systems/tack#260).
  inputs = {
    empty = {
      url = "file+https://raw.githubusercontent.com/NixOS/nixpkgs/619c39f6eac5d1ed6b8f073a9414baf7034b2356/nixos/tests/empty-file";
      flake = false;
    };
    nixpkgs.follows = "empty";
    go.follows = "empty";
    flake-utils.follows = "empty";
  };

  outputs =
    { self, ... }@args:
    let
      inputs = (import ./.tack) {
        overrides = args.tackOverrides or { };
        flakeInputs = args;
      };
      inherit (inputs) nixpkgs flake-utils kranix;
      kn = kranix.lib;
      callApp = pkgs: kn.callGoApp pkgs inputs.go ./package.nix { };
      common = pkgs: {
        inherit pkgs;
        root = ./.;
        pname = "ghdl";
        inherit (callApp pkgs) vendorHash;
        goSource = inputs.go;
        package = callApp pkgs;
        # db/db.go embeds schema.sql via //go:embed; kranix' src filter
        # whitelists .go files, so the embedded schema must be added explicitly.
        extraSrc = [ ./db/schema.sql ];
      };
    in
    {
      overlays.default = final: _: { ghdl = callApp final; };
      nixosModules.default = import ./module.nix callApp;

      # The alert rules for one fleet: a rules file for services.prometheus.ruleFiles.
      # job is the fleet's scrape job for ghdl; every selector carries it.
      lib.prometheusRules =
        { pkgs, job }:
        pkgs.runCommand "ghdl.rules.yaml" { } ''
          ${
            self.packages.${pkgs.stdenv.hostPlatform.system}.dashboard
          }/bin/dashboard -alerts ${pkgs.lib.escapeShellArg job} > $out
        '';
    }
    # eachDefaultSystem still lists x86_64-darwin, which nixpkgs 26.11 dropped:
    # evaluating any output for it throws.
    // flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        common' = common pkgs;
        tools = kn.goDevTools common';
        # The dashboard generator is its own build so the Grafana Foundation SDK
        # stays out of the service binary. Its built output is captured as a
        # derivation below — running it *is* the validation (bad JSON exits non-zero).
        dashboard = common'.package.overrideAttrs {
          pname = "ghdl-dashboard";
          subPackages = [ "cmd/dashboard" ];
          meta.mainProgram = "dashboard";
        };
      in
      {
        packages = {
          default = common'.package;
          inherit dashboard;
          grafanaDashboards = pkgs.runCommand "ghdl-grafana-dashboards" { } ''
            mkdir -p $out
            ${dashboard}/bin/dashboard -out $out
          '';
        };
        formatter = kn.formatter common';
        devShells.default = pkgs.mkShell {
          packages = [
            tools.go
            tools.gopls
            tools.golangci-lint
            tools.gofumpt
            (kn.formatter common')
            pkgs.prek
            pkgs.sqlc
            tools.govulncheck
            pkgs.gnumake
          ];
          shellHook = ''
            # Never fetch a toolchain: a go.mod ahead of the pinned Go must be a
            # loud error, not a silent download from go.dev outside the store.
            export GOTOOLCHAIN=local
          '';
        };
        checks = {
          build = common'.package;
          gotest = kn.goTest (common' // { goRace = true; });
          golangci-lint = kn.goLint common';
          formatting = kn.goFormat common';
          # promtool check + test, and no alert without a test.
          prometheus-rules = kn.prometheusRules {
            inherit pkgs;
            name = "ghdl";
            src = pkgs.runCommand "ghdl-alerts" { } ''
              mkdir $out
              cp ${
                self.lib.prometheusRules {
                  inherit pkgs;
                  job = "ghdl";
                }
              } $out/ghdl.rules.yaml
              cp ${./cmd/dashboard/alerts.test.yaml} $out/tests.yaml
            '';
          };
          # db/dbsqlc is sqlc output, not `go generate` output: there are no
          # //go:generate directives, so the drift check drives sqlc directly.
          # sqlc reads sqlc.yaml + db/schema.sql + db/queries/, all of which the
          # default .go-only src filter drops, hence the extraSrc additions.
          generate = kn.goGenerate (
            common'
            // {
              extraSrc = common'.extraSrc ++ [
                ./sqlc.yaml
                ./db/queries
              ];
              nativeCheckInputs = [ pkgs.sqlc ];
              generateCommand = "sqlc generate";
            }
          );
        }
        # NixOS module evaluation needs a Linux system.
        // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          module-eval = import ./module-eval.nix {
            inherit
              pkgs
              self
              nixpkgs
              system
              ;
          };
        };
      }
    );
}
