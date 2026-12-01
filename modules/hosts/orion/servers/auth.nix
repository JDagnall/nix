{self, ...}: {
    flake.modules.nixos.orion = {...}: {
        imports = with self.modules.nixos; [authelia lldap];
        config = {
            my.servers = {
                # unfortunately this has to be set manually.
                # TODO: should be the public URL whenever that is setup
                immich.oidcIssuerURL = "https://authelia.home.waluigimangione.dev";
                auth.defaultAccessLevel = "admin";
                authelia = {
                    instanceName = "tau";
                    accessRules = [
                        {
                            domain_regex = ".*\.home.waluigimangione.dev";
                            policy = "two_factor";
                            subject = [
                                ["group:admin"]
                            ];
                        }
                        {
                            domain_regex = ".*\.waluigimangione.dev";
                            policy = "two_factor";
                            subject = [
                                ["group:admin"]
                            ];
                        }
                    ];
                    oidc.authorisationPolicies = {};
                };
                # servers = {
                # };
            };
        };
    };
}
