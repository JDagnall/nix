{self, ...}: {
    flake.modules.nixos.orion = {...}: {
        imports = with self.modules.nixos; [
            # servers
            collabora
            flaresolverr
            immich
            jellyfin
            lldap
            nextcloud
            prowlarr
            qbittorrent
            radarr
            scrutiny
            seerr
            sonarr
        ];
        config = let
            homeDomain = "home.waluigimangione.dev";
            publicDomain = "waluigimangione.dev";
            userGroup = "tenno";
            mkDNSDomains = subdomain: hostNames: map (hostName: "${subdomain}.${hostName}") hostNames;
        in {
            # make services rely on the DAS mounts they need
            systemd.services = {
                immich.wants = ["raid-immich.mount"];
                jellyfin.wants = ["raid-media.mount"];
                sonarr.wants = ["raid-media.mount"];
                radarr.wants = ["raid-media.mount"];
                nextcloud.wants = ["raid-nextcloud.mount"];
            };
            #TODO: should also have DNS for the public domain just so my personal
            # devices don't do a round trip accessing the domain
            my = {
                servers = {
                    publicHostNames = [homeDomain publicDomain];
                    immich.dataDir = "/raid/immich";
                    nextcloud.dataDir = "/raid/nextcloud";
                    servers = {
                        authelia = {
                            auth.accessLevel = "tenno";
                        };
                        collabora = {
                            # nextcould still needs work, at the very least it should use LDAP
                            auth.forwardAuth = {
                                enable = false; # breaks app
                                hostNames = [];
                            };
                            reverseProxy = {
                                enable = true;
                                # for now just on the home domain because it's PHP and I need to make sure it is up to date
                                hostNames = [homeDomain];
                            };
                            dns.domains = mkDNSDomains "collabora" [homeDomain];
                        };
                        flaresolverr = {
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            auth.forwardAuth = {
                                enable = true; # only on home domain but there is no downside to it
                                # hostNames = [];
                            };
                            dns.domains = mkDNSDomains "flaresolverr" [homeDomain];
                        };
                        immich = {
                            #immich uses OIDC and is public facing so it can stay
                            auth = {
                                forwardAuth.enable = false;
                                # accessLevel = userGroup;
                            };
                            dns.domains = mkDNSDomains "immich" [homeDomain];
                        };
                        jellyfin = {
                            #jellyfin uses LDAP with no forwardAuth and is public facing so it can stay
                            auth = {
                                forwardAuth.enable = false;
                                accessLevel = userGroup;
                            };
                            dns.domains = mkDNSDomains "jellyfin" [homeDomain];
                        };
                        lldap = {
                            auth.forwardAuth.enable = true; # only for the web UI
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            dns = {
                                enable = true;
                                domains = mkDNSDomains "lldap" [homeDomain];
                            };
                            dashboardIcon.enable = true;
                        };
                        nextcloud = {
                            # nextcould still needs work, at the very least it should use LDAP
                            auth.forwardAuth = {
                                enable = false; # breaks app
                            };
                            reverseProxy = {
                                enable = true;
                                # for now just on the home domain because it's PHP and I need to make sure it is up to date
                                hostNames = [homeDomain];
                            };
                            dns.domains = mkDNSDomains "nextcloud" [homeDomain];
                        };
                        prowlarr = {
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            auth.forwardAuth = {
                                enable = false; # interfers with my personal access through an app
                                # hostNames = [];
                            };
                            dns.domains = mkDNSDomains "prowlarr" [homeDomain];
                        };
                        qbittorrent = {
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            auth.forwardAuth = {
                                enable = false; # interfers with my personal access through an app
                                # hostNames = [];
                            };
                            dns.domains = mkDNSDomains "qbittorrent" [homeDomain];
                        };
                        radarr = {
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            auth.forwardAuth = {
                                enable = false; # interfers with my personal access through an app
                                # hostNames = [];
                            };
                            dns.domains = mkDNSDomains "radarr" [homeDomain];
                        };
                        scrutiny = {
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            auth.forwardAuth = {
                                enable = true; # no reason not to
                            };
                            dns.domains = mkDNSDomains "scrutiny" [homeDomain];
                        };
                        seerr = {
                            auth = {
                                forwardAuth = {
                                    enable = true;
                                };
                                accessLevel = userGroup;
                            };
                            dns.domains = mkDNSDomains "seerr" [homeDomain];
                        };
                        sonarr = {
                            reverseProxy = {
                                enable = true;
                                hostNames = [homeDomain];
                            };
                            auth.forwardAuth = {
                                enable = false; # interfers with my personal access through an app
                                # hostNames = [];
                            };
                            dns.domains = mkDNSDomains "sonarr" [homeDomain];
                        };
                        syncthing = {
                            reverseProxy.hostNames = [homeDomain];
                            auth.forwardAuth.enable = true;
                            dns.domains = mkDNSDomains "syncthing" [homeDomain];
                        };
                    };
                };
            };
        };
    };
}
