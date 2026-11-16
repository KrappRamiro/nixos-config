# Bluetooth headset volume drops to 0 in calls

In a call, the volume of a Bluetooth headset drops to 0 within about 200
milliseconds of every change, and the volume popup shows half of the real
volume. Playing music with the same headset works.

This document explains the cause, the affected versions, how to test for
the problem, and what this repository does about it. The problem was
diagnosed on November 16, 2026, on the `ubuntu-gocloud` host with a
soundcore Q30 headset.

## Summary

Three components each do something reasonable alone and fail together:

1. WirePlumber 0.5.13 puts a stereo loopback sink in front of every
   Bluetooth headset.
1. In a call, the headset runs in a mono profile, so the stereo sink sits on
   a mono volume route. The PulseAudio compatibility layer of PipeWire then
   reports the volume as `[v, 0]` instead of `[v, v]`.
1. A client that reads the PulseAudio volume, averages the channels, and
   writes the result back halves the volume on every pass. The
   `pulseaudio/slider` module of Waybar does exactly that.

Only WirePlumber 0.5.13 creates the stereo loopback sink. Ubuntu 26.04 LTS
ships that version.

## Symptoms

- During a call (Google Meet, or any app that opens the headset microphone),
  the headset sink volume snaps to `0.00`. Each attempt to raise it lasts a
  moment and returns to 0.
- Outside calls, the volume behaves correctly.
- The SwayOSD volume popup shows half of the value that Waybar shows, for
  example 68% against 135%.
- PulseAudio mixers such as pavucontrol show the balance of the headset
  pushed fully to the left.

## Cause

### Headset profiles

A Bluetooth headset has two audio modes:

- **A2DP**: stereo playback, no microphone. Profile names start with
  `a2dp-sink`.
- **HFP**: mono playback plus microphone, used for calls. The profile name
  is `headset-head-unit`.

WirePlumber switches the headset to HFP when an app starts recording from it
and back to A2DP when the recording stops. The
`bluetooth.autoswitch-to-headset-profile` setting controls this behavior.

### The stereo loopback sink

A profile switch destroys the headset nodes and creates new ones. To keep a
stable device visible to apps, WirePlumber 0.5.13 creates a loopback sink
named `bluez_output.DEVICE_MAC` in front of the real sink. The real sink is
renamed to `bluez_output_internal.DEVICE_MAC.N` and hidden.

The loopback sink is always stereo. From `monitors/bluez.lua`:

```lua
["node.name"] = string.format ("bluez_output.%s", dev_name),
["audio.position"] = "[FL, FR]",
["media.class"] = "Audio/Sink",
["device.id"] = dev_id,
["card.profile.device"] = DEVICE_SINK_ID,
```

The `device.id` and `card.profile.device` properties tie the loopback sink
to the volume route of the Bluetooth card. In HFP, that route holds one
channel volume, for example `[0.125]`.

### The PulseAudio layer reports a missing channel as 0

For a sink that belongs to a card, pipewire-pulse takes the channel map from
the node (two channels) and the volume from the card route (one value). When
the counts differ, it changes only the counter. From
`src/modules/module-protocol-pulse/collect.c`:

```c
if (dev_info->volume_info.volume.channels != dev_info->map.channels)
	dev_info->volume_info.volume.channels = dev_info->map.channels;
```

The second volume keeps the zero that the structure was initialized with.
PulseAudio clients therefore see the left channel at the real volume and the
right channel at 0%. Nothing ever sets the right channel to 0.

In A2DP, the route is stereo, the counts match, and the report is correct.

### The feedback loop

The `pulseaudio/slider` module of Waybar does the following on every volume
change event:

1. Reads the sink volume as the average of the channels: half of the real
   volume.
1. Moves its slider to that value.
1. Treats the slider movement as user input and writes the value back as the
   sink volume.

Each pass halves the volume. A set to 50% produces this sequence in the
WirePlumber log, in the cubic scale that the route stores:

