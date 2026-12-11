{lib, ...}: {
    flake.modules.homeManager.rbw = {
        pkgs,
        config,
        osConfig,
        ...
    }: let
        cfg = config.my.cli-tools.rbw;
    in {
        options = {
            my.cli-tools.rbw = {
                email = lib.mkOption {
                    type = lib.types.str;
                    description = "The email to authenticate to the server with.";
                };
                serverURL = lib.mkOption {
                    type = lib.types.str;
                    description = "The base url of the server to use.";
                };
                ssoId = lib.mkOption {
                    type = with lib.types; nullOr bool;
                    default = null;
                    description = ''
                        If the vaultwarden server needs SSO, to login then set this.
                        The actual ID is only applicable if logging in to an organisation.
                        If logging into a personal vault, set it to a random non empty value
                        this rbw knows to still do the SSO flow.
                    '';
                };
            };
        };
        config = {
            warnings = lib.optional
            (!(lib.elem pkgs.gcr_3 osConfig.services.dbus.packages))
            ''
                For rbw, pinenetry-gnome3 may not work without
                `services.dbus.packages = [pkgs.gcr_3]` in NixOs config.
            '';
            programs.rbw = {
                enable = true;
                settings = {
                    pinentry = pkgs.pinentry-gnome3;
                    email = cfg.email;
                    base_url = cfg.serverURL;
                    ui_url = cfg.serverURL;
                    sso_id = cfg.ssoId;
                    lock_timeout = 3600;
                };
            };
        };
    };
}
