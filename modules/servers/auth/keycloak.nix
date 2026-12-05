# This is entire module only works for 1 domain, same as keycloak. Which makes
# it generally impractical
{
    self,
    lib,
    inputs,
    ...
}: {
    # TODO: should this be a different module?
    flake.modules.nixos.keycloak = {config, ...}: {
        imports = with self.modules.nixos; [serverAuth sops];
        options = {
            my.servers.keycloak = {
                realmName = lib.mkOption {
                    type = lib.types.str;
                    description = ''
                        The name of the realm that is used to authenticate users.
                    '';
                };
            };
        };
        config = let
            keycloakServerCfg = config.my.servers.servers.keycloak;
            oauthServerCfg = config.my.servers.servers.oauth2Proxy;
            keycloakRealm = config.my.servers.keycloak.realmName;
            group =
                if (keycloakServerCfg.auth.accessLevel != null)
                then keycloakServerCfg.auth.accessLevel
                else config.my.servers.auth.defaultAccessLevel;
            hostnames = config.my.servers.publicHostNames;
            hostname = lib.head hostnames;
            keycloakHostname = "keycloak.${hostname}";
            oauthHostname = "oauth.${hostname}";
        in {
            my.servers.auth = {
                type = "keycloak";
                caddyForwardAuthHandler = {server, ...}: ''
                    forward_auth https://${oauthServerCfg.host}:${toString oauthServerCfg.port} {
                        transport http {
                            tls
                            tls_trusted_ca_certs ${oauthServerCfg.reverseProxy.SSLCert}
                        }

                        uri /oauth2/auth?allowed_groups=${server.auth.accessLevel}
                        copy_headers X-Auth-Request-User X-Auth-Request-Email X-Auth-Request-Groups

                        @unauthenticated status 401
                        handle_response @unauthenticated {
                            redir * https://${oauthHostname}/oauth2/start?rd={scheme}://{host}{uri} 302
                        }
                    }
                '';
            };
            # cant forward auth to itself.
            my.servers.servers.keycloak.auth.forwardAuth.enable = false;
            sops.secrets = let
                host = config.networking.hostName;
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/keycloak.yaml";
                    owner = oauthServerCfg.user;
                };
            in {
                "keycloak/oauth2-proxy/cookieSecret" = secretCfg;
                "keycloak/oauth2-proxy/secret" = secretCfg;
                "keycloak/oauth2-proxy/SSLKey" = secretCfg;
                "keycloak/oauth2-proxy/SSLCert" =
                    secretCfg
                    // {
                        # can be world readable it is a certificate
                        mode = "0444";
                    };
            };

            sops.templates."keycloak-oauth2-env" = {
                content = ''
                    OAUTH2_PROXY_CLIENT_SECRET=${config.sops.placeholder."keycloak/oauth2-proxy/secret"}
                    OAUTH2_PROXY_COOKIE_SECRET=${config.sops.placeholder."keycloak/oauth2-proxy/cookieSecret"}
                '';
            };

            my.servers.servers.oauth2Proxy = {
                host = "localhost";
                port = 13883;
                user = "oauth2-proxy";
                group = "oauth2-proxy";
                auth.forwardAuth.enable = false; # cant forward to itself.
                reverseProxy = {
                    enable = true;
                    useSSL = true;
                    SSLCert = config.sops.secrets."keycloak/oauth2-proxy/SSLCert".path;
                };
                dns = {
                    enable = true;
                    subdomain = "oauth";
                };
            };
            systemd.services.oauth2-proxy.serviceConfig.User = lib.mkForce oauthServerCfg.user;
            services.oauth2-proxy = let
                httpPort = 15259; # random high port, not using http
            in {
                enable = true;
                provider = "keycloak-oidc";
                # public url for authentication
                oidcIssuerUrl = "https://${keycloakHostname}/realms/${keycloakRealm}";
                clientID = "oauth2-proxy";
                keyFile = config.sops.templates."keycloak-oauth2-env".path;
                httpAddress = "http://${oauthServerCfg.host}:${toString httpPort}";
                tls = {
                    enable = true;
                    httpsAddress = "http://${oauthServerCfg.host}:${toString oauthServerCfg.port}";
                    key = config.sops.secrets."keycloak/oauth2-proxy/SSLKey".path;
                    certificate = config.sops.secrets."keycloak/oauth2-proxy/SSLCert".path;
                };
                # for any wrong urls / redirects
                redirectURL = "https://${oauthHostname}/oauth2/callback";
                reverseProxy = true;
                trustedProxyIP = ["127.0.0.1"];
                setXauthrequest = true;
                email.domains = ["*"]; # access control is done via Keycloak/groups instead
                cookie = {
                    secure = true;
                };
                extraConfig = {
                    provider-ca-file = config.sops.secrets."keycloak/SSLCert".path;
                    whitelist-domain = config.my.servers.publicHostNames;
                    cookie-domain = config.my.servers.publicHostNames;
                    # trusted-proxy-ip = ["127.0.0.1"];
                    code-challenge-method = "S256";
                    # this is the key in the token that keycloak assigns for group names
                    oidc-groups-claim = "groups";
                    skip-provider-button = true;
                    # so that I can manually set the url's as I want keycloak and the proxy
                    # to communicate directly not through caddy
                    skip-oidc-discovery = true;
                    # public url users are redirected to for login
                    login-url = "https://${keycloakHostname}/realms/${keycloakRealm}/protocol/openid-connect/auth";
                    # back channel urls for getting token / auth
                    redeem-url = "https://${keycloakServerCfg.host}:${toString keycloakServerCfg.port}/realms/${keycloakRealm}/protocol/openid-connect/token";
                    oidc-jwks-url = "https://${keycloakServerCfg.host}:${toString keycloakServerCfg.port}/realms/${keycloakRealm}/protocol/openid-connect/certs";
                    profile-url = "https://${keycloakServerCfg.host}:${toString keycloakServerCfg.port}/realms/${keycloakRealm}/protocol/openid-connect/userinfo";
                    #
                };
            };
        };
    };
}