```none
node 1 volume 0.125000
node 1 volume 0.015625
node 1 volume 0.002196
node 1 volume 0.000216
node 1 volume 0.000027
node 1 volume 0.000001
node 1 volume 0.000000
```

In the linear scale that `wpctl` shows, the sequence is 0.50, 0.25, 0.13,
0.06, 0.03, 0.01, 0.

The same wrong report explains the SwayOSD popup: SwayOSD reads the volume
through PulseAudio and shows the average. Its `max_volume` limit applies to
that average, so in a call the volume keys could raise the real volume to
twice the limit.

### What the cause is not

The headset is not involved. An earlier diagnosis blamed Bluetooth hardware
volume, because the log showed a stream of `+VGS` messages to the headset.
Those messages were a consequence: with hardware volume on, every write from
Waybar is forwarded to the headset. With the slider removed, hardware volume
works: each volume change sends one `+VGS` message and the volume holds.

## Affected versions

The following table lists the state of each component:

| Component | Versions | State |
| --- | --- | --- |
| WirePlumber | 0.5.12 and earlier | Not affected: no sink loopback |
| WirePlumber | 0.5.13 | Affected: creates the stereo sink loopback |
| WirePlumber | 0.5.14 and later | Not affected: sink loopback removed |
| pipewire-pulse | 1.6.2, and upstream `master` on November 16, 2026 | Reports `[v, 0]` when the channel counts differ; nothing triggers it without the loopback sink |
| Waybar | 0.16.0 | The `pulseaudio/slider` module writes back the average |

The upstream WirePlumber commits are the following:

- `da831fdc` (October 10, 2025, released in 0.5.13): "monitors/bluez.lua:
  Create sink loopback for SCO-A2DP sink nodes".
- `83d08dfa` (February 3, 2026, released in 0.5.14): "bluez: Remove sink
  loopback node". The commit message says that KDE and GNOME have issues
  with sink loopback nodes.

The following table lists the hosts of this repository:

| Host | WirePlumber | State |
| --- | --- | --- |
| `ubuntu-gocloud` | 0.5.13-1ubuntu1, from Ubuntu 26.04 LTS | Affected |
| `desktop`, `thinkpad` | 0.5.19, from the nixpkgs revision in `flake.lock` | Not affected |

The `0.5.13-1ubuntu1.1` update in Ubuntu 26.04 fixes an unrelated crash and
keeps the loopback sink.

## What this repository does

- `modules/home/gui/waybar.nix` doesn't use the `pulseaudio/slider` module.
  The `wireplumber` module shows the volume and changes it on scroll. It
  reads the node directly, so it shows the real value.
- `modules/home/gui/osd.nix` binds the volume keys to the `osd-volume`
  wrapper. The wrapper changes the volume with `wpctl`, enforces the 140%
  limit, and passes the real value to SwayOSD for display only.
- Bluetooth hardware volume stays on, which is the default. Don't set
  `bluez5.enable-hw-volume = false` to work around this problem: it doesn't
  fix it, and the volume buttons of the headset stop syncing with the
  computer.

PulseAudio clients that only read the volume, such as pavucontrol, still
show the wrong balance during a call on an affected host. Changing the
volume from such a client during a call can set an unexpected value.

## Test for the problem

These tests need a connected headset that supports both A2DP and HFP. In the
commands, replace *`DEVICE_MAC`* with the Bluetooth address of the headset,
for example `00:11:22:33:44:55`. To find it, use `bluetoothctl devices
Connected`.

`pactl` isn't installed on `ubuntu-gocloud`. To get it for one command, use
`nix shell nixpkgs#pulseaudio -c pactl list sinks`.

### Check whether a host is affected

1.  Check the WirePlumber version:

    ```sh
    wireplumber --version
    ```

    Version 0.5.13 is affected.

