namespace Kappashell {
    class FullscreenManager {
        private TopLevel.Manager toplevel;

        private static FullscreenManager instance = null;

        public signal void changed();

        public static FullscreenManager get_default() {
            if(instance == null) {
                instance = new FullscreenManager();
            }

            return instance;
        }

        private FullscreenManager() {
            toplevel = TopLevel.get_default();
            toplevel.changed.connect(toplevel_state_changed);
            AstalWl.get_default().output_list_model.items_changed.connect((pos, rem, add) => changed());
        }

        private void toplevel_state_changed() {
            changed();
        }

        public bool output_has_fullscreen(Gdk.Monitor monitor) {
            var connector = monitor.connector;
            if (connector == null) return false;

            var output = AstalWl.get_default().get_output_by_name(connector);
            if (output == null) return false;   // not announced/initialized yet

            unowned Wl.Output wl_output = output.get_wl_output();
            foreach (var tl in this.toplevel.toplevels) {
                if (tl.fullscreen && tl.outputs.find(wl_output)) {
                    return true;
                }
            }
            return false;
        }
    }
}
