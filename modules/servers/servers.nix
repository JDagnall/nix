# Servers in this repo are supposed to be services that are intended to be
# `forwarded`, meaning externally accessible whether just on the local network
# or otherwise. And thus each `server` defines its port and access and how it
# wants be forwarded (rev proxy, subdomain, etc)
{
    # self,
    lib,
    ...
}: {
    flake.modules.nixos.servers = {config, ...}: let
        cfg = config.my.servers;
    in {
        key = "my/nixos/servers";
        # imports = with self.modules.nixos; [];
        options.my = {
            servers = {
                publicHostNames = lib.mkOption {
                    type = with lib.types; listOf str;
                    description = ''
                        The public hostnames that identify this device.
                        Some servers will need this for security purposes.
                    '';
                    default = [];
                };
                serverOptions = lib.mkOption {
                    internal = true;
                    default = {...}: {};
                    type = with lib.types; functionTo attrs;
                    description = "Options to add to the server submodule.";
                };
                servers = lib.mkOption {
                    type = lib.types.attrsOf (lib.types.submodule ({name, ...} @ args: {
                        freeformType = lib.types.attrsOf lib.types.anything;
                        options =
                            {
                                name = lib.mkOption {
                                    type = lib.types.str;
                                    default = name;
                                };
                                host = lib.mkOption {
                                    type = lib.types.str;
                                    default = "localhost";
                                    description = "Listen address.";
                                };
                                # should maybe be a list?
                                port = lib.mkOption {
                                    type = lib.types.port;
                                    description = "Port that the server runs on";
                                };
                                user = lib.mkOption {
                                    type = lib.types.nullOr lib.types.str;
                                    description = "The user that this server runs under.";
                                };
                                group = lib.mkOption {
                                    type = lib.types.nullOr lib.types.str;
                                    description = "The group that this server runs under.";
                                };
                                openFirewall = lib.mkOption {
                                    type = lib.types.bool;
                                    description = "Whether to open this servers port.";
                                    default = false;
                                };
                                dashboardIcon = {
                                    enable = lib.mkEnableOption "Make a dashboard icon / link for the server if one exists.";
                                    icon = lib.mkOption {
                                        # could allow urls here but I can't really think when that would be necesary
                                        type = with lib.types; nullOr path;
                                        default = null;
                                        description = ''
                                            The Icon for the server, should probably be grabbed with fetchurl.
                                        '';
                                    };
                                };
                            }
                            // (cfg.serverOptions args);
                    }));
                };
            };
        };
        config = {
            assertions = lib.concatMap (server: [
                {
                    assertion = (server.user != null) -> (server.group != null);
                    message = "All users need a group, so servers may not be declared without one if they have a user, for server ${server.name}.";
                }
            ]) (lib.attrValues cfg.servers);
            # ensure all users and groups exist
            users = let
                servers = lib.attrValues config.my.servers.servers;
            in {
                users =
                    lib.genAttrs'
                    (lib.unique (lib.filter (user: user != null) (lib.map (server: server.user) servers)))
                    (user:
                        lib.nameValuePair user {
                            isSystemUser = lib.mkDefault true;
                            group = lib.mkDefault user;
                        });
                groups =
                    lib.genAttrs'
                    (lib.unique (lib.filter (group: group != null) (lib.map (server: server.group) servers)))
                    (group: lib.nameValuePair group {});
            };
        };
    };
}
