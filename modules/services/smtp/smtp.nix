{
    self,
    lib,
    ...
}: {
    flake.modules.nixos.smtpInterface = {...}: {
        key = "my/nixos/smtp-interface";
        options = {
            my.services.smtp = {
                enabled = lib.mkOption {
                    type = lib.types.bool;
                    description = "Whether a SMTP server is enabled.";
                    internal = true;
                };
            };
        };
    };
    # an SMTP server
    flake.modules.nixos.smtp = {config, ...}: {
        key = "my/nixos/smtp";
        imports = with self.modules.nixos; [smtpInterface];
        options = {
            my.services.smtp = {
                type = lib.mkOption {
                    type = lib.types.str;
                    description = "The smtp server.";
                };
                group = lib.mkOption {
                    description = "Group for sendmail permissions.";
                    type = lib.types.str;
                    default = "sendmail";
                };
                sendMail = lib.mkOption {
                    description = ''
                        Whether the `sendmail` CLI interface is available to users in the group.
                    '';
                    type = lib.types.bool;
                    default = false;
                };
                address = lib.mkOption {
                    type = with lib.types; nullOr str;
                    description = "The address of the proxy, could be a http address or a unix socket, etc.";
                    default = null;
                };
                SSLCert = lib.mkOption {
                    type = with lib.types; nullOr path;
                    description = "The CA for TLS for the smtp relay, if it is needed.";
                    default = null;
                };
                domain = lib.mkOption {
                    type = lib.types.str;
                    default = "${config.networking.hostName}.localhost";
                    # mutli domain would be annoying
                    description = "The domain which identify this smtp server.";
                };
            };
        };
        config = let
            cfg = config.my.services.smtp;
        in {
            my.services.smtp.enabled = true;
            users.groups.${cfg.group} = {};
            assertions = [
                {
                    assertion = !cfg.sendMail -> (cfg.address != null);
                    message = "If there is no sendmail configured for SMTP, a local address needs to be.";
                }
            ];
        };
    };
}
