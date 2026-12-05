{
    self,
    lib,
    inputs,
    ...
}: {
    flake.modules.nixos.lldap = {
        pkgs,
        config,
        ...
    }: {
        imports = with self.modules.nixos; [servers sops];
        key = "my/nixos/lldap";
        options = {
            my.servers.lldap = {
                ensureUsers = lib.mkOption {
                    default = [];
                    type = with lib.types;
                        listOf (submodule {
                            options = {
                                uid = lib.mkOption {
                                    type = str;
                                    description = "The username, must be unique.";
                                };
                                email = lib.mkOption {
                                    type = str;
                                };
                                passFile = lib.mkOption {
                                    type = path;
                                };
                                groups = lib.mkOption {
                                    type = listOf str;
                                    default = [];
                                    description = ''
                                        Groups to add the user too. If the groups
                                        do not exist, they will be created.
                                    '';
                                };
                            };
                        });
                    description = ''
                        Users to ensure exist in the LDAP database. This will only
                        create users that do not exist. It will not update existing
                        users passwords. It will however add existing users to groups
                        they were not in.
                    '';
                };
            };
        };
        config = let
            cfg = config.my.servers.lldap;
            serverCfg = config.my.servers.servers.lldap;
            host = config.networking.hostName;
            adminUser = "admin";
        in {
            my.servers.servers.lldap = {
                # these are for the http
                host = "localhost";
                port = 5292;
                # user and group are not configurable in module
                # but it is fine, they are both `lldap`
                user = "lldap";
                group = "lldap";
                # defaulting the forwarding to false as you would likely want
                # to be selective about access for this one
                reverseProxy = {
                    enable = lib.mkDefault false;
                    # does not support SSL over HTTP
                    useSSL = false;
                    # this is not for HTTP SSL it is for LDAPS, but I cannot put it
                    # in a another attribute that is not an option. Else it will cause a
                    # recursion error
                    SSLCert = config.sops.secrets."lldap/SSLCert".path;
                };
                dns.enable = lib.mkDefault false;
                dashboardIcon = {
                    enable = lib.mkDefault false;
                    icon = builtins.fetchurl {
                        url = "https://cdn.jsdelivr.net/gh/selfhst/icons@main/svg/lldap.svg";
                        sha256 = "0pjigvc8qidkc2dp898mh3vb8wsvfyz7slv0g5f209b2ngnxhi2d";
                        name = "lldap.svg";
                    };
                };
                ldapPort = 3890;
                ldapsPort = 16271;
                # cant do this it causes a recursion error becuase it is not an option
                # ldapsSSLCert = config.sops.secrets."lldap/SSLCert".path;
                ldapHost = "localhost";
                ldapBaseDN = "dc=${host},dc=lldap";
            };
            sops.secrets = let
                secretCfg = {
                    sopsFile = "${inputs.secrets}/${host}/lldap.yaml";
                    # owner = serverCfg.user;
                };
            in {
                "lldap/jwtSecret" = secretCfg;
                "lldap/keySeed" = secretCfg;
                "lldap/adminPass" = secretCfg;
                "lldap/SSLCert" = secretCfg // {mode = "0444";}; # is cert so can be world readable
                "lldap/SSLKey" = secretCfg;
            };
            sops.templates."lldap-env" = {
                content = ''
                    LLDAP_JWT_SECRET=${config.sops.placeholder."lldap/jwtSecret"}
                    LLDAP_LDAP_USER_PASS=${config.sops.placeholder."lldap/adminPass"}
                    LLDAP_LDAP_KEY_SEED=${config.sops.placeholder."lldap/keySeed"}
                '';
            };

            systemd.services."lldap-ensure-users" = lib.mkIf ((lib.lists.length cfg.ensureUsers) > 0) {
                after = ["lldap.service"];
                requires = ["lldap.service"];
                wantedBy = ["multi-user.target"];
                path = with pkgs; [lldap-cli coreutils gnugrep gawk];
                environment = {
                    LLDAP_HTTPURL = "http://${serverCfg.host}:${toString serverCfg.port}";
                    LLDAP_USERNAME = adminUser;
                };
                serviceConfig = {
                    Type = "oneshot";
                    RemainAfterExit = true;
                    LoadCredential = ["adminPass:${config.sops.secrets."lldap/adminPass".path}"] ++ map (user: "${user.uid}:${user.passFile}") cfg.ensureUsers;
                };
                script = ''
                    export LLDAP_PASSWORD=$(cat "$CREDENTIALS_DIRECTORY/adminPass")

                    # grep -qFx means, no stdout and match only the entire line, no regex

                    user_exists() { # $1 uid
                        lldap-cli user list | grep -qFx "$1"
                        return $?
                    }

                    group_exists() { # $1 group name
                        lldap-cli group list | awk '{print $4}' | grep -Fqx "$1"
                        return $?
                    }

                    create_user() { # $1 uid $2 email $3 password file
                        lldap-cli user add "$1" "$2" -p "$(cat $3)" >/dev/null
                        return $?
                    }

                    create_group() { # $1 group name
                        lldap-cli group add "$1" >/dev/null
                        return $?
                    }

                    group_membership() { # $1 uid $2 group name
                        lldap-cli group info "$2" | grep -qFx "$1"
                        return $?
                    }

                    group_add() { # $1 uid $2 group name
                        lldap-cli user group add "$1" "$2" >/dev/null
                        return $?
                    }

                    ensure_user() { # $1 uid $2 email $3 password file $4 groups
                        if ! user_exists "$1"; then
                            echo "Creating user $1 ..."
                            if ! create_user "$1" "$2" "$3"; then
                                echo "Failed to create user $1!"
                                return 1
                            fi
                        fi
                        for g in $4; do
                            if ! group_exists "$g"; then
                                echo "Creating group $g ..."
                                if ! create_group "$g" ; then
                                    echo "Failed to create group $g!"
                                    continue
                                fi
                            fi
                            if ! group_membership "$1" "$g"; then
                                echo "Adding user $1 to group $g ..."
                                group_add "$1" "$g" || echo "Failed to add user $1 to group $g!"
                            fi
                        done
                        return 0
                    }

                    ${
                        lib.concatMapStringsSep "\n"
                        (user: ''
                            ensure_user "${user.uid}" "${user.email}" "$CREDENTIALS_DIRECTORY/${user.uid}" "${lib.concatStringsSep " " user.groups}"
                        '')
                        cfg.ensureUsers
                    }
                '';
            };

            services.lldap = {
                enable = true;
                settings = {
                    ldap_host = serverCfg.ldapHost;
                    ldap_port = serverCfg.ldapPort;
                    http_host = serverCfg.host;
                    http_port = serverCfg.port;
                    ldap_base_dn = serverCfg.ldapBaseDN;
                    ldap_user_pass_file = config.sops.secrets."lldap/adminPass".path;
                    force_ldap_user_pass_reset = "always"; # makes sure the admin pass is the one specified
                    database_url = "postgresql:///lldap?host=/run/postgresql";
                    ldaps_options = {
                        enabled = true;
                        cert_file = config.sops.secrets."lldap/SSLCert".path;
                        key_file = config.sops.secrets."lldap/SSLKey".path;
                        port = serverCfg.ldapsPort;
                    };
                };
                environmentFile = config.sops.templates."lldap-env".path;
                database = {
                    type = "postgresql";
                    createLocally = true;
                };
            };
        };
    };
}
