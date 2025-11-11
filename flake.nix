{
  description = "PD (Placement Driver) - TiKV placement driver";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    flake-utils,
  }:
    flake-utils.lib.eachDefaultSystem (
      system: let
        pkgs = nixpkgs.legacyPackages.${system};

        # Build-time dependencies
        buildInputs =
          [
            pkgs.libcap
            pkgs.stdenv
            pkgs.go
            pkgs.glibc.static
            pkgs.gcc
            pkgs.glibc
            pkgs.libgcc
          ]
          ++ pkgs.lib.optionals pkgs.stdenv.isDarwin [
            pkgs.darwin.apple_sdk.frameworks.Security
            pkgs.darwin.apple_sdk.frameworks.CoreFoundation
            pkgs.darwin.apple_sdk.frameworks.SystemConfiguration
          ];

        # Development tools
        devTools = with pkgs; [
          go
          gotools
          golangci-lint
          go-tools
          delve
          gopls
          gomodifytags
          impl
          gotests
          gofumpt
          gotestsum
          git
          gnumake
        ];

        # Version info
        inherit (pkgs) lib;
        version = "v8.5.3";
        hash = "65e429d26e81db93c590890ddacf18c4b970f299";

        dashboardVersion = builtins.head (
          builtins.filter (line: line != "" && !(builtins.match "^#.*" line != null))
          (builtins.filter (lineOrList: lineOrList != [])
            (builtins.split "\n" (builtins.readFile ./scripts/dashboard-version)))
        );

        #dashboardSrc = pkgs.fetchFromGitHub {
        #  owner = "pingcap";
        #  repo = "tidb-dashboard";
        #  rev = dashboardVersion;
        #  hash = "";
        #};
        dashboardSrc = pkgs.fetchzip {
          url = "https://github.com/pingcap/tidb-dashboard/releases/download/v${dashboardVersion}/embedded-assets-golang.zip";
          hash = "sha256-sD1yIYL74eg1Uc+K5JflQnEguh/Pu7iQWJpj3XClmCE=";
        };

        dashboardArtifact = pkgs.stdenv.mkDerivation {
          pname = "dashboard-assets";
          version = dashboardVersion;
          src = dashboardSrc;

          #nativeBuildInputs = [pkgs.nodejs pkgs.yarn pkgs.makeWrapper pkgs.go];

          # The dashboard UI build might require some patching to work in Nix.
          # We set the home directory to a temporary directory for yarn.

          #preBuild = ''
          #  export HOME=$TMPDIR
          #'';

          #buildPhase = ''
          #      pwd
          #      ls
          #      ls source
          #  # Build the UI
          #  make ui

          #  # Generate the Go asset file
          #  NO_ASSET_BUILD_TAG=1 scripts/embed_ui_assets.sh
          #'';

          installPhase = ''
            mkdir -p $out
            cp embedded_assets_handler.go $out/
          '';
        };

        dashboard = pkgs.callPackage ./dashboard.nix {};

        # Create a derivation that gets the current time in ISO 8601 format (no spaces)
        currentTimeStr = pkgs.runCommand "current-time" {} ''
          date -u "+%Y-%m-%dT%H:%M:%SZ" > $out
        '';
        # Read the formatted time from the derivation
        formattedTime = builtins.replaceStrings ["\n"] [""] (builtins.readFile currentTimeStr);

        dashboardEnabled = false;
        # Common ldflags for all binaries
        commonLDflags =
          [
            "-X github.com/tikv/pd/pkg/versioninfo.PDReleaseVersion=${version}"
            "-X github.com/tikv/pd/pkg/versioninfo.PDBuildTS=${builtins.toString self.lastModified}"
            "-X github.com/tikv/pd/pkg/versioninfo.PDGitHash=${hash}"
            "-X github.com/tikv/pd/pkg/versioninfo.PDGitBranch=main"
            "-X github.com/tikv/pd/pkg/versioninfo.PDEdition=Community"
          ]
          ++ pkgs.lib.optionals dashboardEnabled [
            "-X github.com/pingcap/tidb-dashboard/pkg/utils/version.InternalVersion=8.5.3-63f7c16a"
            "-X github.com/pingcap/tidb-dashboard/pkg/utils/version.Standalone=No"
            "-X github.com/pingcap/tidb-dashboard/pkg/utils/version.PDVersion=v${version}"
            "-X github.com/pingcap/tidb-dashboard/pkg/utils/version.BuildTime=${formattedTime}"
            "-X github.com/pingcap/tidb-dashboard/pkg/utils/version.BuildGitHash=63f7c16a6fb2"
          ]
          ++ ["-s" "-w"];

        pdServerGoPackage = "cmd/pd-server";
        pdCtlGoPackage = "tools/pd-ctl";

        commonModulesArgs = {
          #version = self.rev or "dev";
          inherit version;
          doCheck = false;

          hardeningDisable = ["fortify" "stackprotector" "pie"];

          src = ./.;
          env = {
            # CGO is needed for dashboard and race detector
            CGO_ENABLED =
              if dashboardEnabled
              then "1"
              else "0";
          };
          #ldflags = commonLDflags ++ ["-s" "-w"];
          # Don't strip the binary when dashboard is enabled
          ldflags =
            if dashboardEnabled
            then (builtins.filter (flag: flag != "-s" && flag != "-w") commonLDflags)
            else commonLDflags;
          vendorHash = "sha256-/NDwwyIQB/YOV0dWS3pYNZTzRwSnZ5m/wgFfNgRK50Y=";
          #vendorHash = "";
          nativeBuildInputs = [
            pkgs.pkg-config
            pkgs.gcc
            pkgs.autoPatchelfHook
            pkgs.glibc
            pkgs.libgcc
            pkgs.stdenv
          ];
          inherit buildInputs;
        };

        # Main PD package
        pd = pkgs.symlinkJoin {
          name = "pd";
          paths = [pd-server.out];
        };
        #pd = pkgs.buildGoModule (commonModulesArgs
        #  // {
        #    pname = "pd-server";
        #    subPackages = [pdServerGoPackage pdCtlGoPackage];
        #    allowGoReference = true;
        #    dontStrip = dashboardEnabled;
        #    tags =
        #      if dashboardEnabled
        #      then ["dashboard_distro"]
        #      else ["without_dashboard"];
        #    # Use preBuild instead of preBuildPhases
        #    postUnpack =
        #      if dashboardEnabled
        #      then ''
        #        echo "Copying dashboard UI embed file..."
        #        cp ${dashboardArtifact}/embedded_assets_handler.go $sourceRoot/pkg/dashboard/uiserver/embedded_assets_handler.go
        #        chmod +w $sourceRoot/pkg/dashboard/uiserver/embedded_assets_handler.go
        #      ''
        #      else null;

        #    meta = {
        #      description = "Placement driver for TiKV";
        #      homepage = "https://github.com/tikv/pd";
        #      mainProgram = "pd-server";
        #      license = pkgs.lib.licenses.asl20;
        #    };
        #  });

        # Main PD server package
        pd-server = pkgs.buildGoModule (commonModulesArgs
          // {
            pname = "pd-server";
            subPackages = [pdServerGoPackage];
            allowGoReference = true;
            dontStrip = dashboardEnabled;
            tags =
              if dashboardEnabled
              then ["dashboard_distro"]
              else ["without_dashboard"];
            # Use preBuild instead of preBuildPhases
            postUnpack =
              if dashboardEnabled
              then ''
                echo "Copying dashboard UI embed file..."
                cp ${dashboardArtifact}/embedded_assets_handler.go $sourceRoot/pkg/dashboard/uiserver/embedded_assets_handler.go
                chmod +w $sourceRoot/pkg/dashboard/uiserver/embedded_assets_handler.go
              ''
              else null;

            meta = {
              description = "Placement driver for TiKV";
              homepage = "https://github.com/tikv/pd";
              license = pkgs.lib.licenses.asl20;
              mainProgram = "pd-server";
            };
          });

        # PD control tool
        pd-ctl =
          pkgs.buildGoModule
          (commonModulesArgs
            // {
              #src = ./tools;
              src = ./tools;
              #sourceRoot = ./tools;
              #setSourceRoot = "sourceRoot=./tools";
              #prePatch = ''
              #  exit 1
              #'';
              patches = [
                #./0001-pd-ut.patch
              ];
              patchFlags = "-p1 -R";
              #postUnpack = ''
              #  pwd
              #  ls
              #  exit 1
              #  rm -rf pd-ctl/tests
              #'';
              pname = "pd-ctl";
              checkFlags = ["-skip=.*"];
              subPackages = [pdCtlGoPackage];
              meta = with pkgs.lib; {
                description = "PD control command line tool";
                homepage = "https://github.com/tikv/pd";
                license = licenses.asl20;
                mainProgram = "pd-ctl";
              };
              #env = {
              #  FAILPOINT_DISABLE = "$(find $PWD/ -type d | grep -vE \"\.git\" | xargs failpoint-ctl disable)";
              #};
            });

        # PD recovery tool
        pd-recover =
          pkgs.buildGoModule
          (commonModulesArgs
            // {
              pname = "pd-recover";
              subPackages = ["tools/pd-recover"];
              meta = with pkgs.lib; {
                description = "PD recovery tool";
                homepage = "https://github.com/tikv/pd";
                license = licenses.asl20;
                mainProgram = "pd-recover";
              };
            });

        # Benchmark tools
        pd-tso-bench = pkgs.buildGoModule {
          pname = "pd-tso-bench";
          inherit (pd-server) version src vendorHash;
          subPackages = ["tools/pd-tso-bench"];
          ldflags = ["-s" "-w"];
        };

        pd-api-bench = pkgs.buildGoModule {
          pname = "pd-api-bench";
          inherit (pd-server) version src vendorHash;
          subPackages = ["tools/pd-api-bench"];
          ldflags = ["-s" "-w"];
        };

        pd-heartbeat-bench = pkgs.buildGoModule {
          pname = "pd-heartbeat-bench";
          inherit (pd-server) version src vendorHash;
          subPackages = ["tools/pd-heartbeat-bench"];
          ldflags = commonLDflags ++ ["-s" "-w"];
        };

        # Utility tools
        regions-dump = pkgs.buildGoModule {
          pname = "regions-dump";
          inherit (pd-server) version src vendorHash;
          subPackages = ["tools/regions-dump"];
          ldflags = commonLDflags ++ ["-s" "-w"];
        };

        stores-dump = pkgs.buildGoModule {
          pname = "stores-dump";
          inherit (pd-server) version src vendorHash;
          subPackages = ["tools/stores-dump"];
          ldflags = commonLDflags ++ ["-s" "-w"];
        };

        # All tools combined
        all-tools = pkgs.symlinkJoin {
          name = "pd-tools";
          paths = [
            pd-ctl
            pd-recover
            pd-tso-bench
            pd-api-bench
            pd-heartbeat-bench
            regions-dump
            stores-dump
          ];
        };
      in {
        packages = {
          default = pd;
          inherit pd;
          inherit dashboard;
          inherit pd-server pd-ctl pd-recover;
          inherit pd-tso-bench pd-api-bench pd-heartbeat-bench;
          inherit regions-dump stores-dump;
          inherit dashboardArtifact;
          tools = all-tools;
          all = pkgs.symlinkJoin {
            name = "pd-all";
            paths = [pd-server all-tools];
          };
        };
        inherit commonLDflags;
        inherit currentTimeStr formattedTime;
        inherit pkgs;

        # Development shell
        devShells.default = pkgs.mkShell {
          buildInputs =
            devTools
            ++ buildInputs
            ++ [
              # Additional development dependencies
              pkgs.nodePackages.prettier
              pkgs.shellcheck
            ];

          shellHook = ''
            echo "🚀 PD Development Environment"
            echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
            echo "Go version: $(go version)"
            echo "golangci-lint version: $(golangci-lint version --format short 2>/dev/null || echo 'not found')"
            echo ""
            echo "Available commands:"
            echo "  make build          - Build pd-server, pd-ctl, pd-recover"
            echo "  make tools          - Build all tools"
            echo "  make test           - Run tests"
            echo "  make check          - Run static checks"
            echo "  nix build           - Build with Nix"
            echo "  nix build .#tools   - Build all tools with Nix"
            echo ""
            echo "To get vendorHash for flake.nix:"
            echo "  nix build .#pd-server 2>&1 | grep 'got:' | awk '{print \$2}'"
            echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

            # Set up Go environment
            export GOROOT="${pkgs.go}/share/go"
            export GOPATH="$HOME/go"
            export PATH="$GOPATH/bin:$PATH"

            # Set up project paths
            export PD_PKG="github.com/tikv/pd"
            export ROOT_PATH="$(pwd)"
            export BUILD_BIN_PATH="$ROOT_PATH/bin"

            # Create bin directory
            mkdir -p "$BUILD_BIN_PATH"
          '';

          # Environment variables for builds
          CGO_ENABLED = "0";
          GO111MODULE = "on";
        };

        # Apps for easy running
        apps = {
          pd-server = flake-utils.lib.mkApp {
            drv = pd-server;
          };
          pd-ctl = flake-utils.lib.mkApp {
            drv = pd-ctl;
          };
          pd-recover = flake-utils.lib.mkApp {
            drv = pd-recover;
          };
        };

        # Docker image
        dockerImage = pkgs.dockerTools.buildLayeredImage {
          name = "tikv/pd";
          tag = version;
          contents = [pd-server pkgs.cacert];
          config = {
            Cmd = ["${pd-server}/bin/pd-server"];
            ExposedPorts = {
              "2379/tcp" = {};
              "2380/tcp" = {};
            };
          };
        };

        #nixosModules = {
        #  pd = import ./pd-service.nix {pdPackage = pd-server;};
        #  default = self.nixosModules.pd;
        #};
        nixosModules = {
          pd = {
            config,
            lib,
            pkgs,
            ...
          }: let
            pdPackage = self.packages.${pkgs.system}.pd;
          in
            import ./pd-service.nix {inherit config lib pdPackage;};
          default = self.nixosModules.pd;
        };
      }
    )
    // {
      nixosConfigurations = let
        system = "x86_64-linux";
      in {
        vm = nixpkgs.lib.makeOverridable inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit inputs;
          };
          modules = [
            self.nixosModules."${system}".pd
            ./test-service.nix
          ];
        };
      };
    };
}
