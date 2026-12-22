/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

public enum Monitor.GroupKind {
    APP,
    SERVICES,
    CONTAINER,
    BACKGROUND_USER,
    BACKGROUND_SYSTEM
}

/**
 * Which group of the process list a process belongs to, worked out from the systemd cgroup it runs in:
 *  - `app-<launcher>-<app id>-<n>.scope` is one launched instance of an app (Flatpak, or a desktop file); the
 *    instances of one app are one group
 *  - `oas-<app id>_<service>.service` is a service Oculus App Services runs for a Flatpak
 *  - `libpod-<id>.scope` (and Docker's) is a container
 *  - anything else is background work, of the person or of the system
 */
public class Monitor.ProcessGroupInfo : GLib.Object {
    public GroupKind kind { get; private set; }
    // Unique among groups; what processes of one group have in common
    public string key { get; private set; }
    public string app_id { get; private set; default = ""; }
    public string container_id { get; private set; default = ""; }
    // The unit the group is, for the fallback name
    public string unit { get; private set; default = ""; }

    private static Regex container_regex;
    private static Regex service_regex;
    private static Regex app_regex;
    private static Gee.HashMap<string, ProcessGroupInfo> cache;

    private ProcessGroupInfo (GroupKind kind, string key) {
        Object ();
        this.kind = kind;
        this.key = key;
    }

    // Not a static constructor: that runs only once the class is first instantiated, and parse () comes first
    private static void ensure_patterns () {
        if (cache != null) {
            return;
        }
        cache = new Gee.HashMap<string, ProcessGroupInfo> ();
        try {
            container_regex = new Regex ("^(?:libpod|docker|crio|cri-containerd)[-_](?:payload[-_]|conmon[-_])?([0-9a-f]{64})(?:\\.scope)?$");
            service_regex = new Regex ("^oas-(.+)_([^_]+?)(?:\\.task-proxy|\\.proxy)?\\.service$");
            app_regex = new Regex ("^app-(.+?)(?:-(\\d+))?\\.(?:scope|service)$");
        } catch (RegexError e) {
            critical ("Process group patterns: %s", e.message);
        }
    }

    /** Parses the contents of /proc/<pid>/cgroup (cgroup v2: one `0::/path` line) */
    public static ProcessGroupInfo parse (string contents) {
        ensure_patterns ();
        var path = "";
        foreach (unowned var line in contents.split ("\n")) {
            if (line.has_prefix ("0::")) {
                path = line.substring (3);
                break;
            }
            path = line.substring (line.last_index_of (":") + 1);
        }

        var cached = cache[path];
        if (cached != null) {
            return cached;
        }

        var info = classify (path);
        // The set of cgroups is small, but never let it grow without bound
        if (cache.size > 4096) {
            cache.clear ();
        }
        cache[path] = info;
        return info;
    }

    private static ProcessGroupInfo classify (string path) {
        MatchInfo match;
        foreach (unowned var component in path.split ("/")) {
            if (component == "") {
                continue;
            }

            if (container_regex.match (component, 0, out match)) {
                var id = match.fetch (1);
                var info = new ProcessGroupInfo (CONTAINER, "container:" + id);
                info.container_id = id;
                info.unit = component;
                return info;
            }

            if (service_regex.match (component, 0, out match)) {
                var id = match.fetch (1);
                var info = new ProcessGroupInfo (SERVICES, "services:" + id);
                info.app_id = id;
                info.unit = component;
                return info;
            }

            if (app_regex.match (component, 0, out match)) {
                // app[-<launcher>]-<id>[-<random>]; the id has no "-" itself, systemd writes it as \x2d
                var base_name = match.fetch (1);
                var at = base_name.index_of_char ('@');
                if (at >= 0) {
                    base_name = base_name.substring (0, at);
                }
                var parts = base_name.split ("-");
                var id = unescape (parts.length > 1 ? string.joinv ("-", parts[1:parts.length]) : parts[0]);
                if (id != "") {
                    var info = new ProcessGroupInfo (APP, "app:" + id);
                    info.app_id = id;
                    info.unit = component;
                    return info;
                }
            }
        }

        if (path.has_prefix ("/user.slice/user-%u.slice".printf ((uint) Posix.getuid ()))) {
            return new ProcessGroupInfo (BACKGROUND_USER, "background-user");
        }
        return new ProcessGroupInfo (BACKGROUND_SYSTEM, "background-system");
    }

    // systemd's unit name escaping: \xNN is a byte
    public static string unescape (string text) {
        if (!text.contains ("\\x")) {
            return text;
        }
        var result = new StringBuilder ();
        for (int i = 0; i < text.length; i++) {
            if (text[i] == '\\' && i + 3 < text.length && text[i + 1] == 'x') {
                int value;
                if (int.try_parse (text.substring (i + 2, 2), out value, null, 16)) {
                    result.append_c ((char) value);
                    i += 3;
                    continue;
                }
            }
            result.append_c (text[i]);
        }
        return result.str;
    }
}

/** What a group is shown as */
public class Monitor.GroupDisplay : GLib.Object {
    public string name { get; set; }
    public GLib.Icon icon { get; set; }
    public string tooltip { get; set; default = ""; }
}

/** Finds the name and icon of groups: apps by their Flatpak or desktop file, containers from Podman */
public class Monitor.ProcessGroupResolver : GLib.Object {
    private static GLib.Once<ProcessGroupResolver> instance;
    public static unowned ProcessGroupResolver get_default () {
        return instance.once (() => { return new ProcessGroupResolver (); });
    }

