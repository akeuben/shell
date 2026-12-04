namespace Kappashell {
    public errordomain RequestConfigError {
        WRONG_TYPE,
        INVALID_VALUE,
    }

    public enum RequestOutcome {
        SUBMITTED,
        CANCELLED,
    }

    public struct RequestResult {
        public RequestOutcome outcome;
        // The answer when `outcome` is SUBMITTED: the text entered, the
        // password, or the label of the button pressed.
        public string? value;

        public RequestResult(RequestOutcome outcome, string? value = null) {
            this.outcome = outcome;
            this.value = value;
        }
    }

    /**
     * A question the shell asks the user, which comes back with an answer.
     *
     * Unlike config-defined popups, requests are created in code (one object
     * per question), shown by the popup window above any regular popups, and
     * answered exactly once: either with a value or by being cancelled
     * (Escape, a click outside, or closing the popup on its side).
     */
    public abstract class Request : PopupContent {
        public string title { get; set; default = ""; }
        public string description { get; set; default = ""; }

        /** Emitted once, when the request is answered or cancelled. */
        public signal void resolved(RequestResult result);

        private bool done = false;

        /** Called once the request is on screen, to put focus where typing should go. */
        public virtual void focus() {}

        /** Closes the request without an answer. Does nothing if already answered. */
        public void cancel() {
            finish(RequestResult(RequestOutcome.CANCELLED));
        }

        protected void submit(string value) {
            finish(RequestResult(RequestOutcome.SUBMITTED, value));
        }

        private void finish(RequestResult result) {
            if(done) {
                return;
            }

            done = true;
            resolved(result);
        }

        /** A vertical box with the title and description, for the kinds to add their controls to. */
        protected Gtk.Box build_frame() {
            var box = new Gtk.Box(Gtk.Orientation.VERTICAL, 12);
            box.add_css_class("request");
            box.width_request = 500;

            if(title != "") {
                var label = new Gtk.Label(title);
                label.add_css_class("request-title");
                label.halign = Gtk.Align.CENTER;
                label.xalign = 0.5f;
                label.wrap = true;
                label.max_width_chars = 48;
                box.append(label);
            }

            if(description != "") {
                var label = new Gtk.Label(description);
                label.add_css_class("request-description");
                label.halign = Gtk.Align.START;
                label.xalign = 0;
                label.wrap = true;
                label.max_width_chars = 80;
                box.append(label);
            }

            return box;
        }
    }

    /** Asks for a password or other secret. */
    public class SecretRequest : Request {
        private Gtk.PasswordEntry? entry = null;

        public override Gtk.Widget build(PopupEnvironment environment) {
            var box = build_frame();

            entry = new Gtk.PasswordEntry();
            entry.show_peek_icon = true;
            entry.activate.connect(() => {
                var value = entry.text;
                // Don't leave the secret sitting in the widget.
                entry.text = "";
                submit(value);
            });
            box.append(entry);

            return box;
        }

        public override void focus() {
            entry?.grab_focus();
        }
    }

    /** Asks for a line of text. */
    public class TextRequest : Request {
        public string placeholder { get; set; default = ""; }
        public string initial { get; set; default = ""; }

        private Gtk.Entry? entry = null;

        public override Gtk.Widget build(PopupEnvironment environment) {
            var box = build_frame();

            entry = new Gtk.Entry();
            entry.placeholder_text = placeholder;
            entry.text = initial;
            entry.activate.connect(() => submit(entry.text));
            box.append(entry);

            return box;
        }

        public override void focus() {
            entry?.grab_focus();
        }
    }

    /** Asks the user to pick one of several buttons. The answer is the label of the one pressed. */
    public class OptionRequest : Request {
        public string[] options { get; set; }

        private Gtk.Button? first = null;

        public override Gtk.Widget build(PopupEnvironment environment) {
            var box = build_frame();

            var actions = new Gtk.Box(options.length > 3 ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL, 8);
            actions.add_css_class("request-actions");
            actions.homogeneous = true;

            foreach(var option in options) {
                var label = option;
                var button = new Gtk.Button.with_label(label);
                button.clicked.connect(() => submit(label));
                actions.append(button);

                if(first == null) {
                    first = button;
                }
            }
            box.append(actions);

            return box;
        }

        public override void focus() {
            first?.grab_focus();
        }
    }
}
