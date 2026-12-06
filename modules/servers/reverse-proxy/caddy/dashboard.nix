{
    self,
    lib,
    ...
}: {
    # TODO: really needs to be spun out into its own thing, or replaced
    # with something else.
    flake.modules.nixos.caddyDashboard = {config, ...}: {
        key = "my/nixos/caddy-dashboard";
        imports = with self.modules.nixos; [caddy serverAuthInterface];
        options = {
            my.servers.caddyDashboard = {
                forwardAuth =
                    lib.mkEnableOption "Whether to forward auth for access to the dashboard."
                    // {
                        default = config.my.servers.auth.enabled;
                    };
                accessLevel = lib.mkOption {
                    type = lib.types.str;
                    description = "The access level for the dashboard.";
                    default = config.my.servers.auth.defaultAccessLevel;
                };
            };
        };
        config = let
            cfg = config.my.servers.caddyDashboard;
            authEnabled = config.my.servers.auth.enabled;
            default_http_path = "caddy/www";
            dashboardIcons = lib.filter (x: x.dashboardIcon.enable && x.reverseProxy.enable) (lib.attrValues config.my.servers.servers);

            # get a file extension
            getFileExt = path: let
                m = builtins.match ".*\\.([^./]+)$" path;
            in
                if m == null
                then ""
                else "." + builtins.head m;

            serverDetails = lib.mergeAttrsList (map (server: {
                    ${server.name} =
                        {
                            name = server.name;
                            icon = "./icons/${server.name}${getFileExt server.dashboardIcon.icon}";
                            domains = server.reverseProxy.hostNames;
                        }
                        // lib.optionalAttrs authEnabled {
                            accessLevel = server.auth.accessLevel or config.my.servers.auth.defaultAccessLevel;
                        };
                })
                dashboardIcons);
            serverDetailsJSONLink = {
                "${default_http_path}/caddy-dashboard-icons.json" = {
                    text = builtins.toJSON serverDetails;
                    user = config.services.caddy.user;
                    group = config.services.caddy.group;
                };
            };

            # grabs all the non-nix files from this directory + the json
            web_files = lib.fileset.toList (lib.fileset.fileFilter (file: !file.hasExt "nix") ./.);

            icon_links =
                map (server: {
                    "${default_http_path}/icons/${server.name}${getFileExt server.dashboardIcon.icon}" = {
                        source = server.dashboardIcon.icon;
                        user = config.services.caddy.user;
                        group = config.services.caddy.group;
                    };
                })
                dashboardIcons;

            web_file_links =
                map (x: {
                    "${default_http_path}/${baseNameOf x}" = {
                        source = x;
                        user = config.services.caddy.user;
                        group = config.services.caddy.group;
                    };
                })
                web_files;
        in {
            environment.etc = lib.mergeAttrsList (web_file_links ++ icon_links ++ [serverDetailsJSONLink]);
            my.servers.proxy.caddy.extraHandlers = [
                ({hostName, ...}: let
                    # could have an option as to whether forward auth should be on the dashboard
                    # but I can't think of a reason why it wouldnt
                    mkForwardAuth = config.my.servers.auth.caddyForwardAuthHandler or null;
                    # fake server attrs just for the access level
                    dashboardServer = {
                        host = "localhost";
                        port = 443;
                        auth.accessLevel = cfg.accessLevel;
                    };
                in ''
                    @dashboard host ${hostName}
                    handle @dashboard {
                        ${lib.optionalString authEnabled (mkForwardAuth {
                        inherit hostName;
                        server = dashboardServer;
                    })}
                        root /etc/caddy/www
                        templates {
                            mime text/html text/plain text/javascript
                        }
                        file_server
                    }
                '')
            ];
        };
    };
}
