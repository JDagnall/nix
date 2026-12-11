{
    self,
    lib,
    ...
}: {
    flake.modules.homeManager.noctalia = {
        pkgs,
        config,
        osConfig,
        ...
    }: let
        # just putting this at the top so they are easy to change
        communityPluginsRev = "7301e1aaeddf3575e8778f208ea0f41f64932046";
        communityPluginsSha256 = "sha256-621V0VEPZf5YzaLaI99AzjxkskVu+F2WaKTbYX05ApQ=";
        officialPluginsRev = "4d299c298adda811d188f34f139eb0aa722a4614";
        officialPluginsSha256 = "sha256-UciP/JwjtaLmFbA068uchjrnXwHeRIFeWnrGg4u97xM=";
    in {
        imports = with self.modules.homeManager; [desktop stylix-interface];
        options = let
            tomlFormat = pkgs.formats.toml {};
            pluginType = with lib.types;
                submodule ({
                    name,
                    config,
                    ...
                }: {
                    options = {
                        name = lib.mkOption {
                            type = str;
                            default = name;
                            description = "The name of the plugin, as it is in the plugin id.";
                        };
                        author = lib.mkOption {
                            type = str;
                            description = "The name of the author, as it is in the plugin id.";
                        };
                        id = lib.mkOption {
                            type = str;
                            description = "The plugin id as it is specified in the `plugin.toml`.";
                            default = "${config.author}/${config.name}";
                        };
                        directoryName = lib.mkOption {
                            type = str;
                            default = config.name;
                            description = ''
                                The name of the directory the plugin is in, in the source repo.
                                If the repo source is set to a custom source (as in not 'official' or 'community'),
                                this option is ignored.
                            '';
                        };
                        configuration = lib.mkOption {
                            type = tomlFormat.type;
                            default = {};
                            description = "The configuration for the plugin, as would go in `plugin_settings.PLUGIN_ID`.";
                        };
                        source = lib.mkOption {
                            type = oneOf [(enum ["official" "community"]) path];
                            default = "official";
                            description = ''
                                The source of the plugin, this module will grab them from the
                                official or community repo's automatically. Otherwise it must be
                                provided a readable path to the root of the repo, that will be symlinked
                                into the source.
                            '';
                        };
                    };
                });
        in {
            my.desktop.noctalia = {
                systemd.enable = lib.mkEnableOption "Enable systemd unit activation." // {default = true;};
                autostart.enable = lib.mkEnableOption ''
                    Autostart noctalia with an alternative program e.g. a window manager. Generally unecesary because of the systemd service.
                '';
                lockScreen.enable = lib.mkEnableOption "Enable using noctalia as the lock screen.";
                wallpaperProvider.enable = lib.mkEnableOption "Enable using noctalia as the wallpaper.";
                notificationManager.enable = lib.mkEnableOption "Enable using noctalia as the notification manager.";
                osd.enable = lib.mkEnableOption "Enable using noctalia as the osd application.";
                polkitProvider.enable = lib.mkEnableOption "Enable using noctalia as a polkit" // {default = osConfig.security.polkit.enable;};
                plugins = lib.mkOption {
                    type = with lib.types; attrsOf pluginType;
                    default = {};
                    description = "Plugin configs.";
                };
            };
        };
        config = let
            noctaliaCfg = config.my.desktop.noctalia;
            deviceProfile = osConfig.my.hardware.device.profile or "desktop";
        in {
            assertions = [
                {
                    assertion = !(noctaliaCfg.autostart.enable && noctaliaCfg.systemd.enable);
                    message = "The systemd service and autostart command should not be enabled together.";
                }
                {
                    assertion = config.my.desktop.displayServer == "wayland";
                    message = "Nocatalia requires a wayland display server.";
                }
                {
                    assertion = deviceProfile != "headless";
                    message = "Noctalia only functions on non-headless devices.";
                }
            ];
            warnings =
                []
                ++ lib.optionals (!osConfig.services.upower.enable && deviceProfile == "laptop")
                ["Noctalia will be unable to provide battery information if services.upower is disabled in nixos config"]
                ++ lib.optionals (!(osConfig.services.tuned.enable || osConfig.services.power-profiles-daemon.enable) && deviceProfile == "laptop")
                ["Noctalia will be unable to provide power profiles information without one of services.tuned or services.power-profiles-daemon in nixos config"];

            my.desktop = {
                autostarts = lib.optional noctaliaCfg.autostart.enable "${pkgs.noctalia}/bin/noctalia &";
                lockScreen = lib.mkIf noctaliaCfg.lockScreen.enable {
                    name = "nocatalia";
                    command = "${pkgs.noctalia}/bin/noctalia msg session lock";
                };
                wallpaperProvider = lib.mkIf noctaliaCfg.wallpaperProvider.enable "nocatalia";
                notificationManager = lib.mkIf noctaliaCfg.notificationManager.enable "nocatalia";
                osd = lib.mkIf noctaliaCfg.osd.enable "noctalia";
                polkitProvider = lib.mkIf noctaliaCfg.polkitProvider.enable "noctalia";
            };

            programs.noctalia = {
                enable = true;
                systemd.enable = noctaliaCfg.systemd.enable;
                checkConfig = true;
                settings = {
                    widget = {
                        launcher = {};
                        # control-center = {};
                        notifications = {
                            hide_when_no_unread = true;
                        };
                        network = {
                            vpn_status = "replace"; # both | hidden | replace
                            show_label = false;
                        };
                        privacy = {
                            hide_inactive = true;
                        };
                        clock = {
                            format = "{:%H:%M %a, %d %b}";
                            vertical_format = "{:%H\n%M}";
                            tooltip_format = "{:%A, %B %d, %Y}";
                        };
                        audio_visualizer = {
                            width = 100;
                        };
                        tray = {
                            drawer = true;
                        };
                        brightness = {
                            show_label = false;
                        };
                        battery = {
                            show_label = false;
                        };
                    };
                    audio = {
                        enable_notification_sounds = false;
                        enable_power_sounds = false;
                        enable_screenshot_sounds = false;
                        enable_volume_sounds = false;
                    };
                    bar = {
                        order = ["main"];
                        # can be any number of named bars
                        main = {
                            enabled = true;
                            position = "top";
                            auto_hide = false;
                            reserve_space = true; #compositor exclusion zone
                            # thickness = 34;
                            background_opacity = 0.8;
                            # border = "outline";
                            # border_width = 0.0;
                            # shadow = true;
                            # contact_shadow = false;
                            # panel_overlap = 1;
                            # radius = 12;
                            # radius_top_left = 12;
                            # radius_top_right = 12;
                            # radius_bottom_left = 12;
                            # radius_bottom_right = 12;
                            # concave_edge_corners = true;
                            # margin_ends = 100;
                            # margin_edge = 0;
                            # margin_opposite_edge = 0;
                            # padding = 14;
                            # widget_spacing = 6;
                            # hover_highlight = true;
                            # scale = 1.0;
                            # font_weight = 500;
                            capsule = true;
                            # capsule_fill = "surface_variant";
                            # capsule_thickness = 0.76;
                            # capsule_radius = 8.0;
                            # capsule_opacity = 1.0;
                            start = [
                                "launcher"
                                "clock"
                                "weather"
                                "sysmon"
                                "audio_visualizer"
                            ];
                            center = [
                                "workspaces"
                            ];
                            end =
                                [
                                    "tray"
                                    "notifications"
                                    "privacy"
                                    "clipboard"
                                ]
                                ++ [
                                    "volume"
                                    "network"
                                    "bluetooth"
                                ]
                                # ++ lib.optionals osConfig.services.tailscale.enable [{id = "plugin:tailscale";}]
                                ++ lib.optionals (deviceProfile == "laptop") [
                                    "battery"
                                    "brightness"
                                ]
                                ++ [
                                    "control-center"
                                ];
                        };
                    };
                    shell = {
                        # this makes it so that processes started by noctalia
                        # dont die when noctalia does, like when switching configs for example
                        launch_apps_custom_command = "systemd-run --user --scope $CMD";
                        corner_radius_scale = 1.0; # 0 = square, 1 = default, 2 = extra rounded
                        time_format = "{:%H:%M}"; # default shell UI time format
                        date_format = "%A, %x"; # default shell UI date format
                        # looks way better as a mono font
                        font_family = lib.mkForce (lib.optionalString config.my.stylix.enabled config.stylix.fonts.monospace.name);
                        offline_mode = false; # block all outgoing HTTP when true
                        panel_anchor_bar = "main";
                        telemetry_enabled = false; # send an anonymous startup ping
                        polkit_agent = noctaliaCfg.polkitProvider.enable;
                        password_style = "default"; # default | random
                        settings_show_advanced = true; # show advanced settings by default in Settings
                        # settings_window_translucent = false
                        show_location = true;
                        # app_icon_colorize   = false
                        # app_icon_color      = "on_surface"
                        clipboard_enabled = true;
                        clipboard_history_max_entries = 100;
                        clipboard_keep_from_closed_apps = true; # keep the last copied item pasteable after the app you copied it from closes
                        clipboard_auto_paste = "auto"; # off | auto | ctrl_v | ctrl_shift_v | shift_insert
                        # clipboard_image_action_command = "";
                        shared_gl_context = true;
                        # lang                = "en"
                        # avatar_path = avatar;
                        privacy = {
                            # mic_filter_regex = "";
                            # cam_filter_regex = "";
                            # screen_filter_regex = "";
                        };
                        animation = {
                            enabled = true;
                            # speed = 1.0;
                        };
                        launcher = {
                            categories = true;
                            show_icons = true;
                            compact = false;
                            app_grid = false;
                            # pinned = [];
                            providers = {};
                        };
                        panel = {
                            transparency_mode = "glass";
                        };
                    };
                    wallpaper = {
                        enabled = noctaliaCfg.wallpaperProvider.enable;
                        fill_mode = "crop";
                    };
                    theme = {
                        source = lib.optionalString config.my.stylix.enabled "custom";
                    };
                    backdrop = {enabled = false;};
                    notification = {
                        enable_daemon = noctaliaCfg.notificationManager.enable;
                    };
                    osd = {
                        enable = noctaliaCfg.osd.enable;
                        kinds = {
                            volume = true;
                            volume_output = true;
                            volume_input = true;
                            brightness = true;
                            wifi = false;
                            bluetooth = false;
                            power_profile = false;
                            caffeine = false;
                            nightlight = false;
                            dnd = false;
                            lock_keys = false;
                            now_playing = false;
                            keyboard_layout = false;
                            privacy = true;
                        };
                    };
                    lockscreen = {
                        enabled = noctaliaCfg.lockScreen.enable;
                        transition = [];
                    };
                    system.monitor = {
                        enabled = true;
                        cpu_poll_seconds = 1000;
                        gpu_poll_seconds = 3000;
                        memory_poll_seconds = 1000;
                        disk_poll_seconds = 30000;
                        network_poll_seconds = 1000;
                    };
                    calendar = {enabled = false;};
                    control_center = {
                        calendar = {};
                    };
                    weather = {
                        enabled = true;
                        unit = "celsius";
                    };
                    audio = {};
                    brightness = {};
                    nightlight = {
                        enabled = deviceProfile == "laptop";
                        temperature_day = "6500";
                        temperature_night = "4000";
                    };
                    location = {
                        auto_locate = true;
                        # address = "Toronto CA";
                    };
                    idle.behavior = {
                        lock = {enabled = false;};
                        screen-off = {enabled = false;};
                    };
                    keybinds = {
                        up = ["Up" "Ctrl+p"];
                        down = ["Down" "Ctrl+n"];
                        cancel = ["Escape" "Ctrl+c"];
                    };
                    dock = {enabled = false;};
                    desktop_widgets = {enabled = false;};
                    control_center = {
                        # shortcuts = [];
                    };
                    hooks = {};
                    plugins = {
                        auto_update = "none"; # nix will do this
                        enabled = map (plugin: plugin.id) (lib.attrValues noctaliaCfg.plugins);
                        source = let
                            customPlugins =
                                lib.filter (plugin: plugin.source != "official" && plugin.source != "community")
                                (lib.attrValues noctaliaCfg.plugins);
                            officialPlugins =
                                lib.filter (plugin: plugin.source == "official")
                                (lib.attrValues noctaliaCfg.plugins);
                            communityPlugins =
                                lib.filter (plugin: plugin.source == "community")
                                (lib.attrValues noctaliaCfg.plugins);
                            communityRepo = pkgs.fetchFromGitHub {
                                owner = "noctalia-dev";
                                repo = "community-plugins";
                                rev = communityPluginsRev;
                                sha256 = communityPluginsSha256;
                            };
                            officialRepo = pkgs.fetchFromGitHub {
                                owner = "noctalia-dev";
                                repo = "official-plugins";
                                rev = officialPluginsRev;
                                sha256 = officialPluginsSha256;
                            };
                        in
                            (lib.optional (officialPlugins != []) {
                                name = "official-repo-nix";
                                kind = "path";
                                location = pkgs.runCommand "noctalia-official-repo-nix" {} ''
                                    mkdir -p $out
                                    ${lib.concatMapStringsSep "\n" (p: "cp -r ${officialRepo}/${p.directoryName} $out/") officialPlugins}
                                '';
                                enabled = true;
                            })
                            ++ (lib.optional (communityPlugins != []) {
                                name = "community-repo-nix";
                                kind = "path";
                                location = pkgs.runCommand "noctalia-community-repo-nix" {} ''
                                    mkdir -p $out
                                    ${lib.concatMapStringsSep "\n" (p: "cp -r ${communityRepo}/${p.directoryName} $out/") communityPlugins}
                                '';
                                enabled = true;
                            })
                            ++ (lib.optional (customPlugins != []) {
                                name = "custom-plugins-nix";
                                type = "path";
                                location = pkgs.linkFarm "noctalia-custom-plugins" (map (plugin: {
                                    inherit (plugin) name;
                                    path = plugin.source;
                                }));
                                enabled = true;
                            });
                    };
                    plugin_settings =
                        lib.mapAttrs' (name: plugin: lib.nameValuePair plugin.id plugin.configuration) noctaliaCfg.plugins;
                    # {
                    #     "/tailscale" = {
                    #         compactMode = true;
                    #  j      terminalCommand = lib.mkIf (config.home.sessionVariables ? TERMINAL) config.home.sessionVariables.TERMINAL;
                    #     };
                    # };
                };
                # version = 1;
            };

            stylix.targets.noctalia.enable = config.my.stylix.enabled;
        };
    };
}
