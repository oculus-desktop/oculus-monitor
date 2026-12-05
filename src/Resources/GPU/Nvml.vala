/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

/**
 * Minimal runtime binding to NVIDIA's management library (libnvidia-ml.so.1), which ships with the driver.
 * It is loaded on demand instead of linked, so the monitor starts without it. Unlike the old X11 NV-CONTROL
 * path it works on Wayland and without nvidia-settings.
 *
 * NVML keeps the GPU's device files open while it is initialised, which stops the GPU from going to sleep, so
 * callers open a Session only for the moment they sample and close it again.
 */
namespace Monitor.Nvml {
    public struct Utilization {
        public uint gpu;
        public uint memory;
    }

    public struct Memory {
        public uint64 total;
        public uint64 free;
        public uint64 used;
    }

    // Matches nvmlProcessInfo_t (v2/v3)
    public struct ProcessInfo {
        public uint pid;
        public uint64 used_gpu_memory;
        public uint gpu_instance_id;
        public uint compute_instance_id;
    }

    // Matches nvmlProcessUtilizationSample_t
    public struct ProcessSample {
        public uint pid;
        public uint64 time_stamp;
        public uint sm_util;
        public uint mem_util;
        public uint enc_util;
        public uint dec_util;
    }

    [CCode (has_target = false)]
    public delegate int InitFunc ();
    [CCode (has_target = false)]
    public delegate int ShutdownFunc ();
    [CCode (has_target = false)]
    public delegate int HandleByPciBusIdFunc (string pci_bus_id, out void* device);
    [CCode (has_target = false)]
    public delegate int UtilizationFunc (void* device, out Utilization utilization);
    [CCode (has_target = false)]
    public delegate int MemoryFunc (void* device, out Memory memory);
    [CCode (has_target = false)]
    public delegate int TemperatureFunc (void* device, int sensor, out uint temperature);
    [CCode (has_target = false)]
    public delegate int ProcessUtilizationFunc (void* device, [CCode (array_length = false)] ProcessSample[]? samples, ref uint count, uint64 last_seen);
    [CCode (has_target = false)]
    public delegate int RunningProcessesFunc (void* device, ref uint count, [CCode (array_length = false)] ProcessInfo[]? infos);

    private const int SUCCESS = 0;
    private const int INSUFFICIENT_SIZE = 7;

    /** The loaded library. */
    public class Library : Object {
        private static Library? instance = null;
        private static bool tried = false;

        public static unowned Library? get_default () {
            if (!tried) {
                tried = true;
                var library = new Library ();
                if (library.available) {
                    instance = library;
                }
            }

            return instance;
        }

        public bool available { get; private set; default = false; }

        internal InitFunc init_fn;
        internal ShutdownFunc shutdown_fn;
        internal HandleByPciBusIdFunc handle_fn;
        internal UtilizationFunc utilization_fn;
        internal MemoryFunc memory_fn;
        internal TemperatureFunc temperature_fn;
        internal ProcessUtilizationFunc process_utilization_fn;
        internal RunningProcessesFunc graphics_processes_fn;
        internal RunningProcessesFunc compute_processes_fn;

        private Module? module = null;

