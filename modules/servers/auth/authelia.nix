{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.authelia = {
        # pkgs,
        config,
        ...
    }: {
        imports = with self.modules.nixos; [serverAuth];
        options = let
            AccessRule = lib.types.submodule ({...}: {
                options = {
                    domain = lib.mkOption {
                        type = with lib.types; nullOr str;
                        default = null;
                        description = "A domain that the ACL applies to. One of `domain` or `domain_regex` must be set.";
                    };
                    domain_regex = lib.mkOption {
                        type = with lib.types; nullOr str;
                        default = null;
                        description = "Regex to match a domain that the ACL applies to. One of `domain` or `domain_regex` must be set.";
                    };
                    policy = lib.mkOption {
                        type = lib.types.enum ["one_factor" "two_factor" "deny" "bypass"];
                        description = "The policy of the ACL.";
                    };
                    subject = lib.mkOption {
                        type = with lib.types; nullOr (listOf (listOf str));
                        default = null;
                        description = ''
                            Access criteria, can be of three types: `user:`, `group:` `oauth2:client:`.
                            One of these types must prefix each value else the config will be invalid.
                            `null` matches all subjects. All elements of an entry must be true for the
                            entry to match.
                        '';
                    };
                    networks = lib.mkOption {
                        type = with lib.types; nullOr (listOf str);
                        default = null;
                        description = "IP addresses or network ranges which the ACL matches, `null` matches all networks.";
                    };
                    methods = lib.mkOption {
                        type = with lib.types; nullOr (listOf str);
                        default = null;
                        description = "HTTP methods that this ACL applies to. `null` means all.";
                    };
                    resources = lib.mkOption {
                        type = with lib.types; nullOr (listOf str);
                        default = null;
                        description = "Paths or path regex, that the ACL will match.";
                    };
                };
            });
            authorisationPolicyRule = lib.types.submodule ({...}: {
                options = {
                    policy = lib.mkOption {
                        type = lib.types.enum ["one_factor" "two_factor" "deny"];
                        description = "The policy of the ACL.";
                    };
                    subject = lib.mkOption {
                        type = with lib.types; nullOr (listOf str);
                        default = null;
                        description = ''
                            Access criteria, can be of three types: `user:`, `group:` `oauth2:client:`.
                            One of these types must prefix each value else the config will be invalid.
                            `null` matches all subjects.
                        '';
                    };
                    networks = lib.mkOption {
                        type = with lib.types; nullOr (listOf str);
                        default = null;
                        description = "IP addresses or network ranges which the ACL matches, `null` matches all networks.";
                    };
                };
            });
        in {
            my.servers.authelia = {
                accessRules = lib.mkOption {
                    type = with lib.types; listOf AccessRule;
                    description = "These are rules that define access to domains and also resources.";
                    default = [];
                    example = [
                        {
                            domain = ["sample.example.com"];
                            # can be one_factor. two_factor, deny, bypass
                            policy = "bypass";
                            # if not provided any network matches
                            networks = [
                                "192.168.0.0/24"
                            ];
                            # if the user matches a property, property can be: 'user:',
                            # 'group:' or 'oauth:client:'
                            subject = [
                                ["user:man"]
                                ["group:admin" "group:app"]
                            ];
                        }
                    ];
                };
                oidc = {
                    authorisationPolicies = lib.mkOption {
                        type = with lib.types;
                            attrsOf (submodule {
                                options = {
                                    default_policy = lib.mkOption {
                                        type = lib.types.enum ["one_factor" "two_factor" "deny" "bypass"];
                                        description = "The default if none of the other rules apply.";
                                    };
                                    rules = lib.mkOption {
                                        type = listOf authorisationPolicyRule;
                                        description = "The rules that apply to this policy";
                                    };
                                };
                            });
                        default = {};
                        description = ''
                            These a policies that apply to oidc clients. Defining an attribute with
                            the key of a server which is an oidc client will apply the policy to the client.
                        '';
                    };
                };
            };
        };
        config = let
            cfg = config.my.servers.authelia;
            serverCfg = config.my.servers.servers.authelia;
            authorisationPolicies =
                builtins.mapAttrs (_: policy: {
                    inherit (policy) default_policy;
                    rules = map (rule: lib.fiterAttrs (_: v: v != null) rule) policy.rules;
                })
                cfg.oidc.authorisationPolicies;
            accessRules = map (rule: lib.filterAttrs (_: v: v != null) rule) cfg.accessRules;
            adminGroup = "admin";
            serverClients = lib.filter (server: server.auth.oidc.enable) (lib.attrValues config.my.servers.servers);
            oidcEnabled = (lib.lists.length serverClients) > 0;
            instanceName = "authelia-${cfg.instanceName}";
        in {
            my.servers.auth = {
                type = "authelia";
                port = serverCfg.port;
                host = serverCfg.host;
                group = serverCfg.group;
                SSLCert = serverCfg.reverseProxy.SSLCert;
            };

            sops.secrets = let
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/authelia.yaml";
                    owner = serverCfg.user;
                };
            in {
                "${instanceName}/oidcHMACSecretKey" = secretCfg;
                "${instanceName}/jwkRSAPublic" = secretCfg;
                "${instanceName}/jwkRSAPrivate" = secretCfg;
            };

            services.authelia.instances.${cfg.instanceName} = {
                secrets = lib.mkIf oidcEnabled {
                    oidcHmacSecretFile = config.sops.secrets."${instanceName}/oidcHMACSecretKey".path;
                    oidcIssuerPrivateKeyFile = config.sops.secrets."${instanceName}/jwkRSAPrivate".path;
                };
                settings = {
                    access_control = {
                        rules = accessRules;
                    };
                    # can only create this block if there are clients
                    # otherwise according to authelia that is an error state
                    identity_providers = lib.mkIf oidcEnabled {
                        oidc = {
                            authorization_policies =
                                {
                                    "default" = {
                                        default_policy = "deny";
                                        rules = [
                                            {
                                                policy = "two_factor";
                                                subject = [
                                                    ["group:${adminGroup}"]
                                                ];
                                            }
                                        ];
                                    };
                                }
                                # create a default authorisation policy for each client that simply allows
                                # access for all members of the group specified in `accessLevel`
                                # null being admin, they are default and can be overridden
                                // (lib.genAttrs' serverClients (server:
                                    lib.nameValuePair server.name (lib.mkDefault {
                                        default_policy = "deny";
                                        rules = [
                                            {
                                                policy = "two_factor";
                                                subject = [
                                                    [
                                                        "group:${
                                                            if (server.auth.accessLevel != null)
                                                            then server.auth.accessLevel
                                                            else adminGroup
                                                        }"
                                                    ]
                                                ];
                                            }
                                        ];
                                    })))
                                // authorisationPolicies;
                            clients = let
                                mkClient = server: {
                                    client_id = "{{ secret \"${config.sops.secrets."auth/oidc/${server.name}/clientID".path}\" }}";
                                    client_secret = "{{ secret \"${config.sops.secrets."auth/oidc/${server.name}/hashedClientSecret".path}\" }}";
                                    client_name = server.name;
                                    # sector_identifier_uri = ; # probably dont want this
                                    public = false; # probably don't want public clients?
                                    redirect_uris = server.auth.oidc.mkRedirectURIs {
                                        inherit (config.my.server.auth) type;
                                        hostNames = config.my.servers.publicHostNames;
                                    };
                                    # request_uris = ; # dont think this is needed
                                    # audience = ; # using ACLs is probably sufficient
                                    # these are just what the clients can access from authelia
                                    # defaults necesary for most clients, and though
                                    # they may differ in what they require I do not see
                                    # them needing to be configured
                                    scopes = [
                                        "openid"
                                        "profile"
                                        "email"
                                        "groups"
                                    ];
                                    authorization_policy =
                                        if (authorisationPolicies ? server.name)
                                        then server.name
                                        else "default";
                                    # could specify custom lifespans but I do not see a need for it atm
                                    # lifespan = ;
                                    require_pkce = true; # probs always want pkce
                                    pkce_challenge_method = "S256";
                                };
                            in
                                map (server: mkClient server) serverClients;
                        };
                    };
                };
            };
            my.servers.auth.caddyForwardAuthHandler = {hostName, ...}: ''
                forward_auth https://${serverCfg.host}:${toString serverCfg.port} {
                    transport http {
                        tls
                        tls_trusted_ca_certs ${serverCfg.reverseProxy.SSLCert}
                    }

                    uri /api/authz/forward-auth
                    copy_headers Remote-User Remote-Groups Remote-Email Remote-Name

                    @unauthenticated status 401
                    handle_response @unauthenticated {
                        redir * https://${serverCfg.dns.subdomain}.${hostName}/oauth2/start?rd={scheme}://{host}{uri} 302
                    }
                }
            '';
            assertions =
                (lib.concatMap (rule: [
                        {
                            assertion = (rule.domain != null) || (rule.domain_regex != null);
                            message = "One of `domain` or `domain_regex` must be set for authelia ACL rules.";
                        }
                    ])
                    cfg.accessRules)
                ++ (lib.concatMap (name: policy:
                    lib.concatMap (rule: [
                        {
                            assetion = (rule.subject != null) || (rule.networks != null);
                            message = ''
                                One of `subject` or `networks` must be set for authelia
                                authrorisation policy rules. For policy: ${name}.
                            '';
                        }
                    ])
                    policy.rules) (lib.attrValues cfg.oidc.authorisationPolicies));
        };
    };
}