    // A group was named after it was first shown (a container's name arrives from Podman)
    public signal void display_changed (string key, GroupDisplay display);

    private Gee.HashMap<string, AppInfo> apps_by_id = new Gee.HashMap<string, AppInfo> ();
    private Gee.ArrayList<Flatpak.Installation> installations = new Gee.ArrayList<Flatpak.Installation> ();
    private Gee.HashMap<string, GroupDisplay> displays = new Gee.HashMap<string, GroupDisplay> ();
    private Gee.HashSet<string> container_lookups = new Gee.HashSet<string> ();

    construct {
        foreach (var info in AppInfo.get_all ()) {
            var id = info.get_id ();
            if (id != null) {
                apps_by_id[id.has_suffix (".desktop") ? id.substring (0, id.length - 8) : id] = info;
            }
        }

        try {
            installations.add (new Flatpak.Installation.user ());
        } catch (Error e) {
            debug ("No user Flatpak installation: %s", e.message);
        }
        try {
            foreach (var installation in Flatpak.get_system_installations ()) {
                installations.add (installation);
            }
        } catch (Error e) {
            debug ("No system Flatpak installations: %s", e.message);
        }
    }

    public GroupDisplay display_for (ProcessGroupInfo info) {
        // Instances of one app are separate groups with the same look
        var display_key = info.kind == APP || info.kind == SERVICES ? "%d:%s".printf ((int) info.kind, info.app_id) : info.key;
        var display = displays[display_key];
        if (display != null) {
            return display;
        }

        display = new GroupDisplay () {
            name = info.unit,
            icon = new ThemedIcon ("application-x-executable")
        };

        switch (info.kind) {
            case APP:
            case SERVICES:
                describe_app (info, display);
                break;
            case CONTAINER:
                display.name = info.container_id.substring (0, 12);
                display.icon = container_icon ();
                lookup_container.begin (info, display);
                break;
            case BACKGROUND_USER:
                display.name = _("Background (User)");
                display.icon = new ThemedIcon ("preferences-system");
                break;
            case BACKGROUND_SYSTEM:
                display.name = _("Background (System)");
                display.icon = new ThemedIcon ("computer");
                break;
        }

        displays[display_key] = display;
        return display;
    }

    private void describe_app (ProcessGroupInfo info, GroupDisplay display) {
        string? name = null;

        // An app Flatpak has installed is named by Flatpak
        foreach (var installation in installations) {
            try {
                var ref = installation.get_installed_ref (Flatpak.RefKind.APP, info.app_id, null, null);
                name = ref.get_appdata_name ();
                if (name != null) {
                    break;
                }
            } catch (Error e) {
                // not in this installation
            }
        }

        var app_info = apps_by_id[info.app_id];
        if (name == null && app_info != null) {
            name = app_info.get_name ();
        }

        display.name = name ?? info.app_id;
        display.icon = app_info != null && app_info.get_icon () != null ? app_info.get_icon () : new ThemedIcon (info.app_id);
        if (info.kind == SERVICES) {
            display.name = _("%s services").printf (display.name);
            display.tooltip = info.app_id;
        }
    }

    // The icon of the Containers app, which is what these are
    private GLib.Icon container_icon () {
        return new ThemedIcon.from_names ({ "com.oculusdesktop.containers", "docker" });
    }

    private string[] socket_paths () {
        string[] paths = {};
        var override_path = Environment.get_variable ("MONITOR_PODMAN_SOCKET");
        if (override_path != null && override_path != "") {
            return { override_path };
        }
        paths += Path.build_filename (Environment.get_user_runtime_dir (), "podman", "podman.sock");
        paths += "/run/podman/podman.sock";
        return paths;
    }

    /* Asks Podman (rootless first, then the system's) for the name and image of a container */
    private async void lookup_container (ProcessGroupInfo info, GroupDisplay display) {
        if (!container_lookups.add (info.container_id)) {
            return;
        }

        foreach (var path in socket_paths ()) {
            if (!FileUtils.test (path, FileTest.EXISTS)) {
                continue;
            }

            try {
                var client = new SocketClient ();
                var connection = yield client.connect_async (new UnixSocketAddress (path));
                var request = "GET /containers/%s/json HTTP/1.0\r\nHost: d\r\n\r\n".printf (info.container_id);
                size_t written;
                yield connection.output_stream.write_all_async (request.data, Priority.DEFAULT, null, out written);

                var response = new StringBuilder ();
                while (true) {
                    var chunk = yield connection.input_stream.read_bytes_async (65536, Priority.DEFAULT);
                    if (chunk.get_size () == 0) {
                        break;
                    }
                    response.append_len ((string) chunk.get_data (), (ssize_t) chunk.get_size ());
                }
                connection.close ();

                var text = response.str;
                var split = text.index_of ("\r\n\r\n");
                if (split < 0 || !text.has_prefix ("HTTP/1.") || !text.substring (0, text.index_of ("\r\n")).contains (" 200")) {
                    continue;
                }

                var parser = new Json.Parser ();
                parser.load_from_data (text.substring (split + 4));
                var container = parser.get_root ().get_object ();
                // the Docker-compatible endpoint gives "/name"
                var name = container.get_string_member_with_default ("Name", "").replace ("/", "");
                if (name != "") {
                    display.name = name;
                }
                var image = container.get_string_member_with_default ("ImageName", "");
                if (image != "") {
                    display.tooltip = image;
                }
                display_changed (info.key, display);
                return;
            } catch (Error e) {
                debug ("Podman at %s: %s", path, e.message);
            }
        }
    }
}
