using Kappashell;

private const string[] SIDES = {"left", "right", "top", "bottom"};
private const string[] REQUEST_TYPES = {"secret", "text", "option"};

public class KappashellDesktop : KappashellApplication { 

    private Config desktop_config;

    private string config_dir;
    private string config_path;

    private KappashellDesktop() {
        base("ca.kappashell.desktop", build_command());

        register_popup_type("battery", Kappashell.BatteryPopup.create);
        register_popup_type("bluetooth", Kappashell.BluetoothPopup.create);
        register_popup_type("calendar", Kappashell.CalendarPopup.create);
        register_popup_type("clock", Kappashell.ClockPopup.create);
        register_popup_type("meta", Kappashell.MetaPopup.create);
        register_popup_type("music", Kappashell.MusicPopup.create);
        register_popup_type("phone", Kappashell.PhonePopup.create);
        register_popup_type("power", Kappashell.PowerPopup.create);
        register_popup_type("runner", Kappashell.RunnerPopup.create);
        register_popup_type("wifi", Kappashell.WifiPopup.create);
        register_popup_type("wlan", Kappashell.WlanPopup.create);
    }

    private static Command build_command() {
        return new Command.Builder("Kappashell")
            .description("A custom desktop shell")
            .subcommand("debug", new Command.Builder("debug")
                .description("Display the debugger")
                .handler((_, ret) => {
                    Gtk.Window.set_interactive_debugging(true);
                    ret();
                })
                .build()
            )
            .subcommand("popup", new Command.Builder("Popup")
                .description("Manage popup menus")
                .subcommand("open", new Command.Builder("Open")
                    .description("Open a given popup")
                    .argument(new StringArgument("popup"))
                    .argument(new EnumArgument("side", SIDES))
                    .handler((ctx, ret) => {
                        var popup = ctx.get_string("popup");
                        if(!ctx.app.popups.popup_exists(popup)) {
                            ctx.printerr("Invalid popup: %s. Valid popups: ", popup);                   
                            foreach(var p in ctx.app.popups.popup_list()) {
                                ctx.printerr("%s ", p);
                            }
                            ctx.printerr("\n");
                            ret();
                            return;
                        }
                        ctx.app.openPopup(popup, ctx.get_string("side"));
                        ret();
                    })
                    .build()
                )
                .subcommand("close", new Command.Builder("Close")
                    .description("Close the currently visibe popup")
                    .handler((ctx, ret) => {
                        ctx.app.closePopup();
                        ret();
                    })
                    .build()
                )
                .build()
            )
            .subcommand("request", new Command.Builder("Request")
                .description("Request an input from the user")
                .subcommand("secret", new Command.Builder("Secret")
                    .description("Request a secret from the user")
                    .argument(new StringArgument("title"))
                    .argument(new StringArgument("description"))
                    .handler((ctx, ret) => {
                        var request = new SecretRequest();
                        request.title = ctx.get_string("title");
                        request.description = ctx.get_string("description");

                        ctx.app.openRequest.begin(request, (_, res) => {
                            var result = ctx.app.openRequest.end(res);
                            ctx.print("%s", result.value ?? "");
                            ret();
                        });
                    })
                    .build()
                )
                .subcommand("text", new Command.Builder("Text")
                    .description("Request plain text from the user")
                    .argument(new StringArgument("title"))
                    .argument(new StringArgument("description"))
                    .handler((ctx, ret) => {
                        var request = new TextRequest();
                        request.title = ctx.get_string("title");
                        request.description = ctx.get_string("description");

                        ctx.app.openRequest.begin(request, (_, res) => {
                            var result = ctx.app.openRequest.end(res);
                            ctx.print("%s", result.value ?? "");
                            ret();
                        });
                    })
                    .build()
                )
                .subcommand("option", new Command.Builder("Option")
                    .description("Request the user to select an option")
                    .argument(new StringArgument("title"))
                    .argument(new StringArgument("description"))
                    .argument(new StringArgument("options"))
                    .handler((ctx, ret) => {
                        var request = new OptionRequest();
                        request.title = ctx.get_string("title");
                        request.description = ctx.get_string("description");
                        request.options = ctx.get_string("options").split(";", -1);

                        ctx.app.openRequest.begin(request, (_, res) => {
                            var result = ctx.app.openRequest.end(res);
                            ctx.print("%s", result.value ?? "");
                            ret();
                        });
                    })
                    .build()
                )
                .build()
            )
            .build();

    }

    protected override void setup() {
        config_dir = GLib.Path.build_path("/", GLib.Environment.get_user_config_dir(), "kappashell");
        config_path = GLib.Path.build_path("/", config_dir, "config.yaml");
        Config.EnsureExists(config_path, "config/config.yaml");
        desktop_config = new Config(config_path);
        this.desktop_config.config_changed.connect(on_bar_config_changed);
        this.desktop_config.config_error.connect((error) => {
            error_window.add_error(error.message);
        });

        this.monitor_connected.connect((monitor, bar) => {
            var current = this.desktop_config.current_config;
            if (current == null) return;
            try {
                bar.on_bar_config_changed(current.get_object().get_object_member_with_default("bars", new Kappashell.ObjectConfigNode()));
            } catch(BarConfigError e) {
                error_window.add_error("Bar Config Error: %s".printf(e.message));
            }
        });

        add_user_override_css(GLib.Path.build_path("/", config_dir, "style.css"));
    }

    private void on_bar_config_changed(ConfigNode node) {
        error_window.reset();

        var c = node.get_object();

        if(c.get_bool_member_with_default("default", false)) {
            error_window.add_error("Welcome to Kappashell. Edit the config file at %s to remove this message!".printf(this.config_path));
        }

        var barConfig = c.get_object_member_with_default("bars", new Kappashell.ObjectConfigNode());
        try {
            foreach(var barset in bars.get_values()) {
                barset.on_bar_config_changed(barConfig);
            }
        } catch (BarConfigError e) {
            error_window.add_error("Bar Config Error: %s".printf(e.message));
        }

        print("Updating popup config!\n");
        var popupConfig = c.get_object_member_with_default("popups", new Kappashell.ObjectConfigNode());
        try {
            popups.on_popup_config_changed(popupConfig);
        } catch (PopupConfigError e) {
            error_window.add_error("Popup Config Error: %s".printf(e.message));
        }
    }

    public static int main(string[] args) {
        var app = new KappashellDesktop();
        return app.run(args);
    }
}
