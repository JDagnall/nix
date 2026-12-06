{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.serverAuthInterface = {...}: {
        key = "my/nixos/server-auth-interface";
        options = {
            my.servers.auth.enabled = lib.mkEnableOption "An authentication provider is present.";
        };
    };
    flake.modules.nixos.serverAuth = {config, ...}: {
        key = "my/nixos/server-auth";
        imports = with self.modules.nixos; [servers sops serverAuthInterface];
        options = {
            my.servers = {
                auth = {
                    type = lib.mkOption {
                        type = lib.types.enum ["authelia" "keycloak"];
                        description = "The type / name of the auth provider.";
                    };
                    host = lib.mkOption {
                        type = lib.types.str;
                        default = "localhost";
                        description = "Listen address.";
                    };
                    port = lib.mkOption {
                        type = lib.types.port;
                        description = "Port that the server runs on";
                    };
                    group = lib.mkOption {
                        type = lib.types.str;
                        default = "auth";
                        description = "The auth providers group. All auth providers should be in it.";
                    };
                    SSLCert = lib.mkOption {
                        type = lib.types.path;
                        description = "The auth providers SSL cert.";
                    };
                    defaultAccessLevel = lib.mkOption {
                        type = lib.types.str;
                        description = "The name of the default access level.";
                    };
                };
            };
        };
        config = let
            cfg = config.my.servers.auth;
        in {
            my.servers.auth.enabled = true;
            my.servers.serverOptions = {...}: {
                auth = {
                    forwardAuth = {
                        enable =
                            (lib.mkEnableOption ''
                                Whether to put this server behind an authentication layer if one exists using
                                the reverse proxy or some other means. This may be turned off if the service
                                already has an authentication protocol that is trusted, if the service does
                                not require authentication or if the service uses the authentication service
                                service as a OIDC privoder internally.
                            '')
                            // {default = true;};
                        hostNames = lib.mkOption {
                            type = with lib.types; listOf str;
                            default = config.my.servers.publicHostNames;
                            description = "The hostnames to forward auth for.";
                        };
                    };
                    accessLevel = lib.mkOption {
                        type = with lib.types; str;
                        description = ''
                            A string describing the access level / group required for
                            access to the service.
                        '';
                        default = config.my.servers.auth.defaultAccessLevel;
                    };
                    oidc = {
                        enable = lib.mkEnableOption ''
                            If the auth provider supports declrative registration of
                            OIDC clients, register this server as a client. This means
                            that a client ID and client secret must be provided.
                        '';
                        mkRedirectURIs = lib.mkOption {
                            type = with lib.types; nullOr (functionTo (listOf str));
                            default = null;
                            description = ''
                                A function, given a list of domains the server is served on
                                and the `auth.type` which return the allowed `redirect_uris`
                                for the given server.
                            '';
                        };
                    };
                };
            };
            assertions = lib.concatMap (server: [
                {
                    assertion = server.auth.oidc.enable -> (server.auth.oidc.mkRedirectURIs != null);
                    message = "`mkRedirectURIs` is required for all OIDC clients. For server : ${server.name}.";
                }
            ]) (lib.attrValues config.my.servers.servers);
            users.groups.${cfg.group} = {};

            sops.secrets = let
                oidcClients = lib.filter (server: server.auth.oidc.enable) (lib.attrValues config.my.servers.servers);
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/auth.yaml";
                    group = cfg.group;
                    mode = "0440";
                };
            in
                lib.mkMerge (lib.map (server: {
                        "auth/oidc/${server.name}/clientID" = secretCfg;
                        "auth/oidc/${server.name}/clientSecret" = secretCfg;
                        "auth/oidc/${server.name}/hashedClientSecret" = secretCfg;
                    })
                    oidcClients);
        };
    };
}
