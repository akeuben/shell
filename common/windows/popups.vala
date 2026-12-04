namespace Kappashell {
    public class PopupSet {
        private Gtk.Application? application = null;

        // The window for the popups that are currently open, if any. A new
        // window is created whenever popups are opened from nothing, so the
        // compositor picks the output fresh each time and GDK reports it
        // reliably.
        private Popup? session = null;

        private HashTable<string, PopupContent> registered_popups;

        public PopupSet() {
            // Start listening for toplevel state early so fullscreen windows
            // are already known by the time the first popup opens.
            FullscreenManager.get_default();
        }

        public void add_windows(Gtk.Application application) {
            // Popup windows are created on demand, so this just remembers the
            // application to add them to.
            this.application = application;
        }

        public void open_popup(PopupContent popup, Astal.WindowAnchor side) {
            if(application == null) {
                warning("Popup opened before add_windows() was called");
                return;
            }

            if(session == null) {
                session = new Popup(side);
                session.finished.connect(on_session_finished);
                application.add_window(session);
                session.begin();
            }

            session.open_popup(popup, side);
        }

        public void open_request(Request request) {
            if(application == null) {
                warning("Popup opened before add_windows() was called");
                return;
            }

            var side = Astal.WindowAnchor.BOTTOM;

            if(session == null) {
                session = new Popup(side);
                session.finished.connect(on_session_finished);
                application.add_window(session);
                session.begin();
            }

            session.open_request(request, side);
        }

        public void close_popup() {
            session?.close_popup();
        }

        private void on_session_finished() {
            var finished_session = session;
            session = null;

            if(finished_session != null) {
                finished_session.teardown();
            }
        }

        public void on_popup_config_changed(ConfigNode config) throws PopupConfigError {
            if(config.get_node_type() != ConfigNodeType.Object)
                throw new PopupConfigError.WRONG_TYPE("root should be of type `Object`");

            var c = config.get_object();

            if(registered_popups == null)
                registered_popups = new GLib.HashTable<string, PopupContent>((a) => a.hash(), (a, b) => a == b);

            registered_popups.remove_all();

            foreach(var name in c.get_keys()) {
                var pconfig = c.get_member(name);
                if(pconfig.get_node_type() != ConfigNodeType.Object) {
                    throw new PopupConfigError.WRONG_TYPE("Popups must be of type `Object`");
                }
                var pc = pconfig.get_object();
                if(!pc.has_member("type")) {
                    throw new PopupConfigError.MISSING_VALUE("Popups must declare a `type` property.");
                }
                var type = pc.get_string_member("type");
                var cfg = pc.get_member_with_default("config", new NoneConfigNode());

                if(!popup_type_exists(type)) {
                    throw new PopupConfigError.WRONG_TYPE("Popup type is not valid.");
                }

                var popup = lookup_popup_type(type).constructor(cfg);

                registered_popups.insert(name, popup);
            }
        }

        public PopupContent lookup_popup(string name) {
            return registered_popups.lookup(name);
        }

        public bool popup_exists(string name) {
            return registered_popups.contains(name);
        }

        public GLib.List<weak string> popup_list() {
            return registered_popups.get_keys();
        }
    }

    /**
     * One entry in the stack of open popups.
     */
    internal class PopupEntry : Object {
        public PopupContent content { get; private set; }
        public Astal.WindowAnchor side { get; private set; }

        // Built the first time the entry is shown and kept while it is on the
        // stack, so going back to it restores its state.
        public PopupView? view = null;

        public PopupEntry(PopupContent content, Astal.WindowAnchor side) {
            this.content = content;
            this.side = side;
        }
    }

    /**
     * A full-screen window that shows a stack of popups. Only the top of the
     * stack is visible. Opening a popup slides the current one away and the
     * new one in; closing one slides it away and brings back the one beneath.
     * The background stays dimmed until the stack is empty.
     *
     * The window lives for one "session": it is created when the first popup
     * opens and destroyed (via `finished`) after the last one has closed.
     */
    public class Popup : Astal.Window {
        // Matches the transition durations in the stylesheet.
        private const uint REVEAL_MS = 250;
        // How long to wait for the compositor to tell us which output we are
        // on before showing anyway.
        private const uint MONITOR_WAIT_MS = 150;

        public signal void finished();

        private GenericArray<PopupEntry> stack = new GenericArray<PopupEntry>();
        private Queue<PopupEntry> requests = new Queue<PopupEntry>();
        private PopupEntry? displayed = null;

        // A popup is currently sliding away; nothing else happens until it is gone.
        private bool busy = false;
        // We know which output we are on, so it is safe to show things.
        private bool ready = false;
        private bool closed = false;

        private Gdk.Monitor? popup_monitor = null;
        private ulong fullscreen_handler = 0;

        public Popup(Astal.WindowAnchor side) {
            this.anchor = Astal.WindowAnchor.TOP | Astal.WindowAnchor.BOTTOM | Astal.WindowAnchor.LEFT | Astal.WindowAnchor.RIGHT;
            this.namespace = "kappashell.desktop.popup.%s".printf(PopupView.side_name(side));
            this.exclusivity = Astal.Exclusivity.NORMAL;
            this.keymode = Astal.Keymode.NONE;
            set_default_size(1, 1);
            this.add_css_class("popup-window");

            var keyhandler = new Gtk.EventControllerKey();
            keyhandler.key_released.connect((keyval) => {
                if(keyval == Gdk.Key.Escape) {
                    close_popup();
                }
            });
            var mouseHandler = new Gtk.GestureClick();
            mouseHandler.propagation_phase = Gtk.PropagationPhase.TARGET;
            mouseHandler.pressed.connect(() => {
                close_popup();
            });
            ((Gtk.Widget) this).add_controller(keyhandler);
            ((Gtk.Widget) this).add_controller(mouseHandler);

            this.map.connect(on_map);

            fullscreen_handler = FullscreenManager.get_default().changed.connect(update_exclusivity);
            update_exclusivity();
        }

        /**
         * Shows the (still empty) window so the compositor can place it.
         */
        public void begin() {
            present();

            GLib.Timeout.add(MONITOR_WAIT_MS, () => {
                become_ready();
                return GLib.Source.REMOVE;
            });
        }

        /**
         * Puts a popup on top of the stack. If the same popup is already open
         * on that side it is moved to the top rather than stacked twice.
         */
        public void open_popup(PopupContent content, Astal.WindowAnchor side) {
            for(var i = (int) stack.length - 1; i >= 0; i--) {
                if(stack[i].content == content && stack[i].side == side) {
                    stack.remove_index(i);
                }
            }

            stack.add(new PopupEntry(content, side));

            if(ready) {
                this.add_css_class("dim");
            }

            reconcile();
        }

        public void open_request(Request request, Astal.WindowAnchor side) {
            requests.push_tail(new PopupEntry(request, side));

            if(ready) {
                this.add_css_class("dim");
            }

            reconcile();
        }

        /**
         * Closes the popup on top of the stack.
         */
        public void close_popup() {
            if(!requests.is_empty()) {
                requests.pop_head();
                stack_changed();
                return;
            }

            if(stack.length == 0) {
                return;
            }

            stack.remove_index(stack.length - 1);
            stack_changed();
        }

        /**
         * Disconnects from global state and destroys the window.
         */
        public void teardown() {
            closed = true;

            if(fullscreen_handler != 0) {
                SignalHandler.disconnect(FullscreenManager.get_default(), fullscreen_handler);
                fullscreen_handler = 0;
            }

            this.destroy();
        }

        private void stack_changed() {
            if(stack.length == 0 && requests.is_empty()) {
                // The last popup is on its way out; fade the background with it.
                this.remove_css_class("dim");
            }

            reconcile();
        }

        /**
         * Brings the window in line with the stack: slide away whatever is
         * showing if it is not the top any more, then slide in the top. Every
         * step waits for the previous one, and always looks at the stack as it
         * is *now*, so rapid opens and closes collapse into one transition.
         */
        private void reconcile() {
            if(closed || !ready || busy) {
                return;
            }

            PopupEntry? top = stack.length > 0 ? stack[stack.length - 1] : null;
            top = requests.is_empty() ? top : requests.peek_head();

            if(displayed != null && displayed != top) {
                var leaving = displayed;

                if(!leaving.view.revealer.child_revealed) {
                    // Never became visible, so there is nothing to wait for.
                    finish_leaving(leaving);
                    return;
                }

                busy = true;
                leaving.view.conceal();

                GLib.Timeout.add(REVEAL_MS, () => {
                    if(closed) {
                        return GLib.Source.REMOVE;
                    }

                    busy = false;
                    finish_leaving(leaving);
                    return GLib.Source.REMOVE;
                });
                return;
            }

            if(displayed == null && top != null) {
                show_entry(top);
                return;
            }

            if(displayed == null && top == null) {
                // The last popup has gone. Done with this window.
                this.keymode = Astal.Keymode.NONE;
                closed = true;
                finished();
            }
        }

        private void finish_leaving(PopupEntry leaving) {
            this.set_child(null);
            displayed = null;

            if(leaving.content is Request) {
                ((Request) leaving.content).cancel();
            }

            if(!stack_contains(leaving)) {
                // Closed for good, so release its content. Entries that are
                // only covered keep their view for when we come back to them.
                leaving.view = null;
            }

            reconcile();
        }

        private void show_entry(PopupEntry entry) {
            if(entry.view == null) {
                var environment = PopupEnvironment();
                environment.orientation = PopupView.orientation_for(entry.side);
                environment.popup = this;
                if(popup_monitor != null) {
                    environment.monitor = popup_monitor;
                }

                entry.view = new PopupView(entry.side, entry.content.build(environment));
            }

            displayed = entry;
            this.keymode = Astal.Keymode.EXCLUSIVE;
            this.set_child(entry.view.widget);

            // Reveal on the next iteration, once the view is mapped, so that
            // the transition actually animates.
            GLib.Idle.add(() => {
                if(!closed && displayed == entry && stack_contains(entry)) {
                    entry.view.reveal();
                }
                if(!closed && displayed == entry && requests.find(entry) != null) {
                    entry.view.reveal();
                    ((Request)entry.content).focus();
                    ((Request)entry.content).resolved.connect(() => {
                        close_popup();
                    });
                }
                return GLib.Source.REMOVE;
            });
        }

        private bool stack_contains(PopupEntry entry) {
            for(var i = 0; i < stack.length; i++) {
                if(stack[i] == entry) {
                    return true;
                }
            }
            return false;
        }

        private void on_map() {
            var surface = this.get_native().get_surface();
            surface.enter_monitor.connect(on_enter_monitor);
            surface.leave_monitor.connect(on_leave_monitor);
        }

        // GDK also reports outputs it has no monitor for (such as ones bound by
        // other parts of the shell), in which case `monitor` is null.
        private void on_enter_monitor(Gdk.Monitor? monitor) {
            if(monitor == null) {
                return;
            }

            popup_monitor = monitor;
            update_exclusivity();
            become_ready();
        }

        private void on_leave_monitor(Gdk.Monitor? monitor) {
            if(monitor != null && popup_monitor == monitor) {
                popup_monitor = null;
            }
        }

        private void become_ready() {
            if(ready || closed) {
                return;
            }

            ready = true;

            if(stack.length > 0 || !requests.is_empty()) {
                this.add_css_class("dim");
            }

            reconcile();
        }

        // If the output we are on has a fullscreen window, the bars are not
        // visible, so cover the whole output including where they would be.
        // The popup also has to be on the overlay layer then, or compositors
        // draw the fullscreen window over it.
        private void update_exclusivity() {
            if(closed || popup_monitor == null) {
                return;
            }

            var fullscreen = FullscreenManager.get_default().output_has_fullscreen(popup_monitor);

            this.exclusivity = fullscreen ? Astal.Exclusivity.IGNORE : Astal.Exclusivity.NORMAL;
            this.layer = fullscreen ? Astal.Layer.OVERLAY : Astal.Layer.TOP;

            if(fullscreen) 
                this.add_css_class("fullscreen");
            else
                this.remove_css_class("fullscreen");
        }
    }

    /**
     * What a single popup looks like: its content in a revealer, with the
     * inverted corners, laid out for the side of the screen it opens from.
     */
    internal class PopupView : Object {
        // GtkCenterBox is final, so hold one rather than subclassing it.
        public Gtk.CenterBox widget { get; private set; }
        public Gtk.Revealer revealer { get; private set; }

        private InvertedCorner startCorner;
        private InvertedCorner endCorner;

        public PopupView(Astal.WindowAnchor side, Gtk.Widget content) {
            widget = new Gtk.CenterBox();

            switch(side) {
                case Astal.WindowAnchor.TOP:
                    widget.halign = Gtk.Align.CENTER;
                    widget.valign = Gtk.Align.START;
                    break;
                case Astal.WindowAnchor.BOTTOM:
                    widget.halign = Gtk.Align.CENTER;
                    widget.valign = Gtk.Align.END;
                    break;
                case Astal.WindowAnchor.LEFT:
                    widget.halign = Gtk.Align.START;
                    widget.valign = Gtk.Align.CENTER;
                    break;
                case Astal.WindowAnchor.RIGHT:
                    widget.halign = Gtk.Align.END;
                    widget.valign = Gtk.Align.CENTER;
                    break;
                case Astal.WindowAnchor.NONE: break;
            }
            widget.orientation = orientation_for(side);

            startCorner = new InvertedCorner(0, determineStartCorner(side));
            endCorner = new InvertedCorner(0, determineEndCorner(side));
            tweakCorner(startCorner, side);
            tweakCorner(endCorner, side);
            widget.start_widget = startCorner;
            widget.end_widget = endCorner;

            revealer = new Gtk.Revealer();
            revealer.add_css_class("popup-content");
            revealer.add_css_class(side_name(side));
            switch(side) {
                case Astal.WindowAnchor.TOP:
                    revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_DOWN);
                    break;
                case Astal.WindowAnchor.BOTTOM:
                    revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_UP);
                    break;
                case Astal.WindowAnchor.LEFT:
                    revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_RIGHT);
                    break;
                case Astal.WindowAnchor.RIGHT:
                    revealer.set_transition_type(Gtk.RevealerTransitionType.SLIDE_LEFT);
                    break;
                default:
                    break;
            }
            revealer.set_transition_duration(250);

            revealer.notify["reveal-child"].connect(() => {
                if(revealer.reveal_child) {
                    revealer.add_css_class("open");
                    this.startCorner.set_radius_animated(15, 0.125);
                    this.endCorner.set_radius_animated(15, 0.125);
                } else {
                    revealer.remove_css_class("open");
                    this.startCorner.set_radius_animated(0, 0.125);
                    this.endCorner.set_radius_animated(0, 0.125);
                }
            });

            revealer.set_child(content);
            widget.center_widget = revealer;
        }

        public void reveal() {
            revealer.reveal_child = true;
        }

        public void conceal() {
            revealer.reveal_child = false;
        }

        internal static string side_name(Astal.WindowAnchor anchor) {
            if(anchor == Astal.WindowAnchor.TOP) {
                return "top";
            }
            if(anchor == Astal.WindowAnchor.BOTTOM) {
                return "bottom";
            }
            if(anchor == Astal.WindowAnchor.LEFT) {
                return "left";
            }
            if(anchor == Astal.WindowAnchor.RIGHT) {
                return "right";
            }

            GLib.error("Invalid side passed to PopupView::side_name");
        }

        internal static Gtk.Orientation orientation_for(Astal.WindowAnchor anchor) {
            if(anchor == Astal.WindowAnchor.TOP) {
                return Gtk.Orientation.HORIZONTAL;
            }
            if(anchor == Astal.WindowAnchor.BOTTOM) {
                return Gtk.Orientation.HORIZONTAL;
            }
            if(anchor == Astal.WindowAnchor.LEFT) {
                return Gtk.Orientation.VERTICAL;
            }
            if(anchor == Astal.WindowAnchor.RIGHT) {
                return Gtk.Orientation.VERTICAL;
            }

            GLib.error("Invalid side passed to PopupView::orientation_for");
        }

        private static Corner determineStartCorner(Astal.WindowAnchor anchor) {
            if(anchor == Astal.WindowAnchor.TOP) {
                return Corner.TOP_RIGHT;
            }
            if(anchor == Astal.WindowAnchor.BOTTOM) {
                return Corner.BOTTOM_RIGHT;
            }
            if(anchor == Astal.WindowAnchor.LEFT) {
                return Corner.BOTTOM_LEFT;
            }
            if(anchor == Astal.WindowAnchor.RIGHT) {
                return Corner.BOTTOM_RIGHT;
            }

            GLib.error("Invalid side passed to PopupView::determineStartCorner");
        }

        private static Corner determineEndCorner(Astal.WindowAnchor anchor) {
            if(anchor == Astal.WindowAnchor.TOP) {
                return Corner.TOP_LEFT;
            }
            if(anchor == Astal.WindowAnchor.BOTTOM) {
                return Corner.BOTTOM_LEFT;
            }
            if(anchor == Astal.WindowAnchor.LEFT) {
                return Corner.TOP_LEFT;
            }
            if(anchor == Astal.WindowAnchor.RIGHT) {
                return Corner.TOP_RIGHT;
            }

            GLib.error("Invalid side passed to PopupView::determineEndCorner");
        }

        private static void tweakCorner(InvertedCorner corner, Astal.WindowAnchor anchor) {
            if(anchor == Astal.WindowAnchor.RIGHT) {
                corner.valign = Gtk.Align.END;
                corner.halign = Gtk.Align.END;
            }
            if(anchor == Astal.WindowAnchor.BOTTOM) {
                corner.valign = Gtk.Align.END;
                corner.halign = Gtk.Align.END;
            }
        }
    }
}