1.  Check for the loopback sink:

    ```sh
    wpctl status | grep bluez_output
    ```

    On an affected host, the output lists `bluez_output.DEVICE_MAC` under
    **Filters**. On other hosts, the headset appears only under **Sinks**.

### Simulate a call

A recording from the headset microphone switches the headset to HFP, the
same as a call does.

1.  Start a recording in the background:

    ```sh
    pw-record --target 'bluez_input.DEVICE_MAC' /tmp/call-test.wav &
    ```

1.  Confirm that the active profile is `headset-head-unit`:

    ```sh
    pw-dump | jq -r '.[] | select(.type == "PipeWire:Interface:Device"
        and .info.props["device.api"] == "bluez5")
        | .info.params.Profile[0].name'
    ```

1.  Set the volume, wait, and read it back:

    ```sh
    wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5
    sleep 10
    wpctl get-volume @DEFAULT_AUDIO_SINK@
    ```

    The expected output is `Volume: 0.50`. If the output is `Volume: 0.00`,
    a client is rewriting the volume. See
    [Find the client that rewrites the volume](#find-the-client-that-rewrites-the-volume).

1.  Compare the PulseAudio report:

    ```sh
    pactl list sinks | grep -A8 'Name: bluez' | grep Volume
    ```

    On an affected host, the output is similar to the following:

    ```none
    Volume: front-left: 32768 /  50% / -18.06 dB,   front-right: 0 /   0% / -inf dB
    ```

1.  Press the volume keys and read the volume again. Each press changes the
    volume by 0.05, and the popup shows the same value as Waybar.

1.  Stop the recording:

    ```sh
    kill %1
    ```

    Within a few seconds, the profile returns to `a2dp-sink` and the
    PulseAudio report shows both channels at the same value.

For a full check, repeat steps 3 to 5 in a real call.

### Find the client that rewrites the volume

To see the volume writes, raise the log level of the running WirePlumber
without restarting it:

1.  Find the WirePlumber client IDs:

    ```sh
    wpctl status | grep WirePlumber
    ```

1.  For each ID, raise the log level of the Bluetooth device. Replace
    *`CLIENT_ID`* with the ID:

    ```sh
    wpctl set-log-level CLIENT_ID "2,spa.bluez5.device:4,spa.bluez5.native:4"
    ```

1.  Set the volume, and then read the log:

    ```sh
    wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5
    journalctl --user -u wireplumber --since "-10s" | grep -iE 'volume|VGS'
    ```

    One `node_set_volume` line per change is correct. A descending series of
    lines is the feedback loop.

1.  Set the log level back to `2` for each ID.

To identify the client, pause one suspect at a time and repeat the volume
test. Replace *`PROCESS_ID`* with the process ID of the suspect:

```sh
kill -STOP PROCESS_ID
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5; sleep 1
wpctl get-volume @DEFAULT_AUDIO_SINK@
kill -CONT PROCESS_ID
```

If the volume holds while a process is paused, that process is the writer.

**Caution:** Pass an exact process ID. A pattern match such as `pkill -STOP
-f NAME` or `pgrep -f NAME` also matches the shell that runs the command,
and pauses it before it can resume anything.

### Reconnect after a WirePlumber restart

A restart of WirePlumber can leave the headset connected with only the HFP
profile available. To get A2DP back, reconnect the headset:

```sh
bluetoothctl disconnect DEVICE_MAC
bluetoothctl connect DEVICE_MAC
```

If the connection fails with `br-connection-page-timeout`, repeat the
`connect` command.

## When to remove the workarounds

On a host with WirePlumber 0.5.14 or later, the loopback sink doesn't exist
and the `pulseaudio/slider` module is safe. The Waybar configuration is
shared by all hosts, so keep the slider out while any host runs 0.5.13.

Keep the `osd-volume` wrapper in every case. It doesn't depend on the
PulseAudio volume report, which is still wrong whenever a sink has more
channels than its card route.
