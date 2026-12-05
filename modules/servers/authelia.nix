{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.authelia = {config, ...}: let
    in {
        imports = with self.modules.nixos; [servers sops lldap smtpInterface];
        options = {
            my.servers.authelia = {
                instanceName = lib.mkOption {
                    type = lib.types.str;
                    description = "The name for the instance.";
                };
            };
        };
        config = let
            host = config.networking.hostName;
            cfg = config.my.servers.authelia;
            serverCfg = config.my.servers.servers.authelia;
            lldapServerCfg = config.my.servers.servers.lldap;
            smtpCfg = config.my.services.smtp;
            # require TLS for emails as their are gonna be OTP in there
            # although authelia does not allow us to specify a SSL cert here
            # so it will need to be added to the system trust store
            smtpEnabled =
                smtpCfg.enabled
                && ((smtpCfg.address or null) != null)
                && ((smtpCfg.SSLCert or null) != null);
            # reverseProxyEnabled = config.my.servers.reverseProxy.enable or false;
            instance = "authelia-${cfg.instanceName}";
        in {
            my.servers.servers.authelia = {
                port = 5586;
                user = instance;
                group = instance;
                reverseProxy = {
                    enable = true;
                    useSSL = true;
                    SSLCert = config.sops.secrets."${instance}/SSLCert".path;
                    # extraCaddyProxyCfg = ''
                    # '';
                };
                dns.enable = true;
                dashboardIcon = {
                    enable = true;
                    icon = builtins.fetchurl {
                        url = "https://cdn.jsdelivr.net/gh/selfhst/icons@main/svg/authelia.svg";
                        sha256 = "0119zg5bqyncj4wvby0pvyfh6n2wfgfwf5dglf57gw7f55qk8ncw";
                        name = "authelia.svg";
                    };
                };
                auth = {
                    forwardAuth.enable = false; # cannot forward auth to itself
                };
            };

            sops.secrets = let
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/authelia.yaml";
                    owner = serverCfg.user;
                };
            in {
                "${instance}/jwtSecret" = secretCfg;
                "${instance}/sessionSecret" = secretCfg;
                "${instance}/storageEncryptionKey" = secretCfg;
                "${instance}/SSLKey" = secretCfg;
                "${instance}/SSLCert" = secretCfg // {mode = "0444";}; # cert so can be world readable
                "${instance}/lldapPass" = secretCfg;
            };

            # cache
            services.redis.servers."${instance}" = {
                enable = true;
                port = 0; # disable TCP
                unixSocket = "/run/redis-${instance}/redis.sock";
                unixSocketPerm = 660;
            };
            # gives acces to the cache
            users.users.${serverCfg.user}.extraGroups = ["redis-${instance}"];

            # DB
            services.postgresql = {
                enable = true;
                ensureDatabases = ["${serverCfg.user}"];
                ensureUsers = [
                    {
                        name = "${serverCfg.user}";
                        ensureDBOwnership = true;
                    }
                ];
                # these are authentication rules 'peer' means it checks the OS user
                # against the db username
                # this essential means that only the authelia user can access the authelia DB
                # and only over unix socket
                authentication = lib.mkOrder 100 ''
                    # authelia DB: only the authelia role, over the socket
                    local ${serverCfg.user} ${serverCfg.user} peer
                    # everyone else is refused for this database
                    local ${serverCfg.user} all reject
                    host ${serverCfg.user} all 0.0.0.0/0 reject
                    host ${serverCfg.user} all ::/0 reject
                '';
            };

            # creating authelia's user in LLDAP
            my.servers.lldap.ensureUsers = [
                {
                    uid = serverCfg.user;
                    email = "${serverCfg.user}@${host}.local"; # just random
                    # allows authelia to manage users
                    groups = ["lldap_password_manager"];
                    passFile = config.sops.secrets."${instance}/lldapPass".path;
                }
            ];

            # these are the dependencies
            # TODO: if an SMTP server is added, add it here
            systemd.services."${instance}" = {
                # turn templating on it tries to turn it off if you do not use the modules
                # way of provisioning JWKs
                environment.X_AUTHELIA_CONFIG_FILTERS = lib.mkForce "template";
                requires = [
                    "redis-${instance}.service"
                    "lldap.service"
                    "postgresql.service"
                ];
            };
            # cannot specify to trust certs other than to add it to the system
            # trust store
            systemd.tmpfiles.settings."10-${instance}-needed-certs" =
                {
                    "/etc/ssl/certs/lldap.crt" = {
                        # symlink command
                        "L+" = {
                            mode = "0444";
                            argument = lldapServerCfg.reverseProxy.SSLCert;
                        };
                    };
                }
                // lib.optionalAttrs smtpEnabled {
                    "/etc/ssl/certs/localSmtp.crt" = {
                        # symlink command
                        "L+" = {
                            argument = smtpCfg.SSLCert;
                            mode = "0444";
                        };
                    };
                };

            # auth backend
            services.authelia.instances."${cfg.instanceName}" = {
                enable = true;
                name = cfg.instanceName;
                user = serverCfg.user;
                group = serverCfg.group;
                # settingsFiles = [];
                secrets = {
                    jwtSecretFile = config.sops.secrets."${instance}/jwtSecret".path;
                    sessionSecretFile = config.sops.secrets."${instance}/sessionSecret".path;
                    storageEncryptionKeyFile = config.sops.secrets."${instance}/storageEncryptionKey".path;
                };
                # environmentVariables = {};
                settings = {
                    theme = "dark";
                    telemetry.metrics.enabled = false;
                    log = {
                        level = "info";
                        format = "json"; # can be text
                        file_path = null; # systemd logs.
                        # keep_stdout = true; # log to stdout anyway
                    };
                    default_2fa_method = "totp";
                    server = {
                        address = "tcp://${serverCfg.host}:${toString serverCfg.port}";
                        tls = {
                            # this is how you template multiuline values in authelia
                            # the indentation level is 6 because it is 2 indents deep + 1 for
                            # the multi line value, assuming the indentation is 2 spaces of course
                            certificate = config.sops.secrets."${instance}/SSLCert".path;
                            key = config.sops.secrets."${instance}/SSLKey".path;
                            client_certificates = [];
                        };
                        # headers = {
                        #     csp_template
                        #     trusted_proxies = {
                        #         enable = reverseProxyEnabled;
                        #         networks = lib.optional reverseProxyEnabled config.my.servers.reverseProxy.host;
                        #         walk_x_forwardedc_for = true;
                        #     };
                        # };
                    };
                    totp = {
                        # what is shown in authenticator apps as the issuer
                        # of the totp
                        issuer = instance;
                    };
                    webauthn = {
                        disable = false;
                        enable_passkey_login = false;
                    };
                    duo_api = {
                        disable = true; # probably not worth the trouble
                    };
                    authentication_backend = {
                        password_reset = {
                            disable = false;
                        };
                        password_change = {
                            disable = false;
                        };
                        ldap = rec {
                            address = "ldaps://${lldapServerCfg.ldapHost}:${toString lldapServerCfg.ldapsPort}";
                            implementation = "lldap";
                            base_dn = lldapServerCfg.ldapBaseDN;
                            user = "UID=${serverCfg.user},OU=people,${base_dn}";
                            password = "{{ secret \"${config.sops.secrets."${instance}/lldapPass".path}\" }}";
                            # start_tls = true;
                        };
                        # supposedly this is only for dev environments
                        # file = {};
                    };
                    password_policy = {
                        zxcvbn = {
                            enabled = true;
                            min_score = 3;
                        };
                    };
                    access_control = {
                        default_policy = "deny";
                    };
                    session = {
                        redis = {
                            host = "/run/redis-${instance}/redis.sock";
                            username = serverCfg.user;
                            # password = "";
                            database_index = 0; # the redis db index;
                        };
                        # module provisions secret
                        # secret  = '';
                        cookies = let
                            mkCookieCfg = hostname: {
                                name = "${instance}-${hostname}";
                                domain = hostname;
                                authelia_url = "https://${serverCfg.dns.subdomain}.${hostname}";
                                default_redirection_url = "https://${hostname}";
                            };
                        in
                            map (hostname: mkCookieCfg hostname) config.my.servers.publicHostNames;
                        # these are default values for cookies
                        name = instance;
                        # the sites the cookies apply to. Definetly want it set to lax
                        same_site = "lax";
                        inactivity = "10 minutes"; # inactivity sessions expiry, if remember me is not clicked
                        expiration = "1 hour"; # sessions expiry if remember me is not clicked
                        remember_me = "1 month"; # session expiry if remember me is clicked
                    };
                    regulation = {
                        # max retries before user is banned
                        max_retries = 5;
                        ban_time = "5 minutes";
                    };
                    storage = {
                        # encryption_key = ;# module handles this
                        # local = { path = ""; };# sqlite databse
                        # mysql = {};
                        postgres = {
                            address = "unix:///var/run/postgresql";
                            database = serverCfg.user;
                            schema = "public";
                            username = serverCfg.user;
                        };
                    };
                    # TODO: I can do this if there is an email server / sendmail configured
                    notifier = {
                        disable_startup_check = false;
                        # useless
                        filesystem = lib.mkIf (!smtpEnabled) {
                            filename = "/var/lib/${instance}/notifications.txt";
                        };
                        smtp = lib.optionalAttrs smtpEnabled {
                            address = smtpCfg.address;
                            sender = "Authelia <authelia@${smtpCfg.domain}>";
                            # identifier = "localhost";
                            subject = "[Authelia] {title}";
                            disable_require_tls = false;
                            disable_html_emails = false;
                        };
                    };
                    # identity_providers = {
                    #     oidc = {
                    #         # signs the JWT, module fills in both of these
                    #         hmac_secret = "{{ secret \"${config.sops.secrets."authleia/oidcHMACSecretKey".path}\" }}";
                    #         # list of JSON web keys, for many different algorithms,
                    #         # at least one must be RSA
                    #         jwks = []; # JWT is a JSON web token, JWK's sign them
                    #         cors = {
                    #             # List of endpoints in addition to the metadata endpoints to permit cross-origin requests on.
                    #             endpoints = [];
                    #         };
                    #         # default lifespans of token types, these are defaults, can be configured per client
                    #         lifespans = {
                    #             access_token = "1 hour";
                    #             authorize_code = "1 minute";
                    #             id_token = "1 hour";
                    #             refresh_token = "90 minutes";
                    #             # maximum lifespan of the refresh tokens  0 means no maximum.
                    #             refresh_token_maximum = 0;
                    #         };
                    #     };
                    # };
                };
            };
        };
    };
}
