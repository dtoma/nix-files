{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.workstation.observability;
  hasRemote = cfg.remoteGateway != null;

  obsCli = pkgs.writeShellApplication {
    name = "obs";
    runtimeInputs = with pkgs; [
      coreutils
      systemd
    ];
    text = ''
      STACK_UNITS=(
        prometheus-node-exporter.service
        opentelemetry-collector.service
        prometheus.service
        loki.service
        grafana.service
      )
      ${lib.optionalString cfg.enableTempo ''
        STACK_UNITS+=(tempo.service)
      ''}

      ALL_UNITS=("''${STACK_UNITS[@]}")
      ${lib.optionalString cfg.enableOpenSnitch ''
        ALL_UNITS+=(opensnitchd.service)
      ''}

      case "''${1:-status}" in
        status)
          printf "%-34s %-10s %s\n" "UNIT" "STATE" "MEMORY"
          for u in "''${ALL_UNITS[@]}"; do
            state="$(systemctl is-active "$u" 2>/dev/null || true)"
            mem="$(systemctl show -p MemoryCurrent --value "$u" 2>/dev/null || true)"
            if [[ "$mem" =~ ^[0-9]+$ && "$mem" -lt 18446744073709551615 ]]; then
              mem_h="$(( mem / 1024 / 1024 )) MiB"
            else
              mem_h="-"
            fi
            printf "%-34s %-10s %s\n" "$u" "$state" "$mem_h"
          done
          echo ""
          echo "Grafana: http://127.0.0.1:${toString cfg.grafanaPort}"
          ;;
        start)
          sudo systemctl start "''${STACK_UNITS[@]}"
          echo "Local observability stack started: http://127.0.0.1:${toString cfg.grafanaPort}"
          ;;
        stop)
          sudo systemctl stop "''${STACK_UNITS[@]}"
          echo "Local observability stack paused."
          ;;
        url)
          echo "http://127.0.0.1:${toString cfg.grafanaPort}"
          ;;
        *)
          cat <<'EOF'
      Usage:
        obs status   # Show local OTel/LGTM + OpenSnitch states & RAM usage
        obs start    # Start on-demand local OTel/LGTM stack
        obs stop     # Stop local OTel/LGTM stack (OpenSnitch stays running)
        obs url      # Print local Grafana URL
      EOF
          exit 1
          ;;
      esac
    '';
  };
