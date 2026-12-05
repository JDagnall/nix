# cannot use VPS as mail relay, as digital ocean block outgoing SMTP, so am forced
# to use a service. Chose mailgun
{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.orion = {config, ...}: {
        imports = with self.modules.nixos; [postfix sops];
        config = {
            my = {
                services = {
                    smtp = {
                        domain = "waluigimangione.dev";
                    };
                    postfix = {
                        relayHost = ["[smtp.mailgun.org]:25"];
                        rootAlias = "james"; # set root user to my user
                    };
                };
            };
            sops.secrets = let
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/mailgun.yaml";
                    owner = config.services.postfix.user;
                };
            in {
                # one line server to SASL map entry, in the format HOST:PORT user:pass
                "mailgun/smtpLogin" = secretCfg;
            };
            services.postfix.settings.main = {
                # may be necesary idk
                inet_protocols = "ipv4";

                # additional config for the SMTP SASL login
                smtp_sasl_auth_enable = "yes";
                smtp_sasl_password_maps = "texthash:${config.sops.secrets."mailgun/smtpLogin".path}";
                smtp_sasl_security_options = "noanonymous";
                # override this, mailgun obviously has a properly signed certificate
                # so just use the system CA bundle
                smtp_tls_CAfile = lib.mkForce "${config.security.pki.caBundle}";
            };
        };
    };
}
