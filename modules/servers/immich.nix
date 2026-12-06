{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.immich = {config, ...}: let
        cfg = config.my.servers.immich;
    in {
        imports = with self.modules.nixos; [servers gpu sops serverAuthInterface];
        options = {
            my.servers.immich = {
                enableHarwareAcceleration = lib.mkEnableOption "Enable GPU acceleration." // {default = config.my.hardware.gpu.type != null;};
                dataDir = lib.mkOption {
                    type = lib.types.path;
                    default = "/var/lib/immich";
                };
                oidcIssuerURL = lib.mkOption {
                    type = with lib.types; nullOr str;
                    description = ''
                        For some reason immich can only accept one issuer URL for OIDC auth.
                        So it cannot accept OIDC auth for multiple domains. This does not
                        necesarily break multiple domain setups, but it might. If it is possible
                        to to select an issuer URL that all clients can access, then it will not
                        break and immich can be served on multiple domains as normal. The authentication
                        will still be issued for the domain that immich is being accessed on.
                    '';
                    default = null;
                };
            };
        };
        config = let
            # config for the authentication client if one exists
            authCfg = config.my.servers.auth;
            serverCfg = config.my.servers.servers.immich;
            gpuDev = config.my.hardware.gpu.devPath;
            accelDevs =
                if gpuDev != null
                then [gpuDev]
                else [];

            sops-placeholder = config.sops.placeholder;
            # config file has to be tempalated in order to inject secrets
            oidcEnabled = authCfg.enabled && serverCfg.auth.oidc.enable;
            immichConfig = {
                newVersionCheck.enabled = false;
                # server.externalDomain = ;
                oauth = {
                    enabled = oidcEnabled;
                    issuerUrl =
                        if (cfg.oidcIssuerURL != null)
                        then cfg.oidcIssuerURL
                        else "";
                    clientId = sops-placeholder."auth/oidc/immich/clientID";
                    clientSecret = sops-placeholder."auth/oidc/immich/clientSecret";
                    scope = "openid email profile";
                    signingAlgorithm = "RS256";
                    buttonText = "Login with OpenID";
                    autoLaunch = false; # may wanna set to true
                    autoRegister = true;
                    tokenEndpointAuthMethod = "client_secret_basic";
                };
                passwordLogin = {
                    enabled = !oidcEnabled;
                };
            };
        in {
            assertions = [
                {
                    assertion = oidcEnabled -> (cfg.oidcIssuerURL != null);
                    message = "An issuer URL must be supplied if immich is going to use OIDC.";
                }
            ];
            my.servers.servers.immich = {
                port = 2283;
                user = "immich";
                group = "immich";
                reverseProxy = {
                    enable = true;
                };
                dns.enable = true;
                dashboardIcon = {
                    enable = true;
                    icon = builtins.fetchurl {
                        url = "https://cdn.jsdelivr.net/gh/selfhst/icons@main/svg/immich.svg";
                        sha256 = "0p54gb03wn7z4ijgbd0h46hfnjn97ly6ap20vsqg7wjx8i5sjl5m";
                        name = "immich.svg";
                    };
                };
                auth = {
                    # immich can use external OIDC providers, so there is not need
                    # to forward auth.
                    forwardAuth = {
                        enable = false;
                    };
                    oidc = {
                        enable = lib.mkDefault true;
                        mkRedirectURIs = {hostNames, ...}:
                            (lib.concatMap (hostName: [
                                    "https://${serverCfg.dns.subdomain}.${hostName}/auth/login"
                                    "https://${serverCfg.dns.subdomain}.${hostName}/user-settings"
                                ])
                                hostNames)
                            ++ ["app.immich:///oauth-callback"];
                    };
                };
            };
            sops.secrets = let
                hostName = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${hostName}/immich.yaml";
                };
            in {
                "immich/db_pass" = secretCfg;
            };
            sops.templates = {
                "immich-env" = {
                    content = ''
                        DB_PASSWORD=${sops-placeholder."immich/db_pass"}
                    '';
                };
                "immich-config" = {
                    content = builtins.toJSON immichConfig;
                    owner = serverCfg.user;
                };
            };

            # nvidia may need these extra devices to work
            systemd.services.immich.serviceConfig.DeviceAllow = lib.optionals (cfg.enableHarwareAcceleration && config.my.hardware.gpu.type == "nvidia") [
                "/dev/nvidiactl rw"
                "/dev/nvidia-modeset rw"
                "/dev/nvidia-uvm rw"
            ];
            services.immich = {
                enable = true;
                user = serverCfg.user;
                group = serverCfg.group;
                host = serverCfg.host;
                openFirewall = serverCfg.openFirewall;
                mediaLocation = cfg.dataDir;
                database = {
                    enable = true; # ?
                    createDB = true;
                    # host = ; # defauts are fine, its just local
                    # name = ;
                    # port = ;
                    # user = ;
                };
                redis = {
                    enable = true;
                    # host = ; # defauts are fine, its just local
                    # port = ;
                };
                machine-learning = {
                    enable = true; # dont think I really need this
                    environment = {};
                };
                accelerationDevices = accelDevs;
                secretsFile = config.sops.templates."immich-env".path;
                settings = null;
                environment = {
                    IMMICH_CONFIG_FILE = config.sops.templates."immich-config".path;
                    # NODE_EXTRA_CA_CERTS = "${authCfg.SSLCert}";
                };
            };
        };
    };
}
