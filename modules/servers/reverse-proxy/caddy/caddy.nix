# This config specifically is just for reverse proxying servers defined as servers
# If I want to do anything else with caddy I would split this up into a general
# caddy module, that just creates the servers, one for the reverse proxying and
# another for whatever the new thing is.
{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.caddy = {
        pkgs,
        config,
        ...
    }: let
        cfg = config.my.servers.proxy.caddy;
        # default route http server location
        # relative to /etc
    in {
        key = "my/nixos/caddy";
        imports = with self.modules.nixos; [servers reverseProxy sops serverAuthInterface];
        options.my = {
            servers.proxy.caddy = {
                email = lib.mkOption {
                    description = "Email to use for the acme certificates.";
                    type = lib.types.nullOr lib.types.str;
                    default = null;
                };
                rootCACert = lib.mkOption {
                    description = ''
                        The root certificate for caddy's internal TLS. The key must be
                        provided in sops.
                    '';
                    type = lib.types.str;
                };
                hostNameTLSConfig = lib.mkOption {
                    type = with lib.types; attrsOf str;
                    description = ''
                        String to put into a `tls` block for the hostname.
                        Key must exactly match the hostname.
                    '';
                    default = {};
                };
                extraHandlers = let
                    # this type is necesary as it only accepts one definition
                    # and thus does not strip `mkOrder` on merge
                    handlerFn = lib.mkOptionType {
                        name = "handlerFn";
                        description = "Returns a string representing a caddy handler.";
                        check = lib.isFunction;
                        merge = lib.mergeOneOption;
                    };
                in
                    lib.mkOption {
                        description = ''
                            Functions that take a hostname and return a caddy handler
                            in the form of a string. Will be added to all virtualhosts
                            in `config.my.servers.publicHostNames`. If the handler is
                            only for specific hostnames, add a check and return "" if
                            the hostname does not match.
                        '';
                        type = with lib.types; listOf handlerFn;
                        default = [];
                    };
            };
        };
        config = {
            my.servers.reverseProxy = {
                type = "caddy";
                host = "localhost";
                port = 443;
                group = "caddy";
            };

            sops.secrets = let
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/caddy.yaml";
                    owner = "caddy";
                    mode = "0400";
                };
            in {
                "caddy/rootCAKey" = secretCfg;
            };
            # trust caddy's root CA
            security.pki.certificates = [
                cfg.rootCACert
            ];
            # caddy wants it for certificate stuff
            environment.systemPackages = with pkgs; [nss];
            services.caddy = {
                enable = true;
                openFirewall = true;
                email = cfg.email;
                # acmeCA = "https://acme-v02.api.letsencrypt.org/directory";
                # dataDir = ;
                enableReload = false;
                # environmentFile = ; # sops
                extraConfig = "";

                # specify caddy's root CA
                globalConfig = ''
                    pki {
                        ca local {
                            name "Orion Caddy Root CA"
                            root {
                                cert ${pkgs.writeText "caddy-root-CA-cert.crt" cfg.rootCACert}
                                key ${config.sops.secrets."caddy/rootCAKey".path}
                            }
                        }
                    }
                '';
                user = "caddy";
                group = "caddy";
                # httpPort = ;
                # httpsPort = ;
                # logDir = ;
                # settings = {};
                virtualHosts = let
                    activeSubdomainServers = lib.filter (x: x.reverseProxy.enable) (lib.attrValues config.my.servers.servers);
                    mkServerSSL = server: ''
                        transport http {
                            tls
                            tls_trusted_ca_certs ${server.reverseProxy.SSLCert}
                        }
                    '';
                    forwardAuthEnabled = server: hostName:
                        (config.my.servers.auth.enabled)
                        && (server.auth.forwardAuth.enable or false)
                        && (lib.elem hostName (server.auth.forwardAuth.hostNames or []));
                    mkForwardAuth = config.my.servers.auth.caddyForwardAuthHandler or null;
                    mkServerHandler = server: hostName: ''
                        @${server.name} host ${server.dns.subdomain}.${hostName}
                        handle @${server.name} {
                            ${lib.optionalString (forwardAuthEnabled server hostName) (mkForwardAuth {inherit hostName server;})}
                            reverse_proxy ${
                            if server.reverseProxy.useSSL
                            then "https://"
                            else "http://"
                        }localhost:${toString server.port} {
                                ${lib.optionalString server.reverseProxy.useSSL (mkServerSSL server)}
                                ${server.reverseProxy.extraCaddyProxyCfg or ""}
                            }
                            ${server.reverseProxy.extraSubDomainCfg or ""}
                        }
                    '';
                    mkTLSBlock = TLSCfg: ''
                        tls {
                            ${TLSCfg}
                        }
                    '';
                    mkHostname = hostName: let
                        servers = lib.filter (server: (lib.lists.elem hostName server.reverseProxy.hostNames)) activeSubdomainServers;
                    in {
                        # this is a lines type, so I can user mkOrder to decide the handlers
                        # order which can be important in caddy files
                        extraConfig = lib.mkMerge ([
                                # wants to go somewhere at the bottom because it is the fallthrough case
                                (lib.mkOrder 1500
                                    ''
                                        handle {
                                            abort
                                        }
                                    '')
                            ]
                            # make the server handlers, these have default prio
                            ++ (map (server: mkServerHandler server hostName) servers)
                            # extra handlers can set their prio in the function
                            ++ (map (handler: handler {inherit hostName;}) cfg.extraHandlers)
                            # tls config goes near or a the top
                            ++ (
                                lib.optional
                                (cfg.hostNameTLSConfig ? ${hostName})
                                (lib.mkOrder 500 (mkTLSBlock cfg.hostNameTLSConfig.${hostName}))
                            ));
                        serverAliases = [hostName]; # the actual hostname without the wildcard. Is important for TLS
                    };
                in
                    lib.genAttrs' config.my.servers.publicHostNames
                    (hostName: lib.nameValuePair "*.${hostName}" (mkHostname hostName));
            };
        };
    };

    # the way caddy handles authentication providers is to use the `forward_auth`
    # directive this can be tacked at the top of handlers
    flake.modules.nixos.serverAuth = {config, ...}: {
        key = "my/nixos/server-auth/caddy";
        imports = with self.modules.nixos; [servers];
        options = {
            my.servers.auth = {
                caddyForwardAuthHandler = lib.mkOption {
                    default = null;
                    type = with lib.types; nullOr (functionTo str);
                    description = ''
                        A function to create a forward_auth directive inside
                        a handler. Will place the directive at the top of the
                        handler. Function will be passed at least the server name.
                    '';
                };
            };
        };
        config = let
            cfg = config.my.servers.auth;
        in {
            assertions = [
                {
                    assertion = (cfg.type != null) -> (cfg.caddyForwardAuthHandler != null);
                    message = "A Handler forward auth function must be specified if a authentication provider is set.";
                }
            ];
        };
    };
}
