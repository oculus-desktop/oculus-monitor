/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

/** How much of one GPU a process uses. */
public class Monitor.ProcessGpuUsage : Object {
    public string gpu_name { get; set; default = ""; }
    public string pci_address { get; set; default = ""; }
    public double utilization { get; set; default = 0; }
    public uint64 memory_bytes { get; set; default = 0; }
}

/**
 * Finds which GPUs a process uses and how much. One tracker per process (it remembers the previous reading to
 * turn busy-time counters into percentages).
 *  - Intel and AMD: DRM fdinfo of the process's open /dev/dri files (drm-pdev, drm-engine-*, memory lines).
 *  - NVIDIA: the numbers GPUNvidia read from NVML for this refresh.
 * Processes of other users are not readable, and are then shown without GPU data.
 */
public class Monitor.ProcessGpuTracker : Object {
    private Gee.HashMap<string, uint64?> last_engine_ns = new Gee.HashMap<string, uint64?> ();
    private int64 last_time = 0;

    public Gee.ArrayList<ProcessGpuUsage> collect (int pid) {
        var usages = new Gee.ArrayList<ProcessGpuUsage> ();

        collect_drm (pid, usages);
        collect_nvidia (pid, usages);

        foreach (var usage in usages) {
            GPURegistry.add_process_percentage (usage.pci_address, usage.utilization);
        }

        return usages;
    }

    private void collect_nvidia (int pid, Gee.ArrayList<ProcessGpuUsage> usages) {
        foreach (var gpu in GPURegistry.gpus) {
            var nvidia = gpu as GPUNvidia;
            if (nvidia == null) {
                continue;
            }

            double utilization;
            uint64 memory_bytes;
            if (nvidia.get_process_use (pid, out utilization, out memory_bytes)) {
                usages.add (new ProcessGpuUsage () {
                    gpu_name = nvidia.short_name,
                    pci_address = nvidia.pci_address,
                    utilization = utilization,
                    memory_bytes = memory_bytes
                });
            }
        }
    }

    private void collect_drm (int pid, Gee.ArrayList<ProcessGpuUsage> usages) {
        var fd_dir = "/proc/%d/fd".printf (pid);
        Dir dir;
        try {
            dir = Dir.open (fd_dir);
        } catch (Error e) {
            return;
        }

        // pdev -> engine -> busy nanoseconds, and pdev -> memory, summed over this process's DRM clients
        var engines = new Gee.HashMap<string, uint64?> ();
        var memory_kib = new Gee.HashMap<string, uint64?> ();
        var seen_clients = new Gee.HashSet<string> ();

        string? fd;
        while ((fd = dir.read_name ()) != null) {
            string target;
            try {
                target = FileUtils.read_link (fd_dir + "/" + fd);
            } catch (Error e) {
                continue;
            }

            if (!target.has_prefix ("/dev/dri/")) {
                continue;
            }

            string contents;
            try {
                FileUtils.get_contents ("/proc/%d/fdinfo/%s".printf (pid, fd), out contents);
            } catch (Error e) {
                continue;
            }

            string pdev = "";
            string client = "";
            var fd_engines = new Gee.HashMap<string, uint64?> ();
            uint64 fd_memory = 0;
            uint64 fd_resident = 0;

            foreach (var line in contents.split ("\n")) {
                int colon = line.index_of_char (':');
                if (colon < 0) {
                    continue;
                }

                var key = line.substring (0, colon);
                var value = line.substring (colon + 1).strip ();

                if (key == "drm-pdev") {
                    pdev = value;
                } else if (key == "drm-client-id") {
                    client = value;
                } else if (key.has_prefix ("drm-engine-") && !key.has_prefix ("drm-engine-capacity-")) {
                    fd_engines.set (key.substring ("drm-engine-".length), uint64.parse (value));
                } else if (key == "drm-memory-vram" || key.has_prefix ("drm-total-vram")) {
                    fd_memory += parse_kib (value);
                } else if (key == "drm-resident-memory" || key == "drm-total-memory") {
                    fd_resident = uint64.max (fd_resident, parse_kib (value));
                }
            }

            // Each open file of one client reports the same numbers; count a client once
            if (pdev == "" || (client != "" && !seen_clients.add (pdev + "/" + client))) {
                continue;
            }

            foreach (var entry in fd_engines.entries) {
                var engine_key = pdev + "|" + entry.key;
                engines.set (engine_key, (engines.get (engine_key) ?? 0) + entry.value);
            }

            memory_kib.set (pdev, (memory_kib.get (pdev) ?? 0) + (fd_memory > 0 ? fd_memory : fd_resident));
        }

        int64 now = GLib.get_monotonic_time ();
        double elapsed_ns = (double) (now - last_time) * 1000.0;
        bool have_previous = last_time != 0 && elapsed_ns > 0;

        var utilization = new Gee.HashMap<string, double?> ();
        foreach (var entry in engines.entries) {
            var previous = last_engine_ns.get (entry.key);
            if (have_previous && previous != null && entry.value >= previous) {
                var pdev = entry.key.substring (0, entry.key.index_of_char ('|'));
                double busy = ((double) (entry.value - previous)) / elapsed_ns * 100.0;
                // The busiest engine of a GPU stands for the GPU
                utilization.set (pdev, double.max (utilization.get (pdev) ?? 0.0, busy));
            }
        }

        last_engine_ns = engines;
        last_time = now;

        foreach (var entry in memory_kib.entries) {
            var gpu = GPURegistry.find (entry.key);
            usages.add (new ProcessGpuUsage () {
                gpu_name = gpu != null ? gpu.short_name : entry.key,
                pci_address = entry.key,
                utilization = double.min (100.0, utilization.get (entry.key) ?? 0.0),
                memory_bytes = entry.value * 1024
            });
        }
    }

    // "123456 KiB" -> 123456
    private uint64 parse_kib (string value) {
        return uint64.parse (value.split (" ")[0]);
    }
}
