{self, ...}: {
    flake.modules.nixos.orion = {...}: {
        imports = with self.modules.nixos; [authelia lldap];
        config = let
            userGroup = "tenno";
        in {
            my.servers = {
                caddyDashboard = {
                    accessLevel = userGroup;
                };
                # unfortunately this has to be set manually.
                # TODO: should be the public URL whenever that is setup
                immich.oidcIssuerURL = "https://authelia.waluigimangione.dev";
                auth.defaultAccessLevel = "admin";
                authelia = {
                    instanceName = "tau";
                    accessRules = [
                        {
                            domain_regex = "(.*\.)?home.waluigimangione.dev";
                            policy = "two_factor";
                            subject = [
                                ["group:admin"]
                            ];
                        }
                        {
                            domain_regex = "(.*\.)?waluigimangione.dev";
                            policy = "two_factor";
                            subject = [
                                ["group:admin"]
                            ];
                        }
                        {
                            domain = "waluigimangione.dev";
                            policy = "two_factor";
                            subject = [
                                ["group:${userGroup}"]
                            ];
                        }
                        {
                            domain = "seerr.waluigimangione.dev";
                            policy = "two_factor";
                            subject = [
                                ["group:${userGroup}"]
                            ];
                        }
                        # jellyfin and authelia dont forward auth
                    ];
                    oidc.authorisationPolicies = {};
                };
                # servers = {
                # };
            };
        };
    };
}
