{
  config,
  lib,
  pdPackage,
  ...
}: let
in {
  options.services.pd = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule ({
      name,
      config,
      ...
    }: {
      options = {
        enable = lib.mkEnableOption "PD (Placement Driver) service";

        advertiseClientUrls = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "The list of advertise URLs for the client to access PD";
        };

        advertisePeerUrls = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "The list of advertise URLs for other PD nodes (peers) to access a PD node";
        };

        clientUrls = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:2379";
          description = "The list of client URLs to be listened to by PD";
        };

        peerUrls = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:2380";
          description = "The list of peer URLs to be listened to by a PD node";
        };

        dataDir = lib.mkOption {
          type = lib.types.str;
          default = "/var/lib/pd/${name}";
          description = "The path to the data directory";
        };

        initialCluster = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "The initial cluster configuration for bootstrapping";
        };

        join = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Join the cluster dynamically";
        };

        name = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = "The human-readable unique name for this PD member";
        };

        logLevel = lib.mkOption {
          type = lib.types.str;
          default = "info";
          description = "The log level";
        };

        logFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "The log file";
        };

        configFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "The configuration file";
        };

        metricsAddr = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "The address of Prometheus Pushgateway";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "pd-${name}";
          description = "User under which PD service runs";
        };

        group = lib.mkOption {
          type = lib.types.str;
          default = "pd-${name}";
          description = "Group under which PD service runs";
        };
      };
    }));
    default = {};
    description = "PD (Placement Driver) service instances";
  };

  config = let
    enabledInstances = lib.filterAttrs (name: cfg: cfg.enable) config.services.pd;
  in
    lib.mkIf (enabledInstances != {}) {
      systemd.services =
        lib.mapAttrs' (
          name: cfg:
            lib.nameValuePair "pd-${name}" {
              description = "PD (Placement Driver) Service (${name})";
              after = ["network.target"];
              wantedBy = ["multi-user.target"];

              serviceConfig = {
                Type = "simple";
                ExecStart = lib.concatStringsSep " " ([
                    "${pdPackage}/bin/pd-server"
                    "--client-urls"
                    cfg.clientUrls
                    "--peer-urls"
                    cfg.peerUrls
                    "--data-dir"
                    cfg.dataDir
                    "--name"
                    cfg.name
                    "-L"
                    cfg.logLevel
                  ]
                  ++ lib.optional (cfg.advertiseClientUrls != "") "--advertise-client-urls ${cfg.advertiseClientUrls}"
                  ++ lib.optional (cfg.advertisePeerUrls != "") "--advertise-peer-urls ${cfg.advertisePeerUrls}"
                  ++ lib.optional (cfg.initialCluster != "") "--initial-cluster ${cfg.initialCluster}"
                  ++ lib.optional (cfg.join != "") "--join ${cfg.join}"
                  ++ lib.optional (cfg.logFile != null) "--log-file ${cfg.logFile}"
                  ++ lib.optional (cfg.configFile != null) "--config ${cfg.configFile}"
                  ++ lib.optional (cfg.metricsAddr != "") "--metrics-addr ${cfg.metricsAddr}");

                Restart = "on-failure";
                RestartSec = "10s";
                User = cfg.user;
                Group = cfg.group;
                RuntimeDirectory = "pd-${name}";
                StateDirectory = "pd-${name}";
                LimitNOFILE = 65536;
              };

              environment = {
              };
            }
        )
        enabledInstances;

      users.users =
        lib.mapAttrs' (
          name: cfg:
            lib.nameValuePair "pd-${name}" {
              isSystemUser = true;
              group = cfg.group;
              home = cfg.dataDir;
              createHome = true;
            }
        )
        enabledInstances;

      users.groups =
        lib.mapAttrs' (
          name: cfg:
            lib.nameValuePair "pd-${name}" {}
        )
        enabledInstances;
    };
}
