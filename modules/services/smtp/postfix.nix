{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.postfix = {config, ...}: let
        cfg = config.my.services.postfix;
        smtpCfg = config.my.services.smtp;
        dkimCfg = config.my.services.dkim;
    in {
        imports = with self.modules.nixos; [smtp dkimInterface sops];
        options = {
            my.services.postfix = {
                rootAlias = lib.mkOption {
                    type = lib.types.str;
                    default = "";
                    description = "What the root address should be aliased to. Empty is just `root`";
                };
                allowedNetworks = lib.mkOption {
                    type = with lib.types; listOf str;
                    default = ["127.0.0.1"]; # default is local only
                    description = "IP's or IP ranges which are allowed to send mail to postfix.";
                };
                interfaces = lib.mkOption {
                    type = with lib.types; oneOf [(listOf str) str];
                    default = ["loopback-only"];
                    description = ''
                        The interfaces to listen on. Annoyingly it can't be interface
                        names, only IP's or `loopback-only` or `all`. If it is one of
                        the aformentioned special options there may not be elements
                        of a list.
                    '';
                };
                localDomains = lib.mkOption {
                    type = with lib.types; listOf str;
                    description = "Domains that will be delivered locally.";
                    default = ["localhost" "$myhostname" "localhost.$mydomain"];
                };
                # TODO: could make it so that a relay is optional and the server just sends out mail
                # but I do not feel like doing that at the minute
                relayHost = lib.mkOption {
                    type = with lib.types; listOf str;
                    description = ''
                        Ordered list of relay hosts. Square brackets stop a DNS SRV or MX lookup
                        So if there are no entries for it, add square brackets.
                    '';
                };
                userMailbox = lib.mkOption {
                    default = "Maildir/"; # sticks the mail in the users home dir
                    type = lib.types.str;
                    description = "The type of local user mailbox.";
                };
            };
        };
        config = let
        in {
            my.services.smtp = {
                type = "postfix";
                sendMail = true;
                address = "smtp://localhost:25";
                SSLCert = config.sops.secrets."postfix/SSLCert".path;
            };
            sops.secrets = let
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/postfix.yaml";
                    owner = "postfix";
                };
            in {
                "postfix/SSLCert" = secretCfg // {mode = "0444";};
                "postfix/SSLKey" = secretCfg;
                "postfix/relaySSLCert" = secretCfg;
            };
            services.postfix = {
                enable = true;
                user = "postfix";
                group = "postfix";

                # virtual = ""; # virtual alias map?
                # virtualMapType = "hash";
                # aliasFiles = {};
                # aliasMapType = "hash";
                # extraAliases = "";
                # rootAlias = ""; # host specific
                # postmasterAlias = "root";
                # localRecipients = null; # host / user specific

                # mapFiles = {};
                # canonical = "";
                # transport = "";

                # enableHeaderChecks = false;
                # headerChecks = [];
                # extraHeaderChecks = ""; # incase a check doesn't work with the aboves submodule
                # dnsBlacklists = [];

                # enableSmtp = true;
                setSendmail = true;
                setgidGroup = smtpCfg.group;

                settings = {
                    # master is for if I need additional listener daemons
                    # master = {};
                    main =
                        {
                            myhostname = smtpCfg.domain;
                            mydomain = smtpCfg.domain;
                            mydestination = cfg.localDomains;
                            # inet_protocols = "ipv4"; # idk if this is needed

                            inet_interfaces =
                                if (lib.typeOf cfg.interfaces == "string")
                                then cfg.interfaces
                                else "${lib.concatStringsSep ", " cfg.interfaces}";
                            # inet_protocols = "ipv4"; # could reduce the need for AAAA records
                            mynetworks = cfg.allowedNetworks;
                            # only accepts forwarding mail from `mynetworks`, obviously
                            # could be made configurable but I do not need this at the moment
                            smtpd_relay_restrictions = "permit_mynetworks, reject_unauth_destination";
                            disable_vrfy_command = "yes"; # security hardening, probs not important

                            # rate limits
                            smtpd_client_message_rate_limit = "30";
                            smtpd_client_recipient_rate_limit = "60";

                            home_mailbox = cfg.userMailbox;

                            # inbound tls
                            smtpd_tls_chain_files = [
                                config.sops.secrets."postfix/SSLKey".path
                                config.sops.secrets."postfix/SSLCert".path
                            ];
                            smtpd_tls_security_level = "encrypt"; # always TLS
                            smtpd_tls_protocols = ">=TLSv1.2"; # apparently good
                            smtpd_tls_mandatory_protocols = ">=TLSv1.2"; # apparently good

                            # outbound
                            smtp_tls_CAfile = config.sops.secrets."postfix/relaySSLCert".path; # Trusted relay CA
                            relayhost = cfg.relayHost;
                            # smtp_host_lookup = "native"; # probs not needed
                            smtp_tls_security_level = "encrypt"; # has to be tls
                            smtp_tls_protocols = ">=TLSv1.2"; # apparently good
                            smtp_tls_mandatory_protocols = ">=TLSv1.2"; # apparently good
                            # smtp_tls_loglevel = "1";
                        }
                        // lib.optionalAttrs dkimCfg.enabled {
                            # DKIM, non_smtpd_milters means mail coming from sendmail
                            smtpd_milters = "unix:/run/opendkim/opendkim.sock";
                            non_smtpd_milters = "unix:/run/opendkim/opendkim.sock";
                            milter_default_action = "accept"; # accept mail from sendmail
                        };
                };
                # extraMasterConf = "";
            };
        };
    };
}
