{
    self,
    lib,
    ...
}: {
    flake.modules.nixos.reverseProxy = {config, ...}: {
        key = "my/nixos/servers/proxy";
        imports = with self.modules.nixos; [servers];
        options = {
            my.servers = {
                reverseProxy = {
                    type = lib.mkOption {
                        type = lib.types.enum ["caddy"];
                        description = "The type of reverse proxy.";
                    };
                    host = lib.mkOption {
                        type = lib.types.str;
                        default = "localhost";
                        description = "Listen address.";
                    };
                    port = lib.mkOption {
                        type = lib.types.port;
                        description = "Port that the server runs on. For HTTPS most likely.";
                        default = 443;
                    };
                    group = lib.mkOption {
                        type = lib.types.str;
                        default = "rproxy";
                        description = ''
                            The group all reverse proxies should be in, for giving
                            access to certificates, etc.
                        '';
                    };
                };
            };
        };
        config = let
            cfg = config.my.servers.reverseProxy;
            serversCfg = config.my.servers;
        in {
            users.groups."${cfg.group}" = {};
            my.servers.serverOptions = {config, ...}: {
                reverseProxy = {
                    enable = lib.mkEnableOption "Reverse proxy this server.";
                    port = lib.mkOption {
                        type = lib.types.port;
                        default = config.port;
                        description = "Port to reverse proxy to.";
                    };
                    hostNames = lib.mkOption {
                        description = "The hostname names to create a reverse proxy for";
                        default = serversCfg.publicHostNames;
                        type = with lib.types; listOf str;
                    };
                    useSSL = lib.mkEnableOption ''
                        Whether to use SSL for communication internally between
                        the client and the proxy.
                    '';
                    SSLCert = lib.mkOption {
                        type = with lib.types; nullOr path;
                        default = null;
                        description = "The SSL cert to trust for this server.";
                    };
                };
            };
            assertions = lib.concatMap (server: [
                {
                    assertion = server.reverseProxy.useSSL -> server.reverseProxy.SSLCert != null;
                    message = "If SSL is enabled for the reverse proxy, a SSL cert must be specified, for server ${server.name}.";
                }
            ]) (lib.attrValues config.my.servers.servers);
        };
    };
}
