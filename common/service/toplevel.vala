namespace Kappashell.TopLevel {
    private Manager instance;
    public Manager get_default() {
        if(instance == null) {
            instance = new Manager();
        }
        return instance;
    }

    public class Manager : Object {

        private ZwlrForeignToplevelManagerV1? handle;

        public GenericArray<TopLevel> toplevels {public get; private set; default = new GenericArray<TopLevel>();}
        public bool supported {public get; private set; default = false; }

        private HashTable<TopLevel, ulong> signals = new HashTable<TopLevel, ulong>(direct_hash, direct_equal);

        public signal void changed(TopLevel toplevel);
        
        private const ZwlrForeignToplevelManagerV1Listener manager_listener = {
            handle_toplevel,
            handle_finished,
        };
        
        internal Manager() {
            var registry = AstalWl.get_default();
            var globals = registry.find_globals("zwlr_foreign_toplevel_manager_v1");
            if(globals == null || globals.length() == 0) {
                warning("Compositor does not support wlr-foreign-toplevel.\n");
                return;
            }

            var global = globals.nth_data(0);
            if(global.version < 2) {
                warning("Compositor does not support version 2 of wlr-foreign-toplevel.\n");
                return;
            }

            handle = registry.get_registry().bind<ZwlrForeignToplevelManagerV1>(global.name, ref ZwlrForeignToplevelManagerV1.iface, uint.min(global.version, 3));
            handle.add_listener(manager_listener, this);
            supported = true;
        }

        private void handle_toplevel(ZwlrForeignToplevelManagerV1 manager, ZwlrForeignToplevelHandleV1 handle) {
            var toplevel = new TopLevel(this, handle);
            toplevels.add(toplevel);
            signals.insert(toplevel, toplevel.changed.connect((toplevel) => {
                this.changed(toplevel);
            }));
        }

        internal void handle_toplevel_closed(TopLevel toplevel) {
            toplevels.remove(toplevel);
            SignalHandler.disconnect(toplevel, signals.get(toplevel));
            signals.remove(toplevel);
        }

        private void handle_finished(ZwlrForeignToplevelManagerV1 manager) {
            supported = false;
        }
    }
    public class TopLevel : Object {
        Manager manager;
        unowned ZwlrForeignToplevelHandleV1 handle;

        private const ZwlrForeignToplevelHandleV1Listener listener = {
            handle_title,
            handle_app_id,
            handle_output_enter,
            handle_output_leave,
            handle_state,
            handle_done,
            handle_closed,
            handle_parent,
        };

        public signal void changed();

        public bool activated {public get; private set; default = false; }
        public bool fullscreen {public get; private set; default = false; }
        public bool maximized {public get; private set; default = false; }
        public bool minimized {public get; private set; default = false; }

        public string title {public get; private set;}
        public string app_id {public get; private set;}
        public GenericArray<weak Wl.Output> outputs {public get; private set; default = new GenericArray<weak Wl.Output>(); }

        private bool pending_activated = false;
        private bool pending_fullscreen = false;
        private bool pending_maximized = false;
        private bool pending_minimized = false;

        private string pending_title = "unknown";
        private string pending_app_id = "unknown";
        private GenericArray<weak Wl.Output> pending_outputs = new GenericArray<weak Wl.Output>();

        internal TopLevel(Manager manager, ZwlrForeignToplevelHandleV1 handle) {
            this.handle = handle;
            this.manager = manager;
            handle.add_listener(listener, this);
        }

        private void handle_title(ZwlrForeignToplevelHandleV1 handle, string title) {
            pending_title = title;
        }
        private void handle_app_id(ZwlrForeignToplevelHandleV1 handle, string app_id) {
            pending_app_id = app_id;
        }
        private void handle_output_enter(ZwlrForeignToplevelHandleV1 handle, Wl.Output output) {
            pending_outputs.add(output);
        }
        private void handle_output_leave(ZwlrForeignToplevelHandleV1 handle, Wl.Output output) {
            pending_outputs.remove(output);
        }
        private void handle_state(ZwlrForeignToplevelHandleV1 handle, Wl.Array state) {
            pending_activated = false;
            pending_fullscreen = false;
            pending_maximized = false;
            pending_minimized = false;

            uint32* states = state.data;
            size_t count = state.size / sizeof(uint32);

            for(var i = 0; i < count; i++) {
                if (states[i] == ZwlrForeignToplevelHandleV1State.ACTIVATED) 
                    pending_activated = true;
                else if (states[i] == ZwlrForeignToplevelHandleV1State.MAXIMIZED)
                    pending_maximized = true;
                else if (states[i] == ZwlrForeignToplevelHandleV1State.MINIMIZED)
                    pending_minimized = true;
                else if (states[i] == ZwlrForeignToplevelHandleV1State.FULLSCREEN)
                    pending_fullscreen = true;
            }
        }

        private void handle_done(ZwlrForeignToplevelHandleV1 handle) {
            activated = pending_activated;
            fullscreen = pending_fullscreen;
            minimized = pending_minimized;
            maximized = pending_maximized;

            title = pending_title;
            app_id = pending_app_id;
            outputs = pending_outputs.copy((a) => a);

            changed();
        }

        private void handle_closed(ZwlrForeignToplevelHandleV1 handle) {
            var self = this;
            handle.destroy();
            manager.handle_toplevel_closed(self);
        }
        private void handle_parent(ZwlrForeignToplevelHandleV1 handle, ZwlrForeignToplevelHandleV1? parent) {}
    }

}
