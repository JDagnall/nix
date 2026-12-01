{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.orion = {
        pkgs,
        config,
        ...
    }: {
        imports = with self.modules.nixos; [caddy caddyDashboard sops];
        config = let
            homeDomain = "home.waluigimangione.dev";
            publicDomain = "waluigimangione.dev";
        in {
            sops = {
                secrets = {
                    "caddy/cloudflare_api_token" = {sopsFile = "${inputs.secrets}/orion/caddy.yaml";};
                };
                templates = let
                    sops-placeholder = config.sops.placeholder;
                in {
                    "caddy-env-file" = {
                        content = ''
                            CLOUDFLARE_API_TOKEN=${sops-placeholder."caddy/cloudflare_api_token"}
                        '';
                    };
                };
            };
            systemd.services.caddy.serviceConfig.EnvironmentFile = config.sops.templates."caddy-env-file".path;
            my.servers = {
                proxy.caddy = {
                    email = "james.t.dagnall@gmail.com";
                    # apparently this cannot be in sops else the build fails
                    rootCACert = ''
                        -----BEGIN CERTIFICATE-----
                        MIIBgDCCASagAwIBAgIRALzx80E5roXVi3raPx0hQ0wwCgYIKoZIzj0EAwIwHjEc
                        MBoGA1UEAxMTT3Jpb24gQ2FkZHkgUm9vdCBDQTAeFw0yNjExMTcwMjA0MzNaFw0z
                        NjExMTQwMjA0MzNaMB4xHDAaBgNVBAMTE09yaW9uIENhZGR5IFJvb3QgQ0EwWTAT
                        BgcqhkjOPQIBBggqhkjOPQMBBwNCAARPXDmYa3oMcAmcL4vgVu6Oj44obzH2Xd/4
                        AjKgdTLRDCfeirYW+UEnGmmVcR0V982O5YjXsh8z7RPTImKXrLmso0UwQzAOBgNV
                        HQ8BAf8EBAMCAQYwEgYDVR0TAQH/BAgwBgEB/wIBATAdBgNVHQ4EFgQU6jvU7GjO
                        lMvDux1KBWR1Ltz5S+0wCgYIKoZIzj0EAwIDSAAwRQIgXo7uc06hOtqVxaI3XWNj
                        KaPwdn3DH04BC7g/PusJKhQCIQCsYyfSXA11DRmtQGnxlKxm0I5enYSZ+yAjcO+2
                        +RKryA==
                        -----END CERTIFICATE-----
                    '';
                    hostNameTLSConfig = {
                        ${homeDomain} = ''
                            dns cloudflare {env.CLOUDFLARE_API_TOKEN}
                        '';
                        ${publicDomain} = ''
                            dns cloudflare {env.CLOUDFLARE_API_TOKEN}
                        '';
                    };
                    extraHandlers = let
                        # my home domain will be allow listed by remote IP. To prevent spoofing
                        allowed_ips = [
                            "192.168.1.0/24" # home LAN
                            "2001:4479:9805:8100::/64"
                            "fda5:f26b:ce69:0::/64"
                            # tailscale allowed devices
                            "100.121.250.78" # orion it still needs to access itself over the domains sometimes
                            "fd7a:115c:a1e0::b832:fa4e"
                            "127.0.0.1"
                            "100.122.141.66" # lavos
                            "fd7a:115c:a1e0::7235:8d42"
                            "100.98.84.35" # sirius
                            "fd7a:115c:a1e0::3d01:5428"
                            "100.120.14.96" # phone
                            "fd7a:115c:a1e0::c2a:e61"
                        ];
                    in [
                        ({hostName, ...}: (
                            if (hostName == homeDomain)
                            then
                                lib.mkOrder 600 ''
                                    @not_allowed not remote_ip ${lib.concatStringsSep " " allowed_ips}
                                    handle @not_allowed {
                                        abort
                                    }
                                ''
                            else ""
                        ))
                    ];
                };
            };
            services.caddy = {
                package = pkgs.caddy.withPlugins {
                    plugins = ["github.com/caddy-dns/cloudflare@v0.2.4"];
                    hash = "sha256-5a5cpFl90pEWt0lUC4ZJQ7g+1//ZvsRhee64Dt9vh5o=";
                };
            };
        };
    };
}