in
{
  options.workstation.observability = {
    enable = lib.mkEnableOption "Local localhost-only OpenTelemetry + Prometheus + Loki + Grafana stack" // {
      default = true;
    };

    autoStartStack = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Start the heavy local OTel/Prometheus/Loki/Grafana (and optional Tempo) daemons at boot.
        Keep false on laptops to save ~500 MiB RAM & battery; run `obs start` / `obs stop` on demand.
        OpenSnitch eBPF flow logging still starts at boot when `enableOpenSnitch = true`.
      '';
    };

    enableOpenSnitch = lib.mkEnableOption "OpenSnitch eBPF per-process outbound connection monitor (silent allow/log -> journald -> Loki)" // {
      default = true;
    };

    grafanaPort = lib.mkOption {
      type = lib.types.port;
      default = 3001;
      description = "Localhost port for Grafana UI (always bound strictly to 127.0.0.1).";
    };

    retentionDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 7;
      description = "Local metrics & log retention in days (keeps laptop NVMe usage compact).";
    };

    enableTempo = lib.mkEnableOption "Enable local Grafana Tempo (:3200 / :4417) for testing OTel/OpenFeature traces locally" // {
      default = false;
    };

    remoteGateway = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "nuc.tailnet.ts.net:4317";
      description = ''
        Optional central homelab OTel Collector OTLP gRPC endpoint. When set, metrics and logs
        are dual-exported both locally (works offline while traveling) and to the homelab NUC.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Log refused inbound connections on hotel/travel Wi-Fi so they show up in the Network & Firewall dashboard.
    networking.firewall.logRefusedConnections = true;

    # Per-process outbound network visibility via OpenSnitch eBPF in silent monitor/log mode:
    # Allows traffic without interrupting travel UX while logging every `process -> dst_ip:port`
    # via RFC5424 syslog -> journald -> OTel Collector -> Loki/Grafana. Run `opensnitch-ui` anytime
    # for live inspection or interactive rules.
    services.opensnitch = lib.mkIf cfg.enableOpenSnitch {
      enable = true;
      settings = {
        DefaultAction = "allow";
        DefaultDuration = "once";
        InterceptUnknown = false;
        ProcMonitorMethod = "ebpf";
        Firewall = "nftables";
        LogLevel = 2;
        Server = {
          LogFile = "/dev/stdout";
          Loggers = [
            {
              Name = "syslog";
              Format = "rfc5424";
              Tag = "opensnitch-flow";
            }
          ];
        };
      };
    };

    # Rich hardware, battery, thermal, Wi-Fi, and systemd metrics on localhost only (scraped by OTel Collector).
    services.prometheus.exporters.node = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9100;
      enabledCollectors = [
        "systemd"
        "processes"
        "wifi"
      ];
    };

    # Local OpenTelemetry Collector (mirrors homelab gateway architecture for safe local testing).
    services.opentelemetry-collector = {
      enable = true;
      package = pkgs.opentelemetry-collector-contrib;
      validateConfigFile = true;

      settings = {
        receivers = {
          otlp = {
            protocols = {
              grpc.endpoint = "127.0.0.1:4317";
              http.endpoint = "127.0.0.1:4318";
            };
          };

          prometheus = {
            config = {
              scrape_configs = [
                {
                  job_name = "node_exporter";
                  scrape_interval = "15s";
                  static_configs = [ { targets = [ "127.0.0.1:9100" ]; } ];
                }
              ];
            };
          };

          journald = {
            directory = "/var/log/journal";
            priority = "info";
          };
        };

        processors = {
          memory_limiter = {
            check_interval = "5s";
            limit_mib = 128;
            spike_limit_mib = 32;
          };

          batch = {
            send_batch_size = 512;
            timeout = "5s";
          };

          "resource/local" = {
            attributes = [
              {
                key = "host.name";
                value = config.networking.hostName;
                action = "insert";
              }
              {
                key = "deployment.environment.name";
                value = "workstation";
                action = "insert";
              }
              {
                key = "service.name";
                value = "systemd-journal";
                action = "insert";
              }
            ];
          };
        };

        exporters = {
          # All local OTLP exporters stay strictly on 127.0.0.1 loopback (no network exposure).
          "otlphttp/prometheus" = {
            endpoint = "http://127.0.0.1:9090/api/v1/otlp";
            tls.insecure = true;
          };

          "otlphttp/loki" = {
            endpoint = "http://127.0.0.1:3100/otlp";
            tls.insecure = true;
          };
        }
        // lib.optionalAttrs cfg.enableTempo {
          "otlp/tempo" = {
            endpoint = "127.0.0.1:4417";
            tls.insecure = true;
          };
        }
        // lib.optionalAttrs hasRemote {
          # Assumes Tailscale/WireGuard encrypted tunnel; upgrade to mTLS once internal PKI is live.
          "otlp/homelab" = {
            endpoint = cfg.remoteGateway;
            tls.insecure = true;
            sending_queue = {
              enabled = true;
              queue_size = 1000;
            };
            retry_on_failure.enabled = true;
          };
        };

        service = {
          pipelines = {
            metrics = {
              receivers = [
                "otlp"
                "prometheus"
              ];
              processors = [
                "memory_limiter"
                "resource/local"
                "batch"
              ];
              exporters = [ "otlphttp/prometheus" ] ++ lib.optional hasRemote "otlp/homelab";
            };

            logs = {
              receivers = [
                "otlp"
                "journald"
              ];
              processors = [
                "memory_limiter"
                "resource/local"
                "batch"
              ];
              exporters = [ "otlphttp/loki" ] ++ lib.optional hasRemote "otlp/homelab";
            };
          }
          // lib.optionalAttrs (cfg.enableTempo || hasRemote) {
            traces = {
              receivers = [ "otlp" ];
              processors = [
                "memory_limiter"
                "batch"
              ];
              exporters =
                lib.optional cfg.enableTempo "otlp/tempo" ++ lib.optional hasRemote "otlp/homelab";
            };
          };
        };
      };
    };

    systemd.services.opentelemetry-collector.serviceConfig.SupplementaryGroups = [
      "systemd-journal"
    ];

    # Local Prometheus receiving OTLP metrics (strictly 127.0.0.1).
    services.prometheus = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9090;
      retentionTime = "${toString cfg.retentionDays}d";
      extraFlags = [
        "--web.enable-otlp-receiver"
        "--web.enable-remote-write-receiver"
      ];
    };

    # Local Loki 3.x receiving OTLP journald & app logs (strictly 127.0.0.1).
    services.loki = {
      enable = true;
      configuration = {
        auth_enabled = false;
        server = {
          http_listen_address = "127.0.0.1";
          http_listen_port = 3100;
        };
        common = {
          ring = {
            instance_addr = "127.0.0.1";
            kvstore.store = "inmemory";
          };
          replication_factor = 1;
          path_prefix = "/var/lib/loki";
        };
        schema_config.configs = [
          {
            from = "2026-01-01";
            store = "tsdb";
            object_store = "filesystem";
            schema = "v13";
            index = {
              prefix = "index_";
              period = "24h";
            };
          }
        ];
        compactor = {
          working_directory = "/var/lib/loki/compactor";
          compaction_interval = "10m";
          retention_enabled = true;
          delete_request_store = "filesystem";
        };
        limits_config = {
          retention_period = "${toString (cfg.retentionDays * 24)}h";
          allow_structured_metadata = true;
          otlp_config.resource_attributes.attributes_config = [
            {
              action = "index_label";
              attributes = [ "host.name" ];
            }
          ];
        };
      };
    };

    # Optional local Grafana Tempo for testing distributed traces & OpenFeature flagd locally.
    services.tempo = lib.mkIf cfg.enableTempo {
      enable = true;
      settings = {
        server = {
          http_listen_address = "127.0.0.1";
          http_listen_port = 3200;
          grpc_listen_address = "127.0.0.1";
          grpc_listen_port = 9095;
        };
        distributor.receivers.otlp.protocols.grpc.endpoint = "127.0.0.1:4417";
        storage.trace = {
          backend = "local";
          wal.path = "/var/lib/tempo/wal";
          local.path = "/var/lib/tempo/blocks";
        };
        compactor.compaction.block_retention = "${toString (cfg.retentionDays * 24)}h";
      };
    };

    # Localhost-only Grafana with instant read-only Viewer access (no CSRF write risk, no secrets in Git)
    # and declaratively provisioned dashboards from ./dashboards/.
    services.grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "127.0.0.1";
          http_port = cfg.grafanaPort;
          domain = "127.0.0.1";
        };
        security.secret_key = "$__file{/var/lib/grafana/secret_key}";
        "auth.anonymous" = {
          enabled = true;
          org_name = "Main Org.";
          org_role = "Viewer";
        };
        analytics = {
          reporting_enabled = false;
          check_for_updates = false;
        };
        dashboards.default_home_dashboard_path = "${./dashboards}/workstation-hardware.json";
      };

      provision = {
        enable = true;
        datasources.settings.datasources =
          [
            {
              name = "Prometheus";
              uid = "prometheus";
              type = "prometheus";
              url = "http://127.0.0.1:9090";
              isDefault = true;
            }
            {
              name = "Loki";
              uid = "loki";
              type = "loki";
              url = "http://127.0.0.1:3100";
            }
          ]
          ++ lib.optional cfg.enableTempo {
            name = "Tempo";
            uid = "tempo";
            type = "tempo";
            url = "http://127.0.0.1:3200";
            jsonData = {
              nodeGraph.enabled = true;
              tracesToLogsV2 = {
                datasourceUid = "loki";
                filterByTraceID = true;
              };
            };
          };

        dashboards.settings.providers = [
          {
            name = "Workstation Dashboards";
            type = "file";
            options.path = ./dashboards;
          }
        ];
      };
    };

    # Workaround: NixOS 26.05 removed Grafana's default secret_key (eval fails without a value).
    # Auto-generate a host-local key before Grafana starts so `$__file{...}` works with zero secrets in Git.
    systemd.services.grafana.preStart = lib.mkBefore ''
      if [ ! -s /var/lib/grafana/secret_key ]; then
        umask 077
        ${pkgs.openssl}/bin/openssl rand -hex 32 > /var/lib/grafana/secret_key
      fi
    '';

    # Override NixOS's default multi-user.target wantedBy on heavy LGTM services when autoStartStack = false
    # so they stay stopped at boot (~500 MiB RAM & battery saved) until explicitly started via `obs start`.
    # OpenSnitch remains enabled at boot for passive eBPF flow logging into journald.
    systemd.services.prometheus-node-exporter.wantedBy = lib.mkIf (!cfg.autoStartStack) (lib.mkForce [ ]);
    systemd.services.opentelemetry-collector.wantedBy = lib.mkIf (!cfg.autoStartStack) (lib.mkForce [ ]);
    systemd.services.prometheus.wantedBy = lib.mkIf (!cfg.autoStartStack) (lib.mkForce [ ]);
    systemd.services.loki.wantedBy = lib.mkIf (!cfg.autoStartStack) (lib.mkForce [ ]);
    systemd.services.grafana.wantedBy = lib.mkIf (!cfg.autoStartStack) (lib.mkForce [ ]);
    systemd.services.tempo.wantedBy = lib.mkIf (cfg.enableTempo && !cfg.autoStartStack) (lib.mkForce [ ]);

    environment.systemPackages = [ obsCli ] ++ lib.optional cfg.enableOpenSnitch pkgs.opensnitch-ui;
  };
}
