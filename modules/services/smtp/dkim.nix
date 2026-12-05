{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.dkimInterface = {...}: {
        key = "my/nixos/dkim-interface";
        options.my.services.dkim.enabled = lib.mkEnableOption "DKIM is enabled";
    };
    flake.modules.nixos.dkim = {config, ...}: {
        key = "my/nixos/dkim";
        imports = with self.modules.nixos; [sops smtp dkimInterface];
        options = {
            my.services.dkim = {
                selector = lib.mkOption {
                    type = lib.types.str;
                    description = ''
                        The selector for the DKIM header, just a name which will
                        name the keys the mail is signed with that also has to be specified
                        in a DNS record.
                    '';
                };
            };
        };
        config = let
            smtpCfg = config.my.services.smtp;
            cfg = config.my.services.dkim;
        in {
            my.services.dkim.enabled = true;
            sops.secrets = let
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/dkim.yaml";
                    owner = "opendkim";
                    group = "opendkim";
                };
            in {
                "dkim/privateKey" =
                    secretCfg
                    // {
                        path = "${config.services.opendkim.keyPath}/${cfg.selector}.key";
                    };
                "dkim/publicKey" =
                    secretCfg
                    // {
                        mode = "0444";
                        path = "${config.services.opendkim.keyPath}/${cfg.selector}.pub";
                    };
            };
            services.opendkim = {
                enable = true;
                user = "opendkim";
                group = "opendkim";
                # socket = "local:/run/opendkim/opendkim.sock";
                domains = "csl:${smtpCfg.domain}";
                # keyPath = "/var/lib/opendkim/keys"; # default
                selector = cfg.selector;
                # settings = {};
                # configFile = "";
            };
        };
    };
}
