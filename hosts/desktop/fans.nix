# Fan curves for the desktop: quiet at idle, ramping up only when it gets hot.
#
# Hardware: Ryzen 5 7600X with an air tower cooler on CPU_FAN, every case fan
# on one splitter in SYS_FAN1, and an RX 9070 (its own fans, with zero-RPM).
# The board's IT8689E chip exposes CPU_FAN as fan1 and SYS_FAN1 as fan2.
#
# Ideas behind the curves:
# - Flat and low at idle, steeper only near the temperatures that matter.
#   The 7600X is designed to run up to 95 C under all-core load, so the CPU
#   fan only reaches 100% near that.
# - Ryzen Tctl jumps several degrees for a fraction of a second (opening a
#   browser tab). The "hysteresis" functions ignore changes smaller than
#   `deviance` and wait `response_delay` seconds before reacting, so the fans
#   don't rev up and down with every spike.
# - Case fans follow whichever is hotter, CPU or GPU (a "Mix" profile with
#   Max): the GPU dumps most of its heat into the case, and the case fans are
#   what gets it out.
# - The GPU keeps its zero-RPM idle: 0% until the hotspot reaches 60 C.
#
# The device UIDs come from the coolercontrold journal ("Initialized ...
# Devices"); they are hashes of the hardware, stable across reboots.
#
# To tune: edit the points below ([temperature C, duty %]) and `just deploy`.
# Edits in the CoolerControl GUI are lost on the next daemon restart.
let
  cpuUid = "6a7e1addff480d3b426e47206dc5f3fc13d3675a4d8f03ab324bb7602853bfd8"; # k10temp
  gpuUid = "97910386cac9bfce54b2c224e4aaef42cd953440cb57f1ff5ff46ac183bf338e"; # RX 9070
  boardUid = "fa49f4645cba12961942172e0455e53675b4adbc2ed077a740863e40266e9803"; # it8689

  cpuTctl = {
    temp_name = "temp1";
    device_uid = cpuUid;
  };
  gpuEdge = {
    temp_name = "temp1";
    device_uid = gpuUid;
  };
  gpuJunction = {
    temp_name = "temp2";
    device_uid = gpuUid;
  };

  graph = uid: name: temp_source: function_uid: speed_profile: {
    inherit
      uid
      name
      temp_source
      function_uid
      speed_profile
      ;
    p_type = "Graph";
    temp_min = 0.0;
    temp_max = 100.0;
    offset_profile = [ ];
  };
in
{
  core.coolercontrol.settings = {
    legacy690 = { };

    # Which profile drives each fan.
    device-settings = {
      ${boardUid} = {
        fan1.profile_uid = "cpu-quiet"; # CPU_FAN: tower cooler
        fan2.profile_uid = "case-quiet"; # SYS_FAN1: all case fans
      };
      ${gpuUid}.fan1.profile_uid = "gpu-quiet";
    };

    functions = [
      {
        uid = "0";
        name = "Default Function";
        f_type = "Identity";
      }
      {
        uid = "smooth-cpu";
        name = "Smooth (CPU spikes)";
        f_type = "Standard";
        deviance = 3.0;
        only_downward = false;
        response_delay = 4;
      }
      {
        uid = "smooth-gpu";
        name = "Smooth (GPU)";
        f_type = "Standard";
        deviance = 2.0;
        only_downward = false;
        response_delay = 3;
      }
      {
        uid = "smooth-case";
        name = "Smooth (case)";
        f_type = "Standard";
        deviance = 3.0;
        only_downward = false;
        response_delay = 5;
      }
    ];

    profiles = [
      {
        uid = "0";
        name = "Unmanaged";
        p_type = "Default";
        function = "0";
      }
      (graph "cpu-quiet" "CPU quiet" cpuTctl "smooth-cpu" [
        [
          40.0
          22
        ]
        [
          55.0
          22
        ]
        [
          65.0
          35
        ]
        [
          75.0
          55
        ]
        [
          85.0
          80
        ]
        [
          92.0
          100
        ]
      ])
      (graph "gpu-quiet" "GPU quiet (zero RPM)" gpuJunction "smooth-gpu" [
        [
          40.0
          0
        ]
        [
          59.0
          0
        ]
        [
          60.0
          30
        ]
        [
          75.0
          45
        ]
        [
          85.0
          70
        ]
        [
          95.0
          100
        ]
      ])
      # Case fans driven by the CPU: they matter little for a tower cooler,
      # so they only help once the CPU is really working.
      (graph "case-from-cpu" "Case: CPU part" cpuTctl "smooth-case" [
        [
          50.0
          25
        ]
        [
          70.0
          35
        ]
        [
          82.0
          60
        ]
        [
          92.0
          100
        ]
      ])
      # Case fans driven by the GPU edge temperature (the heat it puts in the case).
      (graph "case-from-gpu" "Case: GPU part" gpuEdge "smooth-case" [
        [
          40.0
          25
        ]
        [
          55.0
          35
        ]
        [
          65.0
          55
        ]
        [
          75.0
          80
        ]
        [
          85.0
          100
        ]
      ])
      {
        uid = "case-quiet";
        name = "Case quiet (max of CPU and GPU)";
        p_type = "Mix";
        member_profile_uids = [
          "case-from-cpu"
          "case-from-gpu"
        ];
        mix_function_type = "Max";
        function_uid = "0";
      }
    ];

    settings = {
      apply_on_boot = true;
      liquidctl_integration = true;
      hide_duplicate_devices = true;
      no_init = false;
      startup_delay = 2;
      thinkpad_full_speed = false;
      compress_payload = true;
      drivetemp_suspend = false;
    };
  };
}