        private Library () {
            module = Module.open ("libnvidia-ml.so.1", ModuleFlags.LAZY);
            if (module == null) {
                debug ("libnvidia-ml.so.1 not available: %s", Module.error ());
                return;
            }

            void* symbol = null;
            if (!module.symbol ("nvmlInit_v2", out symbol)) return;
            init_fn = (InitFunc) symbol;
            if (!module.symbol ("nvmlShutdown", out symbol)) return;
            shutdown_fn = (ShutdownFunc) symbol;
            if (!module.symbol ("nvmlDeviceGetHandleByPciBusId_v2", out symbol)) return;
            handle_fn = (HandleByPciBusIdFunc) symbol;
            if (!module.symbol ("nvmlDeviceGetUtilizationRates", out symbol)) return;
            utilization_fn = (UtilizationFunc) symbol;
            if (!module.symbol ("nvmlDeviceGetMemoryInfo", out symbol)) return;
            memory_fn = (MemoryFunc) symbol;
            if (!module.symbol ("nvmlDeviceGetTemperature", out symbol)) return;
            temperature_fn = (TemperatureFunc) symbol;

            // Optional: per-process information
            if (module.symbol ("nvmlDeviceGetProcessUtilization", out symbol)) {
                process_utilization_fn = (ProcessUtilizationFunc) symbol;
            }
            if (module.symbol ("nvmlDeviceGetGraphicsRunningProcesses_v3", out symbol)
                || module.symbol ("nvmlDeviceGetGraphicsRunningProcesses_v2", out symbol)) {
                graphics_processes_fn = (RunningProcessesFunc) symbol;
            }
            if (module.symbol ("nvmlDeviceGetComputeRunningProcesses_v3", out symbol)
                || module.symbol ("nvmlDeviceGetComputeRunningProcesses_v2", out symbol)) {
                compute_processes_fn = (RunningProcessesFunc) symbol;
            }

            available = true;
        }
    }

    /** One short-lived NVML session on one GPU. Always call close () when done so the GPU can sleep again. */
    public class Session : Object {
        private unowned Library library;
        private void* device = null;
        private bool open = false;

        public Session (Library library) {
            this.library = library;
        }

        /** Opens NVML and finds the GPU at the PCI address (for example 0000:01:00.0). */
        public bool start (string pci_address) {
            if (library.init_fn () != SUCCESS) {
                return false;
            }

            open = true;
            // NVML wants the domain as eight hex digits
            if (library.handle_fn ("0000" + pci_address, out device) != SUCCESS) {
                close ();
                return false;
            }

            return true;
        }

        public void close () {
            if (open) {
                library.shutdown_fn ();
                open = false;
            }
        }

        public bool get_utilization (out Utilization utilization) {
            return library.utilization_fn (device, out utilization) == SUCCESS;
        }

        public bool get_memory (out Memory memory) {
            return library.memory_fn (device, out memory) == SUCCESS;
        }

        public bool get_temperature (out uint temperature) {
            return library.temperature_fn (device, 0, out temperature) == SUCCESS;
        }

        /** Per-process utilization since last_seen (a time stamp from an earlier call, 0 for the first). */
        public ProcessSample[] get_process_samples (uint64 last_seen) {
            if (library.process_utilization_fn == null) {
                return {};
            }

            uint count = 0;
            int result = library.process_utilization_fn (device, null, ref count, last_seen);
            if ((result != SUCCESS && result != INSUFFICIENT_SIZE) || count == 0) {
                return {};
            }

            var samples = new ProcessSample[count + 8];
            count = samples.length;
            if (library.process_utilization_fn (device, samples, ref count, last_seen) != SUCCESS) {
                return {};
            }

            samples.length = (int) count;
            return samples;
        }

        /** Processes that hold memory on the GPU (graphics and compute), with the memory each one uses. */
        public ProcessInfo[] get_processes () {
            ProcessInfo[] all = {};
            foreach (var info in query_processes (library.graphics_processes_fn)) {
                all += info;
            }
            foreach (var info in query_processes (library.compute_processes_fn)) {
                all += info;
            }
            return all;
        }

        private ProcessInfo[] query_processes (RunningProcessesFunc? fn) {
            if (fn == null) {
                return {};
            }

            uint count = 0;
            int result = fn (device, ref count, null);
            if ((result != SUCCESS && result != INSUFFICIENT_SIZE) || count == 0) {
                return {};
            }

            var infos = new ProcessInfo[count + 8];
            count = infos.length;
            if (fn (device, ref count, infos) != SUCCESS) {
                return {};
            }

            infos.length = (int) count;
            return infos;
        }
    }
}
